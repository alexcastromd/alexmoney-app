import AlexmoneyCore
import SwiftUI

/// Selo com o ícone do pote, em forma de jarro.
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

struct PotSeal: View {
    @Environment(AppModel.self) private var model
    var key: String
    var body: some View { Seal(symbol: model.symbol(key), color: model.color(key)) }
}

struct Money: View {
    var value: Int
    var body: some View {
        Text(reais(value))
            .font(.system(.title, design: .rounded, weight: .bold))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            .contentTransition(.numericText(value: Double(value)))
    }
}

/// Água com onda, usada no cartão do topo e no pote grande.
struct Wave: Shape {
    var phase: Double
    var height = 5.0
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: r.maxY))
        for x in stride(from: 0, through: r.width + 4, by: 4) {
            p.addLine(to: CGPoint(x: x, y: height + sin(x / 48 + phase) * height))
        }
        p.addLine(to: CGPoint(x: r.width + 4, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

struct Water: View {
    var level: Double                // 0 a 1
    var color: Color
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        GeometryReader { g in
            TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { t in
                Wave(phase: still ? 0 : t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000 * .pi) * 0.8)
                    .fill(color)
            }
            .frame(height: g.size.height * min(1, max(0, level)))
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

/// Cartão do topo de cada tela: conteúdo branco sobre a água.
struct Hero<Content: View>: View {
    var level = 0.15
    var band = Color.band
    var water = Color.water
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .foregroundStyle(.white)
            .background { Water(level: level, color: water).background(band) }
            .clipShape(.rect(cornerRadius: 26))
            .animation(.smooth(duration: 0.6), value: level)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

struct HeroButton: View {
    var title: String
    var filled = true
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).fontWeight(.bold).foregroundStyle(filled ? Color.band : .white)
                .padding(.horizontal, 18).frame(minHeight: 44)
                .background(filled ? Color.white : Color.black.opacity(0.25), in: .capsule)
        }
        .buttonStyle(.plain)
    }
}

/// Linha simples: ícone, nome, detalhe e valor.
struct Row<Icon: View>: View {
    var title: String
    var detail = ""
    var value = ""
    var valueColor = Color.primary
    @ViewBuilder var icon: Icon
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        HStack(spacing: 12) {
            icon
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).fontWeight(.medium)
                    if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !value.isEmpty { Text(value).fontWeight(.semibold).monospacedDigit().foregroundStyle(valueColor) }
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
        var p = [model.accountName(tx.acc)]
        if tx.kind == .transfer { p.append("para \(model.accountName(tx.to))") }
        if tx.isPurchase { p.append(tx.isSplit ? "\(tx.split!.count) potes" : model.potName(tx.cat)) }
        if tx.n > 1 { p.append("\(tx.n)x") }
        return p.joined(separator: ", ")
    }

    var body: some View {
        let name = tx.desc.isEmpty ? (tx.isPurchase ? model.potName(line?.cat ?? tx.cat) : Self.title(tx.kind)) : tx.desc
        Row(title: name, detail: subtitle, value: (tx.kind == .income ? "+" : "") + num(amount), valueColor: tx.kind == .income ? .good : .primary) {
            switch tx.kind {
            case .expense, .refund: PotSeal(key: line?.cat ?? tx.split?.first?.cat ?? tx.cat ?? noCategory)
            case .income: Seal(symbol: "arrow.down", color: .mint)
            case .transfer: Seal(symbol: "arrow.left.arrow.right", color: .blue)
            case .start: Seal(symbol: "building.columns.fill", color: .gray)
            case .adjust: Seal(symbol: "checkmark", color: .gray)
            }
        }
    }
}

// ---------- campos ----------
/// Campo de dinheiro em centavos. Aceita "1.234,56" e "12.50".
struct AmountField: View {
    var title: String
    @Binding var value: Int
    var large = false
    @State private var text = ""

    var body: some View {
        Group {
            if large {
                VStack(spacing: 2) {
                    Text(title).font(.subheadline).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("R$").font(.title2.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
                        field.font(.system(size: 44, weight: .bold, design: .rounded)).minimumScaleFactor(0.5).fixedSize(horizontal: text.count < 11, vertical: false)
                    }
                }
                .frame(maxWidth: .infinity)
            } else {
                LabeledContent(title) { field.multilineTextAlignment(.trailing) }
            }
        }
        .onAppear { text = value == 0 ? "" : plainNum(value) }
        .onChange(of: text) { _, new in value = Importer.money(new) ?? 0 }
        .onChange(of: value) { _, new in if (Importer.money(text) ?? 0) != new { text = new == 0 ? "" : plainNum(new) } }
    }

    private var field: some View {
        TextField("0,00", text: $text).keyboardType(.decimalPad).monospacedDigit().accessibilityLabel(title)
    }
}

struct IntField: View {
    var title: String
    @Binding var value: Int?
    var prompt = "0"
    var body: some View {
        LabeledContent(title) {
            TextField(prompt, value: $value, format: .number.grouping(.never)).keyboardType(.numberPad).multilineTextAlignment(.trailing).accessibilityLabel(title)
        }
    }
}

struct TextRow: View {
    var title: String
    @Binding var text: String
    var prompt = "Opcional"
    var body: some View {
        LabeledContent(title) { TextField(prompt, text: $text).multilineTextAlignment(.trailing).accessibilityLabel(title) }
    }
}

struct DateRow: View {
    var title: String
    @Binding var date: String
    var body: some View {
        DatePicker(title, selection: Binding { Dates.date(date) } set: { date = Dates.from($0) }, in: Dates.date("2000-01-01")...Dates.date("2100-12-31"), displayedComponents: .date)
    }
}

struct PotPicker: View {
    @Environment(AppModel.self) private var model
    var title: String
    @Binding var selection: String?
    var body: some View {
        Picker(title, selection: $selection) {
            Text("Sem pote").tag(String?.none)
            ForEach(model.budget.groupList, id: \.self) { g in
                let pots = model.budget.catList.filter { $0.group == g && (!$0.hidden || $0.id == selection) }
                if !pots.isEmpty { Section(g) { ForEach(pots) { Text($0.name).tag(String?.some($0.id)) } } }
            }
        }
    }
}

struct AccountPicker: View {
    var title: String
    var accounts: [Account]
    @Binding var selection: String
    var body: some View {
        Picker(title, selection: $selection) {
            if !accounts.contains(where: { $0.id == selection }) { Text("Escolha").tag(selection) }
            ForEach(accounts) { Text($0.name).tag($0.id) }
        }
    }
}

// ---------- janelas ----------
/// Moldura das janelas com formulário: Fechar à esquerda, confirmar à direita, erro no alto.
struct FormSheet<Content: View>: View {
    var title: String
    var confirm: String? = "Salvar"
    var enabled = true
    var dirty = false
    var action: () throws -> Void
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    @State private var asking = false

    var body: some View {
        NavigationStack {
            Form {
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.miss)
                }
                content
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { if dirty { asking = true } else { dismiss() } }
                        .confirmationDialog("Descartar o que você digitou?", isPresented: $asking, titleVisibility: .visible) {
                            Button("Descartar", role: .destructive) { dismiss() }
                        }
                }
                if let confirm {
                    ToolbarItem(placement: .confirmationAction) { Button(confirm, action: submit).buttonStyle(.glassProminent).disabled(!enabled) }
                }
            }
        }
        .interactiveDismissDisabled(dirty)
        .sensoryFeedback(.error, trigger: error) { $1 != nil }
    }

    private func submit() {
        do { try action(); dismiss() } catch let e as Invalid { withAnimation { error = e.message } } catch { self.error = "Não foi possível salvar." }
    }
}

/// Texto de ajuda com altura automática no rodapé de uma seção.
struct Hint: View {
    var text: String
    var alert = false
    init(_ text: String, alert: Bool = false) { self.text = text; self.alert = alert }
    var body: some View { Text(text).foregroundStyle(alert ? AnyShapeStyle(Color.miss) : AnyShapeStyle(.secondary)) }
}
