// Vencimento em dia útil, números de cada cartão, lembretes e notificações de banco.
import Foundation
import Testing
@testable import AlexmoneyCore

@Test("vencimento em fim de semana ou feriado vai para o dia útil seguinte")
func businessDays() {
    #expect(Dates.businessDay("2026-01-12") == "2026-01-12")          // segunda comum
    #expect(Dates.businessDay("2026-01-10") == "2026-01-12")          // sábado
    #expect(Dates.businessDay("2026-02-16") == "2026-02-18")          // Carnaval
    #expect(Dates.businessDay("2026-04-03") == "2026-04-06")          // Sexta-feira Santa
    #expect(Dates.businessDay("2026-06-04") == "2026-06-05")          // Corpus Christi
    #expect(Dates.businessDay("2026-11-20") == "2026-11-23")          // Consciência Negra
    #expect(Dates.businessDay("2026-12-31") == "2027-01-04")          // véspera, Ano-Novo e fim de semana
    #expect(Engine.dueDate(accounts["nu"]!, "2026-01") == "2026-01-12")
}

@Test("fatura que vence no sábado não está atrasada no domingo nem na segunda")
func weekendInvoice() {
    let b = mk([buy("nu", "mer", 10_000, "2025-12-10")])
    for day in ["2026-01-11", "2026-01-12"] {
        #expect(Engine.invoices(b, "nu", today: day).rolled == 0)
    }
    #expect(Engine.invoices(b, "nu", today: "2026-01-13").rolled == 10_000)
    var paid = b; paid.put(pay("nu", 10_000, "2026-01-12"))
    #expect(Engine.invoices(paid, "nu", today: "2026-01-13").rolled == 0)
}

@Test("vencimento no dia 31 que passa para o mês seguinte")
func dueOnLastDay() {
    var b = mk([buy("x", "mer", 10_000, "2026-01-05")])
    b.accounts["x"] = Account(id: "x", name: "X", type: .card, close: 20, due: 31)      // 31/01/2026 é sábado
    #expect(Engine.invoices(b, "x", today: "2026-02-01").rolled == 0)
    #expect(Engine.invoices(b, "x", today: "2026-02-03").rolled == 10_000)
    // O documento traz o vencimento já no dia útil, em fevereiro: a fatura continua sendo a de janeiro.
    let f = Importer.read(#"{"fatura":{"cartao":"X","vencimento":"2026-02-02"},"lancamentos":[{"data":"2026-01-05","valor":50,"descricao":"Loja"}]}"#)
    var only = Budget()
    only.accounts = b.accounts
    #expect(Importer.propose(only, "x", f.rows, flip: true).first?.tx.inv == "2026-01")
}

@Test("mínimo e juros são os do cartão")
func cardNumbers() throws {
    var b = mk([buy("nu", "mer", 100_000, "2026-03-10")])
    let calc = Engine.compute(b, until: "2026-04")
    #expect(Engine.cardStatus(b, calc, "nu", today: "2026-03-20")?.minPayment == 15_000)
    b.accounts["nu"]?.minPct = 20; b.accounts["nu"]?.rate = 12.5
    #expect(Engine.cardStatus(b, Engine.compute(b, until: "2026-04"), "nu", today: "2026-03-20")?.minPayment == 20_000)
    // 15% pagos já não bastam para quem exige 20%.
    var paid = b; paid.put(pay("nu", 15_000, "2026-04-10"))
    #expect(Engine.invoices(paid, "nu", today: "2026-04-11").list.allSatisfy { !$0.revolving })
    let back = try Backup.load(Backup.encode(b, today: "2026-03-20"))
    #expect(back.accounts["nu"]?.minPct == 20 && back.accounts["nu"]?.rate == 12.5)
}

@Test("JSON de cartão com mínimo e juros")
func cardImport() throws {
    let f = Importer.read(#"{"cartoes":[{"nome":"Azul","fechamento":3,"vencimento":10,"minimo":"20%","juros":13.9}]}"#)
    var b = Budget()
    try b.apply(f.items[0], today: "2026-03-01")
    let a = try #require(b.accountList.first)
    #expect(a.minPct == 20 && a.rate == 13.9)
}

@Test("lembretes: fatura em aberto, conta agendada e empréstimo, sem o que já foi pago")
func reminders() throws {
    var b = mk([buy("nu", "mer", 10_000, "2026-03-10")])
    try b.schedule(Tx(acc: "cc", cat: "mer", v: 5_000, date: "2026-04-04", desc: "Internet"), .month, today: "2026-03-20")
    try b.saveLoan(id: nil, name: "Carro", parcel: 90_000, left: 10, rate: 1, day: 15, today: "2026-03-20")
    let list = Engine.reminders(b, today: "2026-03-20", days: 30)
    #expect(list.map(\.name) == ["Internet", "Fatura Nubank", "Carro"])
    #expect(list.map(\.due) == ["2026-04-06", "2026-04-10", "2026-04-15"])
    b.put(pay("nu", 10_000, "2026-03-20"))
    #expect(!Engine.reminders(b, today: "2026-03-20", days: 30).contains { $0.name == "Fatura Nubank" })
    b.put(Tx(acc: "cc", cat: b.loanList[0].cat, v: 90_000, date: "2026-04-01"))
    #expect(!Engine.reminders(b, today: "2026-04-02", days: 20).contains { $0.name == "Carro" })
}

@Test("notificações de banco: compra, parcelas, Pix e o que não é gasto")
func notices() {
    let a = Importer.readNotice("Compra de R$ 45,90 APROVADA em PADARIA CENTRAL para o cartão com final 1234.")
    #expect(a == BankNotice(kind: .expense, v: 4_590, place: "PADARIA CENTRAL", n: 1, card: true))
    let b = Importer.readNotice("Compra aprovada no cartão final 1234 - R$ 1.200,00 em 6x em LOJA TAL. Limite disponível R$ 3.000,00")
    #expect(b == BankNotice(kind: .expense, v: 120_000, place: "LOJA TAL", n: 6, card: true))
    let c = Importer.readNotice("Você enviou um Pix de R$ 30,00 para Maria Silva.")
    #expect(c == BankNotice(kind: .expense, v: 3_000, place: "Maria Silva", n: 1, card: false))
    let d = Importer.readNotice("Você recebeu um Pix de R$ 100,00 de João.")
    #expect(d == BankNotice(kind: .income, v: 10_000, place: "João", n: 1, card: false))
    let debit = Importer.readNotice("Limite disponível de R$ 500,00. Compra de R$ 20,00 aprovada no débito em Mercado X")
    #expect(debit == BankNotice(kind: .expense, v: 2_000, place: "Mercado X", n: 1, card: false))
    let nbsp = Importer.readNotice("Compra de R$\u{00a0}45,90 aprovada em Padaria Central.")
    #expect(nbsp == BankNotice(kind: .expense, v: 4_590, place: "Padaria Central", n: 1, card: true))
    let transfer = Importer.readNotice("Você transferiu R$ 200,00 para Carlos Souza.")
    #expect(transfer == BankNotice(kind: .expense, v: 20_000, place: "Carlos Souza", n: 1, card: false))
    let pixSent = Importer.readNotice("Pix de R$ 75,50 enviado para Ana Paula.")
    #expect(pixSent == BankNotice(kind: .expense, v: 7_550, place: "Ana Paula", n: 1, card: false))
    let payDone = Importer.readNotice("Pagamento de R$ 120,00 realizado em Farmácia Vida.")
    #expect(payDone == BankNotice(kind: .expense, v: 12_000, place: "Farmácia Vida", n: 1, card: true))
    let fromNoComma = Importer.readNotice("Você recebeu um Pix de R$ 100 de João.")
    #expect(fromNoComma == BankNotice(kind: .income, v: 10_000, place: "João", n: 1, card: false))
    let digitMerchant = Importer.readNotice("Compra de R$ 18,50 aprovada em 10/03 às 14:30 em 99Pop.")
    #expect(digitMerchant == BankNotice(kind: .expense, v: 1_850, place: "99Pop", n: 1, card: true))
    let prefixCollision = Importer.readNotice("Compra de R$ 35,00 aprovada em Cartório Central.")
    #expect(prefixCollision == BankNotice(kind: .expense, v: 3_500, place: "Cartório Central", n: 1, card: true))
    let boleto = Importer.readNotice("Pagamento de boleto de R$ 150,00 realizado para Enel.")
    #expect(boleto == BankNotice(kind: .expense, v: 15_000, place: "Enel", n: 1, card: false))
    let pixCredit = Importer.readNotice("Pix no crédito de R$ 300,00 enviado para Loja Y em 3x.")
    #expect(pixCredit == BankNotice(kind: .expense, v: 30_000, place: "Loja Y", n: 3, card: true))
    for no in ["Compra de R$ 45,90 não aprovada em X", "Compra bloqueada de R$ 100,00 em Loja X", "Compra de R$ 80,00 não realizada em Loja Y",
               "Tentativa de compra de R$ 250,00 em Loja Z", "Sua fatura fechou: R$ 900,00", "Recebemos o pagamento da sua fatura de R$ 900,00",
               "Sua fatura vence amanhã. Pague R$ 900,00", "Oferta: empréstimo de R$ 5.000,00 para você", "Compra estornada de R$ 10,00"] {
        #expect(Importer.readNotice(no) == nil, "\(no)")
    }
}

@Test("notificação vira lançamento na conta certa")
func noticeEntry() {
    var b = mk([])
    b.cats["mer"]?.words = "mercado"
    b.accounts["ncc"] = Account(id: "ncc", name: "Nubank conta", type: .cash)
    let buyText = "Compra de R$ 45,90 aprovada em Mercado Bom", pixText = "Você enviou um Pix de R$ 30,00 para Maria"
    let t = Importer.entry(b, Importer.readNotice(buyText)!, text: buyText, from: "Nubank", today: "2026-03-20")
    #expect(t?.acc == "nu" && t?.v == 4_590 && t?.cat == "mer")
    #expect(Importer.entry(b, Importer.readNotice(pixText)!, text: pixText, from: "Nubank", today: "2026-03-20")?.acc == "ncc")
}

@Test("crédito de fatura anterior abate o saldo antes de calcular o mínimo")
func priorCardCreditAppliedBeforeMinimum() throws {
    var b = mk([
        buy("c", "mer", 20_000, "2026-01-15", kind: .refund),
        buy("c", "mer", 100_000, "2026-02-15"),
    ])
    b.accounts["c"] = Account(id: "c", name: "Cartão Teste", type: .card, close: 3, due: 10, minPct: 15)

    // Antes do vencimento (2026-03-10): saldo em aberto de R$ 800,00 => mínimo de 15% = R$ 120,00.
    let status = try #require(Engine.cardStatus(b, Engine.compute(b, until: "2026-04"), "c", today: "2026-03-08"))
    #expect(status.toPay == 80_000)
    #expect(status.minPayment == 12_000)

    // Sem pagamento após o vencimento: fatura segue em atraso, não no rotativo.
    let unpaid = Engine.invoices(b, "c", today: "2026-03-11").list
    let marchUnpaid = try #require(unpaid.first { $0.inv == "2026-03" })
    #expect(marchUnpaid.late)
    #expect(!marchUnpaid.revolving)

    // Pagando os R$ 120,00 até o vencimento: entra no rotativo.
    var paid = b
    paid.put(pay("c", 12_000, "2026-03-10"))
    let paidInvoices = Engine.invoices(paid, "c", today: "2026-03-11").list
    let marchPaid = try #require(paidInvoices.first { $0.inv == "2026-03" })
    #expect(marchPaid.late)
    #expect(marchPaid.revolving)
}

@Test("crédito anterior maior que a fatura atual zera o pagamento mínimo")
func priorCardCreditExceedingBillZeroesMinimum() throws {
    var b = mk([
        buy("c", "mer", 120_000, "2026-01-15", kind: .refund),
        buy("c", "mer", 100_000, "2026-02-15"),
    ])
    b.accounts["c"] = Account(id: "c", name: "Cartão Teste", type: .card, close: 3, due: 10, minPct: 15)

    let status = try #require(Engine.cardStatus(b, Engine.compute(b, until: "2026-04"), "c", today: "2026-03-08"))
    #expect(status.toPay == 0)
    #expect(status.minPayment == 0)
}
