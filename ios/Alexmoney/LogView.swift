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
            List { content(days) }
            .listStyle(.plain).environment(\.defaultMinListRowHeight, 0).contentMargins(.top, 0, for: .scrollContent).contentMargins(.bottom, 24, for: .scrollContent)
            .scrollContentBackground(.hidden)
            // Ao puxar a tela para baixo, aparece a cor da faixa. As linhas têm fundo próprio.
            .background { VStack(spacing: 0) { if overview && !days.isEmpty { Color.band.frame(height: 200) }; Color.page }.ignoresSafeArea() }
            .overlay { if days.isEmpty { if query.isEmpty { ContentUnavailableView("Nenhum lançamento", systemImage: "tray") } else { ContentUnavailableView.search(text: query) } } }
            .searchable(text: $query, prompt: "Nome, pote ou valor")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
            .toolbar {
                ToolbarItem(placement: .pinned) {
                    Menu("Filtrar", systemImage: model.logFilter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
                        Picker("Mostrar", selection: $model.logFilter) {
                            Text("Tudo").tag(AppModel.LogFilter.all)
                            Text("Sem pote").tag(AppModel.LogFilter.noPot)
                            ForEach([false, true], id: \.self) { card in
                                Section(card ? "Cartões" : "Contas") { ForEach(model.budget.accountList.filter { $0.isCard == card }) { Text($0.label).tag(AppModel.LogFilter.account($0.id)) } }
                            }
                        }
                    }
                }
            }
        }
        .sheets($sheet)
    }

    @ViewBuilder private func content(_ days: [(key: String, value: [Tx])]) -> some View {
        if case .account(let id) = model.logFilter, model.budget.accounts[id]?.isCard == false { balance(id) }
        if overview && !days.isEmpty { summary }
        if overview && !model.budget.recs.isEmpty { scheduled }
        ForEach(days, id: \.key) { day, txs in
            let sum = total(txs)
            SmallTitle(title: dayLong(day).capitalizedFirst + (day.hasPrefix(String(model.today.prefix(4))) ? "" : " de \(day.prefix(4))"), total: sum == 0 ? "" : (sum > 0 ? "+" : "") + num(sum)).listPiece()
            ForEach(txs) { t in row(t, first: t.id == txs.first?.id, last: t.id == txs.last?.id) }
        }
    }

    /// Lista inteira, sem filtro nem busca.
    private var overview: Bool { model.logFilter == .all && query.isEmpty }

    /// O mês em uma olhada: o que entrou e o que saiu. A água é o que ainda não saiu.
    @ViewBuilder private var summary: some View {
        if let f = Engine.report(model.calc, [model.now]).flow.first {
            Band(level: f.income > 0 ? waterLevel(f.income - f.out, of: f.income) : nil) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(monthLong(model.now).capitalizedFirst).font(.subheadline)
                    HStack(alignment: .top, spacing: 16) {
                        stat("Entrou", f.income, "arrow.down.left")
                        stat("Saiu", f.out, "arrow.up.right")
                    }
                }
            }
            .listPiece()
        }
    }
    /// Transferências e saldos iniciais não contam no total do dia.
    private func total(_ txs: [Tx]) -> Int {
        var sum = 0
        for t in txs {
            if t.kind == .expense { sum -= t.v } else if t.kind == .refund || t.kind == .income { sum += t.v }
        }
        return sum
    }
    private func stat(_ title: String, _ v: Int, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) { Image(systemName: symbol); Text(title) }.font(.subheadline)
            Text(reais(v)).font(.title2.weight(.bold)).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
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

    private func row(_ t: Tx, first: Bool, last: Bool) -> some View {
        HStack(spacing: 4) {
            Button { sheet = .tx(t.id) } label: { TxRow(tx: t) }.buttonStyle(.plain)
            if checking && t.kind != .start && t.kind != .adjust {      // saldo inicial e ajuste já contam como conferidos
                Button { toggle(t) } label: {
                    Image(systemName: t.clr ? "checkmark.circle.fill" : "circle").font(.title3)
                        .foregroundStyle(t.clr ? Color.good : Color.soft).frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).padding(.trailing, -12)
                .accessibilityLabel("Conferido com o banco").accessibilityAddTraits(t.clr ? .isSelected : [])
            }
        }
        .cardRow().listCard(first: first, last: last)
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
        Card {
            LabeledContent("Saldo", value: reais(Engine.accountBalance(model.budget, id))).cardRow()
            LabeledContent("Conferido", value: reais(Engine.clearedBalance(model.budget, id))).cardRow()
            Button { sheet = .reconcile(id) } label: { Text("Conferir com o banco").fontWeight(.medium).foregroundStyle(Color.brand).cardRow() }.buttonStyle(.plain)
        }
        .padding(.top, 16).listPiece()
    }

    private func repeats(_ f: Frequency) -> String {
        switch f {
        case .once: "uma vez"
        case .week: "toda semana"
        case .month: "todo mês"
        case .year: "todo ano"
        }
    }

    @ViewBuilder private var scheduled: some View {
        let list = model.budget.recList
        SmallTitle(title: "Agendados").listPiece()
        Card {
            ForEach(list) { r in
                Button { sheet = .recurring(r.id) } label: {
                    TxRow(tx: r.tx, detail: "\(dayShort(r.next)), " + repeats(r.freq)).cardRow()
                }
                .buttonStyle(.plain)
            }
        }
        .listPiece()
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
        FormSheet(title: "Conferir com o banco", confirm: "Concluir", dirty: typed) {
            if !typed { throw Invalid("Informe o saldo que aparece no banco.") }
            model.change(diff == 0 ? "Conta conferida" : "Conta conferida, com ajuste") { b in
                b.accounts[id]?.checked = model.today
                for t in seen { b.tx[t.id]?.clr = true }
                if diff != 0 { b.put(Tx(kind: .adjust, acc: id, v: diff, date: model.today, desc: "Ajuste de conferência", clr: true)) }
            }
        } content: {
            Section { AccountAmount(name: model.accountName(id), caption: "Saldo no banco agora", value: $bank, note: "No app: \(reais(cleared)) conferidos") }
            Section {
                Toggle("Saldo negativo", isOn: $negative)
                if !typed { Button("O saldo é zero") { typed = true } }
            } footer: {
                if typed { Hint(diff == 0 ? "Bateu com o banco." : "Diferença de \(reais(diff)). Se concluir assim, crio um ajuste.", alert: diff != 0) }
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
