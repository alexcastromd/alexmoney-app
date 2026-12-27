import AlexmoneyCore
import SwiftUI

struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    var account = ""
    /// Arquivo que chegou pelo botão Compartilhar.
    var text = ""
    @State private var state = ImportBatchState()
    @State private var picking = false
    @State private var problem: String?
    @State private var pasting = false
    @State private var pasted = ""

    private var plan: ImportBatchPlan {
        ImportBatch.plan(on: model.budget, state: state, today: model.today)
    }

    var body: some View {
        let p = plan
        let onRows = p.allRows.filter { $0.on && !$0.blocked }
        let open = p.staged.accountList.filter { !$0.archived }
        FormSheet(
            title: "Importar",
            confirm: "Importar",
            enabled: p.canImport,
            dirty: !state.files.isEmpty
        ) {
            model.change(summary(onRows.count, p.activeItemCount), action: "import", source: .importFile) { b in
                ImportBatch.commit(p, into: &b)
            }
        } content: {
            Section {
                if !p.allRows.isEmpty {
                    TotalPanel(
                        title: "\(onRows.count) de \(p.allRows.count) lançamentos",
                        value: onRows.filter { $0.tx.kind == .expense }.reduce(0) { $0 + $1.tx.v },
                        note: p.activeItemCount > 0 ? "Total em gastos · mais \(p.activeItemCount) \(p.activeItemCount == 1 ? "item" : "itens")" : "Total em gastos"
                    )
                } else {
                    Panel {
                        VStack(spacing: 8) {
                            Image(systemName: "doc.text.magnifyingglass").font(.system(size: 40)).accessibilityHidden(true)
                            Text(p.items.isEmpty && p.missing.isEmpty ? "Traga faturas, extratos e mais" : "\(p.activeItemCount) de \(p.items.count + p.missing.count) itens").font(.title3.weight(.bold))
                            Text(p.items.isEmpty && p.missing.isEmpty ? "Você pode escolher vários arquivos de uma vez. Nada é gravado antes da sua conferência." : "Confira abaixo antes de importar.").font(.subheadline).multilineTextAlignment(.center)
                        }
                    }
                }
            }
            Section {
                if !open.isEmpty && needsUsualAccount(p) {
                    AccountPicker(title: "Conta ou cartão", symbol: "building.columns", accounts: open, selection: $state.usualAccount)
                }
                Button(state.files.isEmpty ? "Escolher arquivos OFX, CSV ou JSON" : "Adicionar mais arquivos", systemImage: "doc.badge.plus") { picking = true }
                if !state.files.isEmpty {
                    HStack {
                        Text(state.files.count == 1 ? (state.files[0].fileName ?? "1 arquivo carregado") : "\(state.files.count) arquivos carregados")
                            .font(.footnote).foregroundStyle(Color.soft)
                        Spacer()
                        Button("Limpar", role: .destructive) { clear() }.font(.footnote)
                    }
                }
                DisclosureGroup("Colar JSON", isExpanded: $pasting) {
                    TextField("Cole aqui", text: $pasted, axis: .vertical).lineLimit(3...8).font(.callout.monospaced()).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("Ler") { appendTexts([(nil, pasted)]); pasted = "" }.disabled(pasted.isEmpty)
                }
                if canFlip(p) {
                    Toggle("Gasto é valor positivo", isOn: Binding {
                        state.flipOverride ?? p.files.first?.flip ?? false
                    } set: { state.flipOverride = $0 })
                }
            } footer: {
                if let problem { Hint(problem, alert: true) }
                else if p.files.contains(where: \.needsAccountChoice) { Hint("Escolha acima a conta ou o cartão que recebe estes lançamentos.", alert: true) }
                else if !p.allRows.isEmpty { Text(tally(p, on: onRows.count)) }
                else if p.bad > 0 { Hint("\(p.bad) \(p.bad == 1 ? "item recusado" : "itens recusados"). Veja o motivo abaixo.", alert: true) }
            }

            if !p.fileErrors.isEmpty {
                Section("Arquivos com erro") {
                    ForEach(p.fileErrors) { err in
                        VStack(alignment: .leading, spacing: 2) {
                            if let name = err.fileName { Text(name).font(.headline) }
                            Hint(err.message, alert: true).font(.footnote)
                        }
                    }
                }
            }

            if !p.missing.isEmpty {
                Section("Contas e cartões que faltam") {
                    ForEach(p.missing) { m in
                        MissingAccountRow(
                            missing: missingBinding(for: m),
                            existing: p.staged.accountList.filter { !$0.archived && $0.type == m.type }
                        )
                    }
                }
            }

            let checked = p.files.filter { $0.gap != nil }
            if !checked.isEmpty {
                Section("Conferência dos totais") {
                    ForEach(checked) { f in checkLine(f, many: checked.count > 1) }
                }
            }

            if !p.rejected.isEmpty {
                Section("Itens recusados (\(p.rejected.count))") {
                    ForEach(p.rejected) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                            Text(item.reason).font(.footnote).foregroundStyle(Color.miss)
                        }
                    }
                }
            }

            if !p.items.isEmpty {
                Section("Potes, contas, cartões, agendados e empréstimos") {
                    ForEach(p.items) { item in
                        BatchItemLine(
                            item: item,
                            existingSameType: existingAccounts(for: item, in: p.staged),
                            resolution: Binding { state.itemResolutions[item.id] } set: { state.itemResolutions[item.id] = $0 },
                            on: Binding { !state.disabledItems.contains(item.id) && item.problem == nil } set: { on in
                                if on { state.disabledItems.remove(item.id) } else { state.disabledItems.insert(item.id) }
                            }
                        )
                    }
                }
            }

            ForEach(p.files) { f in
                if !f.rows.isEmpty {
                    Section(p.files.count > 1 ? fileHeader(f) : "Lançamentos") {
                        ForEach(f.rows) { row in
                            ImportLine(
                                row: row,
                                staged: p.staged,
                                edit: editBinding(fileIndex: f.fileIndex, rowId: row.id)
                            )
                        }
                    }
                }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            let loaded: [(String?, String)] = urls.compactMap { url in
                guard let data = try? readFile(url) else { return nil }
                return (url.lastPathComponent, Importer.decode(data))
            }
            appendTexts(loaded)
        }
        .onAppear {
            if state.usualAccount.isEmpty {
                if !account.isEmpty { state.usualAccount = account }
                else if model.activeAccounts.count == 1 { state.usualAccount = model.activeAccounts[0].id }
            }
            if !text.isEmpty && state.files.isEmpty { appendTexts([(nil, text)]) }
        }
    }

    private func clear() {
        let usual = state.usualAccount
        state = ImportBatchState(files: [], usualAccount: usual)
        problem = nil
    }

    private func appendTexts(_ inputs: [(String?, String)]) {
        var added = 0, badOnly = 0
        for (name, raw) in inputs {
            var f = Importer.read(raw)
            f.fileName = name
            if f.error != nil || !f.rows.isEmpty || !f.items.isEmpty || !f.rejected.isEmpty {
                state.files.append(f)
                added += 1
            } else if f.bad > 0 {
                badOnly += f.bad
            }
        }
        if added > 0 {
            problem = nil
            pasting = false
        } else if state.files.isEmpty {
            problem = badOnly > 0
                ? "Não consegui ler nenhum item. Se for uma cópia do Alexmoney, use Restaurar cópia."
                : "Não encontrei lançamentos. Use um extrato em OFX ou CSV, ou um JSON válido; PDF ainda não funciona."
        }
    }

    private func needsUsualAccount(_ p: ImportBatchPlan) -> Bool {
        let unnamedFile = state.files.contains { !$0.rows.isEmpty && $0.source == nil }
        let unnamedSchedule = state.files.contains { f in f.items.contains { if case .schedule(let s) = $0.what { s.acc == nil } else { false } } }
        return unnamedFile || unnamedSchedule || p.files.contains(where: \.needsAccountChoice) || p.files.isEmpty
    }

    private func canFlip(_ p: ImportBatchPlan) -> Bool {
        guard state.files.count == 1, let f = state.files.first, f.source == nil else { return false }
        let loose = f.rows.filter { $0.kind == nil }
        return !loose.isEmpty && (p.staged.isCard(p.defaultAccount) || loose[0].json)
    }

    private func existingAccounts(for item: BatchItem, in staged: Budget) -> [Account] {
        guard case .account(let r) = item.item.what else { return [] }
        return staged.accountList.filter { !$0.archived && $0.type == r.type }
    }

    private func missingBinding(for m: MissingAccount) -> Binding<MissingAccount> {
        Binding { state.missing[m.id] ?? m } set: { state.missing[m.id] = $0 }
    }

    private func editBinding(fileIndex: Int, rowId: Int) -> Binding<BatchRowEdit> {
        let key = BatchRowKey(fileIndex: fileIndex, rowId: rowId)
        return Binding { state.rowEdits[key] ?? BatchRowEdit() } set: { state.rowEdits[key] = $0 }
    }

    private func fileHeader(_ f: BatchFilePlan) -> String {
        if let acc = f.accountName {
            if f.source == .invoice, let inv = f.invoiceMonth { return "Fatura \(acc) (\(inv))" }
            return f.source == .statement ? "Extrato \(acc)" : acc
        }
        return f.fileName ?? "Lançamentos"
    }

    @ViewBuilder private func checkLine(_ f: BatchFilePlan, many: Bool) -> some View {
        if let gap = f.gap {
            let prefix = many ? "\(fileHeader(f)): " : ""
            let whole = f.source == .invoice ? "o total da fatura" : "o saldo final do extrato"
            if gap == 0 { Label("\(prefix)A soma bate com \(whole)", systemImage: "checkmark.circle") }
            else { Hint("\(prefix)A soma não bate com \(whole): diferença de \(reais(abs(gap))). Confira antes de importar.", alert: true) }
        }
    }

    private func tally(_ p: ImportBatchPlan, on: Int) -> String {
        let skipped = p.allRows.filter { $0.skip != nil }.count
        let bad = p.bad > 0 ? " Mais \(p.bad) que não consegui ler." : ""
        return "\(p.allRows.count) linhas, \(skipped) já lançadas ou ignoradas.\(bad) Vou importar \(on)."
    }

    private func summary(_ rows: Int, _ items: Int) -> String {
        var done: [String] = []
        if rows > 0 { done.append(rows == 1 ? "1 lançamento" : "\(rows) lançamentos") }
        if items > 0 { done.append(items == 1 ? "1 item" : "\(items) itens") }
        return "Importado: " + done.joined(separator: " e ")
    }
}

/// Cria ou vincula uma conta ou cartão citado no arquivo que ainda não existe no app.
private struct MissingAccountRow: View {
    @Binding var missing: MissingAccount
    var existing: [Account]

    private enum Mode: Hashable { case create, existing, expense }

    private var mode: Binding<Mode> {
        Binding {
            switch missing.action {
            case .create: .create
            case .useExisting: .existing
            case .asExpense: .expense
            }
        } set: { next in
            switch next {
            case .create: missing.action = .create
            case .existing: missing.action = .useExisting(existing.first?.id ?? "")
            case .expense: missing.action = .asExpense; missing.confirmed = false
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\"\(missing.rawName)\" não está no app").font(.headline)
            Picker("O que fazer", selection: mode) {
                Text(missing.type == .card ? "Criar cartão" : "Criar conta").tag(Mode.create)
                if missing.fromTransfer { Text("Lançar como gasto").tag(Mode.expense) }
                if !existing.isEmpty { Text(missing.type == .card ? "Usar cartão existente" : "Usar conta existente").tag(Mode.existing) }
            }
            .pickerStyle(.menu)

            switch missing.action {
            case .create:
                TextRow(title: "Nome", symbol: "character.cursor.ibeam", text: $missing.name, prompt: missing.rawName)
                if missing.type == .cash {
                    AmountField(title: "Saldo inicial", symbol: "banknote", value: $missing.balance)
                    DateRow(title: "Data do saldo", symbol: "calendar", date: $missing.date)
                } else {
                    DayField(title: "Dia do fechamento", symbol: "calendar.badge.clock", value: $missing.close)
                    DayField(title: "Dia do vencimento", symbol: "calendar.badge.exclamationmark", value: $missing.due)
                }
                if let err = missing.validationError { Hint(err, alert: true).font(.footnote) }
                Toggle("Confirmar criação", isOn: $missing.confirmed)
                    .disabled(!missing.canConfirmCreate)
            case .useExisting(let id):
                AccountPicker(
                    title: missing.type == .card ? "Cartão" : "Conta",
                    symbol: missing.type == .card ? "creditcard" : "building.columns",
                    accounts: existing,
                    selection: Binding { id } set: { missing.action = .useExisting($0) }
                )
            case .asExpense:
                Text("O pagamento entra como gasto comum, sem criar cartão.").font(.footnote).foregroundStyle(Color.soft)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Conta, cartão, pote, empréstimo ou agendado.
private struct BatchItemLine: View {
    var item: BatchItem
    var existingSameType: [Account]
    @Binding var resolution: ItemResolution?
    @Binding var on: Bool
    @State private var customName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $on) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(item.problem ?? (item.known ? detail + ". Atualiza o que já existe" : detail))
                        .font(.footnote).foregroundStyle(item.problem == nil ? Color.soft : Color.miss).monospacedDigit()
                }
            }
            .disabled(item.problem != nil)

            if item.collision, case .account(let r) = item.item.what {
                let suggestion = r.type == .card ? "\(r.name) cartão" : Importer.cashName(r.name)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Já existe \(r.type == .card ? "uma conta" : "um cartão") com este nome. Renomeie ou escolha existente:")
                        .font(.footnote).foregroundStyle(Color.miss)
                    HStack {
                        TextField("Novo nome", text: $customName)
                            .textFieldStyle(.roundedBorder)
                            .onAppear { if customName.isEmpty { customName = suggestion } }
                        Button("Renomear") { resolution = .rename(customName) }
                            .buttonStyle(.bordered)
                            .disabled(customName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if !existingSameType.isEmpty {
                        Menu("Usar \(r.type == .card ? "cartão" : "conta") existente") {
                            ForEach(existingSameType) { a in
                                Button(a.label) { resolution = .useExisting(a.id) }
                            }
                        }
                        .font(.subheadline)
                    }
                }
            }
        }
    }

    private var title: String {
        switch item.item.what {
        case .account(let r): r.name
        case .pot(let r): r.name
        case .loan(let r): r.name
        case .schedule(let r): r.desc.isEmpty ? TxRow.title(r.kind) : r.desc
        }
    }
    private var detail: String {
        switch item.item.what {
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
        if r.saved > 0 && !item.known { out.append("\(reais(r.saved)) guardados") }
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
    var row: ImportRow
    /// Já com as contas e os potes que vêm no lote.
    var staged: Budget
    @Binding var edit: BatchRowEdit

    var body: some View {
        let t = row.tx
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding { row.on } set: { edit.on = $0 }) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.desc.isEmpty ? TxRow.title(t.kind) : t.desc)
                    Text(detail)
                        .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .disabled(row.blocked || !row.choices.isEmpty)

            if !row.choices.isEmpty {
                Menu("Escolher cartão ou lançar como gasto") {
                    ForEach(row.choices, id: \.self) { id in
                        Button("Pagamento: \(name(id))") { edit.paymentChoice = .card(id); edit.on = true }
                    }
                    Button("Lançar como gasto") { edit.paymentChoice = .expense; edit.on = true }
                }
                .font(.subheadline)
            } else if row.on {
                switch t.kind {
                case .expense, .refund:
                    if let parts = t.split {
                        Text(parts.map { "\($0.cat.flatMap { staged.cats[$0]?.name } ?? "Sem pote") \(reais($0.v))" }.joined(separator: " + "))
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        PotPicker(title: "Pote", selection: Binding { t.cat } set: { edit.catSet = true; edit.cat = $0 }, budget: staged)
                            .font(.subheadline)
                    }
                case .transfer:
                    Text(staged.isCard(t.to) ? "Pagamento: \(name(t.to))" : "Para \(name(t.to))")
                        .font(.subheadline).foregroundStyle(.secondary)
                case .income:
                    if t.payback != nil {
                        Button("Não é devolução", systemImage: "person.2.slash") { edit.clearPayback = true }
                            .font(.subheadline).buttonStyle(.borderless)
                    } else if staged.settings.taxCat != nil {
                        Toggle("Veio da PJ", isOn: Binding { t.tax > 0 } set: { edit.pj = $0 }).font(.subheadline)
                    }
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
}
