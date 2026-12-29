import AlexmoneyCore
import SwiftUI

/// A onda discreta no pé da faixa.
struct Wave: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: r.maxY))
        for x in stride(from: 0.0, through: Double(r.width) + 4, by: 4) { p.addLine(to: CGPoint(x: x, y: 5 + sin(x / 60) * 5)) }
        p.addLine(to: CGPoint(x: r.width + 4, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

struct Stat: Identifiable {
    var title: String
    var value: Int
    var id: String { title }
}

/// Faixa petróleo do topo: título, ações, o valor principal e os outros ao lado.
struct Band<Title: View, Actions: View>: View {
    var main: Stat
    var others: [Stat]
    @ViewBuilder var title: Title
    @ViewBuilder var actions: Actions
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { title; Spacer(); actions }
            HStack(alignment: .bottom, spacing: 26) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(main.title).font(.system(size: 11)).opacity(0.85)
                    big(main.value).lineLimit(1).minimumScaleFactor(0.6)
                }
                Spacer(minLength: 0)
                ForEach(others) { s in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.title).font(.system(size: 11)).opacity(0.85)
                        Text(reais(s.value)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 26)
        .background {
            ZStack(alignment: .bottom) { Color.band; Wave().fill(Color.water).frame(height: 24) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
    private func big(_ v: Int) -> Text {
        let t = num(abs(v)), small = Font.system(size: 17, weight: .semibold)
        return (Text(v < 0 ? "-R$ " : "R$ ").font(small) + Text(t.dropLast(3)) + Text(t.suffix(3)).font(small))
            .font(.system(size: 32, weight: .heavy)).monospacedDigit()
    }
}

/// Botão claro sobre a faixa.
struct BandButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.band)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Color.white.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 7))
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }.background(Color.card).clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct Seal: View {
    var symbol: String
    var color: Color
    var body: some View {
        Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
            .frame(width: 26, height: 26).background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
    }
}

/// As iniciais do banco na cor dele.
struct BankMark: View {
    var name: String
    var body: some View {
        Text(String(name.prefix(2))).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            .frame(width: 26, height: 26).background(bankColor(name), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
    }
}

/// Valor em reais que se grava ao apertar Enter ou sair do campo.
struct MoneyField: View {
    var value: Int
    var save: (Int) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        TextField("0,00", text: $text)
            .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).monospacedDigit().focused($focused)
            .onAppear { text = num(value) }
            .onChange(of: value) { v in text = num(v) }
            .onChange(of: focused) { on in if !on { commit() } }
            .onSubmit(commit)
            .onDisappear(perform: commit)
    }
    private func commit() {
        let typed = text.trimmingCharacters(in: .whitespaces)
        if let v = typed.isEmpty ? 0 : Importer.money(typed), v >= 0 {
            if v != value { save(v) }
            text = num(v)
        } else { text = num(value) }
    }
}
