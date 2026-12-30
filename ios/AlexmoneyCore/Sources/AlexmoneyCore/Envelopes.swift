// Modo Envelopes: um valor para o mês, dividido em envelopes. É um plano de quanto gastar: não reserva nem distribui dinheiro.
// O envelope é o mesmo pote dos lançamentos; aqui ele só tem um limite por mês.
import Foundation

/// Chave do valor do mês inteiro em `Budget.envelopes`; as outras chaves são potes.
public let envelopeTotalKey = "_total"

public struct EnvelopeSummary: Equatable, Sendable {
    /// Quanto se quer gastar no mês; 0 enquanto a pessoa não disse.
    public var total = 0
    /// Pote → valor do envelope.
    public var values: [String: Int] = [:]
    /// Pote → gasto do mês. Sem pote fica em `noCategory`.
    public var spent: [String: Int] = [:]
    /// Pote → o que está agendado e ainda vai cair no mês. Só no mês atual e nos que vêm.
    public var coming: [String: Int] = [:]

    public var spentTotal: Int { spent.values.reduce(0, +) }
    public var comingTotal: Int { coming.values.reduce(0, +) }
    /// Ainda dá para gastar no mês.
    public var left: Int { total - spentTotal }
    public var divided: Int { values.values.reduce(0, +) }
    public var unassigned: Int { total - divided }
    public func remaining(_ key: String) -> Int { (values[key] ?? 0) - (spent[key] ?? 0) }
    /// Gasto em potes sem envelope e sem pote.
    public var outside: Int { spent.filter { (values[$0.key] ?? 0) == 0 }.values.reduce(0, +) }
}

extension Engine {
    /// O mês sem valores próprios repete os do último mês que tem.
    public static func envelopePlan(_ b: Budget, _ month: String) -> [String: Int] {
        b.envelopes.keys.filter { $0 <= month }.max().flatMap { b.envelopes[$0] } ?? [:]
    }

    /// Todo gasto do mês conta, na conta ou no cartão (parcela no mês dela); pagar a fatura não.
    /// Ficam de fora o imposto da PJ e as parcelas de fatura parcelada, que já contaram quando a compra foi feita.
    public static func envelopeSpent(_ b: Budget, _ month: String) -> [String: Int] {
        var out: [String: Int] = [:]
        for t in b.tx.values where t.isPurchase {
            for l in expand(t, b.accounts) where l.month == month && countsInEnvelopes(b, l.cat) && !(l.n > 1 && Importer.isRefinanced(t.desc)) {
                out[l.cat, default: 0] += l.own
            }
        }
        return out.filter { $0.value != 0 }
    }

    private static func countsInEnvelopes(_ b: Budget, _ key: String) -> Bool {
        cardId(key) == nil && key != "par" && key != b.settings.taxCat
    }

    public static func envelopes(_ b: Budget, _ month: String, today: String) -> EnvelopeSummary {
        var s = EnvelopeSummary()
        var plan = envelopePlan(b, month)
        s.total = plan.removeValue(forKey: envelopeTotalKey) ?? 0
        s.values = plan
        s.spent = envelopeSpent(b, month)
        let now = Dates.month(today)
        if month >= now {
            var coming = upcoming(b, month, today: today)
            // Parcela de empréstimo sem agendamento e ainda não paga também vai cair.
            let scheduled = Set(b.recs.values.filter { $0.tx.kind == .expense }.compactMap(\.tx.cat))
            for l in b.loanList where !scheduled.contains(l.cat) && loanStatus(b, l).left > 0 && !loanPaidThisMonth(b, l, month: month) {
                coming[l.cat, default: 0] += l.parcel
            }
            s.coming = coming.filter { countsInEnvelopes(b, $0.key) && $0.value != 0 }
        }
        return s
    }

    /// Sugestão para o primeiro mês: a meta mensal do pote, a parcela do empréstimo ou a média dos últimos três meses.
    public static func envelopeSuggestion(_ b: Budget, _ month: String) -> [String: Int] {
        var byMonth: [String: [String: Int]] = [
            Dates.add(month, -1): [:],
            Dates.add(month, -2): [:],
            Dates.add(month, -3): [:],
        ]
        for t in b.tx.values where t.isPurchase {
            for l in expand(t, b.accounts) where byMonth[l.month] != nil && countsInEnvelopes(b, l.cat) && !(l.n > 1 && Importer.isRefinanced(t.desc)) {
                byMonth[l.month]?[l.cat, default: 0] += l.own
            }
        }
        var past: [String: Int] = [:], months = 0
        for raw in byMonth.values {
            let spent = raw.filter { $0.value != 0 }
            if spent.isEmpty { continue }
            months += 1
            for (k, v) in spent { past[k, default: 0] += v }
        }
        var loansByCat: [String: Int] = [:]
        for l in b.loanList where loanStatus(b, l).left > 0 {
            loansByCat[l.cat, default: 0] += l.parcel
        }
        var out: [String: Int] = [:]
        for p in b.catList where !p.hidden && countsInEnvelopes(b, p.id) {
            let loan = loansByCat[p.id] ?? 0
            let goal = p.target.flatMap { $0.t == .by ? nil : $0.v } ?? 0
            let v = max(loan, goal > 0 ? goal : max(0, past[p.id] ?? 0) / max(1, months))
            if v > 0 { out[p.id] = v }
        }
        return out
    }
}

extension Budget {
    /// Guarda o valor do mês e o de cada envelope. Os meses seguintes sem valor próprio passam a repetir este.
    public mutating func setEnvelopes(_ month: String, total: Int, values: [String: Int]) {
        var m = values.filter { $0.value > 0 }
        if total > 0 { m[envelopeTotalKey] = total }
        envelopes[month] = m.isEmpty ? nil : m
    }
    public mutating func setEnvelope(_ month: String, _ key: String, _ v: Int) {
        envelopes[month, default: [:]][key] = v <= 0 ? nil : v
        if envelopes[month]?.isEmpty == true { envelopes[month] = nil }
    }
}
