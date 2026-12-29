// Contas divididas com outra pessoa: o pote conta só a sua parte; a outra fica a receber.
import Testing
@testable import AlexmoneyCore

private let today = "2026-03-20"

private func base() -> Budget {
    var b = mk([Tx(id: "s", kind: .start, acc: "cc", v: 100_000, date: "2026-03-01")])
    b.assign("2026-03", "mer", 10_000)
    return b
}
private func bill(_ acc: String = "cc", id: String = "luz") -> Tx {
    Tx(id: id, acc: acc, cat: "mer", v: 20_000, date: "2026-03-10", desc: "Luz", share: 10_000, who: "Ana")
}
private func back(_ v: Int, _ id: String = "luz", tx: String = "pix") -> Tx {
    Tx(id: tx, kind: .income, acc: "cc", v: v, date: "2026-03-15", payback: id)
}

@Test("conta dividida: pote conta a sua parte, o resto sai do livre e volta quando pagam")
func shared() {
    var b = base()
    b.put(bill())
    var m = Engine.compute(b, until: "2026-03").months["2026-03"]!
    #expect(m.cats["mer"]?.spent == 10_000)
    #expect(m.cats["mer"]?.avail == 0)
    #expect(m.cash == 80_000)
    #expect(m.rta == 80_000)
    #expect(Engine.receivables(b).map(\.left) == [10_000])
    b.put(back(10_000))
    m = Engine.compute(b, until: "2026-03").months["2026-03"]!
    #expect(m.cash == 90_000)
    #expect(m.rta == 90_000)
    #expect(m.earned == 0)                      // a devolução não é renda nova
    #expect(Engine.receivables(b).isEmpty)
}

@Test("conta dividida no cartão: a fatura inteira fica separada")
func sharedCard() {
    var b = base()
    b.put(bill("nu"))
    let calc = Engine.compute(b, until: "2026-04")
    let m = calc.months["2026-03"]!
    #expect(m.cats["mer"]?.avail == 0)
    #expect(m.cats[cardKey("nu")]?.avail == 20_000)
    #expect(m.cash == 100_000)
    #expect(m.rta == 80_000)
    #expect(Engine.cardStatus(b, calc, "nu", today: today)?.missing == 0)
}

@Test("pagamento parcial, sobra para outra conta e estorno abatem o que a pessoa deve")
func partial() {
    var b = base()
    b.put(bill())
    b.put(bill(id: "agua"))
    b.put(back(4_000))
    #expect(Engine.receivables(b).map(\.left) == [10_000, 6_000])
    b.put(back(9_000, tx: "pix2"))
    #expect(Engine.receivables(b).map(\.id) == ["agua"])
    #expect(Engine.receivables(b).first?.left == 7_000)
    let r = Engine.refund(of: b.tx["agua"]!, b.accounts, today: today)
    #expect(r.share == 10_000)
    b.put(r)
    #expect(Engine.receivables(b).isEmpty)
}

@Test("conta dividida que se repete leva a parte junto, e a cópia guarda tudo")
func recurringAndBackup() throws {
    var b = base()
    var t = bill(); t.date = "2026-03-10"
    try b.schedule(t, .month, today: today)
    #expect(b.tx.values.contains { $0.share == 10_000 && $0.who == "Ana" })
    #expect(b.recList.first?.tx.share == 10_000)
    b.put(back(10_000, b.txList.first { $0.share > 0 }!.id))
    let again = try Backup.load(Backup.encode(b, today: today))
    #expect(again.tx == b.tx)
    #expect(again.recs == b.recs)
}

@Test("parte maior que o valor, parcelada ou dividida em potes não vale")
func invalidShare() {
    let b = base()
    var t = bill(); t.share = 30_000
    #expect(throws: Invalid.self) { try b.validate(t, today: today) }
    var p = bill("nu"); p.n = 2
    #expect(throws: Invalid.self) { try b.validate(p, today: today) }
}

@Test("Pix recebido do valor devido é reconhecido no extrato e no atalho")
func pix() {
    var b = base()
    b.put(bill())
    let rows = Importer.read(#"{"lancamentos":[{"data":"2026-03-15","valor":100,"tipo":"renda","descricao":"Pix recebido de Fulano"},{"data":"2026-03-16","valor":100,"tipo":"renda","descricao":"Pix recebido de Fulano"},{"data":"2026-03-17","valor":100,"tipo":"renda","descricao":"Salário"}]}"#).rows
    let got = Importer.propose(b, "cc", rows, flip: false, today: today)
    #expect(got.map(\.tx.payback) == ["luz", nil, nil])
    let notice = BankNotice(kind: .income, v: 10_000, place: "Fulano", card: false)
    #expect(Importer.entry(b, notice, text: "Você recebeu um Pix de R$ 100,00", today: today)?.payback == "luz")
    #expect(Importer.entry(b, notice, text: "Salário recebido", today: today)?.payback == nil)
}
