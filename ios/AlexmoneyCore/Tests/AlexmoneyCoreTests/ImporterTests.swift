// Os mesmos casos de tests/import.test.js.
import Foundation
import Testing
@testable import AlexmoneyCore

private func bank() -> Budget {
    var b = Budget()
    for a in [Account(id: "nuc", name: "Nubank conta", type: .cash), Account(id: "nu", name: "Nubank", type: .card, close: 3, due: 10, ord: 1), Account(id: "bb", name: "Banco do Brasil", type: .cash, ord: 2)] { b.accounts[a.id] = a }
    b.cats = ["mer": Pot(id: "mer", name: "Mercado", words: "mercado,padaria"), "rou": Pot(id: "rou", name: "Roupas", words: "tenis")]
    return b
}

@Test("valores em formato brasileiro e americano", arguments: [
    ("1.234,56", 123456), ("R$ 1.234,56", 123456), ("-12,5", -1250), ("1,234.56", 123456), ("1234.56", 123456), ("1.200", 120000), ("12.50", 1250), ("85", 8500), ("", nil), ("abc", nil),
    ("99999999999999999999", nil),
] as [(String, Int?)])
func money(_ text: String, _ v: Int?) { #expect(Importer.money(text) == v) }

@Test("OFX com e sem fechamento de tags")
func ofx() {
    let r = Importer.parseFile("<OFX><BANKTRANLIST><STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20260110120000[-3:BRT]<TRNAMT>-45.90<FITID>a1<MEMO>PADARIA &amp; CIA\r\n</STMTTRN><STMTTRN><DTPOSTED>20260111</DTPOSTED><TRNAMT>100,00</TRNAMT><FITID>a2</FITID><NAME>PIX</NAME></STMTTRN></BANKTRANLIST></OFX>")
    #expect(r == [StatementRow(date: "2026-01-10", v: -4590, desc: "PADARIA & CIA", ref: "a1"), StatementRow(date: "2026-01-11", v: 10000, desc: "PIX", ref: "a2")])
}

@Test("CSV: Nubank cartão, Nubank conta e banco com ponto e vírgula", arguments: ["\n", "\r\n"])
func csv(_ nl: String) {
    func rows(_ s: String) -> [StatementRow] { Importer.parseFile(s.replacingOccurrences(of: "\n", with: nl)) }
    #expect(rows("date,title,amount\n2026-01-10,\"Loja, X - Parcela 2/10\",59.90\n") == [StatementRow(date: "2026-01-10", v: 5990, desc: "Loja, X - Parcela 2/10")])
    #expect(rows("Data,Valor,Identificador,Descrição\n10/01/2026,-20.00,abc,Pix enviado\n") == [StatementRow(date: "2026-01-10", v: -2000, desc: "Pix enviado", ref: "abc")])
    #expect(rows("\u{feff}Extrato conta;;;\nData;Histórico;Valor;Saldo\n10/01/2026;SALDO ANTERIOR;;1.000,00\n11/01/2026;Mercado;-1.234,56;0\n") == [StatementRow(date: "2026-01-11", v: -123456, desc: "Mercado")])
}

@Test("datas com dígitos não-ASCII retornam nil sem falhar")
func nonAsciiDates() {
    #expect(Importer.toDate("１０/０１/２０２６") == nil)
    #expect(Importer.toDate("١٠/٠١/٢٠٢٦") == nil)
    #expect(Importer.toDate("２０２６-０１-１０") == nil)
    #expect(Importer.toDate("31/02/2026") == nil)
    #expect(Importer.parseFile("date,title,amount\n１０/０１/２０２６,Padaria,10.00\n10/01/2026,Mercado,20.00\n") == [StatementRow(date: "2026-01-10", v: 2000, desc: "Mercado")])
    #expect(Importer.toDate("10/01/2026") == "2026-01-10")
    #expect(Importer.toDate("5/1/26") == "2026-01-05")
    #expect(Importer.toDate("20260110") == "2026-01-10")
    #expect(Importer.toDate("20260110120000[-3:BRT]") == "2026-01-10")
}

@Test("duplicados: por valor e data, e parcela já projetada")
func duplicates() {
    var b = bank()
    b.put(Tx(id: "a", acc: "nu", cat: "mer", v: 5000, date: "2026-01-10", desc: "Mercado"))
    b.put(Tx(id: "b", acc: "nu", cat: "rou", v: 60000, date: "2026-01-05", desc: "Tenis", n: 6))
    let p = Importer.propose(b, "nu", [
        StatementRow(date: "2026-01-11", v: 5000, desc: "MERCADO SP"), StatementRow(date: "2026-01-11", v: 5000, desc: "MERCADO SP"),
        StatementRow(date: "2026-02-05", v: 10000, desc: "Tenis - Parcela 2/6"), StatementRow(date: "2026-01-20", v: -7000, desc: "Pagamento recebido"),
        StatementRow(date: "2026-01-12", v: 3000, desc: "Geladeira 3/10"),
    ], flip: true)
    #expect(p.map(\.on) == [false, true, false, false, true])
    #expect(p[1].tx.cat == "mer" && p[3].blocked)
    #expect(p[4].tx.v == 30000 && p[4].tx.n == 10 && p[4].tx.first == 3)
}

@Test("extrato: pagamento de fatura vira transferência para o cartão")
func invoicePayment() {
    let t = Importer.propose(bank(), "nuc", [StatementRow(date: "2026-01-10", v: -9000, desc: "Pagamento de fatura Nubank")], flip: false)[0].tx
    #expect(t.kind == .transfer && t.to == "nu" && t.v == 9000)
}

@Test("JSON: formatos aceitos e itens inválidos")
func json() {
    let r = Importer.read(#"{"gastos":[{"data":"10/01/2026","valor":85.9,"Descrição":"Padaria"},{"date":"2026-01-11","amount":"1.234,56","tipo":"renda","id":7}]}"#).rows
    #expect(r.map(\.v) == [8590, 123456] && r.map(\.date) == ["2026-01-10", "2026-01-11"])
    #expect(r[0].desc == "Padaria" && r[0].kind == nil && r[1].kind == .income && r[1].ref == "7")
    #expect(Importer.read("```json\n[{\"data\":\"2026-01-10\",\"valor\":5}]\n```").rows.first?.v == 500)
    let bad = Importer.read(#"[{"valor":5},{"data":"2026-02-31","valor":5},{"data":"2026-01-10"},{"data":"2026-01-10","valor":5,"parcelas":60},{"data":"2026-01-10","valor":5,"parcelas":3,"parcela":4},{"data":"2026-01-10","valor":5,"fatura":"janeiro"},null,3]"#)
    #expect(bad.rows.isEmpty && bad.bad == 8)
}

@Test("JSON: conta, pote, parcelas, fatura e tipo de cada item")
func jsonFields() {
    let p = Importer.propose(bank(), "bb", Importer.parseFile(#"""
    [{"data":"2026-01-10","valor":600,"descricao":"Presente","conta":"nubank","pote":"ROUPAS","parcelas":6,"fatura":"2026-03"},
     {"data":"2026-01-10","valor":50,"descricao":"Padaria"},{"data":"2026-01-10","valor":90,"tipo":"renda"},
     {"data":"2026-01-10","valor":70,"tipo":"transferencia","para":"Nubank"},{"data":"2026-01-10","valor":70,"tipo":"transferencia","para":"Inter"},
     {"data":"2026-01-10","valor":20,"conta":"Inter"},{"data":"2026-01-20","valor":90,"tipo":"renda"},{"data":"2026-01-10","valor":90,"tipo":"renda","conta":"Nubank"}]
    """#), flip: true, today: "2026-01-15")
    #expect(p[0].tx == Tx(acc: "nu", cat: "rou", v: 60000, date: "2026-01-10", desc: "Presente", n: 6, inv: "2026-03"))
    #expect(p[1].tx.acc == "bb" && p[1].tx.kind == .expense && p[1].tx.cat == "mer" && p[3].tx.to == "nu")
    #expect(p.map(\.on) == [true, true, true, true, false, false, false, false])
    #expect(p.map(\.blocked) == [false, false, false, false, true, false, true, true])
}

@Test("começo no meio do mês: não conta de novo o que já estava no saldo")
func midMonth() {
    var b = bank()
    b.put(Tx(id: "a", kind: .start, acc: "nuc", v: 100000, date: "2026-01-15"))
    b.put(Tx(id: "b", kind: .start, acc: "nu", v: 80000, date: "2026-01-15", inv: "2026-02"))
    let c = Importer.propose(b, "nuc", [StatementRow(date: "2026-01-05", v: 400000, desc: "Salário"), StatementRow(date: "2026-01-15", v: -1000, desc: "Café"), StatementRow(date: "2026-01-10", v: -9000, desc: "Pagamento de fatura")], flip: false)
    #expect(c.map(\.on) == [false, true, false] && c[1].warn != nil && c[2].tx.kind == .expense)
    let rows = [StatementRow(date: "2025-12-20", v: 5000, desc: "Mercado"), StatementRow(date: "2026-01-10", v: 3000, desc: "Geladeira 3/10"), StatementRow(date: "2025-12-10", v: 3000, desc: "Sofá 2/10"), StatementRow(date: "2026-01-10", v: 3000, desc: "Fogão 10/10"), StatementRow(date: "2026-01-20", v: 4000, desc: "Mercado")]
    let f = Importer.propose(b, "nu", rows, flip: true)
    #expect(f.map(\.on) == [false, true, true, false, true])
    for x in f[1...2] {
        let l = Engine.expand(x.tx, b.accounts)
        #expect(l[0].k == 4 && l[0].inv == "2026-03" && l.count == 7)
    }
    for x in f where x.on { b.put(x.tx) }
    #expect(Importer.propose(b, "nu", rows, flip: true).allSatisfy { !$0.on })
}

@Test("lançamento por texto")
func phrase() {
    func f(_ s: String, _ kind: TxKind, _ v: Int, _ n: Int, _ acc: String, _ date: String, _ desc: String, _ cat: String?) {
        let t = Importer.parseText(bank(), s, today: "2026-01-15")
        #expect(t == Tx(kind: kind, acc: acc, cat: cat, v: v, date: date, desc: desc, n: n))
    }
    f("tênis 600 em 6x nubank", .expense, 60000, 6, "nu", "2026-01-15", "Tênis", "rou")
    f("mercado 85,90 no pix ontem", .expense, 8590, 1, "nuc", "2026-01-14", "Mercado", "mer")
    f("padaria 12 débito nubank dia 20", .expense, 1200, 1, "nuc", "2025-12-20", "Padaria", "mer")
    f("geladeira 10x de 250", .expense, 250000, 10, "nu", "2026-01-15", "Geladeira", nil)
    f("recebi 4.100 bolsa", .income, 410000, 1, "nuc", "2026-01-15", "Bolsa", nil)
}

@Test("lançamento por texto: nomes, contas e valor digitado à mão")
func phraseNames() {
    var b = Budget()
    let list = [Account(id: "mp", name: "Mercado Pago", type: .cash), Account(id: "it", name: "Itaú", type: .card, close: 3, due: 10, ord: 1), Account(id: "nu", name: "Nubank", type: .card, close: 3, due: 10, ord: 2),
                Account(id: "nuc", name: "Conta Nubank", type: .cash, ord: 3), Account(id: "bi", name: "Banco Inter", type: .cash, ord: 4)]
    for a in list { b.accounts[a.id] = a }
    b.cats = ["mer": Pot(id: "mer", name: "Mercado", words: "mercado,padaria,pao"), "tra": Pot(id: "tra", name: "Transporte", words: "uber,99")]
    func f(_ s: String, _ desc: String, _ v: Int, _ acc: String, _ cat: String?, value: Int? = nil) {
        let t = Importer.parseText(b, s, today: "2026-01-15", value: value)
        #expect(t.desc == desc && t.v == v && t.acc == acc && t.cat == cat, "\(s): \(t)")
    }
    f("Mercado 45,90 no Itaú", "Mercado", 4590, "it", "mer")
    f("mercado 45 no mercado pago", "Mercado", 4500, "mp", "mer")
    f("Pão de Açúcar 120 no nubank", "Pão de Açúcar", 12000, "nu", "mer")
    f("gastei 45 com pão de queijo no itaú", "Pão de queijo", 4500, "it", "mer")
    f("luz 120 conta nubank", "Luz", 12000, "nuc", nil)
    f("conta de luz 120", "Conta de luz", 12000, "it", nil)
    f("padaria 12 inter", "Padaria", 1200, "bi", "mer")
    f("cinema 45 reais sala 3", "Cinema sala 3", 4500, "it", nil)
    f("99 23,50", "99", 2350, "it", "tra")
    f("almoço, 32,50", "Almoço", 3250, "it", nil)
    f("posto 24 horas", "Posto 24 horas", 0, "it", nil)
    f("arroz 5 kg 32", "Arroz 5 kg", 3200, "it", nil)
    f("Posto 24 horas no nubank", "Posto 24 horas", 10000, "nu", nil, value: 10000)
    f("Posto 100 no nubank", "Posto", 10000, "nu", nil, value: 10000)
}

@Test("sugestão de pote compara palavras inteiras")
func wholeWords() {
    var b = bank()
    b.put(Tx(id: "a", acc: "nuc", cat: "rou", v: 1, date: "2026-01-01", desc: "Barbearia"))
    b.put(Tx(id: "b", acc: "nuc", cat: "mer", v: 1, date: "2026-01-01", desc: "Uber"))
    #expect(Importer.guessCat(b, "Bar") == nil && Importer.guessCat(b, "UBER *TRIP") == "mer")
}

@Test("extrato: Pix entre contas próprias vira uma transferência")
func ownTransfer() {
    var b = bank()
    b.put(Tx(id: "a", acc: "nuc", v: 50000, date: "2026-01-10", desc: "Pix enviado Alex", ref: "x"))
    b.put(Tx(id: "m", acc: "nuc", cat: "mer", v: 50000, date: "2026-01-10", desc: "Mercado"))
    let row = StatementRow(date: "2026-01-11", v: 50000, desc: "PIX RECEBIDO ALEX")
    let p = Importer.propose(b, "bb", [row, StatementRow(date: "2026-01-11", v: 50000, desc: "PIX RECEBIDO MARIA")], flip: false), t = p[0].tx
    #expect(t.id == "a" && t.kind == .transfer && t.acc == "nuc" && t.to == "bb" && t.date == "2026-01-10" && p[0].on)
    #expect(p[1].tx.id.isEmpty && p[1].tx.kind == .income)
    b.put(t)
    #expect(b.tx.count == 2 && Importer.propose(b, "bb", [row], flip: false)[0].skip == "já lançado")
}

@Test("extrato: conta de consumo, data na descrição e repetido mais próximo")
func statementDetails() {
    func one(_ acc: String, _ date: String, _ v: Int, _ desc: String) -> Tx { Importer.propose(bank(), acc, [StatementRow(date: date, v: v, desc: desc)], flip: false)[0].tx }
    #expect(one("nuc", "2026-01-10", -9000, "PGTO FATURA VIVO").kind == .expense)
    #expect(one("nuc", "2026-01-10", -9000, "Pagamento de fatura").to == "nu")
    #expect(one("nu", "2026-12-06", -2000, "UBER 05/12").n == 1 && one("nu", "2026-06-06", -2000, "LOJA 05/12").n == 12)
    #expect(Importer.parseFile("Data;Documento;Descrição;Valor\n10/01/2026;1;A;-5,00\n11/01/2026;1;B;-6,00").allSatisfy { $0.ref == nil })
    var b = bank()
    b.put(Tx(id: "a", acc: "nuc", v: 1000, date: "2026-01-08", desc: "Café")); b.put(Tx(id: "z", acc: "nuc", v: 1000, date: "2026-01-10", desc: "Café"))
    let rows = Importer.propose(b, "nuc", [StatementRow(date: "2026-01-10", v: -1000, desc: "Café"), StatementRow(date: "2026-01-06", v: -1000, desc: "Café")], flip: false)
    #expect(rows.map(\.skip) == ["já lançado", "já lançado"])
}

@Test("frase: \"no mercado\" não escolhe a conta Mercado Pago")
func marketIsAPlace() {
    var b = Budget()
    b.accounts["a"] = Account(id: "a", name: "Nubank", type: .card, close: 1, due: 8, ord: 0)
    b.accounts["b"] = Account(id: "b", name: "Mercado Pago conta", type: .cash, ord: 1)
    func acc(_ t: String) -> String { Importer.parseText(b, t, today: "2026-01-15").acc }
    #expect(acc("50 no mercado") == "a")
    #expect(acc("aluguel pago 1800") == "a")
    #expect(acc("padaria 20 no mercado pago") == "b")
}

@Test("frase: sem citar conta, fica a de costume; parcelado e débito ainda pedem o tipo certo")
func usualAccount() {
    var b = Budget()
    b.accounts["c"] = Account(id: "c", name: "Nubank", type: .card, close: 3, due: 10, ord: 0)
    b.accounts["a"] = Account(id: "a", name: "Itaú conta", type: .cash, ord: 1)
    func acc(_ t: String, _ usual: String?) -> String { Importer.parseText(b, t, today: "2026-01-15", usual: usual).acc }
    #expect(acc("picolé 5", nil) == "c" && acc("picolé 5", "a") == "a")
    #expect(acc("tênis 600 em 6x", "a") == "c" && acc("picolé 5 no débito", "c") == "a")
    #expect(acc("picolé 5 no nubank", "a") == "c")
}

@Test("JSON de fatura: mês, total e parcela com a data da compra original")
func jsonInvoice() {
    // Fatura que vence em abril; o tênis foi comprado em janeiro e está na parcela 3.
    let text = #"""
    {"fatura":{"cartao":"nubank","vencimento":"2026-04-10","total":"R$ 178,50"},
     "lancamentos":[{"data":"2026-01-10","valor":100,"descricao":"Tenis","parcela":"3/6"},{"data":"2026-03-05","valor":85.9,"descricao":"Padaria","cartao":"Nubank"},
      {"data":"2026-03-06","valor":-10,"descricao":"Estorno loja"},{"data":"2026-03-12","valor":2.6,"descricao":"IOF"},{"data":"2026-03-10","valor":-900,"descricao":"Pagamento recebido"}]}
    """#
    let f = Importer.read(text), b = bank()
    #expect(f.source == .invoice && f.gap == 0 && f.bad == 0 && Importer.account(b, for: f) == "nu")
    let p = Importer.propose(b, "nu", f.rows, flip: true, today: "2026-04-01")
    #expect(p.map(\.on) == [true, true, true, true, false] && p[2].tx.kind == .refund && p[4].blocked)
    #expect(p[0].tx == Tx(acc: "nu", cat: "rou", v: 60_000, date: "2026-03-10", desc: "Tenis", n: 6, first: 3, inv: "2026-04"))
    // A soma do que entra na fatura de abril é o total do papel.
    var c = b
    for r in p where r.on { c.put(r.tx) }
    #expect(Engine.invoices(c, "nu", today: "2026-04-01").list.first { $0.inv == "2026-04" }?.total == 17_850)
    // A mesma fatura de novo, a seguinte, e a compra digitada inteira no dia: nada em dobro.
    #expect(Importer.propose(c, "nu", f.rows, flip: true).allSatisfy { !$0.on })
    let next = Importer.read(#"{"fatura":{"cartao":"Nubank","vencimento":"10/05/2026","total":200},"lancamentos":[{"data":"10/01/2026","valor":100,"descricao":"Tenis","parcela":"4/6"}]}"#)
    #expect(next.gap == 10_000 && !Importer.propose(c, "nu", next.rows, flip: true)[0].on)
    var d = b
    d.put(Tx(id: "t", acc: "nu", cat: "rou", v: 60_000, date: "2026-01-10", desc: "Tênis novo", n: 6))
    #expect(!Importer.propose(d, "nu", f.rows, flip: true)[0].on)
}

@Test("fatura: parcela 5/12 em dezembro não vira data, e parcelamento da fatura não conta em dobro")
func jsonInvoiceDetails() {
    let rows = Importer.read(#"{"fatura":{"vencimento":"2026-12"},"lancamentos":[{"data":"2026-12-01","valor":50,"descricao":"Curso","parcela":"5/12"},{"data":"2026-12-01","valor":90,"descricao":"Parcelamento de fatura","parcela":"1/6"}]}"#).rows
    let fresh = Importer.propose(bank(), "nu", rows, flip: true)
    #expect(fresh[0].tx.n == 12 && fresh[0].tx.first == 5 && fresh[0].tx.v == 60_000 && fresh[1].on)
    var b = bank()
    b.put(Tx(id: "a", acc: "nu", v: 50_000, date: "2026-11-10", desc: "Mercado"))
    let p = Importer.propose(b, "nu", rows, flip: true)
    #expect(p.map(\.on) == [true, false] && !p[1].blocked)
}

@Test("JSON de extrato: saldos conferem e a conta é achada pelo nome do banco")
func jsonStatement() {
    let f = Importer.read(#"{"extrato":{"conta":"Nubank","saldo_inicial":100,"saldo_final":-20},"lancamentos":[{"data":"2026-01-10","valor":500,"descricao":"Pix recebido"},{"data":"2026-01-11","valor":-620,"descricao":"Pagamento de fatura Nubank"}]}"#)
    #expect(f.gap == 0 && f.source == .statement && Importer.account(bank(), for: f) == "nuc")
    let p = Importer.propose(bank(), "nuc", f.rows, flip: false)
    #expect(p[0].tx.kind == .income && p[1].tx.kind == .transfer && p[1].tx.to == "nu")
    #expect(Importer.account(bank(), for: Importer.read(#"{"extrato":{"conta":"Inter"},"lancamentos":[]}"#)) == nil)
}

private func apply(_ b: inout Budget, _ f: ImportFile, today: String) throws { for i in f.items { try b.apply(i, today: today) } }

@Test("JSON de empréstimos: cria, atualiza pelo nome e recusa o que não dá para ler")
func jsonLoans() throws {
    let f = Importer.read(#"{"emprestimos":[{"nome":"Faculdade","parcela":"350,00","faltam":48,"juros":"0,5%","dia":15},{"nome":"Carro","parcela":900},{"nome":"Casa","parcela":900,"faltam":10,"juros":40}]}"#)
    #expect(f.rows.isEmpty && f.bad == 2 && f.items.map(\.what) == [.loan(LoanRow(name: "Faculdade", parcel: 35_000, left: 48, rate: 0.5, day: 15))])
    var b = bank()
    try apply(&b, f, today: "2026-01-15")
    let made = b.loanList[0]
    #expect(made.rate == 0.5 && made.day == 15 && b.cats[made.cat]?.target?.v == 35_000 && b.has(f.items[0]))
    try b.apply(ImportItem(what: .loan(LoanRow(name: "faculdade", parcel: 36_000, left: 40))), today: "2026-02-15")
    #expect(b.loans.count == 1 && b.loanList[0].parcel == 36_000 && b.loanList[0].rate == 0.5 && Engine.loanStatus(b, b.loanList[0]).left == 40)
    let both = Importer.read(#"{"emprestimos":[{"nome":"Faculdade","parcela":1,"faltam":2}],"lancamentos":[{"data":"2026-01-10","valor":5}]}"#)
    #expect(both.rows.count == 1 && both.items.count == 1 && both.bad == 0)
}

@Test("JSON para montar o app: contas, cartões, potes, metas e lançamentos que citam os novos")
func jsonSetup() throws {
    let f = Importer.read(#"""
    {"contas":[{"nome":"Inter","saldo":-150.5,"data":"2026-01-10"},{"nome":"Carteira","saldo":80}],
     "cartoes":[{"nome":"Inter","fechamento":3,"vencimento":10,"fatura_fechada":500,"fatura_aberta":"1.200,00"},{"nome":"Ruim","fechamento":5,"vencimento":5}],
     "potes":[{"nome":"Mercado","grupo":"Dia a dia","palavras":"Feira, padaria","meta":{"tipo":"completar","valor":900},"guardado":300},
              {"nome":"IPVA","grupo":"dia a dia","meta":{"tipo":"data","valor":2400,"ate":"2026-12","repete":"ano"}},{"nome":"Reserva","meta":{"tipo":"mensal","valor":300,"total":10000}}],
     "lancamentos":[{"data":"2026-01-12","valor":50,"tipo":"gasto","descricao":"Feira livre","conta":"Inter conta"}]}
    """#)
    #expect(f.bad == 1 && f.items.count == 6 && f.items.allSatisfy(\.first))
    var b = Budget()
    try apply(&b, f, today: "2026-01-15")
    let cash = b.accountList[0], card = b.accountList[2], mer = b.pot(named: "mercado")!
    #expect(b.accountList.map(\.name) == ["Inter conta", "Carteira", "Inter"] && card.isCard && card.close == 3)
    #expect(Engine.accountBalance(b, cash.id) == -15_050)
    #expect(Engine.cardStatus(b, Engine.compute(b, until: "2026-01"), card.id, today: "2026-01-15")?.owed == 170_000)
    #expect(mer.words == "feira,padaria" && mer.target == Goal(t: .refill, v: 90_000, since: "2026-01") && b.assigned["2026-01"]?[mer.id] == 30_000)
    #expect(b.groups == ["Dia a dia", "Geral"] && b.pot(named: "IPVA")?.target?.rep == 12 && b.pot(named: "Reserva")?.target?.cap == 1_000_000)
    let p = Importer.propose(b, card.id, f.rows, flip: false, today: "2026-01-15")[0]
    #expect(p.on && p.tx.acc == cash.id && p.tx.cat == mer.id)
    // De novo: a conta não muda de saldo, o cartão e o pote são atualizados e nada duplica.
    let n = (b.accounts.count, b.cats.count, b.tx.count)
    #expect(throws: Invalid.self) { try b.apply(f.items[0], today: "2026-01-15") }
    for i in f.items.dropFirst(2) { #expect(b.has(i)); try b.apply(i, today: "2026-01-15") }
    #expect((b.accounts.count, b.cats.count, b.tx.count) == n && b.assigned["2026-01"]?[mer.id] == 30_000)
    #expect(try Backup.load(Backup.encode(b, today: "2026-01-15")) == b)
}

@Test("JSON de agendados: repetição, data que passou, dia 31, PJ e conta que falta")
func jsonSchedules() throws {
    let f = Importer.read(#"""
    {"agendados":[{"descricao":"Aluguel","valor":1800,"conta":"Nubank","tipo":"gasto","pote":"Mercado","repete":"mes","proxima":"2025-10-31"},
      {"descricao":"Boleto","valor":90,"conta":"Banco do Brasil","proxima":"2026-02-05"},{"descricao":"Freela","valor":1000,"tipo":"renda","conta":"Nubank","pj":true,"repete":"mes","proxima":"2026-02-10"},
      {"descricao":"Vencido","valor":90,"conta":"Banco do Brasil","proxima":"2026-01-05"},{"descricao":"X","valor":1,"conta":"Inter","proxima":"2026-02-05"},{"descricao":"Y","valor":1,"repete":"quinzena","proxima":"2026-02-05"}]}
    """#)
    #expect(f.bad == 1 && f.items.count == 5)
    var b = bank()
    b.settings = Settings(taxCat: "mer", taxPct: 15)
    for i in f.items.prefix(3) { try b.apply(i, today: "2026-02-01") }
    for i in f.items.suffix(2) { #expect(throws: Invalid.self) { try b.apply(i, today: "2026-02-01") } }
    func rec(_ d: String) -> Recurring { b.recList.first { $0.tx.desc == d }! }
    #expect(rec("Aluguel").next == "2026-02-28" && rec("Aluguel").day == 31 && rec("Aluguel").tx.acc == "nu" && rec("Aluguel").tx.cat == "mer")
    #expect(rec("Boleto").freq == .once && rec("Freela").tx.acc == "nuc" && rec("Freela").tx.tax == 15_000 && rec("Freela").tx.taxCat == "mer")
    try b.apply(f.items[0], today: "2026-02-01")
    #expect(b.recs.count == 3 && b.tx.isEmpty)
    #expect(try Backup.load(Backup.encode(b, today: "2026-02-01")) == b)
    Engine.postDue(&b, today: "2026-03-31")
    #expect(b.tx.values.filter { $0.desc == "Aluguel" }.map(\.date).sorted() == ["2026-02-28", "2026-03-31"])
}

@Test("JSON: compra dividida, renda da PJ e observação")
func jsonDetails() {
    let f = Importer.read(#"""
    [{"data":"2026-01-10","valor":100,"tipo":"gasto","conta":"Nubank","descricao":"Atacado","observacao":"garantia até 2028","dividir":[{"pote":"Mercado","valor":70},{"pote":"roupas","valor":30}]},
     {"data":"2026-01-10","valor":100,"tipo":"gasto","dividir":[{"pote":"Mercado","valor":70}]},
     {"data":"2026-01-10","valor":50,"tipo":"gasto","conta":"Nubank","parcela":"2/4","dividir":[{"pote":"Mercado","valor":20},{"pote":"Outro","valor":30}]},
     {"data":"2026-01-10","valor":1000,"tipo":"renda","pj":true},{"data":"2026-01-10","valor":1000,"tipo":"renda","pj":"sim","imposto":60}]
    """#)
    var b = bank()
    b.settings = Settings(taxCat: "mer", taxPct: 15)
    let p = Importer.propose(b, "bb", f.rows, flip: false)
    #expect(f.bad == 1 && p[0].tx.split == [SplitPart(cat: "mer", v: 7_000), SplitPart(cat: "rou", v: 3_000)] && p[0].tx.note == "garantia até 2028")
    #expect(p[1].tx.v == 20_000 && p[1].tx.split == [SplitPart(cat: "mer", v: 8_000), SplitPart(cat: nil, v: 12_000)] && p[1].tx.lacksPot)
    #expect(p[2].tx.tax == 15_000 && p[2].tx.taxCat == "mer" && p[3].tx.tax == 6_000)
}

@Test("propose: resolução de pote respeita ordem de catList e ignora potes ocultos")
func proposeCategoryLookupOrder() {
    var b = bank()
    b.cats = [
        "hidden_mer": Pot(id: "hidden_mer", name: "Mercado", ord: 0, hidden: true),
        "p_first": Pot(id: "p_first", name: "Mercado", ord: 1),
        "mercado": Pot(id: "mercado", name: "Outro", ord: 2),
        "p_dup": Pot(id: "p_dup", name: "Mércado", ord: 3),
        "p_id": Pot(id: "p_id", name: "Lazer", ord: 4),
    ]
    let rows = Importer.parseFile(#"""
    [
      {"data":"2026-01-10","valor":10,"descricao":"Compra A","pote":"mercado"},
      {"data":"2026-01-11","valor":20,"descricao":"Compra B","pote":"MERCADO"},
      {"data":"2026-01-12","valor":30,"descricao":"Compra C","pote":"p_id"},
      {"data":"2026-01-13","valor":40,"descricao":"Compra D","pote":"hidden_mer"}
    ]
    """#)
    let p = Importer.propose(b, "bb", rows, flip: true)
    // "p_first" vem antes de "mercado" e "p_dup" em catList, e "hidden_mer" está oculto.
    #expect(p[0].tx.cat == "p_first")
    #expect(p[1].tx.cat == "p_first")
    #expect(p[2].tx.cat == "p_id")
    #expect(p[3].tx.cat == nil)
}

@Test("propose: estorno total de compra parcelada casa compra existente, do mesmo lote e ignora ambíguo ou outro cartão")
func proposeInstallmentRefundMatching() {
    var b = bank()
    b.accounts["c2"] = Account(id: "c2", name: "Itaú", type: .card, close: 5, due: 12, ord: 3)
    b.put(Tx(id: "e1", acc: "nu", cat: "rou", v: 60_000, date: "2026-01-10", desc: "Loja Alfa", n: 6))
    b.put(Tx(id: "e2", acc: "c2", cat: "rou", v: 40_000, date: "2026-01-10", desc: "Loja Beta", n: 4))
    b.put(Tx(id: "e3", acc: "nu", cat: "rou", v: 30_000, date: "2026-01-10", desc: "Loja Gama", n: 3))
    b.put(Tx(id: "e4", acc: "nu", cat: "rou", v: 30_000, date: "2026-01-12", desc: "Loja Gama", n: 3))

    let rows = Importer.parseFile(#"""
    [
      {"data":"2026-02-10","valor":-600,"descricao":"Estorno Loja Alfa"},
      {"data":"2026-02-10","valor":-400,"descricao":"Estorno Loja Beta"},
      {"data":"2026-02-10","valor":-300,"descricao":"Estorno Loja Gama"},
      {"data":"2026-02-05","valor":100,"descricao":"Loja Delta","parcela":"1/5"},
      {"data":"2026-02-12","valor":-500,"descricao":"Estorno Loja Delta"}
    ]
    """#)
    let p = Importer.propose(b, "nu", rows, flip: true)
    // Estorno da compra existente em "nu": 6 parcelas, começando na 2ª (jan -> fev).
    #expect(p[0].tx.kind == .refund && p[0].tx.n == 6 && p[0].tx.first == 2 && p[0].warn != nil)
    // Compra parcelada estava em outro cartão ("c2"): não casa.
    #expect(p[1].tx.kind == .refund && p[1].tx.n == 1 && p[1].warn == nil)
    // Duas compras compatíveis em "nu" (ambíguo): não altera n.
    #expect(p[2].tx.kind == .refund && p[2].tx.n == 1 && p[2].warn == nil)
    // Compra parcelada do mesmo lote em "nu": 5 parcelas, começando na 1ª.
    #expect(p[4].tx.kind == .refund && p[4].tx.n == 5 && p[4].tx.first == 1 && p[4].warn != nil)
}
