import AlexmoneyCore
import SwiftUI

/// A primeira tela: o dinheiro livre, o que pede atenção, o que vence e os potes fixados. Sempre do mês atual.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    @State private var path: [Destination] = []
    @State private var sheet: Sheet?
    @AppStorage("virada") private var turned = ""        // mês cuja virada a pessoa já viu
    @State private var turnedDemo = false

    enum Destination: Hashable { case invoice(String), analysis }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if model.activeAccounts.isEmpty { FirstAccounts(sheet: $sheet) } else { content }
                }
                .padding(.bottom, 24)
            }
            .background(Color.page)
            .navigationTitle("Início")
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
            .navigationDestination(for: Destination.self) { d in
                switch d {
                case .invoice(let id): InvoiceView(id: id)
                case .analysis: AnalysisView()
                }
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Configurações", systemImage: "gearshape") { model.showingSettings = true } } }
        }
        .sheets($sheet)
        #if DEBUG
        .onChange(of: PhotoTour.shared.screen, initial: true) { _, name in if PhotoTour.on { path = name == "analise" ? [.analysis] : [] } }
        #endif
    }

    @ViewBuilder private var content: some View {
        band
        turnover
        needs
        upcoming
        receivables
        pins
        Card {
            NavigationLink(value: Destination.analysis) {
                HStack(spacing: 12) {
                    Row(title: "Análise", detail: "Gastos, patrimônio e renda") { Seal(symbol: "chart.bar.fill", color: .brand) }
                    Chevron()
                }
                .cardRow()
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 24)
    }

    private func header(_ title: String) -> some View { GroupTitle(title: title).padding(.horizontal, side).padding(.top, 18).padding(.bottom, 10) }

    // ---------- faixa ----------
    private var band: some View {
        let free = model.free, cash = model.calc.months[model.month]?.cash ?? 0
        return Band(level: free > 0 && cash > 0 ? 0.14 + min(1, Double(free) / Double(cash)) * 0.39 : 0.08) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom) { summary(free); Spacer(minLength: 12); distribute }
                VStack(alignment: .leading, spacing: 12) { summary(free); distribute }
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

    // ---------- precisa de você ----------
    private struct Warning: Identifiable { var id: String; var title: String; var detail: String; var button: String; var symbol: String; var color: Color; var run: () -> Void }

    private var alerts: [Warning] {
        var out: [Warning] = []
        for c in model.activeCards where c.rolled > 0 && c.lateSince != nil {
            let tag = c.revolving > 0 && c.unpaid == 0 ? "no rotativo" : "atrasada"
            let owe = c.missing > 0 ? "Falta separar \(num(c.missing))" : "Em aberto: \(num(c.rolled))"
            out.append(.init(id: "atraso-\(c.id)", title: "Fatura \(c.card.name) \(tag)", detail: "\(owe), venceu \(dayShort(c.lateSince!))", button: "Pagar",
                             symbol: "creditcard.fill", color: CardColor.of(c.card.name).0) { sheet = .pay(c.id) })
        }
        let red = model.budget.catList.filter { model.envelope($0.id).avail < 0 }
        if !red.isEmpty {
            let total = red.reduce(0) { $0 - model.envelope($1.id).avail }
            let hole = Engine.shortfall(model.calc, model.month)
            out.append(.init(id: "vermelho", title: red.count == 1 ? "\(red[0].name) no vermelho" : "\(red.count) potes no vermelho",
                             detail: hole > 0 ? "Vai faltar \(num(hole)) em \(monthName(Dates.add(model.month, 1)))" : "Faltam \(reais(total))",
                             button: "Cobrir", symbol: "drop.fill", color: .miss) {
                if red.count == 1 { sheet = .cover(red[0].id) } else { model.planFilter = .need; model.section = .month }
            })
        }
        let loose = model.budget.tx.values.filter(\.lacksPot).count
        if loose > 0 {
            out.append(.init(id: "sem-pote", title: loose == 1 ? "1 lançamento sem pote" : "\(loose) lançamentos sem pote", detail: "Escolha de onde saiu", button: "Ver",
                             symbol: "questionmark", color: .potOrange) { model.logFilter = .noPot; model.section = .log })
        }
        return out
    }

    @ViewBuilder private var needs: some View {
        let list = alerts
        header("Precisa de você")
        Card {
            ForEach(list) { a in
                HStack(spacing: 8) {
                    Row(title: a.title, detail: a.detail) { Seal(symbol: a.symbol, color: a.color) }
                    Button(a.button, action: a.run).buttonStyle(.bordered).accessibilityLabel("\(a.button): \(a.title)")
                }
                .cardRow()
            }
            if list.isEmpty { Text("Nada pendente.").foregroundStyle(Color.soft).cardRow() }
        }
    }

    // ---------- vencimentos ----------
    private struct Due: Identifiable { var id: String; var date: String; var name: String; var detail: String; var value: Int; var symbol: String; var color: Color; var run: () -> Void }

    /// Contas, empréstimos e faturas dos próximos 7 dias, e a próxima fatura de cada cartão mesmo que venha depois.
    private var dues: [Due] {
        var out: [Due] = [], cards = Set<String>()
        for r in Engine.reminders(model.budget, today: model.today, days: 7) {
            switch r.source {
            case .invoice(let c):
                if cards.insert(c).inserted, let st = model.card(c) { out.append(invoice(st, date: r.due, value: r.amount)) }
            case .scheduled(let id):
                let pot = model.budget.recs[id]?.tx.cat ?? noCategory
                out.append(.init(id: r.id, date: r.due, name: r.name, detail: dayShort(r.due), value: r.amount, symbol: model.symbol(pot), color: model.color(pot)) { sheet = .recurring(id) })
            case .loan(let id):
                let pot = model.budget.loans[id]?.cat ?? noCategory
                out.append(.init(id: r.id, date: r.due, name: r.name, detail: dayShort(r.due), value: r.amount, symbol: model.symbol(pot), color: model.color(pot)) { sheet = .loan(id) })
            }
        }
        for st in model.activeCards where !cards.contains(st.id) && st.rolled == 0 && st.toPay > 0 { out.append(invoice(st, date: st.next.due, value: st.toPay)) }
        return out.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }
    private func invoice(_ st: CardStatus, date: String, value: Int) -> Due {
        .init(id: "fatura-\(st.id)", date: date, name: "Fatura \(st.card.name)", detail: "\(dayShort(date)), " + (st.missing > 0 ? "falta \(num(st.missing))" : "coberta"),
              value: value, symbol: "creditcard.fill", color: CardColor.of(st.card.name).0) { path.append(.invoice(st.id)) }
    }

    @ViewBuilder private var upcoming: some View {
        let list = dues
        if !list.isEmpty {
            header("Próximos 7 dias e faturas")
            Card {
                ForEach(list) { d in
                    Button(action: d.run) { Row(title: d.name, detail: d.detail, value: num(d.value)) { Seal(symbol: d.symbol, color: d.color) }.cardRow() }
                        .buttonStyle(.plain)
                }
            }
        }
    }

    // ---------- a receber ----------
    /// O que outras pessoas ainda devem das contas que você pagou. Some quando tudo volta.
    @ViewBuilder private var receivables: some View {
        let list = Engine.receivables(model.budget)
        if !list.isEmpty {
            header("A receber: \(reais(list.reduce(0) { $0 + $1.left }))")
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

    // ---------- potes fixados ----------
    @ViewBuilder private var pins: some View {
        let list = model.pots.filter(\.pinned)
        header("Potes fixados")
        if list.isEmpty {
            Text("Para fixar um pote aqui, abra-o no Plano e toque em Fixar no Início.").font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: size.isAccessibilitySize ? 1 : 3), spacing: 10) {
                ForEach(list) { p in
                    let env = model.envelope(p.id)
                    Button { sheet = .pot(p.id) } label: {
                        VStack(spacing: 4) {
                            Jar(level: potLevel(p, env), color: model.color(p.id), over: env.avail < 0, symbol: model.symbol(p.id), width: 40)
                            Text(p.name).font(.footnote.weight(.medium))
                            Text(num(env.avail)).fontWeight(.bold).monospacedDigit().foregroundStyle(env.avail < 0 ? Color.miss : env.avail > 0 ? Color.good : Color.soft)
                        }
                        .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 6).padding(.vertical, 12).frame(maxWidth: .infinity)
                        .background(Color.card, in: .rect(cornerRadius: 20)).contentShape(.rect(cornerRadius: 20))
                    }
                    .buttonStyle(.plain)
                    .contextMenu { Button("Tirar do Início", systemImage: "pin.slash") { model.pin(p.id, false) } }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, side)
        }
    }
}

/// Antes da primeira conta, o Início e o Plano pedem por ela.
struct FirstAccounts: View {
    @Environment(AppModel.self) private var model
    @Binding var sheet: Sheet?
    var body: some View {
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
}

/// Quanto do pote está cheio, em relação à meta ou ao que entrou.
func potLevel(_ pot: Pot, _ env: Envelope) -> Double {
    let full = max(pot.target?.cap ?? pot.target?.v ?? 0, env.carry + env.assigned + env.inflow)
    return full > 0 ? Double(env.avail) / Double(full) : 0
}
