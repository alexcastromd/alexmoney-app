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
    @State private var bad = 0
    @State private var pasting = false
    @State private var pasted = ""

    var body: some View {
        let on = rows.filter { $0.on && !$0.blocked }
        FormSheet(title: "Importar extrato", confirm: "Importar", enabled: !on.isEmpty, dirty: !rows.isEmpty) {
            model.change("\(on.count) lançamentos importados") { b in for r in on { b.put(r.tx) } }
        } content: {
            Section {
                if rows.isEmpty {
                    Panel(level: 0.35) {
                        VStack(spacing: 8) {
                            Image(systemName: "doc.text.magnifyingglass").font(.system(size: 40)).accessibilityHidden(true)
                            Text("Traga o extrato do banco").font(.title3.weight(.bold))
                            Text("O app separa o que já foi lançado e sugere o pote de cada gasto.").font(.subheadline).multilineTextAlignment(.center)
                        }
                    }
                } else {
                    TotalPanel(title: "\(on.count) de \(rows.count) lançamentos", value: on.filter { $0.tx.kind == .expense }.reduce(0) { $0 + $1.tx.v }, note: "Total em gastos", level: waterLevel(on.count, of: rows.count))
                }
            }
            Section {
                AccountPicker(title: "Conta ou cartão", symbol: "building.columns", accounts: model.activeAccounts, selection: $acc)
                Button(raw.isEmpty ? "Escolher arquivo OFX, CSV ou JSON" : "Trocar arquivo", systemImage: "doc.badge.plus") { picking = true }
                DisclosureGroup("Colar JSON", isExpanded: $pasting) {
                    TextField("Cole aqui", text: $pasted, axis: .vertical).lineLimit(3...8).font(.callout.monospaced()).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("Ler") { load(pasted) }.disabled(pasted.isEmpty)
                }
                if canFlip { Toggle("Gasto é valor positivo", isOn: $flip) }
            } footer: {
                if let problem { Hint(problem, alert: true) } else if !rows.isEmpty { Text("\(rows.count) linhas, \(rows.filter { $0.skip != nil }.count) já lançadas ou ignoradas.\(bad > 0 ? " Mais \(bad) sem data ou valor válido." : "") Vou importar \(on.count).") }
            }
            Section { ForEach($rows) { ImportLine(row: $0) } }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
            guard case .success(let url) = result else { return }
            load((try? readFile(url)).map { Importer.decode($0) } ?? "")
        }
        .onAppear { if acc.isEmpty { acc = model.activeAccounts.first?.id ?? "" } }
        .onChange(of: acc) { restart() }
        .onChange(of: flip) { propose() }
    }

    private func load(_ text: String) {
        (raw, bad) = Importer.read(text)
        problem = !raw.isEmpty ? nil : bad > 0 ? "Nenhum item tem data e valor que eu consiga ler. Se for uma cópia do Alexmoney, use Restaurar cópia." : "Não encontrei lançamentos. Use um extrato em OFX ou CSV, ou um JSON válido; PDF ainda não funciona."
        if !raw.isEmpty { pasting = false }
        restart()
    }

    private var loose: [StatementRow] { raw.filter { $0.kind == nil } }
    private var canFlip: Bool { !loose.isEmpty && (model.budget.isCard(acc) || loose[0].json) }

    /// Quando a maioria dos valores é positiva, os gastos vêm como positivos.
    private func restart() {
        flip = canFlip && loose.filter { $0.v > 0 }.count * 2 > loose.count
        propose()
    }
    private func propose() { rows = model.budget.accounts[acc] == nil ? [] : Importer.propose(model.budget, acc, raw, flip: flip, today: model.today) }
}

private struct ImportLine: View {
    @Environment(AppModel.self) private var model
    @Binding var row: ImportRow
    var body: some View {
        let t = row.tx, v = t.n > 1 ? Engine.parcels(t.v, t.n)[t.first - 1] : t.v
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: $row.on) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.desc.isEmpty ? TxRow.title(t.kind) : t.desc)
                    Text([dayShort(t.date), reais(t.kind == .expense || t.kind == .transfer ? -v : v), t.n > 1 ? "parcela \(t.first) de \(t.n)" : nil, t.clr ? nil : model.accountName(t.acc), row.skip ?? row.warn].compactMap { $0 }.joined(separator: ", "))
                        .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .disabled(row.blocked)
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
