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

/// Bloco de cor no alto de um formulário, com a mesma água das outras telas.
struct Panel<Content: View>: View {
    var color = Color.band
    var water = Color.water
    var level = 0.3
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .padding(20)
            .foregroundStyle(.white)
            .background { Water(level: level, color: water).background(color) }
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
    var level = 0.3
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
    var level = 0.3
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
        .background { Water(level: 0.52, color: colors.0, wave: 11, length: 70, moving: false).background(colors.1) }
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
                Image(systemName: "building.columns.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 34, height: 34).background(colors.0, in: .rect(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.35), lineWidth: 1) }
            }
        }
        .frame(width: 34).accessibilityHidden(true)
    }
}

/// Bancos comuns: um toque preenche o nome e a cor.
struct BankChips: View {
    @Binding var name: String
    private static let banks = ["Nubank", "Itaú", "Inter", "Santander", "Bradesco", "Banco do Brasil", "Caixa", "C6"]
    var body: some View {
        Chips(items: Self.banks.map { .init(id: $0, name: $0, color: CardColor.of($0).0) }, selection: name) { name = $0 }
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

/// Dia do mês escolhido em uma lista: não dá para errar o número.
struct DayField: View {
    var title: String
    var symbol: String?
    @Binding var value: Int?
    var body: some View {
        Picker(selection: $value) {
            Text("Escolha").tag(Int?.none)
            ForEach(1...31, id: \.self) { Text("Dia \($0)").tag(Int?.some($0)) }
        } label: { FieldLabel(title: title, symbol: symbol) }
    }
}

// ---------- salvar ----------
/// Botão de confirmar, embaixo e à direita, com o erro logo acima dele.
struct SaveBar: View {
    var title: String
    var enabled = true
    var error: String?
    var action: () -> Void
    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(.subheadline.weight(.medium)).foregroundStyle(Color.miss)
                    .padding(.horizontal, 16).padding(.vertical, 12).background(Color.card, in: .rect(cornerRadius: 16)).shadow(color: .black.opacity(0.15), radius: 8, y: 2)
            }
            Button(action: action) { Label(title, systemImage: "checkmark.circle.fill").font(.headline).padding(.horizontal, 6) }
                .buttonStyle(.glassProminent).controlSize(.large).disabled(!enabled)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal, 20).padding(.vertical, 10)
    }
}
