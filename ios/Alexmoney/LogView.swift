import AlexmoneyCore
import SwiftUI

struct LogView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var sheet: Sheet?
    /// Mês escolhido no topo; sem escolha, o atual.
    @State private var picked: String?

    private var month: String { picked ?? model.now }
    @State private var analysing = false
    @State private var scheduledCache: (revision: Int, month: String, items: [Scheduled])?

    var body: some View {
        @Bindable var model = model
        let all = rows
        let shown = overview ? all.filter { $0.date.hasPrefix(month) } : all
        let days = Dictionary(grouping: shown, by: \.date).sorted { $0.key > $1.key }
        let pending = pendingToConfirm
        let up = upcomingItems
        NavigationStack {
            List { content(days, empty: all.isEmpty, pending: pending, upcoming: up) }
            .listStyle(.plain).environment(\.defaultMinListRowHeight, 0).contentMargins(.top, 0, for: .scrollContent).contentMargins(.bottom, 24, for: .scrollContent)
            .scrollContentBackground(.hidden)
            // Ao puxar a tela para baixo, aparece a cor da faixa. As linhas têm fundo próprio.
            .background { VStack(spacing: 0) { if overview && !all.isEmpty { Color.band.frame(height: 100) }; Color.page }.ignoresSafeArea() }
            .overlay {
                if all.isEmpty && pending.isEmpty && up.isEmpty {
                    if query.isEmpty { ContentUnavailableView("Nenhum lançamento", systemImage: "tray") } else { ContentUnavailableView.search(text: query) }
                }
            }
            .searchable(text: $query, prompt: "Nome, \(model.potWord) ou valor")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
            .toolbar {
                if overview && !all.isEmpty {
                    ToolbarItem(placement: .principal) {
                        MonthButton(month: month) { m in
                            guard Dates.isReasonableMonth(m) else { return }
                            withAnimation {
                                picked = m == model.now ? nil : m
                                refreshScheduledCache()
                            }
                        }
                    }
                }
                if overview && month != model.now {
                    ToolbarItem(placement: .topBarLeading) { Button("Hoje") { withAnimation { picked = nil; scheduledCache = nil } } }
                }
                ToolbarItem(placement: .pinned) {
                    Menu("Filtrar", systemImage: model.logFilter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
                        Picker("Mostrar", selection: $model.logFilter) {
                            Text("Tudo").tag(AppModel.LogFilter.all)
                            Text(model.noPotName).tag(AppModel.LogFilter.noPot)
                            ForEach([false, true], id: \.self) { card in
                                Section(card ? "Cartões" : "Contas") { ForEach(model.snapshot.accounts.filter { $0.isCard == card }) { Text($0.label).tag(AppModel.LogFilter.account($0.id)) } }
                            }
                        }
                    }
                }
            }
            .navigationDestination(isPresented: $analysing) { AnalysisView() }
        }
        .sheets($sheet)
        .onChange(of: model.snapshot.revision) { refreshScheduledCache() }
        #if DEBUG
        .onChange(of: PhotoTour.shared.screen, initial: true) { _, name in if PhotoTour.on { analysing = name == "analise" } }
        #endif
    }

    @ViewBuilder private func content(_ days: [(key: String, value: [Tx])], empty: Bool, pending: [Recurring], upcoming: [Scheduled]) -> some View {
        if case .account(let id) = model.logFilter, model.budget.accounts[id]?.isCard == false { balance(id) }
        if overview && !empty { summary; analysis }
        if overview && !empty && days.isEmpty && (month < model.now || (upcoming.isEmpty && pending.isEmpty)) {
            Text("Nenhum lançamento em \(monthName(month))").foregroundStyle(Color.soft).frame(maxWidth: .infinity).padding(.top, 32).listPiece()
        }
        ForEach(days, id: \.key) { day, txs in
            let sum = total(txs)
            SmallTitle(title: dayLong(day).capitalizedFirst + (day.hasPrefix(String(model.today.prefix(4))) ? "" : " de \(day.prefix(4))"), total: sum == 0 ? "" : (sum > 0 ? "+" : "") + num(sum)).listPiece()
            ForEach(txs) { t in row(t, first: t.id == txs.first?.id, last: t.id == txs.last?.id) }
        }
        // O que ainda vem aparece só no próprio mês; pendentes de confirmação ficam sempre visíveis no mês atual.
        if overview && month >= model.now && (!upcoming.isEmpty || !pending.isEmpty) { scheduled(pending: pending, upcoming: upcoming) }
    }

    private var pendingToConfirm: [Recurring] {
        overview && month == model.now ? model.snapshot.pendingConfirmationsAll : []
    }
    private var upcomingItems: [Scheduled] {
        if month == model.now { return model.snapshot.upcomingThisMonth }
        if let c = scheduledCache, c.revision == model.snapshot.revision && c.month == month { return c.items }
        return Engine.scheduled(model.budget, in: month).filter { !($0.rec.ask && $0.date <= model.today) }
    }
    private func refreshScheduledCache() {
        guard let m = picked, m != model.now else { scheduledCache = nil; return }
        let rev = model.snapshot.revision
        if scheduledCache?.revision == rev && scheduledCache?.month == m { return }
        let items = Engine.scheduled(model.budget, in: m).filter { !($0.rec.ask && $0.date <= model.today) }
        scheduledCache = (revision: rev, month: m, items: items)
    }

    private var analysis: some View {
        Card {
            Button { analysing = true } label: {
                HStack(spacing: 12) {
                    Row(title: "Estatísticas", detail: "Resumo, \(model.potWord)s e próximos meses") { Seal(symbol: "chart.bar.fill", color: .brand) }
                    Chevron()
                }
                .cardRow()
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 14).listPiece()
    }

    /// Lista inteira, sem filtro nem busca.
    private var overview: Bool { model.logFilter == .all && query.isEmpty }

    /// O que entrou e o que saiu no mês escolhido. A água é o que ainda não saiu.
    private var summary: some View {
        let f = Engine.report(model.calc, [month]).flow.first, income = f?.income ?? 0, out = f?.out ?? 0
        return Band(level: income > 0 ? waterLevel(income - out, of: income) : nil) {
            HStack(alignment: .top, spacing: 16) {
                stat("Entrou", income, "arrow.down.left")
                stat("Saiu", out, "arrow.up.right")
            }
        }
        .listPiece()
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
        VStack(spacing: 4) {
            HStack(spacing: 6) { Image(systemName: symbol); Text(title) }.font(.subheadline)
            Text(reais(v)).font(.title2.weight(.bold)).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }

    /// O círculo de conferido só aparece ao olhar uma conta; nas outras telas, a marca fica no toque longo e no deslizar.
    private var checking: Bool { if case .account = model.logFilter { true } else { false } }

    private var title: String {
        switch model.logFilter {
        // Com o resumo na tela, o título diz de que mês ele é.
        case .all: query.isEmpty && !model.budget.tx.isEmpty ? monthLong(month).capitalizedFirst : "Movimentos"
        case .noPot: model.noPotName
        case .account(let id): model.accountName(id)
        }
    }

    private var rows: [Tx] {
        let q = Importer.plain(query)
        return model.snapshot.transactionsReversed.filter { t in
            switch model.logFilter {
            case .all: break
            case .noPot: if !t.lacksPot { return false }
            case .account(let id): if t.acc != id && t.to != id { return false }
            }
            if q.isEmpty { return true }
            return model.snapshot.searchText(for: t.id).contains(q)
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
    private func toggle(_ t: Tx) {
        model.change(action: "reconcile", label: t.clr ? "Desmarcado como conferido" : "Marcado como conferido") { $0.tx[t.id]?.clr.toggle() }
    }

    private func balance(_ id: String) -> some View {
        Card {
            LabeledContent("Saldo", value: reais(model.snapshot.accountBalance(id))).cardRow()
            LabeledContent("Conferido", value: reais(model.snapshot.clearedBalance(id))).cardRow()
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

    @ViewBuilder private func scheduled(pending: [Recurring], upcoming: [Scheduled]) -> some View {
        SmallTitle(title: month == model.now ? "Ainda em \(monthName(month))" : "Agendados").listPiece()
        Card {
            ForEach(pending) { r in
                let isIncome = r.tx.kind == .income
                let name = r.tx.desc.isEmpty ? (r.tx.cat.map(model.potName) ?? TxRow.title(r.tx.kind)) : r.tx.desc
                let question = isIncome ? "Já recebeu?" : "Já pagou?"
                VStack(alignment: .leading, spacing: 10) {
                    Button { sheet = .recurring(r.id) } label: {
                        TxRow(tx: r.tx, detail: "\(dayShort(r.next)), \(question)").cardRow()
                    }
                    .buttonStyle(.plain)
                    HStack(spacing: 8) {
                        Button("Sim") {
                            try? model.change(isIncome ? "Recebimento lançado" : "Pagamento lançado") {
                                try $0.confirmScheduled(r.id, today: model.today)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityLabel("Sim: \(name)")
                        if r.postponed != model.today {
                            Button("Ainda não") {
                                model.change("Pergunto de novo amanhã") { $0.postponeScheduled(r.id, today: model.today) }
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Ainda não: \(name)")
                        }
                        Button("Mudar data") { sheet = .reschedule(r.id) }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Mudar data: \(name)")
                    }
                    .font(.subheadline)
                    .padding(.horizontal, 16).padding(.bottom, 12)
                }
            }
            ForEach(upcoming) { s in
                Button { sheet = .recurring(s.rec.id) } label: {
                    TxRow(tx: s.rec.tx, detail: "\(dayShort(s.date)), " + repeats(s.rec.freq) + (s.rec.ask ? ", pergunta antes" : "")).cardRow()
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
        let wait = model.snapshot.transactions.filter { !$0.clr && $0.kind != .start && $0.kind != .adjust && ($0.acc == id || $0.to == id) && $0.date <= model.today }
        let cleared = model.snapshot.clearedBalance(id), seen = wait.filter { !off.contains($0.id) }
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
