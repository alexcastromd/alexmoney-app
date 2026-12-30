// Modo Envelopes: o gasto do mês sai do envelope, na conta ou no cartão, sem mexer no dinheiro.
import Testing
import Foundation
@testable import AlexmoneyCore

private let today = "2026-03-28"
private func version(_ b: Budget) throws -> Int? { try Backup(Backup.encode(b, today: today)).meta?.version }
private func sample() -> Budget {
    mk([start(100_000), buy("nu", "mer", 48_000, "2026-03-20"), buy("cc", "laz", 10_000, "2026-03-21")], [:])
}

@Test("envelopes: conta e cartão descontam; pagar a fatura não conta de novo")
func envelopeSpending() {
    var b = sample()
    b.setEnvelopes("2026-03", total: 100_000, values: ["mer": 60_000])
    b.put(Tx(id: "pg", kind: .transfer, acc: "cc", to: "nu", v: 48_000, date: "2026-03-27"))
    let s = Engine.envelopes(b, "2026-03", today: today)
    #expect(s.spent == ["mer": 48_000, "laz": 10_000])
    #expect(s.left == 42_000)
    #expect(s.remaining("mer") == 12_000)
    #expect(s.unassigned == 40_000)
    #expect(s.outside == 10_000)
}

@Test("envelopes: o mês sem valores repete o anterior, sem levar a sobra")
func envelopeRepeats() {
    var b = sample()
    b.setEnvelopes("2026-03", total: 100_000, values: ["mer": 60_000])
    let april = Engine.envelopes(b, "2026-04", today: today)
    #expect(april.total == 100_000 && april.values == ["mer": 60_000] && april.left == 100_000)
    #expect(Engine.envelopes(b, "2026-02", today: today).total == 0)
}

@Test("envelopes: estorno no cartão devolve e fatura parcelada não conta duas vezes")
func envelopeRefundAndRefinance() {
    var b = sample()
    b.put(Tx(id: "est", kind: .refund, acc: "nu", cat: "mer", v: 8_000, date: "2026-03-22"))
    b.put(Tx(id: "par", acc: "nu", cat: "par", v: 30_000, date: "2026-03-23", n: 3))
    #expect(Engine.envelopeSpent(b, "2026-03") == ["mer": 40_000, "laz": 10_000])
}

@Test("envelopes: a cópia guarda os valores; sem eles continua na versão 2")
func envelopeBackup() throws {
    var b = sample()
    #expect(try version(b) == 2)
    b.setEnvelopes("2026-03", total: 100_000, values: ["mer": 60_000])
    let copy = try Backup(Backup.encode(b, today: today))
    #expect(copy.meta?.version == 3)
    #expect(copy.budget().envelopes == b.envelopes)
}

@Test("envelopes: histórico e sincronização levam cada valor")
func envelopeSync() throws {
    let base = sample()
    var mine = base, theirs = base
    mine.setEnvelopes("2026-03", total: 100_000, values: [:])
    theirs.setEnvelope("2026-03", "mer", 60_000)
    let changes = try History.diff(from: base, to: mine)
    #expect(changes.map(\.entity) == [.envelope])
    let plan = try SyncMerge.plan(base: SyncState(budget: base), local: SyncState(budget: mine), remote: SyncState(budget: theirs), version: "1")
    #expect(plan.merged.budget.envelopes == ["2026-03": [envelopeTotalKey: 100_000, "mer": 60_000]])
}

@Test("envelopes: a previsão usa todo o dinheiro das contas, sem separar por pote")
func envelopePooledOutlook() throws {
    var b = mk([start(100_000)], ["2026-03": ["mer": 90_000]])
    try b.schedule(Tx(id: "luz", kind: .expense, acc: "cc", cat: "laz", v: 80_000, date: "2026-04-01", desc: "Luz"), .month, id: "luz", ask: false, today: today)
    let calc = Engine.compute(b, until: "2027-04")
    #expect(Engine.outlook(b, calc, today: today).missing == 70_000)
    #expect(Engine.outlook(b, calc, today: today, pooled: true).missing == 0)
    #expect(Engine.envelopes(b, "2026-04", today: today).coming == ["laz": 80_000])
}

@Test("envelopes: sugestão faz média só dos meses com gasto e ignora estorno zerado e fatura parcelada")
func envelopeSuggestionAveragesAndFilters() {
    let b = mk([
        start(500_000),
        // Mês -3 (2026-01): Mercado 600, Lazer 200
        buy("cc", "mer", 60_000, "2026-01-10"),
        buy("cc", "laz", 20_000, "2026-01-15"),
        // Mês -2 (2026-02): compra e estorno total zeram o mês; não deve contar no divisor
        buy("nu", "mer", 25_000, "2026-02-05"),
        buy("nu", "mer", 25_000, "2026-02-06", kind: .refund),
        // Mês -2 também tem fatura parcelada (por descrição e por pote "par"), que ficam de fora
        Tx(kind: .expense, acc: "nu", cat: "laz", v: 30_000, date: "2026-02-10", desc: "Parcelamento de fatura", n: 3),
        Tx(kind: .expense, acc: "nu", cat: "par", v: 15_000, date: "2026-02-12", desc: "Acordo", n: 3),
        // Mês -1 (2026-03): Mercado 400
        buy("cc", "mer", 40_000, "2026-03-10"),
        // Mês atual (2026-04) e muito antigo (2025-12) não entram na média
        buy("cc", "mer", 90_000, "2026-04-02"),
        buy("cc", "mer", 90_000, "2025-12-20"),
    ])
    // 2 meses não vazios (2026-01 e 2026-03): Mercado = (60_000 + 40_000) / 2 = 50_000; Lazer = 20_000 / 2 = 10_000
    #expect(Engine.envelopeSuggestion(b, "2026-04") == ["mer": 50_000, "laz": 10_000])
}

@Test("envelopes: sugestão respeita potes ocultos, imposto, metas mensais e empréstimos ativos vs quitados")
func envelopeSuggestionGoalsHiddenTaxAndLoans() throws {
    let cats = [
        Pot(id: "ocu", name: "Oculto", hidden: true),
        Pot(id: "imp", name: "Imposto PJ"),
        Pot(id: "fix", name: "Aluguel", target: Goal(t: .month, v: 120_000)),
        Pot(id: "ref", name: "Farmácia", target: Goal(t: .refill, v: 35_000)),
        Pot(id: "via", name: "Viagem", target: Goal(t: .by, v: 200_000, by: "2026-12")),
        Pot(id: "emp", name: "Empréstimo"),
        Pot(id: "qui", name: "Quitado"),
    ]
    var b = mk([
        start(1_000_000),
        buy("cc", "ocu", 50_000, "2026-03-05"),
        buy("cc", "imp", 80_000, "2026-03-06"),
        buy("cc", "fix", 90_000, "2026-03-07"),
        buy("cc", "ref", 10_000, "2026-03-08"),
        buy("cc", "via", 40_000, "2026-03-09"),
        buy("cc", "mer", 30_000, "2026-03-10"),
    ], [:], cats)
    b.settings.taxCat = "imp"
    // Dois empréstimos ativos no mesmo pote somam as parcelas e superam a média/meta; um quitado não entra.
    b.loans["l1"] = Loan(id: "l1", name: "Empréstimo 1", cat: "emp", parcel: 25_000, left: 6, since: "2026-01-01")
    b.loans["l2"] = Loan(id: "l2", name: "Empréstimo 2", cat: "emp", parcel: 15_000, left: 3, since: "2026-01-01")
    b.loans["l3"] = Loan(id: "l3", name: "Empréstimo pago", cat: "qui", parcel: 50_000, left: 1, since: "2026-01-01")
    b.put(Tx(id: "pag-qui", kind: .expense, acc: "cc", cat: "qui", v: 50_000, date: "2026-01-15"))
    // Mesmo com meta mensal menor no pote do empréstimo, vale a maior entre empréstimo e meta.
    b.cats["emp"]?.target = Goal(t: .month, v: 20_000)

    let s = Engine.envelopeSuggestion(b, "2026-04")
    #expect(s["ocu"] == nil)
    #expect(s["imp"] == nil)
    #expect(s["fix"] == 120_000)
    #expect(s["ref"] == 35_000)
    // Meta .by não substitui a média dos últimos meses (2 meses não vazios: 2026-01 e 2026-03).
    #expect(s["via"] == 20_000)
    #expect(s["mer"] == 15_000)
    // Dois empréstimos ativos em "emp" somam 40_000 (> meta de 20_000).
    #expect(s["emp"] == 40_000)
    // Empréstimo em "qui" está quitado (left == 0), então fica só a média do pagamento (50_000 / 2 = 25_000).
    #expect(s["qui"] == 25_000)
}

