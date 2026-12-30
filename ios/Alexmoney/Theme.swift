// [Compartilhado: Potes e Envelopes] Paleta adaptativa por `AppMode`, ícones, cores de cartões e formatação.
import AlexmoneyCore
import SwiftUI

/// Potes (o app de sempre, com dinheiro distribuído) ou Envelopes (plano mensal por limite de gasto).
/// É uma escolha deste aparelho, como a aparência, e também vai na cópia (`Phone.envelopesMode`).
enum AppMode: String, CaseIterable, Sendable {
    case pots, envelopes

    static let key = "modoEnvelopes"
    static var current: AppMode { UserDefaults.standard.bool(forKey: key) ? .envelopes : .pots }
    static var isEnvelopes: Bool { current == .envelopes }

    var title: String { self == .envelopes ? "Envelopes" : "Potes" }
    var summary: String {
        self == .envelopes
            ? "Plano mensal por limite de gasto em cada envelope, reiniciando todo mês."
            : "Distribua o dinheiro que já existe nas contas, com reserva automática de faturas."
    }
    var itemSingular: String { self == .envelopes ? "envelope" : "pote" }
    var itemPlural: String { self == .envelopes ? "envelopes" : "potes" }
    var noItem: String { "Sem \(itemSingular)" }
    var tabTitle: String { self == .envelopes ? "Envelopes" : "Plano" }
    var tabSymbol: String { self == .envelopes ? "envelope.fill" : "drop.fill" }
}

extension Color {
    init(hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
    }
    // Petróleo é a casa dos potes; azul, a dos envelopes. Coral é só o que falta.
    private static func house(_ pots: Color, _ envelopes: Color) -> Color { AppMode.isEnvelopes ? envelopes : pots }
    static var brand: Color { house(adaptive(0x0B6670, 0x5FD0CD), adaptive(0x1456B8, 0x8AB4F8)) }
    static var band: Color { house(Color(hex: 0x0B4A53), Color(hex: 0x0D3B75)) }
    static var water: Color { house(Color(hex: 0x137C83), Color(hex: 0x1D63C9)) }
    static let miss = adaptive(0xB93822, 0xFF9A85)
    static let good = adaptive(0x0A7050, 0x6FDCAE)
    static var page: Color { house(adaptive(0xEEF4F4, 0x071517), adaptive(0xEEF2F9, 0x080F1C)) }
    static var card: Color { house(adaptive(0xFFFFFF, 0x0F2326), adaptive(0xFFFFFF, 0x121C2E)) }
    static var soft: Color { house(adaptive(0x4F686C, 0x94ADAF), adaptive(0x52617A, 0x9AAAC4)) }
    static var act: Color { house(adaptive(0x0B5A64, 0x5FD0CD), adaptive(0x1456B8, 0x8AB4F8)) }
    static var onAct: Color { house(adaptive(0xFFFFFF, 0x06282C), adaptive(0xFFFFFF, 0x07182F)) }

    // Uma cor por pote, as mesmas da versão web.
    static let potRed = Color(hex: 0xE5383B), potOrange = Color(hex: 0xE8720C), potYellow = Color(hex: 0xC98A00), potGreen = Color(hex: 0x2A9D4A)
    static let potMint = Color(hex: 0x0D9488), potCyan = Color(hex: 0x0E87B8), potBlue = Color(hex: 0x1677FF), potIndigo = Color(hex: 0x5856D6)
    static let potPink = Color(hex: 0xE0357A), potBrown = Color(hex: 0x94714D), potGray = Color(hex: 0x7A7D85), potTeal = Color(hex: 0x0F8F8A)
}

/// Ícones e cores. A lista e a sugestão ficam em `PotIcons` (mesmas chaves da versão web).
enum PotIcon {
    typealias Entry = (key: String, symbol: String, color: Color, label: String)
    static let all: [Entry] = PotIcons.all.map(convert)
    static func key(_ id: String, _ p: Pot?) -> String { PotIcons.key(id: id, pot: p) }
    static func find(_ key: String) -> Entry { convert(PotIcons.find(key)) }
    private static func convert(_ spec: PotIconSpec) -> Entry {
        let color: Color
        switch spec.color {
        case .red: color = .potRed
        case .orange: color = .potOrange
        case .yellow: color = .potYellow
        case .green: color = .potGreen
        case .mint: color = .potMint
        case .cyan: color = .potCyan
        case .blue: color = .potBlue
        case .indigo: color = .potIndigo
        case .pink: color = .potPink
        case .brown: color = .potBrown
        case .gray: color = .potGray
        case .teal: color = .potTeal
        }
        return (spec.key, spec.symbol, color, spec.label)
    }
}

enum CardColor {
    private static let known: [([String], UInt32, UInt32)] = [
        (["nubank"], 0x8A2BE2, 0x5B0FA8), (["itau"], 0xC44A00, 0x8A3200), (["inter"], 0xBF5000, 0x853600), (["santander", "bradesco"], 0xE0263C, 0x9C0F2B),
        (["brasil"], 0x1E5BD8, 0x0D2F86), (["caixa"], 0x1674B0, 0x0B4F8A), (["c6", "black", "xp"], 0x3A3A3F, 0x141416),
        (["mercado pago"], 0x1470B8, 0x0B4F8F), (["picpay"], 0x0E7F49, 0x0A5A34), (["pagbank"], 0x14793E, 0x0C5530), (["sicoob"], 0x0A7C74, 0x075450), (["sicredi"], 0x2C7A23, 0x1F5718),
    ]
    /// Cor da água e do fundo de um cartão; texto branco é legível nas duas.
    static func of(_ name: String) -> (Color, Color) {
        let n = Importer.plain(name), hit = known.first { $0.0.contains(where: n.contains) }
        return (Color(hex: hit?.1 ?? 0x0B7A76), Color(hex: hit?.2 ?? 0x07575A))
    }
    /// Cor para desenhar direto sobre o fundo da tela: os bancos quase pretos sumiriam no modo escuro.
    static func ink(_ name: String) -> Color {
        let n = Importer.plain(name)
        return ["c6", "black", "xp"].contains(where: n.contains) ? .primary : of(name).0
    }
}

extension AppModel {
    func color(_ key: String) -> Color {
        if let c = cardId(key) { return CardColor.of(accountName(c)).0 }
        return key == noCategory ? .potGray : PotIcon.find(PotIcon.key(key, budget.cats[key])).color
    }
    func symbol(_ key: String) -> String {
        if cardId(key) != nil { return "creditcard.fill" }
        return key == noCategory ? "questionmark" : PotIcon.find(PotIcon.key(key, budget.cats[key])).symbol
    }
}

// ---------- textos ----------
let br = Locale(identifier: "pt_BR")

/// R$ 1.234,56
func reais(_ v: Int) -> String { (Decimal(v) / 100).formatted(.currency(code: "BRL").locale(br)) }
/// 1.234,56
func num(_ v: Int) -> String { (Decimal(v) / 100).formatted(.number.precision(.fractionLength(2)).locale(br)) }
/// 1234,56, para campos de texto
func plainNum(_ v: Int) -> String { (Decimal(v) / 100).formatted(.number.precision(.fractionLength(2)).grouping(.never).locale(br)) }
func percentText(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...2)).locale(br)) }

private let monthNames = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"]
func monthAbbr(_ m: String) -> String { monthNames[min(11, max(0, Dates.monthNumber(m) - 1))] }
func monthShort(_ m: String) -> String { "\(monthAbbr(m))/\(m.dropFirst(2).prefix(2))" }
func monthLong(_ m: String) -> String { Dates.date(m + "-01").formatted(.dateTime.month(.wide).year().locale(br)) }
func dayShort(_ d: String) -> String { "\(Dates.day(d)) \(monthAbbr(d))" }
func dayLong(_ d: String) -> String { Dates.date(d).formatted(.dateTime.weekday(.wide).day().month(.wide).locale(br)) }
func dayNumeric(_ d: String) -> String { Dates.date(d).formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(br)) }
func dayMonth(_ d: String) -> String { "\(pad(Dates.day(d)))/\(pad(Dates.monthNumber(d)))" }
func monthName(_ m: String) -> String { Dates.date(m + "-01").formatted(.dateTime.month(.wide).locale(br)) }

let hiddenText = "••••"
let hiddenSpoken = "valor oculto"
func monthNum(_ m: String) -> String { "\(m.suffix(2))/\(m.prefix(4))" }

extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }
