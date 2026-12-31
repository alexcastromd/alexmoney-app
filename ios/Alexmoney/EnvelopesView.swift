// [Modo Envelopes] Tela principal de envelopes do mês, faixa de resumo e ícone `MiniEnvelope`.
// As folhas (`EnvelopeSheet` e `EnvelopePlanSheet`) ficam em `EnvelopeSheets.swift`.
// Espelho equivalente a `MonthView.swift` no Modo Potes.
import AlexmoneyCore
import SwiftUI

/// Modo Envelopes: quanto ainda resta em cada envelope no mês.
struct EnvelopesView: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: Sheet?
    @State private var closed = Set<String>()            // grupos recolhidos

    enum Filter: String, CaseIterable {
        case all = "Todos"
        case over = "Passou"
        case room = "Com folga"
        case open = "Sem limite"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if model.activeAccounts.isEmpty { FirstAccounts(sheet: $sheet) } else { content }
                }
                .padding(.bottom, 24)
            }
            .background(Color.page)
            .navigationTitle("Envelopes")
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
            .toolbar {
                if !model.activeAccounts.isEmpty { bar }
            }
        }
        .sheets($sheet)
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            if model.month >= model.now {
                Button("Definir o mês", systemImage: "pencil") { sheet = .planEnvelopes }
            }
            filterMenu
        }
        ToolbarItem(placement: .principal) {
            MonthButton(month: model.month) { m in withAnimation { model.month = m } }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu("Mais ações", systemImage: "ellipsis") {
                Button("Novo envelope", systemImage: "plus.circle") { sheet = .editPot(nil) }
                Button("Organizar envelopes", systemImage: "arrow.up.arrow.down") { sheet = .organizePots }
                if model.month >= model.now {
                    Button("Definir o mês", systemImage: "pencil") { sheet = .planEnvelopes }
                }
            }
        }
    }

    private var filterMenu: some View {
        @Bindable var model = model
        return Menu("Filtrar", systemImage: model.envelopeFilter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
            Picker("Mostrar", selection: $model.envelopeFilter) {
                ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) }
            }
        }
    }

    @ViewBuilder private var content: some View {
        let s = model.envelopeSummary(model.month)
        let br = model.envelopeBridge(model.month)
        let isPast = model.month < model.now
        EnvelopeBand(summary: s, month: model.month, isPast: isPast)

        if !isPast && (br.planOverMax > 0 || br.floor.total > 0 || br.maxSafeCap > 0) {
            Card {
                if s.total > 0 && br.planOverMax > 0 {
                    HStack(spacing: 12) {
                        Label("Plano passa \(reais(br.planOverMax)) do máximo do mês (\(reais(br.maxSafeCap)))", systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.miss)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Ajustar") { sheet = .planEnvelopes }
                            .buttonStyle(.bordered)
                    }
                    .cardRow()
                } else if br.maxSafeCap > 0 {
                    Row(
                        title: "Máximo do mês",
                        detail: br.floatSurplus > 0 ? "Sobra para sair do float: \(num(br.floatSurplus))" : "Baseado no seu caixa e faturas",
                        value: num(br.maxSafeCap),
                        valueColor: .primary
                    ) { Seal(symbol: "checkmark.shield.fill", color: .potBlue) }
                    .cardRow()
                }
                if br.floor.total > 0 {
                    Row(
                        title: "Já comprometido",
                        detail: "Parcelas, acordos e fixos do mês",
                        value: num(br.floor.total),
                        valueColor: .soft
                    ) { Seal(symbol: "calendar.badge.clock", color: .potOrange) }
                    .cardRow()
                }
            }
            .padding(.top, 12)
        }

        if s.total == 0 && !isPast {
            Button { sheet = .planEnvelopes } label: { Text("Definir o mês").frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent).controlSize(.large).padding(.horizontal, side).padding(.top, 20)
        } else if s.total > 0 && s.unassigned < 0 && !isPast {
            Card {
                HStack(spacing: 12) {
                    Label("Os envelopes passam \(reais(-s.unassigned)) do valor do mês", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.miss)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Ajustar") { sheet = .planEnvelopes }
                        .buttonStyle(.bordered)
                }
                .cardRow()
            }
            .padding(.top, 12)
        } else if s.total > 0 && s.unassigned > 0 && model.envelopeFilter == .all {
            let detail = s.outside > 0 ? "Gasto fora de envelopes: \(num(s.outside))" : "Livre dentro do valor do mês"
            Card {
                Button {
                    if !isPast { sheet = .planEnvelopes }
                } label: {
                    Row(title: "Sem envelope definido", detail: detail, value: num(s.unassigned), valueColor: .soft) {
                        Seal(symbol: "tray", color: .potGray)
                    }
                    .cardRow()
                }
                .buttonStyle(.plain)
                .disabled(isPast)
            }
            .padding(.top, 12)
        }

        if model.envelopeFilter != .all {
            Button("Mostrando: \(model.envelopeFilter.rawValue). Ver todos") { model.envelopeFilter = .all }
                .font(.footnote).frame(minHeight: 44).padding(.horizontal, inner)
        }

        let groups = envelopeGroups(s)
        ForEach(groups, id: \.name) { g in
            groupSection(g, s)
        }

        let outside = outsideKeys(s, includeZero: model.envelopeFilter == .open)
        if !outside.isEmpty && (model.envelopeFilter == .all || model.envelopeFilter == .open) {
            SmallTitle(title: model.envelopeFilter == .open ? "Sem limite" : "Sem envelope", total: s.outside > 0 ? reais(s.outside) : "")
            Card { ForEach(outside, id: \.self) { row($0, s, group: nil) } }
        }

        if model.envelopeFilter != .all && groups.isEmpty && (outside.isEmpty || model.envelopeFilter != .open) {
            Text("Nenhum envelope neste filtro.")
                .foregroundStyle(Color.soft)
                .padding(.horizontal, side)
                .padding(.top, 20)
        }

        Text(footerText(s))
            .font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner).padding(.top, 12)
    }

    private func footerText(_ s: EnvelopeSummary) -> String {
        var text = "Pix e débito entram no mês da compra; cartão entra no mês de vencimento da fatura. Pagar a fatura não conta de novo."
        if s.isInherited, let pm = s.planMonth {
            text += " Repetindo o plano de \(monthName(pm))."
        }
        return text
    }

    private typealias EnvGroup = (name: String, pots: [Pot])

    private func envelopeGroups(_ s: EnvelopeSummary) -> [EnvGroup] {
        let filtered = model.budget.catList.filter { p in
            let avail = s.availableLimit(p.id)
            if avail <= 0 { return false }
            let left = s.remaining(p.id)
            switch model.envelopeFilter {
            case .all: return true
            case .over: return left < 0
            case .room: return left >= 0
            case .open: return false
            }
        }
        return model.budget.groupList
            .map { g in (name: g, pots: filtered.filter { $0.group == g }) }
            .filter { !$0.pots.isEmpty }
    }

    private func outsideKeys(_ s: EnvelopeSummary, includeZero: Bool = false) -> [String] {
        let withSpend = s.spent.keys
            .filter { s.availableLimit($0) == 0 }
            .sorted { (s.spent[$0]!, $1) > (s.spent[$1]!, $0) }
        guard includeZero else { return withSpend }
        let seen = Set(withSpend)
        let withoutSpend = model.pots
            .filter { $0.id != "par" && $0.id != model.budget.settings.taxCat && s.availableLimit($0.id) == 0 && !seen.contains($0.id) }
            .map(\.id)
        return withSpend + withoutSpend
    }

    @ViewBuilder private func groupSection(_ g: EnvGroup, _ s: EnvelopeSummary) -> some View {
        let open = !closed.contains(g.name)
        let groupRemaining = g.pots.reduce(0) { $0 + s.remaining($1.id) }
        Button { withAnimation { closed.formSymmetricDifference([g.name]) } } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).rotationEffect(.degrees(open ? 0 : -90))
                Text(g.name).frame(maxWidth: .infinity, alignment: .leading)
                Text(num(groupRemaining)).monospacedDigit().foregroundStyle(groupRemaining < 0 ? Color.miss : Color.soft)
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.soft)
            .padding(.horizontal, inner - 4).padding(.top, 10).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(.isHeader).accessibilityValue(open ? "aberto" : "recolhido")

        if open {
            Card {
                ForEach(g.pots) { p in
                    row(p.id, s, group: g)
                }
            }
        }
    }

    private func row(_ key: String, _ s: EnvelopeSummary, group: EnvGroup?) -> some View {
        let avail = s.availableLimit(key)
        let carry = s.carry[key] ?? 0
        let spent = s.spent[key] ?? 0
        let left = s.remaining(key)
        let coming = s.coming[key] ?? 0
        let over = avail > 0 && left < 0
        let pot = model.budget.cats[key]
        var detail = avail == 0 ? "Gasto no mês" : over ? "Passou \(num(-left)) de \(num(avail))" : "Gastou \(num(spent)) de \(num(avail))"
        if carry > 0 { detail = "Acumulado \(num(carry)) · " + detail }
        else if s.rolloverActive.contains(key) { detail += " · acumula" }
        if coming > 0 { detail += " · vai cair \(num(coming))" }
        return Button { sheet = .envelope(key) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Row(
                    title: model.potName(key),
                    detail: detail,
                    value: num(avail == 0 ? spent : left),
                    valueColor: over ? .miss : .primary,
                    detailColor: over ? .miss : .soft
                ) {
                    MiniEnvelope(color: over ? .miss : model.color(key))
                }
                if avail > 0 {
                    EnvelopeBar(spent: spent, coming: coming, limit: avail, color: over ? .miss : model.color(key))
                        .padding(.leading, 42)
                }
            }
            .cardRow()
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let pot {
                Button(pot.pinned ? "Tirar do Início" : "Fixar no Início", systemImage: pot.pinned ? "pin.slash" : "pin") {
                    model.pin(pot.id, !pot.pinned)
                }
                Button("Editar envelope", systemImage: "pencil") { sheet = .editPot(pot.id) }
                if model.envelopeFilter == .all, let g = group, let i = g.pots.firstIndex(where: { $0.id == pot.id }) {
                    if i > 0 { Button("Subir", systemImage: "arrow.up") { move(pot, g.name, before: g.pots[i - 1].id) } }
                    if i < g.pots.count - 1 {
                        Button("Descer", systemImage: "arrow.down") {
                            move(pot, g.name, before: i + 2 < g.pots.count ? g.pots[i + 2].id : nil)
                        }
                    }
                }
            }
        }
    }

    private func move(_ p: Pot, _ group: String, before: String?) {
        withAnimation { model.change("Envelope movido") { $0.moveCategories([p.id], to: group, before: before) } }
    }
}

/// Barra de progresso de gasto do envelope, com segmento suave para o que ainda vai cair no mês.
struct EnvelopeBar: View {
    var spent: Int
    var coming: Int = 0
    var limit: Int
    var color: Color
    var height: CGFloat = 5

    var body: some View {
        let safeLimit = max(1, limit)
        let spentRatio = min(1.0, max(0.0, Double(spent) / Double(safeLimit)))
        let comingRatio = min(1.0 - spentRatio, max(0.0, Double(coming) / Double(safeLimit)))
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.soft.opacity(0.18))
                if comingRatio > 0 {
                    Capsule()
                        .fill(color.opacity(0.32))
                        .frame(width: max(height, g.size.width * (spentRatio + comingRatio)))
                }
                if spentRatio > 0 {
                    Capsule()
                        .fill(color)
                        .frame(width: max(height, g.size.width * spentRatio))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A faixa do topo do modo, igual no Início e nos Envelopes.
struct EnvelopeBand: View {
    var summary: EnvelopeSummary
    var month: String
    var isPast = false

    private var title: String {
        if summary.total == 0 { return "Gastei em \(monthName(month))" }
        if summary.left < 0 { return "Passou do valor de \(monthName(month))" }
        if isPast { return "Economizei em \(monthName(month))" }
        return "Ainda posso gastar em \(monthName(month))"
    }

    var body: some View {
        let s = summary
        Band {
            VStack(spacing: 2) {
                Text(title).font(.subheadline)
                Money(value: s.total == 0 ? s.spentTotal : abs(s.left))
                if s.total > 0 { Text("Gastei \(num(s.spentFromMonth)) de \(num(s.total))").font(.footnote).monospacedDigit() }
                if s.carryTotal > 0 { Text("Provisões acumuladas: \(num(s.carryTotal))").font(.footnote).opacity(0.9).monospacedDigit() }
                if s.comingTotal > 0 { Text("Ainda vão cair \(num(s.comingTotal))").font(.footnote).monospacedDigit() }
                if let pace = s.pace, s.total > 0 {
                    if pace.dailyAllowance > 0 {
                        Text("~\(reais(pace.dailyAllowance))/dia nos próximos \(pace.daysRemaining) \(pace.daysRemaining == 1 ? "dia" : "dias")")
                            .font(.footnote.weight(.medium))
                            .opacity(0.92)
                            .monospacedDigit()
                            .padding(.top, 2)
                    } else if s.left >= 0 && s.projectedLeft < 0 {
                        Text("Com agendados, passa \(num(-s.projectedLeft))")
                            .font(.footnote.weight(.medium))
                            .opacity(0.92)
                            .monospacedDigit()
                            .padding(.top, 2)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }
    }
}

/// O envelope pequeno, na cor do pote.
struct MiniEnvelope: View {
    var color: Color
    var width: CGFloat = 30
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: width * 0.16).fill(color.opacity(0.16))
            RoundedRectangle(cornerRadius: width * 0.16).stroke(color, lineWidth: max(1.6, width * 0.06))
            Path { p in
                p.move(to: CGPoint(x: 1, y: 2))
                p.addLine(to: CGPoint(x: width / 2, y: width * 0.42))
                p.addLine(to: CGPoint(x: width - 1, y: 2))
            }
            .stroke(color, lineWidth: max(1.6, width * 0.06))
        }
        .frame(width: width, height: width * 0.72)
        .accessibilityHidden(true)
    }
}
