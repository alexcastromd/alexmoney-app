import AlexmoneyCore
import Charts
import SwiftUI

struct AnalysisView: View {
    @Environment(AppModel.self) private var model
    @State private var span = 1

    private func months(_ n: Int) -> [String] { (0..<n).map { Dates.add(model.now, $0 - n + 1) } }

    var body: some View {
        NavigationStack {
            List {
                Group { spending; goals; wealth; flow; age }.listRowBackground(Color.card).listRowSeparator(.hidden)
            }
            .pageBackground()
            .navigationTitle("Análise")
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
        }
    }

    @ViewBuilder private var spending: some View {
        let r = Engine.report(model.calc, months(span)), spent = r.cats.filter { $0.value > 0 }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }, top = spent.first?.value ?? 1
        Section { TotalPanel(title: span == 1 ? "Gasto em \(monthName(model.now))" : "Gasto em \(span) meses", value: r.total) }
        Section {
            Picker("Período", selection: $span.animation()) { Text("Este mês").tag(1); Text("3 meses").tag(3); Text("12 meses").tag(12) }.pickerStyle(.segmented).labelsHidden()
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
                .accessibilityElement(children: .combine)
            }
            if spent.isEmpty { Text("Nenhum gasto no período").foregroundStyle(Color.soft) }
        }
    }

    /// As metas cabem na renda?
    @ViewBuilder private var goals: some View {
        let ask = model.goalTotal, usual = model.usualIncome
        if ask > 0 {
            Section {
                LabeledContent("Suas metas pedem por mês", value: num(ask))
                LabeledContent("Costuma entrar por mês", value: usual > 0 ? num(usual) : "Sem dados")
            } header: { GroupTitle(title: "Metas e renda") } footer: {
                if ask > usual && usual > 0 { Hint("Faltam \(reais(ask - usual)) por mês para cumprir todas. Diminua ou adie alguma.", alert: true) }
                else if usual > 0 { Hint("Cabem na sua renda e sobram \(reais(usual - ask)).") }
            }
        }
    }

    private var wealth: some View {
        let b = model.budget, cash = b.accountList.filter { !$0.isCard }.reduce(0) { $0 + Engine.accountBalance(b, $1.id) }
        let cards = model.activeCards.reduce(0) { $0 + $1.owed + $1.future }, debt = cards + b.loans.values.reduce(0) { $0 + Engine.loanStatus(b, $1).balance }
        return Section {
            LabeledContent("Em contas", value: num(cash))
            LabeledContent("Em dívidas", value: num(-debt))
        } header: { GroupTitle(title: "Patrimônio", total: reais(cash - debt)) }
    }

    private var flow: some View {
        Section { FlowChart(flow: Engine.report(model.calc, months(6)).flow).padding(.vertical, 6) } header: { GroupTitle(title: "Renda e gastos") } footer: { Text("Saldos iniciais não entram.") }
    }

    private var age: some View {
        let days = Engine.moneyAge(model.budget)
        return Section { LabeledContent("Idade do dinheiro") { Text(days.map { "\($0) \($0 == 1 ? "dia" : "dias")" } ?? "Sem dados").font(.title2.weight(.bold)).foregroundStyle(Color.primary) } } footer: { Text("Quanto tempo, em média, o dinheiro fica na conta antes de ser gasto. Acima de 30, você já vive da renda do mês passado.") }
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
