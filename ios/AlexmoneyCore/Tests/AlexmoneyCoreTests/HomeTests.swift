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
