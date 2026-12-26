import AlexmoneyCore
import SwiftUI

struct MonthView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    @State private var path: [String] = []
    @State private var sheet: Sheet?
    @State private var filter = Filter.all
    @AppStorage("virada") private var turned = ""        // mês cuja virada a pessoa já viu
    @State private var turnedDemo = false

    enum Filter: String, CaseIterable { case all = "Todos", need = "Falta", has = "Sobra" }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if model.activeAccounts.isEmpty { firstAccounts } else { month }
                }
                .padding(.bottom, 24)
            }
            .background(Color.page)
            .navigationTitle(monthLong(model.month).capitalizedFirst)
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
            .navigationDestination(for: String.self) { InvoiceView(id: $0) }
            .toolbar {
                if model.month != model.now {
                    ToolbarItem(placement: .topBarLeading) { Button("Hoje") { withAnimation { model.month = model.now } } }
                }
                #if FOTOS26
                ToolbarItem(placement: .topBarTrailing) { Menu("Mais ações", systemImage: "ellipsis") { more } }
                #else
                ToolbarOverflowMenu { more }
                #endif
            }
        }
        .sheets($sheet)
        #if DEBUG
        .onChange(of: PhotoTour.shared.screen, initial: true) { _, name in if PhotoTour.on { path = name == "fatura" ? ["c1"] : [] } }
        #endif
    }

    @ViewBuilder private var more: some View {
        Button("Novo pote", systemImage: "plus.circle") { sheet = .editPot(nil) }
        Button("Importar fatura ou extrato", systemImage: "square.and.arrow.down") { sheet = .importFile }
        Button("Configurações", systemImage: "gearshape") { model.showingSettings = true }
    }

    @ViewBuilder private var firstAccounts: some View {
        Band { Text("Primeiro, suas contas").font(.title.weight(.bold)).padding(.vertical, 24) }
        Button { model.openGuide() } label: { Text(model.hasDraft ? "Continuar o guia" : "Montar com o guia").frame(maxWidth: .infinity) }
            .buttonStyle(.glassProminent).controlSize(.large).padding(.horizontal, side).padding(.top, 24)
        Card {
            Button { sheet = .newAccount(.cash) } label: { Row(title: "Adicionar conta", detail: "Com o saldo de hoje") { Seal(symbol: "building.columns.fill", color: .potMint) }.cardRow() }
            Button { sheet = .newAccount(.card) } label: { Row(title: "Adicionar cartão", detail: "Com o que já está na fatura") { Seal(symbol: "creditcard.fill", color: .potIndigo) }.cardRow() }
        }
        .buttonStyle(.plain).padding(.top, 24)
        Text("Cadastre todas antes de distribuir o dinheiro.").font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner).padding(.top, 8)
    }

    @ViewBuilder private var month: some View {
        band
        turnover
        if !model.activeCards.isEmpty {
            SmallTitle(title: "Faturas")
            let single = model.activeCards.count == 1 || size.isAccessibilitySize
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: single ? 1 : 2), spacing: 10) {
                ForEach(model.activeCards) { c in
                    NavigationLink(value: c.id) { InvoiceCard(bill: bill(c)) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, side)
        }
        receivables
        let hole = model.month >= model.now ? Engine.shortfall(model.calc, model.month) : 0
        if hole > 0 {
            Card {
                Label("Cubra os potes no vermelho: sem isso, faltam \(reais(hole)) em \(monthLong(Dates.add(model.month, 1)))", systemImage: "exclamationmark.triangle.fill")
                    .fontWeight(.semibold).foregroundStyle(Color.miss).cardRow()
            }
            .padding(.top, 12)
        }
        let loose = model.budget.tx.values.filter(\.lacksPot).count
        if loose > 0 {
            Card {
                Button { model.logFilter = .noPot; model.section = .log } label: {
                    Label(loose == 1 ? "1 lançamento sem pote" : "\(loose) lançamentos sem pote", systemImage: "exclamationmark.triangle.fill")
                        .fontWeight(.semibold).foregroundStyle(Color.miss).frame(maxWidth: .infinity, alignment: .leading).cardRow()
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 12)
        }
        potsHeader.padding(.horizontal, side).padding(.top, 18)
        let groups = potGroups
        ForEach(groups, id: \.name) { group($0) }
        if groups.isEmpty { Text("Nenhum pote neste filtro.").foregroundStyle(Color.soft).padding(.horizontal, side).padding(.top, 20) }
    }

    private func title(_ t: String) -> some View { Text(t).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader) }

    // ---------- faixa ----------
    private var band: some View {
        let free = model.free, cash = model.calc.months[model.month]?.cash ?? 0
        return Band(level: free > 0 && cash > 0 ? 0.14 + min(1, Double(free) / Double(cash)) * 0.39 : 0.08) {
            VStack(alignment: .leading, spacing: 10) {
                MonthStrip(selection: model.month, lists: model.activeCards.map(\.list)) { m in withAnimation { model.month = m } }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .bottom) { summary(free); Spacer(minLength: 12); distribute }
                    VStack(alignment: .leading, spacing: 12) { summary(free); distribute }
                }
            }
        }
    }
    private var distribute: some View { HeroButton(title: model.free < 0 ? "Corrigir" : "Distribuir") { sheet = model.free < 0 ? .fix : .distribute } }
    private func summary(_ free: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(free < 0 ? "Distribuído a mais" : "Livre para distribuir").font(.subheadline)
            Money(value: free)
        }
        .accessibilityElement(children: .combine)
    }

    // ---------- virada do mês ----------
    /// Nos primeiros dias do mês, conta como o anterior terminou. Some depois de vista.
    @ViewBuilder private var turnover: some View {
        let early = Dates.day(model.today) <= 10 || PhotoTour.shared.screen == "virada"
        if early, model.month == model.now, model.isDemo ? !turnedDemo : turned != model.now, let t = Engine.turnover(model.calc, model.now) {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(monthName(Dates.add(model.now, -1)).capitalizedFirst) terminou").font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
                    fact("Sobrou nos potes e continua neles", t.kept)
                    fact("Estouro que saiu do dinheiro livre", t.cash, bad: true)
                    fact("Estouro que ficou no cartão", t.card, bad: true)
                    fact("Livre para distribuir agora", max(0, model.free))
                    Button { withAnimation { if model.isDemo { turnedDemo = true } else { turned = model.now } } } label: { Text("Entendi").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect) }
                        .buttonStyle(.plain).foregroundStyle(Color.brand)
                }
                .padding(.horizontal, 16).padding(.top, 12)
            }
            .padding(.top, 12)
        }
    }
    @ViewBuilder private func fact(_ title: String, _ v: Int, bad: Bool = false) -> some View {
        if v > 0 {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title).foregroundStyle(Color.soft).frame(maxWidth: .infinity, alignment: .leading)
                Text(reais(v)).fontWeight(.semibold).monospacedDigit().foregroundStyle(bad ? Color.miss : Color.primary).fixedSize()
            }
            .font(.subheadline).accessibilityElement(children: .combine)
        }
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

    // ---------- a receber ----------
    /// O que outras pessoas ainda devem das contas que você pagou. Só no mês atual; some quando tudo volta.
    @ViewBuilder private var receivables: some View {
        let list = model.month == model.now ? Engine.receivables(model.budget) : []
        if !list.isEmpty {
            SmallTitle(title: "A receber: \(reais(list.reduce(0) { $0 + $1.left }))")
            Card {
                ForEach(list) { r in
                    HStack(spacing: 8) {
                        Button { sheet = .tx(r.id) } label: {
                            Row(title: owedTitle(r), detail: "Pago \(dayShort(r.tx.date))", value: num(r.left)) { Seal(symbol: "person.2.fill", color: .potMint) }
                        }
                        .buttonStyle(.plain)
                        Button("Recebi") { sheet = .receive(r.id) }.buttonStyle(.bordered).accessibilityLabel("Recebi de \(owedTitle(r))")
                    }
                    .cardRow()
                }
            }
        }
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
        SmallTitle(title: g.name)
        Card {
            ForEach(g.pots) { p in
                Button { sheet = .pot(p.id) } label: { PotRow(pot: p) }
                    .buttonStyle(.plain)
                    .contextMenu { actions(p, g) }
            }
        }
    }

    @ViewBuilder private func actions(_ p: Pot, _ g: (name: String, pots: [Pot])) -> some View {
        if model.envelope(p.id).avail < 0 { Button("Cobrir", systemImage: "drop.fill") { sheet = .cover(p.id) } }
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

/// Uma linha por pote: nome, uma nota curta e só o que está disponível. O resto fica na janela do pote.
private struct PotRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    var pot: Pot

    var body: some View {
        let env = model.envelope(pot.id), full = max(pot.target?.cap ?? pot.target?.v ?? 0, env.carry + env.assigned + env.inflow)
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        HStack(spacing: 14) {
            Jar(level: full > 0 ? Double(env.avail) / Double(full) : 0, color: model.color(pot.id), over: env.avail < 0, symbol: model.symbol(pot.id))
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
        .cardRow(minHeight: 56)
        .accessibilityElement(children: .combine)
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
                                RoundedRectangle(cornerRadius: 5).fill(.white.opacity(on ? 1 : m < model.now ? 0.25 : 0.45))
                                    .frame(width: 14, height: v == 0 ? 0 : max(3, 18 * Double(v) / Double(top))).frame(height: 18, alignment: .bottom)
                                Text(monthAbbr(m) + (m.hasSuffix("-01") ? " \(m.dropFirst(2).prefix(2))" : "")).font(.footnote.weight(on ? .bold : .medium)).fixedSize()
                            }
                            .frame(minWidth: 46).padding(.vertical, 5)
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
