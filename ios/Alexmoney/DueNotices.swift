import AlexmoneyCore
import Foundation
import UserNotifications

/// Avisos de vencimento, marcados no próprio iPhone: na véspera e no dia, às 9h.
enum DueNotices {
    static let key = "avisos"

    static func ask() async -> Bool { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false }

    /// Troca todos os avisos marcados pelos de agora. O iOS guarda no máximo 64.
    static func schedule(_ list: [Reminder]) {
        let center = UNUserNotificationCenter.current(), calendar = Calendar(identifier: .gregorian)
        center.removeAllPendingNotificationRequests()
        if !UserDefaults.standard.bool(forKey: key) { return }
        var out: [(when: Date, id: String, title: String, body: String)] = []
        for r in list {
            for (before, word) in [(1, "amanhã"), (0, "hoje")] {
                let day = Dates.date(Dates.add(days: -before, to: r.due))
                guard let when = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day), when > .now else { continue }
                out.append((when, "\(r.id)-\(before)", "\(r.name) vence \(word)", reais(r.amount)))
            }
        }
        for n in out.sorted(by: { $0.when < $1.when }).prefix(60) {
            let content = UNMutableNotificationContent()
            content.title = n.title; content.body = n.body; content.sound = .default
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: n.when)
            center.add(UNNotificationRequest(identifier: n.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }
}
