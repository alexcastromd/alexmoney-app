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

@Test("a reserva cobre uma fatura de cada vez nos outros meses")
func coveredByMonth() {
    let b = mk([start(500_000), buy("nu", "mer", 90_000, "2026-01-02", n: 3)], ["2026-01": ["card:nu": 45_000]])
    let s = Engine.cardStatus(b, Engine.compute(b, until: "2026-04"), "nu", today: "2026-01-15")!
    let months = s.list.filter { $0.total > 0 }.map(\.inv)
    #expect(months.count == 3)
    #expect(months.map { s.covered($0, reserve: s.set) } == [30_000, 15_000, 0])
    let p = mk([start(500_000), buy("nu", "mer", 100_000, "2026-01-02"), pay("nu", 40_000, "2026-01-10")])
    let t = Engine.cardStatus(p, Engine.compute(p, until: "2026-03"), "nu", today: "2026-02-15")!
    let old = t.list.first { $0.total > 0 }!.inv
    #expect(old < t.next.inv && t.covered(old, reserve: 0) == 40_000)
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

@Test("empréstimo: conta parcelas pelo valor pago no mês")
func loanByValue() {
    let l = Loan(id: "l", name: "Faculdade", cat: "fin", parcel: 42_000, left: 10, since: "2026-01-01")
    func paid(_ t: Tx...) -> Int { l.left - Engine.loanStatus(mk(t), l).left }
    func p(_ v: Int, _ d: String = "2026-02-10", _ kind: TxKind = .expense) -> Tx { buy("cc", "fin", v, d, kind: kind) }
    #expect(paid(p(84_000)) == 2 && paid(p(42_000), p(1000)) == 1)
    #expect(paid(p(21_000), p(21_000, "2026-02-20")) == 1 && paid(p(43_500), p(43_500, "2026-03-10")) == 2)
    #expect(paid(p(42_000), p(42_000, "2026-02-12", .refund)) == 0 && paid(p(42_000, "2025-12-10")) == 0)
    var s = p(50_000)
    s.cat = nil
    s.split = [SplitPart(cat: "fin", v: 42_000), SplitPart(cat: "mer", v: 8000)]
    #expect(paid(s) == 1)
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
    #expect(["100+50*2", "200-100/2", "+10*2", "/2", "*3", "100/3*3"].map { Engine.mathAmount($0, current: 1000) } == [20_000, 15_000, 3000, 500, 3000, 10_000])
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

@Test("fatura coberta com dívida sem dinheiro separado")
func uncovered() {
    let b = mk([start(100_000), buy("nu", "mer", 100_000, "2026-01-02"), buy("nu", "laz", 100_000, "2026-01-04")], ["2026-01": ["mer": 100_000]])
    let c = Engine.cardStatus(b, Engine.compute(b, until: "2026-02"), "nu", today: "2026-01-05")!
    #expect(c.toPay == 100_000 && c.set == 100_000 && c.missing == 0 && c.uncovered == 100_000)
    let p = mk([start(100_000), buy("nu", "mer", 120_000, "2026-01-02", n: 12)], ["2026-01": ["mer": 10_000]])
    #expect(Engine.cardStatus(p, Engine.compute(p, until: "2026-02"), "nu", today: "2026-01-05")!.uncovered == 0)
}

@Test("empréstimo: amortizar tira o extra inteiro do saldo e encurta o prazo")
func loanExtra() {
    let l = Loan(id: "l", name: "Carro", cat: "fin", parcel: 100_000, left: 48, rate: 2, since: "2026-01-01")
    func st(_ t: Tx...) -> (left: Int, balance: Int) { Engine.loanStatus(mk(t), l) }
    #expect(st().left == 48 && st().balance == 3_067_312)
    let a = st(buy("cc", "fin", 1_100_000, "2026-01-10"))
    #expect(a.left == 27 && a.balance == 2_028_658)
    #expect(st(buy("cc", "fin", 200_000, "2026-02-10")).left == 46)
    #expect(st(buy("cc", "fin", 9_000_000, "2026-01-10")).balance == 0)
    let b = mk([buy("cc", "fin", 1_100_000, "2026-01-10")])
    #expect(Engine.loanTotal(b, l, left: 27) == 48)
    var e = l
    e.left = Engine.loanTotal(b, l, left: 20)
    #expect(Engine.loanStatus(b, e).left == 20)
}

@Test("pote da PJ: o imposto que entrou direto conta como distribuído")
func taxCounts() {
    var b = mk([income(1_000_000, "2026-01-05", tax: 100_000, "imp")], [:], [Pot(id: "imp", name: "Impostos", target: Goal(t: .month, v: 162_000, since: "2026-01"))])
    let calc = Engine.compute(b, until: "2026-02")
    #expect(Engine.targetNeed(b.cats["imp"]!, calc, "2026-01").need == 62_000)
    let g = Pot(id: "imp", name: "Impostos", target: Goal(t: .by, v: 300_000, by: "2026-03", since: "2026-01"))
    #expect(Engine.targetNeed(g, calc, "2026-01").need == 0)
    #expect(Engine.targetNeed(g, calc, "2026-02").need == 100_000)
    b.put(buy("cc", "imp", 90_000, "2025-12-10"))
    #expect(!Engine.assignLike(b, Engine.compute(b, until: "2026-02"), "2026-01", .spent).contains { $0.key == "imp" })
}

@Test("mudar o fechamento não mexe nas faturas já fechadas")
func pinned() {
    var b = mk([buy("nu", "mer", 1000, "2026-01-02"), buy("nu", "mer", 2000, "2026-01-05"), buy("nu", "mer", 3000, "2026-02-04")])
    var card = b.accounts["nu"]!
    #expect(Engine.pinInvoices(b, card, today: "2026-03-10").isEmpty)
    card.close = 1
    b.saveAccount(card, today: "2026-01-10")
    #expect(b.txList.map(\.inv) == ["2026-01", nil, nil] && b.accounts["nu"]?.close == 1)
}

@Test("dinheiro curto: essencial, depois o mínimo, depois o resto da fatura")
func essentialFirst() {
    var mer = Pot(id: "mer", name: "Mercado", target: Goal(t: .month, v: 60_000, since: "2026-01"), essential: true)
    var b = mk([start(200_000), start(180_000, "nu", "2026-01-02")], [:], [mer])
    func plan() -> [Allocation] { Engine.autoAssign(b, "2026-01", today: "2026-01-06") }
    func left() -> [LeftOut] {
        var s = b
        s.add(plan(), in: "2026-01")
        return Engine.leftOut(s, Engine.compute(s, until: "2027-01"), "2026-01", today: "2026-01-06")
    }
    #expect(plan() == [Allocation("mer", 60_000), Allocation("card:nu", 140_000)])
    #expect(left() == [LeftOut(key: "card:nu", value: 40_000)])
    b.tx["t1000"]?.v = 80_000                                  // nem o mínimo (27.000) cabe inteiro
    #expect(plan() == [Allocation("mer", 60_000), Allocation("card:nu", 20_000)])
    #expect(left() == [LeftOut(key: "card:nu", value: 160_000, minimum: 7_000)])
    // Sem marcar como essencial, o mercado espera a fatura.
    mer.essential = false; b.cats["mer"] = mer
    #expect(plan() == [Allocation("card:nu", 80_000)])
}

@Test("conta com data vem depois do mínimo e antes do resto da fatura; meta para mais tarde, depois")
func billsBeforeRestOfInvoice() {
    var b = mk([start(100_000), start(100_000, "nu", "2026-01-02")], [:], [
        Pot(id: "alu", name: "Aluguel", ord: 2), Pot(id: "via", name: "Viagem", ord: 3, target: Goal(t: .by, v: 120_000, by: "2026-12", since: "2026-01")),
    ])
    b.recs["r"] = Recurring(id: "r", tx: Tx(acc: "cc", cat: "alu", v: 50_000), freq: .month, next: "2026-01-20")
    #expect(Engine.autoAssign(b, "2026-01", today: "2026-01-06") == [Allocation("card:nu", 50_000), Allocation("alu", 50_000)])
    b.tx["t1000"]?.v = 160_000
    #expect(map(Engine.autoAssign(b, "2026-01", today: "2026-01-06")) == ["card:nu": 100_000, "alu": 50_000, "via": 10_000])
}

@Test("essencial vai e volta na cópia")
func essentialInBackup() throws {
    var b = mk([])
    b.cats["mer"]?.essential = true
    let data = try JSONEncoder().encode(b.cats["mer"]!)
    #expect(try JSONDecoder().decode(Pot.self, from: data).essential)
    #expect(try !JSONDecoder().decode(Pot.self, from: Data(#"{"name":"x"}"#.utf8)).essential)
}

@Test("distribuir na ordem de vencimento")
func byDueDate() {
    var b = mk([start(0), start(40_000, "nu", "2026-01-04")], [:], [
        Pot(id: "mer", name: "Mercado", ord: 0, target: Goal(t: .month, v: 50_000, since: "2026-01")), Pot(id: "alu", name: "Aluguel", ord: 1),
        Pot(id: "fin", name: "Faculdade", ord: 2, target: Goal(t: .month, v: 20_000, since: "2026-01")), Pot(id: "ipva", name: "IPVA", ord: 3, target: Goal(t: .by, v: 30_000, by: "2026-01", since: "2026-01")),
    ])
    b.recs["r"] = Recurring(id: "r", tx: Tx(acc: "cc", cat: "alu", v: 100_000), freq: .month, next: "2026-01-20")
    b.loans["l"] = Loan(id: "l", name: "Faculdade", cat: "fin", parcel: 20_000, left: 10, day: 15, since: "2026-01-01")
    func plan(_ v: Int) -> [String: Int] { b.tx["t1000"]?.v = v; return map(Engine.autoAssign(b, "2026-01", today: "2026-01-05")) }
    #expect(plan(20_000) == ["fin": 20_000])
    #expect(plan(130_000) == ["fin": 20_000, "card:nu": 6_000, "alu": 100_000, "ipva": 4_000])    // o mínimo da fatura vem antes das contas
    #expect(plan(200_000) == ["fin": 20_000, "alu": 100_000, "ipva": 30_000, "card:nu": 40_000, "mer": 10_000])
    b.tx["t1001"]?.date = "2025-12-04"; b.tx["t1001"]?.inv = "2025-12"
    #expect(plan(40_000) == ["card:nu": 40_000])
}

@Test("agendado do dia 31 editado em fevereiro continua no dia 31")
func keepsDay() throws {
    var b = mk([])
    b.recs["r"] = Recurring(id: "r", tx: Tx(acc: "cc", cat: "mer", v: 1000), freq: .month, day: 31, next: "2026-02-28")
    try b.schedule(Tx(acc: "cc", cat: "mer", v: 2000, date: "2026-02-28"), .month, id: "r", today: "2026-02-10")
    #expect(b.recs["r"]?.day == 31 && b.recs["r"]?.tx.v == 2000)
    try b.schedule(Tx(acc: "cc", cat: "mer", v: 2000, date: "2026-02-20"), .month, id: "r", today: "2026-02-10")
    #expect(b.recs["r"]?.day == 20)
}

@Test("de onde tirar: sem meta, com meta e, por último, o que já tem compromisso")
func takeFrom() {
    var b = mk([start(100_000)], ["2026-01": ["a": 10_000, "b": 30_000, "c": 20_000, "d": 5_000]], [
        Pot(id: "a", name: "A", ord: 2), Pot(id: "b", name: "B", ord: 3, target: Goal(t: .refill, v: 30_000, since: "2026-01")),
        Pot(id: "c", name: "C", ord: 4, target: Goal(t: .by, v: 90_000, by: "2026-06", since: "2026-01")), Pot(id: "d", name: "D", ord: 5),
    ])
    b.recs["r"] = Recurring(id: "r", tx: Tx(acc: "cc", cat: "a", v: 4_000), freq: .month, next: "2026-01-20")
    let c = Engine.compute(b, until: "2026-02")
    #expect(Engine.sources(b, c, "2026-01", for: "d") == [Source(key: "a", value: 10_000, locked: false), Source(key: "b", value: 30_000, locked: false), Source(key: "c", value: 20_000, locked: true)])
    #expect(Engine.takeBack(b, c, "2026-01", today: "2026-01-05").isEmpty)
    b.tx["t1000"]?.v = 25_000
    #expect(Engine.takeBack(b, Engine.compute(b, until: "2026-02"), "2026-01", today: "2026-01-05") == [Allocation("a", -6_000), Allocation("d", -5_000), Allocation("b", -29_000)])
}

@Test("virada do mês, metas do mês e renda de um mês comum")
func monthTurn() {
    var b = mk([start(100_000), buy("cc", "mer", 30_000, "2026-01-10"), buy("nu", "laz", 5_000, "2026-01-10"), buy("cc", "x", 2_000, "2026-01-12"), income(60_000, "2026-01-05")],
               ["2026-01": ["mer": 50_000]], [Pot(id: "mer", name: "Mercado", target: Goal(t: .refill, v: 40_000, since: "2026-01")), Pot(id: "x", name: "X", ord: 3, target: Goal(t: .by, v: 30_000, by: "2026-03", since: "2026-02"))])
    let c = Engine.compute(b, until: "2026-04")
    #expect(Engine.turnover(c, "2026-02") == Turnover(kept: 20_000, cash: 2_000, card: 5_000))
    #expect(Engine.turnover(c, "2026-01") == nil)
    #expect(Engine.goalTotal(b, c, "2026-02") == 55_000)
    #expect(Engine.goalTotal(b, c, "2026-04") == 40_000)
    #expect(Engine.usualIncome(b, c, "2026-02") == 60_000)
    b.recs["r"] = Recurring(id: "r", tx: Tx(kind: .income, acc: "cc", v: 30_000), freq: .week, next: "2026-03-01")
    b.recs["y"] = Recurring(id: "y", tx: Tx(kind: .income, acc: "cc", v: 12_000), freq: .year, next: "2026-05-01")
    #expect(Engine.usualIncome(b, c, "2026-02") == 131_000)
    #expect(Engine.usualCost(b, c, "2026-02") == 37_000)
    #expect(Engine.usualCost(b, c, "2026-01") == 40_000)
}

@Test("guardar todo mês até juntar um total; se usar, volta a pedir")
func savingsCap() throws {
    let pot = Pot(id: "res", name: "Reserva", target: Goal(t: .month, v: 30_000, since: "2026-01", cap: 70_000))
    var b = mk([start(500_000), buy("cc", "res", 20_000, "2026-03-10")], ["2026-01": ["res": 30_000], "2026-02": ["res": 30_000]], [pot])
    func need(_ m: String) -> [Int] { let n = Engine.targetNeed(pot, Engine.compute(b, until: m), m); return [n.need, n.ask] }
    let feb = need("2026-02"), mar = need("2026-03")
    #expect(feb == [0, 30_000])
    #expect(mar == [10_000, 10_000])
    b.assign("2026-03", "res", 10_000)
    let done = need("2026-03"), apr = need("2026-04")
    #expect(done == [0, 10_000])
    #expect(apr == [20_000, 20_000])
    b.assign("2026-04", "res", 20_000)
    let may = need("2026-05")
    #expect(may == [0, 0])
    #expect(try JSONDecoder().decode(Goal.self, from: JSONEncoder().encode(pot.target)) == pot.target)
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

@Test("observação do lançamento vai e volta na cópia")
func noteBackup() throws {
    var t = buy("cc", "mer", 100, "2026-01-10")
    t.note = "garantia até 2028"
    let b = mk([t]), back = try Backup.load(Backup.encode(b, today: "2026-01-10"))
    #expect(back.tx["t1000"]?.note == "garantia até 2028")
}

@Test("renda agendada uma vez não conta como renda de todo mês")
func onceIncome() {
    var b = mk([start(100_000)])
    b.recs["a"] = Recurring(id: "a", tx: Tx(kind: .income, acc: "cc", v: 90_000), freq: .once, next: "2026-01-20")
    #expect(Engine.usualIncome(b, Engine.compute(b, until: "2026-02"), "2026-01") == 0)
}

@Test("parcelar a fatura: o dinheiro separado passa para o pote do parcelamento")
func refinanceMovesReserve() throws {
    var b = mk([start(500_000), buy("nu", "mer", 200_000, "2026-01-02"), pay("nu", 30_000, "2026-01-10")], ["2026-01": ["mer": 200_000]])
    let free = Engine.free(at1(b), "2026-01")
    let s = Engine.cardStatus(b, at1(b), "nu", today: "2026-01-10")!
    try b.refinance(card: "nu", value: 170_000, parcels: 6, parcel: 35_000, status: s, today: "2026-01-10")
    var calc = at1(b)
    #expect(calc.envelope("2026-01", "par").avail == 135_000)
    #expect(calc.envelope("2026-01", "par").overCard == 0)
    #expect(calc.envelope("2026-01", "card:nu").avail == 35_000)
    #expect(Engine.free(calc, "2026-01") == free)
    // Os juros só faltam no fim.
    #expect(calc.envelope("2026-04", "par").avail == 30_000)
    #expect(calc.envelope("2026-05", "par").overCard == 5_000)
    let after = Engine.cardStatus(b, calc, "nu", today: "2026-01-11")!
    #expect(after.missing == 0)
    #expect(after.spare == 0)
    // Repetir o mês passado não leva o dinheiro de novo, e não desfaz a passagem deste mês.
    let next = Engine.assignLike(b, calc, "2026-02", .last)
    #expect(next.first { $0.key == "par" } == nil)
    #expect(next.first { $0.key == "card:nu" } == nil)
    #expect(Engine.assignLike(b, calc, "2026-01", .zero).contains { $0.key == "par" } == false)
    #expect(Engine.sources(b, calc, "2026-01").first { $0.key == "par" }?.locked == true)
    // A cópia guarda a passagem.
    var back = Budget()
    try Backup(Backup.encode(b, today: "2026-01-10")).apply(to: &back)
    #expect(back.tx.values.first { $0.kind == .adjust }?.moved == 170_000)
    calc = at1(back)
    #expect(calc.envelope("2026-01", "par").avail == 135_000)
}

@Test("parcelar: só passa o que estava separado para esse valor")
func refinanceMoveLimits() {
    func moved(_ reserve: Int, _ value: Int, newBuy: Int = 0) -> Int {
        let b = mk([start(900_000), buy("nu", "mer", 200_000, "2026-01-02")] + (newBuy > 0 ? [buy("nu", "laz", newBuy, "2026-01-05")] : []),
                   ["2026-01": ["card:nu": reserve, "laz": newBuy]])
        return b.refinanceMove(value: value, status: Engine.cardStatus(b, at1(b), "nu", today: "2026-01-08")!)
    }
    #expect(moved(200_000, 170_000) == 170_000)            // antes de pagar a entrada: ela continua separada
    #expect(moved(100_000, 170_000) == 70_000)
    #expect(moved(0, 170_000) == 0)
    #expect(moved(0, 170_000, newBuy: 50_000) == 0)        // o separado das compras novas não sai
    #expect(moved(200_000, 170_000, newBuy: 50_000) == 170_000)
}

@Test("atraso: vencimento da fatura mais antiga em aberto")
func lateSince() {
    let b = mk([start(500_000), buy("nu", "mer", 100_000, "2026-01-02")], ["2026-01": ["mer": 100_000]])
    let before = Engine.cardStatus(b, at1(b), "nu", today: "2026-01-08")!
    #expect(before.lateSince == nil)
    let after = Engine.cardStatus(b, at1(b), "nu", today: "2026-01-20")!
    #expect(after.lateSince == before.next.due)
    #expect(after.rolled == 100_000)
}

@Test("pagamento mínimo: 15% das compras novas + 100% do rotativo anterior e de parcelamentos")
func minimumPayment() throws {
    // Só compras novas: 15% de R$ 1.000 = R$ 150.
    var b = mk([start(500_000), buy("nu", "mer", 100_000, "2026-01-02")])
    var s = Engine.cardStatus(b, at1(b), "nu", today: "2026-01-08")!
    #expect(s.minPayment == 15_000)

    // Com parcelamento de fatura na mesma fatura: 100% da parcela (R$ 400) + 15% de R$ 600 (R$ 90) = R$ 490.
    b = mk([start(500_000), buy("nu", "mer", 60_000, "2026-01-02")])
    b.cats["par"] = Pot(id: "par", name: "Parcelamento de fatura", group: "Dívidas")
    b.put(Tx(acc: "nu", cat: "par", v: 40_000, date: "2026-01-02", desc: "Parcelamento de fatura"))
    s = Engine.cardStatus(b, at1(b), "nu", today: "2026-01-08")!
    #expect(s.minPayment == 49_000)

    // Com saldo que veio do rotativo anterior (R$ 850) + compra nova na próxima fatura (R$ 1.000): 850 + 15% de 1.000 = R$ 1.000.
    b = mk([start(500_000), buy("nu", "mer", 100_000, "2026-01-02"), pay("nu", 15_000, "2026-01-10"), buy("nu", "mer", 100_000, "2026-01-20")])
    s = Engine.cardStatus(b, at1(b), "nu", today: "2026-01-25")!
    #expect(s.rolled == 85_000)
    #expect(s.toPay == 185_000)
    #expect(s.minPayment == 100_000)

    // Fatura zerada: mínimo é 0.
    b = mk([start(500_000)])
    s = Engine.cardStatus(b, at1(b), "nu", today: "2026-01-08")!
    #expect(s.minPayment == 0)
}

@Test("estimativa de rotativo e cheque especial: juros e IOF de pessoa física em 30 dias")
func revolvingEstimate() {
    let est = Engine.revolvingEstimate(100_000)                 // R$ 1.000 a 15% a.m. em 30 dias
    #expect(est.balance == 100_000)
    #expect(est.interest == 15_000)                             // R$ 150,00
    #expect(est.iof == 626)                                     // 0,38% (R$ 3,80) + 0,0082% * 30 (R$ 2,46) = R$ 6,26
    #expect(est.total == 15_626)

    let ov = Engine.overdraftEstimate(100_000)                  // R$ 1.000 no teto de 8% a.m. em 30 dias
    #expect(ov.interest == 8_000)                               // R$ 80,00
    #expect(ov.iof == 626)
    #expect(ov.total == 8_626)

    let zero = Engine.revolvingEstimate(0)
    #expect(zero.total == 0)
    #expect(Engine.overdraftEstimate(0).total == 0)
}

@Test("rotativo vs atraso: fatura vencida com pagamento parcial vai para o rotativo")
func revolvingVsUnpaid() {
    // Sem nenhum pagamento: atraso (unpaid), não rotativo.
    var b = mk([start(500_000), buy("nu", "mer", 100_000, "2026-01-02")])
    var s = Engine.cardStatus(b, at1(b), "nu", today: "2026-01-20")!
    #expect(s.rolled == 100_000)
    #expect(s.revolving == 0)
    #expect(s.unpaid == 100_000)

    // Pagou o mínimo (R$ 150): R$ 850 vai para o rotativo, unpaid == 0, e entra na dívida da próxima fatura.
    b.put(pay("nu", 15_000, "2026-01-10"))
    s = Engine.cardStatus(b, at1(b), "nu", today: "2026-01-20")!
    #expect(s.rolled == 85_000)
    #expect(s.revolving == 85_000)
    #expect(s.unpaid == 0)
    #expect(s.toPay == 85_000)
    #expect(s.owed == 85_000)
    #expect(s.list.first { $0.late }?.revolving == true)
}

private func at1(_ b: Budget) -> Calc { Engine.compute(b, until: "2026-07") }

@Test("abaixo do mínimo é atraso; no mínimo, até o vencimento, é rotativo")
func belowMinimumIsLate() {
    func status(_ pays: [Tx], _ today: String = "2026-01-20") -> CardStatus {
        let b = mk([start(500_000), buy("nu", "mer", 100_000, "2026-01-02")] + pays)
        return Engine.cardStatus(b, at1(b), "nu", today: today)!
    }
    let due = status([], "2026-01-08").next.due
    #expect(status([pay("nu", 14_999, "2026-01-08")]).revolving == 0)
    #expect(status([pay("nu", 14_999, "2026-01-08")]).unpaid == 85_001)
    #expect(status([pay("nu", 15_000, due)]).revolving == 85_000)               // no dia do vencimento vale
    #expect(status([pay("nu", 10_000, "2026-01-05"), pay("nu", 5_000, "2026-01-08")]).revolving == 85_000)
    #expect(status([pay("nu", 15_000, "2026-01-15")]).revolving == 0)           // depois do vencimento é atraso
    // No mês seguinte, sem pagar de novo, o rotativo vira atraso, mesmo sem compras novas.
    let later = status([pay("nu", 15_000, "2026-01-08")], "2026-02-20")
    #expect(later.revolving == 0)
    #expect(later.unpaid == 85_000)
    // O mínimo pedido é o que ainda falta para chegar nele.
    #expect(status([], "2026-01-08").minPayment == 15_000)
    #expect(status([pay("nu", 10_000, "2026-01-05")], "2026-01-08").minPayment == 5_000)
    #expect(status([pay("nu", 15_000, "2026-01-05")], "2026-01-08").minPayment == 0)
}

@Test("restaurar monta o orçamento só com o que está na cópia")
func backupReplaces() throws {
    let demo = Seed.demo(today: "2026-01-20")
    let copy = try Backup(Backup.encode(demo, today: "2026-01-20"))
    #expect(copy.date == "2026-01-20")
    #expect(copy.budget() == demo)
}

@Test("a cópia leva os ajustes do iPhone sem o orçamento guardado, mas ainda lê cópia v1 antiga")
func backupPhone() throws {
    let demo = Seed.demo(today: "2026-01-20")
    let old = try Backup.encode(Seed.starter(), today: "2026-01-19")
    let oldText = String(decoding: old, as: UTF8.self)
    let phone = Phone(theme: "dark", turned: "2026-01", hideDebts: true, dueNotices: true, previous: oldText)
    let encoded = try Backup.encode(demo, today: "2026-01-20", phone: phone)
    let text = String(decoding: encoded, as: UTF8.self)
    #expect(!text.contains("\"previous\""))
    let copy = try Backup(encoded)
    #expect(copy.phone == Phone(theme: "dark", turned: "2026-01", hideDebts: true, dueNotices: true, previous: nil))
    #expect(copy.phone.previous == nil)
    #expect(copy.budget() == demo)
    #expect(try Backup(old).phone == Phone())

    // Cópias v1 antigas que ainda tinham `iphone.previous` continuam abrindo sem erro.
    let legacy = #"{"app":"alexmoney","date":"2026-01-20","docs":{"base":{"v":1,"cats":{"mer":{"name":"Mercado","group":"Dia a dia"}}}},"iphone":{"theme":"light","turned":"2026-01","previous":"{\"app\":\"alexmoney\",\"docs\":{\"base\":{\"v\":1,\"cats\":{}}}}"}}"#
    let legacyCopy = try Backup(Data(legacy.utf8))
    #expect(legacyCopy.phone.theme == "light")
    #expect(legacyCopy.phone.previous != nil)
    #expect(try Backup.load(Data(legacyCopy.phone.previous!.utf8)).isEmpty)
}

@Test("saldo depois das faturas usa contas menos faturas atuais; empréstimos e parcelas futuras não entram")
func wealthUsesCurrentBillsAndLoans() throws {
    var b = mk([
        start(200_000),                                            // conta: 2.000,00
        buy("nu", "mer", 120_000, "2026-01-02", n: 4),            // 4x 300,00 (300 na atual + 900 futuras)
    ])
    try b.saveLoan(id: nil, name: "Empréstimo", parcel: 25_000, left: 6, rate: 0, day: 15, today: "2026-01-03")
    let calc = Engine.compute(b, until: "2026-07")
    let w = Engine.wealth(b, calc, today: "2026-01-03")
    #expect(w.cash == 200_000)
    #expect(w.bills == 30_000)
    #expect(w.loans == 150_000)
    #expect(w.net == 170_000)                                      // 2.000 − 300 = 1.700 (empréstimos e parcelas futuras fora)
}

@Test("fatura fechada: fatura atual + parcelas futuras sempre fecha o total devido")
func closedInvoiceIncludesNextOpenInUpcoming() throws {
    // Cartão nu fecha dia 5, vence dia 12. Em 08/01, a fatura de jan já fechou e a de fev já está aberta.
    let b = mk([
        start(500_000),
        buy("nu", "mer", 90_000, "2026-01-02", n: 3),             // 300 em jan (fechada), 300 em fev (aberta), 300 em mar (futura)
        buy("nu", "mer", 20_000, "2026-01-07"),                   // 200 nova na fatura aberta de fev
    ])
    let s = try #require(Engine.cardStatus(b, at1(b), "nu", today: "2026-01-08"))
    #expect(s.next.inv == "2026-01" && s.next.status == .closed)
    #expect(s.toPay == 30_000)                                     // só jan
    #expect(s.upcoming == 50_000 + 30_000)                         // fev (300 + 200) + mar (300) = 800
    #expect(s.toPay + s.upcoming == s.totalDue)                    // 300 + 800 = 1.100
    #expect(s.totalDue == 110_000)
}

@Test("faturas parceladas: entra ao parcelar no app, informa início, ignora compra parcelada comum e some quando acaba")
func refinancingsLifecycle() throws {
    var b = mk([
        start(500_000),
        buy("nu", "mer", 100_000, "2026-01-02"),                   // 1.000 na fatura 2026-01
        buy("nu", "mer", 60_000, "2026-01-03", n: 6),             // compra parcelada comum: não entra
    ])
    let s0 = try #require(Engine.cardStatus(b, at1(b), "nu", today: "2026-01-08"))
    #expect(Engine.refinancings(b, at1(b), today: "2026-01-08").isEmpty)

    // Parcela 800,00 em 3x de 300,00 a partir de 2026-02 (2026-02, 2026-03, 2026-04).
    try b.refinance(card: "nu", value: 80_000, parcels: 3, parcel: 30_000, status: s0, today: "2026-01-08")
    let r1 = Engine.refinancings(b, at1(b), today: "2026-01-08")
    #expect(r1.count == 1)
    #expect(r1[0].cardName == "Nubank")
    #expect(r1[0].left == 3 && r1[0].total == 3 && r1[0].done == 0)
    #expect(r1[0].parcel == 30_000 && r1[0].balance == 90_000 && r1[0].started == "2026-02" && r1[0].ends == "2026-04")

    // Em 08/02, a fatura atual é 2026-02 (com a 1ª parcela): faltam 2 depois dela.
    let r2 = Engine.refinancings(b, at1(b), today: "2026-02-08")
    #expect(r2.count == 1 && r2[0].left == 2 && r2[0].done == 1 && r2[0].balance == 60_000 && r2[0].started == "2026-02" && r2[0].ends == "2026-04")

    // Em 08/04, a última parcela já está na fatura atual: a linha some.
    let r3 = Engine.refinancings(b, at1(b), today: "2026-04-08")
    #expect(r3.isEmpty)
}

@Test("cartão: fatura vencida sem pagamento ou paga parcialmente mostra o vencimento em atraso")
func overdueCardShowsOverdueDate() throws {
    // Cartão nu fecha dia 3, vence dia 10 (2026-12-10 é quinta-feira -> dia útil 2026-12-10).
    let unpaid = mk([
        start(200_000),
        buy("nu", "mer", 100_000, "2026-12-01"),
    ])
    let sUnpaid = try #require(Engine.cardStatus(unpaid, Engine.compute(unpaid, until: "2027-02"), "nu", today: "2026-12-20"))
    #expect(sUnpaid.isOverdue)
    #expect(sUnpaid.displayDue == sUnpaid.lateSince)
    #expect(sUnpaid.displayDue == "2026-12-10")
    #expect(sUnpaid.displayDue != sUnpaid.next.due)

    // Pago parcialmente abaixo do mínimo (atraso).
    let belowMin = mk([
        start(200_000),
        buy("nu", "mer", 100_000, "2026-12-01"),
        pay("nu", 10_000, "2026-12-10"),
    ])
    let sBelow = try #require(Engine.cardStatus(belowMin, Engine.compute(belowMin, until: "2027-02"), "nu", today: "2026-12-20"))
    #expect(sBelow.isOverdue && sBelow.displayDue == "2026-12-10" && sBelow.unpaid > 0)

    // Pago parcialmente no mínimo (rotativo).
    let revolving = mk([
        start(200_000),
        buy("nu", "mer", 100_000, "2026-12-01"),
        pay("nu", 20_000, "2026-12-10"),
    ])
    let sRev = try #require(Engine.cardStatus(revolving, Engine.compute(revolving, until: "2027-02"), "nu", today: "2026-12-20"))
    #expect(sRev.isOverdue && sRev.displayDue == "2026-12-10" && sRev.revolving == 80_000)

    // Paga por inteiro: volta a mostrar o próximo vencimento.
    let paidFull = mk([
        start(200_000),
        buy("nu", "mer", 100_000, "2026-12-01"),
        pay("nu", 100_000, "2026-12-10"),
    ])
    let sPaid = try #require(Engine.cardStatus(paidFull, Engine.compute(paidFull, until: "2027-02"), "nu", today: "2026-12-20"))
    #expect(!sPaid.isOverdue)
    #expect(sPaid.displayDue == sPaid.next.due)
}

@Test("estorno em cartão já pago não negativa a reserva nem cria dinheiro fantasma")
func refundOnPaidCardDoesNotGoNegative() {
    // Mês 1: 1.000 em conta, 300 para Mercado, compra de 300 no cartão e pagamento integral da fatura.
    // Mês 2: estorno de 300 no cartão já pago.
    // Mês 3: o livre permanece em 700, sem estouro de caixa nem dinheiro fantasma.
    let b = mk([
        start(100_000, "cc", "2026-01-01"),
        buy("nu", "mer", 30_000, "2026-01-02"),
        pay("nu", 30_000, "2026-01-10"),
        buy("nu", "mer", 30_000, "2026-02-05", kind: .refund),
    ], ["2026-01": ["mer": 30_000]])
    let calc = Engine.compute(b, until: "2026-03")
    let feb = calc.months["2026-02"]!
    let mar = calc.months["2026-03"]!
    #expect(feb.cats["mer"]?.avail == 0)
    #expect(feb.cats["card:nu"]?.avail == 0)
    #expect(feb.cats["card:nu"]?.overCash == 0)
    #expect(Engine.coverCashOverspend(b, calc, "2026-02").isEmpty)
    #expect(mar.rta == 70_000)
    #expect(Engine.invoices(b, "nu", today: "2026-02-15").credit == 30_000)
    // Invariante contábil fecha em todos os meses.
    for m in calc.months.values {
        #expect(m.rta + m.cats.values.map(\.avail).reduce(0, +) + m.overCard == m.cash)
    }
}

@Test("estorno maior que a reserva libera só o que há reservado e mantém o resto como crédito na fatura")
func refundPartialReserveRelease() {
    // Mês 1: reserva de 100 no cartão (compra de 100 sem pagamento).
    // Mês 2: estorno de 300 no cartão -> libera 100 para o pote, zera a reserva e mantém 200 de crédito na fatura.
    let b = mk([
        start(100_000, "cc", "2026-01-01"),
        buy("nu", "mer", 10_000, "2026-01-02"),
        buy("nu", "mer", 30_000, "2026-02-05", kind: .refund),
    ], ["2026-01": ["mer": 10_000]])
    let calc = Engine.compute(b, until: "2026-03")
    let feb = calc.months["2026-02"]!
    #expect(feb.cats["mer"]?.avail == 10_000)
    #expect(feb.cats["card:nu"]?.avail == 0)
    #expect(feb.cats["card:nu"]?.overCash == 0)
    #expect(Engine.coverCashOverspend(b, calc, "2026-02").isEmpty)
    #expect(Engine.invoices(b, "nu", today: "2026-02-15").credit == 20_000)
    #expect(calc.months["2026-03"]?.rta == 90_000)
    for m in calc.months.values {
        #expect(m.rta + m.cats.values.map(\.avail).reduce(0, +) + m.overCard == m.cash)
    }
}

@Test("estornos em vários potes no mesmo cartão são distribuídos de forma determinística até o limite da reserva")
func multiPotRefundsCappedDeterministically() {
    // Reserva de 150 no cartão; dois potes ("laz" e "mer") recebem estorno de 100 cada no mês 2.
    // Ordem determinística por id ("laz" < "mer"): "laz" recebe 100, "mer" recebe 50, reserva fica em 0.
    let b = mk([
        start(100_000, "cc", "2026-01-01"),
        buy("nu", "mer", 15_000, "2026-01-02"),
        buy("nu", "mer", 10_000, "2026-02-05", kind: .refund),
        buy("nu", "laz", 10_000, "2026-02-06", kind: .refund),
    ], ["2026-01": ["mer": 15_000]])
    let calc = Engine.compute(b, until: "2026-03")
    let feb = calc.months["2026-02"]!
    #expect(feb.cats["laz"]?.avail == 10_000)
    #expect(feb.cats["mer"]?.avail == 5_000)
    #expect(feb.cats["card:nu"]?.avail == 0)
    #expect(feb.cats["card:nu"]?.overCash == 0)
    #expect(Engine.coverCashOverspend(b, calc, "2026-02").isEmpty)
    for m in calc.months.values {
        #expect(m.rta + m.cats.values.map(\.avail).reduce(0, +) + m.overCard == m.cash)
    }
}

@Test("estorno de conta dividida no cartão respeita o piso da reserva")
func sharedExpenseCardRefundRespectsReserveFloor() {
    // Compra dividida de 200 (100 meu em "mer", 100 de Ana) no cartão, paga integralmente no mês 1.
    // Estorno total no mês 2 não pode negativar a reserva nem inflar o livre.
    let paid = mk([
        start(100_000, "cc", "2026-01-01"),
        Tx(kind: .expense, acc: "nu", cat: "mer", v: 20_000, date: "2026-01-02", share: 10_000, who: "Ana"),
        pay("nu", 20_000, "2026-01-10"),
        Tx(kind: .refund, acc: "nu", cat: "mer", v: 20_000, date: "2026-02-05", share: 10_000, who: "Ana"),
    ], ["2026-01": ["mer": 10_000]])
    let calcPaid = Engine.compute(paid, until: "2026-03")
    let febPaid = calcPaid.months["2026-02"]!
    #expect(febPaid.cats["mer"]?.avail == 0)
    #expect(febPaid.cats["card:nu"]?.avail == 0)
    #expect(febPaid.cats["card:nu"]?.overCash == 0)
    #expect(febPaid.rta == 80_000)
    #expect(calcPaid.months["2026-03"]?.rta == 80_000)
    #expect(Engine.coverCashOverspend(paid, calcPaid, "2026-02").isEmpty)
    for m in calcPaid.months.values {
        #expect(m.rta + m.cats.values.map(\.avail).reduce(0, +) + m.overCard == m.cash)
    }

    // Com reserva parcial (pagou apenas 50 dos 200 -> sobraram 150 de reserva): libera 100 para "mer" e 50 para o livre.
    let partial = mk([
        start(100_000, "cc", "2026-01-01"),
        Tx(kind: .expense, acc: "nu", cat: "mer", v: 20_000, date: "2026-01-02", share: 10_000, who: "Ana"),
        pay("nu", 5_000, "2026-01-10"),
        Tx(kind: .refund, acc: "nu", cat: "mer", v: 20_000, date: "2026-02-05", share: 10_000, who: "Ana"),
    ], ["2026-01": ["mer": 10_000]])
    let calcPartial = Engine.compute(partial, until: "2026-03")
    let febPartial = calcPartial.months["2026-02"]!
    #expect(febPartial.cats["mer"]?.avail == 10_000)
    #expect(febPartial.cats["card:nu"]?.avail == 0)
    #expect(febPartial.cats["card:nu"]?.overCash == 0)
    #expect(febPartial.rta == 85_000)
    for m in calcPartial.months.values {
        #expect(m.rta + m.cats.values.map(\.avail).reduce(0, +) + m.overCard == m.cash)
    }
}

@Test("faltam e fica de fora não contam em dobro gasto no cartão já contado no pote")
func cardShortfallDeductsVisiblePotOverCard() {
    let today = "2026-01-06"

    // 1. Gasto sem dinheiro no cartão: conta uma única vez (no pote), e zera ao distribuir para o pote.
    var single = mk([start(100_000), buy("nu", "mer", 100_000, "2026-01-02")])
    var calc = Engine.compute(single, until: "2026-03")
    #expect(Engine.lacking(single, calc, "2026-01", today: today) == 100_000)
    #expect(Engine.leftOut(single, calc, "2026-01", today: today) == [LeftOut(key: "mer", value: 100_000)])
    single.assign("2026-01", "mer", 100_000)
    calc = Engine.compute(single, until: "2026-03")
    #expect(Engine.lacking(single, calc, "2026-01", today: today) == 0)
    #expect(Engine.leftOut(single, calc, "2026-01", today: today).isEmpty)

    // 2. Dívida inicial no cartão + overCard no pote: cartão mostra só a dívida extra; mínimo limitado ao cardNeed.
    let mixed = mk([start(60_000, "nu", "2026-01-02"), buy("nu", "mer", 100_000, "2026-01-02")])
    calc = Engine.compute(mixed, until: "2026-03")
    #expect(Engine.lacking(mixed, calc, "2026-01", today: today) == 160_000)
    #expect(Engine.leftOut(mixed, calc, "2026-01", today: today) == [
        LeftOut(key: "card:nu", value: 60_000, minimum: 24_000),
        LeftOut(key: "mer", value: 100_000),
    ])

    let cappedMin = mk([start(10_000, "nu", "2026-01-02"), buy("nu", "mer", 100_000, "2026-01-02")])
    calc = Engine.compute(cappedMin, until: "2026-03")
    #expect(Engine.lacking(cappedMin, calc, "2026-01", today: today) == 110_000)
    #expect(Engine.leftOut(cappedMin, calc, "2026-01", today: today) == [
        LeftOut(key: "card:nu", value: 10_000, minimum: 10_000),
        LeftOut(key: "mer", value: 100_000),
    ])

    // 3. Pote oculto com overCard não desconta da fatura do cartão.
    let hidden = mk([buy("nu", "hid", 50_000, "2026-01-02")], [:], [Pot(id: "hid", name: "Oculto", ord: 2, hidden: true)])
    calc = Engine.compute(hidden, until: "2026-03")
    #expect(Engine.lacking(hidden, calc, "2026-01", today: today) == 50_000)
    #expect(Engine.leftOut(hidden, calc, "2026-01", today: today) == [LeftOut(key: "card:nu", value: 50_000, minimum: 7_500)])

    // 4. Compra após o fechamento gera overCard sem entrar no toPay: cardNeed trava em zero.
    let postClose = mk([buy("nu", "mer", 30_000, "2026-01-02"), buy("nu", "laz", 50_000, "2026-01-05")])
    calc = Engine.compute(postClose, until: "2026-03")
    #expect(Engine.lacking(postClose, calc, "2026-01", today: today) == 80_000)
    #expect(Engine.leftOut(postClose, calc, "2026-01", today: today) == [
        LeftOut(key: "mer", value: 30_000),
        LeftOut(key: "laz", value: 50_000),
    ])

    // 5. Dois cartões no mesmo pote: respeita a ordem inversa de cardOut usada em compute.
    let multiCard = mk(
        [buy("nu", "mer", 60_000, "2026-01-02"), buy("it", "mer", 40_000, "2026-01-02")],
        ["2026-01": ["mer": 50_000]]
    )
    calc = Engine.compute(multiCard, until: "2026-03")
    #expect(Engine.lacking(multiCard, calc, "2026-01", today: today) == 50_000)
    #expect(Engine.leftOut(multiCard, calc, "2026-01", today: today) == [LeftOut(key: "mer", value: 50_000)])

    // 6. Mês futuro (m != now) segue considerando apenas os potes.
    let future = mk([buy("nu", "mer", 120_000, "2026-01-02", n: 2)])
    calc = Engine.compute(future, until: "2026-03")
    #expect(Engine.lacking(future, calc, "2026-02", today: today) == 60_000)
    #expect(Engine.leftOut(future, calc, "2026-02", today: today) == [LeftOut(key: "mer", value: 60_000)])
}

@Test("allInvoices e cardStatus reutilizando faturas batem com o cálculo individual, inclusive arquivados e ordem por (data, id)")
func allInvoicesAndCardStatusMatchIndividual() throws {
    var b = mk([
        start(200_000, "cc", "2026-01-01"),
        start(5_000, "old", "2026-01-01"),
        buy("nu", "mer", 12_000, "2026-01-02"),
        buy("nu", "laz", 8_000, "2026-01-02"),
        buy("nu", "mer", 30_000, "2026-01-10", n: 3),
        buy("nu", "mer", 2_500, "2026-01-15", kind: .refund),
        Tx(kind: .adjust, acc: "nu", v: 400, date: "2026-01-15"),
        pay("nu", 10_000, "2026-01-12"),
        Tx(kind: .transfer, acc: "nu", to: "it", v: 4_000, date: "2026-01-20"),
        buy("it", "mer", 15_000, "2026-01-18"),
        buy("old", "laz", 6_000, "2026-01-05"),
    ], ["2026-02": ["card:nu": 15_000, "card:it": 5_000]])
    b.accounts["old"] = Account(id: "old", name: "Antigo", type: .card, close: 5, due: 15, ord: 2, archived: true)
    b.accounts["empty"] = Account(id: "empty", name: "Vazio", type: .card, close: 10, due: 20, ord: 3)

    let today = "2026-02-15"
    let calc = Engine.compute(b, until: "2026-06")
    let batched = Engine.allInvoices(b, today: today)

    #expect(Set(batched.keys) == Set(["nu", "it", "old", "empty"]))
    for id in ["nu", "it", "old", "empty"] {
        let single = Engine.invoices(b, id, today: today)
        let precomputed = try #require(batched[id])
        #expect(precomputed.rolled == single.rolled)
        #expect(precomputed.credit == single.credit)
        #expect(precomputed.list.count == single.list.count)
        for (a, c) in zip(precomputed.list, single.list) {
            #expect(a.inv == c.inv && a.close == c.close && a.due == c.due)
            #expect(a.total == c.total && a.paid == c.paid && a.open == c.open)
            #expect(a.late == c.late && a.revolving == c.revolving && a.status == c.status)
            #expect(a.items.map { "\($0.date)|\($0.tx.id)|\($0.out)|\($0.cat)|\($0.k)|\($0.part)" } ==
                    c.items.map { "\($0.date)|\($0.tx.id)|\($0.out)|\($0.cat)|\($0.k)|\($0.part)" })
        }
        let s1 = try #require(Engine.cardStatus(b, calc, id, today: today, invoices: precomputed))
        let s2 = try #require(Engine.cardStatus(b, calc, id, today: today))
        #expect(s1.id == s2.id && s1.next.inv == s2.next.inv && s1.rolled == s2.rolled)
        #expect(s1.toPay == s2.toPay && s1.set == s2.set && s1.missing == s2.missing)
        #expect(s1.owed == s2.owed && s1.future == s2.future && s1.spare == s2.spare)
        #expect(s1.uncovered == s2.uncovered && s1.minPayment == s2.minPayment)
        #expect(s1.list.map(\.inv) == s2.list.map(\.inv))
    }
}

@Test("loanTotal pré-agrega pagamentos mensais com juros, amortização e limite de 1200")
func loanTotalPreaggregatedMatchesStatus() {
    let b = mk([
        buy("cc", "fin", 50_000, "2026-01-10"),
        buy("cc", "fin", 150_000, "2026-02-10"),
        buy("cc", "fin", 50_000, "2026-03-10"),
        buy("cc", "fin", 10_000, "2026-03-12", kind: .refund),
    ])
    let withRate = Loan(id: "l1", name: "Carro", cat: "fin", parcel: 50_000, left: 24, rate: 1.2, since: "2026-01-01")
    let targetLeft = 18
    let total = Engine.loanTotal(b, withRate, left: targetLeft)
    var probe = withRate
    probe.left = total
    #expect(Engine.loanStatus(b, probe).left == targetLeft)

    let unchanged = Engine.loanStatus(b, withRate).left
    #expect(Engine.loanTotal(b, withRate, left: unchanged) == withRate.left)

    let zeroRate = Loan(id: "l2", name: "Sem juros", cat: "fin", parcel: 50_000, left: 10, rate: 0, since: "2026-01-01")
    let zeroTotal = Engine.loanTotal(b, zeroRate, left: 12)
    var zeroProbe = zeroRate
    zeroProbe.left = zeroTotal
    #expect(Engine.loanStatus(b, zeroProbe).left == 12)

    let capped = Engine.loanTotal(b, withRate, left: 1199)
    #expect(capped == 1200)
}

@Test("assignLike pré-agrega valores movidos por parcelamento em mês atual e anterior")
func assignLikePreaggregatedMovedMatchesAllModes() {
    var m1 = Tx(kind: .expense, acc: "nu", cat: "par", v: 30_000, date: "2026-01-10", n: 3)
    m1.moved = 6_000
    var m2 = Tx(kind: .expense, acc: "it", cat: "par", v: 20_000, date: "2026-02-05", n: 2)
    m2.moved = 4_000
    let b = mk(
        [
            start(500_000, "cc", "2026-01-01"),
            buy("cc", "mer", 12_000, "2026-01-15"),
            buy("cc", "laz", 9_000, "2026-01-20"),
            m1,
            m2,
        ],
        [
            "2026-01": ["mer": 15_000, "par": 8_000, "card:nu": -2_000, "card:it": 3_000],
            "2026-02": ["mer": 5_000, "par": 4_000, "card:nu": 1_000, "card:it": -4_000],
        ],
        [Pot(id: "par", name: "Parcelamento", ord: 2)]
    )
    let calc = Engine.compute(b, until: "2026-03")

    // .last:
    // mer: prev 15_000 - now 5_000 = +10_000
    // par: (prev 8_000 - movedPrev 6_000) + movedCur 4_000 = 6_000; diff = 6_000 - 4_000 = +2_000
    // card:nu: (prev -2_000 - movedPrev(-6_000)) + movedCur 0 = 4_000; diff = 4_000 - 1_000 = +3_000
    // card:it: (prev 3_000 - movedPrev 0) + movedCur(-4_000) = -1_000; diff = -1_000 - (-4_000) = +3_000
    #expect(map(Engine.assignLike(b, calc, "2026-02", .last)) == [
        "mer": 10_000,
        "par": 2_000,
        "card:nu": 3_000,
        "card:it": 3_000,
    ])

    // .zero mantém apenas movedCur (par = +4_000, card:it = -4_000), zerando os demais
    #expect(map(Engine.assignLike(b, calc, "2026-02", .zero)) == [
        "mer": -5_000,
        "card:nu": -1_000,
    ])

    // .spent e .avg ignoram cartões e somam movedCur em par
    let spent = map(Engine.assignLike(b, calc, "2026-02", .spent))
    #expect(spent["mer"] == 7_000)
    #expect(spent["laz"] == 9_000)
    #expect(spent["card:nu"] == nil && spent["card:it"] == nil)
    #expect(spent["par"] == 10_000)
}



