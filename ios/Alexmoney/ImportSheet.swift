import AlexmoneyCore
import SwiftUI

struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    @State private var acc = ""
    @State private var raw: [StatementRow] = []
    @State private var rows: [ImportRow] = []
    @State private var flip = false
    @State private var picking = false
    @State private var problem: String?

    var body: some View {
        let on = rows.filter { $0.on && !$0.isCardPayment }
        FormSheet(title: "Importar extrato", confirm: on.isEmpty ? "Importar" : "Importar \(on.count)", enabled: !on.isEmpty, dirty: !rows.isEmpty) {
            model.change("\(on.count) lançamentos importados") { b in for r in on { b.put(r.tx) } }
        } content: {
            Section {
                AccountPicker(title: "Conta ou cartão", accounts: model.activeAccounts, selection: $acc)
                Button(raw.isEmpty ? "Escolher arquivo OFX ou CSV" : "Trocar arquivo", systemImage: "doc.badge.plus") { picking = true }
                if model.budget.isCard(acc) && !raw.isEmpty { Toggle("Compra é valor positivo", isOn: $flip) }
            } footer: {
                if let problem { Hint(problem, alert: true) } else if !rows.isEmpty { Text("\(rows.count) linhas, \(rows.filter { $0.skip != nil }.count) já lançadas ou ignoradas.") }
            }
            Section { ForEach($rows) { ImportLine(row: $0) } }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
            guard case .success(let url) = result else { return }
            raw = (try? readFile(url)).map { Importer.parseFile(Importer.decode($0)) } ?? []
            problem = raw.isEmpty ? "Não encontrei lançamentos neste arquivo. Baixe o extrato em OFX ou CSV; PDF ainda não funciona." : nil
            restart()
        }
        .onAppear { if acc.isEmpty { acc = model.activeAccounts.first?.id ?? "" } }
        .onChange(of: acc) { restart() }
        .onChange(of: flip) { propose() }
    }

    /// Fatura em que a maioria dos valores é positiva traz as compras como positivas.
    private func restart() {
        flip = model.budget.isCard(acc) && raw.filter { $0.v > 0 }.count > raw.count / 2
        propose()
    }
    private func propose() { rows = model.budget.accounts[acc] == nil ? [] : Importer.propose(model.budget, acc, raw, flip: flip) }
}

private struct ImportLine: View {
    @Environment(AppModel.self) private var model
    @Binding var row: ImportRow
    var body: some View {
        let t = row.tx, v = t.n > 1 ? Engine.parcels(t.v, t.n)[1] : t.v
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: $row.on) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.desc.isEmpty ? TxRow.title(t.kind) : t.desc)
                    Text([dayShort(t.date), reais(t.kind == .expense || t.kind == .transfer ? -v : v), t.n > 1 ? "parcela \(t.first) de \(t.n)" : nil, row.skip].compactMap { $0 }.joined(separator: ", "))
                        .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .disabled(row.isCardPayment)
            if row.on {
                switch t.kind {
                case .expense, .refund: PotPicker(title: "Pote", selection: $row.tx.cat).font(.subheadline)
                case .transfer: Text("Pagamento: \(model.accountName(t.to))").font(.subheadline).foregroundStyle(.secondary)
                case .income:
                    if let cat = model.budget.settings.taxCat {
                        Toggle("Veio da PJ", isOn: Binding { t.tax > 0 } set: { on in
                            row.tx.tax = on ? Int((Double(t.v) * model.budget.settings.taxPct / 100).rounded()) : 0
                            row.tx.taxCat = row.tx.tax > 0 ? cat : nil
                        })
                        .font(.subheadline)
                    }
                case .start, .adjust: EmptyView()
                }
            }
        }
    }
}
