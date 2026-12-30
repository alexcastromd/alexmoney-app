// Débito automático, dia útil, dinheiro de outra pessoa, limite e parcelas fora das metas.
import Testing
import Foundation
@testable import AlexmoneyCore

private func withLoan(day: Int, today: String) throws -> Budget {
    var b = mk([start(100_000)])
    let id = try b.saveLoan(id: "l", name: "Carro", parcel: 10_000, left: 5, rate: 0, day: day, today: today)
    try b.setLoanDebit(id, acc: "cc", today: today)
    return b
}
private func paid(_ b: Budget) -> [String] { b.txList.filter { $0.id.hasPrefix("loan-") }.map(\.date) }

@Test("débito automático: lança no dia útil, uma vez por mês, e desconta a parcela")
func loanDebit() throws {
    var b = try withLoan(day: 14, today: "2026-03-02")      // 14/3 é sábado
    Engine.postDue(&b, today: "2026-03-14")
    #expect(paid(b).isEmpty)
    Engine.postDue(&b, today: "2026-03-16")
    Engine.postDue(&b, today: "2026-03-17")
    #expect(paid(b) == ["2026-03-16"])
    #expect(Engine.loanStatus(b, b.loans["l"]!).left == 4)
    Engine.postDue(&b, today: "2026-05-20")
    #expect(paid(b) == ["2026-03-16", "2026-04-14", "2026-05-14"])
}

@Test("débito automático: o que a pessoa apagou não volta, e o que ela pagou não repete")
func loanDebitOnce() throws {
    var b = try withLoan(day: 10, today: "2026-03-02")
    Engine.postDue(&b, today: "2026-03-10")
    b.tx["loan-l-2026-03"] = nil
    Engine.postDue(&b, today: "2026-03-20")
    #expect(paid(b).isEmpty)
    try b.payLoan("l", acc: "cc", date: "2026-04-02", today: "2026-04-02")
    Engine.postDue(&b, today: "2026-04-20")
    #expect(paid(b) == ["2026-04-02"])
}

@Test("débito automático: ligar depois do vencimento começa no mês que vem, e fim de mês não pula parcela")
func loanDebitEdges() throws {
    var b = try withLoan(day: 5, today: "2026-03-20")
    #expect(b.loans["l"]?.next == "2026-04")
    #expect(paid(b).isEmpty)
    b = try withLoan(day: 31, today: "2026-01-02")          // 31/1 é sábado: o banco debita em 2/2
    Engine.postDue(&b, today: "2026-02-01")
    #expect(paid(b).isEmpty)
    Engine.postDue(&b, today: "2026-03-02")
    #expect(paid(b) == ["2026-01-31", "2026-02-28"])
    #expect(Engine.loanStatus(b, b.loans["l"]!).left == 3)
}

@Test("débito automático: gasto agendado no mesmo pote vale no lugar, e cartão não serve")
func loanDebitSchedule() throws {
    var b = try withLoan(day: 10, today: "2026-03-02")
    let pot = b.loans["l"]!.cat
    try b.schedule(Tx(acc: "cc", cat: pot, v: 10_000, date: "2026-03-12"), .month, id: "r", today: "2026-03-02")
    Engine.postDue(&b, today: "2026-03-13")
    #expect(paid(b).isEmpty)
    #expect(b.tx.values.filter { $0.cat == pot }.count == 1)
    #expect(throws: Invalid.self) { try b.setLoanDebit("l", acc: "nu", today: "2026-03-02") }
    try b.setLoanDebit("l", acc: nil, today: "2026-03-13")
    #expect(b.loans["l"]?.next == nil)
}

@Test("conta sem saldo: o pote pode estar cheio e a conta, vazia")
func accountGap() throws {
    var b = try withLoan(day: 6, today: "2026-03-02")
    b.accounts["b2"] = Account(id: "b2", name: "Outra", type: .cash)
    try b.setLoanDebit("l", acc: nil, today: "2026-03-02")
    try b.setLoanDebit("l", acc: "b2", today: "2026-03-02")
    b.put(start(3_000, "b2"))
    let g = Engine.accountGaps(b, today: "2026-03-02")
    #expect(g.map(\.id) == ["b2"])
    #expect(g.first?.lack == 7_000)
    #expect(g.first?.date == "2026-03-06")
    b.put(start(7_000, "b2"))
    #expect(Engine.accountGaps(b, today: "2026-03-02").isEmpty)
}

@Test("dia útil: o enésimo do mês, com feriado e fim de semana")
func nthBusinessDay() throws {
    #expect(Dates.businessDay(1, of: "2027-01") == "2027-01-04")
    #expect(Dates.businessDay(2, of: "2027-01") == "2027-01-05")
    #expect(Dates.businessDay(1, of: "2027-02") == "2027-02-01")
    #expect(Dates.businessDay(5, of: "2026-03") == "2026-03-06")
    #expect(Dates.nextBusinessDay(1, after: "2027-01-04") == "2027-02-01")
    var b = mk([start(0)])
    try b.schedule(Tx(kind: .income, acc: "cc", v: 5_000, date: "2027-01-04", desc: "Salário"), .month, id: "s", nth: 1, today: "2026-12-28")
    Engine.postDue(&b, today: "2027-02-10")
    #expect(b.tx.values.filter { $0.kind == .income }.map(\.date).sorted() == ["2027-01-04", "2027-02-01"])
    #expect(b.recs["s"]?.next == "2027-03-01")
    #expect(throws: Invalid.self) { try b.schedule(Tx(kind: .income, acc: "cc", v: 5_000, date: "2027-03-01"), .month, nth: 11, today: "2027-02-10") }
}

@Test("outra pessoa: o dinheiro que chega antes fica guardado, paga a conta dela e não é renda")
func advanceMoney() {
    var b = mk([start(50_000)])
    b.put(Tx(id: "pix", kind: .income, acc: "cc", v: 40_000, date: "2026-01-05", who: "Mãe"))
    var m = at(b, "2026-01")
    #expect(m.rta == 50_000)
    #expect(m.held == 40_000)
    #expect(m.earned == 0)
    #expect(m.cash == 90_000)
    #expect(Engine.advances(b) == [Advance(who: "Mãe", value: 40_000)])
    b.put(Tx(id: "alu", acc: "cc", cat: "laz", v: 39_900, date: "2026-02-10", share: 39_900, who: "mae"))
    m = at(b, "2026-02")
    #expect(m.rta == 50_000)
    #expect(m.held == 100)
    #expect(m.cats["laz"]?.spent == 0)
    #expect(m.cash == 50_100)
    #expect(Engine.receivables(b).isEmpty)
}

@Test("outra pessoa: o que chega depois abate a dívida, e o que falta continua a receber")
func theirMoneyAfter() {
    var b = mk([start(50_000)])
    b.put(Tx(id: "alu", acc: "cc", cat: "laz", v: 30_000, date: "2026-01-05", share: 30_000, who: "Mãe"))
    #expect(at(b, "2026-01").rta == 20_000)
    b.put(Tx(id: "pix", kind: .income, acc: "cc", v: 25_000, date: "2026-01-08", who: "Mãe"))
    #expect(at(b, "2026-01").rta == 45_000)
    #expect(Engine.receivables(b).map(\.left) == [5_000])
    #expect(Engine.advances(b).isEmpty)
    // Outra pessoa não paga a conta da primeira.
    b.put(Tx(id: "ana", kind: .income, acc: "cc", v: 5_000, date: "2026-01-09", who: "Ana"))
    #expect(Engine.receivables(b).map(\.left) == [5_000])
    #expect(Engine.advances(b).map(\.who) == ["Ana"])
}

@Test("outra pessoa: na previsão, o adiantado só paga a conta dela")
func advanceOutlook() throws {
    var b = mk([start(0)])
    b.put(Tx(id: "pix", kind: .income, acc: "cc", v: 40_000, date: "2026-03-01", who: "Mãe"))
    try b.schedule(Tx(acc: "cc", cat: "mer", v: 5_000, date: "2026-03-05"), .once, id: "a", today: "2026-03-02")
    try b.schedule(Tx(acc: "cc", cat: "laz", v: 30_000, date: "2026-03-10", share: 30_000, who: "Mãe"), .once, id: "b", today: "2026-03-02")
    let o = Engine.outlook(b, Engine.compute(b, until: "2027-03"), today: "2026-03-02")
    #expect(o.bills.map(\.missing) == [5_000, 0])
}

@Test("outra pessoa: na previsão, entrada agendada só quita dívida dela e paga a parte dela")
func scheduledTheirOutlook() throws {
    // Entrada agendada de outra pessoa antes de conta pessoal não paga conta pessoal nem infla o que sobra.
    var b = mk([start(0)])
    try b.schedule(Tx(kind: .income, acc: "cc", v: 40_000, date: "2026-03-04", desc: "Pix Mãe", who: "Mãe"), .once, id: "pix", today: "2026-03-02")
    try b.schedule(Tx(acc: "cc", cat: "mer", v: 5_000, date: "2026-03-05"), .once, id: "a", today: "2026-03-02")
    try b.schedule(Tx(acc: "cc", cat: "laz", v: 30_000, date: "2026-03-10", share: 30_000, who: "mae"), .once, id: "b", today: "2026-03-02")
    var o = Engine.outlook(b, Engine.compute(b, until: "2027-03"), today: "2026-03-02")
    #expect(o.bills.map(\.missing) == [5_000, 0])
    #expect(o.bills[1].expected == 30_000)
    #expect(o.bills[1].completeOn == "2026-03-04")
    #expect(!o.bills[1].isLate)
    #expect(o.left == 0)

    // Entrada agendada de outra pessoa depois do vencimento completa a parte dela como atrasada e não cobre a sua parte.
    b = mk([start(0)])
    try b.schedule(Tx(acc: "cc", cat: "laz", v: 30_000, date: "2026-03-05", share: 30_000, who: "Mãe"), .once, id: "b", today: "2026-03-02")
    try b.schedule(Tx(acc: "cc", cat: "mer", v: 20_000, date: "2026-03-06", share: 10_000, who: "Mãe"), .once, id: "p", today: "2026-03-02")
    try b.schedule(Tx(kind: .income, acc: "cc", v: 50_000, date: "2026-03-10", desc: "Pix Mãe", who: "Mãe"), .once, id: "pix", today: "2026-03-02")
    o = Engine.outlook(b, Engine.compute(b, until: "2027-03"), today: "2026-03-02")
    #expect(o.bills.map(\.missing) == [0, 10_000])
    #expect(o.bills[0].expected == 30_000)
    #expect(o.bills[0].completeOn == "2026-03-10")
    #expect(o.bills[0].isLate)
    #expect(o.bills[1].expected == 10_000)
    #expect(o.bills[1].completeOn == nil)
    #expect(o.left == 0)

    // Caixa negativo sem dívida em aberto da pessoa não é tampado por entrada agendada dela.
    b = mk([start(-10_000)])
    try b.schedule(Tx(kind: .income, acc: "cc", v: 40_000, date: "2026-03-04", desc: "Pix Mãe", who: "Mãe"), .once, id: "pix", today: "2026-03-02")
    try b.schedule(Tx(acc: "cc", cat: "mer", v: 5_000, date: "2026-03-05"), .once, id: "a", today: "2026-03-02")
    try b.schedule(Tx(kind: .income, acc: "cc", v: 12_000, date: "2026-03-08", desc: "Salário"), .once, id: "sal", today: "2026-03-02")
    o = Engine.outlook(b, Engine.compute(b, until: "2027-03"), today: "2026-03-02")
    #expect(o.bills[0].expected == 2_000)
    #expect(o.bills[0].missing == 3_000)
    #expect(o.left == 0)

    // Com dívida em aberto da pessoa, só o valor reembolsado volta para o livre/furo; o excesso fica retido para contas dela.
    b = mk([start(10_000)])
    b.put(Tx(id: "div", acc: "cc", cat: "laz", v: 10_000, date: "2026-03-01", share: 10_000, who: "Mãe"))
    try b.schedule(Tx(kind: .income, acc: "cc", v: 35_000, date: "2026-03-04", desc: "Pix Mãe", who: "Mãe"), .once, id: "pix", today: "2026-03-02")
    try b.schedule(Tx(acc: "cc", cat: "mer", v: 6_000, date: "2026-03-05"), .once, id: "a", today: "2026-03-02")
    try b.schedule(Tx(acc: "cc", cat: "laz", v: 20_000, date: "2026-03-10", share: 20_000, who: "Mãe"), .once, id: "b", today: "2026-03-02")
    o = Engine.outlook(b, Engine.compute(b, until: "2027-03"), today: "2026-03-02")
    #expect(o.bills.map(\.missing) == [0, 0])
    #expect(o.bills[0].completeOn == "2026-03-04")
    #expect(o.bills[1].completeOn == "2026-03-04")
    #expect(o.left == 4_000)

    // Entrada de outra pessoa entre o salário e uma conta pessoal não troca o completeOn da conta pessoal.
    b = mk([start(0)])
    try b.schedule(Tx(kind: .income, acc: "cc", v: 10_000, date: "2026-03-03", desc: "Salário"), .once, id: "sal", today: "2026-03-02")
    try b.schedule(Tx(kind: .income, acc: "cc", v: 20_000, date: "2026-03-05", desc: "Pix Mãe", who: "Mãe"), .once, id: "pix", today: "2026-03-02")
    try b.schedule(Tx(acc: "cc", cat: "mer", v: 5_000, date: "2026-03-06"), .once, id: "a", today: "2026-03-02")
    try b.schedule(Tx(acc: "cc", cat: "laz", v: 15_000, date: "2026-03-07", share: 15_000, who: "Mãe"), .once, id: "b", today: "2026-03-02")
    o = Engine.outlook(b, Engine.compute(b, until: "2027-03"), today: "2026-03-02")
    #expect(o.bills[0].completeOn == "2026-03-03")
    #expect(o.bills[1].completeOn == "2026-03-05")
    #expect(o.left == 5_000)
}

@Test("cópia: débito automático, dia útil e dinheiro de outra pessoa vão e voltam")
func autoBackup() throws {
    var b = try withLoan(day: 10, today: "2026-03-02")
    try b.schedule(Tx(kind: .income, acc: "cc", v: 5_000, date: "2026-04-01", who: "Mãe"), .month, id: "s", nth: 1, today: "2026-03-02")
    let back = try Backup.load(Backup.encode(b, today: "2026-03-02"))
    #expect(back == b)
    #expect(back.recs["s"]?.nth == 1)
    #expect(back.loans["l"]?.acc == "cc")
}

@Test("limite do pote e parcelas fora das metas")
func limitAndParcels() {
    var b = mk([buy("nu", "mer", 30_000, "2026-01-05", n: 3), buy("nu", "laz", 60_000, "2026-01-05", n: 3), buy("nu", "laz", 900, "2026-02-05")])
    b.cats["mer"]?.target = Goal(t: .month, v: 50_000)
    #expect(Engine.limit(b.cats["mer"]!) == 50_000)
    #expect(Engine.limit(b.cats["laz"]!) == nil)
    #expect(Engine.limit(Pot(name: "Reserva", target: Goal(t: .month, v: 100, cap: 900))) == nil)
    #expect(Engine.parcelTotal(b, "2026-02") == 20_000)
    #expect(Engine.parcelTotal(b, "2026-04") == 0)
}
