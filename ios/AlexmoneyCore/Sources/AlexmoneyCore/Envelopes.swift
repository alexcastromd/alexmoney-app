// [Modo Envelopes] Um valor para o mês, dividido em envelopes. É um plano de quanto gastar: não reserva nem distribui dinheiro.
// O envelope é o mesmo pote dos lançamentos (`Budget.cats`); aqui ele só tem um limite por mês em `Budget.envelopes`.
// NÃO confundir com `Engine.Envelope` em `Engine.swift`, que pertence ao Modo Potes.
import Foundation

/// Chave do valor do mês inteiro em `Budget.envelopes`; as outras chaves são potes.
public let envelopeTotalKey = "_total"

/// Ritmo de gasto no mês atual (só preenchido quando `month == Dates.month(today)`).
public struct EnvelopePace: Equatable, Sendable {
    public var daysTotal: Int
    public var daysElapsed: Int
    /// Inclui hoje; mínimo 1.
    public var daysRemaining: Int
    /// Quanto ainda dá para gastar por dia até o fim do mês, sem passar do total.
    public var dailyAllowance: Int
    /// Projeção linear de gasto até o fim do mês com base no ritmo atual.
    public var projectedSpend: Int

    public init(daysTotal: Int, daysElapsed: Int, daysRemaining: Int, dailyAllowance: Int, projectedSpend: Int) {
        self.daysTotal = daysTotal
        self.daysElapsed = daysElapsed
        self.daysRemaining = daysRemaining
        self.dailyAllowance = dailyAllowance
        self.projectedSpend = projectedSpend
    }
}

/// Um envelope que passou do limite no mês.
public struct EnvelopeOverrun: Equatable, Identifiable, Sendable {
    public var id: String
    public var limit: Int
    public var spent: Int
    public var over: Int

    public init(id: String, limit: Int, spent: Int) {
        self.id = id
        self.limit = limit
        self.spent = spent
        self.over = spent - limit
    }
}

/// Resumo de como o mês anterior terminou no Modo Envelopes (virada do mês).
public struct EnvelopeTurnover: Equatable, Sendable {
    public var month: String
    public var planned: Int
    public var spent: Int
    /// Positivo se economizou; negativo se passou do plano.
    public var saved: Int
    public var withinCount: Int
    public var overCount: Int

    public init(month: String, planned: Int, spent: Int, saved: Int, withinCount: Int, overCount: Int) {
        self.month = month
        self.planned = planned
        self.spent = spent
        self.saved = saved
        self.withinCount = withinCount
        self.overCount = overCount
    }
}

/// Ponto mensal de limite vs. gasto de um envelope.
public struct EnvelopeHistoryPoint: Equatable, Identifiable, Sendable {
    public var id: String { month }
    public var month: String
    public var limit: Int
    public var spent: Int

    public init(month: String, limit: Int, spent: Int) {
        self.month = month
        self.limit = limit
        self.spent = spent
    }
}

/// Presets rápidos para preencher o plano mensal de envelopes.
public enum EnvelopePlanPreset: String, CaseIterable, Sendable {
    case suggested
    case lastSpent
    case avg3m
    case committed
    case zero
}

public struct EnvelopeSummary: Equatable, Sendable {
    /// Mês consultado ("AAAA-MM").
    public var month = ""
    /// Mês de onde veio o plano ativo (pode ser anterior ao mês consultado, por herança).
    public var planMonth: String? = nil
    /// Quanto se quer gastar no mês; 0 enquanto a pessoa não disse.
    public var total = 0
    /// Pote → valor do envelope no mês.
    public var values: [String: Int] = [:]
    /// Pote → saldo positivo acumulado de meses anteriores (só em categorias com provisão ativa).
    public var carry: [String: Int] = [:]
    /// Categorias com provisão seletiva ativa neste mês ("Acumula no próximo mês").
    public var rolloverActive: Set<String> = []
    /// Pote → gasto do mês (conta na data da compra; cartão no mês de vencimento da fatura). Sem pote fica em `noCategory`.
    public var spent: [String: Int] = [:]
    /// Pote → o que está agendado e ainda vai cair no mês. Só no mês atual e nos que vêm.
    public var coming: [String: Int] = [:]
    /// Ritmo diário no mês atual; nulo em meses passados ou futuros.
    public var pace: EnvelopePace? = nil

    public init() {}

    public var isInherited: Bool { planMonth != nil && planMonth != month }
    public var hasExplicitPlan: Bool { planMonth == month && !month.isEmpty }
    public var carryTotal: Int { carry.values.reduce(0, +) }
    /// Parte do gasto do mês coberta por saldo acumulado de provisões (não consome o teto recorrente deste mês).
    public var carryUsedTotal: Int {
        var used = 0
        for (k, c) in carry where c > 0 {
            let s = max(0, spent[k] ?? 0)
            used += min(c, s)
        }
        return used
    }
    /// Saldo acumulado de provisões ainda intacto neste mês (descontado do caixa livre das faturas).
    public var carryRemainingTotal: Int { max(0, carryTotal - carryUsedTotal) }
    public var spentTotal: Int { spent.values.reduce(0, +) }
    /// Gasto que efetivamente consome o limite recorrente deste mês (descontando o que veio de provisão acumulada).
    public var spentFromMonth: Int { spentTotal - carryUsedTotal }
    public var comingTotal: Int { coming.values.reduce(0, +) }
    /// Ainda dá para gastar no mês (no plano recorrente).
    public var left: Int { total - spentFromMonth }
    /// Ainda dá para gastar contando o que está agendado para cair.
    public var projectedLeft: Int { total - spentFromMonth - comingTotal }
    public var divided: Int { values.values.reduce(0, +) }
    public var unassigned: Int { total - divided }
    public func availableLimit(_ key: String) -> Int { (carry[key] ?? 0) + (values[key] ?? 0) }
    public func remaining(_ key: String) -> Int { availableLimit(key) - (spent[key] ?? 0) }
    public func projectedRemaining(_ key: String) -> Int { availableLimit(key) - (spent[key] ?? 0) - (coming[key] ?? 0) }
    public func progress(_ key: String) -> Double {
        let v = availableLimit(key)
        if v <= 0 { return 0 }
        return Double(spent[key] ?? 0) / Double(v)
    }
    /// Gasto em potes sem envelope e sem pote.
    public var outside: Int { spent.filter { availableLimit($0.key) == 0 }.values.reduce(0, +) }
    /// Envelopes com limite definido que já passaram do limite, do maior estouro para o menor.
    public var overEnvelopes: [EnvelopeOverrun] {
        values.compactMap { key, limit -> EnvelopeOverrun? in
            let avail = availableLimit(key)
            if avail <= 0 { return nil }
            let s = spent[key] ?? 0
            if s <= avail { return nil }
            return EnvelopeOverrun(id: key, limit: avail, spent: s)
        }
        .sorted { ($0.over, $1.id) > ($1.over, $0.id) }
    }
}

extension Engine {
    /// Encontra o mês e o dicionário bruto do plano ativo para `month` (próprio ou herdado do último mês anterior).
    public static func envelopePlanSource(_ b: Budget, _ month: String) -> (month: String, plan: [String: Int])? {
        guard let src = b.envelopes.keys.filter({ $0 <= month }).max(),
              let plan = b.envelopes[src] else {
            return nil
        }
        return (src, plan)
    }

    /// O mês sem valores próprios repete os do último mês que tem.
    public static func envelopePlan(_ b: Budget, _ month: String) -> [String: Int] {
        envelopePlanSource(b, month)?.plan ?? [:]
    }

    /// Regime Híbrido de Caixa de Fatura (Padrão Brasil):
    /// - Dinheiro, Pix ou débito: mês da transação (`l.month`).
    /// - Cartão de crédito: mês de vencimento da fatura (`l.inv`), alinhando o teto ao salário que pagará a fatura.
    /// - Estorno de compra parcelada: cada parcela futura anulada vai para a fatura futura correspondente.
    public static func envelopeMonth(of l: Line, accounts: [String: Account]) -> String {
        if !l.isCard { return l.month }
        let baseInv: String
        if let inv = l.inv {
            baseInv = inv
        } else if let card = accounts[l.tx.acc] {
            baseInv = invoiceOf(card, l.date)
        } else {
            baseInv = l.month
        }
        if l.tx.kind == .refund && l.n > 1 {
            let offset = max(0, l.k - max(1, l.tx.first))
            return Dates.add(baseInv, offset)
        }
        return baseInv
    }

    /// Todo gasto do mês conta: na conta pelo dia do gasto; no cartão pelo mês de vencimento da fatura.
    /// Pagar a fatura não conta. Ficam de fora o imposto da PJ e as parcelas de fatura parcelada (entram no Já comprometido).
    public static func envelopeSpent(_ b: Budget, _ month: String) -> [String: Int] {
        return envelopeSpentByMonth(b, months: [month])[month] ?? [:]
    }

    /// Percorre `b.tx` uma única vez para agregar gastos de vários meses (evita N varreduras em médias, rollover e histórico).
    static func envelopeSpentByMonth(_ b: Budget, months: Set<String>) -> [String: [String: Int]] {
        if months.isEmpty { return [:] }
        var byMonth: [String: [String: Int]] = [:]
        for t in b.tx.values where t.isPurchase {
            for l in expand(t, b.accounts) {
                let m = envelopeMonth(of: l, accounts: b.accounts)
                if months.contains(m) && countsInEnvelopes(b, l.cat) && !(l.n > 1 && Importer.isRefinanced(t.desc)) {
                    byMonth[m, default: [:]][l.cat, default: 0] += l.own
                }
            }
        }
        var out: [String: [String: Int]] = [:]
        for (m, dict) in byMonth {
            let clean = dict.filter { $0.value != 0 }
            if !clean.isEmpty { out[m] = clean }
        }
        return out
    }

    /// Saldo acumulado positivo (provisões seletivas) vindo de meses anteriores até o início de `month`.
    /// Começa estritamente em `rollover.since`, sem retroatividade e sem herança do Modo Potes.
    public static func envelopeCarry(_ b: Budget, _ month: String) -> (carry: [String: Int], active: Set<String>) {
        var active = Set<String>()
        var minSince: String? = nil
        for (catId, cfg) in b.envelopeRollovers {
            guard cfg.enabled, cfg.since <= month, countsInEnvelopes(b, catId), b.cats[catId]?.hidden == false else { continue }
            active.insert(catId)
            if cfg.since < month {
                if let cur = minSince {
                    if cfg.since < cur { minSince = cfg.since }
                } else {
                    minSince = cfg.since
                }
            }
        }
        guard let earliest = minSince else { return ([:], active) }
        // Protege contra janelas absurdas (máx. 10 anos de rollover).
        let clampedStart = Dates.diff(earliest, month) > 120 ? Dates.add(month, -120) : earliest
        var monthSet = Set<String>()
        var cursor = clampedStart
        while cursor < month {
            monthSet.insert(cursor)
            cursor = Dates.add(cursor, 1)
        }
        let spentByMonth = envelopeSpentByMonth(b, months: monthSet)
        var carry: [String: Int] = [:]
        for catId in active {
            guard let cfg = b.envelopeRollovers[catId], cfg.since < month else { continue }
            var m = max(clampedStart, cfg.since)
            var balance = 0
            while m < month {
                let limit = envelopePlan(b, m)[catId] ?? 0
                let spent = spentByMonth[m]?[catId] ?? 0
                balance = max(0, balance + limit - spent)
                m = Dates.add(m, 1)
            }
            if balance > 0 { carry[catId] = balance }
        }
        return (carry, active)
    }

    /// Quanto do saldo acumulado das provisões ainda permanece protegido em conta neste mês (usado pelo Outlook e pela Ponte).
    public static func envelopeCarryRemaining(_ b: Budget, _ month: String) -> Int {
        let info = envelopeCarry(b, month)
        if info.carry.isEmpty { return 0 }
        let spent = envelopeSpent(b, month)
        var remaining = 0
        for (k, c) in info.carry where c > 0 {
            remaining += max(0, c - max(0, spent[k] ?? 0))
        }
        return remaining
    }

    /// Indica se uma categoria entra nos cálculos do Modo Envelopes (exclui cartões, `"par"` e imposto PJ).
    public static func countsInEnvelopes(_ b: Budget, _ key: String) -> Bool {
        cardId(key) == nil && key != "par" && key != b.settings.taxCat
    }

    private static func envelopeComing(_ b: Budget, _ month: String, today: String) -> [String: Int] {
        let now = Dates.month(today)
        if month < now { return [:] }
        var coming: [String: Int] = [:]
        // Agendados: conta usa o mês da data; cartão usa o mês de vencimento da fatura.
        let horizon = Dates.add(month, 1)
        for r in b.recs.values where r.tx.kind == .expense {
            var date: String? = r.next, i = 0
            while let d = date, Dates.month(d) <= horizon, i < 400 {
                var t = r.tx
                t.date = d
                if d > today || r.ask {
                    for l in expand(t, b.accounts) {
                        if envelopeMonth(of: l, accounts: b.accounts) == month && l.cat != noCategory {
                            coming[l.cat, default: 0] += l.own
                        }
                    }
                }
                date = r.following(d); i += 1
            }
        }
        // Parcela de empréstimo sem agendamento em conta e dentro das parcelas restantes também vai cair.
        let scheduled = Set(b.recs.values.filter { $0.tx.kind == .expense && !b.isCard($0.tx.acc) }.compactMap(\.tx.cat))
        for l in b.loanList where !scheduled.contains(l.cat) {
            let status = loanStatus(b, l)
            if status.left <= 0 || loanPaidThisMonth(b, l, month: month) { continue }
            let paidNow = loanPaidThisMonth(b, l, month: now)
            let offset = Dates.diff(now, month) - (paidNow ? 1 : 0)
            if offset >= 0 && offset < status.left {
                coming[l.cat, default: 0] += l.parcel
            }
        }
        return coming.filter { countsInEnvelopes(b, $0.key) && $0.value != 0 }
    }

    public static func envelopes(_ b: Budget, _ month: String, today: String) -> EnvelopeSummary {
        var s = EnvelopeSummary()
        s.month = month
        if let src = envelopePlanSource(b, month) {
            var plan = src.plan
            s.planMonth = src.month
            s.total = plan.removeValue(forKey: envelopeTotalKey) ?? 0
            s.values = plan.filter { key, value in
                value > 0 && countsInEnvelopes(b, key) && b.cats[key]?.hidden == false
            }
        }
        let carryInfo = envelopeCarry(b, month)
        s.carry = carryInfo.carry
        s.rolloverActive = carryInfo.active
        s.spent = envelopeSpent(b, month)
        let now = Dates.month(today)
        if month >= now {
            s.coming = envelopeComing(b, month, today: today)
        }
        if month == now {
            let daysTotal = max(1, Dates.daysIn(month))
            let daysElapsed = min(daysTotal, max(1, Dates.day(today)))
            let daysRemaining = max(1, daysTotal - daysElapsed + 1)
            let dailyAllowance = max(0, s.projectedLeft) / daysRemaining
            let projectedSpend = Int((Double(s.spentFromMonth) / Double(daysElapsed) * Double(daysTotal)).rounded())
            s.pace = EnvelopePace(
                daysTotal: daysTotal,
                daysElapsed: daysElapsed,
                daysRemaining: daysRemaining,
                dailyAllowance: dailyAllowance,
                projectedSpend: projectedSpend
            )
        }
        return s
    }

    /// Resumo do mês anterior na virada do mês. Retorna nulo se não houve plano nem gasto.
    public static func envelopeTurnover(_ b: Budget, _ currentMonth: String) -> EnvelopeTurnover? {
        let prev = Dates.add(currentMonth, -1)
        let s = envelopes(b, prev, today: "\(currentMonth)-01")
        if s.total <= 0 && s.spentTotal <= 0 { return nil }
        var within = 0
        var over = 0
        for (key, limit) in s.values where limit > 0 {
            if (s.spent[key] ?? 0) <= limit {
                within += 1
            } else {
                over += 1
            }
        }
        return EnvelopeTurnover(
            month: prev,
            planned: s.total,
            spent: s.spentTotal,
            saved: s.total - s.spentTotal,
            withinCount: within,
            overCount: over
        )
    }

    /// Tudo o que já está comprometido no mês: gastos/parcelas lançados + agendados + empréstimos ainda não pagos.
    public static func envelopeCommitted(_ b: Budget, _ month: String, today: String) -> [String: Int] {
        var out = envelopeSpent(b, month)
        for (k, v) in envelopeComing(b, month, today: today) {
            out[k, default: 0] += v
        }
        return out.filter { countsInEnvelopes(b, $0.key) && $0.value > 0 }
    }

    /// Média de gasto de `key` nos últimos `months` meses ativos antes de `month`.
    public static func envelopeAverage(_ b: Budget, key: String, before month: String, months: Int = 3) -> Int {
        if months <= 0 { return 0 }
        let targets = Set((1...months).map { Dates.add(month, -$0) })
        let byMonth = envelopeSpentByMonth(b, months: targets)
        var total = 0
        var active = 0
        for m in targets {
            guard let spent = byMonth[m], !spent.isEmpty else { continue }
            active += 1
            total += max(0, spent[key] ?? 0)
        }
        if active == 0 { return 0 }
        return total / active
    }

    /// Preenche um plano de envelopes de acordo com o preset escolhido.
    public static func envelopePreset(_ b: Budget, _ month: String, _ preset: EnvelopePlanPreset, today: String) -> (total: Int, values: [String: Int]) {
        var vals: [String: Int] = [:]
        switch preset {
        case .suggested:
            vals = envelopeSuggestion(b, month)
        case .lastSpent:
            vals = envelopeSpent(b, Dates.add(month, -1)).filter { $0.key != noCategory && $0.value > 0 && b.cats[$0.key]?.hidden == false }
        case .avg3m:
            let targets = Set((1...3).map { Dates.add(month, -$0) })
            let byMonth = envelopeSpentByMonth(b, months: targets)
            var past: [String: Int] = [:]
            var months = 0
            for m in targets {
                guard let spent = byMonth[m], !spent.isEmpty else { continue }
                months += 1
                for (k, v) in spent { past[k, default: 0] += v }
            }
            if months > 0 {
                for p in b.catList where !p.hidden && countsInEnvelopes(b, p.id) {
                    let avg = max(0, past[p.id] ?? 0) / months
                    if avg > 0 { vals[p.id] = avg }
                }
            }
        case .committed:
            vals = envelopeCommitted(b, month, today: today).filter { $0.key != noCategory && $0.value > 0 && b.cats[$0.key]?.hidden == false }
        case .zero:
            vals = [:]
        }
        return (vals.values.reduce(0, +), vals)
    }

    /// Histórico de limite vs. gasto de um envelope nos últimos `count` meses terminando em `current`.
    public static func envelopeHistory(_ b: Budget, key: String, until current: String, count: Int = 6) -> [EnvelopeHistoryPoint] {
        let n = max(1, count)
        let monthList = (0..<n).map { Dates.add(current, $0 - n + 1) }
        let byMonth = envelopeSpentByMonth(b, months: Set(monthList))
        return monthList.map { m in
            let limit = envelopePlan(b, m)[key] ?? 0
            let spent = byMonth[m]?[key] ?? 0
            return EnvelopeHistoryPoint(month: m, limit: limit, spent: spent)
        }
    }

    /// Renda mensal comum já descontando o imposto da PJ (coerente com o Modo Envelopes, que exclui `taxCat`).
    public static func usualIncomeForEnvelopes(_ b: Budget, _ calc: Calc, _ month: String) -> Int {
        var hist: [Int] = []
        for i in 1...6 {
            let m = Dates.add(month, -i)
            let net = b.tx.values.filter {
                $0.kind == .income && $0.payback == nil && $0.who.isEmpty && Dates.month($0.date) == m
            }.reduce(0) { $0 + max(0, $1.v - $1.tax) }
            if net > 0 { hist.append(net) }
            if hist.count == 3 { break }
        }
        let avg = hist.isEmpty ? 0 : Int((Double(hist.reduce(0, +)) / Double(hist.count)).rounded())
        let rec = b.recs.values.filter { $0.tx.kind == .income && $0.tx.who.isEmpty }.reduce(0) { sum, r in
            let net = max(0, r.tx.v - r.tx.tax)
            switch r.freq {
            case .week: return sum + Int((Double(net) * 52.0 / 12.0).rounded())
            case .month: return sum + net
            case .year: return sum + Int((Double(net) / 12.0).rounded())
            case .once: return sum
            }
        }
        return max(avg, rec)
    }

    /// Sugestão para o primeiro mês: a meta mensal do pote, a parcela do empréstimo ou a média dos últimos três meses.
    public static func envelopeSuggestion(_ b: Budget, _ month: String) -> [String: Int] {
        let targets = Set((1...3).map { Dates.add(month, -$0) })
        let byMonth = envelopeSpentByMonth(b, months: targets)
        var past: [String: Int] = [:], months = 0
        for m in targets {
            guard let spent = byMonth[m], !spent.isEmpty else { continue }
            months += 1
            for (k, v) in spent { past[k, default: 0] += v }
        }
        var out: [String: Int] = [:]
        for p in b.catList where !p.hidden && countsInEnvelopes(b, p.id) {
            let loan = b.loanList.filter { $0.cat == p.id && loanStatus(b, $0).left > 0 }.reduce(0) { $0 + $1.parcel }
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
    /// Atualiza um único envelope materializando primeiro o plano herdado do mês, para não apagar `_total` nem outros envelopes.
    public mutating func updateEnvelope(_ month: String, _ key: String, _ v: Int) {
        var plan = Engine.envelopePlan(self, month)
        if v <= 0 {
            plan[key] = nil
        } else {
            plan[key] = v
        }
        if key != envelopeTotalKey && (plan[envelopeTotalKey] ?? 0) == 0 {
            let sum = plan.filter { $0.key != envelopeTotalKey }.values.reduce(0, +)
            if sum > 0 { plan[envelopeTotalKey] = sum }
        }
        envelopes[month] = plan.isEmpty ? nil : plan
    }
    /// Apaga o plano próprio do mês para que ele volte a repetir o último mês anterior que tem plano.
    public mutating func resetEnvelopesToInherited(_ month: String) {
        envelopes[month] = nil
    }
    /// Liga ou desliga a provisão seletiva ("Acumula no próximo mês") de uma categoria.
    /// Ao desligar, grava `enabled: false` explicitamente para a sincronização nunca ressuscitar a opção.
    public mutating func setEnvelopeRollover(_ catId: String, enabled: Bool, since month: String) {
        if enabled {
            if let existing = envelopeRollovers[catId], existing.enabled {
                return
            }
            envelopeRollovers[catId] = EnvelopeRollover(enabled: true, since: month)
        } else {
            if let existing = envelopeRollovers[catId] {
                envelopeRollovers[catId] = EnvelopeRollover(enabled: false, since: existing.since)
            } else {
                envelopeRollovers[catId] = EnvelopeRollover(enabled: false, since: month)
            }
        }
    }

    /// Setter de baixo nível usado por `Backup` e `SyncMerge`. Para editar na interface, prefira `updateEnvelope`.
    public mutating func setEnvelope(_ month: String, _ key: String, _ v: Int) {
        envelopes[month, default: [:]][key] = v <= 0 ? nil : v
        if envelopes[month]?.isEmpty == true { envelopes[month] = nil }
    }
}
