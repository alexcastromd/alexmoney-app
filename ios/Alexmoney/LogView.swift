import AlexmoneyCore
import SwiftUI

struct LogView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var sheet: Sheet?

    var body: some View {
        @Bindable var model = model
        let days = Dictionary(grouping: rows, by: \.date).sorted { $0.key > $1.key }
        NavigationStack {
            List { content(days).listRowBackground(Color.card).listRowSeparator(.hidden) }
            .pageBackground()
            .overlay { if days.isEmpty { if query.isEmpty { ContentUnavailableView("Nenhum lançamento", systemImage: "tray") } else { ContentUnavailableView.search(text: query) } } }
            .searchable(text: $query, prompt: "Nome, pote ou valor")
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Novo gasto", systemImage: "plus") { sheet = .say }.disabled(model.activeAccounts.isEmpty) }
                ToolbarItem(placement: .topBarPinnedTrailing) {
                    Menu("Filtrar", systemImage: model.logFilter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
                        Picker("Mostrar", selection: $model.logFilter) {
                            Text("Tudo").tag(AppModel.LogFilter.all)
                            Text("Sem pote").tag(AppModel.LogFilter.noPot)
                            ForEach(model.budget.accountList) { Text($0.name).tag(AppModel.LogFilter.account($0.id)) }
                        }
                    }
                }
            }
        }
        .sheets($sheet)
    }

    @ViewBuilder private func content(_ days: [(key: String, value: [Tx])]) -> some View {
        if case .account(let id) = model.logFilter, model.budget.accounts[id]?.isCard == false { balance(id) }
        if model.logFilter == .all && query.isEmpty && !model.budget.recs.isEmpty { scheduled }
        ForEach(days, id: \.key) { day, txs in
            Section(dayLong(day).capitalizedFirst + (day.hasPrefix(String(model.today.prefix(4))) ? "" : " de \(day.prefix(4))")) { ForEach(txs) { row($0) } }
        }
    }

    /// O círculo de conferido só aparece ao olhar uma conta; nas outras telas, a marca fica no toque longo e no deslizar.
    private var checking: Bool { if case .account = model.logFilter { true } else { false } }

    private var title: String {
        switch model.logFilter {
        case .all: "Movimentos"
        case .noPot: "Sem pote"
        case .account(let id): model.accountName(id)
        }
    }

    private var rows: [Tx] {
        let q = Importer.plain(query)
        return model.budget.txList.reversed().filter { t in
            switch model.logFilter {
            case .all: break
            case .noPot: if !t.lacksPot { return false }
            case .account(let id): if t.acc != id && t.to != id { return false }
            }
            if q.isEmpty { return true }
            let pots = ([t.cat] + (t.split ?? []).map(\.cat)).compactMap { $0 }.map(model.potName)
            return Importer.plain(([t.desc, t.note, plainNum(abs(t.v)), num(abs(t.v))] + pots).joined(separator: " ")).contains(q)
        }
    }

    private func row(_ t: Tx) -> some View {
        HStack(spacing: 4) {
            Button { sheet = .tx(t.id) } label: { TxRow(tx: t) }.buttonStyle(.plain)
            if checking {
                Button { toggle(t) } label: {
                    Image(systemName: t.clr ? "checkmark.circle.fill" : "circle").font(.title3)
                        .foregroundStyle(t.clr ? Color.good : Color.soft).frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).padding(.trailing, -12)
                .accessibilityLabel("Conferido com o banco").accessibilityAddTraits(t.clr ? .isSelected : [])
            }
        }
        .swipeActions(edge: .leading) { check(t).tint(Color.good) }
        .contextMenu { check(t) }
        .swipeActions(edge: .trailing) {
            Button("Apagar", systemImage: "trash", role: .destructive) { model.change("Apagado") { $0.tx[t.id] = nil } }
        }
    }
    private func check(_ t: Tx) -> some View {
        Button(t.clr ? "Tirar conferido" : "Conferido com o banco", systemImage: t.clr ? "circle" : "checkmark.circle") { toggle(t) }
    }
    private func toggle(_ t: Tx) { model.change { $0.tx[t.id]?.clr.toggle() } }

    private func balance(_ id: String) -> some View {
        Section {
            LabeledContent("Saldo", value: reais(Engine.accountBalance(model.budget, id)))
            LabeledContent("Conferido", value: reais(Engine.clearedBalance(model.budget, id)))
            Button("Conferir com o banco") { sheet = .reconcile(id) }
        }
    }

    private func repeats(_ f: Frequency) -> String {
        switch f {
        case .once: "uma vez"
        case .week: "toda semana"
        case .month: "todo mês"
        case .year: "todo ano"
        }
    }

    private var scheduled: some View {
        Section("Agendados") {
            ForEach(model.budget.recList) { r in
                Button { sheet = .recurring(r.id) } label: {
                    TxRow(tx: r.tx, detail: "\(dayShort(r.next)), " + repeats(r.freq))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ReconcileSheet: View {
    @Environment(AppModel.self) private var model
    var id: String
    @State private var bank = 0
    @State private var typed = false
    @State private var negative = false
    @State private var off = Set<String>()          // o que ainda não aparece no banco

    var body: some View {
        let wait = model.budget.txList.filter { !$0.clr && $0.kind != .start && $0.kind != .adjust && ($0.acc == id || $0.to == id) && $0.date <= model.today }
        let cleared = Engine.clearedBalance(model.budget, id), seen = wait.filter { !off.contains($0.id) }
        let diff = (negative ? -bank : bank) - cleared - seen.reduce(0) { $0 + Engine.effect($1, on: id) }
        FormSheet(title: "Conferir \(model.accountName(id))", confirm: "Concluir", dirty: typed) {
            if !typed { throw Invalid("Informe o saldo que aparece no banco.") }
            model.change(diff == 0 ? "Conta conferida" : "Conta conferida, com ajuste") { b in
                b.accounts[id]?.checked = model.today
                for t in seen { b.tx[t.id]?.clr = true }
                if diff != 0 { b.put(Tx(kind: .adjust, acc: id, v: diff, date: model.today, desc: "Ajuste de conferência", clr: true)) }
            }
        } content: {
            Section {
                AmountField(title: "Saldo no banco agora", value: $bank, large: true)
                Toggle("Saldo negativo", isOn: $negative)
                if !typed { Button("O saldo é zero") { typed = true } }
            } footer: {
                if typed { Hint(diff == 0 ? "Bateu com o banco." : "Diferença de \(reais(diff)). Se concluir assim, crio um ajuste.", alert: diff != 0) }
                else { Text("No app: \(reais(cleared)) já conferidos.") }
            }
            Section("O que já aparece no banco") {
                ForEach(wait) { t in
                    Toggle(isOn: Binding { !off.contains(t.id) } set: { if $0 { off.remove(t.id) } else { off.insert(t.id) } }) {
                        VStack(alignment: .leading) {
                            Text(t.desc.isEmpty ? TxRow.title(t.kind) : t.desc)
                            Text("\(dayShort(t.date)), \(num(Engine.effect(t, on: id)))").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                if wait.isEmpty { Text("Tudo já está conferido").foregroundStyle(.secondary) }
            }
        }
        .onChange(of: bank) { typed = true }
    }
}
