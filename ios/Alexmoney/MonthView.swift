import AlexmoneyCore
import SwiftUI

/// O Plano: distribuir o dinheiro do mês, digitando direto na linha de cada pote.
struct MonthView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var path: [String] = []
    @State private var sheet: Sheet?
    @State private var draft: Draft?                     // o valor que está sendo digitado
    @FocusState private var focus: String?

    enum Filter: String, CaseIterable { case all = "Todos", need = "Falta", has = "Sobra" }
    /// Só é gravado quando a digitação termina, e no mês em que começou.
    private struct Draft: Equatable { var key: String; var month: String; var value: Int }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                if model.activeAccounts.isEmpty {
                    ScrollView { VStack(alignment: .leading, spacing: 0) { FirstAccounts(sheet: $sheet) }.padding(.bottom, 24) }
                } else {
                    band
                    ScrollView { VStack(alignment: .leading, spacing: 0) { plan }.padding(.bottom, 24) }
                        .scrollDismissesKeyboard(.interactively)
                }
            }
            .background(Color.page)
            .safeAreaInset(edge: .bottom) { keys }
            .navigationTitle("Plano")
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
            .toolbar {
                if !model.activeAccounts.isEmpty {
                    ToolbarItem(placement: .principal) {                 // os meses ficam no lugar do título
                        MonthStrip(selection: model.month, lists: model.activeCards.map(\.list), bars: false) { m in focus = nil; commit(all: true); withAnimation { model.month = m } }
                            .frame(maxWidth: .infinity).foregroundStyle(.white)
                    }
                }
                #if FOTOS26
                ToolbarItem(placement: .topBarTrailing) { Menu("Mais ações", systemImage: "ellipsis") { more } }
                #else
                ToolbarOverflowMenu { more }
                #endif
            }
            .navigationDestination(for: String.self) { InvoiceView(id: $0) }
        }
        .sheets($sheet)
        .onChange(of: focus) { commit() }
        .onChange(of: phase) { _, new in if new != .active { focus = nil; commit(all: true) } }
        .onDisappear { focus = nil; commit(all: true) }
        #if DEBUG
        .onChange(of: PhotoTour.shared.screen, initial: true) { _, name in if PhotoTour.on { path = name == "fatura" ? ["c1"] : [] } }
        #endif
    }

    /// `all` grava mesmo o campo que ainda tem o teclado: antes de abrir outra coisa ou de distribuir.
    private func commit(all: Bool = false) {
        guard let d = draft, all || d.key != focus else { return }
        draft = nil
        if d.value != model.calc.envelope(d.month, d.key).assigned {
            model.change("\(model.potName(d.key)): \(reais(d.value))") { $0.assign(d.month, d.key, d.value) }
        }
    }

    // ---------- faixa ----------
    private var band: some View {
        let free = model.free, past = model.month < model.now
        let given = (model.budget.assigned[model.month] ?? [:]).values.reduce(0, +)
        let lack = past ? 0 : Engine.lacking(model.budget, model.calc, model.month, today: model.today)
        return Band {
            HStack(spacing: 10) {
                number(free < 0 ? "A mais" : "Livre", free)
                number("Distribuído", given)
                if !past { number("Falta", lack) }
            }
            .padding(.horizontal, 4)
        }
    }
    private func number(_ title: String, _ v: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.footnote)
            Text(num(v)).font(.headline).monospacedDigit().contentTransition(.numericText(value: Double(v)))
        }
        .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    @ViewBuilder private var more: some View {
        @Bindable var model = model
        Picker("Mostrar", selection: $model.planFilter) { ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) } }
        Button("Novo pote", systemImage: "plus.circle") { sheet = .editPot(nil) }
        Button("Importar fatura ou extrato", systemImage: "square.and.arrow.down") { sheet = .importFile }
        Button("Configurações", systemImage: "gearshape") { model.showingSettings = true }
    }

    // ---------- conteúdo ----------
    @ViewBuilder private var plan: some View {
        actions
        if model.planFilter != .all {
            Button("Mostrando: \(model.planFilter.rawValue). Ver todos") { model.planFilter = .all }.font(.footnote).frame(minHeight: 44).padding(.horizontal, inner)
        }
        let groups = potGroups
        ForEach(groups, id: \.name) { group($0) }
        if groups.isEmpty { Text("Nenhum pote neste filtro.").foregroundStyle(Color.soft).padding(.horizontal, side).padding(.top, 20) }
        if !model.activeCards.isEmpty {
            SmallTitle(title: "Faturas")
            VStack(spacing: 10) {
                ForEach(model.activeCards) { c in
                    NavigationLink(value: c.id) { InvoiceCard(bill: bill(c)) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, side)
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if model.free < 0 {
                Button { sheet = .fix } label: { Text("Corrigir").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent)
            } else {
                Button(action: complete) { Text("Completar o que falta").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent)
                Button("Outras formas") { sheet = .distribute }.buttonStyle(.glass)
            }
        }
        .controlSize(.large).padding(.horizontal, side).padding(.top, 12)
    }
    private func complete() {
        focus = nil; commit(all: true)
        let changes = Engine.autoAssign(model.budget, model.month, today: model.today)
        if changes.isEmpty { model.toast = .init(text: model.free > 0 ? "Nada faltando" : "Não há dinheiro livre") }
        else { model.change("Dinheiro distribuído") { $0.add(changes, in: model.month) } }
    }

    // ---------- faturas ----------
    private func bill(_ c: CardStatus) -> InvoiceCard.Bill {
        let m = model.month, inv = c.list.first { $0.inv == m }, current = m == model.now
        let owe = current ? c.toPay : max(0, inv?.total ?? 0), set = model.envelope(cardKey(c.id)).avail
        let note: String
        let late = current && c.rolled > 0 ? c.lateSince : nil
        if late != nil {
            let tag = c.revolving > 0 && c.unpaid == 0 ? "Rotativo" : "Atrasada"
            note = c.missing > 0 ? "\(tag), falta \(num(c.missing))" : "\(tag): \(num(c.rolled))"
        }
        else if current { note = c.missing > 0 ? "Falta \(num(c.missing))" : c.uncovered > 0 ? "Próximas: falta \(num(c.uncovered))" : "Coberta" }
        else if m > model.now { note = owe > 0 ? "Já comprometido" : "Nada ainda" }
        else if let open = inv?.open, open > 0 { note = "Em aberto: \(num(open))" }
        else { note = "Paga" }
        let due = dayShort(late ?? (current ? c.next.due : inv?.due ?? Engine.dueDate(c.card, m)))
        // Fora do mês atual a água é só o que está pago ou separado para aquela fatura.
        let covered = current ? set : c.covered(m, reserve: set)
        return .init(name: c.card.name, due: late == nil ? due : "venceu \(due)", spoken: late == nil ? "Vence \(due)" : "Venceu \(due)", late: late != nil, total: owe, note: note, level: owe > 0 ? Double(covered) / Double(owe) : 1)
    }

    // ---------- potes ----------
    private var potGroups: [(name: String, pots: [Pot])] {
        let all = model.budget.catList.filter { p in
            let env = model.envelope(p.id)
            if p.hidden && env.avail == 0 && env.spent == 0 { return false }
            if p.id == focus { return true }                 // não some da lista enquanto se digita nele
            switch model.planFilter {
            case .all: return true
            case .need: return env.avail < 0 || model.need(p).need > 0
            case .has: return env.avail > 0
            }
        }
        return model.budget.groupList.map { g in (name: g, pots: all.filter { $0.group == g }) }.filter { !$0.pots.isEmpty }
    }

    @ViewBuilder private func group(_ g: (name: String, pots: [Pot])) -> some View {
        HStack(spacing: 10) {
            Text(g.name).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
            Text("Distribuído").frame(width: PlanRow.field, alignment: .trailing)
            Text("Disponível").frame(width: PlanRow.value, alignment: .trailing)
        }
        .font(.caption.weight(.semibold)).foregroundStyle(Color.soft).padding(.horizontal, inner - 2).padding(.top, 16).padding(.bottom, 6)
        Card {
            ForEach(g.pots) { p in
                PlanRow(pot: p, assigned: Binding { draft?.key == p.id ? draft!.value : model.envelope(p.id).assigned }
                                          set: { draft = Draft(key: p.id, month: model.month, value: $0) },
                        focus: $focus) { focus = nil; commit(all: true); sheet = .pot(p.id) }
                    .contextMenu { actions(p, g) }
            }
        }
    }

    @ViewBuilder private func actions(_ p: Pot, _ g: (name: String, pots: [Pot])) -> some View {
        if model.envelope(p.id).avail < 0 { Button("Cobrir", systemImage: "drop.fill") { sheet = .cover(p.id) } }
        Button(p.pinned ? "Tirar do Início" : "Fixar no Início", systemImage: p.pinned ? "pin.slash" : "pin") { model.pin(p.id, !p.pinned) }
        Button("Editar pote", systemImage: "pencil") { sheet = .editPot(p.id) }
        if model.planFilter == .all, let i = g.pots.firstIndex(where: { $0.id == p.id }) {
            if i > 0 { Button("Subir", systemImage: "arrow.up") { move(p, g.name, before: g.pots[i - 1].id) } }
            if i < g.pots.count - 1 { Button("Descer", systemImage: "arrow.down") { move(p, g.name, before: i + 2 < g.pots.count ? g.pots[i + 2].id : nil) } }
        }
    }
    private func move(_ p: Pot, _ group: String, before: String?) {
        withAnimation { model.change("Pote movido") { $0.moveCategories([p.id], to: group, before: before) } }
    }

    // ---------- atalhos sobre o teclado ----------
    @ViewBuilder private var keys: some View {
        if let key = focus, let p = model.budget.cats[key] {
            let saved = model.envelope(key).assigned, lack = model.need(p).need
            let last = model.calc.envelope(Dates.add(model.month, -1), key).assigned
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if lack > 0 { chip("Falta \(num(lack))", key, saved + lack) }
                    if last != 0 { chip("Mês passado \(num(last))", key, last) }
                    chip("Zerar", key, 0)
                    Button("Pronto") { focus = nil }.buttonStyle(.glassProminent)
                }
                .padding(.horizontal, side).padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
        }
    }
    private func chip(_ title: String, _ key: String, _ v: Int) -> some View {
        Button(title) { draft = Draft(key: key, month: model.month, value: v) }.buttonStyle(.glass)
    }
}

/// Fatura do mês: a água é o que já foi separado para ela.
private struct InvoiceCard: View {
    struct Bill { var name: String, due: String, spoken: String, late: Bool, total: Int, note: String, level: Double }
    var bill: Bill
    var body: some View {
        let colors = CardColor.of(bill.name)
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) { Text(bill.name).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading); Text(num(bill.total)).fontWeight(.bold).monospacedDigit().layoutPriority(1).accessibilityLabel(reais(bill.total)) }.minimumScaleFactor(0.8)
            HStack(spacing: 8) { if bill.late { Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true) }; Text(bill.note).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading); Text(bill.due).fixedSize().accessibilityLabel(bill.spoken) }.font(.footnote.weight(.medium))
        }
        .lineLimit(1).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 12)
        .background { Water(level: bill.level, color: colors.0, wave: 3, length: 32, moving: false).background(colors.1) }
        .clipShape(.rect(cornerRadius: 18)).contentShape(.rect(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

/// Uma linha por pote: nome e nota, o campo do que foi distribuído e o que está disponível. Tocar no nome abre o pote.
private struct PlanRow: View {
    static let field = 92.0, value = 76.0
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    var pot: Pot
    @Binding var assigned: Int
    var focus: FocusState<String?>.Binding
    var open: () -> Void

    var body: some View {
        let env = model.envelope(pot.id), typing = focus.wrappedValue == pot.id
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Button(action: open) {
                HStack(spacing: 10) {
                    Jar(level: potLevel(pot, env), color: model.color(pot.id), over: env.avail < 0, symbol: model.symbol(pot.id), width: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(pot.name).fontWeight(.medium)
                        Text(note(env)).font(.footnote).foregroundStyle(Color.soft)
                    }
                    .lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            MoneyInput(title: "Distribuído em \(pot.name)", value: $assigned, focus: FieldFocus(state: focus, id: pot.id))
                .multilineTextAlignment(.trailing).font(.subheadline).padding(.horizontal, 8).frame(width: Self.field, height: 44)
                .background(Color.soft.opacity(0.12), in: .rect(cornerRadius: 10))
                .overlay { if typing { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.brand, lineWidth: 2) } }
                .contentShape(.rect).onTapGesture { focus.wrappedValue = pot.id }
            Text(num(env.avail)).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: Self.value, alignment: .trailing)
                .foregroundStyle(env.avail < 0 ? Color.miss : env.avail > 0 ? Color.good : Color.soft)
                .accessibilityLabel("Disponível: \(reais(env.avail))")
        }
        .padding(.horizontal, 14).padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
    }

    private func note(_ env: Envelope) -> String {
        let had = env.carry + env.assigned + env.inflow, use = "Gastou \(num(env.spent)) de \(num(had))"
        if env.avail < 0 { return had > 0 ? use : "Gastou mais que o pote" }
        let n = model.need(pot)
        if n.used > 0 { return (n.need > 0 ? "Falta \(num(n.need))" : "Meta cumprida") + ", já usou \(num(n.used))" }
        if n.need > 0 { return "Falta \(num(n.need))" + (n.due.map { ", para \(monthShort($0))" } ?? "") }
        if env.spent > 0 { return env.avail > 0 ? use : "Pago" }
        if pot.target == nil { return env.avail > 0 ? "Sem meta" : "Vazio" }
        if pot.snooze == model.month { return "Meta adiada" }
        if let cap = pot.target?.cap, env.avail < cap { return "Juntou \(num(env.avail)) de \(num(cap))" }
        return "Meta cumprida"
    }
}

extension View {
    /// Espaço e área de toque de uma linha dentro de `Card`.
    func cardRow(minHeight: Double = 52) -> some View {
        padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading).contentShape(.rect)
    }
}

/// Linha dos meses: o peso das faturas (ou dos gastos) de cada mês, e também a navegação.
struct MonthStrip: View {
    @Environment(AppModel.self) private var model
    var selection: String
    var lists: [[Invoice]]
    /// Sem faturas: os gastos de cada mês, para a tela de Movimentos.
    var spent: [String: Int]? = nil
    /// Mês mais antigo que a linha alcança, quando há histórico antes dos três de sempre.
    var first: String? = nil
    /// No Plano a linha é baixa, sem as barrinhas.
    var bars = true
    var pick: (String) -> Void

    var body: some View {
        let sums = spent ?? lists.joined().reduce(into: [String: Int]()) { $0[$1.inv, default: 0] += max(0, $1.total) }
        let from = min(Dates.add(model.now, -3), selection, first ?? selection), to = max(Dates.add(model.now, 11), selection)
        let months = (0...max(0, Dates.diff(from, to))).map { Dates.add(from, $0) }, top = max(1, months.compactMap { sums[$0] }.max() ?? 1)
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(months, id: \.self) { m in
                        let v = sums[m] ?? 0, on = m == selection
                        Button { pick(m) } label: {
                            VStack(spacing: 4) {
                                if bars {
                                    RoundedRectangle(cornerRadius: 5).fill(.white.opacity(on ? 1 : m < model.now ? 0.25 : 0.45))
                                        .frame(width: 14, height: v == 0 ? 0 : max(3, 18 * Double(v) / Double(top))).frame(height: 18, alignment: .bottom)
                                }
                                Text(monthAbbr(m) + (m.hasSuffix("-01") ? " \(m.dropFirst(2).prefix(2))" : "")).font(.footnote.weight(on ? .bold : .medium)).fixedSize()
                            }
                            .frame(minWidth: 46, minHeight: bars ? nil : 34).padding(.vertical, 5)
                            .background { if on { RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.18)) } else if m == model.now { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.4)) } }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain).id(m)
                        .accessibilityLabel("\(monthLong(m)), \(spent == nil ? "faturas" : "gastos") de \(reais(v))")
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
