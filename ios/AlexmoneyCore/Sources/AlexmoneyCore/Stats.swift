// Estatísticas puras (Resumo, Potes, Detalhe de Pote e Comprometimento Futuro). Sem tela e sem rede.
import Foundation

/// Resumo financeiro de um período: entradas, gastos, sobra e variação em relação ao período anterior.
public struct PeriodSummary: Equatable, Sendable {
    public var income: Int
    public var spent: Int
    public var saved: Int
    /// Porcentagem da renda que sobrou (pode ser negativa se gastou mais do que entrou). Nulo sem renda no período.
    public var savingsRate: Int?
    public var previousSpent: Int?
    /// Variação percentual de `spent` frente ao período anterior de mesmo tamanho.
    public var deltaPct: Int?
}

/// Gastos agrupados por estabelecimento/descrição em um período.
public struct PlaceStat: Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var count: Int
    public var total: Int
    public var average: Int
    public var monthlyAverage: Int
    public var annualized: Int
    public var lastDate: String
    public var topPot: String?
}

/// Estatística de um pote no período, com participação percentual e comparação com a média mensal.
public struct PotStat: Equatable, Identifiable, Sendable {
    public var id: String
    public var total: Int
    public var share: Double
    public var monthlyAverage: Int
    public var periodMonthly: Int
    public var deltaPct: Int?
}

/// Valor gasto em um mês específico (para gráficos de evolução).
public struct MonthValue: Equatable, Identifiable, Sendable {
    public var id: String { month }
    public var month: String
    public var value: Int
    public init(month: String, value: Int) { self.month = month; self.value = value }
}

/// Raio-x completo de um pote: total, média, evolução mês a mês e onde mais se gastou nele.
public struct PotDetail: Equatable, Sendable {
    public var catId: String
    public var total: Int
    public var monthlyAverage: Int
    public var highestMonth: MonthValue?
    public var deltaPct: Int?
    public var monthly: [MonthValue]
    public var places: [PlaceStat]
}

/// Comprometimento já contratado para um mês futuro.
public struct FutureMonth: Equatable, Identifiable, Sendable {
    public var id: String { month }
    public var month: String
    /// Parcelas no cartão (compras parceladas + parcelamento de fatura).
    public var parcels: Int
    /// Parcelas de empréstimos ativos.
    public var loans: Int
    /// Gastos agendados que caem naquele mês (sem contar empréstimos em dobro).
    public var fixed: Int
    public var total: Int { parcels + loans + fixed }
}

/// Parcelamento ou empréstimo que termina nos próximos meses e libera fôlego no orçamento.
public struct EndingParcel: Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var lastMonth: String
    public var monthlyValue: Int
    public var remaining: Int
    public var isLoan: Bool
}

/// Primeiro alívio relevante nos próximos meses quando parcelas terminam.
public struct FutureRelief: Equatable, Sendable {
    public var month: String
    public var savedPerMonth: Int
}

/// Visão completa do comprometimento futuro (próximos meses + parcelas acabando).
public struct FutureCommitment: Equatable, Sendable {
    public var months: [FutureMonth]
    public var ending: [EndingParcel]
    public var relief: FutureRelief?
    public var firstMonthTotal: Int { months.first?.total ?? 0 }
}

extension Engine {
    /// Resumo do período (entradas reais, gastos, sobra e variação vs. período imediatamente anterior).
    public static func periodSummary(_ calc: Calc, months: [String]) -> PeriodSummary {
        let rep = report(calc, months)
        let income = rep.flow.reduce(0) { $0 + $1.income }
        let spent = max(0, rep.total)
        let saved = income - spent
        let rate: Int? = income > 0 ? Int((Double(saved) / Double(income) * 100).rounded()) : nil

        var prevSpent: Int? = nil
        var deltaPct: Int? = nil
        if let first = months.first {
            let n = months.count
            let prevMonths = (0..<n).map { Dates.add(first, $0 - n) }
            let hasPrevData = prevMonths.contains { m in
                guard let mr = calc.months[m] else { return false }
                return mr.cats.contains { cardId($0.key) == nil && $0.value.spent > 0 }
            }
            if hasPrevData {
                let p = max(0, report(calc, prevMonths).total)
                prevSpent = p
                if p > 0 {
                    deltaPct = Int((Double(spent - p) / Double(p) * 100).rounded())
                }
            }
        }
        return PeriodSummary(income: income, spent: spent, saved: saved, savingsRate: rate, previousSpent: prevSpent, deltaPct: deltaPct)
    }

    /// Meses anteriores com algum gasto registrado (para calcular média histórica sem diluir por meses vazios).
    private static func activeHistoryMonths(_ calc: Calc, before current: String, limit: Int = 6) -> [String] {
        (1...limit).map { Dates.add(current, -$0) }.filter { m in
            guard let mr = calc.months[m] else { return false }
            return mr.cats.contains { cardId($0.key) == nil && $0.value.spent > 0 }
        }
    }

    /// Gasto por pote no período, com participação percentual e comparação com a média mensal recente.
    public static func potStats(_ calc: Calc, months: [String], current: String) -> [PotStat] {
        let rep = report(calc, months)
        let positive = rep.cats.filter { $0.value > 0 }
        let grandTotal = max(1, positive.values.reduce(0, +))
        let history = activeHistoryMonths(calc, before: current, limit: 6)
        let monthCount = max(1, months.count)

        return positive
            .map { key, value in
                let periodMonthly = Int((Double(value) / Double(monthCount)).rounded())
                let histAvg: Int
                let delta: Int?
                if !history.isEmpty {
                    let histSum = history.reduce(0) { $0 + max(0, calc.envelope($1, key).spent) }
                    histAvg = Int((Double(histSum) / Double(history.count)).rounded())
                    delta = histAvg > 0 ? Int((Double(periodMonthly - histAvg) / Double(histAvg) * 100).rounded()) : nil
                } else {
                    histAvg = periodMonthly
                    delta = nil
                }
                return PotStat(
                    id: key,
                    total: value,
                    share: Double(value) / Double(grandTotal),
                    monthlyAverage: histAvg,
                    periodMonthly: periodMonthly,
                    deltaPct: delta
                )
            }
            .sorted { ($0.total, $1.id) > ($1.total, $0.id) }
    }

    /// Agrupa gastos por estabelecimento/descrição nos meses pedidos (opcionalmente filtrando um pote).
    public static func topPlaces(_ b: Budget, months: [String], cat: String? = nil, limit: Int = 10) -> [PlaceStat] {
        let monthSet = Set(months)
        guard !monthSet.isEmpty else { return [] }

        struct Acc {
            var name: String
            var count = 0
            var total = 0
            var lastDate = ""
            var potTotals: [String: Int] = [:]
        }
        var grouped: [String: Acc] = [:]

        for tx in b.txList where tx.isPurchase {
            for line in expand(tx, b.accounts) {
                guard monthSet.contains(line.month) else { continue }
                if let cat, line.cat != cat { continue }
                let rawDesc = tx.desc.trimmingCharacters(in: .whitespacesAndNewlines)
                let cleaned = Importer.cleanName(rawDesc)
                let key = !cleaned.isEmpty ? cleaned : (!rawDesc.isEmpty ? Importer.plain(rawDesc) : "pote:\(line.cat)")
                let displayName: String
                if !rawDesc.isEmpty {
                    displayName = rawDesc
                } else if let p = b.cats[line.cat] {
                    displayName = p.name
                } else {
                    displayName = "Sem descrição"
                }

                var acc = grouped[key] ?? Acc(name: displayName)
                acc.total += line.own
                if line.own > 0 {
                    acc.count += 1
                    acc.potTotals[line.cat, default: 0] += line.own
                }
                if line.date >= acc.lastDate {
                    acc.lastDate = line.date
                    if !rawDesc.isEmpty { acc.name = displayName }
                }
                grouped[key] = acc
            }
        }

        let monthCount = max(1, months.count)
        let all = grouped.compactMap { key, acc -> PlaceStat? in
            guard acc.total > 0 else { return nil }
            let count = max(1, acc.count)
            let avg = Int((Double(acc.total) / Double(count)).rounded())
            let monthlyAvg = Int((Double(acc.total) / Double(monthCount)).rounded())
            let topPot = acc.potTotals.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
            return PlaceStat(
                id: key,
                name: acc.name,
                count: count,
                total: acc.total,
                average: avg,
                monthlyAverage: monthlyAvg,
                annualized: monthlyAvg * 12,
                lastDate: acc.lastDate,
                topPot: topPot
            )
        }
        .sorted { ($0.total, $0.count, $1.name) > ($1.total, $1.count, $0.name) }

        return limit > 0 ? Array(all.prefix(limit)) : all
    }

    /// Raio-x completo de um pote: evolução nos últimos 6 meses, média, pico e estabelecimentos.
    public static func potDetail(_ b: Budget, _ calc: Calc, catId: String, months: [String], current: String) -> PotDetail {
        let periodTotal = max(0, months.reduce(0) { $0 + calc.envelope($1, catId).spent })
        let sixMonths = (0..<6).map { Dates.add(current, $0 - 5) }
        let monthly = sixMonths.map { MonthValue(month: $0, value: max(0, calc.envelope($0, catId).spent)) }
        let activeSix = monthly.filter { m in
            guard let mr = calc.months[m.month] else { return false }
            return mr.cats.contains { cardId($0.key) == nil && $0.value.spent > 0 }
        }
        let avg: Int
        if !activeSix.isEmpty {
 avg =             Int((Double(activeSix.reduce(0) { $0 + $1.value }) / Double(activeSix.count)).rounded())
        } else {
 avg =             Int((Double(periodTotal) / Double(max(1, months.count))).rounded())
        }
        let highest = monthly.filter { $0.value > 0 }.max { ($0.value, $0.month) < ($1.value, $1.month) }

        let history = activeHistoryMonths(calc, before: current, limit: 6)
        let delta: Int?
        if !history.isEmpty {
            let histAvg = Double(history.reduce(0) { $0 + max(0, calc.envelope($1, catId).spent) }) / Double(history.count)
            let periodAvg = Double(periodTotal) / Double(max(1, months.count))
            delta = histAvg > 0 ? Int(((periodAvg - histAvg) / histAvg * 100).rounded()) : nil
        } else {
            delta = nil
        }

        let places = topPlaces(b, months: months, cat: catId, limit: 25)
        return PotDetail(
            catId: catId,
            total: periodTotal,
            monthlyAverage: avg,
            highestMonth: highest,
            deltaPct: delta,
            monthly: monthly,
            places: places
        )
    }

    /// Comprometimento já contratado para os próximos `count` meses (parcelas no cartão, empréstimos e gastos agendados).
    public static func futureCommitment(_ b: Budget, from currentMonth: String, count: Int = 6) -> FutureCommitment {
        let count = max(1, count)
        let targetMonths = (1...count).map { Dates.add(currentMonth, $0) }
        let targetSet = Set(targetMonths)
        let firstFuture = targetMonths[0]
        let lastFuture = targetMonths[targetMonths.count - 1]

        var parcelsByMonth: [String: Int] = [:]
        var loansByMonth: [String: Int] = [:]
        var fixedByMonth: [String: Int] = [:]
        var ending: [EndingParcel] = []

        // 1. Parcelas de cartão (compras parceladas e faturas parceladas)
        for tx in b.txList where tx.isPurchase && tx.n > 1 && b.isCard(tx.acc) {
            let lines = expand(tx, b.accounts)
            var txFutureByMonth: [String: Int] = [:]
            for l in lines where targetSet.contains(l.month) {
                parcelsByMonth[l.month, default: 0] += l.own
                txFutureByMonth[l.month, default: 0] += l.own
            }
            if tx.kind == .expense, let maxM = lines.map(\.month).max(), maxM >= firstFuture && maxM <= lastFuture {
                let remainingMonths = lines.map(\.month).filter { $0 >= firstFuture }
                let remaining = Set(remainingMonths).count
                let monthlyVal = txFutureByMonth.values.max() ?? Engine.parcels(tx.v, tx.n).last ?? 0
                if remaining > 0 && monthlyVal > 0 {
                    let label = tx.desc.isEmpty ? (tx.cat.flatMap { b.cats[$0]?.name } ?? "Compra parcelada") : tx.desc
                    ending.append(EndingParcel(
                        id: "tx:\(tx.id)",
                        name: label,
                        lastMonth: maxM,
                        monthlyValue: monthlyVal,
                        remaining: remaining,
                        isLoan: false
                    ))
                }
            }
        }

        // 2. Empréstimos ativos
        let loanPots = Set(b.loanList.map(\.cat))
        for loan in b.loanList {
            let status = loanStatus(b, loan)
            guard status.left > 0 else { continue }
            for (idx, m) in targetMonths.enumerated() where idx < status.left {
                loansByMonth[m, default: 0] += loan.parcel
            }
            if status.left <= count {
                ending.append(EndingParcel(
                    id: "loan:\(loan.id)",
                    name: loan.name,
                    lastMonth: targetMonths[status.left - 1],
                    monthlyValue: loan.parcel,
                    remaining: status.left,
                    isLoan: true
                ))
            }
        }

        // 3. Gastos agendados (excluindo potes de empréstimo para não duplicar)
        for r in b.recList where r.tx.kind == .expense {
            var date: String? = r.next
            var guardCount = 0
            while let d = date, Dates.month(d) <= lastFuture, guardCount < 400 {
                var t = r.tx
                t.date = d
                for l in expand(t, b.accounts) where targetSet.contains(l.month) {
                    if !loanPots.contains(l.cat) {
                        fixedByMonth[l.month, default: 0] += max(0, l.own)
                    }
                }
                date = nextDate(r.freq, day: r.day, after: d)
                guardCount += 1
            }
        }

        let months = targetMonths.map { m in
            FutureMonth(
                month: m,
                parcels: max(0, parcelsByMonth[m] ?? 0),
                loans: loansByMonth[m] ?? 0,
                fixed: fixedByMonth[m] ?? 0
            )
        }

        ending.sort { ($0.lastMonth, $1.monthlyValue, $0.name) < ($1.lastMonth, $0.monthlyValue, $1.name) }

        // Alívio: maior queda de (parcelas + empréstimos) em relação ao primeiro mês futuro
        var relief: FutureRelief? = nil
        if let first = months.first {
            let baseDebt = first.parcels + first.loans
            for m in months.dropFirst() {
                let drop = baseDebt - (m.parcels + m.loans)
                if drop > 0 {
                    if relief == nil || drop > relief!.savedPerMonth {
                        relief = FutureRelief(month: m.month, savedPerMonth: drop)
                    }
                }
            }
        }

        return FutureCommitment(months: months, ending: ending, relief: relief)
    }
}
