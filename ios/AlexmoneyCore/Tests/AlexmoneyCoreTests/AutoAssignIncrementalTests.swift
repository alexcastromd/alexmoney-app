// Paridade e instrumentação de Engine.autoAssign incremental vs recomputação completa.
import Foundation
import Testing
@testable import AlexmoneyCore

/// Implementação de referência (recomputa o orçamento inteiro em cada `give` e consulta `cardStatus` a cada passo).
private func referenceAutoAssign(_ b: Budget, _ m: String, today: String, until: String? = nil, within: [String: Int]? = nil) -> [Allocation] {
    let until = until ?? Dates.add(m, 12), now = Dates.month(today), soon = Engine.upcoming(b, m, today: today)
    var s = b, plan: [Allocation] = [], calc = Engine.compute(s, until: until), room = within
    func give(_ key: String, _ want: Int) {
        let v = min(want, Engine.free(calc, m), room.map { $0[key] ?? 0 } ?? .max)
        if v <= 0 { return }
        if let left = room?[key] { room?[key] = left - v }
        s.assign(m, key, (s.assigned[m]?[key] ?? 0) + v)
        if let i = plan.firstIndex(where: { $0.key == key }) { plan[i].value += v } else { plan.append(Allocation(key, v)) }
        calc = Engine.compute(s, until: until)
    }
    let cats = b.catList.filter { !$0.hidden }, ids = Set(cats.map(\.id))
    let cards = m == now ? b.accountList.filter { $0.isCard && !$0.archived } : []
    func need(_ c: Pot, _ coming: Int = 0) -> Need { Engine.targetNeed(c, calc, m, current: now, coming: coming) }
    func card(_ id: String) -> CardStatus? { Engine.cardStatus(s, calc, id, today: today) }
    typealias Due = (date: String, key: String, want: () -> Int)
    func pay(_ queue: [Due]) {
        for q in queue.enumerated().sorted(by: { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }) { give(q.element.key, q.element.want()) }
    }
    func cardDate(_ id: String) -> String { card(id).map { $0.rolled > 0 ? "" : $0.next.due } ?? "" }

    for c in cats { give(c.id, calc.envelope(m, c.id).overCash) }
    for c in cats where c.essential { give(c.id, need(c, soon[c.id] ?? 0).need) }

    var debts: [Due] = []
    for l in b.loans.values.sorted(by: { $0.id < $1.id }) {
        if let c = cats.first(where: { $0.id == l.cat }) { debts.append((Dates.dayIn(m, max(1, l.day)), c.id, { need(c).need })) }
    }
    for a in cards {
        debts.append((cardDate(a.id), cardKey(a.id), { card(a.id).map { $0.minPayment - $0.set } ?? 0 }))
    }
    pay(debts)

    var bills: [Due] = [], sum: [String: Int] = [:]
    for u in Engine.comingList(b, m, today: today) where ids.contains(u.cat) {
        let total = sum[u.cat, default: 0] + u.v
        sum[u.cat] = total
        bills.append((u.date, u.cat, { total - calc.envelope(m, u.cat).avail }))
    }
    for c in cats where need(c).due == m { bills.append((m + "-31", c.id, { need(c).need })) }
    pay(bills)

    for c in cats { give(c.id, -calc.envelope(m, c.id).avail) }
    pay(cards.map { a in (cardDate(a.id), cardKey(a.id), { card(a.id)?.missing ?? 0 }) })
    var later: [Due] = []
    for c in cats { if let due = need(c).due, due > m { later.append((due, c.id, { need(c).need })) } }
    pay(later)
    for c in cats { give(c.id, need(c, soon[c.id] ?? 0).need) }
    if room != nil {
        for key in cats.map(\.id) + cards.map({ cardKey($0.id) }) { give(key, room?[key] ?? 0) }
    }
    return plan
}

private func measureCompute(_ block: () -> [Allocation]) -> (result: [Allocation], computeCalls: Int) {
    var calls = 0
    let result = EngineTrace.$onCompute.withValue({ calls += 1 }) { block() }
    return (result, calls)
}

/// Constrói um orçamento grande com 44 potes, 3 cartões, empréstimo, agendados, metas variadas,
/// estouro em conta (`overCash`), estouro em cartão (`overCard`) e estornos.
private func largeBudget(freeCash: Int = 5_000_000) -> Budget {
    var b = Budget()
    b.accounts = [
        "cc": Account(id: "cc", name: "Conta", type: .cash, ord: 0),
        "nu": Account(id: "nu", name: "Nubank", type: .card, close: 3, due: 10, ord: 1),
        "it": Account(id: "it", name: "Itaú", type: .card, close: 25, due: 5, ord: 2),
        "xp": Account(id: "xp", name: "XP", type: .card, close: 15, due: 22, ord: 3),
    ]
    b.put(Tx(id: "s-cc", kind: .start, acc: "cc", v: freeCash, date: "2026-01-01"))
    b.put(Tx(id: "s-nu", kind: .start, acc: "nu", v: 90_000, date: "2026-01-02"))
    b.put(Tx(id: "s-it", kind: .start, acc: "it", v: 60_000, date: "2025-12-10", inv: "2025-12"))
    b.put(Tx(id: "s-xp", kind: .start, acc: "xp", v: 45_000, date: "2026-01-03"))

    for i in 0..<44 {
        let id = String(format: "p%02d", i)
        let goal: Goal? = switch i % 4 {
        case 0: Goal(t: .month, v: 12_000 + i * 500, since: "2026-01")
        case 1: Goal(t: .refill, v: 15_000 + i * 300, since: "2026-01")
        case 2: Goal(t: .by, v: 120_000, by: i % 8 == 2 ? "2026-01" : "2026-09", since: "2026-01")
        default: Goal(t: .month, v: 10_000, since: "2026-01", cap: 80_000)
        }
        b.cats[id] = Pot(id: id, name: "Pote \(i)", ord: Double(i), target: goal, essential: i < 4)
    }

    // Empréstimo no pote p04
    b.loans["loan1"] = Loan(id: "loan1", name: "Financiamento", cat: "p04", parcel: 25_000, left: 12, day: 12, since: "2026-01-01")

    // Agendados com vencimentos diferentes
    b.recs["r1"] = Recurring(id: "r1", tx: Tx(acc: "cc", cat: "p05", v: 30_000), freq: .month, next: "2026-01-15")
    b.recs["r2"] = Recurring(id: "r2", tx: Tx(acc: "cc", cat: "p06", v: 20_000), freq: .month, next: "2026-01-20")
    b.recs["r3"] = Recurring(id: "r3", tx: Tx(acc: "cc", cat: "p07", v: 18_000), freq: .month, next: "2026-01-25")

    // Estouro em conta (overCash) e em múltiplos cartões (overCard) + estorno no cartão
    b.put(Tx(id: "cash-over", kind: .expense, acc: "cc", cat: "p08", v: 14_000, date: "2026-01-04"))
    b.put(Tx(id: "card-over-1", kind: .expense, acc: "nu", cat: "p09", v: 22_000, date: "2026-01-04"))
    b.put(Tx(id: "card-over-2", kind: .expense, acc: "it", cat: "p09", v: 18_000, date: "2026-01-05"))
    b.put(Tx(id: "card-ref-1", kind: .refund, acc: "nu", cat: "p10", v: 9_000, date: "2026-01-05"))
    b.put(Tx(id: "card-buy-share", kind: .expense, acc: "xp", cat: "p11", v: 20_000, date: "2026-01-04", share: 10_000, who: "Ana"))
    b.put(Tx(id: "card-ref-share", kind: .refund, acc: "xp", cat: "p11", v: 8_000, date: "2026-01-05", share: 5_000, who: "Ana"))

    return b
}

@Test("autoAssign incremental: 44 potes executa Engine.compute uma única vez e produz saída idêntica")
func largeBudgetParityAndComputeCount() {
    let b = largeBudget()
    let inc = measureCompute { Engine.autoAssign(b, "2026-01", today: "2026-01-06") }
    let ref = measureCompute { referenceAutoAssign(b, "2026-01", today: "2026-01-06") }

    #expect(inc.result == ref.result)
    #expect(inc.computeCalls == 1)
    #expect(ref.computeCalls >= 40)
}

@Test("autoAssign incremental: dinheiro curto e teto within preservam ordem e cortes exatos")
func withinCapsAndShortCashParity() {
    let b = largeBudget(freeCash: 350_000)
    var within: [String: Int] = [:]
    for i in 0..<44 { within[String(format: "p%02d", i)] = 15_000 }
    within[cardKey("nu")] = 40_000
    within[cardKey("it")] = 50_000
    within[cardKey("xp")] = 25_000

    let incShort = measureCompute { Engine.autoAssign(b, "2026-01", today: "2026-01-06") }
    let refShort = measureCompute { referenceAutoAssign(b, "2026-01", today: "2026-01-06") }
    #expect(incShort.result == refShort.result)
    #expect(incShort.computeCalls == 1)

    let incWithin = measureCompute { Engine.autoAssign(b, "2026-01", today: "2026-01-06", within: within) }
    let refWithin = measureCompute { referenceAutoAssign(b, "2026-01", today: "2026-01-06", within: within) }
    #expect(incWithin.result == refWithin.result)
    #expect(incWithin.computeCalls == 1)

    // Com sobra de dinheiro, `within` também distribui o planejado além do que as metas pediriam.
    let rich = largeBudget(freeCash: 8_000_000)
    var extraWithin = within
    extraWithin["p43"] = 99_000
    let incRich = measureCompute { Engine.autoAssign(rich, "2026-01", today: "2026-01-06", within: extraWithin) }
    let refRich = measureCompute { referenceAutoAssign(rich, "2026-01", today: "2026-01-06", within: extraWithin) }
    #expect(incRich.result == refRich.result)
    #expect(incRich.computeCalls == 1)
}

@Test("autoAssign incremental: estorno de cartão (próprio e dividido no mês e em mês futuro)")
func cardRefundsAndFutureRefundTheirsParity() {
    // Caso 1: estorno no mês atual libera reserva do cartão quando o cartão ou outro pote recebe dinheiro.
    var b1 = mk([
        start(100_000),
        buy("nu", "mer", 30_000, "2026-01-03"),
        buy("nu", "laz", 15_000, "2026-01-04", kind: .refund),
        Tx(kind: .refund, acc: "nu", cat: "laz", v: 10_000, date: "2026-01-05", share: 10_000, who: "João"),
    ], [:], [
        Pot(id: "extra", name: "Extra", ord: 2, target: Goal(t: .month, v: 90_000, since: "2026-01")),
    ])
    b1.cats["mer"]?.target = Goal(t: .month, v: 30_000, since: "2026-01")

    let inc1 = measureCompute { Engine.autoAssign(b1, "2026-01", today: "2026-01-06") }
    let ref1 = measureCompute { referenceAutoAssign(b1, "2026-01", today: "2026-01-06") }
    #expect(inc1.result == ref1.result)
    #expect(inc1.computeCalls == 1)

    // Caso 2: estorno dividido (`refundTheirs`) em mês futuro altera `income` futuro quando o mês atual aumenta o carry do cartão.
    var b2 = mk([
        start(80_000),
        start(50_000, "nu", "2026-01-02"),
        Tx(kind: .refund, acc: "nu", cat: "laz", v: 20_000, date: "2026-02-05", share: 20_000, who: "Maria"),
    ], ["2026-02": ["mer": 30_000]], [
        Pot(id: "extra", name: "Extra", ord: 2, target: Goal(t: .month, v: 60_000, since: "2026-01")),
    ])
    b2.cats["mer"]?.target = Goal(t: .month, v: 25_000, since: "2026-01")

    let inc2 = measureCompute { Engine.autoAssign(b2, "2026-01", today: "2026-01-06") }
    let ref2 = measureCompute { referenceAutoAssign(b2, "2026-01", today: "2026-01-06") }
    #expect(inc2.result == ref2.result)
    #expect(inc2.computeCalls == 1)
}

@Test("autoAssign incremental: paridade em 80 cenários aleatórios com múltiplos cartões, estornos e metas")
func randomParityFuzz() {
    var seed = 42
    func r(_ n: Int) -> Int { seed = seed * 48271 % 2_147_483_647; return seed % n }

    for k in 0..<80 {
        var b = Budget()
        b.accounts = [
            "cc": Account(id: "cc", name: "Conta", type: .cash, ord: 0),
            "nu": Account(id: "nu", name: "Nubank", type: .card, close: 3, due: 10, ord: 1),
            "it": Account(id: "it", name: "Itaú", type: .card, close: 25, due: 5, ord: 2),
        ]
        b.put(Tx(id: "s0", kind: .start, acc: "cc", v: r(250_000), date: "2026-01-01"))
        if r(2) == 0 { b.put(Tx(id: "s1", kind: .start, acc: "nu", v: r(80_000), date: "2026-01-02")) }
        if r(2) == 0 { b.put(Tx(id: "s2", kind: .start, acc: "it", v: r(60_000), date: "2025-12-10", inv: "2025-12")) }

        let potIds = ["p0", "p1", "p2", "p3", "p4", "p5"]
        for (i, id) in potIds.enumerated() {
            let goal: Goal? = switch r(4) {
            case 0: Goal(t: .month, v: 5_000 + r(30_000), since: "2026-01")
            case 1: Goal(t: .refill, v: 5_000 + r(30_000), since: "2026-01")
            case 2: Goal(t: .by, v: 30_000 + r(90_000), by: r(2) == 0 ? "2026-01" : "2026-06", since: "2026-01")
            default: nil
            }
            b.cats[id] = Pot(id: id, name: id, ord: Double(i), target: goal, essential: r(4) == 0)
        }

        for i in 0..<14 {
            let cat = potIds[r(potIds.count)]
            let card = r(2) == 0 ? "nu" : "it"
            let v = 1_000 + r(25_000)
            let day = String(format: "2026-01-%02d", 1 + r(9))
            switch r(6) {
            case 0: b.put(Tx(id: "t\(i)", kind: .expense, acc: "cc", cat: cat, v: v, date: day))
            case 1: b.put(Tx(id: "t\(i)", kind: .expense, acc: card, cat: cat, v: v, date: day))
            case 2: b.put(Tx(id: "t\(i)", kind: .refund, acc: card, cat: cat, v: v, date: day))
            case 3: b.put(Tx(id: "t\(i)", kind: .expense, acc: card, cat: cat, v: v, date: day, share: r(v + 1), who: "Ana"))
            case 4: b.put(Tx(id: "t\(i)", kind: .refund, acc: card, cat: cat, v: v, date: r(3) == 0 ? "2026-02-05" : day, share: r(v + 1), who: "Ana"))
            default: b.put(Tx(id: "t\(i)", kind: .transfer, acc: "cc", to: card, v: min(v, 10_000), date: day))
            }
        }

        if r(2) == 0 {
            b.assigned["2026-02"] = ["p0": r(20_000)]
        }

        let useWithin = r(3) == 0
        var within: [String: Int]? = nil
        if useWithin {
            var w: [String: Int] = [:]
            for id in potIds { w[id] = r(35_000) }
            w[cardKey("nu")] = r(40_000)
            w[cardKey("it")] = r(40_000)
            within = w
        }

        let inc = measureCompute { Engine.autoAssign(b, "2026-01", today: "2026-01-10", within: within) }
        let ref = measureCompute { referenceAutoAssign(b, "2026-01", today: "2026-01-10", within: within) }
        #expect(inc.result == ref.result, "caso aleatório \(k)")
        #expect(inc.computeCalls == 1, "caso aleatório \(k)")
    }
}
