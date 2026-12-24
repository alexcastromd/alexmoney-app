import AlexmoneyCore
import SwiftUI

struct MonthView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    @State private var path: [String] = []
    @State private var sheet: Sheet?
    @State private var filter = Filter.all
    @State private var quick: QuickEdit?

    enum Filter: String, CaseIterable { case all = "Todos", need = "Falta", has = "Sobra" }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if model.activeAccounts.isEmpty { firstAccounts } else { month }
                    }
                    .padding(.bottom, 24)
                }
                .onChange(of: quick?.key) { _, key in if let key { withAnimation { scroll.scrollTo(key, anchor: .center) } } }
            }
            .background(Color.page)
            .safeAreaInset(edge: .bottom, spacing: 0) { pad }
            .toolbarVisibility(quick == nil ? .automatic : .hidden, for: .tabBar)
            .navigationTitle(monthLong(model.month).capitalizedFirst)
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
            .navigationDestination(for: String.self) { InvoiceView(id: $0) }
            .toolbar {
                if model.month != model.now {
                    ToolbarItem(placement: .topBarLeading) { Button("Hoje") { withAnimation { model.month = model.now } } }
                }
                if !model.activeAccounts.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) { Button("Novo gasto", systemImage: "plus") { sheet = .say } }
                        .visibilityPriority(.high)
                }
                ToolbarOverflowMenu {
                    Button("Novo pote", systemImage: "plus.circle") { sheet = .editPot(nil) }
                    Button("Importar extrato", systemImage: "square.and.arrow.down") { sheet = .importFile }
                }
            }
        }
        .sheets($sheet)
        // Sair da tabela por qualquer caminho guarda o que foi digitado.
        .onChange(of: path) { finish() }
        .onChange(of: sheet) { finish() }
        .onChange(of: model.month) { finish() }
        .onChange(of: model.section) { finish() }
        #if DEBUG
        .onAppear {
            switch UserDefaults.standard.string(forKey: "tela") {
            case "fatura": path = ["c1"]
            case "editar": quick = QuickEdit(key: "mer", month: model.month, text: "100+50")
            default: break
            }
        }
        #endif
    }

    @ViewBuilder private var pad: some View {
        if let q = quick {
            AmountPad(edit: Binding { quick ?? q } set: { if quick != nil { quick = $0 } }, done: finish) { finish(); sheet = $0 }
                .transition(.move(edge: .bottom))
        }
    }
    private func finish() {
        guard let q = quick else { return }
        withAnimation(.snappy) { quick = nil }
        model.toastBottom = 72
        q.save(in: model)
    }
    private func edit(_ key: String) {
        if quick?.key == key { return finish() }
        quick?.save(in: model)
        withAnimation(.snappy) { quick = QuickEdit(key: key, month: model.month) }
    }

    @ViewBuilder private var firstAccounts: some View {
        Band(level: 0.3) { Text("Primeiro, suas contas").font(.title.weight(.bold)).padding(.vertical, 24) }
        Card {
            Button { sheet = .newAccount(.cash) } label: { Row(title: "Adicionar conta", detail: "Com o saldo de hoje") { Seal(symbol: "building.columns.fill", color: .potMint) }.cardRow() }
            Button { sheet = .newAccount(.card) } label: { Row(title: "Adicionar cartão", detail: "Com o que já está na fatura") { Seal(symbol: "creditcard.fill", color: .potIndigo) }.cardRow() }
        }
        .buttonStyle(.plain).padding(.top, 24)
        Text("Cadastre todas antes de distribuir o dinheiro.").font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, 36).padding(.top, 8)
    }

    @ViewBuilder private var month: some View {
        band
        if !model.activeCards.isEmpty {
            title("Faturas").padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 12)
            let single = model.activeCards.count == 1 || size.isAccessibilitySize
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: single ? 1 : 2), spacing: 12) {
                ForEach(model.activeCards) { c in
                    NavigationLink(value: c.id) { InvoiceCard(bill: bill(c)) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
        }
        let hole = model.month >= model.now ? Engine.shortfall(model.calc, model.month) : 0
        if hole > 0 {
            Label("Cubra os estouros: sem isso, faltam \(reais(hole)) em \(monthLong(Dates.add(model.month, 1)))", systemImage: "exclamationmark.triangle.fill")
                .fontWeight(.semibold).foregroundStyle(Color.miss).padding(.horizontal, 36).padding(.top, 20)
        }
        let loose = model.budget.tx.values.filter(\.lacksPot).count
        if loose != 0 {
            Card {
                Button { model.logFilter = .noPot; model.section = .log } label: {
                    Label(loose == 1 ? "1 lançamento sem pote" : "\(loose) lançamentos sem pote", systemImage: "exclamationmark.triangle.fill")
                        .fontWeight(.semibold).foregroundStyle(Color.miss).frame(maxWidth: .infinity, alignment: .leading).cardRow()
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 20)
        }
        overview.padding(.top, 24)
        potsHeader.padding(.horizontal, 20).padding(.top, 32)
        let groups = potGroups
        ForEach(groups, id: \.name) { group($0) }
        if groups.isEmpty { Text("Nenhum pote neste filtro.").foregroundStyle(Color.soft).padding(.horizontal, 20).padding(.top, 24) }
    }

    private func title(_ t: String) -> some View { Text(t).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader) }

    // ---------- faixa ----------
    private var band: some View {
        let free = model.free, cash = model.calc.months[model.month]?.cash ?? 0
        return Band(level: free > 0 && cash > 0 ? 0.14 + min(1, Double(free) / Double(cash)) * 0.39 : 0.08) {
            VStack(alignment: .leading, spacing: 20) {
                MonthStrip(selection: model.month, lists: model.activeCards.map(\.list)) { m in withAnimation { model.month = m } }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .bottom) { summary(free); Spacer(minLength: 12); distribute }
                    VStack(alignment: .leading, spacing: 12) { summary(free); distribute }
                }
            }
        }
    }
    private var distribute: some View { HeroButton(title: "Distribuir") { sheet = .distribute } }
    private func summary(_ free: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(free < 0 ? "Distribuído a mais" : "Livre para distribuir").font(.subheadline)
            Money(value: free)
        }
        .accessibilityElement(children: .combine)
    }

    // ---------- resumo ----------
    @ViewBuilder private var overview: some View {
        let s = model.summary
        Card {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: size.isAccessibilitySize ? 2 : 4), spacing: 12) {
                figure("Metas", s.goals)
                Button { withAnimation { filter = filter == .need ? .all : .need } } label: { figure("Falta", s.missing, color: s.missing > 0 ? .miss : .primary) }
                    .buttonStyle(.plain).accessibilityHint("Mostra só os potes em que falta dinheiro")
                figure("Distribuído", s.assigned)
                figure("Gasto", s.spent)
            }
            .padding(.horizontal, 8).padding(.vertical, 8)
        }
        if !s.ahead.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Text("Já distribuído em").font(.subheadline).foregroundStyle(Color.soft)
                    ForEach(s.ahead) { a in
                        Button { withAnimation { model.month = a.key } } label: {
                            Text("\(monthShort(a.key)): \(num(a.value))").font(.subheadline.weight(.semibold)).monospacedDigit()
                                .padding(.horizontal, 14).frame(minHeight: 44).background(Color.act.opacity(0.1), in: .capsule)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden).contentMargins(.horizontal, 20, for: .scrollContent).padding(.top, 12)
        }
    }
    private func figure(_ name: String, _ value: Int, color: Color = .primary) -> some View {
        VStack(spacing: 2) {
            Text(name).font(.caption).foregroundStyle(Color.soft)
            Text(num(value)).font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(color)
        }
        .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    // ---------- faturas ----------
    private func bill(_ c: CardStatus) -> InvoiceCard.Bill {
        let m = model.month, inv = c.list.first { $0.inv == m }, current = m == model.now
        let owe = current ? c.toPay : max(0, inv?.total ?? 0), set = model.envelope(cardKey(c.id)).avail
        let note: String
        if current { note = c.missing > 0 ? "Falta \(num(c.missing))" : c.bare > 0 ? "Falta \(num(c.bare)) da dívida" : "Coberta" }
        else if m > model.now { note = owe > 0 ? "Já comprometido" : "Nada ainda" }
        else if let open = inv?.open, open > 0 { note = "Em aberto: \(num(open))" }
        else { note = "Paga" }
        return .init(name: c.card.name, due: dayShort(current ? c.next.due : inv?.due ?? Engine.dueDate(c.card, m)), total: owe, note: note, level: owe > 0 ? Double(set) / Double(owe) : 1)
    }

    // ---------- potes ----------
    private var potsHeader: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            title("Potes").frame(maxWidth: .infinity, alignment: .leading)
            Picker("Mostrar", selection: $filter.animation()) { ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) } }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 220)
        }
    }

    private var potGroups: [(name: String, pots: [Pot])] {
        let all = model.budget.catList.filter { p in
            let env = model.envelope(p.id)
            if p.hidden && env.avail == 0 && env.spent == 0 { return false }
            switch filter {
            case .all: return true
            case .need: return env.avail < 0 || model.need(p).need > 0
            case .has: return env.avail > 0
            }
        }
        return model.budget.groupList.map { g in (name: g, pots: all.filter { $0.group == g }) }.filter { !$0.pots.isEmpty }
    }

    @ViewBuilder private func group(_ g: (name: String, pots: [Pot])) -> some View {
        Text(g.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.soft).accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 36).padding(.top, 24).padding(.bottom, 8)
        Card {
            ForEach(g.pots) { p in
                Button { edit(p.id) } label: { PotRow(pot: p) }
                    .buttonStyle(.plain).id(p.id)
                    .background(quick?.key == p.id ? Color.act.opacity(0.12) : .clear)
                    .accessibilityHint("Abre o teclado para distribuir")
                    .contextMenu { actions(p, g) }
            }
        }
    }

    @ViewBuilder private func actions(_ p: Pot, _ g: (name: String, pots: [Pot])) -> some View {
        Button("Abrir pote", systemImage: "drop") { sheet = .pot(p.id) }
        Button("Editar pote", systemImage: "pencil") { sheet = .editPot(p.id) }
        if filter == .all, let i = g.pots.firstIndex(where: { $0.id == p.id }) {
            if i > 0 { Button("Subir", systemImage: "arrow.up") { move(p, g.name, before: g.pots[i - 1].id) } }
            if i < g.pots.count - 1 { Button("Descer", systemImage: "arrow.down") { move(p, g.name, before: i + 2 < g.pots.count ? g.pots[i + 2].id : nil) } }
        }
    }
    private func move(_ p: Pot, _ group: String, before: String?) {
        withAnimation { model.change("Pote movido") { $0.moveCategories([p.id], to: group, before: before) } }
    }
}

/// Fatura do mês: a água é o que já foi separado para ela.
private struct InvoiceCard: View {
    struct Bill { var name: String, due: String, total: Int, note: String, level: Double }
    var bill: Bill
    var body: some View {
        let colors = CardColor.of(bill.name)
        VStack(alignment: .leading, spacing: 2) {
            HStack { Text(bill.name).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading); Text(bill.due).fixedSize() }.font(.subheadline)
            Text(reais(bill.total)).font(.title2.weight(.bold)).monospacedDigit().minimumScaleFactor(0.6).padding(.top, 14)
            Text(bill.note).font(.subheadline).minimumScaleFactor(0.8)
        }
        .lineLimit(1).foregroundStyle(.white).padding(16)
        .background { Water(level: bill.level, color: colors.0, wave: 3, length: 32, moving: false).background(colors.1) }
        .clipShape(.rect(cornerRadius: 22)).contentShape(.rect(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }
}

/// Uma linha por pote: nome, uma nota curta e só o que está disponível. O resto fica na janela do pote.
private struct PotRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    var pot: Pot

    var body: some View {
        let env = model.envelope(pot.id), full = max(pot.target?.v ?? 0, env.carry + env.assigned + env.inflow)
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        HStack(spacing: 14) {
            Jar(level: full > 0 ? Double(env.avail) / Double(full) : 0, color: model.color(pot.id), over: env.avail < 0)
            layout {
                VStack(alignment: .leading, spacing: 1) {
                    Text(pot.name).fontWeight(.medium)
                    Text(note(env)).font(.subheadline).foregroundStyle(Color.soft)
                }
                .lineLimit(size.isAccessibilitySize ? nil : 1).frame(maxWidth: .infinity, alignment: .leading)
                Text(num(env.avail)).fontWeight(.semibold).monospacedDigit().fixedSize()
                    .foregroundStyle(env.avail < 0 ? Color.miss : env.avail > 0 ? Color.good : Color.soft)
                    .accessibilityLabel("Disponível: \(reais(env.avail))")
            }
        }
        .cardRow(minHeight: 62)
        .accessibilityElement(children: .combine)
    }

    private func note(_ env: Envelope) -> String {
        if env.avail < 0 { return "Gastou mais que o pote" }
        let n = model.need(pot)
        if n.used > 0 && pot.target?.t == .by && pot.snooze != model.month { return (n.need > 0 ? "Falta \(num(n.need))" : "Meta cumprida") + ", já usou \(num(n.used))" }
        if n.need > 0 { return "Falta \(num(n.need))" + (n.due.map { ", para \(monthShort($0))" } ?? "") }
        if pot.target == nil { return env.avail > 0 ? "Sem meta" : "Vazio" }
        if pot.snooze == model.month { return "Meta adiada" }
        return env.avail == 0 && env.spent > 0 ? "Pago" : "Meta cumprida"
    }
}

extension View {
    /// Espaço e área de toque de uma linha dentro de `Card`.
    func cardRow(minHeight: Double = 52) -> some View {
        padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading).contentShape(.rect)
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
