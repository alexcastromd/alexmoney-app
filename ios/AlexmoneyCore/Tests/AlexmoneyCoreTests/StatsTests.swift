// Testes das estatísticas (Resumo, Potes, Detalhe de Pote, Top lugares e Comprometimento Futuro).
import Foundation
import Testing
@testable import AlexmoneyCore

private func sampleStatsBudget() -> Budget {
    var b = Budget()
    b.groups = ["Dia a dia", "Fixos"]
    b.cats["mer"] = Pot(id: "mer", name: "Mercado", group: "Dia a dia", ord: 0)
    b.cats["ass"] = Pot(id: "ass", name: "Assinaturas", group: "Fixos", ord: 1)
    b.cats["rou"] = Pot(id: "rou", name: "Roupas", group: "Dia a dia", ord: 2)
    b.accounts["c1"] = Account(id: "c1", name: "Banco Teste conta", type: .cash, ord: 0)
    b.accounts["k1"] = Account(id: "k1", name: "Cartão Teste", type: .card, close: 5, due: 12, ord: 1)

    // Saldo inicial em nov/26 (não deve contar como renda no periodSummary)
    b.put(Tx(id: "s1", kind: .start, acc: "c1", v: 100_000, date: "2026-11-01", desc: "Saldo inicial"))

    // Novembro/26: renda 5.000, Mercado 1.000, Assinaturas 100
    b.put(Tx(id: "n1", kind: .income, acc: "c1", v: 500_000, date: "2026-11-05", desc: "Salário"))
    b.put(Tx(id: "n2", kind: .expense, acc: "c1", cat: "mer", v: 100_000, date: "2026-11-10", desc: "Supermercado Central"))
    b.put(Tx(id: "n3", kind: .expense, acc: "k1", cat: "ass", v: 5_000, date: "2026-11-12", desc: "Streaming Vídeo"))
    b.put(Tx(id: "n4", kind: .expense, acc: "k1", cat: "ass", v: 5_000, date: "2026-11-15", desc: "Música Plus"))

    // Dezembro/26: renda 6.000, Mercado 1.200 (2 compras no mesmo mercado + 1 conta dividida), Assinaturas 120, compra 3x de 480 (160/mês: dez, jan, fev) + compra estornada
    b.put(Tx(id: "d1", kind: .income, acc: "c1", v: 600_000, date: "2026-12-05", desc: "Salário"))
    b.put(Tx(id: "d2", kind: .expense, acc: "c1", cat: "mer", v: 70_000, date: "2026-12-08", desc: "Supermercado Central 01"))
    b.put(Tx(id: "d3", kind: .expense, acc: "c1", cat: "mer", v: 30_000, date: "2026-12-18", desc: "Supermercado Central"))
    // Conta dividida: 400 total, 200 de outra pessoa → só 200 conta no pote Mercado
    b.put(Tx(id: "d4", kind: .expense, acc: "c1", cat: "mer", v: 40_000, date: "2026-12-20", desc: "Churrasco", share: 20_000, who: "Irmão"))
    b.put(Tx(id: "d5", kind: .expense, acc: "k1", cat: "ass", v: 7_000, date: "2026-12-12", desc: "Streaming Vídeo"))
    b.put(Tx(id: "d6", kind: .expense, acc: "k1", cat: "ass", v: 5_000, date: "2026-12-15", desc: "Música Plus"))
    // Parcelado 3x de 160,00 (dez/26, jan/27, fev/27)
    b.put(Tx(id: "d7", kind: .expense, acc: "k1", cat: "rou", v: 48_000, date: "2026-12-10", desc: "Loja de Tênis", n: 3))
    // Compra e estorno integral: deve sumir dos lugares
    b.put(Tx(id: "d8", kind: .expense, acc: "k1", cat: "rou", v: 25_000, date: "2026-12-11", desc: "Loja Cancelada"))
    b.put(Tx(id: "d9", kind: .refund, acc: "k1", cat: "rou", v: 25_000, date: "2026-12-12", desc: "Loja Cancelada"))
    return b
}

@Test("estatísticas: resumo do período calcula entradas reais, sobra, taxa e variação vs. mês anterior")
func statsPeriodSummary() {
    let b = sampleStatsBudget()
    let calc = Engine.compute(b, until: "2027-06")

    // Dezembro: renda = 6.000,00; gastos = Mercado 1.200 + Assinaturas 120 + Tênis(1/3) 160 = 1.480,00
    // Novembro: gastos = 1.000 + 100 = 1.100,00 -> variação = +35%
    let s = Engine.periodSummary(calc, months: ["2026-12"])
    #expect(s.income == 600_000)
    #expect(s.spent == 148_000)
    #expect(s.saved == 452_000)
    #expect(s.savingsRate == 75)
    #expect(s.previousSpent == 110_000)
    #expect(s.deltaPct == 35)
}

@Test("estatísticas: potes, detalhe do pote e agrupamento de estabelecimentos (com estorno e conta dividida)")
func statsPotsAndPlaces() throws {
    let b = sampleStatsBudget()
    let calc = Engine.compute(b, until: "2027-06")

    let pots = Engine.potStats(calc, months: ["2026-12"], current: "2026-12")
    #expect(pots.map(\.id) == ["mer", "rou", "ass"])
    // Mercado: 1.200 em dez vs. média anterior 1.000 -> +20%
    #expect(pots[0].total == 120_000 && pots[0].monthlyAverage == 100_000 && pots[0].deltaPct == 20)
    // Assinaturas: 120 em dez vs. média anterior 100 -> +20%
    #expect(pots[2].total == 12_000 && pots[2].monthlyAverage == 10_000 && pots[2].deltaPct == 20)

    // Detalhe de Mercado: agrupa "Supermercado Central 01" + "Supermercado Central" (1.000 em 2x) e conta só os 200 da parte própria no Churrasco
    let merDetail = Engine.potDetail(b, calc, catId: "mer", months: ["2026-12"], current: "2026-12")
    #expect(merDetail.total == 120_000)
    #expect(merDetail.monthly.count == 6)
    #expect(merDetail.highestMonth?.month == "2026-12" && merDetail.highestMonth?.value == 120_000)
    #expect(merDetail.places.count == 2)
    #expect(merDetail.places[0].count == 2 && merDetail.places[0].total == 100_000 && merDetail.places[0].average == 50_000)
    #expect(merDetail.places[1].name == "Churrasco" && merDetail.places[1].total == 20_000)

    // Detalhe de Assinaturas em 2 meses (nov+dez): mostra cada serviço separado com média mensal e anualizado
    let assDetail = Engine.potDetail(b, calc, catId: "ass", months: ["2026-11", "2026-12"], current: "2026-12")
    #expect(assDetail.places.count == 2)
    #expect(assDetail.places[0].name == "Streaming Vídeo" && assDetail.places[0].count == 2 && assDetail.places[0].total == 12_000)
    #expect(assDetail.places[0].monthlyAverage == 6_000 && assDetail.places[0].annualized == 72_000)

    // Estorno integral ("Loja Cancelada") não aparece nos top lugares
    let allPlaces = Engine.topPlaces(b, months: ["2026-12"], limit: 10)
    #expect(!allPlaces.contains { $0.name.contains("Cancelada") })
}

@Test("estatísticas: comprometimento futuro soma parcelas, empréstimos e fixos sem duplicar e aponta alívio")
func statsFutureCommitment() throws {
    var b = sampleStatsBudget()
    // Empréstimo: 3 parcelas restantes de 350,00 (jan, fev, mar/27)
    try b.saveLoan(id: nil, name: "Empréstimo Teste", parcel: 35_000, left: 3, rate: 1.0, day: 10, today: "2026-12-26")
    let loanPot = try #require(b.loanList.first?.cat)

    // Agendado mensal de Aluguel (1.800,00) + agendado no pote do empréstimo (NÃO deve somar duas vezes!)
    b.recs["alu"] = Recurring(
        id: "alu",
        tx: Tx(kind: .expense, acc: "c1", cat: "ass", v: 180_000, desc: "Aluguel"),
        freq: .month,
        day: 5,
        next: "2027-01-05"
    )
    b.recs["dupLoan"] = Recurring(
        id: "dupLoan",
        tx: Tx(kind: .expense, acc: "c1", cat: loanPot, v: 35_000, desc: "Parcela empréstimo"),
        freq: .month,
        day: 10,
        next: "2027-01-10"
    )

    let future = Engine.futureCommitment(b, from: "2026-12", count: 6)
    #expect(future.months.map(\.month) == ["2027-01", "2027-02", "2027-03", "2027-04", "2027-05", "2027-06"])

    // Jan/27: 160 (Tênis 2/3) + 350 (Empréstimo 1/3) + 1.800 (Aluguel) = 2.310
    #expect(future.months[0].parcels == 16_000 && future.months[0].loans == 35_000 && future.months[0].fixed == 180_000)
    // Fev/27: 160 (Tênis 3/3) + 350 (Empréstimo 2/3) + 1.800 = 2.310
    #expect(future.months[1].parcels == 16_000 && future.months[1].loans == 35_000 && future.months[1].fixed == 180_000)
    // Mar/27: 0 (Tênis acabou!) + 350 (Empréstimo 3/3) + 1.800 = 2.150
    #expect(future.months[2].parcels == 0 && future.months[2].loans == 35_000 && future.months[2].fixed == 180_000)
    // Abr/27: 0 + 0 (Empréstimo acabou!) + 1.800 = 1.800
    #expect(future.months[3].parcels == 0 && future.months[3].loans == 0 && future.months[3].fixed == 180_000)

    // Parcelas acabando: Tênis (fev/27, faltam 2) e Empréstimo Teste (mar/27, faltam 3)
    #expect(future.ending.count == 2)
    #expect(future.ending[0].name == "Loja de Tênis" && future.ending[0].lastMonth == "2027-02" && future.ending[0].remaining == 2 && !future.ending[0].isLoan)
    #expect(future.ending[1].name == "Empréstimo Teste" && future.ending[1].lastMonth == "2027-03" && future.ending[1].remaining == 3 && future.ending[1].isLoan)

    // Alívio máximo nos 6 meses: a partir de abr/27 cai 510,00/mês (160 + 350)
    let relief = try #require(future.relief)
    #expect(relief.month == "2027-04" && relief.savedPerMonth == 51_000)
}
