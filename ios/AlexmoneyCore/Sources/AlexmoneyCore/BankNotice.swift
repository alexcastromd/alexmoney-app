// Lê o texto de uma notificação de banco, ou os dados da Carteira, e monta o lançamento. Só no iPhone.
import Foundation

public struct BankNotice: Equatable, Sendable {
    public var kind: TxKind
    public var v: Int
    public var place: String
    public var n: Int
    public var card: Bool
    public init(kind: TxKind, v: Int, place: String, n: Int = 1, card: Bool) {
        self.kind = kind; self.v = v; self.place = place; self.n = n; self.card = card
    }
}

extension Importer {
    private static let declined = Rx("negad|recusad|nao (foi )?(aprovad|autorizad)|cancelad|estorn|fatura (fechou|fechada|disponivel|vence|paga)|vence (hoje|amanha|em)|lembrete|agendad|pagamento (da|de) (sua )?fatura|recebemos")
    private static let got = Rx("recebeu|recebid[oa]"), spent = Rx("compra|voce (pagou|enviou|fez)|pagamento (aprovado|realizado|efetuado)|pix (enviado|realizado)|transferencia enviada|debito aprovado")
    private static let amountText = Rx("r\\$ ?(?:\\d{1,3}(?:\\.\\d{3})+|\\d+)(?:,\\d{1,2})?", ci: true), notTheValue = Rx("(limite|disponivel|saldo)[^\\d]{0,25}$")
    private static let inTimes = Rx("\\bem (\\d{1,2}) ?x\\b")
    private static let end = "(?=[.;!\\n]|,| (?:no|com|para o|pelo) (?:o )?(?:seu )?cart[aã]o| em \\d| no valor| às? \\d| \\d{1,2}/\\d| - |$)"
    private static let atPlace = Rx("\\b(?:em|no|na) (?!\\d)(.+?)" + end, ci: true), toWhom = Rx("\\bpara (?!\\d)(.+?)" + end, ci: true), fromWhom = Rx("\\bde (?!\\d)(.+?)" + end, ci: true)
    private static let notAPlace = Rx("^(o |a )?(seu|sua|cart|credito|debito|conta|valor|r\\$|pix|compra|final|fatura)")

    /// Só devolve algo quando o texto diz claramente que houve uma compra, um Pix ou um recebimento.
    public static func readNotice(_ text: String) -> BankNotice? {
        let flat = plain(text)
        if declined.test(flat) { return nil }
        let buy = spent.test(flat), income = !buy && got.test(flat)
        if !buy && !income { return nil }
        let found = amountText.all(text).first { m in !notTheValue.test(plain(String(text[..<m.range.lowerBound]))) }
        guard let found, let v = money(found.text), v > 0 else { return nil }
        let pix = flat.contains("pix") || flat.contains("transferencia")
        let res = income ? [fromWhom] : pix ? [toWhom, atPlace] : [atPlace]
        let place = res.lazy.flatMap { $0.all(text) }.compactMap { $0.groups[1]?.trimmingCharacters(in: .whitespaces) }.first { !notAPlace.test(plain($0)) } ?? ""
        let card = !income && !pix && !flat.contains("debito")
        let n = card ? inTimes.first(flat).flatMap { $0.groups[1].flatMap { Int($0) } } ?? 1 : 1
        return BankNotice(kind: income ? .income : .expense, v: v, place: place, n: (1...48).contains(n) ? n : 1, card: card)
    }

    /// O lançamento de uma notificação. `from`: o nome do cartão ou do app que avisou, se o atalho disser.
    public static func entry(_ b: Budget, _ notice: BankNotice, text: String, from: String = "", today: String) -> Tx? {
        let said = " " + plain("\(from) \(text)") + " "
        let open = b.accountList.filter { !$0.archived && (notice.kind == .expense || !$0.isCard) }
        func words(_ a: Account) -> [String] { plain(a.name).split(separator: " ").map(String.init).filter { $0.count > 1 && !["conta", "cartao", "banco", "de", "do", "da"].contains($0) } }
        // O nome da conta no texto vale mais; entre contas do mesmo banco, vale o tipo (crédito ou débito).
        let named = open.filter { a in let w = words(a); return !w.isEmpty && w.allSatisfy { said.contains(" \($0) ") } }
        let type: AccountType = notice.card ? .card : .cash
        let ofType = open.filter { $0.type == type }
        let lastUsed = b.txList.last { t in t.kind == notice.kind && ofType.contains { $0.id == t.acc } }?.acc
        guard let a = named.first(where: { $0.type == type }) ?? named.first ?? ofType.first(where: { $0.id == lastUsed }) ?? ofType.first ?? open.first else { return nil }
        let due = notice.kind == .income ? Engine.payback(Engine.receivables(b), value: notice.v, date: today, text: "\(from) \(text) \(notice.place)") : nil
        return Tx(kind: notice.kind, acc: a.id, cat: notice.kind == .income ? nil : guessCat(b, notice.place), v: notice.v, date: today,
                  desc: notice.place, n: a.isCard ? notice.n : 1, note: "Lançado pelo atalho", payback: due?.id)
    }
}
