import AlexmoneyCore
import Charts
import SwiftUI

struct AnalysisView: View {
    @Environment(AppModel.self) private var model
    @State private var span = 1

    private func months(_ n: Int) -> [String] { (0..<n).map { Dates.add(model.now, $0 - n + 1) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { spending; goals; wealth; flow; age }.padding(.bottom, 24)
        }
        .background(Color.page)
        .navigationTitle("Análise")
        .navigationBarTitleDisplayMode(.inline)
        .bandBar()
    }

    private func header(_ title: String, _ total: String? = nil, hidden: Bool = false) -> some View {
        GroupTitle(title: title, total: total, hidden: hidden).padding(.horizontal, side).padding(.top, 24).padding(.bottom, 10)
    }
    private func note(_ text: String, alert: Bool = false) -> some View { Hint(text, alert: alert).font(.footnote).padding(.horizontal, inner).padding(.top, 8) }

    @ViewBuilder private var spending: some View {
        let r = Engine.report(model.calc, months(span)), spent = r.cats.filter { $0.value > 0 }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }, top = spent.first?.value ?? 1
        Band {
            VStack(alignment: .leading, spacing: 2) { Text(span == 1 ? "Gasto em \(monthName(model.now))" : "Gasto em \(span) meses").font(.subheadline); Money(value: r.total) }.accessibilityElement(children: .combine)
        }
        Picker("Período", selection: $span.animation()) { Text("Este mês").tag(1); Text("3 meses").tag(3); Text("12 meses").tag(12) }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, side).padding(.vertical, 16)
        Card {
            ForEach(spent, id: \.key) { key, v in
                HStack(spacing: 12) {
                    Seal(symbol: model.symbol(key), color: model.color(key))
                    VStack(spacing: 6) {
                        HStack {
                            Text(model.potName(key)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(Int((Double(v) / Double(max(1, r.total)) * 100).rounded()))%").font(.subheadline).foregroundStyle(Color.soft)
                            Text(num(v)).fontWeight(.semibold).fixedSize()
                        }
                        .monospacedDigit()
                        GeometryReader { g in RoundedRectangle(cornerRadius: 4).fill(model.color(key)).frame(width: max(6, g.size.width * Double(v) / Double(top))) }.frame(height: 8).accessibilityHidden(true)
                    }
                }
                .cardRow().accessibilityElement(children: .combine)
            }
            if spent.isEmpty { Text("Nenhum gasto no período").foregroundStyle(Color.soft).cardRow() }
        }
    }

    /// As metas cabem na renda?
    @ViewBuilder private var goals: some View {
        let ask = model.goalTotal, usual = model.usualIncome
        if ask > 0 {
            header("Metas e renda")
            Card {
                LabeledContent("Suas metas pedem por mês", value: num(ask)).cardRow()
                LabeledContent("Costuma entrar por mês", value: usual > 0 ? num(usual) : "Sem dados").cardRow()
            }
            if ask > usual && usual > 0 { note("Faltam \(reais(ask - usual)) por mês para cumprir todas. Diminua ou adie alguma.", alert: true) }
            else if usual > 0 { note("Cabem na sua renda e sobram \(reais(usual - ask)).") }
        }
    }

    @ViewBuilder private var wealth: some View {
        let w = model.wealth
        header("Patrimônio", reais(w.net), hidden: model.hideDebts)
        Card {
            LabeledContent("Em contas", value: num(w.cash)).cardRow()
            LabeledContent("Faturas atuais", value: num(-w.bills)).cardRow()
            if model.hideDebts {
                LabeledContent("Empréstimos") { Text(hiddenText).accessibilityLabel(hiddenSpoken) }.cardRow()
            } else {
                LabeledContent("Empréstimos", value: num(-w.loans)).cardRow()
            }
        }
    }

    @ViewBuilder private var flow: some View {
        header("Renda e gastos")
        Card { FlowChart(flow: Engine.report(model.calc, months(6)).flow).padding(16) }
        note("Saldos iniciais não entram.")
    }

    @ViewBuilder private var age: some View {
        let days = Engine.moneyAge(model.budget)
        header("Idade do dinheiro")
        Card { Text(days.map { "\($0) \($0 == 1 ? "dia" : "dias")" } ?? "Sem dados").font(.title2.weight(.bold)).cardRow() }
        note("Quanto tempo, em média, o dinheiro fica na conta antes de ser gasto. Acima de 30, você já vive da renda do mês passado.")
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
        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Double.self) { Text(n.formatted(.number.notation(.compactName).locale(Locale(identifier: "pt_BR")))) } } } }
        .frame(height: 190)
    }
    private func bar(_ x: Report.Flow, _ v: Int, _ kind: String) -> some ChartContent {
        BarMark(x: .value("Mês", monthAbbr(x.month)), y: .value("Reais", Double(v) / 100))
            .foregroundStyle(by: .value("Tipo", kind)).position(by: .value("Tipo", kind)).cornerRadius(4)
            .accessibilityLabel("\(kind) em \(monthLong(x.month))").accessibilityValue(reais(v))
    }
}
