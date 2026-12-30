// Separação entre os modos: mexer nos Envelopes não muda nenhum número dos Potes, e o contrário.
// Os dois leem os mesmos lançamentos; o que cada modo guarda é só dele. Trocar de modo é uma
// preferência do aparelho e não passa pelo orçamento. As telas não são cobertas aqui.
import Testing
import Foundation
@testable import AlexmoneyCore

private let today = "2026-03-20"
private let month = "2026-03"
private let months = ["2026-02", "2026-03", "2026-04", "2026-05"]

private func sample() -> Budget { Seed.demo(today: today) }

/// Tudo o que o modo Potes mostra, em texto, para comparar antes e depois.
private func potsView(_ b: Budget) -> [String] {
    let calc = Engine.compute(b, until: Dates.add(month, 12))
    var out: [String] = []
    for m in months {
        guard let r = calc.months[m] else { continue }
        out.append("\(m) livre=\(Engine.free(calc, m)) rta=\(r.rta) contas=\(r.cash) estouro=\(r.overCash)/\(r.overCard) metas=\(Engine.goalTotal(b, calc, m))")
        for (k, e) in r.cats.sorted(by: { $0.key < $1.key }) {
            out.append("\(m) \(k): \(e.carry) \(e.assigned) \(e.inflow) \(e.spent) \(e.avail) \(e.overCash) \(e.overCard) \(e.funded) \(e.paid)")
        }
        out.append("\(m) sugestão=\(Engine.autoAssign(b, m, today: today))")
    }
    for c in b.accountList where c.isCard {
        if let s = Engine.cardStatus(b, calc, c.id, today: today) { out.append("\(c.id) \(s.set) \(s.toPay) \(s.missing) \(s.uncovered) \(s.spare)") }
    }
    out.append("previsão=\(Engine.outlook(b, calc, today: today, plan: Engine.planStatus(b, calc, today: today)))")
    return out
}

private func envelopesView(_ b: Budget) -> [EnvelopeSummary] { months.map { Engine.envelopes(b, $0, today: today) } }

/// Mudanças que só o modo Envelopes faz.
private func editEnvelopes(_ b: inout Budget) {
    b.setEnvelopes(month, total: 500_000, values: ["mer": 90_000, "com": 40_000])
    b.setEnvelopes("2026-04", total: 450_000, values: ["mer": 80_000])
    b.setEnvelope(month, "tra", 30_000)
    b.setEnvelope(month, "com", 0)
}

/// Mudanças que só o modo Potes faz.
private func editPots(_ b: inout Budget) throws {
    b.assign(month, "mer", 12_345)
    b.assign("2026-04", "com", 50_000)
    b.assign(month, cardKey("c1"), 70_000)
    b.cats["mer"]?.target = Goal(t: .month, v: 1)
    b.cats["com"]?.essential = true
    b.cats["tra"]?.pinned = true
    b.cats["laz"]?.snooze = month
    let a = try #require(Engine.incomeAhead(b, today: today))
    b.savePlan([Allocation("mer", 10_000)], for: a)
}

@Test("separação: mexer nos Envelopes não muda nenhum número dos Potes")
func envelopesDoNotTouchPots() {
    let before = sample()
    var after = before
    editEnvelopes(&after)
    #expect(after.envelopes != before.envelopes)
    #expect(potsView(after) == potsView(before))
    var rest = after
    rest.envelopes = before.envelopes
    #expect(rest == before)                             // nada além dos envelopes foi gravado
}

@Test("separação: mexer nos Potes não muda nenhum número dos Envelopes")
func potsDoNotTouchEnvelopes() throws {
    var before = sample()
    editEnvelopes(&before)
    var after = before
    try editPots(&after)
    #expect(potsView(after) != potsView(before))
    #expect(after.envelopes == before.envelopes)
    #expect(envelopesView(after) == envelopesView(before))
}

@Test("separação: parcelar a fatura mexe no dinheiro separado, não no gasto dos Envelopes")
func refinanceDoesNotTouchEnvelopes() throws {
    var before = sample()
    editEnvelopes(&before)
    var after = before
    let calc = Engine.compute(after, until: Dates.add(month, 12))
    let status = try #require(Engine.cardStatus(after, calc, "c1", today: today))
    try after.refinance(card: "c1", value: status.toPay, parcels: 3, parcel: status.toPay / 3 + 500, status: status, today: today)
    #expect(after.envelopes == before.envelopes)
    #expect(envelopesView(after).map(\.spent) == envelopesView(before).map(\.spent))
}

@Test("separação: o histórico registra cada modo no seu lugar")
func historyKeepsModesApart() throws {
    let base = sample()
    var env = base, pots = base
    editEnvelopes(&env)
    try editPots(&pots)
    #expect(try History.diff(from: base, to: env).allSatisfy { $0.entity == .envelope })
    #expect(try History.diff(from: base, to: pots).allSatisfy { $0.entity != .envelope })
}

@Test("separação: cópia e sincronização levam os dois modos sem misturar")
func backupAndSyncKeepModesApart() throws {
    let base = sample()
    var env = base, pots = base
    editEnvelopes(&env)
    try editPots(&pots)
    let merged = try SyncMerge.plan(base: SyncState(budget: base), local: SyncState(budget: env), remote: SyncState(budget: pots), version: "1")
    #expect(merged.conflicts == 0)
    let b = merged.merged.budget
    #expect(potsView(b) == potsView(pots))
    #expect(envelopesView(b) == envelopesView(env))
    let restored = try Backup(Backup.encode(b, today: today)).budget()
    #expect(potsView(restored) == potsView(b))
    #expect(envelopesView(restored) == envelopesView(b))
}
