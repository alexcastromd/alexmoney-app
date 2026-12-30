import AlexmoneyCore
import Charts
import SwiftUI

struct AnalysisView: View {
    private enum SectionTab: String, CaseIterable, Identifiable {
        case summary = "Resumo"
        case pots = "Potes"
        case future = "Futuro"
        var id: String { rawValue }
    }

    private struct SummaryKey: Equatable {
        var revision: Int
        var span: Int
    }
    private struct FutureKey: Equatable {
        var revision: Int
        var active: Bool
    }

    @Environment(AppModel.self) private var model
    @State private var tab: SectionTab = .summary
    @State private var span = 1
    @State private var topPlaces: [PlaceStat] = []
    @State private var topPlacesKey: SummaryKey?
    @State private var moneyAge: Int?
    @State private var moneyAgeRevision: Int?
    @State private var futureCommitment: FutureCommitment?
    @State private var futureRevision: Int?

    private func months(_ n: Int) -> [String] { (0..<n).map { Dates.add(model.now, $0 - n + 1) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                switch tab {
                case .summary: summaryTab
                case .pots: potsTab
                case .future: futureTab
                }
            }
            .padding(.bottom, 24)
        }
        .background(Color.page)
        .navigationTitle("Estatísticas")
        .navigationBarTitleDisplayMode(.inline)
        .bandBar()
        .task(id: SummaryKey(revision: model.snapshot.revision, span: span)) {
            let key = SummaryKey(revision: model.snapshot.revision, span: span)
            guard topPlacesKey != key else { return }
            let budget = model.budget
            let period = months(span)
            let result = await Task.detached(priority: .userInitiated) {
                Engine.topPlaces(budget, months: period, limit: 6)
            }.value
            guard !Task.isCancelled else { return }
            topPlaces = result
            topPlacesKey = key
        }
        .task(id: model.snapshot.revision) {
            let rev = model.snapshot.revision
            guard moneyAgeRevision != rev else { return }
            let budget = model.budget
            let result = await Task.detached(priority: .userInitiated) {
                Engine.moneyAge(budget)
            }.value
            guard !Task.isCancelled else { return }
            moneyAge = result
            moneyAgeRevision = rev
        }
        .task(id: FutureKey(revision: model.snapshot.revision, active: tab == .future)) {
            guard tab == .future else { return }
            let rev = model.snapshot.revision
            guard futureRevision != rev else { return }
            let budget = model.budget
            let now = model.now
            let result = await Task.detached(priority: .userInitiated) {
                Engine.futureCommitment(budget, from: now, count: 6)
            }.value
            guard !Task.isCancelled else { return }
            futureCommitment = result
            futureRevision = rev
        }
    }

    private func header(_ title: String, _ total: String? = nil, hidden: Bool = false) -> some View {
        GroupTitle(title: title, total: total, hidden: hidden).padding(.horizontal, side).padding(.top, 24).padding(.bottom, 10)
    }

    private func note(_ text: String, alert: Bool = false, spoken: String? = nil) -> some View {
        Hint(text, alert: alert).font(.footnote).padding(.horizontal, inner).padding(.top, 8)
            .accessibilityLabel(spoken ?? text)
    }

    private var tabPicker: some View {
        Picker("Seção", selection: $tab.animation()) {
            ForEach(SectionTab.allCases) { s in Text(s == .pots && model.envelopesMode ? "Envelopes" : s.rawValue).tag(s) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal, side)
        .padding(.top, 14)
    }

    private var spanPicker: some View {
        Picker("Período", selection: $span.animation()) {
            Text("Este mês").tag(1)
            Text("3 meses").tag(3)
            Text("12 meses").tag(12)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal, side)
        .padding(.top, 10)
    }

    // ---------- Resumo ----------

    @ViewBuilder private var summaryTab: some View {
        let period = months(span)
        let summary = Engine.periodSummary(model.calc, months: period)
        let places = topPlaces

        Band {
            VStack(alignment: .leading, spacing: 4) {
                Text(span == 1 ? "Gasto em \(monthName(model.now))" : "Gasto em \(span) meses").font(.subheadline)
                Money(value: summary.spent)
                if let subtitle = summarySubtitle(summary) {
                    Text(subtitle).font(.footnote).opacity(0.92).monospacedDigit()
                }
            }
            .accessibilityElement(children: .combine)
        }

        tabPicker
        spanPicker

        // Entrou / Saiu / Sobrou
        Card {
            HStack(spacing: 0) {
                summaryStat(title: "Entrou", value: num(summary.income), color: .good)
                Divider().frame(height: 36)
                summaryStat(title: "Saiu", value: num(summary.spent), color: .primary)
                Divider().frame(height: 36)
                let rateSuffix = summary.savingsRate.map { " (\($0)%)" } ?? ""
                summaryStat(
                    title: (summary.saved >= 0 ? "Sobrou" : "Faltou") + rateSuffix,
                    value: (summary.saved > 0 ? "+" : "") + num(summary.saved),
                    color: summary.saved >= 0 ? .brand : .miss
                )
            }
            .padding(.vertical, 10)
        }
        .padding(.top, 14)

        // Renda e gastos (6 meses)
        header("Renda e gastos")
        Card { FlowChart(flow: Engine.report(model.calc, months(6)).flow).padding(16) }
        note("Últimos 6 meses. Saldos iniciais e devoluções não entram como renda.")

        // Onde o dinheiro mais foi
        if !places.isEmpty {
            header("Onde o dinheiro mais foi")
            Card {
                ForEach(places) { place in
                    let potKey = place.topPot ?? noCategory
                    HStack(spacing: 12) {
                        Seal(symbol: model.symbol(potKey), color: model.color(potKey))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name).fontWeight(.medium).lineLimit(1)
                            Text("\(place.count) \(place.count == 1 ? "vez" : "vezes") · média \(reais(place.average))")
                                .font(.footnote).foregroundStyle(Color.soft).monospacedDigit()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(num(place.total)).fontWeight(.semibold).monospacedDigit().fixedSize()
                    }
                    .cardRow()
                    .accessibilityElement(children: .combine)
                }
            }
        }

        goals
        wealth
        age
    }

    private func summaryStat(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.caption).foregroundStyle(Color.soft).lineLimit(1).minimumScaleFactor(0.8)
            Text(value).font(.subheadline.weight(.bold)).foregroundStyle(color).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 6)
    }

    private func summarySubtitle(_ s: PeriodSummary) -> String? {
        var parts: [String] = []
        if let pct = s.deltaPct {
            let arrow = pct > 0 ? "↑" : pct < 0 ? "↓" : "•"
            let ref = span == 1 ? "mês passado" : "período anterior"
            parts.append("\(arrow) \(abs(pct))% vs. \(ref)")
        }
        if let rate = s.savingsRate, s.saved >= 0 {
            parts.append("sobrou \(rate)% da renda")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // ---------- Potes ----------

    @ViewBuilder private var potsTab: some View {
        let period = months(span)
        let stats = Engine.potStats(model.calc, months: period, current: model.now)
        let total = stats.reduce(0) { $0 + $1.total }
        let top = stats.first?.total ?? 1

        Band {
            VStack(alignment: .leading, spacing: 4) {
                Text(span == 1 ? "Por pote em \(monthName(model.now))" : "Por pote em \(span) meses").font(.subheadline)
                Money(value: total)
                Text("Toque em um pote para ver evolução e onde gastou").font(.footnote).opacity(0.9)
            }
            .accessibilityElement(children: .combine)
        }

        tabPicker
        spanPicker

        Card {
            ForEach(stats) { stat in
                NavigationLink {
                    PotStatsDetailView(catId: stat.id, initialSpan: span)
                } label: {
                    HStack(spacing: 12) {
                        Seal(symbol: model.symbol(stat.id), color: model.color(stat.id))
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(model.potName(stat.id)).fontWeight(.medium).foregroundStyle(Color.primary).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                Text("\(Int((stat.share * 100).rounded()))%").font(.subheadline).foregroundStyle(Color.soft)
                                Text(num(stat.total)).fontWeight(.semibold).foregroundStyle(Color.primary).fixedSize()
                            }
                            .monospacedDigit()
                            GeometryReader { g in
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(model.color(stat.id))
                                    .frame(width: max(6, g.size.width * Double(stat.total) / Double(max(1, top))))
                            }
                            .frame(height: 8)
                            .accessibilityHidden(true)
                            HStack {
                                Text("Média \(reais(stat.monthlyAverage))/mês").font(.caption).foregroundStyle(Color.soft)
                                Spacer()
                                if let delta = stat.deltaPct {
                                    Text("\(delta > 0 ? "↑" : delta < 0 ? "↓" : "•") \(abs(delta))% vs. média")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(delta > 0 ? Color.miss : Color.good)
                                }
                            }
                            .monospacedDigit()
                        }
                        Chevron()
                    }
                    .cardRow()
                }
                .buttonStyle(.plain)
            }
            if stats.isEmpty {
                Text("Nenhum gasto no período").foregroundStyle(Color.soft).cardRow()
            }
        }
        .padding(.top, 14)
    }

    // ---------- Futuro ----------

    @ViewBuilder private var futureTab: some View {
        let future = futureCommitment
        let first = future?.months.first

        Band {
            VStack(alignment: .leading, spacing: 4) {
                Text(first.map { "Já comprometido em \(monthShort($0.month))" } ?? "Próximos 6 meses").font(.subheadline)
                Money(value: future?.firstMonthTotal ?? 0, hidden: model.hideDebts)
                if !model.hideDebts, let relief = future?.relief {
                    Text("Em \(monthShort(relief.month)) cai \(reais(relief.savedPerMonth))/mês com parcelas que terminam")
                        .font(.footnote).opacity(0.92).monospacedDigit()
                }
            }
            .accessibilityElement(children: .combine)
        }

        tabPicker

        header("Próximos 6 meses")
        Card {
            if model.hideDebts {
                Text("Valores ocultos pelo modo privacidade em Contas.")
                    .font(.subheadline).foregroundStyle(Color.soft).cardRow()
            } else if let future {
                if future.months.allSatisfy({ $0.total == 0 }) {
                    Text("Sem parcelas, empréstimos ou contas agendadas nos próximos 6 meses.")
                        .font(.subheadline).foregroundStyle(Color.soft).cardRow()
                } else {
                    FutureChart(months: future.months).padding(16)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
            }
        }
        note("Soma parcelas no cartão, empréstimos e gastos agendados (sem duplicar empréstimos).")

        if let future, !model.hideDebts && !future.months.allSatisfy({ $0.total == 0 }) {
            header("Mês a mês")
            Card {
                ForEach(future.months) { m in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(monthLong(m.month).capitalizedFirst).fontWeight(.medium)
                            Spacer()
                            Text(reais(m.total)).fontWeight(.semibold).monospacedDigit()
                        }
                        let parts = futureParts(m)
                        if !parts.isEmpty {
                            Text(parts).font(.caption).foregroundStyle(Color.soft).monospacedDigit()
                        }
                    }
                    .cardRow()
                }
            }
        }

        if let future, !model.hideDebts && !future.ending.isEmpty {
            header("Parcelas que acabam em breve")
            Card {
                ForEach(future.ending) { item in
                    HStack(spacing: 12) {
                        Seal(symbol: item.isLoan ? "banknote.fill" : "creditcard.fill", color: item.isLoan ? .potPink : .potIndigo)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).fontWeight(.medium).lineLimit(1)
                            Text("Última em \(monthShort(item.lastMonth)) · libera \(reais(item.monthlyValue))/mês")
                                .font(.footnote).foregroundStyle(Color.soft).monospacedDigit()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(item.remaining == 1 ? "Última" : "Faltam \(item.remaining)")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .foregroundStyle(item.remaining <= 2 ? Color.good : Color.potIndigo)
                            .background((item.remaining <= 2 ? Color.good : Color.potIndigo).opacity(0.14), in: .capsule)
                    }
                    .cardRow()
                }
            }
        }
    }

    private func futureParts(_ m: FutureMonth) -> String {
        var out: [String] = []
        if m.parcels > 0 { out.append("Parcelas \(reais(m.parcels))") }
        if m.loans > 0 { out.append("Empréstimos \(reais(m.loans))") }
        if m.fixed > 0 { out.append("Fixos \(reais(m.fixed))") }
        return out.joined(separator: " · ")
    }

    // ---------- blocos herdados da Análise ----------

    @ViewBuilder private var goals: some View {
        let goals = model.goalTotal, parcels = model.parcelTotal, ask = goals + parcels, usual = model.usualIncome
        if ask > 0 {
            header("Metas e renda")
            Card {
                LabeledContent("Suas metas pedem por mês", value: num(goals)).cardRow()
                if parcels > 0 { LabeledContent("Parcelas do cartão fora das metas", value: num(parcels)).cardRow() }
                LabeledContent("Costuma entrar por mês", value: usual > 0 ? num(usual) : "Sem dados").cardRow()
            }
            if ask > usual && usual > 0 { note("Faltam \(reais(ask - usual)) para tudo o que este mês pede. Diminua ou adie alguma meta.", alert: true) }
            else if usual > 0 { note("Cabe na sua renda e sobram \(reais(usual - ask)).") }
        }
    }

    @ViewBuilder private var wealth: some View {
        let w = model.wealth
        header("Saldo depois das faturas", reais(w.net))
        Card {
            LabeledContent("Em contas", value: num(w.cash)).cardRow()
            LabeledContent("Faturas atuais", value: num(-w.bills)).cardRow()
        }
        if w.loans > 0 {
            if model.hideDebts {
                note("Empréstimos (só informação, fora do saldo): \(hiddenText).",
                     spoken: "Empréstimos, só informação, fora do saldo: \(hiddenSpoken).")
            } else {
                note("Empréstimos (só informação, fora do saldo): \(reais(w.loans)).")
            }
        }
    }

    @ViewBuilder private var age: some View {
        let days = moneyAge
        header("Idade do dinheiro")
        Card { Text(days.map { "\($0) \($0 == 1 ? "dia" : "dias")" } ?? "Sem dados").font(.title2.weight(.bold)).cardRow() }
        note("Quanto tempo, em média, o dinheiro fica na conta antes de ser gasto. Acima de 30, você já vive da renda do mês passado.")
    }
}

/// Detalhe de um pote específico (ex.: Assinaturas, Mercado, Comer fora): evolução mensal e quebra por lugar/serviço.
private struct PotStatsDetailView: View {
    private struct DetailKey: Equatable {
        var revision: Int
        var span: Int
    }

    @Environment(AppModel.self) private var model
    var catId: String
    @State private var span: Int
    @State private var detail: PotDetail?
    @State private var loadedKey: DetailKey?

    init(catId: String, initialSpan: Int) {
        self.catId = catId
        _span = State(initialValue: initialSpan)
    }

    private func months(_ n: Int) -> [String] { (0..<n).map { Dates.add(model.now, $0 - n + 1) } }

    var body: some View {
        let color = model.color(catId)

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Band {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(span == 1 ? monthLong(model.now).capitalizedFirst : "Últimos \(span) meses").font(.subheadline)
                        Money(value: detail?.total ?? 0)
                        if let detail {
                            HStack(spacing: 10) {
                                Text("Média \(reais(detail.monthlyAverage))/mês").font(.footnote.weight(.semibold))
                                if let d = detail.deltaPct {
                                    Text("\(d > 0 ? "↑" : d < 0 ? "↓" : "•") \(abs(d))% vs. média").font(.footnote).opacity(0.9)
                                }
                            }
                            .monospacedDigit()
                        }
                    }
                    .accessibilityElement(children: .combine)
                }

                Picker("Período", selection: $span.animation()) {
                    Text("Este mês").tag(1)
                    Text("3 meses").tag(3)
                    Text("12 meses").tag(12)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, side)
                .padding(.top, 14)

                if let detail {
                    GroupTitle(title: "Evolução nos últimos 6 meses")
                        .padding(.horizontal, side).padding(.top, 20).padding(.bottom, 10)
                    Card {
                        PotMonthlyChart(monthly: detail.monthly, color: color, current: model.now).padding(16)
                    }
                    if let hi = detail.highestMonth {
                        Hint("Maior mês: \(monthLong(hi.month)) com \(reais(hi.value)).")
                            .font(.footnote).padding(.horizontal, inner).padding(.top, 8)
                    }

                    GroupTitle(title: "Onde você gastou neste pote", total: detail.places.isEmpty ? nil : "\(detail.places.count)")
                        .padding(.horizontal, side).padding(.top, 24).padding(.bottom, 10)
                    Card {
                        ForEach(detail.places) { place in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(place.name).fontWeight(.medium).lineLimit(1)
                                    Text("\(place.count) \(place.count == 1 ? "vez" : "vezes") · média \(reais(place.average))")
                                        .font(.footnote).foregroundStyle(Color.soft).monospacedDigit()
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(num(place.total)).fontWeight(.semibold).monospacedDigit()
                                    Text("\(reais(place.annualized))/ano").font(.caption).foregroundStyle(Color.soft).monospacedDigit()
                                }
                                .fixedSize()
                            }
                            .cardRow()
                            .accessibilityElement(children: .combine)
                        }
                        if detail.places.isEmpty {
                            Text("Nenhum gasto neste período").foregroundStyle(Color.soft).cardRow()
                        }
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 32)
                }
            }
            .padding(.bottom, 24)
        }
        .background(Color.page)
        .navigationTitle(model.potName(catId))
        .navigationBarTitleDisplayMode(.inline)
        .bandBar()
        .task(id: DetailKey(revision: model.snapshot.revision, span: span)) {
            let key = DetailKey(revision: model.snapshot.revision, span: span)
            guard loadedKey != key else { return }
            let budget = model.budget
            let calc = model.calc
            let catId = catId
            let period = months(span)
            let now = model.now
            let computed = await Task.detached(priority: .userInitiated) {
                Engine.potDetail(budget, calc, catId: catId, months: period, current: now)
            }.value
            guard !Task.isCancelled else { return }
            detail = computed
            loadedKey = key
        }
    }
}

private struct FlowChart: View {
    var flow: [Report.Flow]
    var body: some View {
        Chart(flow) { x in
            bar(x, x.income, "Renda")
            bar(x, max(0, x.out), "Gastos")
        }
        .chartForegroundStyleScale(["Renda": Color.brand, "Gastos": Color.adaptive(0xE5735C, 0xFF9A85)])
        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Double.self) { Text(n.formatted(.number.notation(.compactName).locale(br))) } } } }
        .frame(height: 190)
    }
    private func bar(_ x: Report.Flow, _ v: Int, _ kind: String) -> some ChartContent {
        BarMark(x: .value("Mês", monthAbbr(x.month)), y: .value("Reais", Double(v) / 100))
            .foregroundStyle(by: .value("Tipo", kind)).position(by: .value("Tipo", kind)).cornerRadius(4)
            .accessibilityLabel("\(kind) em \(monthLong(x.month))").accessibilityValue(reais(v))
    }
}

private struct PotMonthlyChart: View {
    var monthly: [MonthValue]
    var color: Color
    var current: String
    var body: some View {
        Chart(monthly) { x in
            BarMark(x: .value("Mês", monthAbbr(x.month)), y: .value("Reais", Double(x.value) / 100))
                .foregroundStyle(x.month == current ? color : color.opacity(0.45))
                .cornerRadius(5)
                .accessibilityLabel(monthLong(x.month))
                .accessibilityValue(reais(x.value))
        }
        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Double.self) { Text(n.formatted(.number.notation(.compactName).locale(br))) } } } }
        .frame(height: 170)
    }
}

private struct FutureChart: View {
    var months: [FutureMonth]

    private struct Slice: Identifiable {
        var id: String
        var month: String
        var kind: String
        var value: Int
    }

    private var slices: [Slice] {
        months.flatMap { m in
            [
                Slice(id: "\(m.month)-fix", month: m.month, kind: "Fixos", value: m.fixed),
                Slice(id: "\(m.month)-loan", month: m.month, kind: "Empréstimos", value: m.loans),
                Slice(id: "\(m.month)-par", month: m.month, kind: "Parcelas", value: m.parcels),
            ]
        }
    }

    var body: some View {
        Chart(slices) { s in
            BarMark(x: .value("Mês", monthAbbr(s.month)), y: .value("Reais", Double(s.value) / 100))
                .foregroundStyle(by: .value("Tipo", s.kind))
                .cornerRadius(4)
                .accessibilityLabel("\(s.kind) em \(monthLong(s.month))")
                .accessibilityValue(reais(s.value))
        }
        .chartForegroundStyleScale([
            "Fixos": Color.potCyan,
            "Empréstimos": Color.potPink,
            "Parcelas": Color.potIndigo,
        ])
        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Double.self) { Text(n.formatted(.number.notation(.compactName).locale(br))) } } } }
        .frame(height: 190)
    }
}
