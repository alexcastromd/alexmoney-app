import AlexmoneyCore
import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { a in
            let hex = a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
    // As mesmas cores do iPhone.
    static let band = Color(hex: 0x0B4A53)
    static let water = Color(hex: 0x137C83)
    static let brand = adaptive(0x0B6670, 0x5FD0CD)
    static let act = adaptive(0x0B5A64, 0x5FD0CD)
    static let onAct = adaptive(0xFFFFFF, 0x06282C)
    static let miss = adaptive(0xB93822, 0xFF9A85)
    static let page = adaptive(0xEEF4F4, 0x071517)
    static let card = adaptive(0xFFFFFF, 0x0F2326)
    static let sidebar = adaptive(0xE0EAEA, 0x0B1D20)
    static let soft = adaptive(0x4F686C, 0x94ADAF)
    static let line = adaptive(0xE3EBEB, 0x1C3438)
}

extension PotColor {
    var color: Color {
        switch self {
        case .red: return Color(hex: 0xE5383B)
        case .orange: return Color(hex: 0xE8720C)
        case .yellow: return Color(hex: 0xC98A00)
        case .green: return Color(hex: 0x2A9D4A)
        case .mint: return Color(hex: 0x0D9488)
        case .cyan: return Color(hex: 0x0E87B8)
        case .blue: return Color(hex: 0x1677FF)
        case .indigo: return Color(hex: 0x5856D6)
        case .pink: return Color(hex: 0xE0357A)
        case .brown: return Color(hex: 0x94714D)
        case .gray: return Color(hex: 0x7A7D85)
        case .teal: return Color(hex: 0x0F8F8A)
        }
    }
}

/// Cor do banco, a mesma do iPhone.
func bankColor(_ name: String) -> Color {
    let known: [([String], UInt32)] = [
        (["nubank"], 0x8A2BE2), (["itau"], 0xC44A00), (["inter"], 0xBF5000), (["santander", "bradesco"], 0xE0263C), (["brasil"], 0x1E5BD8), (["caixa"], 0x1674B0),
        (["c6", "black", "xp"], 0x3A3A3F), (["mercado pago"], 0x1470B8), (["picpay"], 0x0E7F49), (["pagbank"], 0x14793E), (["sicoob"], 0x0A7C74), (["sicredi"], 0x2C7A23),
    ]
    let n = Importer.plain(name)
    return Color(hex: known.first { $0.0.contains(where: n.contains) }?.1 ?? 0x0B7A76)
}

// ---------- textos ----------
let br = Locale(identifier: "pt_BR")
func num(_ v: Int) -> String { (Decimal(v) / 100).formatted(.number.precision(.fractionLength(2)).locale(br)) }
func reais(_ v: Int) -> String { (v < 0 ? "-R$ " : "R$ ") + num(abs(v)) }

private let monthNames = ["Janeiro", "Fevereiro", "Março", "Abril", "Maio", "Junho", "Julho", "Agosto", "Setembro", "Outubro", "Novembro", "Dezembro"]
func monthLong(_ m: String) -> String { "\(monthNames[min(11, max(0, Dates.monthNumber(m) - 1))]) \(m.prefix(4))" }
/// 10/01
func dayShort(_ d: String) -> String { "\(d.suffix(2))/\(d.dropFirst(5).prefix(2))" }
