// Testes de paridade do DerivedSnapshot com o motor de cálculo (Engine).
import Testing
import Foundation
@testable import AlexmoneyCore

private func makeSnapshot(_ b: Budget, today: String, revision: Int = 1) -> DerivedSnapshot {
    let calc = Engine.compute(b, until: Dates.add(Dates.month(today), 12))
    let cards = b.accountList.filter(\.isCard).compactMap { Engine.cardStatus(b, calc, $0.id, today: today) }
    return DerivedSnapshot(budget: b, cards: cards, today: today, revision: revision)
}

@Test("DerivedSnapshot bate com accountBalance, clearedBalance, cashToday e wealth")
func snapshotBalancesAndWealthParity() {
    let today = "2026-04-15"
    var b = Seed.demo(today: today)
    // Adiciona conta arquivada com saldo para garantir paridade exata de wealth vs cashToday.
    b.accounts["old_cash"] = Account(id: "old_cash", name: "Banco Antigo conta", type: .cash, ord: 99, archived: true)
    b.put(Tx(id: "old_s", kind: .start, acc: "old_cash", v: 12_345, date: "2026-01-01", desc: "Saldo antigo", clr: true))
    // Adiciona transferência e gasto não conferido.
    let cashIds = b.accountList.filter { !$0.isCard && !$0.archived }.map(\.id)
    if let firstCash = cashIds.first {
        b.put(Tx(id: "unclr_1", kind: .expense, acc: firstCash, cat: "mer", v: 4_567, date: "2026-04-10", desc: "Padaria Café", clr: false))
        b.put(Tx(id: "self_tr", kind: .transfer, acc: firstCash, to: firstCash, v: 5_000, date: "2026-04-11", desc: "Mesmo banco", clr: false))
    }

    let calc = Engine.compute(b, until: Dates.add(Dates.month(today), 12))
    let cards = b.accountList.filter(\.isCard).compactMap { Engine.cardStatus(b, calc, $0.id, today: today) }
    let snap = DerivedSnapshot(budget: b, cards: cards, today: today, revision: 3)

    #expect(snap.revision == 3)
    #expect(snap.transactions == b.txList)
    #expect(snap.transactionsReversed == Array(b.txList.reversed()))
    #expect(snap.accounts == b.accountList)
    #expect(snap.pots == b.catList)
    #expect(snap.loans == b.loanList)
    #expect(snap.recurring == b.recList)
    #expect(snap.groups == b.groupList)

    for a in b.accountList {
        #expect(snap.accountBalance(a.id) == Engine.accountBalance(b, a.id))
        #expect(snap.clearedBalance(a.id) == Engine.clearedBalance(b, a.id))
    }
    #expect(snap.accountBalance("inexistente") == 0)
    #expect(snap.clearedBalance("inexistente") == 0)

    let expectedCashToday = b.accountList.filter { !$0.archived && !$0.isCard }.reduce(0) { $0 + Engine.accountBalance(b, $1.id) }
    #expect(snap.cashToday == expectedCashToday)
    #expect(snap.wealth == Engine.wealth(b, cards: cards.filter { !$0.card.archived }))
    #expect(snap.wealth == Engine.wealth(b, calc, today: today))
}

@Test("DerivedSnapshot bate com loanStatus, loanPaidThisMonth e totalLoanDebt")
func snapshotLoansParity() throws {
    let today = "2026-05-10"
    var b = Budget()
    b.accounts["cc"] = Account(id: "cc", name: "Nubank conta", type: .cash, ord: 0)
    b.cats["emp1"] = Pot(id: "emp1", name: "Carro", group: "Dívidas", ord: 0)
    b.cats["emp2"] = Pot(id: "emp2", name: "Faculdade", group: "Dívidas", ord: 1)
    b.loans["l1"] = Loan(id: "l1", name: "Financiamento", cat: "emp1", parcel: 100_000, left: 24, rate: 1.5, day: 15, since: "2026-01-01")
    b.loans["l2"] = Loan(id: "l2", name: "Estudos", cat: "emp2", parcel: 50_000, left: 10, rate: 0, day: 20, since: "")
    b.put(Tx(id: "s1", kind: .start, acc: "cc", v: 1_000_000, date: "2026-01-01"))
    b.put(Tx(id: "p1", kind: .expense, acc: "cc", cat: "emp1", v: 100_000, date: "2026-01-15"))
    b.put(Tx(id: "p2", kind: .expense, acc: "cc", cat: "emp1", v: 200_000, date: "2026-02-15"))
    b.put(Tx(id: "p3", kind: .expense, acc: "cc", cat: "emp1", v: 100_000, date: "2026-05-05"))
    b.put(Tx(id: "p4", kind: .expense, acc: "cc", cat: "emp2", v: 10_000, date: "2026-05-02"))
    b.put(Tx(id: "r1", kind: .refund, acc: "cc", cat: "emp1", v: 20_000, date: "2026-05-06"))

    let snap = makeSnapshot(b, today: today)
    let now = Dates.month(today)
    var expectedTotal = 0
    for l in b.loanList {
        let engineStatus = Engine.loanStatus(b, l)
        let snapStatus = snap.loanStatus(l.id)
        #expect(snapStatus.left == engineStatus.left)
        #expect(snapStatus.balance == engineStatus.balance)
        #expect(snap.isLoanPaidThisMonth(l.id) == Engine.loanPaidThisMonth(b, l, month: now))
        expectedTotal += engineStatus.balance
    }
    #expect(snap.totalLoanDebt == expectedTotal)
    #expect(snap.isLoanPaidThisMonth("l1") == true)
    #expect(snap.isLoanPaidThisMonth("l2") == false)
}

@Test("Engine.reminders com cards pré-calculados e DerivedSnapshot.reminders batem com Engine.reminders")
func snapshotRemindersParity() throws {
    let today = "2026-03-20"
    var b = Seed.demo(today: today)
    let cashId = b.accountList.first { !$0.isCard && !$0.archived }!.id
    try b.schedule(Tx(id: "rec_ask", kind: .expense, acc: cashId, cat: "mer", v: 15_000, date: "2026-03-19", desc: "Aluguel"), .month, id: "ask1", ask: true, today: today)
    b.recs["ask1"]?.postponed = today
    try b.schedule(Tx(id: "rec_ask2", kind: .expense, acc: cashId, cat: "mer", v: 8_000, date: "2026-03-20", desc: "Luz"), .month, id: "ask2", ask: true, today: today)

    let calc = Engine.compute(b, until: Dates.add(Dates.month(today), 12))
    let cards = b.accountList.filter(\.isCard).compactMap { Engine.cardStatus(b, calc, $0.id, today: today) }
    let snap = DerivedSnapshot(budget: b, cards: cards, today: today)

    #expect(Engine.reminders(b, today: today, days: 60, cards: cards) == Engine.reminders(b, today: today, days: 60))
    #expect(Engine.reminders(b, today: today, days: 7, cards: cards) == Engine.reminders(b, today: today, days: 7))
    #expect(snap.reminders == Engine.reminders(b, today: today, days: 7))
    #expect(snap.receivables == Engine.receivables(b))
    #expect(snap.pendingConfirmations == Engine.pendingConfirmations(b, today: today, includePostponed: false))
    #expect(snap.pendingConfirmationsAll == Engine.pendingConfirmations(b, today: today, includePostponed: true))
    let expectedUpcoming = Engine.scheduled(b, in: Dates.month(today)).filter { !($0.rec.ask && $0.date <= today) }
    #expect(snap.upcomingThisMonth == expectedUpcoming)
}

@Test("DerivedSnapshot bate com Engine.receivables (adiantamento de terceiros) e Engine.scheduled (dia útil)")
func snapshotReceivablesAndBusinessDayParity() throws {
    let today = "2026-04-02"
    var b = Budget()
    b.accounts["cc"] = Account(id: "cc", name: "Nubank conta", type: .cash, ord: 0)
    b.cats["mer"] = Pot(id: "mer", name: "Mercado", group: "Casa", ord: 0)
    b.put(Tx(id: "e1", kind: .expense, acc: "cc", cat: "mer", v: 20_000, date: "2026-04-01", desc: "Compras", share: 10_000, who: "Mãe"))
    b.put(Tx(id: "i1", kind: .income, acc: "cc", v: 6_000, date: "2026-04-02", desc: "Pix", who: "mae "))
    try b.schedule(Tx(id: "sal", kind: .income, acc: "cc", v: 500_000, date: "2026-04-07", desc: "Salário"), .month, id: "r_nth", nth: 5, today: today)

    let snap = makeSnapshot(b, today: today)
    #expect(snap.receivables == Engine.receivables(b))
    #expect(snap.receivables.first?.left == 4_000)
    let expectedUpcoming = Engine.scheduled(b, in: Dates.month(today)).filter { !($0.rec.ask && $0.date <= today) }
    #expect(snap.upcomingThisMonth == expectedUpcoming)
}

@Test("DerivedSnapshot pré-computa accountTags, visiblePotGroups e searchIndex")
func snapshotTagsGroupsAndSearchIndex() {
    let today = "2026-04-15"
    var b = Budget()
    b.groups = ["Casa", "Lazer"]
    b.accounts["a1"] = Account(id: "a1", name: "Nubank conta", type: .cash, ord: 0)
    b.accounts["c1"] = Account(id: "c1", name: "Nubank", type: .card, close: 5, due: 12, ord: 1)
    b.accounts["c2"] = Account(id: "c2", name: "XP", type: .card, close: 10, due: 17, ord: 2)
    b.accounts["a2"] = Account(id: "a2", name: "Minha conta", type: .cash, ord: 3)
    b.cats["p1"] = Pot(id: "p1", name: "Alimentação", group: "Casa", ord: 0, pinned: true)
    b.cats["p2"] = Pot(id: "p2", name: "Cinema", group: "Lazer", ord: 1)
    b.cats["p3"] = Pot(id: "p3", name: "Antigo", group: "Casa", ord: 2, hidden: true)
    b.put(Tx(id: "t1", kind: .expense, acc: "c1", cat: "p1", v: 123_456, date: "2026-04-10", desc: "Café Pão de Açúcar", note: "Almoço"))
    b.put(Tx(id: "t2", kind: .expense, acc: "a1", v: 5_000, date: "2026-04-11", desc: "Dividida", split: [SplitPart(cat: "p1", v: 3_000), SplitPart(cat: "p2", v: 2_000)]))

    let snap = makeSnapshot(b, today: today)

    // Account tags: Nubank cartão colide com Nubank conta; XP não colide; Minha conta mantém o nome.
    #expect(snap.accountTags["a1"] == "Nubank")
    #expect(snap.accountTags["c1"] == "Cartão Nubank")
    #expect(snap.accountTags["c2"] == "XP")
    #expect(snap.accountTags["a2"] == "Minha conta")

    // Pot groups (apenas potes visíveis)
    #expect(snap.visiblePotGroups.map(\.name) == ["Casa", "Lazer"])
    #expect(snap.visiblePotGroups[0].pots.map(\.id) == ["p1"])
    #expect(snap.visiblePotGroups[1].pots.map(\.id) == ["p2"])
    #expect(snap.hiddenPots.map(\.id) == ["p3"])
    #expect(snap.pinnedPots.map(\.id) == ["p1"])

    // Search index: sem acento, minúsculas, valor com e sem separador de milhar, nota e potes (inclusive split).
    let s1 = snap.searchText(for: "t1")
    #expect(s1.contains("cafe pao de acucar"))
    #expect(s1.contains("almoco"))
    #expect(s1.contains("1234,56"))
    #expect(s1.contains("1.234,56"))
    #expect(s1.contains("alimentacao"))

    let s2 = snap.searchText(for: "t2")
    #expect(s2.contains("dividida"))
    #expect(s2.contains("50,00"))
    #expect(s2.contains("alimentacao"))
    #expect(s2.contains("cinema"))
}
