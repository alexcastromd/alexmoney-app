// Testes da Parte 3: agendados com "Perguntar antes" (regra 6) e pagamento de parcela de empréstimo (regra 7).
import Foundation
import Testing
@testable import AlexmoneyCore

@Test("agendado padrão continua lançando sozinho e cópia antiga sem ask abre como false")
func scheduledDefaultPostsAutomatically() throws {
    var b = mk([start(200_000)])
    try b.schedule(Tx(acc: "cc", cat: "mer", v: 15_000, date: "2026-03-10", desc: "Internet"), .month, today: "2026-03-01")
    let rec = try #require(b.recList.first)
    #expect(!rec.ask)
    #expect(rec.postponed == nil)

    Engine.postDue(&b, today: "2026-03-10")
    #expect(b.tx.values.filter { $0.desc == "Internet" }.count == 1)
    #expect(Engine.accountBalance(b, "cc") == 185_000)

    // Cópia sem campo ask carrega como ask = false; cópia nova não grava ask quando false.
    let encoded = try Backup.encode(b, today: "2026-03-10")
    let json = String(decoding: encoded, as: UTF8.self)
    #expect(!json.contains("\"ask\""))
    let loaded = try Backup.load(encoded)
    #expect(loaded.recList.first?.ask == false)
}

@Test("agendado Perguntar antes: não mexe no saldo na data, suporta Ainda não, Mudar data e Sim")
func scheduledAskBeforeFlow() throws {
    var b = mk([start(300_000)])
    try b.schedule(Tx(acc: "cc", cat: "mer", v: 40_000, date: "2026-03-10", desc: "Água"), .month, ask: true, today: "2026-03-01")
    try b.schedule(Tx(kind: .income, acc: "cc", v: 120_000, date: "2026-03-10", desc: "Bolsa"), .once, ask: true, today: "2026-03-01")

    let expId = try #require(b.recList.first { $0.tx.desc == "Água" }?.id)
    let incId = try #require(b.recList.first { $0.tx.desc == "Bolsa" }?.id)

    // Chegou a data: não lança sozinho, não altera saldos, aparece nas confirmações e conta em upcoming.
    Engine.postDue(&b, today: "2026-03-10")
    #expect(b.tx.values.filter { $0.desc == "Água" || $0.desc == "Bolsa" }.isEmpty)
    #expect(Engine.accountBalance(b, "cc") == 300_000)
    #expect(Engine.pendingConfirmations(b, today: "2026-03-10").map(\.id).sorted() == [expId, incId].sorted())
    #expect(Engine.upcoming(b, "2026-03", today: "2026-03-10")["mer"] == 40_000)

    // Cópia preserva ask e postponed.
    b.postponeScheduled(expId, today: "2026-03-10")
    let copy = try Backup.load(Backup.encode(b, today: "2026-03-10"))
    #expect(copy.recs[expId]?.ask == true)
    #expect(copy.recs[expId]?.postponed == "2026-03-10")

    // "Ainda não": some do Início naquele dia, fica visível com includePostponed, e volta no dia seguinte.
    #expect(Engine.pendingConfirmations(b, today: "2026-03-10").map(\.id) == [incId])
    #expect(Engine.pendingConfirmations(b, today: "2026-03-10", includePostponed: true).count == 2)
    #expect(Engine.pendingConfirmations(b, today: "2026-03-11").count == 2)
    #expect(Engine.accountBalance(b, "cc") == 300_000)

    // "Mudar data": recorrente mantém day original; único atualiza day; limpa postponed; não mexe no saldo.
    try b.rescheduleScheduled(expId, to: "2026-03-14")
    #expect(b.recs[expId]?.next == "2026-03-14")
    #expect(b.recs[expId]?.day == 10)
    #expect(b.recs[expId]?.postponed == nil)
    try b.rescheduleScheduled(incId, to: "2026-03-12")
    #expect(b.recs[incId]?.next == "2026-03-12")
    #expect(b.recs[incId]?.day == 12)
    #expect(Engine.pendingConfirmations(b, today: "2026-03-10").isEmpty)
    #expect(Engine.accountBalance(b, "cc") == 300_000)

    // Editar agendado ask na própria data (não futura) é permitido.
    try b.schedule(Tx(acc: "cc", cat: "mer", v: 45_000, date: "2026-03-14", desc: "Água"), .month, id: expId, ask: true, today: "2026-03-14")
    #expect(b.recs[expId]?.tx.v == 45_000)

    // "Sim" na despesa recorrente: lança, altera saldo, avança próximo mês para o dia original (10/04) e fecha a conta.
    try b.confirmScheduled(expId, today: "2026-03-14")
    #expect(b.tx["r-\(expId)-2026-03-14"]?.v == 45_000)
    #expect(b.recs[expId]?.next == "2026-04-10")
    #expect(Engine.accountBalance(b, "cc") == 255_000)

    // "Sim" na renda única: lança, altera saldo e remove da lista de agendados.
    try b.confirmScheduled(incId, today: "2026-03-14")
    #expect(b.tx["r-\(incId)-2026-03-12"]?.v == 120_000)
    #expect(b.recs[incId] == nil)
    #expect(Engine.accountBalance(b, "cc") == 375_000)

    let calc = Engine.compute(b, until: "2026-03")
    let m = try #require(calc.months["2026-03"])
    let pots = m.cats.values.reduce(0) { $0 + $1.avail }
    #expect(m.rta + pots + m.overCard == m.cash)
}

@Test("agendado em JSON lê campo perguntar e preserva valor existente quando omitido")
func scheduledImportAskFlag() throws {
    let f1 = Importer.read(#"{"agendados":[{"descricao":"Luz","valor":120,"conta":"Conta","pote":"Mercado","repete":"mes","proxima":"2026-04-10","perguntar":true}]}"#)
    var b = mk([start(50_000)])
    try b.apply(f1.items[0], usual: "cc", today: "2026-04-01")
    #expect(b.recList.first?.ask == true)

    // Reimportar sem "perguntar" preserva true; com false desliga.
    let f2 = Importer.read(#"{"agendados":[{"descricao":"Luz","valor":130,"conta":"Conta","pote":"Mercado","repete":"mes","proxima":"2026-04-10"}]}"#)
    try b.apply(f2.items[0], usual: "cc", today: "2026-04-01")
    #expect(b.recList.first?.ask == true && b.recList.first?.tx.v == 13_000)

    let f3 = Importer.read(#"{"agendados":[{"descricao":"Luz","valor":130,"conta":"Conta","pote":"Mercado","repete":"mes","proxima":"2026-04-10","perguntar":false}]}"#)
    try b.apply(f3.items[0], usual: "cc", today: "2026-04-01")
    #expect(b.recList.first?.ask == false)
}

@Test("empréstimo Paguei lança no pote certo, desconta exatamente uma parcela e evita duplicação")
func payLoanSingleDeductionAndGuards() throws {
    var b = mk([start(500_000)])
    try b.saveLoan(id: nil, name: "Faculdade", parcel: 50_000, left: 10, rate: 0.5, day: 15, today: "2026-03-01")
    let loan = try #require(b.loanList.first)
    b.assign("2026-03", loan.cat, 50_000)
    // Agendado mensal no mesmo pote: pagar pelo botão Paguei deve avançar o agendado para abril.
    try b.schedule(Tx(acc: "cc", cat: loan.cat, v: 50_000, date: "2026-03-15", desc: "Faculdade"), .month, ask: true, today: "2026-03-01")
    let recId = try #require(b.recList.first?.id)

    // Validações: cartão e data anterior ao início são recusados.
    #expect(throws: Invalid.self) { try b.payLoan(loan.id, acc: "nu", date: "2026-03-15", today: "2026-03-20") }
    #expect(throws: Invalid.self) { try b.payLoan(loan.id, acc: "cc", date: "2026-02-20", today: "2026-03-20") }
    #expect(!Engine.loanPaidThisMonth(b, loan, month: "2026-03"))

    try b.payLoan(loan.id, acc: "cc", date: "2026-03-15", today: "2026-03-20")

    let updatedLoan = try #require(b.loans[loan.id])
    // loan.left não é decrementado manualmente; loanStatus desconta exatamente 1 parcela pelo gasto.
    #expect(updatedLoan.left == 10)
    #expect(Engine.loanStatus(b, updatedLoan).left == 9)
    #expect(Engine.loanPaidThisMonth(b, updatedLoan, month: "2026-03"))
    #expect(b.tx["loan-\(loan.id)-2026-03"]?.cat == loan.cat)
    #expect(b.tx["loan-\(loan.id)-2026-03"]?.v == 50_000)
    #expect(Engine.accountBalance(b, "cc") == 450_000)
    // Agendado foi avançado para abril para não duplicar.
    #expect(b.recs[recId]?.next == "2026-04-15")
    // Não aparece mais em lembretes de março.
    #expect(!Engine.reminders(b, today: "2026-03-01", days: 20).contains { $0.name == "Faculdade" })

    // Tentar pagar de novo no mesmo mês é recusado.
    #expect(throws: Invalid.self) { try b.payLoan(loan.id, acc: "cc", date: "2026-03-18", today: "2026-03-20") }

    // A conta continua fechando.
    let calc = Engine.compute(b, until: "2026-03")
    let m = try #require(calc.months["2026-03"])
    let pots = m.cats.values.reduce(0) { $0 + $1.avail }
    #expect(m.rta + pots + m.overCard == m.cash)
    #expect(calc.envelope("2026-03", loan.cat).avail == 0)
}
