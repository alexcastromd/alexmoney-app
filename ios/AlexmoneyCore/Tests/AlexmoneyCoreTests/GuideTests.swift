// Os mesmos casos de tests/guide.test.js.
import Foundation
import Testing
@testable import AlexmoneyCore

private let today = "2026-12-24"
private func answers() -> Guide {
    var g = Guide(today: today)
    g.cash = [.init(id: "a", name: "Banco", v: 300_000), .init(id: "b", name: "Carteira")]
    g.cards = [.init(id: "c", name: "Nubank", close: 3, due: 10, open: 50_000)]
    g.income = [.init(id: "r", desc: "Salário", v: 400_000, day: 28, acc: "a"), .init(id: "q", desc: "PJ", v: 100_000, day: 5, company: true)]
    g.loans = [.init(id: "l", name: "Faculdade", parcel: 42_000, left: 90, day: 28)]
    g.pots = ["alu": .init(v: 180_000, done: true), "mer": .init(v: 90_000)]
    g.extra = [.init(id: "x", name: "Cachorro", answer: .init(v: 20_000))]
    return g
}

@Test("guia: monta contas, fatura, renda, empréstimo e metas")
func guidePreview() {
    let p = answers().preview(on: Seed.starter(), today: today), b = p.budget
    #expect(p.money == 300_000 && p.coming == 400_000)
    #expect(p.rows.map(\.id) == ["card:c", "alu", "mer", "x", "lc"])
    #expect(p.rows.map(\.plan) == [50_000, 0, 90_000, 20_000, 42_000])       // aluguel já pago não pede dinheiro
    #expect(p.rows[0].need == 50_000 && p.rows[1].done)
    #expect(Engine.invoices(b, "c", today: today).list.first { $0.total > 0 }?.inv == "2027-01")
    #expect(b.recs["r"]?.next == "2026-12-28" && b.recs["q"]?.next == "2027-01-05" && b.recs["q"]?.tx.acc == "a" && b.recs["q"]?.tx.tax == 15_000)
}

@Test("guia: o distribuído vai para o mês, e o começo pode ser no dia 1")
func guideFinish() throws {
    var g = answers()
    g.fromFirst = true
    g.give = ["mer": 90_000, "card:c": 50_000, "x": 0]
    let b = g.finish(on: Seed.starter(), today: today)
    #expect(b.assigned["2026-12"] == ["mer": 90_000, "card:c": 50_000])
    #expect(b.tx["as"]?.date == "2026-12-01" && b.tx["bs"]?.v == 0 && b.tx["co"]?.date == today)
    #expect(Engine.free(Engine.compute(b, until: "2027-12"), "2026-12") == 160_000)
    #expect(try Backup.load(Backup.encode(b, today: today)) == b)            // a cópia devolve o mesmo orçamento
}

@Test("guia: aponta o que falta em cada etapa e guarda o rascunho")
func guideProblems() throws {
    var g = answers()
    let empty = Guide(today: today)
    for s in Guide.Step.allCases {
        #expect(g.problem(s) == nil)
        #expect((empty.problem(s) == nil) == (s != .cash))                   // só as contas são obrigatórias
    }
    g.cards[0].due = 3
    #expect(g.problem(.cards)?.contains("mesmo dia") == true)
    g.income[0].day = 32
    #expect(g.problem(.income) != nil)
    g.step = .pots
    var back = try JSONDecoder().decode(Guide.self, from: JSONEncoder().encode(g))
    #expect(back == g)
    back.resume(today: today)
    #expect(back.step == .pots)
    back.resume(today: "2026-12-25")
    #expect(back.step == .cash && back.day == "2026-12-25")
}

@Test("guia: compara o planejado com o que entra por mês, já sem o imposto da PJ")
func guideMonthly() {
    let m = answers().monthly(on: Seed.starter())
    #expect(m.plan == 332_000)                                               // aluguel, mercado, cachorro e Faculdade
    #expect(m.income == 485_000)
    #expect(Guide(today: today).monthly(on: Seed.starter()) == (0, 0))
}
