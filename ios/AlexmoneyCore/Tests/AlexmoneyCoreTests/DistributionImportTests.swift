// Testes da importação do bloco "distribuicao" (regras 1 a 10 + cenário completo com dados fictícios).
import Foundation
import Testing
@testable import AlexmoneyCore

private let today = "2026-12-26"

/// Cenário base do teste: Conta Teste (1.000 inicial em 01/12 + 2.000 renda em 05/12 - 600 Mercado - 150 Luz), Cartão Teste sem compras.
private func makeTestBudget() -> (budget: Budget, accId: String, cardId: String, mercadoId: String, luzId: String) {
    var b = Budget()
    b.groups = ["Dia a dia", "Contas"]
    b.cats["mer"] = Pot(id: "mer", name: "Mercado", group: "Dia a dia", ord: 0)
    b.cats["luz"] = Pot(id: "luz", name: "Luz", group: "Contas", ord: 1)
    b.accounts["conta"] = Account(id: "conta", name: "Conta Teste", type: .cash, ord: 0)
    b.accounts["cartao"] = Account(id: "cartao", name: "Cartão Teste", type: .card, close: 5, due: 12, ord: 1)

    b.put(Tx(id: "t1", kind: .start, acc: "conta", v: 100_000, date: "2026-12-01", desc: "Saldo inicial"))
    b.put(Tx(id: "t2", kind: .income, acc: "conta", v: 200_000, date: "2026-12-05", desc: "Renda teste"))
    b.put(Tx(id: "t3", kind: .expense, acc: "conta", cat: "mer", v: 60_000, date: "2026-12-10", desc: "Compra Mercado"))
    b.put(Tx(id: "t4", kind: .expense, acc: "conta", cat: "luz", v: 15_000, date: "2026-12-12", desc: "Conta de Luz"))
    return (b, "conta", "cartao", "mer", "luz")
}

private let sampleDistributionJSON = #"""
{
  "distribuicao": [
    { "mes": "2026-12", "pote": "Mercado", "valor": 700.00 },
    { "mes": "2026-12", "pote": "Luz", "valor": 150.00 },
    { "mes": "2026-12", "cartao": "Cartão Teste", "valor": 400.00 }
  ]
}
"""#

@Test("distribuição: cenário completo, conferência, reimportação idempotente, atualização parcial, zerar e desfazer")
func distributionFullScenario() throws {
    let base = makeTestBudget()
    var budget = base.budget

    // ANTES: Conta 2.250,00; livre 3.000,00; Mercado -600,00; Luz -150,00
    let calcBefore = Engine.compute(budget, until: "2026-12")
    let cardsBefore = budget.accountList.filter(\.isCard).compactMap { Engine.cardStatus(budget, calcBefore, $0.id, today: today) }
    let wealthBefore = Engine.wealth(budget, cards: cardsBefore)
    let txCountBefore = budget.tx.count

    #expect(Engine.accountBalance(budget, base.accId) == 225_000)
    #expect(Engine.free(calcBefore, "2026-12") == 300_000)
    #expect(calcBefore.envelope("2026-12", base.mercadoId).avail == -60_000)
    #expect(calcBefore.envelope("2026-12", base.luzId).avail == -15_000)
    #expect(calcBefore.envelope("2026-12", cardKey(base.cardId)).avail == 0)

    // Lê e planeja o exemplo
    let file = Importer.read(sampleDistributionJSON)
    #expect(file.error == nil && file.bad == 0 && file.rows.isEmpty && file.items.isEmpty)
    #expect(file.distributions.count == 3)

    let plan = ImportBatch.plan(on: budget, state: ImportBatchState(files: [file]), today: today)
    #expect(plan.canImport && plan.activeDistributionCount == 3)
    #expect(!plan.exceedsFree && plan.unresolvedDistributionDuplicates == 0)

    let dec = try #require(plan.distributionMonths.first)
    #expect(dec.month == "2026-12")
    #expect(dec.freeBefore == 300_000)
    #expect(dec.freeAfter == 175_000)
    #expect(dec.shortfall == 0)
    #expect(dec.rows.allSatisfy { $0.on && $0.currentValue == 0 })

    // Guarda snapshot para testar Desfazer (Regra 9)
    let beforeImport = budget
    ImportBatch.commit(plan, into: &budget)

    // DEPOIS: Conta 2.250,00; livre 1.750,00; Mercado 100,00; Luz 0,00; reserva Cartão Teste 400,00
    let calcAfter = Engine.compute(budget, until: "2026-12")
    let cardsAfter = budget.accountList.filter(\.isCard).compactMap { Engine.cardStatus(budget, calcAfter, $0.id, today: today) }
    let wealthAfter = Engine.wealth(budget, cards: cardsAfter)

    let conta = Engine.accountBalance(budget, base.accId)
    let livre = Engine.free(calcAfter, "2026-12")
    let mercado = calcAfter.envelope("2026-12", base.mercadoId).avail
    let luz = calcAfter.envelope("2026-12", base.luzId).avail
    let reservaCartao = calcAfter.envelope("2026-12", cardKey(base.cardId)).avail

    #expect(conta == 225_000)
    #expect(livre == 175_000)
    #expect(mercado == 10_000)
    #expect(luz == 0)
    #expect(reservaCartao == 40_000)
    // Conferência: 1.750 + 100 + 0 + 400 = 2.250, igual à conta
    #expect(livre + mercado + luz + reservaCartao == conta)

    // Regra 6: não cria lançamento e não muda saldo de conta, valor de fatura nem patrimônio
    #expect(budget.tx.count == txCountBefore)
    #expect(wealthAfter == wealthBefore)
    #expect(cardsAfter.first?.totalDue == cardsBefore.first?.totalDue)

    // Regra 1: importar de novo o mesmo arquivo não muda nada
    let planAgain = ImportBatch.plan(on: budget, state: ImportBatchState(files: [file]), today: today)
    #expect(planAgain.allDistributions.allSatisfy { $0.unchanged })
    var budgetAgain = budget
    ImportBatch.commit(planAgain, into: &budgetAgain)
    #expect(budgetAgain == budget)

    // Regra 1 + 2: importar só Mercado = 800,00 → Mercado 200,00, livre 1.650,00, resto igual
    let onlyMercado = Importer.read(#"{"distribuicao":[{"mes":"2026-12","pote":"Mercado","valor":800.00}]}"#)
    let planMercado = ImportBatch.plan(on: budget, state: ImportBatchState(files: [onlyMercado]), today: today)
    let decM = try #require(planMercado.distributionMonths.first)
    #expect(decM.freeBefore == 175_000 && decM.freeAfter == 165_000)
    #expect(decM.rows.first?.currentValue == 70_000 && decM.rows.first?.value == 80_000)

    let beforeSecond = budget
    ImportBatch.commit(planMercado, into: &budget)
    let calcM = Engine.compute(budget, until: "2026-12")
    #expect(calcM.envelope("2026-12", base.mercadoId).avail == 20_000)
    #expect(Engine.free(calcM, "2026-12") == 165_000)
    #expect(calcM.envelope("2026-12", base.luzId).avail == 0)
    #expect(calcM.envelope("2026-12", cardKey(base.cardId)).avail == 40_000)
    #expect(Engine.accountBalance(budget, base.accId) == 225_000)

    // Valor 0 zera o distribuído do pote
    let zeroMercado = Importer.read(#"{"distribuicao":[{"mes":"2026-12","pote":"Mercado","valor":0}]}"#)
    let planZero = ImportBatch.plan(on: budget, state: ImportBatchState(files: [zeroMercado]), today: today)
    var budgetZero = budget
    ImportBatch.commit(planZero, into: &budgetZero)
    #expect(budgetZero.assigned["2026-12"]?[base.mercadoId] == nil)
    let calcZero = Engine.compute(budgetZero, until: "2026-12")
    #expect(calcZero.envelope("2026-12", base.mercadoId).avail == -60_000)
    #expect(Engine.free(calcZero, "2026-12") == 245_000)

    // Regra 9: Desfazer volta exatamente aos valores anteriores (inclusive registrável no histórico)
    let diffImport = try History.diff(from: beforeImport, to: beforeSecond)
    #expect(!diffImport.isEmpty)
    budget = beforeImport
    let calcUndone = Engine.compute(budget, until: "2026-12")
    #expect(Engine.free(calcUndone, "2026-12") == 300_000)
    #expect(calcUndone.envelope("2026-12", base.mercadoId).avail == -60_000)
    #expect(calcUndone.envelope("2026-12", base.luzId).avail == -15_000)
    #expect(calcUndone.envelope("2026-12", cardKey(base.cardId)).avail == 0)
}

@Test("distribuição: aplicada por último no mesmo arquivo com contas, cartões, potes, empréstimo e lançamentos")
func distributionCombinedFileOrder() throws {
    let combined = #"""
    {
      "potes": [
        { "nome": "Mercado", "grupo": "Dia a dia" },
        { "nome": "Luz", "grupo": "Contas" }
      ],
      "contas": [
        { "nome": "Conta Teste", "saldo": 1000.00, "data": "2026-12-01" }
      ],
      "cartoes": [
        { "nome": "Cartão Teste", "fechamento": 5, "vencimento": 12 }
      ],
      "emprestimos": [
        { "nome": "Financiamento Teste", "parcela": 300.00, "faltam": 10, "juros": 1.0, "dia": 15 }
      ],
      "lancamentos": [
        { "data": "2026-12-05", "valor": 2000.00, "tipo": "renda", "conta": "Conta Teste", "descricao": "Renda" },
        { "data": "2026-12-10", "valor": 600.00, "tipo": "gasto", "conta": "Conta Teste", "pote": "Mercado", "descricao": "Mercado" },
        { "data": "2026-12-12", "valor": 150.00, "tipo": "gasto", "conta": "Conta Teste", "pote": "Luz", "descricao": "Luz" }
      ],
      "distribuicao": [
        { "mes": "2026-12", "pote": "Mercado", "valor": 700.00 },
        { "mes": "2026-12", "pote": "Luz", "valor": 150.00 },
        { "mes": "2026-12", "pote": "Financiamento Teste", "valor": 300.00 },
        { "mes": "2026-12", "cartao": "Cartão Teste", "valor": 400.00 }
      ]
    }
    """#

    let f = Importer.read(combined)
    #expect(f.error == nil && f.bad == 0)
    #expect(f.distributions.count == 4)

    let plan = ImportBatch.plan(on: Budget(), state: ImportBatchState(files: [f]), today: today)
    #expect(plan.activeDistributionCount == 4)
    let dec = try #require(plan.distributionMonths.first)
    #expect(dec.freeBefore == 300_000)
    #expect(dec.freeAfter == 145_000)

    var b = Budget()
    ImportBatch.commit(plan, into: &b)
    let calc = Engine.compute(b, until: "2026-12")
    let merId = try #require(b.pot(named: "Mercado")?.id)
    let finId = try #require(b.pot(named: "Financiamento Teste")?.id)
    let card = try #require(b.accountList.first { $0.isCard })
    #expect(calc.envelope("2026-12", merId).avail == 10_000)
    #expect(calc.envelope("2026-12", finId).avail == 30_000)
    #expect(calc.envelope("2026-12", cardKey(card.id)).avail == 40_000)
    #expect(Engine.free(calc, "2026-12") == 145_000)
}

@Test("distribuição: normalização de nomes, pote inexistente e nome ambíguo sem criar nem adivinhar")
func distributionNameMatchingAndDisambiguation() throws {
    var b = makeTestBudget().budget
    // Dois potes cujo nome normalizado empata ("Saúde" e "Saude")
    b.cats["s1"] = Pot(id: "s1", name: "Saúde", group: "Dia a dia", ord: 2)
    b.cats["s2"] = Pot(id: "s2", name: "Saude", group: "Extras", ord: 3)

    let json = #"""
    {
      "distribuicao": [
        { "mes": "2026-12", "pote": "  mércado  ", "valor": 500 },
        { "mes": "2026-12", "cartao": "  CARTAO   teste ", "valor": 200 },
        { "mes": "2026-12", "pote": "Pote Inexistente", "valor": 100 },
        { "mes": "2026-12", "pote": "saude", "valor": 300 }
      ]
    }
    """#
    let f = Importer.read(json)
    #expect(f.bad == 0 && f.distributions.count == 4)

    var state = ImportBatchState(files: [f])
    let p1 = ImportBatch.plan(on: b, state: state, today: today)
    let rows = try #require(p1.distributionMonths.first?.rows)

    // 0 e 1 casam por normalização (sem diferenciar maiúsculas, acentos e espaços extras)
    #expect(rows[0].status == .ready && rows[0].targetKey == "mer" && rows[0].on)
    #expect(rows[1].status == .ready && rows[1].targetKey == cardKey("cartao") && rows[1].on)
    // 2 não existe: não cria nem adivinha
    #expect(rows[2].status == .notFound && rows[2].targetKey == nil && !rows[2].on)
    // 3 é ambíguo entre s1 e s2: não adivinha
    #expect(rows[3].status == .ambiguous(["s1", "s2"]) && rows[3].targetKey == nil && !rows[3].on)
    // Nenhum pote novo foi criado
    #expect(p1.staged.cats.count == b.cats.count)

    // Usuário escolhe pular o inexistente e escolher s1 no ambíguo
    state.distributionResolutions[rows[2].id] = .skip
    state.distributionResolutions[rows[3].id] = .target("s1")
    let p2 = ImportBatch.plan(on: b, state: state, today: today)
    let rows2 = try #require(p2.distributionMonths.first?.rows)
    #expect(rows2[2].skipped && !rows2[2].on)
    #expect(rows2[3].status == .ready && rows2[3].targetKey == "s1" && rows2[3].on)
    #expect(p2.staged.assigned["2026-12"]?["s1"] == 30_000)
    #expect(p2.staged.assigned["2026-12"]?["s2"] == nil)
}

@Test("distribuição: recusa mês inválido, valor negativo/inválido, pote e cartão juntos ou ausentes")
func distributionRejections() {
    let json = #"""
    {
      "distribuicao": [
        { "mes": "2026-13", "pote": "Mercado", "valor": 100 },
        { "mes": "2026-00", "pote": "Mercado", "valor": 100 },
        { "mes": "12/2026", "pote": "Mercado", "valor": 100 },
        { "mes": "2026-12-01", "pote": "Mercado", "valor": 100 },
        { "pote": "Mercado", "valor": 100 },
        { "mes": "2026-12", "pote": "Mercado", "valor": -50 },
        { "mes": "2026-12", "pote": "Mercado", "valor": "-10,00" },
        { "mes": "2026-12", "pote": "Mercado", "valor": -0.001 },
        { "mes": "2026-12", "pote": "Mercado", "valor": "abc" },
        { "mes": "2026-12", "pote": "Mercado" },
        { "mes": "2026-12", "pote": "Mercado", "cartao": "Cartão Teste", "valor": 100 },
        { "mes": "2026-12", "valor": 100 },
        { "mes": "2026-12", "pote": "Mercado", "valor": 0 }
      ]
    }
    """#
    let f = Importer.read(json)
    // Só a última linha (valor 0) é válida; as 12 primeiras são recusadas com motivo.
    #expect(f.distributions.count == 1)
    #expect(f.distributions[0].value == 0)
    #expect(f.rejected.count == 12)
    #expect(f.bad == 12)
    #expect(f.rejected.allSatisfy { !$0.reason.isEmpty })
    #expect(f.rejected[0].reason.contains("2026-13"))
    #expect(f.rejected[5].reason.contains("negativo"))
    #expect(f.rejected[10].reason.contains("não os dois"))
    #expect(f.rejected[11].reason.contains("pote ou do cartão"))
}

@Test("distribuição: linha repetida para mesmo pote e mês avisa e pede escolha sem somar")
func distributionDuplicateRowNoSumming() throws {
    let b = makeTestBudget().budget
    let json = #"""
    {
      "distribuicao": [
        { "mes": "2026-12", "pote": "Mercado", "valor": 700.00 },
        { "mes": "2026-12", "pote": "  mércado ", "valor": 500.00 },
        { "mes": "2026-12", "pote": "Luz", "valor": 150.00 }
      ]
    }
    """#
    let f = Importer.read(json)
    var state = ImportBatchState(files: [f])

    // Sem escolha: nenhuma das duas repetidas entra e NUNCA soma (1.200)
    let p1 = ImportBatch.plan(on: b, state: state, today: today)
    #expect(p1.unresolvedDistributionDuplicates == 1)
    let dec1 = try #require(p1.distributionMonths.first)
    #expect(dec1.duplicates.count == 1)
    #expect(p1.staged.assigned["2026-12"]?["mer"] == nil)
    #expect(p1.staged.assigned["2026-12"]?["luz"] == 15_000)

    // Escolher a segunda linha (500,00)
    let group = dec1.duplicates[0]
    state.distributionDuplicates[group.id] = .keep(group.rowIds[1])
    let p2 = ImportBatch.plan(on: b, state: state, today: today)
    #expect(p2.unresolvedDistributionDuplicates == 0)
    #expect(p2.staged.assigned["2026-12"]?["mer"] == 50_000)

    // Escolher pular o grupo repetido
    state.distributionDuplicates[group.id] = .skip
    let p3 = ImportBatch.plan(on: b, state: state, today: today)
    #expect(p3.unresolvedDistributionDuplicates == 0)
    #expect(p3.staged.assigned["2026-12"]?["mer"] == nil)
}

@Test("distribuição: total acima do livre avisa quanto falta sem cortar valores, e desmarcar linha recalcula")
func distributionExceedsFreeAndUncheck() throws {
    let b = makeTestBudget().budget
    // Livre antes = 3.000,00; distribuindo 3.600,00 -> faltam 600,00
    let json = #"""
    {
      "distribuicao": [
        { "mes": "2026-12", "pote": "Mercado", "valor": 2000.00 },
        { "mes": "2026-12", "pote": "Luz", "valor": 1600.00 }
      ]
    }
    """#
    let f = Importer.read(json)
    var state = ImportBatchState(files: [f])

    let p1 = ImportBatch.plan(on: b, state: state, today: today)
    let dec1 = try #require(p1.distributionMonths.first)
    #expect(p1.exceedsFree && dec1.exceedsFree)
    #expect(dec1.freeBefore == 300_000)
    #expect(dec1.freeAfter == -60_000)
    #expect(dec1.shortfall == 60_000)
    // Não corta valores sozinho: mantém exatamente 2.000 e 1.600
    #expect(p1.staged.assigned["2026-12"]?["mer"] == 200_000)
    #expect(p1.staged.assigned["2026-12"]?["luz"] == 160_000)

    // Desmarcar Luz (1.600,00) -> sobra 1.000,00 livre e some o aviso
    state.disabledDistributions.insert(dec1.rows[1].id)
    let p2 = ImportBatch.plan(on: b, state: state, today: today)
    let dec2 = try #require(p2.distributionMonths.first)
    #expect(!p2.exceedsFree && dec2.shortfall == 0)
    #expect(dec2.freeBefore == 300_000 && dec2.freeAfter == 100_000)
    #expect(p2.staged.assigned["2026-12"]?["mer"] == 200_000)
    #expect(p2.staged.assigned["2026-12"]?["luz"] == nil)
}

@Test("distribuição: preserva meses e potes fora do arquivo")
func distributionPreservesOtherMonthsAndPots() throws {
    var b = makeTestBudget().budget
    b.assign("2026-11", "mer", 25_000)
    b.assign("2026-12", "luz", 15_000)

    let json = #"""
    {
      "distribuicao": [
        { "mes": "2026-12", "pote": "Mercado", "valor": 700.00 },
        { "mes": "2027-01", "pote": "Mercado", "valor": 300.00 }
      ]
    }
    """#
    let f = Importer.read(json)
    let plan = ImportBatch.plan(on: b, state: ImportBatchState(files: [f]), today: today)
    #expect(plan.distributionMonths.map(\.month) == ["2026-12", "2027-01"])

    ImportBatch.commit(plan, into: &b)
    // 2026-11 e Luz em 2026-12 ficam intactos
    #expect(b.assigned["2026-11"]?["mer"] == 25_000)
    #expect(b.assigned["2026-12"]?["luz"] == 15_000)
    #expect(b.assigned["2026-12"]?["mer"] == 70_000)
    #expect(b.assigned["2027-01"]?["mer"] == 30_000)
}
