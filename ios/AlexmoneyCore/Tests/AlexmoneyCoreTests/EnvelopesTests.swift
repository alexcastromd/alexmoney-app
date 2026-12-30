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

@Test("envelopes: updateEnvelope preserva herança do total e dos outros envelopes")
func envelopeUpdatePreservesInheritance() {
    var b = sample()
    b.setEnvelopes("2026-03", total: 100_000, values: ["mer": 60_000, "laz": 20_000])
    b.updateEnvelope("2026-04", "mer", 50_000)
    let april = Engine.envelopes(b, "2026-04", today: "2026-04-05")
    #expect(april.total == 100_000)
    #expect(april.values == ["mer": 50_000, "laz": 20_000])
    #expect(april.hasExplicitPlan)
    #expect(!april.isInherited)

    let may = Engine.envelopes(b, "2026-05", today: "2026-04-05")
    #expect(may.isInherited)
    #expect(may.planMonth == "2026-04")

    b.resetEnvelopesToInherited("2026-04")
    let aprilAfter = Engine.envelopes(b, "2026-04", today: "2026-04-05")
    #expect(aprilAfter.isInherited)
    #expect(aprilAfter.values == ["mer": 60_000, "laz": 20_000])
}

@Test("envelopes: ritmo diário, projeção e estouros")
func envelopePaceAndOverruns() {
    var b = sample()
    b.setEnvelopes("2026-03", total: 100_000, values: ["mer": 40_000, "laz": 15_000])
    let s = Engine.envelopes(b, "2026-03", today: "2026-03-28")
    // 2026-03 tem 31 dias; do dia 28 ao 31 são 4 dias (inclui hoje).
    #expect(s.pace?.daysTotal == 31)
    #expect(s.pace?.daysElapsed == 28)
    #expect(s.pace?.daysRemaining == 4)
    #expect(s.pace?.dailyAllowance == 42_000 / 4)
    #expect(s.overEnvelopes.count == 1)
    #expect(s.overEnvelopes.first?.id == "mer")
    #expect(s.overEnvelopes.first?.over == 8_000)
    #expect(s.progress("mer") == 1.2)
}

@Test("envelopes: virada do mês resume economias e contagem")
func envelopeTurnoverTest() {
    var b = sample()
    b.setEnvelopes("2026-03", total: 100_000, values: ["mer": 40_000, "laz": 20_000])
    let t = Engine.envelopeTurnover(b, "2026-04")
    #expect(t?.month == "2026-03")
    #expect(t?.planned == 100_000)
    #expect(t?.spent == 58_000)
    #expect(t?.saved == 42_000)
    #expect(t?.withinCount == 1)
    #expect(t?.overCount == 1)
    #expect(Engine.envelopeTurnover(b, "2026-02") == nil)
}

@Test("envelopes: presets e histórico de 6 meses")
func envelopePresetsAndHistory() throws {
    var b = sample()
    b.setEnvelopes("2026-03", total: 100_000, values: ["mer": 50_000])
    try b.schedule(Tx(id: "luz", kind: .expense, acc: "nu", cat: "laz", v: 25_000, date: "2026-04-10", desc: "Luz"), .month, id: "luz", ask: false, today: today)
    let last = Engine.envelopePreset(b, "2026-04", .lastSpent, today: today)
    #expect(last.values == ["mer": 48_000, "laz": 10_000])
    #expect(last.total == 58_000)

    let avg = Engine.envelopePreset(b, "2026-04", .avg3m, today: today)
    #expect(avg.values["mer"] == 48_000)

    let comm = Engine.envelopePreset(b, "2026-04", .committed, today: today)
    #expect(comm.values["laz"] == 25_000)

    let zero = Engine.envelopePreset(b, "2026-04", .zero, today: today)
    #expect(zero.total == 0 && zero.values.isEmpty)

    let hist = Engine.envelopeHistory(b, key: "mer", until: "2026-04", count: 6)
    #expect(hist.count == 6)
    #expect(hist.last?.month == "2026-04")
    #expect(hist.last?.limit == 50_000)
    #expect(hist[4].spent == 48_000)
}

@Test("envelopes: guia inicial preenche envelopes e cópia preserva preferência de modo")
func envelopeGuideAndPhonePreference() throws {
    var g = Guide(today: today)
    g.cash = [.init(name: "Conta", v: 200_000)]
    g.pots = ["mer": .init(v: 80_000)]
    g.loans = [.init(name: "Carro", parcel: 50_000, left: 10, day: 15)]
    let built = g.finish(on: Seed.starter(), today: today, envelopes: true)
    let s = Engine.envelopes(built, "2026-03", today: today)
    #expect(s.values["mer"] == 80_000)
    #expect(s.values[g.loans[0].id + "c"] == 50_000)
    #expect(s.total == 130_000)
    #expect(built.assigned.isEmpty)

    let data = try Backup.encode(built, today: today, phone: Phone(envelopesMode: true))
    let decoded = try Backup(data)
    #expect(decoded.phone.envelopesMode == true)
}

@Test("envelopes: parcelas em 12x contam só a parcela do mês e centavos ficam na primeira")
func envelopeInstallments() {
    var b = mk([start(100_000)], [:])
    b.put(Tx(id: "geladeira", kind: .expense, acc: "nu", cat: "mer", v: 100_00, date: "2026-03-05", desc: "Geladeira", n: 12))
    b.setEnvelopes("2026-03", total: 50_000, values: ["mer": 20_000])
    let mar = Engine.envelopes(b, "2026-03", today: today)
    let apr = Engine.envelopes(b, "2026-04", today: today)
    // 100_00 / 12 = 833 com resto 4 → primeira parcela 837, seguintes 833
    #expect(mar.spent["mer"] == 837)
    #expect(apr.spent["mer"] == 833)
    #expect(apr.isInherited)
}

@Test("envelopes: conta dividida e devolução contam apenas a parte própria")
func envelopeSharedAndPayback() {
    var b = mk([start(100_000)], [:])
    b.put(Tx(id: "jantar", kind: .expense, acc: "cc", cat: "laz", v: 20_000, date: "2026-03-10", desc: "Jantar", share: 10_000, who: "Ana"))
    b.put(Tx(id: "dev", kind: .income, acc: "cc", v: 10_000, date: "2026-03-12", desc: "Pix Ana", payback: "jantar"))
    let s = Engine.envelopes(b, "2026-03", today: today)
    #expect(s.spent == ["laz": 10_000])
}

@Test("envelopes: compra dividida em vários envelopes e estorno")
func envelopeSplitAndRefund() {
    var b = mk([start(100_000)], [:])
    b.put(Tx(id: "sp", kind: .expense, acc: "nu", v: 30_000, date: "2026-03-15", desc: "Hiper", split: [
        SplitPart(cat: "mer", v: 22_000),
        SplitPart(cat: "laz", v: 8_000),
    ]))
    b.put(Tx(id: "rf", kind: .refund, acc: "nu", cat: "laz", v: 3_000, date: "2026-03-16", desc: "Estorno"))
    let s = Engine.envelopes(b, "2026-03", today: today)
    #expect(s.spent == ["mer": 22_000, "laz": 5_000])
}

@Test("envelopes: exclusões de imposto PJ e fatura parcelada em todos os cálculos")
func envelopeExclusions() throws {
    var b = mk([start(200_000)], [:])
    b.cats["imp"] = Pot(id: "imp", name: "Impostos", group: "Fixos", ord: 10)
    b.cats["par"] = Pot(id: "par", name: "Parcelamento de fatura", group: "Dívidas", ord: 11)
    b.settings.taxCat = "imp"
    b.settings.taxPct = 10
    b.put(Tx(id: "t-imp", kind: .expense, acc: "cc", cat: "imp", v: 15_000, date: "2026-03-05", desc: "DAS"))
    b.put(Tx(id: "t-par", kind: .expense, acc: "nu", cat: "par", v: 40_000, date: "2026-03-06", desc: "Parcelamento fatura", n: 4))
    b.put(Tx(id: "t-mer", kind: .expense, acc: "cc", cat: "mer", v: 10_000, date: "2026-03-07", desc: "Mercado"))
    try b.schedule(Tx(id: "r-imp", kind: .expense, acc: "cc", cat: "imp", v: 15_000, date: "2026-04-05", desc: "DAS"), .month, id: "r-imp", ask: false, today: today)
    let s = Engine.envelopes(b, "2026-04", today: today)
    #expect(s.coming["imp"] == nil)
    #expect(s.spent["imp"] == nil)
    #expect(s.spent["par"] == nil)
    #expect(Engine.envelopeSuggestion(b, "2026-04")["imp"] == nil)
    #expect(Engine.envelopeCommitted(b, "2026-04", today: today)["imp"] == nil)
    #expect(Engine.envelopePreset(b, "2026-04", .lastSpent, today: today).values == ["mer": 10_000])
}

@Test("envelopes: cadeia multi-mês de herança e reset")
func envelopeMultiMonthChain() {
    var b = sample()
    b.setEnvelopes("2026-01", total: 80_000, values: ["mer": 50_000, "laz": 10_000])
    #expect(Engine.envelopes(b, "2026-02", today: today).isInherited)
    #expect(Engine.envelopes(b, "2026-02", today: today).planMonth == "2026-01")

    b.updateEnvelope("2026-03", "mer", 65_000)
    #expect(Engine.envelopes(b, "2026-03", today: today).hasExplicitPlan)
    #expect(Engine.envelopes(b, "2026-03", today: today).total == 80_000)
    #expect(Engine.envelopes(b, "2026-04", today: today).planMonth == "2026-03")
    #expect(Engine.envelopes(b, "2026-04", today: today).values["mer"] == 65_000)

    b.resetEnvelopesToInherited("2026-03")
    #expect(Engine.envelopes(b, "2026-03", today: today).planMonth == "2026-01")
    #expect(Engine.envelopes(b, "2026-04", today: today).planMonth == "2026-01")
    #expect(Engine.envelopes(b, "2026-04", today: today).values["mer"] == 50_000)
}

@Test("envelopes: remoção ignora saldo no modo Envelopes e limpa limites")
func envelopeRemoveIgnoresBalance() throws {
    var b = sample()
    b.cats["tmp"] = Pot(id: "tmp", name: "Temp", group: "Geral", ord: 99)
    b.setEnvelopes("2026-03", total: 100_000, values: ["mer": 50_000, "tmp": 10_000])
    // Com saldo negativo no Modo Potes: modo Potes recusa, modo Envelopes permite.
    #expect(throws: Invalid.self) {
        _ = try b.removeCategory("mer", available: -48_000)
    }
    let hidMer = try b.removeCategory("mer", available: -48_000, ignoreBalance: true)
    #expect(hidMer == true)
    #expect(b.cats["mer"]?.hidden == true)
    #expect(b.envelopes["2026-03"]?["mer"] == nil)

    let hidTmp = try b.removeCategory("tmp", available: 5_000, ignoreBalance: true)
    #expect(hidTmp == false)
    #expect(b.cats["tmp"] == nil)
    #expect(b.envelopes["2026-03"]?["tmp"] == nil)
}

@Test("envelopes: SyncMerge, History e Backup após updateEnvelope e reset")
func envelopeSyncAfterUpdateAndReset() throws {
    var base = sample()
    base.setEnvelopes("2026-01", total: 90_000, values: ["mer": 50_000, "laz": 20_000])
    var mine = base
    mine.updateEnvelope("2026-03", "mer", 55_000)
    var theirs = base
    theirs.updateEnvelope("2026-03", "laz", 25_000)

    let diff = try History.diff(from: base, to: mine)
    #expect(diff.contains { $0.entity == .envelope })

    let localTimes = [
        "envelope|2026-03/_total": "2026-03-28T10:01:00Z",
        "envelope|2026-03/mer": "2026-03-28T10:01:00Z",
        "envelope|2026-03/laz": "2026-03-28T10:01:00Z",
    ]
    let remoteTimes = [
        "envelope|2026-03/_total": "2026-03-28T10:00:00Z",
        "envelope|2026-03/mer": "2026-03-28T10:00:00Z",
        "envelope|2026-03/laz": "2026-03-28T10:00:00Z",
    ]
    let plan = try SyncMerge.plan(
        base: SyncState(budget: base),
        local: SyncState(budget: mine, times: localTimes),
        remote: SyncState(budget: theirs, times: remoteTimes),
        version: "1"
    )
    let merged = plan.merged.budget
    #expect(plan.conflicts == 0)
    #expect(merged.envelopes["2026-03"]?["mer"] == 55_000)
    #expect(merged.envelopes["2026-03"]?["laz"] == 25_000)
    #expect(merged.envelopes["2026-03"]?[envelopeTotalKey] == 90_000)

    let encoded = try Backup.encode(merged, today: today, phone: Phone(envelopesMode: true))
    let decoded = try Backup(encoded)
    #expect(decoded.meta?.version == 3)
    #expect(decoded.phone.envelopesMode == true)
    #expect(decoded.budget().envelopes == merged.envelopes)
}

@Test("envelopes: empréstimo com 2 parcelas restantes não aparece em coming no mês 4")
func envelopeLoanComingRespectsRemaining() throws {
    var b = mk([start(200_000)], [:])
    let id = try b.saveLoan(id: nil, name: "Carro", parcel: 50_000, left: 2, rate: 0, day: 15, today: "2026-03-10")
    let cat = b.loans[id]!.cat
    #expect(Engine.envelopes(b, "2026-03", today: "2026-03-10").coming[cat] == 50_000)
    #expect(Engine.envelopes(b, "2026-04", today: "2026-03-10").coming[cat] == 50_000)
    #expect(Engine.envelopes(b, "2026-05", today: "2026-03-10").coming[cat] == nil)
}

@Test("envelopes: removeCategory com fromMonth preserva target e histórico de meses passados")
func envelopeRemovePreservesTargetAndHistory() throws {
    var b = sample()
    b.cats["mer"]?.target = Goal(t: .month, v: 60_000, since: "2026-01")
    b.setEnvelopes("2026-03", total: 100_000, values: ["mer": 60_000, "laz": 20_000])
    let hid = try b.removeCategory("mer", available: -48_000, ignoreBalance: true, fromMonth: "2026-04")
    #expect(hid == true)
    #expect(b.cats["mer"]?.hidden == true)
    #expect(b.cats["mer"]?.target?.v == 60_000)
    #expect(b.envelopes["2026-03"]?["mer"] == 60_000)
    #expect(b.envelopes["2026-04"]?["mer"] == nil)
    #expect(b.envelopes["2026-04"]?[envelopeTotalKey] == 100_000)
}

@Test("envelopes: SyncMerge não ressuscita envelope zerado nem apaga _total após reset")
func envelopeSyncZeroAndResetEdgeCases() throws {
    var base = sample()
    base.setEnvelopes("2026-01", total: 90_000, values: ["mer": 50_000, "laz": 20_000])

    // Caso A: A zera `mer` em mês herdado, B edita `laz` no mesmo mês
    var aZero = base
    aZero.updateEnvelope("2026-03", "mer", 0)
    var bEdit = base
    bEdit.updateEnvelope("2026-03", "laz", 30_000)
    let planA = try SyncMerge.plan(base: SyncState(budget: base), local: SyncState(budget: aZero), remote: SyncState(budget: bEdit), version: "1")
    #expect(planA.merged.budget.envelopes["2026-03"]?["mer"] == nil)
    #expect(planA.merged.budget.envelopes["2026-03"]?["laz"] == 30_000)
    #expect(planA.merged.budget.envelopes["2026-03"]?[envelopeTotalKey] == 90_000)

    // Caso B: base já tinha plano em 2026-02; A reseta às 10:00, B edita `laz` às 10:05
    var base2 = base
    base2.setEnvelopes("2026-02", total: 95_000, values: ["mer": 55_000, "laz": 20_000])
    var aReset = base2
    aReset.resetEnvelopesToInherited("2026-02")
    var bEdit2 = base2
    bEdit2.updateEnvelope("2026-02", "laz", 35_000)
    let planB = try SyncMerge.plan(
        base: SyncState(budget: base2),
        local: SyncState(budget: aReset, times: ["envelope|2026-02/laz": "2026-03-28T10:00:00Z"]),
        remote: SyncState(budget: bEdit2, times: ["envelope|2026-02/laz": "2026-03-28T10:05:00Z"]),
        version: "1"
    )
    #expect(planB.merged.budget.envelopes["2026-02"]?["laz"] == 35_000)
    #expect((planB.merged.budget.envelopes["2026-02"]?[envelopeTotalKey] ?? 0) > 0)
}

@Test("envelopes: renda líquida PJ, pace considerando agendados e Guide.problem em Envelopes")
func envelopeNetIncomePaceAndGuideWording() throws {
    var b = mk([start(200_000)], [:])
    b.cats["imp"] = Pot(id: "imp", name: "Impostos", group: "Fixos", ord: 10)
    b.settings.taxCat = "imp"
    b.settings.taxPct = 15
    b.put(Tx(id: "pj1", kind: .income, acc: "cc", v: 1_000_000, date: "2026-02-05", desc: "NF", tax: 150_000, taxCat: "imp"))
    let calc = Engine.compute(b, until: "2026-06")
    #expect(Engine.usualIncomeForEnvelopes(b, calc, "2026-03") == 850_000)

    b.setEnvelopes("2026-03", total: 100_000, values: ["mer": 50_000])
    try b.schedule(Tx(id: "alu", kind: .expense, acc: "cc", cat: "mer", v: 60_000, date: "2026-03-30", desc: "Aluguel"), .month, id: "alu", ask: false, today: "2026-03-28")
    let s = Engine.envelopes(b, "2026-03", today: "2026-03-28")
    // left = 100k, coming = 60k → projectedLeft = 40k / 4 dias = 10k/dia
    #expect(s.pace?.dailyAllowance == 10_000)

    var g = Guide(today: today)
    g.step = .pots
    g.extra = [.init(name: "", answer: .init(v: 10_000))]
    #expect(g.problem(envelopes: true)?.contains("envelope") == true)
}
