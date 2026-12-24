// Os mesmos casos de tests/engine.test.js.
import Foundation
import Testing
@testable import AlexmoneyCore

let accounts = [
    "cc": Account(id: "cc", name: "Conta", type: .cash),
    "nu": Account(id: "nu", name: "Nubank", type: .card, close: 3, due: 10),
    "it": Account(id: "it", name: "Itaú", type: .card, close: 25, due: 5),
]
func mk(_ txs: [Tx], _ assigned: [String: [String: Int]] = [:], _ cats: [Pot] = []) -> Budget {
    var b = Budget()
    b.accounts = accounts; b.assigned = assigned
    for c in [Pot(id: "mer", name: "Mercado"), Pot(id: "laz", name: "Lazer", ord: 1)] + cats { b.cats[c.id] = c }
    for (i, t) in txs.enumerated() { var t = t; t.id = "t\(1000 + i)"; b.put(t) }
    return b
}
func start(_ v: Int, _ acc: String = "cc", _ date: String = "2026-01-01") -> Tx { Tx(kind: .start, acc: acc, v: v, date: date) }
func buy(_ acc: String, _ cat: String?, _ v: Int, _ date: String, n: Int = 1, first: Int = 1, kind: TxKind = .expense, clr: Bool = false) -> Tx {
    Tx(kind: kind, acc: acc, cat: cat, v: v, date: date, n: n, first: first, clr: clr)
}
func pay(_ to: String, _ v: Int, _ date: String) -> Tx { Tx(kind: .transfer, acc: "cc", to: to, v: v, date: date) }
func income(_ v: Int, _ date: String, tax: Int = 0, _ taxCat: String? = nil) -> Tx { Tx(kind: .income, acc: "cc", v: v, date: date, tax: tax, taxCat: taxCat) }
func at(_ b: Budget, _ m: String) -> MonthResult { Engine.compute(b, until: m).months[m]! }
func map(_ p: [Allocation]) -> [String: Int] { Dictionary(uniqueKeysWithValues: p.map { ($0.key, $0.value) }) }

@Test("datas: ida e volta, bissexto e viradas")
func dates() {
    for n in stride(from: Dates.number("2019-12-30"), to: Dates.number("2033-01-03"), by: 1) { #expect(Dates.number(Dates.from(number: n)) == n) }
    #expect(Dates.number("1970-01-01") == 0)
    #expect(Dates.from(number: Dates.number("2028-02-28") + 1) == "2028-02-29")
    #expect(Dates.add("2026-01", -1) == "2025-12")
    #expect(Dates.add("2026-12", 1) == "2027-01")
    #expect(Dates.add("2026-01", -13) == "2024-12")
    #expect(!Dates.isDate("2026-02-30"))
    #expect(!Dates.isDate("2026-1-05"))
    #expect(Dates.isMonth("2026-12"))
    #expect(!Dates.isMonth("2026-13"))
}

@Test("gasto com dinheiro sai do pote; o saldo passa para o mês seguinte")
func cashSpend() {
    let b = mk([start(100_000), buy("cc", "mer", 30_000, "2026-01-10")], ["2026-01": ["mer": 50_000]])
    #expect(at(b, "2026-01").rta == 50_000)
    #expect(at(b, "2026-02").cats["mer"]?.avail == 20_000)
    #expect(at(b, "2026-02").rta == 50_000)
}

@Test("estouro com dinheiro zera o pote e é descontado do mês seguinte")
func overspendCash() {
    let b = mk([start(100_000), buy("cc", "mer", 60_000, "2026-01-10")], ["2026-01": ["mer": 50_000]])
    #expect(at(b, "2026-01").cats["mer"]?.overCash == 10_000)
    #expect(at(b, "2026-01").rta == 50_000)
    #expect(at(b, "2026-02").rta == 40_000)
    #expect(at(b, "2026-02").cats["mer"]?.avail ?? 0 == 0)
}

@Test("cartão: com dinheiro no pote o valor vai para a fatura; o estouro vira dívida")
func card() {
    var m = at(mk([start(100_000), buy("nu", "mer", 7_000, "2026-01-10")], ["2026-01": ["mer": 10_000]]), "2026-01")
    #expect(m.cats["mer"]?.avail == 3_000)
    #expect(m.cats["card:nu"]?.avail == 7_000)
    #expect(m.cash == 100_000)
    let over = mk([start(100_000), buy("nu", "mer", 15_000, "2026-01-10")], ["2026-01": ["mer": 10_000]])
    m = at(over, "2026-01")
    #expect(m.cats["mer"]?.overCard == 5_000)
    #expect(m.cats["mer"]?.overCash == 0)
    #expect(m.cats["card:nu"]?.avail == 10_000)
    #expect(at(over, "2026-02").rta == 90_000)
}

@Test("estouro misto e estorno")
func mixedAndRefund() {
    let c = at(mk([start(100_000), buy("nu", "mer", 4_000, "2026-01-09"), buy("cc", "mer", 6_000, "2026-01-10")], ["2026-01": ["mer": 5_000]]), "2026-01").cats["mer"]
    #expect(c?.overCash == 1_000)
    #expect(c?.overCard == 4_000)
    let m = at(mk([start(100_000), buy("nu", "mer", 7_000, "2026-01-10"), buy("nu", "mer", 2_000, "2026-01-12", kind: .refund)], ["2026-01": ["mer": 10_000]]), "2026-01")
    #expect(m.cats["mer"]?.avail == 5_000)
    #expect(m.cats["card:nu"]?.avail == 5_000)
}

@Test("pagar a fatura não é gasto; pagar mais que o separado estoura a reserva")
func payInvoice() {
    let b = mk([start(100_000), buy("nu", "mer", 7_000, "2026-01-02"), pay("nu", 7_000, "2026-01-10")], ["2026-01": ["mer": 7_000]])
    #expect(at(b, "2026-01").cats["card:nu"]?.avail == 0)
    #expect(at(b, "2026-02").rta == 93_000)
    let over = mk([start(100_000), start(9_000, "nu"), pay("nu", 9_000, "2026-01-10")])
    #expect(at(over, "2026-01").cats["card:nu"]?.overCash == 9_000)
    #expect(at(over, "2026-02").rta == 91_000)
}

@Test("12x ocupa uma parcela por mês e uma fatura por mês")
func installments() {
    let b = mk([start(1_000_000), buy("nu", "laz", 120_000, "2026-01-10", n: 12)], ["2026-01": ["laz": 10_000]])
    #expect(at(b, "2026-01").cats["laz"]?.avail == 0)
    #expect(at(b, "2026-01").cats["card:nu"]?.avail == 10_000)
    #expect(at(b, "2026-02").cats["laz"]?.avail == -10_000)
    let l = Engine.invoices(b, "nu", today: "2026-01-15").list
    #expect(l.count == 12 && l.first?.inv == "2026-02" && l.last?.inv == "2027-01" && l.allSatisfy { $0.total == 10_000 })
    #expect(Engine.parcels(10_000, 3) == [3334, 3333, 3333])
    let e = Engine.expand(buy("nu", "laz", 100_000, "2026-01-31", n: 10, first: 8), accounts)
    #expect(e.map(\.k) == [8, 9, 10])
    #expect(e.map(\.date) == ["2026-01-31", "2026-02-28", "2026-03-31"])
}

@Test("fatura certa conforme fechamento e vencimento")
func invoiceMonth() {
    let nu = accounts["nu"]!, it = accounts["it"]!
    #expect(Engine.invoiceOf(nu, "2026-01-02") == "2026-01")
    #expect(Engine.invoiceOf(nu, "2026-01-03") == "2026-02")
    #expect(Engine.invoiceOf(it, "2026-01-24") == "2026-02")
    #expect(Engine.invoiceOf(it, "2026-01-25") == "2026-03")
    #expect(Engine.closeDate(it, "2026-02") == "2026-01-25")
    #expect(Engine.invoiceOf(it, "2026-12-26") == "2027-02")
    #expect(Engine.invoiceOf(Account(name: "x", type: .card, close: 31, due: 10), "2026-02-28") == "2026-04")
}

@Test("pagamento parcial soma na próxima; separado e falta")
func cardStatus() {
    let b = mk([start(500_000), buy("nu", "mer", 100_000, "2026-01-02"), pay("nu", 40_000, "2026-01-10"), buy("nu", "mer", 20_000, "2026-01-20")])
    let s = Engine.cardStatus(b, Engine.compute(b, until: "2026-01"), "nu", today: "2026-01-21")!
    #expect(s.rolled == 60_000)
    #expect(s.next.inv == "2026-02")
    #expect(s.toPay == 80_000)
    let c = mk([start(500_000), buy("nu", "mer", 30_000, "2026-01-10")], ["2026-01": ["mer": 10_000, "card:nu": 5_000]])
    let t = Engine.cardStatus(c, Engine.compute(c, until: "2026-01"), "nu", today: "2026-01-15")!
    #expect(t.toPay == 30_000)
    #expect(t.set == 15_000)
    #expect(t.missing == 15_000)
}

@Test("renda PJ e distribuição em mês futuro")
func incomeAndFuture() {
    let m = at(mk([income(1_000_000, "2026-01-05", tax: 100_000, "imp")]), "2026-01")
    #expect(m.rta == 900_000)
    #expect(m.cats["imp"]?.avail == 100_000)
    #expect(m.cash == 1_000_000)
    var b = mk([start(100_000)], ["2026-01": ["mer": 20_000], "2026-02": ["mer": 30_000]])
    #expect(Engine.free(Engine.compute(b, until: "2026-03"), "2026-01") == 50_000)
    b.put(income(25_000, "2026-02-05"))
    #expect(Engine.free(Engine.compute(b, until: "2026-03"), "2026-01") == 75_000)
}

@Test("metas")
func goals() {
    func need(_ t: GoalKind, _ v: Int, _ m: String, by: String? = nil, rep: Int? = nil, _ a: [String: [String: Int]] = [:], _ extra: [Tx] = []) -> Int {
        let c = Pot(id: "mer", name: "", target: Goal(t: t, v: v, by: by, rep: rep, since: "2026-01"))
        return Engine.targetNeed(c, Engine.compute(mk([start(1_000_000)] + extra, a), until: m), m).need
    }
    #expect(need(.month, 10_000, "2026-02", ["2026-01": ["mer": 10_000]]) == 10_000)
    #expect(need(.refill, 10_000, "2026-02", ["2026-01": ["mer": 7_000]]) == 3_000)
    #expect(need(.by, 120_000, "2026-01", by: "2026-12") == 10_000)
    #expect(need(.by, 120_000, "2026-03", by: "2026-12", ["2026-01": ["mer": 10_000]]) == 11_000)
    #expect(need(.by, 120_000, "2026-06", by: "2026-12", ["2026-01": ["mer": 120_000]], [buy("cc", "mer", 50_000, "2026-03-01")]) == 0)
    #expect(need(.by, 120_000, "2026-03", by: "2026-02", rep: 12, ["2026-01": ["mer": 120_000]], [buy("cc", "mer", 120_000, "2026-02-01")]) == 10_000)
    // Em mês futuro a sobra de agora não conta.
    let b = mk([start(100_000)], ["2026-01": ["mer": 7_000]]), c = Pot(id: "mer", name: "", target: Goal(t: .refill, v: 10_000, since: "2026-01"))
    #expect(Engine.targetNeed(c, Engine.compute(b, until: "2026-02"), "2026-02", current: "2026-01").need == 10_000)
}

@Test("distribuição automática respeita prioridade e nunca passa do livre")
func auto() {
    let b = mk([start(30_000), buy("cc", "laz", 5_000, "2026-01-05"), start(15_000, "nu", "2026-01-02")], [:],
               [Pot(id: "mer", name: "Mercado", target: Goal(t: .month, v: 50_000, since: "2026-01"))])
    #expect(Engine.autoAssign(b, "2026-01", today: "2026-01-06") == [Allocation("laz", 5_000), Allocation("card:nu", 15_000), Allocation("mer", 10_000)])
}

@Test("empréstimo: saldo pela tabela Price; editar não desconta duas vezes")
func loan() throws {
    var b = mk([buy("cc", "fin", 50_000, "2026-01-10")])
    var l = Loan(id: "l", name: "Carro", cat: "fin", parcel: 50_000, left: 13, rate: 1, since: "2026-01-01")
    #expect(Engine.loanStatus(b, l).left == 12)
    #expect(Engine.loanStatus(b, l).balance == 562_754)
    b.loans["l"] = l
    try b.saveLoan(id: "l", name: "Carro", parcel: 50_000, left: 10, rate: 1, day: 1, today: "2026-01-20")
    #expect(Engine.loanStatus(b, b.loans["l"]!).left == 10)
    l.rate = 0
    #expect(Engine.loanStatus(b, l).balance == 600_000)
}

@Test("o dinheiro sempre fecha: 400 históricos aleatórios")
func invariant() {
    var seed = 7
    func r(_ n: Int) -> Int { seed = seed * 48271 % 2_147_483_647; return seed % n }
    for k in 0..<400 {
        var txs = [start(r(900_000))], assigned: [String: [String: Int]] = [:]
        func date() -> String { "2026-\(pad(1 + r(6)))-\(pad(1 + r(28)))" }
        for _ in 0..<25 {
            let cat = ["mer", "laz", nil][r(3)], card = ["nu", "it"][r(2)], v = 1 + r(60_000)
            switch r(7) {
            case 0: txs.append(buy("cc", cat, v, date()))
            case 1: txs.append(buy(card, cat, v, date(), n: 1 + r(10)))
            case 2: txs.append(buy(card, cat, v, date(), kind: .refund))
            case 3: txs.append(buy("cc", cat, v, date(), kind: .refund))
            case 4: txs.append(pay(card, v, date()))
            case 5: txs.append(income(v, date(), tax: v >> 3, "laz"))
            default: txs.append(Tx(kind: .adjust, acc: ["cc", "nu"][r(2)], v: r(2000) - 1000, date: date()))
            }
        }
        for _ in 0..<10 { assigned["2026-0\(1 + r(7))", default: [:]][["mer", "laz", "card:nu", "card:it"][r(4)]] = r(40_000) - 8_000 }
        let b = mk(txs, assigned), calc = Engine.compute(b, until: "2026-12")
        for m in calc.months.values {
            let pots: Int = m.cats.values.map(\.avail).reduce(0, +), total: Int = m.rta + pots + m.overCard
            #expect(total == m.cash, "caso \(k), mês \(m.month)")
        }
        #expect(calc.months["2026-12"]?.cash == Engine.accountBalance(b, "cc"))
        for c in ["nu", "it"] {      // toda compra aparece em alguma fatura, e pagamentos nunca somem
            let i = Engine.invoices(b, c, today: "2026-06-15")
            let open: Int = i.list.map(\.open).reduce(0, +) - i.credit
            let total: Int = i.list.map(\.total).reduce(0, +), paid: Int = txs.filter { $0.to == c }.map(\.v).reduce(0, +)
            #expect(open == total - paid)
        }
    }
}

@Test("compra dividida: cada parte no seu pote, com parcelas")
func split() {
    var t = buy("nu", nil, 30_000, "2026-01-10", n: 2)
    t.split = [SplitPart(cat: "mer", v: 20_000), SplitPart(cat: "laz", v: 10_000)]
    let b = mk([start(100_000), t])
    #expect(at(b, "2026-01").cats["mer"]?.spent == 10_000)
    #expect(at(b, "2026-01").cats["laz"]?.spent == 5_000)
    #expect(at(b, "2026-02").cats["mer"]?.spent == 10_000)
    #expect(Engine.invoices(b, "nu", today: "2026-01-15").list[0].total == 15_000)
}

@Test("agendados: vencem uma vez por data, respeitam o fim do mês e contam no que falta")
func scheduled() throws {
    var b = mk([start(100_000)])
    b.recs["a"] = Recurring(id: "a", tx: Tx(acc: "cc", cat: "mer", v: 5_000), freq: .month, day: 31, next: "2026-01-31")
    #expect(Engine.upcoming(b, "2026-01", today: "2026-01-10") == ["mer": 5_000])
    #expect(map(Engine.autoAssign(b, "2026-01", today: "2026-01-10")) == ["mer": 5_000])
    let posted = Engine.postDue(&b, today: "2026-03-05")
    #expect(posted == 2)
    #expect(b.recs["a"]?.next == "2026-03-31")
    #expect(b.tx["r-a-2026-01-31"]?.v == 5_000)
    #expect(b.tx["r-a-2026-02-28"] != nil)
    let again = Engine.postDue(&b, today: "2026-03-05")
    #expect(again == 0)
    #expect(Engine.nextDate(.week, after: "2026-12-28") == "2027-01-04")
    try b.schedule(Tx(kind: .income, acc: "cc", v: 900, date: "2026-03-05"), .month, today: "2026-03-05")
    #expect(b.tx.values.contains { $0.kind == .income && $0.date == "2026-03-05" })
}

@Test("adiar a meta; distribuir como no mês passado, pelo gasto, zerar")
func assignModes() {
    let b = mk([start(100_000), buy("cc", "mer", 3_000, "2026-01-10")], ["2026-01": ["mer": 8_000], "2026-02": ["laz": 100]]), calc = Engine.compute(b, until: "2026-02")
    #expect(Engine.targetNeed(Pot(id: "mer", name: "", target: Goal(t: .month, v: 9_000, since: "2026-01"), snooze: "2026-02"), calc, "2026-02").need == 0)
    #expect(map(Engine.assignLike(b, calc, "2026-02", .last)) == ["mer": 8_000, "laz": -100])
    #expect(map(Engine.assignLike(b, calc, "2026-02", .spent)) == ["mer": 3_000, "laz": -100])
    #expect(map(Engine.assignLike(b, calc, "2026-02", .zero)) == ["laz": -100])
}

@Test("contas no campo, saldo conferido, idade do dinheiro e relatório")
func misc() {
    #expect(["+50", "-20", "100+50", "1200/12", "10*3", "", "x"].map { Engine.mathAmount($0, current: 1000) } == [6000, -1000, 15_000, 10_000, 3000, 0, nil])
    #expect(Engine.mathAmount("-5", current: -1000) == -500)
    #expect(Engine.mathAmount("1.200,50", current: 0) == 120_050)
    let b = mk([start(10_000), buy("cc", "mer", 2_000, "2026-01-11", clr: true), buy("cc", "mer", 1_000, "2026-01-21"), income(7_000, "2026-01-05")])
    #expect(Engine.clearedBalance(b, "cc") == 8_000)
    #expect(Engine.moneyAge(b) == 15)
    let r = Engine.report(Engine.compute(b, until: "2026-01"), ["2026-01"])
    #expect(r.cats == ["mer": 3_000])
    #expect(r.flow[0].income == 7_000)
    #expect(r.flow[0].out == 3_000)
}

@Test("cópia: ida e volta sem perda, itens apagados e arquivo inválido")
func backup() throws {
    let demo = Seed.demo(today: "2026-01-20")
    #expect(try Backup.load(Backup.encode(demo, today: "2026-01-20")) == demo)
    let web = #"{"app":"alexmoney","date":"2026-01-20","docs":{"base":{"v":1,"settings":{"taxPct":15,"taxCat":"imp"},"groups":["Casa"],"cats":{"mer":{"name":"Mercado","group":"Casa","ord":0.01,"target":null},"old":null},"accounts":{"c":{"name":"Nu","type":"card","close":3,"due":10,"ord":0}}},"m-2026-01":{"assigned":{"mer":500},"tx":{"a":null,"b":{"kind":"expense","acc":"c","cat":"mer","v":900,"date":"2026-01-02","desc":"x","n":1}}},"m-2026-02":{"tx":{"a":{"kind":"expense","acc":"c","v":100,"date":"2026-02-02"}}}}}"#
    var b = Budget()
    b.cats["old"] = Pot(id: "old", name: "x"); b.cats["mine"] = Pot(id: "mine", name: "y")
    try Backup(Data(web.utf8)).apply(to: &b)
    #expect(Set(b.cats.keys) == ["mer", "mine"])
    #expect(b.tx["a"]?.v == 100)
    #expect(b.tx["b"]?.cat == "mer")
    #expect(b.assigned["2026-01"] == ["mer": 500])
    for bad in ["", "{}", #"{"app":"outro","docs":{"base":{"cats":{}}}}"#, #"{"app":"alexmoney","docs":{"base":{"cats":{}},"x":{}}}"#,
                #"{"app":"alexmoney","docs":{"base":{"cats":{}},"m-2026-01":{"tx":{"a":{"kind":"expense","v":1,"date":"ontem"}}}}}"#] {
        #expect(throws: BackupError.self) { try Backup(Data(bad.utf8)) }
    }
}

@Test("mover potes, parcelar fatura, remover pote e validações")
func actions() throws {
    var b = Seed.starter()
    b.moveCategories(["laz"], to: "Casa", before: "con")
    #expect(b.catList.filter { $0.group == "Casa" }.map(\.id) == ["alu", "laz", "con", "cas"])
    b.moveCategories(["laz"], to: "Pessoal", before: nil)
    #expect(b.catList.filter { $0.group == "Pessoal" }.map(\.id) == ["rou", "ass", "pre", "laz"])
    b.accounts = accounts
    b.put(buy("nu", "mer", 60_000, "2026-01-10"))
    let s = Engine.cardStatus(b, Engine.compute(b, until: "2026-01"), "nu", today: "2026-01-15")!
    try b.refinance(card: "nu", value: 60_000, parcels: 3, parcel: 22_000, status: s, today: "2026-01-15")
    #expect(Engine.invoices(b, "nu", today: "2026-01-15").list.map(\.total) == [0, 22_000, 22_000, 22_000])
    let used = try b.removeCategory("mer", available: 0), unused = try b.removeCategory("via", available: 0)
    #expect(used)
    #expect(b.cats["mer"]?.hidden == true)
    #expect(!unused)
    #expect(b.cats["via"] == nil)
    #expect(throws: Invalid.self) { try b.validate(income(100, "2026-02-01"), today: "2026-01-15") }
    #expect(throws: Invalid.self) { try b.validate(buy("nu", "mer", 0, "2026-01-10"), today: "2026-01-15") }
}

@Test("cartão: fatura coberta ainda mostra a dívida sem dinheiro separado")
func bareDebt() {
    var old = start(100_000, "nu", "2026-01-04")
    old.inv = "2026-02"
    let b = mk([start(300_000), old, buy("nu", "mer", 100_000, "2026-02-05")], ["2026-02": ["mer": 100_000]])
    let s = Engine.cardStatus(b, Engine.compute(b, until: "2026-02"), "nu", today: "2026-02-06")!
    #expect(([s.toPay, s.set, s.missing, s.bare] as [Int]) == [100_000, 100_000, 0, 100_000])
    #expect(map(Engine.autoAssign(b, "2026-02", today: "2026-02-06")) == ["card:nu": 100_000])
}

@Test("data futura: entra uma vez, com parcelas e divisão, e sai da lista")
func once() throws {
    var b = mk([start(100_000)]), t = buy("nu", nil, 20_000, "2026-01-20", n: 2)
    t.split = [SplitPart(cat: "mer", v: 12_000), SplitPart(cat: "laz", v: 8_000)]
    #expect(throws: Invalid.self) { try b.validate(t, today: "2026-01-10") }
    try b.schedule(t, .once, today: "2026-01-10")
    #expect(b.tx.count == 1 && b.recs.count == 1)
    #expect(Engine.upcoming(b, "2026-01", today: "2026-01-10") == ["mer": 6_000, "laz": 4_000])
    #expect(Engine.upcoming(b, "2026-02", today: "2026-01-10") == ["mer": 6_000, "laz": 4_000])
    #expect(try Backup.load(Backup.encode(b, today: "2026-01-10")) == b)
    let posted = Engine.postDue(&b, today: "2026-03-01")
    #expect(posted == 1 && b.recs.isEmpty)
    #expect(b.tx.values.contains { $0.n == 2 && $0.split?.count == 2 && $0.date == "2026-01-20" })
}

@Test("estorno de compra parcelada não mexe no dinheiro livre")
func refundInstallments() {
    var b = mk([start(300_000), buy("nu", "laz", 120_000, "2026-01-05", n: 12)], ["2026-01": ["laz": 10_000], "2026-02": ["laz": 10_000]])
    let r = Engine.refund(of: b.tx["t1001"]!, accounts, today: "2026-02-05")
    #expect(([r.v, r.n, r.first] as [Int]) == [120_000, 12, 2])
    b.put(r)
    for m in ["2026-02", "2026-03", "2026-12"] {
        let x = at(b, m)
        #expect(([x.cats["laz"]!.avail, x.cats["card:nu"]!.avail, x.rta] as [Int]) == [20_000, 0, 280_000])
    }
    let i = Engine.invoices(b, "nu", today: "2026-02-06")
    #expect(i.list.map(\.open).reduce(0, +) - i.credit == 0)
    #expect(i.list.first { $0.total < 0 }?.items.count == 2)
    var t = buy("nu", nil, 100_000, "2026-01-10", n: 10, first: 8)
    t.split = [SplitPart(cat: "mer", v: 60_000), SplitPart(cat: "laz", v: 40_000)]
    let p = Engine.refund(of: t, accounts, today: "2026-02-10")
    #expect(([p.v, p.n, p.first] as [Int]) == [30_000, 3, 2])
    #expect(p.split == [SplitPart(cat: "mer", v: 18_000), SplitPart(cat: "laz", v: 12_000)])
    #expect(t.lacksPot == false && buy("cc", nil, 1, "2026-01-01", kind: .refund).lacksPot && !start(1).lacksPot)
}

@Test("empréstimo: conta pelo valor pago, inclusive em compra dividida")
func loanByValue() {
    let l = Loan(cat: "fin", parcel: 50_000, left: 12, since: "2026-01-01")
    func left(_ t: Tx...) -> Int { Engine.loanStatus(mk(t), l).left }
    #expect(left(buy("cc", "fin", 1_000, "2026-01-10")) == 12)
    #expect(left(buy("cc", "fin", 48_000, "2026-01-10"), buy("cc", "fin", 51_000, "2026-02-10")) == 10)
    #expect(left(buy("cc", "fin", 25_000, "2026-01-10"), buy("cc", "fin", 25_000, "2026-01-20")) == 11)
    var s = buy("cc", nil, 60_000, "2026-01-10")
    s.split = [SplitPart(cat: "fin", v: 50_000), SplitPart(cat: "mer", v: 10_000)]
    #expect(left(s) == 11)
    #expect(left(buy("cc", "fin", 150_000, "2026-01-10")) == 9)
}

@Test("meta com data, falta do mês seguinte e ordem das contas")
func goalShortfallMath() {
    let b = mk([start(1_000_000), buy("cc", "laz", 60_000, "2026-02-05")], ["2026-01": ["laz": 60_000]]), calc = Engine.compute(b, until: "2026-06")
    func need(_ bal: Bool) -> Need { Engine.targetNeed(Pot(id: "laz", name: "", target: Goal(t: .by, v: 120_000, by: "2026-06", since: "2026-01", bal: bal)), calc, "2026-03") }
    #expect(need(false).need == 15_000 && need(false).used == 60_000)
    #expect(need(true).need == 30_000 && need(true).used == 0)
    let tx = [start(100_000), buy("cc", "mer", 30_000, "2026-01-05")]
    func hole(_ v: Int, _ t: [Tx]) -> Int { Engine.shortfall(Engine.compute(mk(t, ["2026-02": ["laz": v]]), until: "2026-04"), "2026-01") }
    #expect(hole(100_000, tx) == 30_000)
    #expect(hole(50_000, tx) == 0)
    #expect(hole(100_000, [tx[0]]) == 0)
    #expect(["100+50*2", "+50*2", "200-100/4", "2*3*4"].map { Engine.mathAmount($0, current: 1000) } == [20_000, 11_000, 17_500, 2_400])
}

@Test("resumo do mês: metas, falta, distribuído, gasto e próximos meses")
func monthSummary() {
    func goal(_ t: GoalKind, _ v: Int, _ by: String? = nil) -> Goal { Goal(t: t, v: v, by: by, since: "2026-01") }
    var b = mk([start(1_000_000), buy("nu", "mer", 60_000, "2026-01-04"), buy("cc", nil, 1_000, "2026-01-04"), start(20_000, "nu")],
               ["2026-01": ["mer": 20_000, "laz": 5_000], "2026-03": ["mer": 7_000]], [Pot(id: "via", name: "Viagem", ord: 2, target: goal(.by, 60_000, "2026-06"))])
    b.cats["mer"]?.target = goal(.month, 50_000); b.cats["laz"]?.target = goal(.refill, 30_000)
    let r = Engine.summary(b, Engine.compute(b, until: "2027-01"), "2026-01", today: "2026-01-05")
    #expect(([r.goals, r.missing, r.assigned, r.spent] as [Int]) == [90_000, 95_000, 25_000, 61_000])
    #expect(r.ahead == [Allocation("2026-03", 7_000)])
    #expect(map(Engine.autoAssign(b, "2026-01", today: "2026-01-05")).values.reduce(0, +) == r.missing)
}

@Test("observação do lançamento vai e volta na cópia")
func noteBackup() throws {
    var t = buy("cc", "mer", 100, "2026-01-10")
    t.note = "garantia até 2028"
    let b = mk([t]), back = try Backup.load(Backup.encode(b, today: "2026-01-10"))
    #expect(back.tx["t1000"]?.note == "garantia até 2028")
}
