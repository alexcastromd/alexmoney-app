import AlexmoneyCore
import SwiftUI

struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    var account = ""
    /// Arquivo que chegou pelo botão Compartilhar.
    var text = ""
    @State private var acc = ""
    @State private var file = ImportFile()
    @State private var staged = Budget()
    /// Item que não pode entrar → o motivo.
    @State private var blocked: [Int: String] = [:]
    @State private var rows: [ImportRow] = []
    @State private var flip = false
    @State private var picking = false
    @State private var problem: String?
    @State private var pasting = false
    @State private var pasted = ""

    var body: some View {
        let on = rows.filter { $0.on && !$0.blocked }
        let items = file.items.filter { $0.on && blocked[$0.id] == nil }
        FormSheet(title: "Importar", confirm: "Importar", enabled: !on.isEmpty || !items.isEmpty, dirty: !rows.isEmpty || !file.items.isEmpty) {
            try model.change(summary(on.count, items.count)) { b in
                if b.isEmpty { b = base }
                for i in items where i.first { try b.apply(i, today: model.today) }
                for r in on { b.put(r.tx) }
                for i in items where !i.first { try b.apply(i, usual: acc, today: model.today) }
            }
        } content: {
            Section {
                if !rows.isEmpty {
                    TotalPanel(title: "\(on.count) de \(rows.count) lançamentos", value: on.filter { $0.tx.kind == .expense }.reduce(0) { $0 + $1.tx.v }, note: "Total em gastos")
                } else {
                    Panel {
                        VStack(spacing: 8) {
                            Image(systemName: "doc.text.magnifyingglass").font(.system(size: 40)).accessibilityHidden(true)
                            Text(file.items.isEmpty ? "Traga fatura, extrato e mais" : "\(items.count) de \(file.items.count) itens").font(.title3.weight(.bold))
                            Text(file.items.isEmpty ? "O app separa o que já foi lançado e sugere o pote de cada gasto." : "Confira abaixo antes de importar.").font(.subheadline).multilineTextAlignment(.center)
                        }
                    }
                }
            }
            Section {
                AccountPicker(title: "Conta ou cartão", symbol: "building.columns", accounts: open, selection: $acc)
                Button(file.rows.isEmpty && file.items.isEmpty ? "Escolher arquivo OFX, CSV ou JSON" : "Trocar arquivo", systemImage: "doc.badge.plus") { picking = true }
                DisclosureGroup("Colar JSON", isExpanded: $pasting) {
                    TextField("Cole aqui", text: $pasted, axis: .vertical).lineLimit(3...8).font(.callout.monospaced()).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("Ler") { load(pasted) }.disabled(pasted.isEmpty)
                }
                if canFlip { Toggle("Gasto é valor positivo", isOn: $flip) }
            } footer: {
                if let problem { Hint(problem, alert: true) } else if !rows.isEmpty { Text(tally(on.count)) } else if file.bad > 0 { Hint("\(file.bad) que não consegui ler.", alert: true) }
            }
            if file.gap != nil || lost != nil { Section { checks } }
            if !file.items.isEmpty { Section { ForEach($file.items) { ItemLine(item: $0, known: base.has($0.wrappedValue), problem: blocked[$0.wrappedValue.id]) } } }
            Section { ForEach($rows) { ImportLine(row: $0, staged: staged) } }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
            guard case .success(let url) = result else { return }
            load((try? readFile(url)).map { Importer.decode($0) } ?? "")
        }
        .onAppear {
            if acc.isEmpty { acc = account.isEmpty ? model.activeAccounts.first?.id ?? "" : account }
            if !text.isEmpty && file == ImportFile() { load(text) }
        }
        .onChange(of: acc) { restart() }
        .onChange(of: flip) { propose() }
        .onChange(of: file.items) { propose() }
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
    private func summary(_ rows: Int, _ items: Int) -> String {
        var done: [String] = []
        if rows > 0 { done.append(rows == 1 ? "1 lançamento" : "\(rows) lançamentos") }
        if items > 0 { done.append(items == 1 ? "1 item" : "\(items) itens") }
        return "Importado: " + done.joined(separator: " e ")
    }

    private func load(_ text: String) {
        file = Importer.read(text)
        let empty = file.rows.isEmpty && file.items.isEmpty
        problem = !empty ? nil : file.bad > 0 ? "Não consegui ler nenhum item. Se for uma cópia do Alexmoney, use Restaurar cópia." : "Não encontrei lançamentos. Use um extrato em OFX ou CSV, ou um JSON válido; PDF ainda não funciona."
        if !empty { pasting = false }
        stage()
        if open.isEmpty && !file.rows.isEmpty { problem = "Adicione antes a conta ou o cartão destes lançamentos." }
        if let a = Importer.account(staged, for: file) { acc = a } else if staged.accounts[acc] == nil { acc = open.first?.id ?? "" }
        restart()
    }

    /// App ainda vazio: os potes vêm do arquivo ou, se ele não traz nenhum, são os iniciais.
    private var base: Budget {
        if !model.budget.isEmpty { return model.budget }
        return file.items.contains { if case .pot = $0.what { true } else { false } } ? Budget() : Seed.starter()
    }
    private var open: [Account] { (file.items.isEmpty ? model.budget : staged).accountList.filter { !$0.archived } }
    /// O orçamento como fica com os itens marcados, para os lançamentos acharem contas e potes que vêm no mesmo arquivo.
    private func stage() {
        var b = base, wrong: [Int: String] = [:]
        for i in file.items.filter(\.first) + file.items.filter({ !$0.first }) {
            var next = b
            do {
                try next.apply(i, usual: acc, today: model.today)
                if i.on { b = next }
            } catch { wrong[i.id] = (error as? Invalid)?.message ?? "Não consegui ler." }
        }
        staged = b; blocked = wrong
    }

    /// O documento diz de que conta é, mas ela não está no app.
    private var lost: String? { Importer.account(staged, for: file) == nil && !file.rows.isEmpty ? file.account : nil }
    private var loose: [StatementRow] { file.rows.filter { $0.kind == nil } }
    private var canFlip: Bool { !loose.isEmpty && (staged.isCard(acc) || loose[0].json) }

    /// Fatura traz gasto positivo, e extrato, negativo. Sem saber o que é o arquivo, decide pela maioria.
    private func restart() {
        flip = canFlip && (file.source.map { $0 == .invoice } ?? (loose.filter { $0.v > 0 }.count * 2 > loose.count))
        propose()
    }
    private func propose() {
        stage()
        rows = staged.accounts[acc] == nil ? [] : Importer.propose(staged, acc, file.rows, flip: flip, today: model.today)
    }
}

/// Conta, cartão, pote, empréstimo ou agendado.
private struct ItemLine: View {
    @Binding var item: ImportItem
    var known: Bool
    var problem: String?
    var body: some View {
        Toggle(isOn: $item.on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(problem ?? (known ? detail + ". Atualiza o que já existe" : detail)).font(.footnote).foregroundStyle(problem == nil ? Color.soft : Color.miss).monospacedDigit()
            }
        }
        .disabled(problem != nil)
    }

    private var title: String {
        switch item.what {
        case .account(let r): r.name
        case .pot(let r): r.name
        case .loan(let r): r.name
        case .schedule(let r): r.desc.isEmpty ? TxRow.title(r.kind) : r.desc
        }
    }
    private var detail: String {
        switch item.what {
        case .account(let r): account(r)
        case .pot(let r): pot(r)
        case .loan(let r): loan(r)
        case .schedule(let r): schedule(r)
        }
    }
    private func account(_ r: AccountRow) -> String {
        if r.type == .cash { return "Conta, saldo de " + reais(r.balance) + (r.date.map { " em " + dayNumeric($0) } ?? "") }
        var out = "Cartão, fecha dia \(r.close) e vence dia \(r.due)"
        if r.closed > 0 { out += ", fechada " + reais(r.closed) }
        if r.open > 0 { out += ", aberta " + reais(r.open) }
        return out
    }
    private func pot(_ r: PotRow) -> String {
        var out = ["Pote"]
        if let g = r.group { out.append(g) }
        if let g = r.goal {
            switch g.t {
            case .month: out.append("meta de \(reais(g.v)) por mês")
            case .refill: out.append("completar até \(reais(g.v)) por mês")
            case .by: out.append("juntar \(reais(g.v)) até \(monthLong(g.by ?? ""))")
            }
        }
        if r.saved > 0 && !known { out.append("\(reais(r.saved)) guardados") }
        return out.joined(separator: ", ")
    }
    private func loan(_ r: LoanRow) -> String {
        var out = ["Empréstimo", (r.left == 1 ? "falta 1 parcela de " : "faltam \(r.left) parcelas de ") + reais(r.parcel)]
        if let day = r.day { out.append("dia \(day)") }
        if let rate = r.rate { out.append("\(percentText(rate))% ao mês") }
        return out.joined(separator: ", ")
    }
    private func schedule(_ r: ScheduleRow) -> String {
        let how: String
        switch r.freq {
        case .once: how = "uma vez, em " + dayNumeric(r.next)
        case .week: how = "toda semana, desde " + dayNumeric(r.next)
        case .month: how = "todo mês, dia \(Dates.day(r.next))"
        case .year: how = "todo ano, em " + dayShort(r.next)
        }
        return "Agendado, " + reais(r.kind == .income ? r.v : -r.v) + ", " + how
    }
}

private struct ImportLine: View {
    @Binding var row: ImportRow
    /// Já com as contas e os potes que vêm no mesmo arquivo.
    var staged: Budget
    var body: some View {
        let t = row.tx
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: $row.on) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.desc.isEmpty ? TxRow.title(t.kind) : t.desc)
                    Text(detail)
                        .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .disabled(row.blocked)
            if row.on {
                switch t.kind {
                case .expense, .refund:
                    if let parts = t.split { Text(parts.map { "\($0.cat.flatMap { staged.cats[$0]?.name } ?? "Sem pote") \(reais($0.v))" }.joined(separator: " + ")).font(.subheadline).foregroundStyle(.secondary) }
                    else { PotPicker(title: "Pote", selection: $row.tx.cat, budget: staged).font(.subheadline) }
                case .transfer: Text(staged.isCard(t.to) ? "Pagamento: \(name(t.to))" : "Para \(name(t.to))").font(.subheadline).foregroundStyle(.secondary)
                case .income:
                    // Marcada como devolução de conta dividida: dá para desmarcar aqui.
                    if t.payback != nil { Button("Não é devolução", systemImage: "person.2.slash") { row.tx.payback = nil; row.warn = nil }.font(.subheadline).buttonStyle(.borderless) }
                    else if staged.settings.taxCat != nil { Toggle("Veio da PJ", isOn: company).font(.subheadline) }
                case .start, .adjust: EmptyView()
                }
            }
        }
    }

    private func name(_ id: String?) -> String { id.flatMap { staged.accounts[$0]?.label } ?? "Conta removida" }
    private var detail: String {
        let t = row.tx, v = t.n > 1 ? Engine.parcels(t.v, t.n)[t.first - 1] : t.v
        var out = [dayShort(t.date), reais(t.kind == .expense || t.kind == .transfer ? -v : v)]
        if t.n > 1 { out.append("parcela \(t.first) de \(t.n)") }
        if !t.clr { out.append(staged.isCard(t.acc) ? "Cartão \(name(t.acc))" : name(t.acc)) }
        if let note = row.skip ?? row.warn { out.append(note) }
        if !t.note.isEmpty { out.append(t.note) }
        return out.joined(separator: ", ")
    }
    private var company: Binding<Bool> {
        Binding { row.tx.tax > 0 } set: { on in
            row.tx.tax = on ? Int((Double(row.tx.v) * staged.settings.taxPct / 100).rounded()) : 0
            row.tx.taxCat = row.tx.tax > 0 ? staged.settings.taxCat : nil
        }
    }
}
