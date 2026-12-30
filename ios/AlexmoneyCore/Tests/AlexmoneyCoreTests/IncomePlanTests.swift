// Plano do próximo dinheiro: vale o mês em que ele cai, nada muda antes e o corte segue a prioridade.
import Testing
import Foundation
@testable import AlexmoneyCore

private let today = "2026-03-28"
private let bill = cardKey("nu")
/// 480 no cartão em março sem dinheiro no pote; em abril entram 3.000 e vencem o aluguel e a fatura de 1.500.
private func sample(_ income: Int = 300_000) throws -> Budget {
    var b = mk([start(0), buy("nu", "mer", 48_000, "2026-03-20"), buy("nu", "laz", 102_000, "2026-03-20")], [:],
               [Pot(id: "alu", name: "Aluguel", ord: 2)])
    b.cats["mer"]?.target = Goal(t: .month, v: 60_000); b.cats["mer"]?.essential = true
    try b.schedule(Tx(id: "sal", kind: .income, acc: "cc", v: income, date: "2026-04-07", desc: "Salário"), .month, id: "sal", ask: false, today: today)
    try b.schedule(Tx(id: "alu", kind: .expense, acc: "cc", cat: "alu", v: 120_000, date: "2026-04-10", desc: "Aluguel"), .month, id: "alu", ask: false, today: today)
    return b
}
private func calc(_ b: Budget) -> Calc { Engine.compute(b, until: "2027-04") }
private func suggest(_ b: Budget) throws -> (IncomeAhead, [Allocation]) {
    let a = try #require(Engine.incomeAhead(b, today: today))
    return (a, Engine.autoAssign(Engine.arrival(b, a), a.month, today: a.date))
}

@Test("plano: o gasto do mês passado no cartão vai para a fatura, não volta para o pote")
func planRollover() throws {
    let b = try sample(), (a, items) = try suggest(b)
    #expect(a.month == "2026-04")
    #expect(a.value == 300_000)
    #expect(map(items) == ["mer": 60_000, "alu": 120_000, bill: 120_000])     // 600 é a meta de abril, sem os 480 de março
}

@Test("plano: salvar não muda saldo, livre nem potes")
func planIsOnlyAPlan() throws {
    var b = try sample()
    let before = calc(b), (a, items) = try suggest(b)
    b.savePlan(items, for: a)
    #expect(Engine.free(calc(b), "2026-03") == Engine.free(before, "2026-03"))
    #expect(b.assigned.isEmpty)
    #expect(Engine.accountBalance(b, "cc") == 0)
    #expect(Engine.planStatus(b, calc(b), today: today)?.ready == false)
}

@Test("plano: a previsão do Início passa a seguir o plano")
func planOutlook() throws {
    var b = try sample()
    let loose = Engine.outlook(b, calc(b), today: today)
    #expect(loose.missing == 0)
    #expect(loose.left == 30_000)
    let (a, items) = try suggest(b)
    b.savePlan(items, for: a)
    let o = Engine.outlook(b, calc(b), today: today, plan: Engine.planStatus(b, calc(b), today: today))
    #expect(o.missing == 30_000)
    #expect(o.left == 0)
    #expect(o.bills.map(\.missing).filter { $0 > 0 } == [30_000])
    #expect(!o.bills.contains { $0.isLate })
}

@Test("plano: salário menor corta primeiro o resto da fatura, e só distribui depois de confirmar")
func planSmaller() throws {
    var b = try sample()
    let (a, items) = try suggest(b)
    b.savePlan(items, for: a)
    b.recs["sal"]?.tx.v = 290_000
    Engine.postDue(&b, today: "2026-04-07")
    #expect(b.assigned.isEmpty)
    let s = try #require(Engine.planStatus(b, calc(b), today: "2026-04-07"))
    #expect(s.ready)
    #expect(map(s.items) == ["mer": 60_000, "alu": 120_000, bill: 110_000])
    b.applyPlan(s.items, in: s.month, today: "2026-04-07")
    #expect(b.settings.plan == nil)
    #expect(Engine.free(calc(b), "2026-04") == 0)
}

@Test("plano: salário maior deixa a diferença livre")
func planLarger() throws {
    var b = try sample()
    let (a, items) = try suggest(b)
    b.savePlan(items, for: a)
    b.recs["sal"]?.tx.v = 320_000
    Engine.postDue(&b, today: "2026-04-07")
    let s = try #require(Engine.planStatus(b, calc(b), today: "2026-04-07"))
    #expect(s.total == 300_000)
    b.applyPlan(s.items, in: s.month, today: "2026-04-07")
    #expect(Engine.free(calc(b), "2026-04") == 20_000)
}

@Test("plano: com duas rendas no mês, a segunda completa o que faltou")
func planTwoIncomes() throws {
    var b = try sample(200_000)
    try b.schedule(Tx(id: "ext", kind: .income, acc: "cc", v: 100_000, date: "2026-04-15", desc: "Extra"), .once, id: "ext", ask: false, today: today)
    let (a, items) = try suggest(b)
    #expect(a.value == 300_000)
    b.savePlan(items, for: a)
    Engine.postDue(&b, today: "2026-04-07")
    let one = try #require(Engine.planStatus(b, calc(b), today: "2026-04-07"))
    #expect(one.ready)
    #expect(one.total == 200_000)
    #expect(map(one.items) == ["mer": 60_000, "alu": 117_500, bill: 22_500])
    let o20 = Engine.outlook(b, calc(b), today: "2026-04-07", days: 20, plan: one)
    let alu20 = try #require(o20.bills.first { $0.source == .scheduled("alu") })
    let nu20 = try #require(o20.bills.first { $0.source == .invoice(card: "nu") })
    #expect(alu20.ready == 117_500 && alu20.expected == 2_500 && alu20.missing == 0)
    #expect(nu20.ready == 22_500 && nu20.expected == 97_500 && nu20.missing == 30_000)
    #expect(o20.missing == 30_000)
    #expect(o20.left == 0)

    let o = Engine.outlook(b, calc(b), today: "2026-04-07", plan: one)
    let alu31 = try #require(o.bills.first { $0.source == .scheduled("alu") })
    let nu31 = try #require(o.bills.first { $0.source == .invoice(card: "nu") })
    #expect(alu31.ready == 117_500 && alu31.expected == 2_500 && alu31.missing == 0)
    #expect(nu31.ready == 22_500 && nu31.expected == 127_500 && nu31.missing == 0)
    #expect(o.missing == 0)
    #expect(o.left == 170_000)
    #expect(o.bills.allSatisfy { $0.missing >= 0 })
    b.applyPlan(one.items, in: one.month, today: "2026-04-07")
    #expect(b.settings.plan?.values.values.reduce(0, +) == 100_000)
    Engine.postDue(&b, today: "2026-04-15")
    let two = try #require(Engine.planStatus(b, calc(b), today: "2026-04-15"))
    #expect(two.ready)
    b.applyPlan(two.items, in: two.month, today: "2026-04-15")
    #expect(b.settings.plan == nil)
}

@Test("plano: conta planejada paga com livre antes da renda libera a reserva")
func planForecastCashPaysEarly() throws {
    var b = mk([start(120_000)], [:], [Pot(id: "alu", name: "Aluguel", ord: 2)])
    b.cats["mer"]?.target = Goal(t: .month, v: 60_000); b.cats["mer"]?.essential = true
    try b.schedule(Tx(id: "sal", kind: .income, acc: "cc", v: 200_000, date: "2026-04-07", desc: "Salário"), .once, id: "sal", ask: false, today: today)
    try b.schedule(Tx(id: "alu", kind: .expense, acc: "cc", cat: "alu", v: 120_000, date: "2026-04-05", desc: "Aluguel"), .once, id: "alu", ask: false, today: today)
    let (a, items) = try suggest(b)
    b.savePlan(items, for: a)
    try b.schedule(Tx(id: "laz", kind: .expense, acc: "cc", cat: "laz", v: 100_000, date: "2026-04-12", desc: "Lazer"), .once, id: "laz", ask: false, today: today)
    let status = try #require(Engine.planStatus(b, calc(b), today: today))
    #expect(!status.ready)
    let o = Engine.outlook(b, calc(b), today: today, plan: status)
    let alu = try #require(o.bills.first { $0.source == .scheduled("alu") })
    let laz = try #require(o.bills.first { $0.source == .scheduled("laz") })
    #expect(alu.ready == 120_000 && alu.expected == 0 && alu.missing == 0)
    #expect(laz.ready == 0 && laz.expected == 100_000 && laz.missing == 0)
    #expect(o.missing == 0)
    #expect(o.left == 40_000)
}

@Test("plano: conta planejada paga em aberto por entrada fora do plano libera a reserva")
func planForecastComingPaysOpenBill() throws {
    var b = mk([start(0)], [:], [Pot(id: "alu", name: "Aluguel", ord: 2)])
    b.cats["mer"]?.target = Goal(t: .month, v: 60_000); b.cats["mer"]?.essential = true
    try b.schedule(Tx(id: "sal", kind: .income, acc: "cc", v: 200_000, date: "2026-04-10", desc: "Salário"), .once, id: "sal", ask: false, today: today)
    try b.schedule(Tx(id: "alu", kind: .expense, acc: "cc", cat: "alu", v: 120_000, date: "2026-03-30", desc: "Aluguel"), .once, id: "alu", ask: false, today: today)
    let (a, items) = try suggest(b)
    b.savePlan(items, for: a)
    try b.schedule(Tx(id: "ext", kind: .income, acc: "cc", v: 120_000, date: "2026-03-31", desc: "Extra"), .once, id: "ext", ask: false, today: today)
    try b.schedule(Tx(id: "laz", kind: .expense, acc: "cc", cat: "laz", v: 100_000, date: "2026-04-12", desc: "Lazer"), .once, id: "laz", ask: false, today: today)
    let status = PlanStatus(month: "2026-04", ready: false, items: items)
    let o = Engine.outlook(b, calc(b), today: today, plan: status)
    let alu = try #require(o.bills.first { $0.source == .scheduled("alu") })
    let laz = try #require(o.bills.first { $0.source == .scheduled("laz") })
    #expect(alu.ready == 0 && alu.expected == 120_000 && alu.missing == 0)
    #expect(laz.ready == 0 && laz.expected == 100_000 && laz.missing == 0)
    #expect(o.missing == 0)
    #expect(o.left == 40_000)
}

@Test("plano: salário no mesmo mês do gasto cobre o próprio pote")
func planSameMonth() throws {
    var b = mk([start(0), buy("nu", "mer", 20_000, "2026-03-05")])
    try b.schedule(Tx(id: "sal", kind: .income, acc: "cc", v: 50_000, date: "2026-03-30", desc: "Salário"), .once, id: "sal", ask: false, today: today)
    let (a, items) = try suggest(b)
    #expect(a.month == "2026-03")
    #expect(map(items)["mer"] == 20_000)
}

@Test("plano: sem renda agendada, ou só com dinheiro de outra pessoa, não há o que planejar")
func planNothing() throws {
    var b = mk([start(10_000)])
    #expect(Engine.incomeAhead(b, today: today) == nil)
    b.recs["mae"] = Recurring(id: "mae", tx: Tx(kind: .income, acc: "cc", v: 9_000, desc: "Pix", who: "Mãe"), freq: .month, next: "2026-04-05")
    #expect(Engine.incomeAhead(b, today: today) == nil)
}

@Test("plano: vai e volta na cópia, e o de um mês que passou não vale mais")
func planBackup() throws {
    var b = try sample()
    let (a, items) = try suggest(b)
    b.savePlan(items, for: a)
    let back = try Backup.load(Backup.encode(b, today: today))
    #expect(back.settings.plan == b.settings.plan)
    #expect(Engine.planStatus(b, calc(b), today: "2026-05-02") == nil)
}
