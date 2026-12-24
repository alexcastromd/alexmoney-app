import AlexmoneyCore
import Charts
import SwiftUI

struct AnalysisView: View {
    @Environment(AppModel.self) private var model
    @State private var span = 1

    private func months(_ n: Int) -> [String] { (0..<n).map { Dates.add(model.now, $0 - n + 1) } }

    var body: some View {
        let b = model.budget, r = Engine.report(model.calc, months(span)), spent = r.cats.filter { $0.value > 0 }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
        let cash = b.accountList.filter { !$0.isCard }.reduce(0) { $0 + Engine.accountBalance(b, $1.id) }
        let debt = model.activeCards.reduce(0) { $0 + $1.owed + $1.future } + b.loans.values.reduce(0) { $0 + Engine.loanStatus(b, $1).balance }
        NavigationStack {
            List {
                Section {
                    Hero(level: 0.18) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Patrimônio").font(.subheadline)
                            Money(value: cash - debt)
                            Text("\(reais(cash)) em contas, \(reais(debt)) em dívidas").font(.footnote)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Section {
                    Picker("Período", selection: $span.animation()) { Text("Este mês").tag(1); Text("3 meses").tag(3); Text("12 meses").tag(12) }.pickerStyle(.segmented).labelsHidden()
                    ForEach(spent, id: \.key) { key, v in
                        VStack(spacing: 5) {
                            HStack { Text(model.potName(key)); Spacer(); Text(num(v)).fontWeight(.semibold).monospacedDigit() }
                            GeometryReader { g in Capsule().fill(model.color(key)).frame(width: max(3, g.size.width * Double(v) / Double(spent[0].value))) }.frame(height: 8).accessibilityHidden(true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if spent.isEmpty { Text("Nenhum gasto no período").foregroundStyle(.secondary) }
                } header: { HStack { Text("Gastos por pote"); Spacer(); Text(reais(r.total)).monospacedDigit() }.textCase(nil) }
                Section {
                    FlowChart(flow: Engine.report(model.calc, months(6)).flow).padding(.vertical, 6)
                } header: { Text("Renda e gastos") } footer: { Text("Saldos iniciais não entram.") }
                Section {
                    let age = Engine.moneyAge(b)
                    LabeledContent("Idade do dinheiro") { Text(age.map { "\($0) \($0 == 1 ? "dia" : "dias")" } ?? "–").font(.system(.title2, design: .rounded, weight: .bold)) }
                } footer: { Text("Quanto tempo, em média, o dinheiro fica na conta antes de ser gasto. Acima de 30, você já vive da renda do mês passado.") }
            }
            .navigationTitle("Análise")
            .navigationBarTitleDisplayMode(.inline)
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
        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Double.self) { Text(n.formatted(.number.notation(.compactName).locale(Locale(identifier: "pt_BR")))) } } } }
        .frame(height: 190)
    }
    private func bar(_ x: Report.Flow, _ v: Int, _ kind: String) -> some ChartContent {
        BarMark(x: .value("Mês", monthAbbr(x.month)), y: .value("Reais", Double(v) / 100))
            .foregroundStyle(by: .value("Tipo", kind)).position(by: .value("Tipo", kind)).cornerRadius(4)
            .accessibilityLabel("\(kind) em \(monthLong(x.month))").accessibilityValue(reais(v))
    }
}
