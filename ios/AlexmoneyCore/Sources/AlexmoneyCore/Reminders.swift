// O que vence nos próximos dias: faturas, contas agendadas e parcelas de empréstimo. Só no iPhone.
import Foundation

public struct Reminder: Equatable, Identifiable, Sendable {
    public var id: String
    /// Dia em que dá para pagar: em fim de semana ou feriado, o dia útil seguinte.
    public var due: String
    public var name: String
    public var amount: Int
    /// De onde veio, para a tela abrir o lugar certo.
    public var source: Source

    public enum Source: Equatable, Sendable { case invoice(card: String), scheduled(String), loan(String) }
}

/// Um agendado numa data.
public struct Scheduled: Equatable, Identifiable, Sendable {
    public var rec: Recurring
    public var date: String
    public var id: String { "\(rec.id)-\(date)" }
}

extension Engine {
    /// Os agendados que caem no mês, em ordem de data.
    public static func scheduled(_ b: Budget, in m: String) -> [Scheduled] {
        var out: [Scheduled] = []
        for r in b.recList {
            var date: String? = r.next, k = 0
            while let d = date, Dates.month(d) <= m, k < 600 {
                if Dates.month(d) == m { out.append(Scheduled(rec: r, date: d)) }
                date = nextDate(r.freq, day: r.day, after: d); k += 1
            }
        }
        return out.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    public static func reminders(_ b: Budget, today: String, days: Int = 60, cards: [CardStatus]? = nil) -> [Reminder] {
        let last = Dates.add(days: days, to: today)
        var out: [Reminder] = []
        if let cards {
            for st in cards where !st.card.archived {
                var rolled = st.rolled                          // o que já venceu vai junto na próxima
                for i in st.list where i.due >= today && i.due <= last && i.open + rolled > 0 {
                    out.append(Reminder(id: "fatura-\(st.card.id)-\(i.inv)", due: i.due, name: "Fatura \(st.card.name)", amount: i.open + rolled, source: .invoice(card: st.card.id)))
                    rolled = 0
                }
            }
        } else {
            for card in b.accountList where card.isCard && !card.archived {
                let r = invoices(b, card.id, today: today)
                var rolled = r.rolled                           // o que já venceu vai junto na próxima
                for i in r.list where i.due >= today && i.due <= last && i.open + rolled > 0 {
                    out.append(Reminder(id: "fatura-\(card.id)-\(i.inv)", due: i.due, name: "Fatura \(card.name)", amount: i.open + rolled, source: .invoice(card: card.id)))
                    rolled = 0
                }
            }
        }
        // Gasto agendado que sai de uma conta. No cartão, quem avisa é a fatura.
        var scheduled = Set<String>()
        for r in b.recList where r.tx.kind == .expense && !b.isCard(r.tx.acc) {
            if let c = r.tx.cat { scheduled.insert(c) }
            var date: String? = r.next, k = 0
            while let d = date, d <= last, k < 60 {
                let due = Dates.businessDay(d)
                if due >= today {
                    let name = r.tx.desc.isEmpty ? r.tx.cat.flatMap { b.cats[$0]?.name } ?? "Conta agendada" : r.tx.desc
                    out.append(Reminder(id: "agendado-\(r.id)-\(d)", due: due, name: name, amount: r.tx.v, source: .scheduled(r.id)))
                }
                date = nextDate(r.freq, day: r.day, after: d); k += 1
            }
        }
        for l in b.loanList where !scheduled.contains(l.cat) && loanStatus(b, l).left > 0 {
            for n in 0...(days / 28 + 1) {
                let m = Dates.add(Dates.month(today), n), due = Dates.businessDay(Dates.dayIn(m, max(1, l.day)))
                if due >= today && due <= last && !loanPaidThisMonth(b, l, month: m) {
                    out.append(Reminder(id: "emprestimo-\(l.id)-\(m)", due: due, name: l.name, amount: l.parcel, source: .loan(l.id)))
                }
            }
        }
        return out.sorted { ($0.due, $0.id) < ($1.due, $1.id) }
    }
}
