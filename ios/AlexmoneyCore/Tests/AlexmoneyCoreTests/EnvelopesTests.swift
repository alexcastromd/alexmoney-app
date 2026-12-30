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
