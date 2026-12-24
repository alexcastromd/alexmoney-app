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
    #expect(p[1].tx.cat == "mer" && p[3].isCardPayment)
    #expect(p[4].tx.v == 30000 && p[4].tx.n == 10 && p[4].tx.first == 3)
}

@Test("extrato: pagamento de fatura vira transferência para o cartão")
func invoicePayment() {
    let t = Importer.propose(bank(), "nuc", [StatementRow(date: "2026-01-10", v: -9000, desc: "Pagamento de fatura Nubank")], flip: false)[0].tx
    #expect(t.kind == .transfer && t.to == "nu" && t.v == 9000)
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
