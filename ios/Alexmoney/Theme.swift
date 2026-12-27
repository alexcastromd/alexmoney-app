import AlexmoneyCore
import SwiftUI

extension Color {
    init(hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
    }
    // Petróleo é a casa; coral é só o que falta.
    static let brand = adaptive(0x0B6670, 0x5FD0CD)
    static let band = Color(hex: 0x0B4A53)
    static let water = Color(hex: 0x137C83)
    static let miss = adaptive(0xB93822, 0xFF9A85)
    static let good = adaptive(0x0A7050, 0x6FDCAE)
    static let page = adaptive(0xEEF4F4, 0x071517)
    static let card = adaptive(0xFFFFFF, 0x0F2326)
    static let soft = adaptive(0x4F686C, 0x94ADAF)
    static let act = adaptive(0x0B5A64, 0x5FD0CD)
    static let onAct = adaptive(0xFFFFFF, 0x06282C)

    // Uma cor por pote, as mesmas da versão web.
    static let potRed = Color(hex: 0xE5383B), potOrange = Color(hex: 0xE8720C), potYellow = Color(hex: 0xC98A00), potGreen = Color(hex: 0x2A9D4A)
    static let potMint = Color(hex: 0x0D9488), potCyan = Color(hex: 0x0E87B8), potBlue = Color(hex: 0x1677FF), potIndigo = Color(hex: 0x5856D6)
    static let potPink = Color(hex: 0xE0357A), potBrown = Color(hex: 0x94714D), potGray = Color(hex: 0x7A7D85), potTeal = Color(hex: 0x0F8F8A)
}

/// Ícones e cores. As chaves são as mesmas da versão web, para a cópia servir nos dois.
enum PotIcon {
    static let all: [(key: String, symbol: String, color: Color, label: String)] = [
        ("house", "house.fill", .potIndigo, "casa"), ("bolt", "bolt.fill", .potYellow, "raio"), ("box", "shippingbox.fill", .potBrown, "caixa"), ("cart", "cart.fill", .potGreen, "carrinho"),
        ("fork", "fork.knife", .potOrange, "talheres"), ("car", "car.fill", .potBlue, "carro"), ("heart", "heart.fill", .potRed, "coração"), ("ticket", "ticket.fill", .potPink, "ingresso"),
        ("shirt", "tshirt.fill", .potCyan, "camiseta"), ("play", "play.rectangle.fill", .potIndigo, "vídeo"), ("gift", "gift.fill", .potPink, "presente"), ("badge", "person.text.rectangle.fill", .potMint, "crachá"),
        ("book", "book.fill", .potBrown, "livro"), ("doc", "doc.text.fill", .potGray, "documento"), ("plane", "airplane", .potCyan, "avião"), ("percent", "percent", .potRed, "porcentagem"),
        ("split", "square.split.2x1.fill", .potOrange, "divisão"), ("shield", "shield.fill", .potGreen, "escudo"), ("school", "graduationcap.fill", .potBlue, "formatura"), ("paw", "pawprint.fill", .potBrown, "pata"),
        ("bank", "building.columns.fill", .potTeal, "banco"), ("tag", "tag.fill", .potGray, "etiqueta"),
    ]
    private static let byId = ["alu": "house", "con": "bolt", "cas": "box", "mer": "cart", "com": "fork", "tra": "car", "sau": "heart", "laz": "ticket", "rou": "shirt", "ass": "play", "pre": "gift",
                               "crm": "badge", "est": "book", "imp": "bank", "car": "car", "irp": "doc", "via": "plane", "jur": "percent", "par": "split", "res": "shield"]
    static func key(_ id: String, _ p: Pot?) -> String {
        if let k = p?.icon ?? byId[id] { return k }
        let n = Importer.plain(p?.name ?? "")
        for (words, k) in [(["fies", "escola", "faculd"], "school"), (["carro"], "car"), (["casa", "imovel"], "house"), (["pet", "cachorro", "gato"], "paw")] where words.contains(where: n.contains) { return k }
        return "tag"
    }
    static func find(_ key: String) -> (key: String, symbol: String, color: Color, label: String) { all.first { $0.key == key } ?? all[all.count - 1] }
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
