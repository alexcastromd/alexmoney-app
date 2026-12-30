// [Modo Potes] Tela principal do orçamento com dinheiro real (`Budget.assigned`).
// Espelho equivalente a `EnvelopesView.swift` no Modo Envelopes.
import AlexmoneyCore
import SwiftUI

/// O Plano: quanto há em cada pote. Distribuir abre uma folha por cima (`AssignSheet`).
struct MonthView: View {
    @Environment(AppModel.self) private var model
    @State private var path: [String] = []
    @State private var sheet: Sheet?
    @State private var closed = Set<String>()            // grupos recolhidos
    @State private var explain = false

    enum Filter: String, CaseIterable { case all = "Todos", need = "Falta", has = "Sobra" }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                if model.activeAccounts.isEmpty {
                    ScrollView { VStack(alignment: .leading, spacing: 0) { FirstAccounts(sheet: $sheet) }.padding(.bottom, 24) }
                } else {
                    band
                    ScrollView { VStack(alignment: .leading, spacing: 0) { plan }.padding(.bottom, 24) }
                }
            }
            .background(Color.page)
            .navigationTitle("Plano")
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
            .toolbar { if !model.activeAccounts.isEmpty { bar } }
            .navigationDestination(for: String.self) { InvoiceView(id: $0) }
        }
        .sheets($sheet)
        .redAccounts($explain)
        #if DEBUG
        .onChange(of: PhotoTour.shared.screen, initial: true) { _, name in if PhotoTour.on { path = name == "fatura" ? ["c1"] : [] } }
        #endif
    }

    // ---------- barra do topo ----------
    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            Button("Distribuir", systemImage: "pencil") { model.planEditing = true }
            filterMenu
        }
        ToolbarItem(placement: .principal) {
            MonthButton(month: model.month) { m in withAnimation { model.month = m } }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu("Mais ações", systemImage: "ellipsis") {
                Button("Novo pote", systemImage: "plus.circle") { sheet = .editPot(nil) }
                Button("Organizar potes", systemImage: "arrow.up.arrow.down") { sheet = .organizePots }
            }
        }
    }
    private var filterMenu: some View {
        @Bindable var model = model
        return Menu("Filtrar", systemImage: model.planFilter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
            Picker("Mostrar", selection: $model.planFilter) { ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) } }
        }
    }

    // ---------- faixa ----------
    /// Um valor só, numa pílula de vidro do tamanho dele.
    private var band: some View {
        let free = model.free
        return Band(level: free > 0 ? 0.35 : nil) {
            Button(action: tapPill) {
                HStack(spacing: 16) {
                    Money(value: free)
                    Image(systemName: free < 0 ? "exclamationmark.triangle" : "chevron.right")
                        .font(.body.weight(.semibold)).foregroundStyle(Color.band)
                        .frame(width: 40, height: 40).background(.white, in: .circle)
                }
                .padding(.leading, 22).padding(.trailing, 8).padding(.vertical, 8).contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(.clear.interactive(), in: .capsule)
            .overlay { Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1).allowsHitTesting(false) }
            .frame(maxWidth: .infinity)
            .accessibilityLabel("\(free < 0 ? "Falta nas contas ou a mais nos potes" : "Para distribuir"): \(reais(free))")
            .accessibilityHint(free < 0 ? "Ver o que fazer" : "Distribuir")
        }
    }
    private func tapPill() {
        if model.free >= 0 { model.planEditing = true }
        else if model.canFix { sheet = .fix }
        else { explain = true }
    }

    // ---------- conteúdo ----------
    @ViewBuilder private var plan: some View {
        CashOverspendBanner()
        if model.planFilter != .all {
            Button("Mostrando: \(model.planFilter.rawValue). Ver todos") { model.planFilter = .all }.font(.footnote).frame(minHeight: 44).padding(.horizontal, inner)
        }
        let bills = model.activeCards.compactMap { c in bill(c).map { (card: c, bill: $0) } }
        if !bills.isEmpty {
            SmallTitle(title: "Faturas")
            VStack(spacing: 10) {
                ForEach(bills, id: \.card.id) { b in
                    NavigationLink(value: b.card.id) { InvoiceCard(bill: b.bill) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, side)
        }
        let groups = potGroups, owed = onCard
        ForEach(groups, id: \.name) { group($0) }
        if !owed.isEmpty { cardOnly(owed) }
        if groups.isEmpty && owed.isEmpty { Text("Nenhum pote neste filtro.").foregroundStyle(Color.soft).padding(.horizontal, side).padding(.top, 20) }
    }

    /// Gastou no cartão sem dinheiro no pote: não falta na conta, e o valor já está na fatura.
    private func isOnCard(_ p: Pot) -> Bool {
        let env = model.envelope(p.id)
        return env.overCard > 0 && env.overCash == 0
    }
    private var onCard: [Pot] { model.planFilter == .has ? [] : model.budget.catList.filter(isOnCard) }
    @ViewBuilder private func cardOnly(_ pots: [Pot]) -> some View {
        SmallTitle(title: "Sem dinheiro no pote", total: "Vai para a fatura")
        Card {
            ForEach(pots) { p in
                PlanRow(pot: p) { sheet = .pot(p.id) }
                    .contextMenu { actions(p, (name: p.group, pots: [])) }
            }
        }
        Text("“De” é a meta do pote, não dinheiro separado.").font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner).padding(.top, 8)
    }

    // ---------- faturas ----------
    /// A fatura só aparece aqui quando ainda falta separar dinheiro para ela.
    private func bill(_ c: CardStatus) -> InvoiceCard.Bill? {
        let m = model.month, inv = c.list.first { $0.inv == m }, current = m == model.now
        if m < model.now { return nil }
        let owe = current ? c.toPay : max(0, inv?.total ?? 0), set = model.envelope(cardKey(c.id)).avail
        let late = current && c.rolled > 0 ? c.lateSince : nil
        // Fora do mês atual a água é só o que está separado para aquela fatura.
        let covered = current ? set : c.covered(m, reserve: set)
        let missing = current ? c.missing : max(0, owe - covered)
        if late == nil && missing == 0 { return nil }
        let note: String
        if late != nil {
            let tag = c.revolving > 0 && c.unpaid == 0 ? "Rotativo" : "Atrasada"
            note = c.missing > 0 ? "\(tag), falta \(num(c.missing))" : "\(tag): \(num(c.rolled))"
        }
        else { note = "Falta \(num(missing))" }
        let due = dayShort(late ?? (current ? c.next.due : inv?.due ?? Engine.dueDate(c.card, m)))
        return .init(name: c.card.name, due: late == nil ? due : "venceu \(due)", spoken: late == nil ? "Vence \(due)" : "Venceu \(due)", late: late != nil, total: owe, note: note, level: owe > 0 ? Double(covered) / Double(owe) : 1)
    }

    // ---------- potes ----------
    private var potGroups: [(name: String, pots: [Pot])] {
        let all = model.budget.catList.filter { p in
            let env = model.envelope(p.id)
            if p.hidden && env.avail == 0 && env.spent == 0 { return false }
            if isOnCard(p) { return false }          // tem seção própria
            switch model.planFilter {
            case .all: return true
            case .need: return env.avail < 0 || model.need(p).need > 0
            case .has: return env.avail > 0
            }
        }
        return model.budget.groupList.map { g in (name: g, pots: all.filter { $0.group == g }) }.filter { !$0.pots.isEmpty }
    }

    @ViewBuilder private func group(_ g: (name: String, pots: [Pot])) -> some View {
        let open = !closed.contains(g.name)
        GroupToggle(name: g.name, total: num(g.pots.reduce(0) { $0 + model.envelope($1.id).avail }), open: open) { closed.formSymmetricDifference([g.name]) }
        if open {
            Card {
                ForEach(g.pots) { p in
                    PlanRow(pot: p) { sheet = .pot(p.id) }
                        .contextMenu { actions(p, g) }
                }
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
}

/// Distribuir o mês: uma folha por cima do Plano, com um campo em cada pote.
struct AssignSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @State private var sheet: Sheet?
    @State private var draft: Draft?                     // o valor que está sendo digitado
    @State private var history: [[String: [String: Int]]] = []     // distribuições para o desfazer
    @State private var undone: [String: [String: Int]]?
    @State private var closed = Set<String>()
    @State private var suggestion = AssignMode.need
    @State private var suggesting = false
    @State private var explain = false
    @State private var groups: [PotGroup] = []
    @State private var lacking = 0
    @FocusState private var focus: String?

    private struct PotGroup { var name: String; var pots: [Pot] }

    /// Só é gravado quando a digitação termina, e no mês em que começou.
    private struct Draft: Equatable { var key: String; var month: String; var value: Int }

    private static let suggestions: [(AssignMode, String)] = [(.need, "O que falta"), (.last, "Como no mês passado"), (.spent, "Gasto do mês passado"), (.avg, "Média de gasto"), (.zero, "Zerar")]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                card
                CashOverspendBanner(beforeApply: finish)
                ScrollView { VStack(alignment: .leading, spacing: 0) { ForEach(groups, id: \.name) { group($0) } }.padding(.bottom, 24) }
                    .scrollDismissesKeyboard(.interactively)
            }
            .background(Color.page)
            .safeAreaInset(edge: .bottom) { bottom }
            .navigationTitle("Distribuir")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Desfazer", systemImage: "arrow.uturn.backward", action: undo).disabled(history.isEmpty) }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text("Distribuir").font(.headline)
                        Text(subtitle).font(.caption).foregroundStyle(Color.soft).monospacedDigit()
                    }
                    .lineLimit(1).accessibilityElement(children: .combine)
                }
            }
        }
        .presentationDragIndicator(.visible)
        .sheets($sheet)
        .sheet(isPresented: $suggesting) { DistributeSheet(start: suggestion) }
        .redAccounts($explain)
        .onAppear { refreshCache() }
        .onChange(of: model.budget) { refreshCache() }
        .onChange(of: model.month) { refreshCache() }
        .onChange(of: model.today) { refreshCache() }
        .onChange(of: focus) { commit() }
        .onChange(of: model.budget.assigned) { old, new in
            if new == undone { undone = nil } else { history.append(old) }
        }
        .onChange(of: phase) { _, new in if new != .active { finish() } }
        .onDisappear { finish() }
    }

    private func refreshCache() {
        let pots = model.pots
        var byGroup: [String: [Pot]] = [:]
        var groupOrder = model.budget.groups
        for p in pots {
            byGroup[p.group, default: []].append(p)
            if !groupOrder.contains(p.group) { groupOrder.append(p.group) }
        }
        groups = groupOrder.compactMap { name in
            guard let list = byGroup[name], !list.isEmpty else { return nil }
            return PotGroup(name: name, pots: list)
        }
        lacking = model.month < model.now ? 0 : Engine.lacking(model.budget, model.calc, model.month, today: model.today)
    }

    private var subtitle: String {
        let month = monthName(model.month).capitalizedFirst
        if model.month < model.now { return month }
        return lacking > 0 ? "\(month) · faltam \(num(lacking))" : month
    }

    /// `all` grava mesmo o campo que ainda tem o teclado: antes de abrir outra coisa ou de fechar.
    private func commit(all: Bool = false) {
        guard let d = draft, all || d.key != focus else { return }
        draft = nil
        if d.value != model.calc.envelope(d.month, d.key).assigned {
            model.change(action: "assign", label: "Distribuição ajustada") { $0.assign(d.month, d.key, d.value) }
        }
    }
    private func finish() { focus = nil; commit(all: true) }
    private func undo() {
        finish()
        guard let old = history.popLast() else { return }
        undone = old
        model.change(action: "undo", label: "Distribuição desfeita") { $0.assigned = old }
    }

    /// Quanto ainda há para distribuir, e o brilho com as sugestões.
    private var card: some View {
        let free = model.free
        return HStack(spacing: 12) {
            Money(value: free).frame(maxWidth: .infinity, alignment: .leading)
            if free < 0 {
                Button { finish(); if model.canFix { sheet = .fix } else { explain = true } } label: { round("exclamationmark.triangle") }
                    .accessibilityLabel("Ver o que fazer")
            } else {
                Menu {
                    ForEach(Self.suggestions, id: \.0) { mode, name in
                        Button(name) { finish(); suggestion = mode; suggesting = true }
                    }
                } label: { round("sparkles") }
                .accessibilityLabel("Sugerir divisão")
            }
        }
        .foregroundStyle(.white).padding(.leading, 22).padding(.trailing, 12).padding(.vertical, 12)
        .background(Color.band, in: .rect(cornerRadius: 24))
        .padding(.horizontal, side).padding(.top, 8).padding(.bottom, 4)
    }
    private func round(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.title3.weight(.semibold)).foregroundStyle(Color.band)
            .frame(width: 48, height: 48).background(.white, in: .circle)
    }

    @ViewBuilder private func group(_ g: PotGroup) -> some View {
        let open = !closed.contains(g.name)
        GroupToggle(name: g.name, total: nil, open: open) { finish(); closed.formSymmetricDifference([g.name]) }
        if open {
            Card {
                ForEach(g.pots) { p in
                    PlanRow(pot: p, assigned: Binding { draft?.key == p.id ? draft!.value : model.envelope(p.id).assigned }
                                              set: { draft = Draft(key: p.id, month: model.month, value: $0) },
                            focus: $focus) { finish(); sheet = .pot(p.id) }
                }
            }
        }
    }

    /// Com o teclado aberto, os atalhos numa barra própria; sem ele, o botão de concluir.
    private var bottom: some View {
        Group {
            if let key = focus, let p = model.budget.cats[key] {
                let saved = model.envelope(key).assigned, lack = model.need(p).need
                let last = model.calc.envelope(Dates.add(model.month, -1), key).assigned
                HStack(spacing: 8) {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            if lack > 0 { chip("Falta \(num(lack))", key, saved + lack) }
                            if last != 0 { chip("Mês passado \(num(last))", key, last) }
                            chip("Zerar", key, 0)
                        }
                    }
                    .scrollIndicators(.hidden)
                    Button("Pronto") { focus = nil }.buttonStyle(.glassProminent)
                }
                .padding(.vertical, 8)
            } else {
                Button { finish(); dismiss() } label: { Text("Concluir").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent).controlSize(.large).padding(.top, 12).padding(.bottom, 4)
            }
        }
        .padding(.horizontal, side)
        .background(Color.card, ignoresSafeAreaEdges: .bottom)
    }
    private func chip(_ title: String, _ key: String, _ v: Int) -> some View {
        Button(title) { draft = Draft(key: key, month: model.month, value: v) }.buttonStyle(.bordered)
    }
}

/// Nome de um grupo de potes, que recolhe e abre.
private struct GroupToggle: View {
    var name: String
    var total: String?
    var open: Bool
    var toggle: () -> Void
    var body: some View {
        Button { withAnimation { toggle() } } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).rotationEffect(.degrees(open ? 0 : -90))
                Text(name).frame(maxWidth: .infinity, alignment: .leading)
                if let total { Text(total).monospacedDigit() }
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.soft)
            .padding(.horizontal, inner - 4).padding(.top, 8).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(.isHeader).accessibilityValue(open ? "aberto" : "recolhido")
    }
}

extension View {
    /// Quando são as contas que estão no vermelho, não há o que corrigir nos potes: só explicar.
    func redAccounts(_ shown: Binding<Bool>) -> some View { modifier(RedAccounts(shown: shown)) }
}
private struct RedAccounts: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var shown: Bool
    func body(content: Content) -> some View {
        content.alert("Contas no vermelho", isPresented: $shown) { Button("OK") {} } message: {
            Text("Falta \(reais(-model.free)) nas contas. O próximo dinheiro cobre isso primeiro; depois dá para distribuir.")
        }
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
        .background { Water(level: bill.level, color: colors.0, wave: 3, length: 32).background(colors.1) }
        .clipShape(.rect(cornerRadius: 18)).contentShape(.rect(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

/// Uma linha por pote: nome, nota e o que há nele; ao distribuir, o campo do que foi distribuído. Tocar no nome abre o pote.
private struct PlanRow: View {
    static let field = 108.0
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    var pot: Pot
    var assigned: Binding<Int> = .constant(0)
    /// Com foco, a linha é a de distribuir, com o campo.
    var focus: FocusState<String?>.Binding? = nil
    var open: () -> Void

    var body: some View {
        let env = model.envelope(pot.id)
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Button(action: open) {
                HStack(spacing: 10) {
                    Jar(level: potLevel(pot, env), color: model.color(pot.id), symbol: model.symbol(pot.id), width: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(pot.name).fontWeight(.medium)
                        if env.avail < 0 {
                            if env.overCash > 0 {
                                Text("Faltam \(reais(env.overCash))")
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(Color.miss)
                            }
                            if env.overCard > 0 {
                                Text(cardNote(env))
                                    .font(.footnote)
                                    .foregroundStyle(Color.soft)
                            }
                        } else {
                            Text(note(env)).font(.footnote).foregroundStyle(Color.soft)
                        }
                    }
                    .lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
                    if focus == nil {
                        if env.overCard > 0 && env.overCash == 0 {
                            Text(num(env.overCard)).fontWeight(.semibold).monospacedDigit().foregroundStyle(Color.soft).lineLimit(1).fixedSize()
                                .accessibilityLabel("Vai para a fatura: \(reais(env.overCard))")
                        } else { Available(value: env.avail, alert: env.overCash > 0) }
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if let focus {
                let typing = focus.wrappedValue == pot.id
                MoneyInput(title: "Distribuído em \(pot.name)", value: assigned, focus: FieldFocus(state: focus, id: pot.id))
                    .multilineTextAlignment(.trailing).font(.subheadline.weight(typing ? .bold : .semibold)).padding(.horizontal, 10).frame(width: Self.field, height: 44)
                    .background(Color.card, in: .rect(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(typing ? Color.brand : Color.soft.opacity(0.4), lineWidth: typing ? 2.5 : 1) }
                    .contentShape(.rect).onTapGesture { focus.wrappedValue = pot.id }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
    }

    private func cardNote(_ env: Envelope) -> String {
        if env.overCash > 0 { return "\(reais(env.overCard)) no cartão, já está na fatura" }
        return "Gastou \(num(env.spent))" + (Engine.limit(pot).map { " de \(num($0))" } ?? "") + ", no cartão"
    }
    private func note(_ env: Envelope) -> String {
        let had = env.carry + env.assigned + env.inflow, limit = Engine.limit(pot)
        let use = "Gastou \(num(env.spent)) de \(num(limit ?? had))"
        let n = model.need(pot)
        if limit != nil && env.spent > 0 && env.avail > 0 { return use + (n.need > 0 ? ", falta \(num(n.need))" : "") }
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

/// O que há num pote. Estouro da conta mostra alerta; estouro só no cartão fica em cor neutra.
struct Available: View {
    var value: Int
    var alert = false
    var body: some View {
        HStack(spacing: 5) {
            if value < 0 && alert { Image(systemName: "exclamationmark.triangle").font(.caption2.weight(.bold)).accessibilityHidden(true) }
            Text(num(value)).fontWeight(.semibold).monospacedDigit()
        }
        .lineLimit(1).fixedSize()
        .foregroundStyle(value < 0 ? (alert ? Color.miss : Color.soft) : value == 0 ? Color.soft : Color.primary)
        .accessibilityLabel(value < 0 ? (alert ? "Faltam \(reais(-value))" : "No cartão: \(reais(-value)), já está na fatura") : "Disponível: \(reais(value))")
    }
}

/// Aviso quando o valor para distribuir passa do saldo das contas, com botão para cobrir só o que saiu da conta.
private struct CashOverspendBanner: View {
    @Environment(AppModel.self) private var model
    var beforeApply: (() -> Void)? = nil
    var body: some View {
        if Engine.freeExceedsCash(model.calc, model.month) {
            let plan = Engine.coverCashOverspend(model.budget, model.calc, model.month)
            let total = plan.reduce(0) { $0 + $1.value }
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Parte desse dinheiro já foi gasta. Cubra os potes negativos primeiro", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.miss)
                    if !plan.isEmpty {
                        Button("Cobrir gastos da conta") {
                            beforeApply?()
                            model.change("Gastos da conta cobertos", action: "cover_cash", label: "Gastos da conta cobertos") {
                                $0.add(plan, in: model.month)
                            }
                        }
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .tint(Color.miss)
                        .accessibilityLabel("Cobrir gastos da conta, total de \(reais(total))")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .padding(.top, 12)
        }
    }
}

private struct MonthPickerSeed: Identifiable {
    let id = UUID()
    let year: Int
}

/// O nome do mês no topo; tocar abre a grade para pular a qualquer mês.
struct MonthButton: View {
    @Environment(AppModel.self) private var model
    var month: String
    var note: String? = nil
    var pick: (String) -> Void
    @State private var picker: MonthPickerSeed?

    var body: some View {
        let safeMonth = Dates.isReasonableMonth(month) ? month : model.now
        let shownYear = Dates.yearNumber(safeMonth)
        let currentYear = Dates.yearNumber(model.now)
        Button { picker = MonthPickerSeed(year: shownYear) } label: {
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    Text(monthName(safeMonth).capitalizedFirst + (shownYear == currentYear ? "" : " \(shownYear)")).font(.headline)
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                }
                if let note { Text(note).font(.caption2).monospacedDigit() }
            }
            .lineLimit(1).foregroundStyle(.white).frame(minWidth: 130, minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Mês: \(monthLong(safeMonth))")
        .popover(item: $picker) { seed in
            MonthPickerPopover(initialYear: seed.year, selectedMonth: safeMonth, currentMonth: model.now) { m in
                picker = nil
                pick(m)
            }
            .presentationCompactAdaptation(.popover)
        }
        .sensoryFeedback(.selection, trigger: safeMonth)
    }
}

private struct MonthPickerPopover: View {
    private static let minYear = 1990
    private static let maxYear = 2150

    var selectedMonth: String
    var currentMonth: String
    var pick: (String) -> Void
    @State private var year: Int

    init(initialYear: Int, selectedMonth: String, currentMonth: String, pick: @escaping (String) -> Void) {
        self.selectedMonth = selectedMonth
        self.currentMonth = currentMonth
        self.pick = pick
        _year = State(initialValue: min(Self.maxYear, max(Self.minYear, initialYear)))
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button("Ano anterior", systemImage: "chevron.left") {
                    if year > Self.minYear { year -= 1 }
                }
                .disabled(year <= Self.minYear)
                .frame(width: 44, height: 44)
                Text(String(year)).font(.headline).monospacedDigit().frame(maxWidth: .infinity)
                Button("Próximo ano", systemImage: "chevron.right") {
                    if year < Self.maxYear { year += 1 }
                }
                .disabled(year >= Self.maxYear)
                .frame(width: 44, height: 44)
            }
            .labelStyle(.iconOnly)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(1...12, id: \.self) { n in
                    let m = Dates.makeMonth(year: year, month: n), on = m == selectedMonth
                    Button { pick(m) } label: {
                        Text(monthAbbr(m).capitalizedFirst).fontWeight(on ? .bold : .medium)
                            .foregroundStyle(on ? Color.onAct : Color.primary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background { if on { Capsule().fill(Color.act) } else if m == currentMonth { Capsule().strokeBorder(Color.brand.opacity(0.5)) } }
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(monthLong(m)).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .foregroundStyle(Color.primary)
        .padding(14).frame(width: 300)
    }
}

/// Linha dos meses de um cartão: o peso de cada fatura, e também a navegação.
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
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 5).fill(.white.opacity(on ? 1 : m < model.now ? 0.25 : 0.45))
                                    .frame(width: 14, height: v == 0 ? 0 : max(3, 18 * Double(v) / Double(top))).frame(height: 18, alignment: .bottom)
                                Text(monthAbbr(m) + (m.hasSuffix("-01") ? " \(m.dropFirst(2).prefix(2))" : "")).font(.footnote.weight(on ? .bold : .medium)).fixedSize()
                            }
                            .frame(minWidth: 46).padding(.vertical, 5)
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
