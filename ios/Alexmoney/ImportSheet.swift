import AlexmoneyCore
import SwiftUI

struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    var account = ""
    @State private var acc = ""
    @State private var file = ImportFile()
    @State private var rows: [ImportRow] = []
    @State private var flip = false
    @State private var picking = false
    @State private var problem: String?
    @State private var pasting = false
    @State private var pasted = ""

    var body: some View {
        let on = rows.filter { $0.on && !$0.blocked }
        let loans = file.loans.filter(\.on)
        FormSheet(title: "Importar", confirm: "Importar", enabled: !on.isEmpty || !loans.isEmpty, dirty: !rows.isEmpty || !file.loans.isEmpty) {
            try model.change(summary(on.count, loans.count)) { b in
                for r in on { b.put(r.tx) }
                for l in loans { try b.importLoan(l, today: model.today) }
            }
        } content: {
            Section {
                if rows.isEmpty && !file.loans.isEmpty {
                    TotalPanel(title: loans.count == 1 ? "1 empréstimo" : "\(loans.count) empréstimos", value: loans.reduce(0) { $0 + $1.parcel }, note: "Total das parcelas por mês")
                } else if rows.isEmpty {
                    Panel {
                        VStack(spacing: 8) {
                            Image(systemName: "doc.text.magnifyingglass").font(.system(size: 40)).accessibilityHidden(true)
                            Text("Traga fatura, extrato ou empréstimo").font(.title3.weight(.bold))
                            Text("O app separa o que já foi lançado e sugere o pote de cada gasto.").font(.subheadline).multilineTextAlignment(.center)
                        }
                    }
                } else {
                    TotalPanel(title: "\(on.count) de \(rows.count) lançamentos", value: on.filter { $0.tx.kind == .expense }.reduce(0) { $0 + $1.tx.v }, note: "Total em gastos")
                }
            }
            Section {
                AccountPicker(title: "Conta ou cartão", symbol: "building.columns", accounts: model.activeAccounts, selection: $acc)
                Button(file.rows.isEmpty && file.loans.isEmpty ? "Escolher arquivo OFX, CSV ou JSON" : "Trocar arquivo", systemImage: "doc.badge.plus") { picking = true }
                DisclosureGroup("Colar JSON", isExpanded: $pasting) {
                    TextField("Cole aqui", text: $pasted, axis: .vertical).lineLimit(3...8).font(.callout.monospaced()).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("Ler") { load(pasted) }.disabled(pasted.isEmpty)
                }
                if canFlip { Toggle("Gasto é valor positivo", isOn: $flip) }
            } footer: {
                if let problem { Hint(problem, alert: true) } else if !rows.isEmpty { Text(tally(on.count)) } else if file.bad > 0 { Hint("\(file.bad) que não consegui ler.", alert: true) }
            }
            if file.gap != nil || lost != nil { Section { checks } }
            if !file.loans.isEmpty { Section("Empréstimos") { ForEach($file.loans) { LoanLine(row: $0) } } }
            Section { ForEach($rows) { ImportLine(row: $0) } }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
            guard case .success(let url) = result else { return }
            load((try? readFile(url)).map { Importer.decode($0) } ?? "")
        }
        .onAppear { if acc.isEmpty { acc = account.isEmpty ? model.activeAccounts.first?.id ?? "" : account } }
        .onChange(of: acc) { restart() }
        .onChange(of: flip) { propose() }
    }

    /// A conversão de um PDF pode perder linha ou errar valor: o total do documento denuncia.
    @ViewBuilder private var checks: some View {
        if let lost { Hint("Não achei \"\(lost)\" no app. Escolha acima a conta ou o cartão certo.", alert: true) }
        if let gap = file.gap {
            let whole = file.source == .invoice ? "o total da fatura" : "o saldo final do extrato"
            if gap == 0 { Label("A soma bate com \(whole)", systemImage: "checkmark.circle") }
            else { Hint("A soma não bate com \(whole): diferença de \(reais(abs(gap))). Confira antes de importar.", alert: true) }
        }
    }
    private func tally(_ on: Int) -> String {
        let skipped = rows.filter { $0.skip != nil }.count
        let bad = file.bad > 0 ? " Mais \(file.bad) que não consegui ler." : ""
        return "\(rows.count) linhas, \(skipped) já lançadas ou ignoradas.\(bad) Vou importar \(on)."
    }
    private func summary(_ rows: Int, _ loans: Int) -> String {
        var done: [String] = []
        if rows > 0 { done.append(rows == 1 ? "1 lançamento" : "\(rows) lançamentos") }
        if loans > 0 { done.append(loans == 1 ? "1 empréstimo" : "\(loans) empréstimos") }
        return "Importado: " + done.joined(separator: " e ")
    }

    private func load(_ text: String) {
        file = Importer.read(text)
        let empty = file.rows.isEmpty && file.loans.isEmpty
        problem = !empty ? nil : file.bad > 0 ? "Não consegui ler nenhum item. Se for uma cópia do Alexmoney, use Restaurar cópia." : "Não encontrei lançamentos. Use um extrato em OFX ou CSV, ou um JSON válido; PDF ainda não funciona."
        if !empty { pasting = false }
        if let a = Importer.account(model.budget, for: file) { acc = a }
        restart()
    }

    /// O documento diz de que conta é, mas ela não está no app.
    private var lost: String? { Importer.account(model.budget, for: file) == nil && !file.rows.isEmpty ? file.account : nil }
    private var loose: [StatementRow] { file.rows.filter { $0.kind == nil } }
    private var canFlip: Bool { !loose.isEmpty && (model.budget.isCard(acc) || loose[0].json) }

    /// Fatura traz gasto positivo, e extrato, negativo. Sem saber o que é o arquivo, decide pela maioria.
    private func restart() {
        flip = canFlip && (file.source.map { $0 == .invoice } ?? (loose.filter { $0.v > 0 }.count * 2 > loose.count))
        propose()
    }
    private func propose() { rows = model.budget.accounts[acc] == nil ? [] : Importer.propose(model.budget, acc, file.rows, flip: flip, today: model.today) }
}

private struct LoanLine: View {
    @Environment(AppModel.self) private var model
    @Binding var row: LoanRow
    private var detail: String {
        var out = [(row.left == 1 ? "falta 1 parcela de " : "faltam \(row.left) parcelas de ") + reais(row.parcel)]
        if let day = row.day { out.append("dia \(day)") }
        if let rate = row.rate { out.append("\(percentText(rate))% ao mês") }
        if model.budget.loan(named: row.name) != nil { out.append("atualiza o que já existe") }
        return out.joined(separator: ", ")
    }
    var body: some View {
        Toggle(isOn: $row.on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                Text(detail)
                    .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }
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
                    Text([dayShort(t.date), reais(t.kind == .expense || t.kind == .transfer ? -v : v), t.n > 1 ? "parcela \(t.first) de \(t.n)" : nil, t.clr ? nil : model.accountTag(t.acc), row.skip ?? row.warn].compactMap { $0 }.joined(separator: ", "))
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
