import AlexmoneyCore
import Foundation
import UserNotifications

/// Avisos de vencimento, marcados no próprio iPhone: na véspera e no dia, às 9h.
enum DueNotices {
    static let key = "avisos"

    @MainActor private static var task: Task<Void, Never>?

    private struct Entry {
        let id: String
        let title: String
        let body: String
        let parts: DateComponents
    }

    static func ask() async -> Bool { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false }

    /// Remove todos os avisos pendentes quando o usuário desativa os avisos.
    @MainActor static func clear() {
        let previous = task
        previous?.cancel()
        guard let previous else {
            UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
            return
        }
        task = Task {
            await previous.value
            UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        }
    }

    /// Atualiza os avisos marcados só quando algo mudou. O iOS guarda no máximo 64.
    @MainActor static func schedule(_ list: [Reminder]) {
        guard UserDefaults.standard.bool(forKey: key) else { return }
        let previous = task
        previous?.cancel()
        task = Task {
            await previous?.value
            guard !Task.isCancelled, UserDefaults.standard.bool(forKey: key) else { return }
            await sync(list)
        }
    }

    @MainActor private static func sync(_ list: [Reminder]) async {
        let center = UNUserNotificationCenter.current(), calendar = Calendar(identifier: .gregorian)
        let now = Date.now
        var out: [(when: Date, entry: Entry)] = []
        for r in list {
            for (before, word) in [(1, "amanhã"), (0, "hoje")] {
                let day = Dates.date(Dates.add(days: -before, to: r.due))
                guard let when = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day), when > now else { continue }
                let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: when)
                out.append((when, Entry(id: "\(r.id)-\(before)", title: "\(r.name) vence \(word)", body: reais(r.amount), parts: parts)))
            }
        }
        let desired = out.sorted(by: { $0.when < $1.when }).prefix(60).map(\.entry)
        let desiredIDs = Set(desired.map(\.id))

        let pending = await center.pendingNotificationRequests()
        guard !Task.isCancelled, UserDefaults.standard.bool(forKey: key) else { return }

        let pendingByID = Dictionary(pending.map { ($0.identifier, $0) }, uniquingKeysWith: { _, last in last })
        let toRemove = pending.map(\.identifier).filter { !desiredIDs.contains($0) }
        let toAdd = desired.filter { entry in
            guard let existing = pendingByID[entry.id] else { return true }
            return !matches(existing, entry)
        }
        if toRemove.isEmpty && toAdd.isEmpty { return }

        if !toRemove.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: toRemove)
        }
        for entry in toAdd {
            if Task.isCancelled || !UserDefaults.standard.bool(forKey: key) { return }
            let content = UNMutableNotificationContent()
            content.title = entry.title; content.body = entry.body; content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: entry.parts, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: entry.id, content: content, trigger: trigger))
        }
    }

    private static func matches(_ req: UNNotificationRequest, _ entry: Entry) -> Bool {
        guard req.content.title == entry.title,
              req.content.body == entry.body,
              let trigger = req.trigger as? UNCalendarNotificationTrigger,
              !trigger.repeats else { return false }
        let c = trigger.dateComponents
        return c.year == entry.parts.year
            && c.month == entry.parts.month
            && c.day == entry.parts.day
            && c.hour == entry.parts.hour
            && c.minute == entry.parts.minute
    }
}
