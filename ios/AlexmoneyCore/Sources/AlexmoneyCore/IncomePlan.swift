// Plano do próximo dinheiro: para onde vai o que ainda não entrou. Só vira distribuição quando o dinheiro cai e a pessoa confirma.
import Foundation

/// O que a pessoa planejou para o dinheiro que entra em um mês. A fatura de um cartão usa a chave `cardKey`.
public struct IncomePlan: Equatable, Sendable {
    public var month: String
    /// Dia em que o primeiro dinheiro está agendado para entrar.
    public var date: String
    public var values: [String: Int]
    public init(month: String, date: String, values: [String: Int]) { self.month = month; self.date = date; self.values = values.filter { $0.value > 0 } }
}

/// O próximo dinheiro agendado, com tudo o que entra no mesmo mês.
public struct IncomeAhead: Equatable, Sendable {
    public var month: String
    /// Dia em que o primeiro valor é lançado e o dia útil em que ele cai.
    public var date: String, day: String
    public var value: Int
    public var inflows: [Inflow]
}

/// Como está o plano hoje.
public struct PlanStatus: Equatable, Sendable {
    public var month: String
    /// O dinheiro já entrou: dá para distribuir.
    public var ready: Bool
    /// O que cabe no dinheiro que há, ou no que está previsto.
    public var items: [Allocation]
    public var total: Int { items.reduce(0) { $0 + $1.value } }
}

extension Engine {
    /// Renda agendada que ainda vai entrar. A que passou da data ou espera confirmação não é previsão.
    public static func inflows(_ b: Budget, today: String, days: Int = outlookDays) -> [Inflow] {
        let last = Dates.add(days: days, to: today)
        var out: [Inflow] = []
        for r in b.recList where r.tx.kind == .income && !b.isCard(r.tx.acc) {
            var date: String? = r.next, k = 0
            while let d = date, d <= last, k < 60 {
                let day = Dates.businessDay(d), tax = r.tx.taxCat == nil ? 0 : r.tx.tax
                if d > today && day <= last {
                    out.append(Inflow(id: "entra-\(r.id)-\(d)", date: day, name: r.tx.desc.isEmpty ? "Dinheiro a entrar" : r.tx.desc, value: r.tx.v - tax, rec: r.id, posted: d))
                }
                date = r.following(d); k += 1
            }
        }
        return out.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    /// O próximo dinheiro da própria pessoa. O que é de outra não entra no plano.
    public static func incomeAhead(_ b: Budget, today: String) -> IncomeAhead? {
        let mine = inflows(b, today: today).filter { i in b.recs[i.rec].map { !isTheirs($0.tx) } ?? false }
        guard let first = mine.min(by: { $0.posted < $1.posted }) else { return nil }
        let month = Dates.month(first.posted), group = mine.filter { Dates.month($0.posted) == month }
        return IncomeAhead(month: month, date: first.posted, day: first.date, value: group.reduce(0) { $0 + $1.value }, inflows: group)
    }

    /// O orçamento como estará no dia em que o dinheiro entra: a renda do mês já lançada e o que vence até lá também.
    /// A virada do mês fica certa: o gasto no cartão do mês que acabou já é dívida da fatura.
    public static func arrival(_ b: Budget, _ a: IncomeAhead) -> Budget {
        var s = b
        for (i, x) in a.inflows.enumerated() {
            guard var t = b.recs[x.rec]?.tx else { continue }
            t.id = "plano-\(i)"; t.date = a.date
            s.put(t)
        }
        for x in a.inflows { s.recs[x.rec] = nil }
        postDue(&s, today: a.date)
        return s
    }

    /// Como está o plano salvo; nada, se não há plano, se o mês passou ou se não há dinheiro para ele.
    public static func planStatus(_ b: Budget, _ calc: Calc, today: String) -> PlanStatus? {
        guard let p = b.settings.plan, p.month >= Dates.month(today) else { return nil }
        if p.month == Dates.month(today) && today >= p.date && free(calc, p.month) > 0 {
            let items = autoAssign(b, p.month, today: today, within: p.values)
            if !items.isEmpty { return PlanStatus(month: p.month, ready: true, items: items) }
        }
        return forecastPlan(b, today: today)
    }
    /// O plano sobre o dinheiro previsto, com o que já está livre.
    static func forecastPlan(_ b: Budget, today: String) -> PlanStatus? {
        guard let p = b.settings.plan, let a = incomeAhead(b, today: today), a.month == p.month else { return nil }
        let items = autoAssign(arrival(b, a), a.month, today: a.date, within: p.values)
        return items.isEmpty ? nil : PlanStatus(month: a.month, ready: false, items: items)
    }
}

extension Budget {
    public mutating func savePlan(_ items: [Allocation], for a: IncomeAhead) {
        let p = IncomePlan(month: a.month, date: a.date, values: Dictionary(items.map { ($0.key, $0.value) }, uniquingKeysWith: +))
        settings.plan = p.values.isEmpty ? nil : p
    }
    /// Distribui de verdade. O que não coube espera outro dinheiro do mesmo mês; sem mais nada para entrar, o plano acaba.
    public mutating func applyPlan(_ items: [Allocation], in month: String, today: String) {
        add(items, in: month)
        guard var p = settings.plan else { return }
        for i in items { p.values[i.key] = (p.values[i.key] ?? 0) - i.value }
        p.values = p.values.filter { $0.value > 0 }
        let more = Engine.incomeAhead(self, today: today)?.month == p.month
        settings.plan = more && !p.values.isEmpty ? p : nil
    }
}
