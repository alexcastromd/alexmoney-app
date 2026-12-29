// Testes da importação em lote com os 10 arquivos fictícios e cenários isolados.
import Foundation
import Testing
@testable import AlexmoneyCore

private let today = "2026-12-26"

private func loadFixture(_ name: String) throws -> ImportFile {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    let text = try String(contentsOf: url, encoding: .utf8)
    var file = Importer.read(text)
    file.fileName = name + ".json"
    return file
}

private let allFixtureNames = [
    "01-potes",
    "02-contas-e-agendados",
    "03-extrato-banco-lua",
    "04-extrato-banco-sol",
    "05-fatura-banco-sol-black-2026-12",
    "06-fatura-banco-lua-2026-12",
    "07-fatura-banco-mar-2027-01",
    "08-fatura-banco-rio-2027-01",
    "09-fatura-banco-sol-black-2027-01-parcial",
    "10-fatura-banco-sol-gold-2027-01-parcial",
]

@Test("lote dos 10 arquivos em app vazio: ordem, saldos, faturas, Pix único e sem duplicar")
func fullBatch10Files() throws {
    // Carrega fora de ordem (invertido) para provar que o lote ordena corretamente.
    let files = try allFixtureNames.reversed().map(loadFixture)
    let state = ImportBatchState(files: files)
    let plan = ImportBatch.plan(on: Budget(), state: state, today: today)

    #expect(plan.bad == 0)
    #expect(plan.missing.isEmpty)
    #expect(plan.files.allSatisfy { ($0.gap ?? 0) == 0 })

    // No arquivo 09, exatamente 3 parcelas aparecem como "já lançado" e o parcelamento novo (1/12) vem marcado.
    let file09 = try #require(plan.files.first { $0.fileName == "09-fatura-banco-sol-black-2027-01-parcial.json" })
    let alreadyPosted = file09.rows.filter { $0.skip == "já lançado" }
    #expect(alreadyPosted.count == 3)
    let newRefinance = try #require(file09.rows.first { $0.tx.desc == "Parcelamento de fatura" && $0.tx.first == 1 && $0.tx.n == 12 })
    #expect(newRefinance.on && !newRefinance.blocked)

    var budget = Budget()
    ImportBatch.commit(plan, into: &budget)
    Engine.postDue(&budget, today: today)

    // Contagens: 14 potes do arquivo 01 + 1 pote criado pelo empréstimo (regra do app) = 15 potes no orçamento.
    let loanPots = Set(budget.loanList.map(\.cat))
    let userPots = budget.catList.filter { !$0.hidden && !loanPots.contains($0.id) }
    #expect(userPots.count == 14)
    #expect(budget.catList.filter { !$0.hidden }.count == 15)
    #expect(budget.accountList.filter { !$0.isCard }.count == 3)
    #expect(budget.accountList.filter(\.isCard).count == 5)
    #expect(budget.loans.count == 1)
    #expect(budget.recs.count == 12)

    func accId(_ name: String) -> String { budget.accountList.first { Importer.plain($0.name) == Importer.plain(name) }!.id }
    func open(_ card: String, _ inv: String) -> Int {
        Engine.invoices(budget, accId(card), today: today).list.first { $0.inv == inv }?.open ?? -1
    }

    // Saldos das contas
    #expect(Engine.accountBalance(budget, accId("Banco Lua conta")) == 315_950)
    #expect(Engine.accountBalance(budget, accId("Banco Sol conta")) == 67_463)
    #expect(Engine.accountBalance(budget, accId("Banco Rio conta")) == 2_500)

    // Faturas em aberto
    #expect(open("Banco Lua", "2026-12") == 12_800)
    #expect(open("Banco Sol Black", "2026-12") == 0)
    #expect(open("Banco Sol Black", "2027-01") == 76_490)
    #expect(open("Banco Mar", "2027-01") == 8_115)
    #expect(open("Banco Rio", "2027-01") == 42_473)
    #expect(open("Banco Sol Gold", "2027-01") == 63_290)

    // Pix de 1.000,00 do João Exemplo entre Banco Lua conta e Banco Sol conta vira uma transferência só.
    let luaId = accId("Banco Lua conta"), solId = accId("Banco Sol conta")
    let joaoTransfers = budget.txList.filter { $0.kind == .transfer && $0.acc == luaId && $0.to == solId && $0.v == 100_000 }
    #expect(joaoTransfers.count == 1)
    let joaoOthers = budget.txList.filter { $0.kind != .transfer && $0.v == 100_000 && Importer.plain($0.desc).contains("joao exemplo") }
    #expect(joaoOthers.isEmpty)

    // A conta sempre fecha: dinheiro nas contas = livre + potes + estouro no cartão.
    let calc = Engine.compute(budget, until: "2027-01")
    for m in ["2026-12", "2027-01"] {
        let r = try #require(calc.months[m])
        let pots = r.cats.values.map(\.avail).reduce(0, +)
        #expect(r.cash == r.rta + pots + r.overCard)
    }

    // Reimportar todos os 10 arquivos de novo não pode duplicar nada.
    let snapshot = (budget.accounts.count, budget.cats.count, budget.loans.count, budget.recs.count, budget.tx.count)
    let again = ImportBatch.plan(on: budget, state: ImportBatchState(files: files), today: today)
    #expect(again.activeRowCount == 0)
    var budget2 = budget
    ImportBatch.commit(again, into: &budget2)
    #expect((budget2.accounts.count, budget2.cats.count, budget2.loans.count, budget2.recs.count, budget2.tx.count) == snapshot)
    #expect(Engine.accountBalance(budget2, accId("Banco Lua conta")) == 315_950)
    #expect(Engine.accountBalance(budget2, accId("Banco Sol conta")) == 67_463)
    #expect(Engine.invoices(budget2, accId("Banco Sol Black"), today: today).list.first { $0.inv == "2027-01" }?.open == 76_490)

    // Saldo depois das faturas = contas (3.859,13) − faturas atuais (2.031,68) = 1.827,45 (empréstimos só como informação).
    let calcFull = Engine.compute(budget, until: "2027-12")
    let cards = budget.accountList.filter { $0.isCard && !$0.archived }.compactMap { Engine.cardStatus(budget, calcFull, $0.id, today: today) }
    let w = Engine.wealth(budget, cards: cards)
    #expect(w.cash == 385_913)
    #expect(w.bills == 203_168)
    #expect(w.loans == 240_000)
    #expect(w.net == 182_745)

    // Em cada cartão, fatura atual + parcelas futuras = total devido (inclusive quando a atual já fechou).
    for c in cards {
        #expect(c.toPay + c.upcoming == c.totalDue)
    }
    // Banco Rio já fechou em 25/12: a fatura de 02/2027 (110,00 + 62,00 + 30,00 = 202,00) entra em parcelas futuras.
    let rio = try #require(cards.first { $0.card.name == "Banco Rio" })
    #expect(rio.next.inv == "2027-01" && rio.toPay == 42_473)
    #expect(rio.upcoming == 11_000 + 11 * 6_200 + 2 * 3_000)
    #expect(rio.upcoming > rio.future)
    #expect(rio.toPay + rio.upcoming == rio.totalDue)

    // 5 faturas parceladas, somando 360,00 por mês, sem compras parceladas comuns.
    let refs = Engine.refinancings(budget, cards: cards)
    #expect(refs.count == 5)
    #expect(refs.reduce(0) { $0 + $1.parcel } == 36_000)

    let byCard = Dictionary(grouping: refs, by: \.cardName)
    let solBlack = try #require(byCard["Banco Sol Black"]).sorted { $0.ends < $1.ends }
    #expect(solBlack.count == 2)
    #expect(solBlack[0].left == 9 && solBlack[0].parcel == 9_500 && solBlack[0].started == "2026-11" && solBlack[0].ends == "2027-10" && solBlack[0].balance == 85_500 && solBlack[0].total == 12)
    #expect(solBlack[1].left == 11 && solBlack[1].parcel == 5_500 && solBlack[1].started == "2027-01" && solBlack[1].ends == "2027-12" && solBlack[1].balance == 60_500 && solBlack[1].total == 12)

    let rioRefs = try #require(byCard["Banco Rio"]).sorted { $0.ends < $1.ends }
    #expect(rioRefs.count == 2)
    #expect(rioRefs[0].left == 1 && rioRefs[0].parcel == 11_000 && rioRefs[0].started == "2026-09" && rioRefs[0].ends == "2027-02" && rioRefs[0].balance == 11_000 && rioRefs[0].total == 6)
    #expect(rioRefs[1].left == 11 && rioRefs[1].parcel == 6_200 && rioRefs[1].started == "2027-01" && rioRefs[1].ends == "2027-12" && rioRefs[1].balance == 68_200 && rioRefs[1].total == 12)

    let solGold = try #require(byCard["Banco Sol Gold"])
    #expect(solGold.count == 1)
    #expect(solGold[0].left == 11 && solGold[0].parcel == 3_800 && solGold[0].started == "2027-01" && solGold[0].ends == "2027-12" && solGold[0].balance == 41_800 && solGold[0].total == 12)
}

@Test("só o arquivo 03 em app vazio: cria Banco Lua conta e resolve pagamento do cartão inexistente")
func file03Alone() throws {
    let f03 = try loadFixture("03-extrato-banco-lua")
    var state = ImportBatchState(files: [f03])
    let initial = ImportBatch.plan(on: Budget(), state: state, today: today)

    // Oferece criar "Banco Lua conta" com saldo 900,00 em 2026-12-01 e o cartão "Banco Lua" do pagamento de 100,00.
    let luaCash = try #require(initial.missing.first { $0.type == .cash })
    #expect(luaCash.name == "Banco Lua conta" && luaCash.balance == 90_000 && luaCash.date == "2026-12-01" && !luaCash.confirmed)
    let luaCard = try #require(initial.missing.first { $0.type == .card })
    #expect(luaCard.name == "Banco Lua" && luaCard.fromTransfer && luaCard.close == nil && luaCard.due == nil)
    // Nada é criado antes da confirmação.
    #expect(initial.staged.accounts.isEmpty)

    // Caminho A: confirmar conta e lançar pagamento de 100,00 como gasto.
    var confirmedCash = luaCash; confirmedCash.confirmed = true
    var asExpense = luaCard; asExpense.action = .asExpense
    state.missing[luaCash.id] = confirmedCash
    state.missing[luaCard.id] = asExpense
    let planA = ImportBatch.plan(on: Budget(), state: state, today: today)
    #expect(planA.activeRowCount == 7)
    var budgetA = Budget()
    ImportBatch.commit(planA, into: &budgetA)
    let accA = try #require(budgetA.accountList.first { !$0.isCard })
    #expect(accA.name == "Banco Lua conta" && budgetA.accountList.filter(\.isCard).isEmpty)
    #expect(Engine.accountBalance(budgetA, accA.id) == 315_950)
    // Reimportar não duplica.
    let againA = ImportBatch.plan(on: budgetA, state: ImportBatchState(files: [f03]), today: today)
    #expect(againA.activeRowCount == 0)

    // Caminho B: confirmar conta e criar também o cartão Banco Lua (informando fechamento e vencimento).
    var createCard = luaCard; createCard.action = .create; createCard.close = 3; createCard.due = 10; createCard.confirmed = true
    state.missing[luaCard.id] = createCard
    let planB = ImportBatch.plan(on: Budget(), state: state, today: today)
    #expect(planB.activeRowCount == 7)
    var budgetB = Budget()
    ImportBatch.commit(planB, into: &budgetB)
    #expect(budgetB.accountList.filter(\.isCard).count == 1)
    let accB = try #require(budgetB.accountList.first { !$0.isCard })
    #expect(Engine.accountBalance(budgetB, accB.id) == 315_950)
    #expect(budgetB.txList.contains { $0.kind == .transfer && $0.v == 10_000 })
}

@Test("só o arquivo 07 em app vazio: sugere vencimento dia 3 e pede fechamento sem inventar")
func file07Alone() throws {
    let f07 = try loadFixture("07-fatura-banco-mar-2027-01")
    var state = ImportBatchState(files: [f07])
    let initial = ImportBatch.plan(on: Budget(), state: state, today: today)

    let card = try #require(initial.missing.first)
    #expect(card.type == .card && card.name == "Banco Mar" && card.due == 3 && card.close == nil)
    #expect(card.validationError != nil && !card.canConfirmCreate)
    #expect(initial.staged.accounts.isEmpty)

    // Depois de informar o fechamento (dia 23) e confirmar, cria o cartão e importa os 5 itens.
    var filled = card; filled.close = 23; filled.confirmed = true
    state.missing[card.id] = filled
    let ready = ImportBatch.plan(on: Budget(), state: state, today: today)
    #expect(ready.activeRowCount == 5)
    var budget = Budget()
    ImportBatch.commit(ready, into: &budget)
    let mar = try #require(budget.accountList.first { $0.isCard })
    #expect(mar.name == "Banco Mar" && mar.close == 23 && mar.due == 3)
    #expect(Engine.invoices(budget, mar.id, today: today).list.first { $0.inv == "2027-01" }?.open == 8_115)
    // Reimportar não duplica.
    let again = ImportBatch.plan(on: budget, state: ImportBatchState(files: [f07]), today: today)
    #expect(again.activeRowCount == 0)
}

@Test("pagamento de fatura sem tipo: diferencia por palavra e pergunta quando empata entre dois cartões")
func statementPaymentDisambiguation() {
    var b = Budget()
    b.accounts["solc"] = Account(id: "solc", name: "Banco Sol conta", type: .cash, ord: 0)
    b.accounts["black"] = Account(id: "black", name: "Banco Sol Black", type: .card, close: 4, due: 11, ord: 1)
    b.accounts["gold"] = Account(id: "gold", name: "Banco Sol Gold", type: .card, close: 7, due: 14, ord: 2)

    let rows = Importer.parseFile(#"""
    [
      {"data":"2026-12-12","valor":-1500,"descricao":"Pagamento de fatura Black"},
      {"data":"2026-12-13","valor":-400,"descricao":"Pagamento de fatura Gold"},
      {"data":"2026-12-14","valor":-300,"descricao":"Pagamento de fatura Banco Sol"},
      {"data":"2026-12-15","valor":-200,"descricao":"Pagamento de fatura Black","tipo":"gasto"}
    ]
    """#)
    let p = Importer.propose(b, "solc", rows, flip: false, today: today)
    #expect(p[0].tx.kind == .transfer && p[0].tx.to == "black" && p[0].on)
    #expect(p[1].tx.kind == .transfer && p[1].tx.to == "gold" && p[1].on)
    // Empate entre Black e Gold: não escolhe o primeiro, pergunta!
    #expect(!p[2].on && Set(p[2].choices) == Set(["black", "gold"]))
    // Com "tipo": "gasto", respeita gasto mesmo citando fatura do cartão.
    #expect(p[3].tx.kind == .expense && p[3].tx.to == nil && p[3].on)

    // Depois da escolha da pessoa, entra como transferência para o cartão escolhido.
    let chosen = Importer.propose(b, "solc", rows, flip: false, today: today, paymentChoices: [2: .card("gold")])
    #expect(chosen[2].tx.kind == .transfer && chosen[2].tx.to == "gold" && chosen[2].on)
}

@Test("conta e cartão com mesmo nome: não bloqueia, permite renomear ou escolher existente")
func sameNameCollision() throws {
    var b = Seed.starter()
    b.accounts["c1"] = Account(id: "c1", name: "Carteira", type: .cash, ord: 0)
    let f = Importer.read(#"{"cartoes":[{"nome":"Carteira","fechamento":5,"vencimento":12}]}"#)
    var state = ImportBatchState(files: [f])
    let p1 = ImportBatch.plan(on: b, state: state, today: today)
    let item = try #require(p1.items.first)
    #expect(item.collision)

    // Renomear na tela resolve o conflito sem bloquear.
    state.itemResolutions[item.id] = .rename("Carteira cartão")
    let p2 = ImportBatch.plan(on: b, state: state, today: today)
    #expect(p2.items[0].on && p2.items[0].problem == nil && !p2.items[0].collision)
    var out = b
    ImportBatch.commit(p2, into: &out)
    #expect(out.accountList.contains { $0.isCard && $0.name == "Carteira cartão" })
}

@Test("saldo_anterior positivo lança dívida quando a fatura anterior não está no app e não duplica")
func previousBalanceDebt() throws {
    var b = Seed.starter()
    b.accounts["c"] = Account(id: "c", name: "Banco Sol Black", type: .card, close: 4, due: 11, ord: 0)
    let f = Importer.read(#"""
    {
      "fatura": {"cartao":"Banco Sol Black","vencimento":"2027-01-11","total":550,"saldo_anterior":450},
      "lancamentos": [{"data":"2026-12-20","valor":100,"descricao":"Mercado Flor"}]
    }
    """#)
    let plan = ImportBatch.plan(on: b, state: ImportBatchState(files: [f]), today: today)
    #expect(plan.activeRowCount == 2)
    ImportBatch.commit(plan, into: &b)
    let invs = Engine.invoices(b, "c", today: today).list
    #expect(invs.first { $0.inv == "2026-12" }?.open == 45_000)
    #expect(invs.first { $0.inv == "2027-01" }?.open == 10_000)
    // Reimportar não duplica nem o saldo anterior nem a compra.
    let again = ImportBatch.plan(on: b, state: ImportBatchState(files: [f]), today: today)
    #expect(again.activeRowCount == 0)
}

@Test("plano em lote mantém correspondência de potes, estorno parcelado e edições por linha")
func batchPlanCategoriesRefundAndEdits() throws {
    var b = Budget()
    b.accounts["card"] = Account(id: "card", name: "Nubank", type: .card, close: 3, due: 10, ord: 0)
    b.cats = [
        "hid": Pot(id: "hid", name: "Mercado", group: "Casa", ord: 0, hidden: true),
        "mer": Pot(id: "mer", name: "Mercado", group: "Casa", ord: 1),
        "rou": Pot(id: "rou", name: "Roupas", group: "Pessoal", ord: 2),
    ]
    b.put(Tx(id: "orig", acc: "card", cat: "rou", v: 60_000, date: "2026-11-10", desc: "Loja Norte", n: 6))

    let f = Importer.read(#"""
    {
      "fatura": {"cartao":"Nubank","vencimento":"2027-01-10"},
      "lancamentos": [
        {"data":"2026-12-10","valor":120,"descricao":"Compra bairro","pote":"Mercado"},
        {"data":"2026-12-12","valor":-600,"descricao":"Estorno Loja Norte"},
        {"data":"2026-12-15","valor":50,"descricao":"Item ignorado"}
      ]
    }
    """#)
    var state = ImportBatchState(files: [f])
    let initialPlan = ImportBatch.plan(on: b, state: state, today: today)
    let initialFile = try #require(initialPlan.files.first)
    #expect(initialPlan.activeRowCount == 3)
    #expect(initialFile.rows[0].tx.cat == "mer")

    var disableRow = BatchRowEdit()
    disableRow.on = false
    state.rowEdits[BatchRowKey(fileIndex: 0, rowId: 2)] = disableRow
    var changePot = BatchRowEdit()
    changePot.cat = "rou"
    changePot.catSet = true
    state.rowEdits[BatchRowKey(fileIndex: 0, rowId: 0)] = changePot

    let plan = ImportBatch.plan(on: b, state: state, today: today)
    let filePlan = try #require(plan.files.first)
    #expect(plan.activeRowCount == 2)
    #expect(filePlan.rows[0].on && filePlan.rows[0].tx.cat == "rou")
    #expect(filePlan.rows[1].on && filePlan.rows[1].tx.kind == .refund && filePlan.rows[1].tx.n == 6 && filePlan.rows[1].tx.first == 2)
    #expect(!filePlan.rows[2].on)

    ImportBatch.commit(plan, into: &b)
    #expect(b.tx.count == 3)
    #expect(b.tx.values.contains { $0.desc == "Compra bairro" && $0.cat == "rou" })
    #expect(b.tx.values.contains { $0.kind == .refund && $0.n == 6 && $0.first == 2 })
}
