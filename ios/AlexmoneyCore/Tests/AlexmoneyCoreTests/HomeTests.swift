// Início e Plano: o que falta distribuir, o que vence e os potes fixados.
import Testing
import Foundation
@testable import AlexmoneyCore

private let today = "2026-03-20"

private func base() -> Budget {
    var b = mk([Tx(id: "s", kind: .start, acc: "cc", v: 100_000, date: "2026-03-01"),
                Tx(id: "g", acc: "cc", cat: "mer", v: 5_000, date: "2026-03-10")])
    b.cats["mer"]?.target = Goal(t: .month, v: 20_000)
    return b
}
private func lacking(_ b: Budget, _ m: String = "2026-03") -> Int { Engine.lacking(b, Engine.compute(b, until: m), m, today: today) }

@Test("falta: meta e estouro, e zera quando distribui")
func lackingGoal() {
    var b = base()
    #expect(lacking(b) == 20_000)
    b.assign("2026-03", "mer", 20_000)
    #expect(lacking(b) == 0)
    b.cats["mer"]?.target = nil
    b.assign("2026-03", "mer", 1_000)
    #expect(lacking(b) == 4_000)
}

@Test("aviso diz de onde veio")
func reminderSource() throws {
    var b = base()
    try b.schedule(Tx(id: "n", acc: "cc", cat: "mer", v: 900, date: "2026-03-25", desc: "Internet"), .month, id: "r1", today: today)
    let r = Engine.reminders(b, today: today, days: 7)
    #expect(r.map(\.source) == [.scheduled("r1")])
}

@Test("pote fixado vai e volta na cópia, e quem não foi fixado não muda")
func pinnedBackup() throws {
    var b = base()
    let plain = String(decoding: try Backup.encode(b, today: today), as: UTF8.self)
    #expect(!plain.contains("pinned"))
    b.cats["mer"]?.pinned = true
    let back = try Backup.load(Backup.encode(b, today: today))
    #expect(back.cats["mer"]?.pinned == true)
    #expect(back == b)
}

@Test("agendados de cada mês: semanal repete no mês, uma vez só no dela")
func scheduledByMonth() throws {
    var b = base()
    try b.schedule(Tx(id: "n", acc: "cc", cat: "mer", v: 900, date: "2026-03-25"), .week, id: "sem", today: today)
    try b.schedule(Tx(id: "u", acc: "cc", cat: "mer", v: 100, date: "2026-04-02"), .once, id: "uma", today: today)
    #expect(Engine.scheduled(b, in: "2026-03").map(\.date) == ["2026-03-25"])
    #expect(Engine.scheduled(b, in: "2026-04").map(\.date) == ["2026-04-01", "2026-04-02", "2026-04-08", "2026-04-15", "2026-04-22", "2026-04-29"])
    #expect(Engine.scheduled(b, in: "2026-02").isEmpty)
}

@Test("potes negativos: separa gasto no cartão de gasto da conta, inclusive no caso misto")
func negativePotsSeparation() {
    var b = mk([
        start(100_000),
        buy("cc", "mer", 12_000, "2026-03-05"),     // só conta: overCash 120
        buy("nu", "laz", 8_000, "2026-03-06"),      // só cartão: overCard 80
    ], [:], [Pot(id: "mis", name: "Misto", ord: 2)])
    b.put(Tx(id: "m1", kind: .expense, acc: "cc", cat: "mis", v: 5_000, date: "2026-03-07"))
    b.put(Tx(id: "m2", kind: .expense, acc: "nu", cat: "mis", v: 9_000, date: "2026-03-08"))
    b.assign("2026-03", "mis", 2_000)               // cobre 20 da conta -> overCash 30, overCard 90

    let calc = Engine.compute(b, until: "2026-03")
    let neg = Engine.negativePots(b, calc, "2026-03")
    #expect(neg.cash == [NegativePot(id: "mer", value: 12_000), NegativePot(id: "mis", value: 3_000)])
    #expect(neg.card == [NegativePot(id: "laz", value: 8_000), NegativePot(id: "mis", value: 9_000)])
    #expect(neg.cashTotal == 15_000)
    #expect(neg.cardTotal == 17_000)
}

@Test("para distribuir maior que saldo das contas: cobre só gastos que saíram da conta sem mexer no cartão")
func coverCashOnlyWhenFreeExceedsCash() {
    var b = mk([
        start(50_000),
        buy("cc", "mer", 20_000, "2026-03-05"),     // saiu da conta (saldo = 30.000, rta = 50.000)
        buy("nu", "laz", 15_000, "2026-03-06"),     // no cartão (não reduz saldo da conta)
    ])
    let calcBefore = Engine.compute(b, until: "2026-03")
    #expect(Engine.free(calcBefore, "2026-03") == 50_000)
    #expect(calcBefore.months["2026-03"]?.cash == 30_000)
    #expect(Engine.freeExceedsCash(calcBefore, "2026-03"))

    let plan = Engine.coverCashOverspend(b, calcBefore, "2026-03")
    #expect(plan == [Allocation("mer", 20_000)])
    b.add(plan, in: "2026-03")

    let calcAfter = Engine.compute(b, until: "2026-03")
    #expect(calcAfter.envelope("2026-03", "mer").overCash == 0)
    #expect(calcAfter.envelope("2026-03", "laz").overCard == 15_000)   // cartão intacto
    #expect(Engine.free(calcAfter, "2026-03") == 30_000)
    #expect(!Engine.freeExceedsCash(calcAfter, "2026-03"))
    let m = calcAfter.months["2026-03"]!
    let pots = m.cats.values.reduce(0) { $0 + $1.avail }
    #expect(m.cash == m.rta + pots + m.overCard)
}

@Test("cobrir gastos da conta também cobre pagamento de fatura acima da reserva e lida com cheque especial")
func coverCashCoversCardPaymentOverdrawAndOverdraft() {
    var b = mk([
        start(10_000),
        buy("cc", "mer", 15_000, "2026-03-02"),     // cheque especial: saldo = -5.000
        pay("nu", 4_000, "2026-03-03"),             // pagamento sem reserva: card:nu overCash = 4.000, saldo = -9.000
    ])
    let calc = Engine.compute(b, until: "2026-03")
    #expect(Engine.freeExceedsCash(calc, "2026-03"))
    let plan = Engine.coverCashOverspend(b, calc, "2026-03")
    #expect(plan.contains(Allocation("mer", 15_000)))
    #expect(plan.contains(Allocation("card:nu", 4_000)))
    b.add(plan, in: "2026-03")
    let after = Engine.compute(b, until: "2026-03")
    #expect(after.envelope("2026-03", "mer").overCash == 0)
    #expect(after.envelope("2026-03", "card:nu").overCash == 0)
    #expect(Engine.free(after, "2026-03") == -9_000)
    #expect(!Engine.freeExceedsCash(after, "2026-03"))
}

@Test("potes negativos: inclui cartão ativo com pagamento acima da reserva em cash e ignora cartão arquivado")
func negativePotsIncludesActiveCardOverCash() {
    var b = mk([
        start(50_000, "cc", "2026-03-01"),
        pay("nu", 4_000, "2026-03-03"),                            // card:nu overCash = 4.000
        pay("it", 6_000, "2026-03-04"),                            // cartão arquivado: não deve entrar
    ])
    b.accounts["it"]?.archived = true

    let calc = Engine.compute(b, until: "2026-03")
    let neg = Engine.negativePots(b, calc, "2026-03")
    #expect(neg.cash == [NegativePot(id: "card:nu", value: 4_000)])
    #expect(neg.card.isEmpty)
    #expect(neg.cashTotal == 4_000)
    #expect(neg.cardTotal == 0)
}

