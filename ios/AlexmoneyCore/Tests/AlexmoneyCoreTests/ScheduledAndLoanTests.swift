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

@Test("empréstimo Paguei com pagamento parcial gera IDs únicos e preserva todos os lançamentos")
func payLoanPartialPaymentsGenerateUniqueIds() throws {
    var b = mk([start(200_000)])
    try b.saveLoan(id: nil, name: "Empréstimo", parcel: 100_000, left: 2, rate: 0, day: 15, today: "2026-03-01")
    let loan = try #require(b.loanList.first)
    b.assign("2026-03", loan.cat, 100_000)
    try b.schedule(Tx(acc: "cc", cat: loan.cat, v: 100_000, date: "2026-03-15", desc: "Empréstimo"), .month, ask: true, today: "2026-03-01")
    let recId = try #require(b.recList.first?.id)

    // Primeiro pagamento parcial (< 50% da parcela): mantém o ID base e ainda permite complementar no mês.
    try b.payLoan(loan.id, acc: "cc", value: 40_000, date: "2026-03-10", today: "2026-03-20")
    #expect(b.tx["loan-\(loan.id)-2026-03"]?.v == 40_000)
    #expect(b.tx["loan-\(loan.id)-2026-03"]?.cat == loan.cat)
    #expect(!Engine.loanPaidThisMonth(b, loan, month: "2026-03"))
    #expect(Engine.accountBalance(b, "cc") == 160_000)
    #expect(Engine.loanStatus(b, loan).left == 2)
    #expect(b.recs[recId]?.next == "2026-04-15")

    // Segundo pagamento no mesmo mês: usa sufixo -2 sem sobrescrever o primeiro lançamento.
    try b.payLoan(loan.id, acc: "cc", value: 60_000, date: "2026-03-15", today: "2026-03-20")
    #expect(b.tx["loan-\(loan.id)-2026-03"]?.v == 40_000)
    #expect(b.tx["loan-\(loan.id)-2026-03-2"]?.v == 60_000)
    #expect(b.tx["loan-\(loan.id)-2026-03-2"]?.cat == loan.cat)
    #expect(Engine.accountBalance(b, "cc") == 100_000)
    let status = Engine.loanStatus(b, loan)
    #expect(status.left == 1)
    #expect(status.balance == 100_000)
    #expect(Engine.loanPaidThisMonth(b, loan, month: "2026-03"))
    // O agendado continua em abril (não avança novamente).
    #expect(b.recs[recId]?.next == "2026-04-15")

    // Terceiro pagamento no mesmo mês é recusado agora que o total atingiu >= 50%.
    #expect(throws: Invalid.self) { try b.payLoan(loan.id, acc: "cc", value: 10_000, date: "2026-03-18", today: "2026-03-20") }

    // A conta continua fechando.
    let calc = Engine.compute(b, until: "2026-03")
    let m = try #require(calc.months["2026-03"])
    let pots = m.cats.values.reduce(0) { $0 + $1.avail }
    #expect(m.rta + pots + m.overCard == m.cash)
    #expect(calc.envelope("2026-03", loan.cat).avail == 0)
}

@Test("empréstimo Paguei suporta três parciais no mês e estorno seguido de novo pagamento")
func payLoanMultiplePartialPaymentsAndRefund() throws {
    var b = mk([start(300_000)])
    try b.saveLoan(id: nil, name: "Curso", parcel: 100_000, left: 3, rate: 0, day: 15, today: "2026-03-01")
    let loan = try #require(b.loanList.first)

    // Três pagamentos parciais (20%, 20%, 60%) recebem IDs distintos e somam corretamente.
    try b.payLoan(loan.id, acc: "cc", value: 20_000, date: "2026-03-05", today: "2026-03-20")
    #expect(!Engine.loanPaidThisMonth(b, loan, month: "2026-03"))
    try b.payLoan(loan.id, acc: "cc", value: 20_000, date: "2026-03-10", today: "2026-03-20")
    #expect(!Engine.loanPaidThisMonth(b, loan, month: "2026-03"))
    try b.payLoan(loan.id, acc: "cc", value: 60_000, date: "2026-03-15", today: "2026-03-20")

    #expect(b.tx["loan-\(loan.id)-2026-03"]?.v == 20_000)
    #expect(b.tx["loan-\(loan.id)-2026-03-2"]?.v == 20_000)
    #expect(b.tx["loan-\(loan.id)-2026-03-3"]?.v == 60_000)
    #expect(Engine.accountBalance(b, "cc") == 200_000)
    #expect(Engine.loanPaidThisMonth(b, loan, month: "2026-03"))
    #expect(Engine.loanStatus(b, loan).left == 2)
    #expect(throws: Invalid.self) { try b.payLoan(loan.id, acc: "cc", value: 10_000, date: "2026-03-18", today: "2026-03-20") }

    // Estorno seguido de novo pagamento no mesmo mês não sobrescreve o lançamento original.
    try b.payLoan(loan.id, acc: "cc", value: 100_000, date: "2026-04-10", today: "2026-04-20")
    #expect(Engine.loanPaidThisMonth(b, loan, month: "2026-04"))
    b.put(Tx(id: "estorno-abr", kind: .refund, acc: "cc", cat: loan.cat, v: 100_000, date: "2026-04-12", desc: "Estorno Curso"))
    #expect(!Engine.loanPaidThisMonth(b, loan, month: "2026-04"))

    try b.payLoan(loan.id, acc: "cc", value: 100_000, date: "2026-04-15", today: "2026-04-20")
    #expect(b.tx["loan-\(loan.id)-2026-04"]?.v == 100_000)
    #expect(b.tx["loan-\(loan.id)-2026-04-2"]?.v == 100_000)
    #expect(Engine.loanPaidThisMonth(b, loan, month: "2026-04"))
    #expect(Engine.accountBalance(b, "cc") == 100_000)
    #expect(Engine.loanStatus(b, loan).left == 1)
}

@Test("empréstimo quita no saldo residual pequeno sem gerar novos débitos, mas preserva estorno e multa pequena")
func loanClosesOnSmallFinalResidualPayoff() throws {
    var b = mk([start(2_000_000)])
    let id = try b.saveLoan(id: nil, name: "Equipamento", parcel: 100_000, left: 12, rate: 1.0, day: 15, today: "2026-01-01")
    try b.setLoanDebit(id, acc: "cc", today: "2026-01-01")
    let loan = try #require(b.loans[id])

    // Amortização extra em 2026-01: R$ 11.000,00 deixa saldo residual de R$ 367,63 (< 50% da parcela).
    try b.payLoan(id, acc: "cc", value: 1_100_000, date: "2026-01-10", today: "2026-01-10")
    let afterExtra = Engine.loanStatus(b, loan)
    #expect(afterExtra.left == 1)
    #expect(afterExtra.balance == 36_763)
    #expect(Engine.loanPaidThisMonth(b, loan, month: "2026-01"))

    // Pagar o saldo residual exato (R$ 367,63) em 2026-02 deve quitar o empréstimo e marcar o mês como pago.
    try b.payLoan(id, acc: "cc", value: 36_763, date: "2026-02-10", today: "2026-02-10")
    let updated = try #require(b.loans[id])
    let closed = Engine.loanStatus(b, updated)
    #expect(closed.left == 0)
    #expect(closed.balance == 0)
    #expect(Engine.loanPaidThisMonth(b, updated, month: "2026-02"))

    // Não deve gerar novos débitos automáticos nem lembretes após quitar.
    let txCountBefore = b.tx.count
    let posted = Engine.postDue(&b, today: "2026-04-20")
    #expect(posted == 0)
    #expect(b.tx.count == txCountBefore)
    #expect(!Engine.reminders(b, today: "2026-02-01", days: 60).contains { $0.name == "Equipamento" })

    // Estorno do pagamento final reabre o empréstimo e nunca quita com valor líquido negativo.
    b.put(Tx(id: "estorno-final", kind: .refund, acc: "cc", cat: loan.cat, v: 50_000, date: "2026-02-12", desc: "Estorno Equipamento"))
    let reopened = Engine.loanStatus(b, updated)
    #expect(reopened.left > 0)
    #expect(reopened.balance > 0)
    #expect(!Engine.loanPaidThisMonth(b, updated, month: "2026-02"))

    // Multa pequena (< 50% da parcela) em empréstimo em aberto com saldo maior continua ignorada.
    var open = mk([start(500_000)])
    let openId = try open.saveLoan(id: nil, name: "Reforma", parcel: 100_000, left: 6, rate: 1.0, day: 15, today: "2026-01-01")
    let openLoan = try #require(open.loans[openId])
    try open.payLoan(openId, acc: "cc", value: 15_000, date: "2026-01-10", today: "2026-01-10")
    #expect(Engine.loanStatus(open, openLoan).left == 6)
    #expect(!Engine.loanPaidThisMonth(open, openLoan, month: "2026-01"))
}

