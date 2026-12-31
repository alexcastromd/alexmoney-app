// Previsão do Início: qual dinheiro paga cada conta, sem usar o mesmo duas vezes.
import Testing
import Foundation
@testable import AlexmoneyCore

private let today = "2026-03-02"            // segunda-feira
private func look(_ b: Budget) -> Outlook { Engine.outlook(b, Engine.compute(b, until: "2027-03"), today: today) }
private func plan(_ b: inout Budget, _ kind: TxKind, _ v: Int, _ date: String, cat: String? = nil, id: String, ask: Bool = false) throws {
    try b.schedule(Tx(id: id, kind: kind, acc: "cc", cat: cat, v: v, date: date, desc: id), .once, id: id, ask: ask, today: today)
}

@Test("previsão: o mesmo salário não paga duas contas")
func outlookOnce() throws {
    var b = mk([start(0)])
    try plan(&b, .income, 100_000, "2026-03-05", id: "sal")
    try plan(&b, .expense, 70_000, "2026-03-10", cat: "mer", id: "a")
    try plan(&b, .expense, 50_000, "2026-03-12", cat: "laz", id: "b")
    let o = look(b)
    #expect(o.bills.map(\.missing) == [0, 20_000])
    #expect(o.bills.map(\.expected) == [70_000, 30_000])
    #expect(o.bills[0].completeOn == "2026-03-05")
    #expect(!o.bills[0].isLate)
    #expect(o.missing == 20_000)
    #expect(o.left == 0)
}

@Test("previsão: usa o próprio pote, depois o livre, e não mexe em outros potes")
func outlookOwnPot() throws {
    var b = mk([start(100_000)], ["2026-03": ["mer": 30_000, "laz": 60_000]])
    try plan(&b, .expense, 45_000, "2026-03-10", cat: "mer", id: "a")
    let o = look(b)
    #expect(o.bills[0].ready == 40_000)     // 300 do pote e 100 livres; os 600 de Lazer ficam
    #expect(o.missing == 5_000)
}

@Test("previsão: o que entra depois do vencimento completa, mas avisa que é tarde")
func outlookLate() throws {
    var b = mk([start(1_000)])
    try plan(&b, .expense, 20_000, "2026-03-04", cat: "mer", id: "a")
    try plan(&b, .income, 50_000, "2026-03-06", id: "sal")
    let o = look(b)
    #expect(o.bills[0].ready == 1_000)
    #expect(o.bills[0].completeOn == "2026-03-06")
    #expect(o.bills[0].isLate)
    #expect(o.missing == 0)
    #expect(o.left == 31_000)
}

@Test("previsão: no mesmo dia o dinheiro entra antes, e o vermelho é coberto primeiro")
func outlookSameDay() throws {
    var b = mk([start(-10_000)])
    try plan(&b, .expense, 40_000, "2026-03-05", cat: "mer", id: "a")
    try plan(&b, .income, 45_000, "2026-03-05", id: "sal")
    let o = look(b)
    #expect(o.missing == 5_000)
    #expect(!o.bills[0].isLate)
}

@Test("previsão: fatura vencida vem primeiro e não soma na próxima")
func outlookOverdueInvoice() {
    let b = mk([start(100_000), buy("nu", "mer", 8_000, "2026-01-20"), buy("nu", "mer", 5_000, "2026-02-20")], ["2026-03": [cardKey("nu"): 9_000]])
    let o = look(b)
    #expect(o.bills.map(\.amount) == [8_000, 5_000])
    #expect(o.bills[0].overdue == "2026-02-10")
    #expect(o.bills[0].date == today)
    #expect(o.bills[1].date == "2026-03-10")
    #expect(o.missing == 0)
}

@Test("previsão: renda à espera de confirmação não conta; gasto à espera continua na lista")
func outlookPending() throws {
    var b = mk([start(0)])
    try plan(&b, .income, 50_000, "2026-02-27", id: "sal", ask: true)
    try plan(&b, .expense, 3_000, "2026-02-27", cat: "mer", id: "a", ask: true)
    let o = look(b)
    #expect(o.inflows.isEmpty)
    #expect(o.bills.map(\.overdue) == ["2026-02-27"])
    #expect(o.missing == 3_000)
}

@Test("previsão: parcela de empréstimo do mês que passou sem pagar continua na lista")
func outlookLoan() {
    var b = mk([start(0, "cc", "2026-02-01")])
    b.loans["l"] = Loan(id: "l", name: "Empréstimo", cat: "laz", parcel: 10_000, left: 5, day: 10, since: "2026-02-01")
    let o = Engine.outlook(b, Engine.compute(b, until: "2027-03"), today: "2026-03-16")
    #expect(o.bills.map(\.overdue) == ["2026-03-10", nil])
    #expect(o.bills.map(\.date) == ["2026-03-16", "2026-04-10"])
}

@Test("fatura: dívida de antes separada das compras novas, e as partes somam o total")
func invoiceMakeup() throws {
    let refund = buy("nu", "mer", 1_000, "2026-02-21", kind: .refund)
    var old = buy("nu", "laz", 12_000, "2026-02-15", n: 12); old.desc = "Parcelamento de fatura"
    let b = mk([start(100_000), buy("nu", "mer", 8_000, "2026-01-20"), buy("nu", "mer", 30_000, "2026-01-21", n: 3),
                buy("nu", "mer", 5_000, "2026-02-20"), refund, old, pay("nu", 2_000, "2026-02-09")])
    let c = try #require(Engine.cardStatus(b, Engine.compute(b, until: "2026-12"), "nu", today: today))
    let m = Engine.makeup(c)
    #expect(m.overdue == 16_000)            // 80 + 1ª de 3 parcelas de 100, menos 20 pagos
    #expect(m.refinancing == 1_000)         // parcela da fatura parcelada
    #expect(m.installments == 10_000)       // 2ª de 3 parcelas da compra antiga
    #expect(m.committed == 27_000)          // overdue + refinancing + installments
    #expect(m.new == 5_000)
    #expect(m.credits == -1_000)
    #expect(m.total == c.toPay)
}
