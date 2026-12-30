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

@Test("empréstimo com vencimento no fim do mês que rola para o mês seguinte aparece nos lembretes, previsão e paga no mês original")
func loanMonthEndRolloverRemindersOutlookAndPayments() throws {
    // Empréstimo fictício de R$ 2.000,00 (200_000 centavos) com vencimento dia 31:
    // 2026-05-31 é domingo e rola para o dia útil seguinte, 2026-06-01 (segunda).
    var b = mk([start(600_000, "cc", "2026-05-01")])
    let loanId = try b.saveLoan(id: nil, name: "Financiamento", parcel: 200_000, left: 12, rate: 0, day: 31, today: "2026-05-01")
    let loan = try #require(b.loans[loanId])

    // Em 2026-06-01, o lembrete da parcela de maio (que rolou para 2026-06-01) deve aparecer.
    let remindersJun1 = Engine.reminders(b, today: "2026-06-01", days: 60).filter { $0.source == .loan(loanId) }
    #expect(remindersJun1.contains { $0.id == "emprestimo-\(loanId)-2026-05" && $0.due == "2026-06-01" && $0.amount == 200_000 })
    #expect(remindersJun1.contains { $0.id == "emprestimo-\(loanId)-2026-06" && $0.due == "2026-06-30" && $0.amount == 200_000 })

    // Em 2026-06-02 sem pagamento, a parcela de maio aparece como vencida na previsão (Outlook).
    let outlookJun2 = Engine.outlook(b, Engine.compute(b, until: "2026-07"), today: "2026-06-02")
    let overdueMay = outlookJun2.bills.first { $0.id == "emprestimo-\(loanId)-2026-05" }
    #expect(overdueMay?.overdue == "2026-06-01")
    #expect(overdueMay?.date == "2026-06-02")
    #expect(overdueMay?.amount == 200_000)

    // Pagar em 2026-06-01 deve creditar maio (com data bruta 2026-05-31), deixando junho em aberto.
    try b.payLoan(loanId, acc: "cc", date: "2026-06-01", today: "2026-06-01")
    #expect(b.tx["loan-\(loanId)-2026-05"]?.date == "2026-05-31")
    #expect(b.tx["loan-\(loanId)-2026-05"]?.v == 200_000)
    #expect(Engine.loanPaidThisMonth(b, loan, month: "2026-05"))
    #expect(!Engine.loanPaidThisMonth(b, loan, month: "2026-06"))
    let outlookAfterMay = Engine.outlook(b, Engine.compute(b, until: "2026-07"), today: "2026-06-02")
    #expect(!outlookAfterMay.bills.contains { $0.id == "emprestimo-\(loanId)-2026-05" })

    // Pagar a parcela de junho em 2026-06-30 deve funcionar, totalizando R$ 4.000,00 pagos.
    try b.payLoan(loanId, acc: "cc", date: "2026-06-30", today: "2026-06-30")
    #expect(b.tx["loan-\(loanId)-2026-06"]?.date == "2026-06-30")
    #expect(b.tx["loan-\(loanId)-2026-06"]?.v == 200_000)
    #expect(Engine.loanPaidThisMonth(b, loan, month: "2026-06"))
    let totalPaid = b.tx.values.filter { $0.cat == loan.cat && $0.kind == .expense }.reduce(0) { $0 + $1.v }
    #expect(totalPaid == 400_000)
    #expect(Engine.accountBalance(b, "cc") == 200_000)
    #expect(Engine.loanStatus(b, loan).left == 10)

    // Débito automático ligado em 2026-06-01 deve incluir a parcela rolada de maio e lançar em 2026-05-31.
    var bAuto = mk([start(600_000, "cc", "2026-05-01")])
    let autoId = try bAuto.saveLoan(id: nil, name: "Financiamento Auto", parcel: 200_000, left: 12, rate: 0, day: 31, today: "2026-05-01")
    try bAuto.setLoanDebit(autoId, acc: "cc", today: "2026-06-01")
    #expect(bAuto.tx["loan-\(autoId)-2026-05"]?.date == "2026-05-31")
    #expect(bAuto.tx["loan-\(autoId)-2026-05"]?.v == 200_000)
    #expect(bAuto.loans[autoId]?.next == "2026-06")

    // Empréstimo novo criado em 2026-06-01 (since posterior a 2026-05-31) nunca fabrica parcela de maio.
    var bNew = mk([start(600_000, "cc", "2026-06-01")])
    let newId = try bNew.saveLoan(id: nil, name: "Novo Empréstimo", parcel: 200_000, left: 12, rate: 0, day: 31, today: "2026-06-01")
    let newLoan = try #require(bNew.loans[newId])
    #expect(!Engine.reminders(bNew, today: "2026-06-01", days: 60).contains { $0.id == "emprestimo-\(newId)-2026-05" })
    #expect(!Engine.outlook(bNew, Engine.compute(bNew, until: "2026-07"), today: "2026-06-02").bills.contains { $0.id == "emprestimo-\(newId)-2026-05" })
    try bNew.setLoanDebit(newId, acc: "cc", today: "2026-06-01")
    #expect(bNew.tx["loan-\(newId)-2026-05"] == nil)
    #expect(bNew.loans[newId]?.next == "2026-06")
    try bNew.payLoan(newId, acc: "cc", date: "2026-06-01", today: "2026-06-01")
    #expect(bNew.tx["loan-\(newId)-2026-05"] == nil)
    #expect(bNew.tx["loan-\(newId)-2026-06"]?.date == "2026-06-01")
    #expect(Engine.loanPaidThisMonth(bNew, newLoan, month: "2026-06"))
}
