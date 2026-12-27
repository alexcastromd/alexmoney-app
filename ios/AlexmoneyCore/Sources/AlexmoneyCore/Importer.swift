// Leitura de extratos (OFX, CSV, JSON), duplicados e lançamento por texto. Funções puras.
import Foundation

/// Expressão regular com a mesma sintaxe da versão web.
struct Rx {
    struct Match { var range: Range<String.Index>; var text: String; var groups: [String?] }
    enum math { static let space = Rx("\\s|R\\$"), part = Rx("[+\\-*/]?[\\d.,]+") }

    private let re: NSRegularExpression?
    init(_ pattern: String, ci: Bool = false) { re = try? NSRegularExpression(pattern: pattern, options: ci ? [.caseInsensitive] : []) }

    func all(_ s: String) -> [Match] {
        (re?.matches(in: s, range: NSRange(s.startIndex..., in: s)) ?? []).compactMap { m in
            guard let r = Range(m.range, in: s) else { return nil }
            return Match(range: r, text: String(s[r]), groups: (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } })
        }
    }
    func first(_ s: String) -> Match? { all(s).first }
    func test(_ s: String) -> Bool { re?.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    func replace(_ s: String, _ with: String) -> String { re?.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: with) ?? s }
    func replaceFirst(_ s: String, _ with: String) -> String { first(s).map { s.replacingCharacters(in: $0.range, with: with) } ?? s }
    func split(_ s: String) -> [String] {
        var out: [String] = [], from = s.startIndex
        for m in all(s) { out.append(String(s[from..<m.range.lowerBound])); from = m.range.upperBound }
        return out + [String(s[from...])]
    }
}

public struct StatementRow: Equatable, Sendable {
    public var date: String, v: Int, desc: String, ref: String?
    /// Só no JSON: o que cada item diz de si.
    public var json = false
    public var kind: TxKind?
    public var acc: String?
    public var to: String?
    public var cat: String?
    public var n: Int?
    public var first = 1
    /// O valor é o de uma parcela, como vem na fatura; sem isso, é o total da compra.
    public var each = false
    public var inv: String?
    /// Vencimento completo que o documento informou.
    public var invDue: String?
    /// Compra dividida: nome do pote e valor de cada parte.
    public var split: [SplitPart]?
    public var note = ""
    /// Renda da PJ: separa o imposto. Sem valor, usa a porcentagem de Configurações.
    public var pj = false
    public var tax: Int?
    public init(date: String, v: Int, desc: String, ref: String? = nil) { self.date = date; self.v = v; self.desc = desc; self.ref = ref }
}

/// O que veio no arquivo: lançamentos, itens como contas e potes e, no JSON, de que documento eles saíram.
public struct ImportFile: Equatable, Sendable {
    public enum Source: Equatable, Sendable { case invoice, statement }
    public var rows: [StatementRow] = []
    public var items: [ImportItem] = []
    /// Itens que não deu para ler.
    public var bad = 0
    public var source: Source?
    /// Nome do cartão ou da conta do documento.
    public var account: String?
    /// Total do documento menos a soma dos itens. Zero: nada faltou na conversão. Nulo: o arquivo não trouxe o total.
    public var gap: Int?
    /// Extrato: saldo inicial informado. Fatura: saldo anterior informado.
    public var startBalance: Int?
    public var prevBalance: Int?
    /// Fatura: mês de vencimento (YYYY-MM) e data completa, quando informada.
    public var invoiceMonth: String?
    public var invoiceDue: String?
    /// Nome do arquivo, quando carregado de disco.
    public var fileName: String?
    public init(rows: [StatementRow] = []) { self.rows = rows }
}

public struct ImportRow: Identifiable, Sendable {
    public var id: Int
    public var tx: Tx
    /// Por que não entra, ou o que convém olhar antes.
    public var skip: String?
    public var warn: String?
    public var on: Bool
    /// Não pode entrar nem se a pessoa marcar.
    public var blocked: Bool
    /// Cartões candidatos quando um pagamento de fatura sem "tipo" pode ser de mais de um cartão.
    public var choices: [String] = []
    /// Nome da conta/cartão de destino que faltou em uma transferência.
    public var missingTarget: String? = nil
    /// Índice do arquivo no lote.
    public var fileIndex: Int = 0
}

public enum Importer {
    private static let junk = Rx("[R$\\s\\u00a0]"), dash = Rx("[\\u2212\\u2013]"), negative = Rx("^-|-$|^\\(.*\\)$|[Dd]$"), notNumber = Rx("[^\\d.,]")
    private static let thousands = Rx("^\\d{1,3}(\\.\\d{3})+$"), spaces = Rx("\\s+")

    private static func cents(_ s: String) -> Int? {
        guard let d = Double(s), abs(d) * 100 <= Double(maxAmount) else { return nil }
        return Int((d * 100 + 0.5).rounded(.down))
    }

    /// Lê "1.234,56", "1,234.56", "R$ 85" ou "-12,5". Devolve centavos.
    public static func money(_ text: String?) -> Int? {
        var s = dash.replace(junk.replace(text ?? "", ""), "-")
        let neg = negative.test(s)
        s = notNumber.replace(s, "")
        guard s.contains(where: \.isNumber) else { return nil }
        if let c = s.lastIndex(of: ",") {
            if let d = s.lastIndex(of: "."), d > c { s = s.replacingOccurrences(of: ",", with: "") } else { s = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") }
        } else if thousands.test(s) { s = s.replacingOccurrences(of: ".", with: "") }
        return cents(s).map { neg ? -$0 : $0 }
    }

    /// Minúsculas, sem acento e sem espaço sobrando.
    public static func plain(_ s: String) -> String {
        let bare = s.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars.filter { !(0x300...0x36f).contains($0.value) }
        return spaces.replace(String(String.UnicodeScalarView(bare)), " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func decode(_ data: Data) -> String { String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? "" }

    private static let isoDate = Rx("^(\\d{4})-?(\\d{2})-?(\\d{2})"), brDate = Rx("^(\\d{1,2})/(\\d{1,2})/(\\d{4}|\\d{2})\\b")
    static func toDate(_ text: String?) -> String? {
        let s = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var out: String?
        if let g = isoDate.first(s)?.groups { out = "\(g[1]!)-\(g[2]!)-\(g[3]!)" }
        else if let g = brDate.first(s)?.groups { out = "\(g[3]!.count == 2 ? "20" + g[3]! : g[3]!)-\(pad(Int(g[2]!)!))-\(pad(Int(g[1]!)!))" }
        return out.flatMap { Dates.isDate($0) ? $0 : nil }
    }

    // ---------- arquivos ----------
    private static let trnOpen = Rx("<STMTTRN>", ci: true), trnClose = Rx("</STMTTRN>|</BANKTRANLIST>", ci: true), isOFX = Rx("<OFX>|<STMTTRN>", ci: true)
    private static let tags = Dictionary(uniqueKeysWithValues: ["TRNAMT", "DTPOSTED", "MEMO", "NAME", "FITID"].map { ($0, Rx("<\($0)>([^<\\r\\n]*)", ci: true)) })

    public static func parseOFX(_ text: String) -> [StatementRow] {
        trnOpen.split(text).dropFirst().compactMap { raw in
            let block = trnClose.split(raw)[0]
            func get(_ tag: String) -> String? {
                guard let s = tags[tag]?.first(block)?.groups[1]?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
                return s.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&amp;", with: "&")
            }
            // OFX usa ponto decimal; alguns bancos brasileiros mandam vírgula.
            let amount = get("TRNAMT") ?? ""
            guard let date = toDate(get("DTPOSTED")), let v = amount.contains(",") ? money(amount) : cents(amount), v != 0 else { return nil }
            return StatementRow(date: date, v: v, desc: get("MEMO") ?? get("NAME") ?? "", ref: get("FITID"))
        }
    }

    private static func csvRows(_ text: String) -> [[String]] {
        let head = text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).prefix(15).joined()
        func count(_ c: Unicode.Scalar) -> Int { head.reduce(0) { $0 + ($1 == c ? 1 : 0) } }
        let semi = count(";"), comma = count(","), sep: Unicode.Scalar = semi >= comma && semi > 0 ? ";" : count("\t") > comma ? "\t" : ","
        var rows: [[String]] = [], row: [String] = [], cell = String.UnicodeScalarView(), quoted = false
        // Por escalar, não por caractere: em Swift, "\r\n" é um caractere só.
        let u = Array(text.unicodeScalars)
        var i = 0
        func endCell() { row.append(String(cell)); cell = .init() }
        while i < u.count {
            let c = u[i]
            if quoted {
                if c != "\"" { cell.append(c) } else if i + 1 < u.count && u[i + 1] == "\"" { cell.append(c); i += 1 } else { quoted = false }
            } else if c == "\"" { quoted = true } else if c == sep { endCell() } else if c == "\n" { endCell(); rows.append(row); row = [] } else if c != "\r" { cell.append(c) }
            i += 1
        }
        if !cell.isEmpty || !row.isEmpty { endCell(); rows.append(row) }
        return rows
    }

    private static let hDate = [Rx("^(date|data)\\b"), Rx("data")], hValue = [Rx("^(amount|valor)\\b"), Rx("valor|amount|montante")], hCredit = [Rx("^credito")], hDebit = [Rx("^debito")]
    private static let hDesc = [Rx("^(title|descricao|historico|lancamento|estabelecimento)"), Rx("descri|histor|detalhe|estabelec")]
    private static let hId = [Rx("^(identificador|id)$")], hParcel = [Rx("^parcela")], parcelCell = Rx("\\d\\s*(/|de)\\s*\\d"), balance = Rx("^saldo\\b")

    public static func parseCSV(_ text: String) -> [StatementRow] {
        let rows = csvRows(text.hasPrefix("\u{feff}") ? String(text.unicodeScalars.dropFirst()) : text)
        for (r, header) in rows.prefix(25).enumerated() {      // o cabeçalho pode vir depois de linhas de título
            let h = header.map(plain)
            func find(_ res: [Rx]) -> Int? { for re in res { if let i = h.firstIndex(where: re.test) { return i } }; return nil }
            let a = find(hValue), cr = find(hCredit), db = find(hDebit)
            guard let d = find(hDate), a != nil || cr != nil || db != nil else { continue }
            let t = find(hDesc), id = find(hId), p = find(hParcel)
            return rows.dropFirst(r + 1).compactMap { c in
                func at(_ i: Int?) -> String? { i.flatMap { $0 < c.count ? c[$0].trimmingCharacters(in: .whitespacesAndNewlines) : nil } }
                let v = a != nil ? money(at(a)) : (money(at(cr)) ?? 0) - abs(money(at(db)) ?? 0)
                guard let date = toDate(at(d)), let v, v != 0 else { return nil }
                var desc = at(t) ?? ""
                if let x = at(p), parcelCell.test(x) { desc += " (\(x))" }
                return balance.test(plain(desc)) ? nil : StatementRow(date: date, v: v, desc: desc, ref: at(id).flatMap { $0.isEmpty ? nil : $0 })
            }
        }
        return []
    }

    // ---------- JSON ----------
    enum JSONValue: Decodable {
        case text(String), number(Double), flag(Bool), list([JSONValue]), object([String: JSONValue]), other
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if c.decodeNil() { self = .other }
            else if let x = try? c.decode(Bool.self) { self = .flag(x) }
            else if let x = try? c.decode(String.self) { self = .text(x) }
            else if let x = try? c.decode(Double.self) { self = .number(x) }
            else if let x = try? c.decode([JSONValue].self) { self = .list(x) }
            else if let x = try? c.decode([String: JSONValue].self) { self = .object(x) }
            else { self = .other }
        }
        var string: String? {
            switch self {
            case .text(let s): let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : t
            case .number(let d): return d == d.rounded() && abs(d) < 1e15 ? String(Int(d)) : String(d)
            default: return nil
            }
        }
    }
    private static let jsonHead = Rx("^\\ufeff?\\s*(?:```\\w*\\s*)?(?=[\\[\\{])"), jsonTail = Rx("```\\s*$"), invoiceMonth = Rx("^\\d{4}-(0[1-9]|1[0-2])$")
    static let kinds: [String: TxKind] = [
        "gasto": .expense, "despesa": .expense, "compra": .expense, "expense": .expense, "renda": .income, "receita": .income, "entrada": .income, "income": .income,
        "estorno": .refund, "refund": .refund, "transferencia": .transfer, "transfer": .transfer,
    ]

    /// Campos de um objeto, sem diferença de acento, maiúscula ou "_".
    struct Fields {
        let all: [String: JSONValue]
        init?(_ item: JSONValue?) {
            guard case .object(let raw)? = item else { return nil }
            all = Dictionary(raw.map { (plain($0.key).replacingOccurrences(of: "_", with: " "), $0.value) }, uniquingKeysWith: { $1 })
        }
        func text(_ keys: String...) -> String? { keys.lazy.compactMap { all[$0]?.string }.first }
        func flag(_ key: String) -> Bool { if case .flag(let b)? = all[key] { b } else { ["sim", "true"].contains(plain(all[key]?.string ?? "")) } }
        /// Reais em centavos.
        func cents(_ keys: String...) -> Int? {
            guard let x = keys.lazy.compactMap({ all[$0] }).first(where: { $0.string != nil }) else { return nil }
            guard case .number(let d) = x else { return money(x.string) }
            return abs(d) * 100 > Double(maxAmount) ? nil : Int((d * 100 + 0.5).rounded(.down))
        }
    }

    /// Uma lista de lançamentos, ou um objeto com a lista dentro. O formato está em docs/IMPORTAR.md.
    static func parseJSON(_ text: String) -> ImportFile {
        var f = ImportFile()
        let body = jsonTail.replace(jsonHead.replaceFirst(text, ""), "")
        guard let root = try? JSONDecoder().decode(JSONValue.self, from: Data(body.utf8)) else { return f }
        var items: [JSONValue] = []
        if case .list(let l) = root { items = l }
        guard let o = Fields(root) else {
            f.rows = items.compactMap(jsonRow); f.bad = items.count - f.rows.count
            return f
        }
        let invoice = Fields(o.all["fatura"]), statement = invoice == nil ? Fields(o.all["extrato"]) : nil, head = invoice ?? statement
        let extra = Importer.items(o)
        let list = o.all.keys.sorted().lazy.filter { !itemKeys.contains($0) }.compactMap { k -> [JSONValue]? in if case .list(let l)? = o.all[k] { l } else { nil } }.first
        items = list ?? (head == nil && extra.items.isEmpty && extra.bad == 0 ? [root] : [])
        f.rows = items.compactMap(jsonRow)
        f.items = extra.items
        f.bad = items.count - f.rows.count + extra.bad
        guard let head else { return f }
        f.source = invoice == nil ? .statement : .invoice
        f.account = head.text("cartao", "conta")
        let due = head.text("vencimento", "mes"), inv = due.flatMap { invoiceMonth.test($0) ? $0 : toDate($0).map(Dates.month) }
        if invoice != nil {
            f.invoiceMonth = inv
            f.invoiceDue = due.flatMap(toDate)
            f.prevBalance = head.cents("saldo anterior")
        } else {
            f.startBalance = head.cents("saldo inicial")
        }
        for i in f.rows.indices {
            if f.rows[i].acc.map(plain) == f.account.map(plain) { f.rows[i].acc = nil }     // vale a conta escolhida na tela
            if invoice != nil && f.rows[i].inv == nil { f.rows[i].inv = inv; f.rows[i].invDue = due.flatMap(toDate) }
        }
        let own = f.account.map(plain)
        let sum = f.rows.reduce(0) { sum, r in
            let one = r.n.map { r.each ? abs(r.v) : Engine.parcels(abs(r.v), $0)[r.first - 1] } ?? abs(r.v)
            if invoice != nil {                            // sem tipo, compra é positiva; pagamento não faz parte do total
                if r.acc != nil || r.kind == .transfer || (r.kind == nil && r.v < 0 && payment.test(plain(r.desc))) { return sum }
                return sum + (r.kind == .expense || (r.kind == nil && r.v > 0) ? one : -one)
            }
            if r.kind == .transfer && r.acc != nil && r.to.map(plain) == own { return sum + abs(r.v) }
            return r.acc != nil ? sum : sum + r.v
        }
        if invoice != nil { f.gap = head.cents("total").map { $0 - (f.prevBalance ?? 0) - sum } }
        else if let from = f.startBalance, let to = head.cents("saldo final") { f.gap = to - from - sum }
        return f
    }

    private static func jsonRow(_ item: JSONValue) -> StatementRow? {
        guard let o = Fields(item), let date = toDate(o.text("data", "date")), var v = o.cents("valor", "value", "amount"), v != 0 else { return nil }
        let kind = o.text("tipo", "type", "kind").flatMap { kinds[plain($0)] }
        if let kind { v = kind == .expense || kind == .transfer ? -abs(v) : abs(v) }
        var row = StatementRow(date: date, v: v, desc: o.text("descricao", "desc", "title", "description", "nome") ?? "", ref: o.text("id"))
        row.json = true; row.kind = kind
        row.acc = o.text("conta", "cartao", "account"); row.to = o.text("para", "to"); row.cat = o.text("pote", "categoria", "category")
        let nth = o.text("parcela"), of = nth.flatMap { parcelOf($0) }
        if let total = o.text("parcelas") {
            guard let n = Int(total), (1...48).contains(n), let first = of?.k ?? (nth == nil ? 1 : Int(nth ?? "")), (1...n).contains(first) else { return nil }
            row.n = n; row.first = first
        } else if let of {                                 // "3/10" sem o total de parcelas: o valor é o de uma
            if abs(v) * of.n > maxAmount { return nil }
            row.n = of.n; row.first = of.k; row.each = true
        }
        if case .list(let l)? = o.all["dividir"] {              // as partes precisam somar o valor do item
            let parts = l.compactMap { Fields($0) }.compactMap { p in p.cents("valor").map { SplitPart(cat: p.text("pote"), v: abs($0) * (row.each ? row.n ?? 1 : 1)) } }
            if parts.count != l.count || parts.reduce(0, { $0 + $1.v }) != abs(v) * (row.each ? row.n ?? 1 : 1) { return nil }
            if parts.count > 1 { row.split = parts } else if row.cat == nil { row.cat = parts.first?.cat }
        }
        row.note = o.text("observacao") ?? ""
        row.pj = o.flag("pj"); row.tax = o.cents("imposto").map(abs)
        if let inv = o.text("fatura") { if !invoiceMonth.test(inv) { return nil }; row.inv = inv }
        return row
    }

    /// Lê o arquivo e conta os itens que não deu para entender.
    public static func read(_ text: String) -> ImportFile {
        if jsonHead.test(text) { return parseJSON(text) }
        return ImportFile(rows: isOFX.test(text) ? parseOFX(text) : parseCSV(text))
    }
    public static func parseFile(_ text: String) -> [StatementRow] { read(text).rows }

    /// O cartão ou a conta de que o documento fala. Nome parecido só vale se for um só.
    public static func account(_ b: Budget, for f: ImportFile) -> String? {
        guard let name = f.account.map(plain), let source = f.source else { return nil }
        let open = b.accountList.filter { !$0.archived && $0.isCard == (source == .invoice) }
        if let a = open.first(where: { plain($0.name) == name }) { return a.id }
        let near = open.filter { inside(plain($0.name), name) || inside(name, plain($0.name)) }
        return near.count == 1 ? near[0].id : nil
    }

    // ---------- nomes e categorias ----------
    private static let parcel = Rx("(?:parcela|parc\\.?)?\\s*\\(?\\b(\\d{1,2})\\s*(?:/|de)\\s*(\\d{1,2})\\b\\)?", ci: true), symbols = Rx("[\\d*#./-]+")
    /// `date`: "05/12" sem a palavra parcela, perto de 5 de dezembro, é a data da compra.
    public static func parcelOf(_ desc: String, date: String? = nil) -> (k: Int, n: Int)? {
        guard let hit = parcel.first(desc), let k = Int(hit.groups[1] ?? ""), let n = Int(hit.groups[2] ?? ""), k >= 1, n >= 2, k <= n, n <= 48 else { return nil }
        if let date, hit.text.contains("/"), !hit.text.lowercased().contains("parc"), n == Int(date.dropFirst(5).prefix(2)), abs(k - Dates.day(date)) <= 3 { return nil }
        return (k, n)
    }
    static func cleanName(_ desc: String) -> String {
        spaces.replace(symbols.replace(parcel.replaceFirst(plain(desc), " "), " "), " ").trimmingCharacters(in: .whitespaces)
    }

    /// "99" é só número: sem outra palavra, vale o texto como veio.
    private static func nameKey(_ desc: String) -> String { let n = cleanName(desc); return n.isEmpty ? plain(desc) : n }
    /// Por palavra: "bar" não herda de "barbearia".
    private static func inside(_ a: String, _ b: String) -> Bool { " \(a) ".contains(" \(b) ") }
    private static let marks = Rx("[*#./-]+"), digits = Rx("^\\d+$")

    /// Aprende com o que já foi categorizado: mesmo nome → mesma categoria da última vez.
    struct Guesser {
        let past: [(name: String, cat: String)], words: [(cat: String, res: [Rx], nums: [String])]
        init(_ b: Budget) {
            past = b.txList.reversed().compactMap { t in t.desc.isEmpty || t.isSplit ? nil : t.cat.map { (nameKey(t.desc), $0) } }
            words = b.catList.filter { !$0.hidden }.map { c in
                let all = c.words.split(separator: ",").map { plain(String($0)) }.filter { !$0.isEmpty }
                return (c.id, all.filter { !digits.test($0) }.map { Rx("(^|\\W)" + NSRegularExpression.escapedPattern(for: $0)) }, all.filter { digits.test($0) })
            }
        }
        func guess(_ desc: String) -> String? {
            let name = nameKey(desc), full = marks.replace(plain(desc), " ")
            if name.isEmpty { return nil }
            var loose: String?
            for p in past {
                if p.name == name { return p.cat }
                if loose == nil && p.name.count > 3 && (inside(name, p.name) || inside(p.name, name)) { loose = p.cat }
            }
            return loose ?? words.first { w in w.res.contains { $0.test(name) } || w.nums.contains { inside(full, $0) } }?.cat
        }
    }
    public static func guessCat(_ b: Budget, _ desc: String) -> String? { Guesser(b).guess(desc) }

    private static let refinanced = Rx("parcelamento.*(fatura|rotativo)|fatura parcelada")
    private static let refinancedCredit = Rx("(credito|estorno|abatimento).*parcelamento|parcelamento.*(credito|estorno)|fatura parcelada")
    private static let prevBalanceDesc = Rx("saldo.*(fatura anterior|anterior|financiado)")
    private static let payment = Rx("pagamento|pagto|pgto"), cardPayment = Rx("fatura|cartao de credito|pagto cartao|pgto cartao")
    private static let billWords = Rx("\\b(pagamento|pagto|pgto|pag|fatura|credito|debito|automatico|aut|conta|pix|de|da|do|em)\\b"), moved = Rx("\\b(pix|transf\\w*|ted|doc|tev)\\b")
    private static let cardNoise = Rx("^(banco|bank|cartao|credito|debito|conta|de|da|do|dos|das)$")

    /// Escolha da pessoa quando um pagamento de fatura sem "tipo" pode ser de mais de um cartão.
    public enum PaymentChoice: Equatable, Sendable { case card(String), expense }

    /// O que já se sabe de uma conta: identificadores, lançamentos e onde o saldo inicial começa a valer.
    private struct Side {
        var refs = Set<String>(), known: [(day: Int, v: Int, n: Int)] = [], from = "", inv = ""
        /// Cartão já tem compras ou dívida lançada (não apenas pagamento vindo do extrato).
        var hasCharges = false
        init(_ b: Budget, _ a: Account) {
            for t in b.txList where t.acc == a.id || t.to == a.id {
                if let r = t.ref { refs.insert(r) }
                if a.isCard && t.acc == a.id && (t.kind == .expense || ((t.kind == .start || t.kind == .adjust) && t.v > 0)) { hasCharges = true }
                if t.kind == .refund { known.append((Dates.number(t.date), t.v, 1)) }      // o banco credita de uma vez
                else if t.isPurchase {
                    for l in Engine.expand(t, b.accounts) { known.append((Dates.number(l.date), -l.out, l.n)) }
                } else { known.append((Dates.number(t.date), Engine.effect(t, on: a.id), 1)) }
                if t.kind == .start {                       // o que veio antes deste dia já está no valor informado
                    from = max(from, t.date)
                    if a.isCard { inv = max(inv, t.inv ?? Engine.invoiceOf(a, t.date)) }
                }
            }
        }
    }

    private enum CardMatch { case none, one(String), many([String]) }

    /// Reconhece qual cartão está sendo pago por qualquer palavra que o diferencie.
    /// Com dois ou mais cartões empatados, pergunta em vez de escolher o primeiro.
    private static func matchCard(_ cards: [Account], name: String, desc: String) -> CardMatch {
        guard !cards.isEmpty else { return .none }
        let fullHits = cards.filter { inside(name, plain($0.name)) }
        if fullHits.count == 1 { return .one(fullHits[0].id) }
        if fullHits.count > 1 { return .many(fullHits.map(\.id)) }
        let wordsByCard: [(card: Account, words: [String])] = cards.map { c in
            let all = plain(c.name).split(separator: " ").map(String.init).filter { $0.count > 1 }
            let core = all.filter { !cardNoise.test($0) }
            return (c, core.isEmpty ? all : core)
        }
        // Palavras que aparecem em mais de um cartão valem menos que a palavra que diferencia (ex.: Black vs Gold).
        var freq: [String: Int] = [:]
        for item in wordsByCard { for w in Set(item.words) { freq[w, default: 0] += 1 } }
        var best = 0, winners: [Account] = []
        for item in wordsByCard {
            let hits = item.words.filter { inside(name, $0) }
            if hits.isEmpty { continue }
            let score = hits.reduce(0) { $0 + (freq[$1] == 1 ? 10 : 1) }
            if score > best { best = score; winners = [item.card] }
            else if score == best { winners.append(item.card) }
        }
        if winners.count == 1 { return .one(winners[0].id) }
        if winners.count > 1 { return .many(winners.map(\.id)) }
        // "PGTO FATURA VIVO" é uma conta de consumo: sem o nome do cartão, só vale se a frase não falar de mais ninguém.
        let alone = name.contains("cartao") || billWords.replace(cleanName(desc), "").trimmingCharacters(in: .whitespaces).isEmpty
        guard alone else { return .none }
        return cards.count == 1 ? .one(cards[0].id) : .many(cards.map(\.id))
    }

    /// Verdadeiro se o arquivo já traz um lançamento de saldo da fatura anterior (para não duplicar com `saldo_anterior`).
    public static func hasPrevBalanceItem(_ rows: [StatementRow]) -> Bool {
        rows.contains { prevBalanceDesc.test(plain($0.desc)) }
    }

    /// Mês efetivo da fatura considerando vencimento deslocado por fim de semana/feriado.
    public static func effectiveInvoice(_ card: Account, inv: String?, due: String?) -> String? {
        guard var inv else { return nil }
        if let due, Engine.dueDate(card, Dates.add(inv, -1)) == due { inv = Dates.add(inv, -1) }
        return inv
    }

    /// Gera um lançamento de dívida para `saldo_anterior` positivo quando a fatura anterior ainda não está no app.
    public static func previousBalanceRow(_ b: Budget, cardId: String, file: ImportFile, today: String) -> StatementRow? {
        guard file.source == .invoice, let prev = file.prevBalance, prev > 0, let card = b.accounts[cardId], card.isCard else { return nil }
        guard !hasPrevBalanceItem(file.rows), let inv = effectiveInvoice(card, inv: file.invoiceMonth, due: file.invoiceDue) else { return nil }
        let existing = Engine.invoices(b, cardId, today: today).list
        if existing.contains(where: { $0.inv < inv && !$0.items.isEmpty }) { return nil }
        let prevInv = Dates.add(inv, -1)
        var row = StatementRow(date: min(today, Engine.closeDate(card, prevInv)), v: prev, desc: "Saldo da fatura anterior", ref: "saldo_anterior:\(prevInv)")
        row.json = true; row.kind = .adjust; row.inv = prevInv
        return row
    }

    /// Transforma linhas do arquivo em lançamentos propostos, marcando os que já existem.
    /// flip: gastos vêm como valores positivos (CSV do Nubank). Não vale para linhas de JSON com "tipo".
    public static func propose(
        _ b: Budget, _ accId: String, _ rows: [StatementRow], flip: Bool, today: String = "9999-12-31",
        aliases: [String: String] = [:], expenseTargets: Set<String> = [], paymentChoices: [Int: PaymentChoice] = [:]
    ) -> [ImportRow] {
        let guesser = Guesser(b), open = b.accountList.filter { !$0.archived }, cards = open.filter(\.isCard)
        var sides: [String: Side] = [:]
        func side(_ a: Account) -> Side {
            if let s = sides[a.id] { return s }
            let s = Side(b, a)
            sides[a.id] = s
            return s
        }
        func named(_ name: String, preferCard: Bool? = nil) -> Account? {
            let p = plain(name)
            if let preferCard, let id = aliases["\(preferCard ? "card" : "cash"):\(p)"], let a = b.accounts[id], !a.archived { return a }
            if let id = aliases[p], let a = b.accounts[id], !a.archived { return a }
            if let preferCard, let a = open.first(where: { $0.isCard == preferCard && ($0.id == name || plain($0.name) == p) }) { return a }
            return open.first { $0.id == name || plain($0.name) == p }
        }
        // Crédito de parcelamento no mesmo arquivo: o parcelamento novo entra marcado (parcela já projetada continua "já lançado").
        let hasRefinanceCredit = rows.contains { r in
            let rv = flip && r.kind == nil ? -r.v : r.v
            let isCredit = r.kind == .refund || (r.kind == nil && rv > 0)
            return isCredit && refinancedCredit.test(plain(r.desc))
        }
        var out: [ImportRow] = [], used = Set<String>(), owed = Engine.receivables(b)
        for (i, line) in rows.enumerated() {
            var r = line
            let own = r.acc == nil ? b.accounts[accId] : named(r.acc ?? "")
            guard let a = own ?? b.accounts[accId] else { continue }
            // A fatura costuma repetir a data da compra em toda parcela: a parcela 3 vale dois meses depois.
            // Vencimento que caiu no mês seguinte só por causa do fim de semana é da fatura anterior.
            if a.isCard, let due = r.invDue, let inv = r.inv, Engine.dueDate(a, Dates.add(inv, -1)) == due { r.inv = Dates.add(inv, -1) }
            if a.isCard, r.first > 1, let inv = r.inv {
                let late = min(r.first - 1, Dates.diff(Engine.invoiceOf(a, r.date), inv))
                if late > 0 { r.date = Dates.dayIn(Dates.add(Dates.month(r.date), late), Dates.day(r.date)) }
            }
            let card = a.isCard, s = side(a), v = flip && r.kind == nil ? -r.v : r.v, name = plain(r.desc)
            let cat = r.cat.flatMap { c in b.catList.first { !$0.hidden && ($0.id == c || plain($0.name) == plain(c)) }?.id }
            var tx = Tx(kind: r.kind ?? (v < 0 ? .expense : card ? .refund : .income), acc: a.id, v: r.kind == .adjust ? r.v : abs(v), date: r.date, desc: r.desc, ref: r.ref, clr: !r.json)
            var skip: String?, warn: String?, blocked = false, choices: [String] = [], missingTarget: String? = nil
            if card && tx.kind == .expense {                // "3/10" na descrição: o valor é o da parcela
                if let n = r.n { tx.n = n; tx.first = r.first; if r.each { tx.v *= n } } else if let p = parcelOf(r.desc, date: r.date) { tx.n = p.n; tx.first = p.k; tx.v *= p.n }
            }
            if card { tx.inv = r.inv }
            if card && r.kind == nil && v > 0 && payment.test(name) { blocked = true; skip = "pagamento: lance pela conta" }
            if !card && r.kind == nil && tx.kind == .expense && cat == nil && cardPayment.test(name) {
                switch matchCard(cards, name: name, desc: r.desc) {
                case .one(let id): tx.kind = .transfer; tx.to = id
                case .many(let ids):
                    if let choice = paymentChoices[i] {
                        if case .card(let id) = choice { tx.kind = .transfer; tx.to = id }
                    } else {
                        choices = ids; skip = "escolha qual cartão esta fatura paga"
                    }
                case .none: break
                }
            }
            if r.kind == .transfer {
                if let toName = r.to {
                    if let found = named(toName, preferCard: cardPayment.test(name) ? true : nil) {
                        tx.to = found.id
                    } else if expenseTargets.contains(plain(toName)) {
                        tx.kind = .expense; tx.to = nil; warn = "lançado como gasto (sem \"\(toName)\" no app)"
                    } else {
                        missingTarget = toName
                    }
                }
            }
            // Começo no meio do mês: a dívida do cartão e o saldo da conta já incluem o que veio antes.
            if !s.from.isEmpty && r.date < s.from && tx.kind != .adjust {
                if !card { skip = "antes do saldo inicial" } else {
                    let gone = Dates.diff(tx.inv ?? Engine.invoiceOf(a, r.date), s.inv) + 1
                    if gone > 0 && tx.n > 1 && tx.first + gone <= tx.n {      // só as parcelas que ainda vão cair
                        tx.first += gone
                        tx.date = Dates.dayIn(Dates.add(Dates.month(r.date), gone), Dates.day(r.date))
                        if let inv = tx.inv { tx.inv = Dates.add(inv, gone) }
                        warn = "as anteriores já estão no valor inicial do cartão"
                    } else if gone > 0 { skip = skip ?? "já está no valor inicial do cartão" }
                }
            } else if r.date == s.from && tx.kind != .adjust { warn = "mesmo dia do saldo inicial" }
            if tx.kind == .transfer, let to = tx.to.flatMap({ b.accounts[$0] }), to.isCard, r.date < side(to).from {
                tx.kind = .expense; tx.to = nil; warn = "fatura de antes do começo no app"   // não abate a dívida informada depois
            }
            let many = tx.n > 1, one = many ? Engine.parcels(tx.v, tx.n)[tx.first - 1] : tx.v
            let sum = tx.kind == .adjust ? tx.v : (v < 0 || tx.kind == .expense || tx.kind == .transfer ? -one : one), day = Dates.number(tx.date)
            let hit = s.known.indices.filter { i in           // entre os que combinam, o de data mais próxima
                let k = s.known[i], loose = many && k.n > 1
                return abs(k.v - sum) <= (loose ? 2 : 0) && abs(k.day - day) <= (loose ? 35 : 3)
            }.min { (abs(s.known[$0].day - day), $0) < (abs(s.known[$1].day - day), $1) }
            if let hit { sides[a.id]?.known.remove(at: hit) }       // cada lançamento existente só "consome" uma linha
            if hit != nil || r.ref.map({ s.refs.contains($0) }) == true { skip = "já lançado"; choices = [] }
            else if card && tx.kind == .expense && skip == nil && s.hasCharges && !hasRefinanceCredit && refinanced.test(name) { skip = "se a dívida já está no app, use Parcelei a fatura no cartão" }
            // Dinheiro que saiu de uma conta sua e entrou em outra: junta os dois lançamentos em uma transferência.
            if !card && own != nil && r.kind == nil && skip == nil && (tx.kind == .income || tx.kind == .expense) && moved.test(name) {
                let other: TxKind = tx.kind == .income ? .expense : .income, day = Dates.number(r.date)
                func far(_ t: Tx) -> Int { abs(Dates.number(t.date) - day) }
                let pair = b.tx.values.filter { t -> Bool in
                    if used.contains(t.id) || t.kind != other || t.v != tx.v || t.tax != 0 || t.isSplit { return false }
                    if t.acc == a.id || b.accounts[t.acc]?.type != .cash || far(t) > 3 { return false }
                    return moved.test(plain(t.desc))
                }.min { (far($0), $0.id) < (far($1), $1.id) }
                if let pair {
                    used.insert(pair.id)
                    warn = "transferência entre \(b.accounts[pair.acc]?.name ?? "") e \(a.name): junta com o que já estava lançado"
                    // Com o id do que já existia, gravar troca aquele lançamento em vez de criar outro.
                    tx = Tx(id: pair.id, kind: .transfer, acc: other == .expense ? pair.acc : a.id, to: other == .expense ? a.id : pair.acc, v: tx.v, date: pair.date, desc: tx.desc, ref: pair.ref ?? tx.ref, clr: tx.clr)
                }
            }
            if tx.kind == .transfer && (card || tx.to == nil || tx.to == tx.acc) { blocked = true; skip = card ? "transferência precisa sair de uma conta" : "conta de destino não encontrada" }
            if tx.kind == .income && card { blocked = true; skip = "renda não entra em cartão" }
            if (tx.kind == .income || tx.kind == .transfer) && r.date > today { blocked = true; skip = "data futura" }
            if own == nil { skip = "não achei a conta \"\(r.acc ?? "")\"" }
            tx.note = r.note
            if tx.kind == .income && !r.pj && skip == nil, let due = Engine.payback(owed, value: tx.v, date: tx.date, text: r.desc) {
                tx.payback = due.id
                warn = "devolução de \(due.tx.who.isEmpty ? "quem dividiu com você" : due.tx.who)"
                var left = tx.v                                     // uma dívida não é paga duas vezes pelo mesmo arquivo
                for i in owed.indices where owed[i].id == due.id || owed[i].tx.who == due.tx.who { let use = min(left, owed[i].left); owed[i].left -= use; left -= use }
                owed.removeAll { $0.left == 0 }
            }
            if tx.kind == .income && r.pj {
                tx.tax = b.settings.taxCat == nil ? 0 : min(tx.v, r.tax ?? b.companyTax(tx.v))
                tx.taxCat = tx.tax > 0 ? b.settings.taxCat : nil
                if tx.tax == 0 { warn = warn ?? "escolha o pote do imposto em Configurações para separar o da PJ" }
            }
            if tx.isPurchase, let split = r.split { tx.split = split.map { p in SplitPart(cat: p.cat.flatMap { b.pot(named: $0)?.id }, v: p.v) } }
            else if tx.isPurchase { tx.cat = cat ?? guesser.guess(r.desc) }
            out.append(ImportRow(id: i, tx: tx, skip: skip, warn: skip == nil ? warn : nil, on: skip == nil, blocked: blocked, choices: choices, missingTarget: missingTarget))
        }
        return out
    }

    // ---------- frase ----------
    private static let perParcel = Rx("\\d ?x de "), times = Rx("\\b(?:em |de )?(\\d{1,2}) ?x\\b"), onDay = Rx("\\bdia (\\d{1,2})\\b")
    private static let before = Rx("\\banteontem\\b"), yesterday = Rx("\\bontem\\b"), todayWord = Rx("\\bhoje\\b"), generic = Rx("^(conta|cartao|banco|bank|de|do|da)$")
    private static let credit = Rx("\\b(credito|cartao)\\b"), debit = Rx("\\b(pix|debito|dinheiro)\\b"), gain = Rx("\\b(recebi|caiu|entrou|salario|bolsa)\\b")
    private static let number = Rx("(?:r\\$ ?)?((?:\\d{1,3}(?:\\.\\d{3})+|\\d+)(?:[.,]\\d{1,2})?)(?= |$)(?! (?:horas?|hs?|anos?|km|kg|g|ml|un|unidades?) )"), decimals = Rx("[.,]\\d{1,2}$"), isReal = Rx("^ rea(l|is)\\b")
    // "24 horas" e "2 kg" são parte do nome, não o valor: por isso `number` pula número seguido de unidade.
    private static let noise = Rx("[¦§]|[,;:](?= |$)"), typedSpace = Rx("[\\s,;:]+")
    private static let verbs = Rx("\\b(reais|pix|debito|credito|cartao|gastei|paguei|comprei|recebi|caiu|entrou)\\b")
    private static let linkBefore = Rx(" (?:no|na|em|de|do|da|com|pelo|pela|real)(?= [¦§])"), linkAfter = Rx("([¦§] )(?:no|na|em|de|do|da|com|pelo|pela|real) ")
    private static let kindBefore = Rx(" (?:conta|cartao|banco)(?= §)"), kindAfter = Rx("(§ )(?:conta|cartao|banco) "), ends = Rx("^(?:no|na|em|com) |[ ,;:]+$")

    /// "tênis 600 em 6x nubank" → rascunho para a pessoa conferir. Valor zero: não entendeu o valor.
    /// `value`: o valor já digitado à mão. A frase continua preenchendo o resto, e "Posto 24 horas" mantém o 24.
    /// `usual`: a conta que vale quando a frase não cita nenhuma.
    public static func parseText(_ b: Budget, _ text: String, today: String, value: Int? = nil, usual: String? = nil) -> Tx {
        // Cada pedaço entendido vira uma marca: ¦ (valor, data, parcelas) ou § (conta). Preposição só sai quando está colada em uma marca.
        var s = " " + noise.replace(plain(text), " ") + " ", date = today, n = 1
        let each = perParcel.test(s)                          // "10x de 250" dá o valor da parcela
        let accs = b.accountList.filter { !$0.archived }
        if let m = times.first(s), let k = Int(m.groups[1] ?? ""), (1...48).contains(k) { n = k; s = s.replacingCharacters(in: m.range, with: " ¦ ") }
        if before.test(s) { date = Dates.add(days: -2, to: today); s = before.replaceFirst(s, " ¦ ") }
        else if yesterday.test(s) { date = Dates.add(days: -1, to: today); s = yesterday.replaceFirst(s, " ¦ ") }
        else if let m = onDay.first(s), let d = Int(m.groups[1] ?? ""), (1...31).contains(d) {
            let here = "\(Dates.month(today))-\(pad(d))", past = here <= today ? here : "\(Dates.add(Dates.month(today), -1))-\(pad(d))"
            if Dates.isDate(past) { date = past; s = s.replacingCharacters(in: m.range, with: " ¦ ") }
        }
        s = spaces.replace(todayWord.replaceFirst(s, " ¦ "), " ")

        // Conta: vale mais o nome inteiro, depois uma palavra dele após "no" ou "cartão", depois uma palavra solta que não pareça um lugar.
        var acc: Account?, best = 0, cut = "", bare = b
        bare.tx = [:]
        func core(_ a: Account) -> [String] { plain(a.name).split(separator: " ").map(String.init).filter { $0.count > 1 && !generic.test($0) } }
        let places = Guesser(bare)
        for a in accs {
            let words = core(a)
            if words.isEmpty { continue }
            func look(_ w: String, _ score: Int) { if score + w.count > best { acc = a; best = score + w.count; cut = w } }
            for w in [plain(a.name), words.joined(separator: " ")] where s.contains(" \(w) ") { look(w, 200) }
            for w in words where w != "mercado" && w != "pago" {        // "no mercado" é o lugar; a conta Mercado Pago só pelo nome inteiro
                if Rx(" (?:no|na|pelo|pela|conta|cartao|banco|credito|debito|pix) \(NSRegularExpression.escapedPattern(for: w)) ").test(s) { look(w, 100) }
                else if s.contains(" \(w) ") && places.guess(w) == nil { look(w, 0) }
            }
        }
        let wantsCard = n > 1 || credit.test(s), wantsCash = debit.test(s) || (acc != nil && (cut.hasPrefix("conta ") || s.contains(" conta \(cut) ")))
        if let found = acc {                                  // "nubank" pode ser a conta ou o cartão
            if let r = s.range(of: " \(cut) ", options: .backwards) { s.replaceSubrange(r, with: " § ") }
            let twins = accs.filter { core($0).first == core(found).first }
            if let pick = twins.first(where: { $0.type == (wantsCash ? .cash : .card) }), wantsCard || wantsCash || twins.count > 1 { acc = pick }
        } else if let a = accs.first(where: { $0.id == usual }), (wantsCash ? !a.isCard : (!wantsCard || a.isCard)) { acc = a }
        else { acc = accs.first { $0.type == (wantsCash ? .cash : .card) } ?? accs.first }

        let nums = number.all(s), pick: Rx.Match?
        if let value { pick = nums.last(where: { $0.text.hasPrefix("r$") || money($0.groups[1]) == value }) } else {
            let tests: [(Rx.Match) -> Bool] = [{ $0.text.hasPrefix("r$") }, { isReal.test(String(s[$0.range.upperBound...])) }, { decimals.test($0.groups[1] ?? "") }]
            pick = tests.lazy.compactMap { t in nums.last(where: t) }.first ?? nums.last
        }
        var v = value ?? 0
        if let pick {
            if value == nil { v = money(pick.groups[1]) ?? 0; if n > 1 && each { v *= n } }
            s = s.replacingCharacters(in: pick.range, with: " ¦ ")
        }
        let income = gain.test(s)
        s = spaces.replace(verbs.replace(s, " ¦ "), " ")
        while true {
            let next = spaces.replace(kindAfter.replace(kindBefore.replace(linkAfter.replace(linkBefore.replace(s, " "), "$1"), " "), "$1"), " ")
            if next == s { break }
            s = next
        }
        let desc = ends.replace(spaces.replace(noise.replace(s, " "), " ").trimmingCharacters(in: .whitespaces), "")
        if income && acc?.type != .cash, let c = accs.first(where: { $0.type == .cash }) { acc = c }
        if acc?.isCard != true { n = 1 }
        let typed = typedSpace.split(text)                    // devolve os acentos que a pessoa digitou
        let full = desc.split(separator: " ").map { w in typed.first { plain($0) == w } ?? String(w) }.joined(separator: " ")
        return Tx(kind: income ? .income : .expense, acc: acc?.id ?? "", cat: income ? nil : guessCat(b, desc), v: v, date: date, desc: full.prefix(1).uppercased() + full.dropFirst(), n: n)
    }
}
