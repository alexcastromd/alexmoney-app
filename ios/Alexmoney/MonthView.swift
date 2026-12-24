import AlexmoneyCore
import SwiftUI

struct MonthView: View {
    @Environment(AppModel.self) private var model
    @State private var path: [String] = []
    @State private var sheet: Sheet?
    @State private var filter = Filter.all
    @FocusState private var focus: String?

    enum Filter: String, CaseIterable { case all = "Todos", need = "Faltando", over = "No vermelho", has = "Com dinheiro" }

    /// Uma linha da tabela, já calculada.
    private struct Entry: Identifiable {
        var id: String, name: String, detail: String, alert: Bool
        var spent: Int, env: Envelope, need: Int, level: Double
        var isCard: Bool { cardId(id) != nil }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if model.activeAccounts.isEmpty { firstAccounts } else { table }
            }
            .listSectionSpacing(10)
            .contentMargins(.horizontal, 14, for: .scrollContent)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(monthLong(model.month).capitalizedFirst)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { InvoiceView(id: $0) }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if model.month != model.now { Button("Hoje", systemImage: "calendar") { withAnimation { model.month = model.now } } }
                    Menu("Filtrar", systemImage: filter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
                        Picker("Mostrar", selection: $filter.animation()) { ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) } }
                    }
                }
                .visibilityPriority(.high)
                ToolbarOverflowMenu {
                    Button("Novo pote", systemImage: "plus") { sheet = .editPot(nil) }
                    Button("Importar extrato", systemImage: "square.and.arrow.down") { sheet = .importFile }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Concluir") { focus = nil }
                }
            }
            // Ao tocar no valor, ele já vem selecionado: digitar troca, e "+50" soma ao que havia.
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { n in
                guard focus != nil, let f = n.object as? UITextField else { return }
                DispatchQueue.main.async { f.selectAll(nil) }
            }
        }
        .sheets($sheet)
        #if DEBUG
        .onAppear { if UserDefaults.standard.string(forKey: "tela") == "fatura" { path = ["c1"] } }
        #endif
    }

    @ViewBuilder private var firstAccounts: some View {
        Hero { Text("Primeiro, suas contas").font(.system(.title, design: .rounded, weight: .bold)).padding(.vertical, 18) }
        Section {
            Button { sheet = .newAccount(.cash) } label: { Row(title: "Adicionar conta", detail: "Com o saldo de hoje") { Seal(symbol: "building.columns.fill", color: .mint) } }
            Button { sheet = .newAccount(.card) } label: { Row(title: "Adicionar cartão", detail: "Com o que já está na fatura") { Seal(symbol: "creditcard.fill", color: .indigo) } }
        } footer: { Text("Cadastre todas antes de distribuir o dinheiro.") }
            .foregroundStyle(.primary)
    }

    // ---------- tabela ----------
    @ViewBuilder private var table: some View {
        let cards = model.activeCards.map(cardEntry), groups = potGroups, keys = order(cards, groups)
        Section { hero }
        let loose = model.envelope(noCategory).spent
        if loose != 0 {
            Button { model.logFilter = .noPot; model.section = .log } label: {
                Label("\(reais(loose)) em gastos sem pote", systemImage: "exclamationmark.triangle.fill").fontWeight(.semibold).foregroundStyle(Color.miss)
            }
        }
        if !shown(cards).isEmpty {
            Section { ForEach(shown(cards)) { row($0, keys) } } header: { header("Faturas", cards, titles: true) }
        }
        ForEach(groups, id: \.name) { g in
            let list = shown(g.entries)
            if !list.isEmpty {
                Section {
                    ForEach(list) { row($0, keys) }
                        .onMove(perform: filter == .all ? { from, to in
                            let before = to < list.count ? list[to].id : nil
                            model.change("Pote movido") { $0.moveCategories(from.map { list[$0].id }, to: g.name, before: before) }
                        } : nil)
                } header: { header(g.name, g.entries, titles: cards.isEmpty && g.name == groups.first?.name) }
            }
        }
        if shown(cards).isEmpty && groups.allSatisfy({ shown($0.entries).isEmpty }) {
            Text("Nenhum pote neste filtro").foregroundStyle(.secondary).listRowBackground(Color.clear)
        }
    }

    private var hero: some View {
        let free = model.free, cash = model.calc.months[model.month]?.cash ?? 0
        let due = model.activeCards.reduce(0) { a, c in a + max(0, c.list.first { $0.inv == model.month }?.total ?? 0) }
        return Hero(level: free > 0 && cash > 0 ? 0.14 + min(1, Double(free) / Double(cash)) * 0.46 : 0.08) {
            VStack(alignment: .leading, spacing: 14) {
                MonthStrip(selection: model.month, lists: model.activeCards.map(\.list)) { m in withAnimation { model.month = m } }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .bottom) { summary(free, due); Spacer(minLength: 12); HeroButton(title: "Distribuir") { sheet = .distribute } }
                    VStack(alignment: .leading) { summary(free, due); HeroButton(title: "Distribuir") { sheet = .distribute } }
                }
            }
        }
    }
    private func summary(_ free: Int, _ due: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(free < 0 ? "Distribuído a mais" : "Livre para distribuir").font(.subheadline)
            Money(value: free)
            Text(due > 0 ? "Faturas do mês: \(reais(due))" : "Nenhuma fatura neste mês").font(.footnote)
        }
        .accessibilityElement(children: .combine)
    }

    private func header(_ name: String, _ entries: [Entry], titles: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if titles { ColumnTitles() }
            HStack(spacing: 6) {
                Text(name).font(.headline).foregroundStyle(.primary).frame(maxWidth: .infinity, alignment: .leading)
                Text(num(entries.reduce(0) { $0 + $1.env.avail })).font(.footnote).monospacedDigit().accessibilityLabel("Disponível no grupo: \(reais(entries.reduce(0) { $0 + $1.env.avail }))")
            }
        }
        .textCase(nil)
    }

    private func row(_ e: Entry, _ keys: [String]) -> some View {
        PotRow(name: e.name, detail: e.detail, alert: e.alert, key: e.id, assigned: e.env.assigned, spent: e.spent, env: e.env, focus: $focus) {
            if let c = cardId(e.id) { path.append(c) } else { sheet = .pot(e.id) }
        } pot: { sheet = .pot(e.id) } commit: { text in
            guard let v = Engine.mathAmount(text, current: e.env.assigned) else { model.toast = .init(text: "Não entendi esse valor"); return e.env.assigned }
            if v != e.env.assigned { model.change("\(e.name): \(reais(v))") { $0.assign(model.month, e.id, v) } }
            return v
        } next: {
            let i = keys.firstIndex(of: e.id).map { $0 + 1 } ?? keys.count
            focus = i < keys.count ? keys[i] : nil
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 10))
        .listRowBackground(LevelBackground(level: e.level, color: model.color(e.id)))
    }

    // ---------- contas da tabela ----------
    private func shown(_ l: [Entry]) -> [Entry] {
        l.filter { e in
            switch filter {
            case .all: true
            case .need: e.need > 0
            case .over: e.env.avail < 0
            case .has: e.env.avail > 0
            }
        }
    }
    private func order(_ cards: [Entry], _ groups: [(name: String, entries: [Entry])]) -> [String] { (shown(cards) + groups.flatMap { shown($0.entries) }).map(\.id) }

    private func cardEntry(_ c: CardStatus) -> Entry {
        let m = model.month, env = model.envelope(cardKey(c.id)), inv = c.list.first { $0.inv == m }, current = m == model.now
        let owe = current ? c.toPay : max(0, inv?.total ?? 0)
        let detail = current ? "Vence \(dayShort(c.next.due)), " + (c.missing > 0 ? "falta \(num(c.missing))" : "coberta")
            : m > model.now ? (owe > 0 ? "Já comprometido" : "Nada ainda") : (inv?.open ?? 0) > 0 ? "Ficou \(num(inv!.open)) em aberto" : "Paga"
        return Entry(id: cardKey(c.id), name: c.card.name, detail: detail, alert: current && c.missing > 0, spent: owe, env: env, need: current ? c.missing : 0, level: owe > 0 ? Double(env.avail) / Double(owe) : 0)
    }

    private var potGroups: [(name: String, entries: [Entry])] {
        let all = model.budget.catList.filter { p in !p.hidden || model.envelope(p.id).avail != 0 || model.envelope(p.id).spent != 0 }
        return model.budget.groupList.map { g in (g, all.filter { $0.group == g }.map(potEntry)) }
    }
    private func potEntry(_ p: Pot) -> Entry {
        let env = model.envelope(p.id), n = model.need(p), full = max(p.target?.v ?? 0, env.carry + env.assigned + env.inflow)
        var detail = "", alert = false
        if env.avail < 0 { detail = env.overCash > 0 ? "Sai do mês que vem" : "Sem cobertura na fatura"; alert = true }
        else if n.need > 0 { detail = "Falta \(num(n.need))" + (n.due.map { ", para \(monthShort($0))" } ?? ""); alert = true }
        else if p.target != nil { detail = p.snooze == model.month ? "Meta adiada" : "Meta cumprida" }
        return Entry(id: p.id, name: p.name, detail: detail, alert: alert, spent: env.spent, env: env, need: n.need, level: full > 0 ? Double(env.avail) / Double(full) : 0)
    }
}

private enum Columns { static let width = 68.0 }

private struct ColumnTitles: View {
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        if !size.isAccessibilitySize {
            HStack(spacing: 6) {
                Spacer()
                ForEach(["Distribuído", "Gasto", "Disponível"], id: \.self) { Text($0).frame(width: Columns.width, alignment: .trailing) }
            }
            .font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8).accessibilityHidden(true)
        }
    }
}

/// O fundo da linha é o nível do pote.
private struct LevelBackground: View {
    var level: Double
    var color: Color
    var body: some View {
        GeometryReader { g in
            let w = g.size.width * min(1, max(0, level))
            Rectangle().fill(color.opacity(0.17)).frame(width: w).overlay(alignment: .trailing) { Rectangle().fill(color.opacity(0.55)).frame(width: w > 0 ? 2 : 0) }
        }
        .background(Color(.secondarySystemGroupedBackground))
        .animation(.smooth(duration: 0.6), value: level)
    }
}

private struct PotRow: View {
    var name: String, detail: String, alert: Bool, key: String
    var assigned: Int, spent: Int, env: Envelope
    var focus: FocusState<String?>.Binding
    var open: () -> Void
    var pot: () -> Void
    /// Grava o que foi digitado e devolve o valor que ficou.
    var commit: (String) -> Int
    var next: () -> Void
    @Environment(\.dynamicTypeSize) private var size
    @State private var text = ""

    var body: some View {
        Group {
            if size.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    title
                    LabeledContent("Distribuído") { field }
                    LabeledContent("Gasto") { Text(num(spent)) }
                    LabeledContent("Disponível") { available }
                }
            } else {
                HStack(spacing: 6) {
                    title
                    field.frame(width: Columns.width)
                    Text(num(spent)).frame(width: Columns.width, alignment: .trailing).accessibilityLabel("Gasto: \(reais(spent))")
                    available.frame(width: Columns.width, alignment: .trailing)
                }
                .font(.subheadline)
            }
        }
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        .onAppear { show(assigned) }
        .onChange(of: assigned) { if focus.wrappedValue != key { show(assigned) } }
        .onChange(of: focus.wrappedValue) { old, new in
            if old == key && new != key { show(commit(text)) }
        }
    }

    private func show(_ v: Int) { text = v == 0 ? "" : num(v) }

    private var title: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).fontWeight(.semibold).lineLimit(2)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(alert ? AnyShapeStyle(Color.miss) : AnyShapeStyle(.secondary)).lineLimit(2) }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
    private var field: some View {
        TextField("0", text: $text)
            .multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation).submitLabel(.next).autocorrectionDisabled()
            .focused(focus, equals: key).onSubmit(next)
            .frame(minHeight: 44)
            .overlay(alignment: .bottom) { Rectangle().fill(focus.wrappedValue == key ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary)).frame(height: focus.wrappedValue == key ? 2 : 1).padding(.bottom, 8) }
            .accessibilityLabel("Distribuído em \(name)")
    }
    private var available: some View {
        Button(action: pot) {
            HStack(spacing: 2) {
                if env.avail < 0 { Image(systemName: "exclamationmark").font(.caption2.weight(.black)).accessibilityHidden(true) }
                Text(num(env.avail)).fontWeight(env.avail == 0 ? .regular : .bold)
            }
            .foregroundStyle(env.avail > 0 ? AnyShapeStyle(Color.good) : env.avail < 0 ? AnyShapeStyle(Color.miss) : AnyShapeStyle(.secondary))
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Disponível: \(reais(env.avail))")
    }
}

/// Linha dos meses: o peso das faturas de cada mês, e também a navegação.
struct MonthStrip: View {
    @Environment(AppModel.self) private var model
    var selection: String
    var lists: [[Invoice]]
    var pick: (String) -> Void

    var body: some View {
        let sums = lists.joined().reduce(into: [String: Int]()) { $0[$1.inv, default: 0] += max(0, $1.total) }
        let from = min(Dates.add(model.now, -3), selection), to = max(Dates.add(model.now, 11), selection)
        let months = (0...max(0, Dates.diff(from, to))).map { Dates.add(from, $0) }, top = max(1, months.compactMap { sums[$0] }.max() ?? 1)
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(months, id: \.self) { m in
                        let v = sums[m] ?? 0, on = m == selection
                        Button { pick(m) } label: {
                            VStack(spacing: 5) {
                                RoundedRectangle(cornerRadius: 5).fill(.white.opacity(on ? 1 : m < model.now ? 0.25 : 0.45))
                                    .frame(width: 14, height: v == 0 ? 0 : max(3, 30 * Double(v) / Double(top))).frame(height: 30, alignment: .bottom)
                                Text(monthAbbr(m) + (m.hasSuffix("-01") ? " \(m.dropFirst(2).prefix(2))" : "")).font(.footnote.weight(on ? .bold : .medium)).fixedSize()
                            }
                            .frame(minWidth: 46).padding(.vertical, 7)
                            .background { if on { RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.18)) } else if m == model.now { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.4)) } }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain).id(m)
                        .accessibilityLabel("\(monthLong(m)), faturas de \(reais(v))")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -8)
            .onAppear { scroll.scrollTo(selection, anchor: .center) }
            .onChange(of: selection) { _, m in withAnimation { scroll.scrollTo(m, anchor: .center) } }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}
