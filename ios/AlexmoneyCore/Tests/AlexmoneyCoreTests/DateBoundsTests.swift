import Foundation
import Testing
@testable import AlexmoneyCore

@Test("Dates.add e Dates.year mantêm quatro dígitos sem virar para cinco nem inverter para 0000-12")
func dateBoundaryClamping() {
    #expect(Dates.year(-5) == "0000")
    #expect(Dates.year(0) == "0000")
    #expect(Dates.year(9999) == "9999")
    #expect(Dates.year(10_000) == "9999")
    #expect(Dates.year(Int.max) == "9999")
    #expect(Dates.year(Int.min) == "0000")

    #expect(Dates.add("9999-12", 1) == "9999-12")
    #expect(Dates.add("9999-12", 100) == "9999-12")
    #expect(Dates.add("0000-01", -1) == "0000-01")
    #expect(Dates.add("0000-01", -100) == "0000-01")

    // Datas válidas em 1990...2150 continuam exatas.
    #expect(Dates.add("2026-01", -1) == "2025-12")
    #expect(Dates.add("2026-12", 1) == "2027-01")
    #expect(Dates.add("1990-01", 12) == "1991-01")
    #expect(Dates.add("2150-12", -12) == "2149-12")
}

@Test("floorDiv e aritmética de Dates não estouram com Int.max, Int.min e anos gigantes")
func dateOverflowSafety() {
    #expect(floorDiv(0, 12) == 0)
    #expect(floorDiv(-1, 12) == -1)
    #expect(floorDiv(-12, 12) == -1)
    #expect(floorDiv(-13, 12) == -2)
    #expect(floorDiv(10, 0) == 0)
    #expect(floorDiv(Int.min, -1) == Int.max)
    #expect(floorDiv(Int.min, 1) == Int.min)
    #expect(floorDiv(Int.min, 12) == (Int.min / 12) - 1)
    #expect(floorDiv(Int.max, 12) == Int.max / 12)

    #expect(Dates.add("9999-12", Int.max) == "9999-12")
    #expect(Dates.add("0000-01", Int.min) == "0000-01")
    #expect(Dates.add("9223372036854775807-01", 1) == "9999-12")
    #expect(Dates.add("9223372036854775807-01", Int.max) == "9999-12")
    #expect(Dates.add("-9223372036854775808-01", -1) == "0000-01")

    #expect(Dates.diff("0000-01", "9223372036854775807-12") == Int.max)
    #expect(Dates.diff("9223372036854775807-12", "0000-01") == Int.min)

    #expect(Dates.from(number: Int.max) == "9999-12-31")
    #expect(Dates.from(number: Int.min) == "0000-01-01")
    #expect(Dates.number("0000-01-01") == -719_528)
    #expect(Dates.number("9999-12-31") == 2_932_896)
    #expect(Dates.from(number: Dates.number("0000-01-01")) == "0000-01-01")
    #expect(Dates.from(number: Dates.number("9999-12-31")) == "9999-12-31")
    #expect(Dates.number("9223372036854775807-99-99") == 2_932_896)

    #expect(Dates.add(days: Int.max, to: "2026-01-01") == "9999-12-31")
    #expect(Dates.add(days: Int.min, to: "2026-01-01") == "0000-01-01")
    #expect(Dates.add(days: 1, to: "9999-12-31") == "9999-12-31")
    #expect(Dates.add(days: -1, to: "0000-01-01") == "0000-01-01")

    // 9999-12-31 é feriado (31/12); businessDay precisa parar sem travar no teto.
    #expect(Dates.businessDay("9999-12-31") == "9999-12-31")
}

@Test("Engine.compute, free e shortfall terminam em passos limitados para datas extremas ou vazias")
func engineComputeFreeShortfallBounds() {
    let emptyUntil = Engine.compute(mk([start(10_000)]), until: "")
    #expect(emptyUntil.months.isEmpty)

    let extremeBudget = mk(
        [start(10_000, "cc", "0000-01-01"), buy("cc", "mer", 2_000, "2026-01-10")],
        ["0000-01": ["mer": 5_000], "9999-12": ["mer": 5_000]]
    )
    let clamped = Engine.compute(extremeBudget, until: "9999-12")
    #expect(clamped.start == "1990-01")
    #expect(clamped.until == "2150-12")
    #expect(clamped.months.count <= 2400)
    #expect(clamped.months["1990-01"] != nil)
    #expect(clamped.months["2150-12"] != nil)

    let minClamped = Engine.compute(mk([start(10_000, "cc", "0000-01-01")]), until: "0000-01")
    #expect(minClamped.start == "1990-01")
    #expect(minClamped.until == "1990-01")
    #expect(minClamped.months.count == 1)

    // Calc montado manualmente no limite 9999-12 não pode entrar em laço infinito em free/shortfall.
    var boundaryCalc = Calc()
    boundaryCalc.start = "9999-12"
    boundaryCalc.until = "9999-12"
    boundaryCalc.months["9999-12"] = MonthResult(
        month: "9999-12", cats: [:], income: 0, earned: 0, assigned: 0,
        rta: 10_000, overCash: 2_000, overCard: 0, cash: 10_000
    )
    #expect(Engine.free(boundaryCalc, "9999-12") == 10_000)
    #expect(Engine.shortfall(boundaryCalc, "9999-12") == 0)

    var wideCalc = Calc()
    wideCalc.start = "0000-01"
    wideCalc.until = "9999-12"
    wideCalc.months["0000-01"] = MonthResult(
        month: "0000-01", cats: [:], income: 0, earned: 0, assigned: 0,
        rta: 10_000, overCash: 2_000, overCard: 0, cash: 10_000
    )
    #expect(Engine.free(wideCalc, "0000-01") == 10_000)
    #expect(Engine.shortfall(wideCalc, "0000-01") == 0)
}

@Test("Engine.targetNeed e Engine.invoices tratam datas extremas e vazias sem travar")
func engineTargetNeedAndInvoicesBounds() {
    let calc = Engine.compute(mk([start(100_000)]), until: "2026-06")

    let invalidBy = Pot(id: "mer", name: "Mercado", target: Goal(t: .by, v: 120_000, by: "0000-01", rep: 1, since: "0000-01"))
    #expect(Engine.targetNeed(invalidBy, calc, "2026-01").ask == 0)

    let maxBy = Pot(id: "mer", name: "Mercado", target: Goal(t: .by, v: 120_000, by: "9999-12", rep: 12, since: "2026-01"))
    #expect(Engine.targetNeed(maxBy, calc, "2026-01").ask == 0)

    let emptyBy = Pot(id: "mer", name: "Mercado", target: Goal(t: .by, v: 120_000, by: "", rep: 1, since: ""))
    #expect(Engine.targetNeed(emptyBy, calc, "").ask == 0)

    let b = mk([start(100_000), buy("nu", "mer", 10_000, "2026-01-10")])
    #expect(Engine.invoices(b, "nu", today: "0000-01-01").list.isEmpty)
    #expect(Engine.invoices(b, "nu", today: "9999-12-31").list.isEmpty)
    #expect(Engine.invoices(b, "nu", today: "").list.isEmpty)
    #expect(!Engine.invoices(b, "nu", today: "2026-01-15").list.isEmpty)
}

@Test("Budget.apply recusa agendados com datas malformadas, fora da faixa ou antigas demais")
func importApplyScheduleBounds() throws {
    var b = mk([start(100_000)])

    func scheduleItem(next: String, freq: Frequency = .month) -> ImportItem {
        ImportItem(what: .schedule(ScheduleRow(v: 10_000, desc: "Aluguel", acc: "Conta", to: nil, cat: "Mercado", freq: freq, next: next)))
    }

    #expect(throws: Invalid.self) { try b.apply(scheduleItem(next: ""), usual: "cc", today: "2026-04-01") }
    #expect(throws: Invalid.self) { try b.apply(scheduleItem(next: "0000-01-01"), usual: "cc", today: "2026-04-01") }
    #expect(throws: Invalid.self) { try b.apply(scheduleItem(next: "9999-12-31"), usual: "cc", today: "2026-04-01") }
    #expect(throws: Invalid.self) { try b.apply(scheduleItem(next: "2026-04-10"), usual: "cc", today: "") }
    #expect(throws: Invalid.self) { try b.apply(scheduleItem(next: "2026-04-10"), usual: "cc", today: "0000-01-01") }
    #expect(throws: Invalid.self) { try b.apply(scheduleItem(next: "2026-04-10"), usual: "cc", today: "9999-12-31") }

    // Semanal de 1990 até 2150 excede o teto de 2400 iterações e falha de forma limpa.
    #expect(throws: Invalid.self) { try b.apply(scheduleItem(next: "1990-01-01", freq: .week), usual: "cc", today: "2150-01-01") }

    // Recorrente válido no passado recente continua avançando para a próxima ocorrência.
    try b.apply(scheduleItem(next: "2026-01-10", freq: .month), usual: "cc", today: "2026-04-01")
    #expect(b.recList.first?.next == "2026-04-10")
}
