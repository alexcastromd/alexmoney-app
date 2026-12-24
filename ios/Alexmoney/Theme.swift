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
}

/// Ícones e cores. As chaves são as mesmas da versão web, para a cópia servir nos dois.
enum PotIcon {
    static let all: [(key: String, symbol: String, color: Color, label: String)] = [
        ("house", "house.fill", .indigo, "casa"), ("bolt", "bolt.fill", .yellow, "raio"), ("box", "shippingbox.fill", .brown, "caixa"), ("cart", "cart.fill", .green, "carrinho"),
        ("fork", "fork.knife", .orange, "talheres"), ("car", "car.fill", .blue, "carro"), ("heart", "heart.fill", .red, "coração"), ("ticket", "ticket.fill", .pink, "ingresso"),
        ("shirt", "tshirt.fill", .cyan, "camiseta"), ("play", "play.rectangle.fill", .indigo, "vídeo"), ("gift", "gift.fill", .pink, "presente"), ("badge", "person.text.rectangle.fill", .mint, "crachá"),
        ("book", "book.fill", .brown, "livro"), ("doc", "doc.text.fill", .gray, "documento"), ("plane", "airplane", .cyan, "avião"), ("percent", "percent", .red, "porcentagem"),
        ("split", "square.split.2x1.fill", .orange, "divisão"), ("shield", "shield.fill", .green, "escudo"), ("school", "graduationcap.fill", .blue, "formatura"), ("paw", "pawprint.fill", .brown, "pata"),
        ("bank", "building.columns.fill", .teal, "banco"), ("tag", "tag.fill", .gray, "etiqueta"),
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
        (["nubank"], 0x8A2BE2, 0x5B0FA8), (["itau"], 0xF27A1A, 0xC44A00), (["inter"], 0xFF8A1F, 0xD45A00), (["santander", "bradesco"], 0xE0263C, 0x9C0F2B),
        (["brasil"], 0x1E5BD8, 0x0D2F86), (["caixa"], 0x1B86C9, 0x0B4F8A), (["c6", "black"], 0x3A3A3F, 0x141416),
    ]
    /// Cor clara e escura de um cartão.
    static func of(_ name: String) -> (Color, Color) {
        let n = Importer.plain(name), hit = known.first { $0.0.contains(where: n.contains) }
        return (Color(hex: hit?.1 ?? 0x0F8F8A), Color(hex: hit?.2 ?? 0x07575A))
    }
}

extension AppModel {
    func color(_ key: String) -> Color {
        if let c = cardId(key) { return CardColor.of(accountName(c)).0 }
        return key == noCategory ? .gray : PotIcon.find(PotIcon.key(key, budget.cats[key])).color
    }
    func symbol(_ key: String) -> String {
        if cardId(key) != nil { return "creditcard.fill" }
        return key == noCategory ? "questionmark" : PotIcon.find(PotIcon.key(key, budget.cats[key])).symbol
    }
}

// ---------- textos ----------
private let br = Locale(identifier: "pt_BR")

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

extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }
