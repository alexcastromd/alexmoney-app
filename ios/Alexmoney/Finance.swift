import AlexmoneyCore
import SwiftUI

// Peças com cara de finanças: valor grande, cartão, linhas com ícone e o botão de salvar.

/// Altura da água de um bloco: quanto a parte é do total, sem nunca encher nem secar de vez.
func waterLevel(_ part: Int, of total: Int) -> Double {
    let share = total > 0 ? Double(part) / Double(total) : 0
    return 0.08 + 0.6 * min(1, max(0, share))
}

// ---------- valor ----------
/// Valor digitado como na maquininha: os números entram pelos centavos.
struct CentsField: View {
    var title: String
    @Binding var value: Int
    var focus: FocusState<Bool>.Binding
    @State private var digits = ""

    var body: some View {
        ZStack {
            // O campo fica invisível: só guarda os números, com o cursor sempre no fim.
            TextField("", text: $digits).keyboardType(.numberPad).focused(focus)
                .foregroundStyle(.clear).tint(.clear).opacity(0.02).allowsHitTesting(false)
            HStack(alignment: .center, spacing: 6) {
                Text("R$").font(.title2.weight(.semibold)).opacity(0.8)
                Text(num(value)).font(.system(size: 54, weight: .bold)).monospacedDigit().contentTransition(.numericText(value: Double(value)))
                if focus.wrappedValue { Capsule().frame(width: 3, height: 44).phaseAnimator([1.0, 0.1]) { $0.opacity($1) } animation: { _ in .easeInOut(duration: 0.5) } }
            }
            .lineLimit(1).minimumScaleFactor(0.4)
        }
        .frame(maxWidth: .infinity, minHeight: 68)
        .contentShape(.rect)
        .onTapGesture { focus.wrappedValue = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title).accessibilityValue(reais(value)).accessibilityHint("Toque para digitar")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { focus.wrappedValue = true }
        .onAppear { digits = text(value) }
        .onChange(of: digits) { _, new in
            let clean = String(new.filter { ("0"..."9").contains($0) }.drop { $0 == "0" }.prefix(12)), v = Int(clean) ?? 0
            if clean != new { digits = clean }
            if v != value { value = v }
        }
        .onChange(of: value) { _, new in if (Int(digits) ?? 0) != new { digits = text(new) } }
    }
    private func text(_ v: Int) -> String { v == 0 ? "" : String(v) }
}

/// Bloco de cor no alto de um formulário. Só tem água quando ela mede dinheiro.
struct Panel<Content: View>: View {
    var color = Color.band
    var water = Color.water
    var level: Double?
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .padding(20)
            .foregroundStyle(.white)
            .background { ZStack { color; if let level { Water(level: level, color: water) } } }
            .clipShape(.rect(cornerRadius: 26))
            .animation(.smooth(duration: 0.5), value: level)
            .heroRow()
    }
}

/// Bloco com um valor para digitar.
struct AmountPanel: View {
    var title: String
    @Binding var value: Int
    var note = ""
    var color = Color.band
    var water = Color.water
    var level: Double?
    @FocusState private var focused: Bool
    var body: some View {
        Panel(color: color, water: water, level: level) {
            VStack(spacing: 4) {
                Text(title).font(.subheadline.weight(.medium))
                CentsField(title: title, value: $value, focus: $focused)
                if !note.isEmpty { Text(note).font(.subheadline).monospacedDigit().multilineTextAlignment(.center) }
            }
        }
    }
}

/// Bloco com um valor só para ler.
struct TotalPanel: View {
    var title: String
    var value: Int
    var note = ""
    var color = Color.band
    var water = Color.water
    var level: Double?
    var body: some View {
        Panel(color: color, water: water, level: level) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium))
                Money(value: value)
                if !note.isEmpty { Text(note).font(.subheadline).monospacedDigit() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}

extension View {
    /// Linha de lista sem fundo nem margem, para blocos de cor.
    func heroRow() -> some View { listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden) }
}

// ---------- contas e cartões ----------
/// O cartão desenhado na cor do banco.
struct PlasticCard: View {
    var name: String
    var close: Int?
    var due: Int?
    var caption = ""
    var value: Int?
    var body: some View {
        let colors = CardColor.of(name)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(name.isEmpty ? "Seu cartão" : name).font(.title3.weight(.bold)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "wave.3.right").font(.title3).accessibilityHidden(true)
            }
            Spacer(minLength: 12)
            chip
            Spacer(minLength: 12)
            if let value {
                Text(caption).font(.footnote)
                Text(reais(value)).font(.title2.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            }
            HStack {
                Text(close.map { "Fecha dia \($0)" } ?? "Fechamento").frame(maxWidth: .infinity, alignment: .leading)
                Text(due.map { "Vence dia \($0)" } ?? "Vencimento")
            }
            .font(.footnote.weight(.medium)).padding(.top, 6)
        }
        .foregroundStyle(.white).padding(20)
        .frame(maxWidth: .infinity, minHeight: 200)
        .background(LinearGradient(colors: [colors.0, colors.1], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(.rect(cornerRadius: 22)).contentShape(.rect(cornerRadius: 22))
        .animation(.smooth, value: name)
        .accessibilityElement(children: .combine)
    }
    private var chip: some View {
        RoundedRectangle(cornerRadius: 7)
            .fill(LinearGradient(colors: [Color(hex: 0xF0DCA4), Color(hex: 0xBF9A52)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 42, height: 32)
            .overlay {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: 11)); p.addLine(to: CGPoint(x: 42, y: 11))
                    p.move(to: CGPoint(x: 0, y: 21)); p.addLine(to: CGPoint(x: 42, y: 21))
                    p.move(to: CGPoint(x: 21, y: 0)); p.addLine(to: CGPoint(x: 21, y: 32))
                }
                .stroke(Color.black.opacity(0.22), lineWidth: 1)
            }
            .accessibilityHidden(true)
    }
}

/// Ícone de uma conta: um cartãozinho ou o banco, na cor dele.
struct AccountIcon: View {
    var account: Account
    var body: some View {
        let colors = CardColor.of(account.name)
        Group {
            if account.isCard {
                RoundedRectangle(cornerRadius: 5).fill(colors.0).strokeBorder(.white.opacity(0.35), lineWidth: 1).frame(width: 34, height: 24)
                    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.55)).frame(height: 4).padding(.top, 5) }
            } else {
                Image(systemName: account.name == BankPicker.wallet ? "wallet.bifold.fill" : "building.columns.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 34, height: 34).background(colors.0, in: .rect(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.35), lineWidth: 1) }
            }
        }
        .frame(width: 34).accessibilityHidden(true)
    }
}

extension Account {
    /// O nome como aparece nas telas: "Nubank conta" é só "Nubank".
    var label: String { isCard ? name : BankPicker.short(name) }
}

/// As iniciais do banco na cor dele. A carteira tem o próprio desenho.
struct BankMark: View {
    var name: String
    var side = 46.0
    var body: some View {
        Group {
            if name == BankPicker.wallet { Image(systemName: "wallet.bifold.fill") } else if name.isEmpty { Image(systemName: "building.columns.fill") } else { Text(initials) }
        }
        .font(.system(size: side * 0.4, weight: .bold)).foregroundStyle(.white)
        .frame(width: side, height: side).background(CardColor.of(name).0, in: .rect(cornerRadius: side * 0.3)).accessibilityHidden(true)
    }
    /// "Banco do Brasil" é BB, "Nubank" é Nu.
    private var initials: String {
        let words = name.split(separator: " ").filter { $0.count > 2 }
        return words.count > 1 ? words.prefix(2).map { String($0.prefix(1)) }.joined() : String(name.prefix(2))
    }
}

/// Fundo de uma conta: claro, com água na cor do banco. O cartão de crédito é escuro e tem chip.
struct AccountBackground: View {
    var name: String
    var wave = 22.0
    var body: some View {
        let color = CardColor.of(name).0
        ZStack(alignment: .bottom) {
            Color.card
            color.opacity(0.1)
            Wave(phase: 0, height: wave / 5, length: wave * 1.6).fill(color.opacity(0.35)).frame(height: wave)
            Wave(phase: 2.4, height: wave / 5, length: wave * 2).fill(color).frame(height: wave * 0.6)
        }
        .accessibilityHidden(true)
    }
}

/// Uma conta em um quadradinho da tela Contas.
struct AccountTile: View {
    var name: String
    var value: Int
    var note = ""
    var alert = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) { BankMark(name: name, side: 30); Text(name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75) }
            VStack(alignment: .leading, spacing: 0) {
                Text(num(value)).font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(value < 0 ? Color.miss : Color.primary)
                if !note.isEmpty { Text(note).font(.caption).foregroundStyle(alert ? Color.miss : Color.soft) }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 26)
        .frame(maxWidth: .infinity, minHeight: 116, alignment: .leading)
        .background { AccountBackground(name: name) }
        .clipShape(.rect(cornerRadius: 20)).contentShape(.rect(cornerRadius: 20))
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue([reais(value), note].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

/// A conta em destaque, no alto da tela dela e dos formulários. Dentro, o valor para ler ou para digitar.
struct AccountPanel<Value: View>: View {
    var name: String
    var caption = ""
    var note = ""
    @ViewBuilder var value: Value
    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 10) { BankMark(name: name, side: 38); Text(name.isEmpty ? "Sua conta" : name).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7) }.padding(.bottom, 8)
            if !caption.isEmpty { Text(caption).font(.subheadline).foregroundStyle(Color.soft) }
            value
            if !note.isEmpty { Text(note).font(.subheadline).monospacedDigit().foregroundStyle(Color.soft).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 46)
        .background { AccountBackground(name: name, wave: 34) }
        .clipShape(.rect(cornerRadius: 26))
        .animation(.smooth, value: name)
        .heroRow()
    }
}

/// O mesmo destaque, com o valor para digitar.
struct AccountAmount: View {
    var name: String
    var caption: String
    @Binding var value: Int
    var note = ""
    @FocusState private var focused: Bool
    var body: some View { AccountPanel(name: name, caption: caption, note: note) { CentsField(title: "\(caption), \(name)", value: $value, focus: $focused) } }
}

/// Os bancos em quadrados, com as iniciais na cor de cada um.
struct BankGrid: View {
    var pick: (String) -> Void
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: size.isAccessibilitySize ? 2 : 3), spacing: 12) {
            ForEach(BankPicker.shared + ["PagBank", "XP", BankPicker.wallet], id: \.self) { bank in
                tile(bank) {
                    BankMark(name: bank)
                } action: { pick(bank) }
            }
            tile("Outro") {
                Image(systemName: "plus").font(.headline.weight(.bold)).foregroundStyle(Color.brand).frame(width: 46, height: 46).background(Color.act.opacity(0.1), in: .rect(cornerRadius: 14))
            } action: { pick("") }
        }
    }
    private func tile(_ title: String, @ViewBuilder icon: () -> some View, action: @escaping () -> Void) -> some View {
        let mark = icon()
        return Button(action: action) {
            VStack(spacing: 8) {
                mark.accessibilityHidden(true)
                Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Color.primary).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            }
            .padding(8).frame(maxWidth: .infinity, minHeight: 108).background(Color.card, in: .rect(cornerRadius: 20)).contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }
}

/// Bancos mais comuns no Brasil, todos à vista.
struct BankPicker: View {
    var card: Bool
    /// O que está escolhido agora, nos formulários de uma conta só.
    var chosen = ""
    /// Contas e cartões que já existem: o nome não pode repetir.
    var taken: Set<String>
    /// Bancos que a pessoa já usa vêm antes.
    var first: Set<String> = []
    var pick: (String) -> Void

    static let shared = ["Nubank", "Itaú", "Bradesco", "Caixa", "Banco do Brasil", "Santander", "Inter", "C6", "Mercado Pago", "PicPay", "Sicoob", "Sicredi"]
    static func names(card: Bool) -> [String] { shared + (card ? ["XP"] : ["PagBank", wallet]) }
    static let wallet = "Carteira"
    /// O nome da conta diz que é conta, para não se confundir com o cartão do mesmo banco.
    static func title(_ bank: String, card: Bool) -> String {
        let q = Importer.plain(bank)
        return card || ["carteira", "dinheiro", "poupanca", "cofre", "conta"].contains { q.contains($0) } ? bank : "\(bank) conta"
    }
    /// "Nubank conta" vira "Nubank" onde a tela já diz que são contas.
    static func short(_ name: String) -> String { name.hasSuffix(" conta") && name != "Minha conta" ? String(name.dropLast(6)) : name }
    static func same(_ a: String, _ b: String) -> Bool { Importer.plain(a) == Importer.plain(b) }

    var body: some View {
        let all = Self.names(card: card)
        NamePicker(items: (all.filter { first.contains($0) } + all.filter { !first.contains($0) }).map { .init(id: Self.title($0, card: card), title: $0, color: $0 == Self.wallet ? .potGreen : CardColor.of($0).0) },
                   chosen: chosen, taken: taken, prompt: card ? "Nome do cartão" : "Nome do banco", full: { Self.title($0, card: card) }, pick: pick)
    }
}

/// Nomes prontos para tocar. "Outro" abre um campo ali mesmo, sem trocar de tela.
struct NamePicker: View {
    struct Item: Identifiable { var id: String; var title: String; var color: Color? }
    var items: [Item]
    var chosen = ""
    var taken: Set<String> = []
    var other = "Outro"
    var prompt = "Nome"
    var full: (String) -> String = { $0 }
    var pick: (String) -> Void
    @State private var asking = false
    @State private var typed = ""
    @FocusState private var writing: Bool

    private var name: String { let t = typed.trimmingCharacters(in: .whitespaces); return t.isEmpty ? "" : full(t) }
    private func used(_ name: String) -> Bool { taken.contains { BankPicker.same($0, name) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Flow(spacing: 8) {
                ForEach(items) { item in
                    chip(item.title, on: item.id == chosen, color: item.color, dim: used(item.id)) {
                        if used(item.id) { ask("\(item.title) \(item.title == BankPicker.wallet ? "2" : "PJ")") } else { asking = false; pick(item.id) }
                    }
                }
                if !chosen.isEmpty && !items.contains(where: { $0.id == chosen }) { chip(BankPicker.short(chosen), on: true) { ask(BankPicker.short(chosen)) } }
                chip(other, on: false, symbol: "plus") { ask("") }
            }
            if asking {
                HStack(spacing: 12) {
                    TextField(prompt, text: $typed).textInputAutocapitalization(.words).submitLabel(.done).focused($writing).onSubmit(add).onAppear { writing = true }
                        .padding(.horizontal, 14).frame(minHeight: 44).background(Color.act.opacity(0.1), in: .rect(cornerRadius: 12))
                    Button("Usar", action: add).buttonStyle(.borderless).font(.headline).disabled(name.isEmpty || used(name)).frame(minHeight: 44)
                }
                if used(name) { Hint("Você já tem \(BankPicker.short(name)). Dê outro nome.", alert: true).font(.footnote) }
                else if items.contains(where: { used($0.id) && typed.hasPrefix($0.title) }) { Text("Você já tem esse banco. Como quer chamar esta outra?").font(.footnote).foregroundStyle(Color.soft) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
        .sensoryFeedback(.selection, trigger: chosen)
    }

    private func ask(_ text: String) { typed = text; withAnimation { asking = true }; writing = true }
    private func add() {
        let name = name
        if name.isEmpty || used(name) { return }
        writing = false; asking = false
        pick(name)
    }
    private func chip(_ title: String, on: Bool, color: Color? = nil, symbol: String? = nil, dim: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if on || symbol != nil { Image(systemName: on ? "checkmark" : symbol ?? "").font(.footnote.weight(.bold)) } else if let color { Circle().fill(color).frame(width: 12, height: 12) }
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
            }
            .padding(.horizontal, 14).frame(minHeight: 44)
            .foregroundStyle(on ? Color.onAct : dim ? Color.soft : Color.primary).background(on ? Color.act : Color.act.opacity(dim ? 0.05 : 0.1), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityHint(dim ? "Você já tem. Toque para adicionar outra com outro nome" : "")
    }
}

/// Itens lado a lado, passando para a linha de baixo quando não cabem.
struct Flow: Layout {
    var spacing: Double
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? 320, subviews).size }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, p) in zip(subviews, place(bounds.width, subviews).points) {
            view.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: ProposedViewSize(width: min(bounds.width, view.sizeThatFits(.unspecified).width), height: nil))
        }
    }
    private func place(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, used: CGFloat = 0
        for view in views {
            let s = view.sizeThatFits(.unspecified), w = min(s.width, width)
            if x > 0 && x + w > width { x = 0; y += line + spacing; line = 0 }
            points.append(CGPoint(x: x, y: y))
            used = max(used, x + w); x += w + spacing; line = max(line, s.height)
        }
        return (points, CGSize(width: used, height: y + line))      // a largura usada: a oferecida pode ser infinita
    }
}

/// Opções em uma linha que rola; a escolhida fica à vista.
struct Chips: View {
    struct Item: Identifiable { var id: String; var name: String; var color: Color? }
    var items: [Item]
    var selection: String?
    var pick: (String) -> Void
    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 8) { ForEach(items) { chip($0) } }
            }
            .scrollIndicators(.hidden).contentMargins(.horizontal, 4, for: .scrollContent)
            .onChange(of: selection) { _, id in if let id { withAnimation { scroll.scrollTo(id, anchor: .center) } } }
        }
        .heroRow()
        .sensoryFeedback(.selection, trigger: selection)
    }
    private func chip(_ item: Item) -> some View {
        let on = item.id == selection
        return Button { pick(item.id) } label: {
            HStack(spacing: 8) {
                if let c = item.color { Circle().fill(c).stroke(.white.opacity(0.7), lineWidth: 1).frame(width: 12, height: 12) }
                Text(item.name).font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 16).frame(minHeight: 44)
            .foregroundStyle(on ? Color.onAct : Color.primary).background(on ? Color.act : Color.act.opacity(0.1), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain).id(item.id).accessibilityAddTraits(on ? .isSelected : [])
    }
}

// ---------- linhas ----------
/// Cartão branco com um traço fino entre as linhas.
struct Fields<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        Card {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    row
                    if row.id != rows.last?.id { Divider().padding(.leading, 64).padding(.trailing, 16) }
                }
            }
        }
    }
}

/// Nome de um campo, com ícone à esquerda quando houver.
struct FieldLabel: View {
    var title: String
    var symbol: String?
    var body: some View {
        HStack(spacing: 14) {
            if let symbol { Image(systemName: symbol).foregroundStyle(Color.soft).frame(width: 26).accessibilityHidden(true) }
            Text(title)
        }
    }
}

/// Linha de registro: ícone, nome pequeno em cima e o que foi escolhido embaixo.
struct FieldRow<Icon: View, Content: View, Trailing: View>: View {
    var title: String
    @ViewBuilder var icon: Icon
    @ViewBuilder var content: Content
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 14) {
            icon.frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.footnote).foregroundStyle(Color.soft)
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .cardRow(minHeight: 68)
    }
}

struct FieldIcon: View {
    var symbol: String
    var body: some View { Image(systemName: symbol).font(.title3).foregroundStyle(Color.soft).accessibilityHidden(true) }
}

struct Chevron: View {
    var body: some View { Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(Color.soft).accessibilityHidden(true) }
}

/// Dia do mês em uma grade que abre logo abaixo: todos os dias à vista. São duas linhas da lista, para a de cima não sair do lugar ao abrir.
struct DayField: View {
    var title: String
    var symbol: String?
    @Binding var value: Int?
    var missing = false
    @State private var open = false
    var body: some View {
        Button { hideKeyboard(); withAnimation { open.toggle() } } label: {
            HStack {
                FieldLabel(title: title, symbol: symbol).frame(maxWidth: .infinity, alignment: .leading)
                Text(value.map { "Dia \($0)" } ?? "Escolha").foregroundStyle(missing && value == nil ? Color.miss : value == nil ? Color.soft : Color.brand)
                Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.soft).rotationEffect(.degrees(open ? 180 : 0)).accessibilityHidden(true)
            }
            .frame(minHeight: 32).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(value.map { "Dia \($0)" } ?? "Não escolhido").accessibilityAddTraits(.isButton)
        .listRowSeparator(open ? .hidden : .automatic, edges: .bottom)
        .sensoryFeedback(.selection, trigger: value)
        if open {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(1...31, id: \.self) { d in
                    let on = d == value
                    Button { value = d; withAnimation { open = false } } label: {
                        Text("\(d)").font(.body.weight(on ? .bold : .regular)).monospacedDigit().frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(on ? Color.onAct : Color.primary).background(on ? Color.act : Color.act.opacity(0.08), in: .rect(cornerRadius: 10)).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityLabel("Dia \(d)").accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}

// ---------- salvar ----------
/// Botão de confirmar, de ponta a ponta em uma barra própria, com o erro logo acima dele.
struct SaveBar: View {
    var title: String
    var enabled = true
    var error: String?
    var action: () -> Void
    var body: some View {
        VStack(spacing: 10) {
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(.subheadline.weight(.medium)).foregroundStyle(Color.miss).frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(action: action) { Text(title).font(.headline).frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent).controlSize(.large).disabled(!enabled)
        }
        .bottomBar()
    }
}
extension View {
    /// Barra de baixo com fundo próprio: o texto da tela some atrás dela, sem ficar por baixo do botão.
    func bottomBar() -> some View {
        padding(.horizontal, side).padding(.vertical, 8).frame(maxWidth: .infinity)
            .background(Color.page, ignoresSafeAreaEdges: .bottom)
            .overlay(alignment: .top) { LinearGradient(colors: [Color.page.opacity(0), Color.page], startPoint: .top, endPoint: .bottom).frame(height: 14).offset(y: -14).allowsHitTesting(false) }
    }
}
