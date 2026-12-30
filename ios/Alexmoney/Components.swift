import AlexmoneyCore
import SwiftUI

/// Selo com o ícone do pote, para escolher na edição.
struct Seal: View {
    var symbol: String
    var color: Color
    @ScaledMetric private var size = 30.0
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.16), in: UnevenRoundedRectangle(topLeadingRadius: 9, bottomLeadingRadius: 13, bottomTrailingRadius: 13, topTrailingRadius: 9))
            .accessibilityHidden(true)
    }
}

/// O pote: a água é o dinheiro que sobra nele. No vermelho, fica vazio e coral.
struct Jar: View {
    var level: Double                // 0 a 1
    var color: Color
    var over = false
    var symbol: String?              // o ícone fica dentro do pote: branco onde há água, na cor do pote onde não há
    var width = 34.0
    var moving = false
    var body: some View {
        let tint = over ? Color.miss : color
        VStack(spacing: width * 0.06) {
            RoundedRectangle(cornerRadius: width * 0.07).fill(tint).frame(width: width * 0.72, height: width * 0.14)
            ZStack {
                Color.card
                tint.opacity(0.2)
                if let symbol {
                    icon(symbol).foregroundStyle(tint)
                }
                if level > 0 && !over {
                    if let symbol {
                        ZStack {
                            color
                            icon(symbol).foregroundStyle(.white)
                        }
                        .mask { water(.black) }
                    } else {
                        water(color)
                    }
                }
            }
            .frame(width: width, height: width * 1.1)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: width * 0.26, bottomLeadingRadius: width * 0.34, bottomTrailingRadius: width * 0.34, topTrailingRadius: width * 0.26))
        }
        .animation(.smooth(duration: 0.5), value: level)
        .accessibilityHidden(true)
    }
    private func water(_ c: Color) -> some View { Water(level: min(0.88, max(0.1, level * 0.88)), color: c, wave: width * 0.05, length: width * 0.24, moving: moving) }
    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: width * 0.42, weight: .semibold)).frame(width: width, height: width * 1.1)
    }
}

/// R$ e centavos menores que o valor.
struct Money: View {
    var value: Int
    var hidden = false
    var body: some View {
        if hidden {
            Text(hiddenText)
                .font(.largeTitle.weight(.bold))
                .lineLimit(1).minimumScaleFactor(0.5)
                .accessibilityLabel(hiddenSpoken)
        } else {
            let t = num(abs(value)), small = Font.title3.weight(.semibold)
            Text("\(Text(verbatim: value < 0 ? "-R$ " : "R$ ").font(small))\(Text(t.dropLast(3)))\(Text(t.suffix(3)).font(small))")
                .font(.largeTitle.weight(.bold))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                .accessibilityLabel(reais(value))
                .contentTransition(.numericText(value: Double(value)))
        }
    }
}

/// Água com onda: na faixa do topo, nas faturas e nos potes.
struct Wave: Shape {
    var phase: Double
    var height: Double
    var length: Double
    func path(in r: CGRect) -> Path {
        let stepLength = max(1, length)
        var p = Path()
        p.move(to: CGPoint(x: 0, y: r.maxY))
        for x in stride(from: 0.0, through: Double(r.width) + 2, by: 2) {
            p.addLine(to: CGPoint(x: x, y: height + sin(x / stepLength + phase) * height))
        }
        p.addLine(to: CGPoint(x: r.width + 2, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

struct Water: View {
    private struct MotionKey: Hashable {
        var width: CGFloat
        var length: Double
    }

    var level: Double                // 0 a 1
    var color: Color
    var wave = 5.0
    var length = 48.0
    var moving = false
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var scenePhase

    private var active: Bool { moving && !still && !PhotoTour.on && scenePhase == .active }

    var body: some View {
        let safeLength = max(1, length)
        GeometryReader { g in
            let waterHeight = g.size.height * CGFloat(min(1, max(0, level)))
            Group {
                if active {
                    MovingWave(color: color, height: wave, length: safeLength, width: g.size.width, waterHeight: waterHeight)
                        .id(MotionKey(width: g.size.width, length: safeLength))
                } else {
                    Wave(phase: 0, height: wave, length: safeLength)
                        .fill(color)
                        .frame(height: waterHeight)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

private struct MovingWave: View {
    var color: Color
    var height: Double
    var length: Double
    var width: CGFloat
    var waterHeight: CGFloat
    @State private var shifting = false

    private var wavelength: CGFloat { CGFloat(2 * .pi * length) }
    private var cycleDuration: Double { (2 * .pi) / 0.8 }

    var body: some View {
        Wave(phase: 0, height: height, length: length)
            .fill(color)
            .frame(width: width + wavelength, height: waterHeight)
            .drawingGroup()
            .offset(x: shifting ? -wavelength : 0)
            .animation(shifting ? .linear(duration: cycleDuration).repeatForever(autoreverses: false) : nil, value: shifting)
            .frame(width: width, height: waterHeight, alignment: .leading)
            .clipped()
            .task {
                guard width > 0 else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                shifting = true
            }
    }
}

/// Faixa do topo, de ponta a ponta, que continua a cor da barra de navegação. Só tem água quando ela mede dinheiro.
struct Band<Content: View>: View {
    var level: Double?
    var color = Color.band
    var water = Color.water
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, side).padding(.top, 4).padding(.bottom, AppMode.envelopes ? 36 : 16)
            .foregroundStyle(.white)
            .background { ZStack { color; if let level { Water(level: level, color: water) } } }
            .clipShape(AppMode.envelopes ? AnyShape(Flap()) : AnyShape(UnevenRoundedRectangle(bottomLeadingRadius: 26, bottomTrailingRadius: 26)))
            .background(alignment: .top) { color.frame(height: 700).offset(y: -699) }      // ao puxar a tela para baixo
            .animation(.smooth(duration: 0.6), value: level)
    }
}

/// Margem lateral de blocos e títulos, igual em todas as telas. Textos pequenos alinham com o conteúdo dos cartões.
let side = 20.0
let inner = 36.0

/// Cartão branco que agrupa linhas fora de uma lista.
/// A aba de um envelope: o fim da faixa no modo Envelopes.
struct Flap: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - 24)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - 24)); p.closeSubpath()
        return p
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background(Color.card, in: .rect(cornerRadius: 22))
            .padding(.horizontal, side)
    }
}

/// Nome pequeno acima de um cartão, com o total à direita quando houver.
struct SmallTitle: View {
    var title: String
    var total = ""
    var body: some View {
        HStack { Text(title).frame(maxWidth: .infinity, alignment: .leading); if !total.isEmpty { Text(total).monospacedDigit() } }
            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.soft)
            .padding(.horizontal, inner).padding(.top, 16).padding(.bottom, 6)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
}

/// Título de um grupo de linhas, com o total à direita quando houver.
struct GroupTitle: View {
    var title: String
    var total: String?
    var hidden = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            if hidden {
                Text(hiddenText).accessibilityLabel(hiddenSpoken)
            } else if let total {
                Text(total).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .font(.title3.weight(.bold)).foregroundStyle(Color.primary).textCase(nil)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// Linha de uma lista que parece parte de um `Card`: dá para deslizar o dedo nela, o que um `Card` não permite.
    func listCard(first: Bool, last: Bool) -> some View {
        padding(.top, first ? 4 : 0).padding(.bottom, last ? 4 : 0)
            .background(Color.card, in: UnevenRoundedRectangle(topLeadingRadius: first ? 22 : 0, bottomLeadingRadius: last ? 22 : 0, bottomTrailingRadius: last ? 22 : 0, topTrailingRadius: first ? 22 : 0))
            .padding(.horizontal, side).listPiece()
    }
    /// Linha de lista de ponta a ponta, sem margem nem traço.
    func listPiece() -> some View { listRowInsets(EdgeInsets()).listRowBackground(Color.page).listRowSeparator(.hidden) }
    /// Barra de navegação na cor da faixa, com texto claro.
    func bandBar(_ color: Color = .band) -> some View {
        toolbarBackground(color, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
    /// Faixa escura atrás do relógio, nas telas sem barra de navegação.
    func bandStrip() -> some View { overlay(alignment: .top) { Color.band.frame(height: 0).background(Color.band, ignoresSafeAreaEdges: .top) } }
    /// Fundo claro de petróleo e a margem do app nas listas e formulários.
    func pageBackground() -> some View { contentMargins(.horizontal, side, for: .scrollContent).scrollContentBackground(.hidden).background(Color.page) }
}

extension ToolbarItemPlacement {
    /// Botão do topo que nunca vai para o menu. As fotos usam o Xcode 26, que ainda não tem esse lugar.
    #if FOTOS26
    static var pinned: ToolbarItemPlacement { .topBarTrailing }
    #else
    static var pinned: ToolbarItemPlacement { .topBarPinnedTrailing }
    #endif
}

struct HeroButton: View {
    var title: String
    var filled = true
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).fontWeight(.bold).foregroundStyle(filled ? Color.band : .white)
                .padding(.horizontal, 20).frame(minHeight: 48)
                .background(filled ? Color.white : Color.black.opacity(0.25), in: .capsule)
        }
        .buttonStyle(.plain)
    }
}

/// Linha simples: nome e detalhe em uma linha cada, e um valor.
struct Row<Icon: View>: View {
    var title: String
    var detail = ""
    var value = ""
    var valueColor = Color.primary
    var detailColor = Color.soft
    var detailSpoken: String?
    var valueSpoken: String?
    @ViewBuilder var icon: Icon
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        HStack(spacing: 12) {
            icon
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).fontWeight(.medium)
                    if !detail.isEmpty {
                        Text(detail).font(.subheadline).foregroundStyle(detailColor)
                            .accessibilityLabel(detailSpoken ?? detail)
                    }
                }
                .lineLimit(size.isAccessibilitySize ? nil : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !value.isEmpty {
                    Text(value).fontWeight(.semibold).monospacedDigit().foregroundStyle(valueColor).lineLimit(1).fixedSize()
                        .accessibilityLabel(valueSpoken ?? value)
                }
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct TxRow: View {
    @Environment(AppModel.self) private var model
    var tx: Tx
    var line: Line?                  // quando a linha é uma parcela
    var detail: String?
    var value: Int?

    static func title(_ kind: TxKind) -> String {
        switch kind {
        case .expense: "Gasto"
        case .income: "Renda"
        case .transfer: "Transferência"
        case .refund: "Estorno"
        case .start: "Saldo inicial"
        case .adjust: "Ajuste"
        }
    }

    private var amount: Int {
        if let value { return value }
        let debt = model.budget.isCard(tx.acc) && (tx.kind == .start || tx.kind == .adjust)
        return tx.kind == .expense || tx.kind == .transfer || debt ? -tx.v : tx.v
    }
    private var subtitle: String {
        if let detail { return detail }
        var p = [model.accountTag(tx.acc)]
        if tx.kind == .transfer { p.append("para \(model.accountTag(tx.to))") }
        if tx.isPurchase { p.append(tx.isSplit ? "\(tx.split!.count) potes" : model.potName(tx.cat)) }
        if tx.share > 0 { p.append("\(tx.who.isEmpty ? "outra pessoa" : tx.who) paga \(reais(tx.share))") }
        if tx.payback != nil { p.append("devolução") }
        if tx.n > 1 { p.append("\(tx.n)x") }
        if !tx.note.isEmpty { p.append(tx.note) }
        return p.joined(separator: ", ")
    }

    private var mark: (symbol: String, color: Color) {
        switch tx.kind {
        case .expense, .refund:
            if line == nil && tx.isSplit { return ("arrow.triangle.branch", .potOrange) }
            let key = line?.cat ?? tx.cat ?? noCategory
            return (model.symbol(key), model.color(key))
        case .income: return ("arrow.down.left", .good)
        case .transfer: return (model.budget.isCard(tx.to) ? "creditcard.fill" : "arrow.left.arrow.right", .potIndigo)
        case .start: return ("flag.fill", .potGray)
        case .adjust: return ("slider.horizontal.3", .potGray)
        }
    }

    var body: some View {
        let name = tx.desc.isEmpty ? (tx.isPurchase ? model.potName(line?.cat ?? tx.cat) : Self.title(tx.kind)) : tx.desc
        Row(title: name, detail: subtitle, value: (tx.kind == .income ? "+" : "") + num(amount), valueColor: tx.kind == .income ? .good : .primary) {
            Seal(symbol: mark.symbol, color: mark.color)
        }
    }
}

// ---------- campos ----------
/// Campo de dinheiro em centavos. Aceita "1.234,56" e "12.50". O nome nunca é cortado.
struct AmountField: View {
    var title: String
    var symbol: String?
    @Binding var value: Int
    var focus: FieldFocus?
    var body: some View { FieldLine(title: title, symbol: symbol) { MoneyInput(title: title, value: $value, focus: focus) } }
}

/// Para uma tela poder abrir o teclado em um campo certo.
struct FieldFocus { var state: FocusState<String?>.Binding; var id: String }

/// Fecha o teclado, qualquer que seja o campo aberto.
@MainActor func hideKeyboard() { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }

/// Só o campo do valor. Os números entram pelos centavos, como em Registrar: 4000 é 40,00.
struct MoneyInput: View {
    var title: String
    @Binding var value: Int
    var focus: FieldFocus?
    @State private var text = ""

    var body: some View {
        if let focus { field.focused(focus.state, equals: focus.id) } else { field }
    }
    private var field: some View {
        TextField("0,00", text: $text).keyboardType(.numberPad).monospacedDigit().accessibilityLabel(title)
            .onAppear { text = show(value) }
            .onChange(of: text) { _, new in
                let v = read(new)
                if v != value { value = v }
                if show(v) != new { text = show(v) }
            }
            .onChange(of: value) { _, new in if read(text) != new { text = show(new) } }
    }
    private func show(_ v: Int) -> String { v == 0 ? "" : num(v) }
    private func read(_ s: String) -> Int {
        let v = Int(String(s.filter { ("0"..."9").contains($0) }.drop { $0 == "0" }.prefix(12))) ?? 0
        return s.contains("-") || s.contains("−") ? -v : v
    }
}

/// Nome à esquerda, inteiro, e o campo à direita com o espaço que sobra.
struct FieldLine<Field: View>: View {
    var title: String
    var symbol: String?
    @ViewBuilder var field: Field
    var body: some View {
        HStack(spacing: 12) {
            FieldLabel(title: title, symbol: symbol).layoutPriority(1)
            field.multilineTextAlignment(.trailing).frame(minWidth: 96, maxWidth: .infinity, alignment: .trailing)
        }
    }
}

struct IntField: View {
    var title: String
    var symbol: String?
    @Binding var value: Int?
    var prompt = "0"
    var body: some View {
        FieldLine(title: title, symbol: symbol) { TextField(prompt, value: $value, format: .number.grouping(.never)).keyboardType(.numberPad).accessibilityLabel(title) }
    }
}

struct TextRow: View {
    var title: String
    var symbol: String?
    @Binding var text: String
    var prompt = "Opcional"
    var body: some View {
        FieldLine(title: title, symbol: symbol) { TextField(prompt, text: $text).accessibilityLabel(title) }
    }
}

struct DateRow: View {
    var title: String
    var symbol: String?
    @Binding var date: String
    var body: some View {
        DatePicker(selection: Binding { Dates.date(date) } set: { date = Dates.from($0) }, in: Dates.date("2000-01-01")...Dates.date("2100-12-31"), displayedComponents: .date) { FieldLabel(title: title, symbol: symbol) }
    }
}

/// Potes pré-agrupados por grupo (visíveis e ocultos) para evitar reordenar `catList` em cada linha.
struct PotGroups: Sendable {
    struct GroupSection: Identifiable, Sendable {
        var name: String
        var pots: [Pot]
        var id: String { name }
    }

    var sections: [GroupSection]

    init(budget: Budget) {
        let allCats = budget.catList
        var groupOrder: [String] = []
        var seenGroups: Set<String> = []
        for g in budget.groups where seenGroups.insert(g).inserted { groupOrder.append(g) }
        var byGroup: [String: [Pot]] = [:]
        for c in allCats {
            if seenGroups.insert(c.group).inserted { groupOrder.append(c.group) }
            byGroup[c.group, default: []].append(c)
        }
        sections = groupOrder.compactMap { g in
            guard let pots = byGroup[g], !pots.isEmpty else { return nil }
            return GroupSection(name: g, pots: pots)
        }
    }

    func visibleSections(including selection: String?) -> [GroupSection] {
        sections.compactMap { section in
            let pots = section.pots.filter { !$0.hidden || $0.id == selection }
            return pots.isEmpty ? nil : GroupSection(name: section.name, pots: pots)
        }
    }
}

struct PotPicker: View {
    @Environment(AppModel.self) private var model
    var title: String
    @Binding var selection: String?
    /// Outro orçamento que não o do app, como na conferência de um arquivo.
    var budget: Budget? = nil
    /// Potes já agrupados para evitar reordenar `catList` em cada linha.
    var groups: PotGroups? = nil
    var body: some View {
        let resolved = groups ?? PotGroups(budget: budget ?? model.budget)
        let sections = resolved.visibleSections(including: selection)
        Picker(title, selection: $selection) {
            Text(AppMode.envelopes ? "Sem envelope" : "Sem pote").tag(String?.none)
            ForEach(sections) { section in
                Section(section.name) {
                    ForEach(section.pots) { Text($0.name).tag(String?.some($0.id)) }
                }
            }
        }
    }
}

struct AccountPicker: View {
    var title: String
    var symbol: String?
    var accounts: [Account]
    @Binding var selection: String
    var body: some View {
        Picker(selection: $selection) {
            if !accounts.contains(where: { $0.id == selection }) { Text("Escolha").tag(selection) }
            ForEach(accounts) { Text($0.isCard ? "Cartão \($0.label)" : $0.label).tag($0.id) }
        } label: { FieldLabel(title: title, symbol: symbol) }
    }
}

// ---------- janelas ----------
/// Confirmação opcional antes de executar a ação principal de um `FormSheet`.
struct ConfirmPrompt {
    var title: String
    var message: String
    var button: String
}

/// Moldura das janelas com formulário: Fechar no alto, confirmar embaixo com o erro logo acima.
struct FormSheet<Content: View>: View {
    var title: String
    var confirm: String? = "Salvar"
    var enabled = true
    var dirty = false
    /// Volta um passo dentro da mesma janela, no lugar de Fechar.
    var back: (() -> Void)?
    /// Quando informado, pede confirmação explícita antes de rodar `action`.
    var confirmPrompt: ConfirmPrompt? = nil
    var action: () throws -> Void
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    @State private var asking = false
    @State private var confirming = false

    var body: some View {
        NavigationStack {
            Form {
                Group { content }.listRowBackground(Color.card)
            }
            .pageBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if let back { Button("Voltar", systemImage: "chevron.backward", action: back) }
                    else {
                        Button(role: .close) { if dirty { asking = true } else { dismiss() } }
                        .confirmationDialog("Descartar o que você digitou?", isPresented: $asking, titleVisibility: .visible) {
                            Button("Descartar", role: .destructive) { dismiss() }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { if let confirm { SaveBar(title: confirm, enabled: enabled, error: error, action: submit) } }
            .alert(confirmPrompt?.title ?? "", isPresented: $confirming) {
                Button(confirmPrompt?.button ?? "Confirmar") { runAction() }
                Button("Voltar e conferir", role: .cancel) {}
            } message: {
                Text(confirmPrompt?.message ?? "")
            }
        }
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(dirty)
        .sensoryFeedback(.error, trigger: error) { $1 != nil }
    }

    private func submit() {
        if confirmPrompt != nil { confirming = true } else { runAction() }
    }

    private func runAction() {
        error = nil
        do { try action(); dismiss() } catch let e as Invalid { withAnimation { error = e.message } } catch { self.error = "Não foi possível salvar." }
    }
}

/// Texto de ajuda com altura automática no rodapé de uma seção.
struct Hint: View {
    var text: String
    var alert = false
    init(_ text: String, alert: Bool = false) { self.text = text; self.alert = alert }
    var body: some View { Text(text).foregroundStyle(alert ? Color.miss : Color.soft) }
}
