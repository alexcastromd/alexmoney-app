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

/// Um item do arquivo que foi recusado ao ler, com o motivo para mostrar na tela.
public struct RejectedItem: Equatable, Identifiable, Sendable {
    public var id: Int
    public var title: String
    public var reason: String
    public var fileName: String?
    public init(id: Int = 0, title: String, reason: String, fileName: String? = nil) {
        self.id = id; self.title = title; self.reason = reason; self.fileName = fileName
    }
}

/// O que veio no arquivo: lançamentos, itens como contas e potes e, no JSON, de que documento eles saíram.
public struct ImportFile: Equatable, Sendable {
    public enum Source: Equatable, Sendable { case invoice, statement }
    public var rows: [StatementRow] = []
    public var items: [ImportItem] = []
    /// Distribuição de dinheiro nos potes e reservas de cartões por mês.
    public var distributions: [DistributionRow] = []
    /// Ordem dos grupos informada no bloco `"grupos"`.
    public var groupOrder: [String] = []
    /// Itens que não deu para ler (com título e motivo).
    public var rejected: [RejectedItem] = []
    /// Itens que não deu para ler.
    public var bad = 0
    /// Erro estrutural no arquivo inteiro (ex.: JSON truncado ou mistura de fatura e extrato).
    public var error: String?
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

    private static let isoDate = Rx("^([0-9]{4})-?([0-9]{2})-?([0-9]{2})"), brDate = Rx("^([0-9]{1,2})/([0-9]{1,2})/([0-9]{4}|[0-9]{2})\\b")
    static func toDate(_ text: String?) -> String? {
        let s = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var out: String?
        if let g = isoDate.first(s)?.groups, g.count > 3, let y = g[1], let m = g[2], let d = g[3] {
            out = "\(y)-\(m)-\(d)"
        } else if let g = brDate.first(s)?.groups, g.count > 3, let ds = g[1], let ms = g[2], let y = g[3], let d = Int(ds), let m = Int(ms) {
            out = "\(y.count == 2 ? "20" + y : y)-\(pad(m))-\(pad(d))"
        }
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
                if c != "\"" { if c != "\r" { cell.append(c) } } else if i + 1 < u.count && u[i + 1] == "\"" { cell.append(c); i += 1 } else { quoted = false }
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
                var desc = spaces.replace((at(t) ?? "").replacingOccurrences(of: "\n", with: " "), " ").trimmingCharacters(in: .whitespaces)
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
        func flag(_ key: String) -> Bool { if case .flag(let b)? = all[key] { return b } else { return ["sim", "true"].contains(plain(all[key]?.string ?? "")) } }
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
        guard let root = try? JSONDecoder().decode(JSONValue.self, from: Data(body.utf8)) else {
            f.error = "O arquivo JSON está incompleto ou com erro de formato."
            return f
        }
        var items: [JSONValue] = []
        if case .list(let l) = root { items = l }
        func readRows(_ list: [JSONValue]) -> (rows: [StatementRow], rejected: [RejectedItem]) {
            var rows: [StatementRow] = [], rej: [RejectedItem] = []
            for (idx, item) in list.enumerated() {
                switch readJsonRow(item) {
                case .success(let r): rows.append(r)
                case .failure(let e):
                    let title = Fields(item)?.text("descricao", "desc", "title", "description", "nome") ?? "Lançamento #\(idx + 1)"
                    rej.append(RejectedItem(id: rej.count, title: title, reason: e.message))
                }
            }
            return (rows, rej)
        }
        guard let o = Fields(root) else {
            let r = readRows(items)
            f.rows = r.rows; f.rejected = r.rejected; f.bad = r.rejected.count
            return f
        }
        let invoice = Fields(o.all["fatura"]), statement = Fields(o.all["extrato"])
        if invoice != nil && statement != nil {
            f.error = "O arquivo mistura fatura e extrato na mesma lista. Separe em dois arquivos."
            return f
        }
        let head = invoice ?? statement
        let extra = Importer.items(o)
        let dist = Importer.distributions(o)
        let grp = Importer.groups(o)
        let list = o.all.keys.sorted().lazy.filter { !itemKeys.contains($0) && !distributionKeys.contains($0) && !groupKeys.contains($0) }.compactMap { k -> [JSONValue]? in if case .list(let l)? = o.all[k] { return l } else { return nil } }.first
        items = list ?? (head == nil && extra.items.isEmpty && extra.rejected.isEmpty && !dist.found && !grp.found ? [root] : [])
        let r = readRows(items)
        f.rows = r.rows
        f.items = extra.items
        f.distributions = dist.rows
        f.groupOrder = grp.groups
        var allRejected = r.rejected + extra.rejected + dist.rejected + grp.rejected
        for i in allRejected.indices { allRejected[i].id = i }
        f.rejected = allRejected
        f.bad = allRejected.count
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

    private static func readJsonRow(_ item: JSONValue) -> Result<StatementRow, Invalid> {
        guard let o = Fields(item) else { return .failure(Invalid("Item inválido no JSON.")) }
        guard let rawDate = o.text("data", "date") else { return .failure(Invalid("Falta a data.")) }
        guard let date = toDate(rawDate) else { return .failure(Invalid("Data inválida (\(rawDate)).")) }
        let rawVal = o.text("valor", "value", "amount")
        guard var v = o.cents("valor", "value", "amount") else {
            return .failure(Invalid(rawVal.map { "Valor inválido (\($0))." } ?? "Falta o valor."))
        }
        if v == 0 { return .failure(Invalid("Valor precisa ser diferente de zero.")) }
        let kind = o.text("tipo", "type", "kind").flatMap { kinds[plain($0)] }
        if let kind { v = kind == .expense || kind == .transfer ? -abs(v) : abs(v) }
        var row = StatementRow(date: date, v: v, desc: o.text("descricao", "desc", "title", "description", "nome") ?? "", ref: o.text("id"))
        row.json = true; row.kind = kind
        row.acc = o.text("conta", "cartao", "account"); row.to = o.text("para", "to"); row.cat = o.text("pote", "categoria", "category")
        let nth = o.text("parcela"), of = nth.flatMap { parcelOf($0) }
        if let total = o.text("parcelas") {
            guard let n = Int(total), (1...48).contains(n), let first = of?.k ?? (nth == nil ? 1 : Int(nth ?? "")), (1...n).contains(first) else {
                return .failure(Invalid("Parcelas inválidas."))
            }
            row.n = n; row.first = first
        } else if let of {                                 // "3/10" sem o total de parcelas: o valor é o de uma
            if abs(v) * of.n > maxAmount { return .failure(Invalid("Valor total das parcelas muito alto.")) }
            row.n = of.n; row.first = of.k; row.each = true
        }
        if case .list(let l)? = o.all["dividir"] {              // as partes precisam somar o valor do item
            let parts = l.compactMap { Fields($0) }.compactMap { p in p.cents("valor").map { SplitPart(cat: p.text("pote"), v: abs($0) * (row.each ? row.n ?? 1 : 1)) } }
            if parts.count != l.count || parts.reduce(0, { $0 + $1.v }) != abs(v) * (row.each ? row.n ?? 1 : 1) {
                return .failure(Invalid("As partes da divisão não somam o valor total."))
            }
            if parts.count > 1 { row.split = parts } else if row.cat == nil { row.cat = parts.first?.cat }
        }
        row.note = o.text("observacao") ?? ""
        row.pj = o.flag("pj"); row.tax = o.cents("imposto").map(abs)
        if let inv = o.text("fatura") {
            if !invoiceMonth.test(inv) { return .failure(Invalid("Mês da fatura inválido (\(inv)).")) }
            row.inv = inv
        }
        return .success(row)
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
    private static let parcelUnitAfter = Rx("^\\s*(?:noites?|dias?|diarias?|horas?|hs?|semanas?|mes(?:es)?|anos?|polegadas?|pol\\.?|mm|cm|m|km|kg|g|mg|ml|l|litros?|metros?|pecas?|un(?:idades?)?|pessoas?|adultos?|criancas?|quartos?|ingressos?|vagas?|lugares?|andares?|gb|tb|mb|v|w|hp|\"|'')\\b", ci: true)
    private static let wordAfter = Rx("^\\s*[\\p{L}]", ci: true)
    /// `date`: "05/12" sem a palavra parcela, perto de 5 de dezembro, é a data da compra.
    /// Sem "parcela"/"parc", ignora medidas/quantidades ("3/4 polegada", "2 de 3 noites").
    public static func parcelOf(_ desc: String, date: String? = nil) -> (k: Int, n: Int)? {
        for hit in parcel.all(desc) {
            guard let k = Int(hit.groups[1] ?? ""), let n = Int(hit.groups[2] ?? ""), k >= 1, n >= 2, k <= n, n <= 48 else { continue }
            let explicit = hit.text.lowercased().contains("parc")
            if !explicit {
                if let date, hit.text.contains("/"), n == Int(date.dropFirst(5).prefix(2)), abs(k - Dates.day(date)) <= 3 { continue }
                let after = plain(String(desc[hit.range.upperBound...]))
                if parcelUnitAfter.test(after) { continue }
                // "2 de 3 noites", "1 de 4 dias": sem a palavra "parcela", "X de Y" seguido de texto não é parcela.
                if !hit.text.contains("/"), wordAfter.test(after) { continue }
            }
            return (k, n)
        }
        return nil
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
        let exact: [String: String], past: [(name: String, cat: String)], words: [(cat: String, res: [Rx], nums: [String])]
        init(_ b: Budget) {
            var exactMap: [String: String] = [:], looseList: [(name: String, cat: String)] = []
            for t in b.txList.reversed() where !t.desc.isEmpty && !t.isSplit {
                guard let cat = t.cat else { continue }
                let key = nameKey(t.desc)
                if exactMap[key] == nil {
                    exactMap[key] = cat
                    if key.count > 3 { looseList.append((key, cat)) }
                }
            }
            exact = exactMap
            past = looseList
            words = b.catList.filter { !$0.hidden }.map { c in
                let all = c.words.split(separator: ",").map { plain(String($0)) }.filter { !$0.isEmpty }
                return (c.id, all.filter { !digits.test($0) }.map { Rx("(^|\\W)" + NSRegularExpression.escapedPattern(for: $0)) }, all.filter { digits.test($0) })
            }
        }
        func guessByWords(_ desc: String) -> String? {
            let name = nameKey(desc), full = marks.replace(plain(desc), " ")
            if name.isEmpty { return nil }
            return words.first { w in w.res.contains { $0.test(name) } || w.nums.contains { inside(full, $0) } }?.cat
        }
        func guess(_ desc: String) -> String? {
            let name = nameKey(desc), full = marks.replace(plain(desc), " ")
            if name.isEmpty { return nil }
            if let hit = exact[name] { return hit }
            for p in past where inside(name, p.name) || inside(p.name, name) { return p.cat }
            return words.first { w in w.res.contains { $0.test(name) } || w.nums.contains { inside(full, $0) } }?.cat
        }
    }
    public static func guessCat(_ b: Budget, _ desc: String) -> String? { Guesser(b).guess(desc) }

    private static let refinanced = Rx("parcelamento.*(fatura|rotativo)|fatura parcelada")
    /// Diz se a descrição representa um parcelamento de fatura (e não uma compra parcelada comum).
    public static func isRefinanced(_ desc: String) -> Bool { refinanced.test(plain(desc)) }
    private static let refinancedCredit = Rx("(credito|estorno|abatimento).*parcelamento|parcelamento.*(credito|estorno)|fatura parcelada")
    private static let prevBalanceDesc = Rx("saldo.*(fatura anterior|anterior|financiado)")
    private static let payment = Rx("pagamento|pagto|pgto")
    private static let cardPayment = Rx("fatura|cartao (?:de )?credito|pagamento (?:de )?cartao|pagto cartao|pgto cartao")
    private static let utilityBill = Rx("\\b(telefonia|telefone|celular|energia|eletrica|agua|saneamento|gas|internet|banda larga|fibra|tv|assinatura|condominio|aluguel|escola|faculdade|mensalidade|plano|saude|seguro|vivo|claro|tim|oi|enel|light|cemig|copel|celesc|sabesp|sanepar|cedae|comgas|naturgy)\\b")
    private static let billWords = Rx("\\b(pagamento|pagto|pgto|pag|fatura|credito|debito|automatico|aut|conta|pix|de|da|do|em)\\b"), moved = Rx("\\b(pix|transf\\w*|ted|doc|tev)\\b")
    private static let cardNoise = Rx("^(banco|bank|cartao|credito|debito|conta|de|da|do|dos|das)$")
    private static let transferNoise = Rx("^(pix|enviado|enviada|recebido|recebida|transferencia|transf|ted|doc|tev|de|da|do|dos|das|para|por|via|pelo|pela|entre|contas?|proprias?|mesma|titularidade|qr|code|pagamento|pagto|pgto|em|na|no)$")

    /// Escolha da pessoa quando um pagamento de fatura sem "tipo" pode ser de mais de um cartão.
    public enum PaymentChoice: Equatable, Sendable { case card(String), expense }

    /// Palavras da contraparte em uma transferência/Pix (ex.: "Pix enviado Ana Exemplo" -> ["ana", "exemplo"]).
    private static func counterparty(_ desc: String) -> [String] {
        cleanName(desc).split(separator: " ").map(String.init).filter { $0.count > 1 && !transferNoise.test($0) }
    }
    /// Duas descrições de transferência falam da mesma pessoa/parte quando não há conflito de nomes.
    /// Retorna `nil` se incompatíveis (ex.: "Ana Exemplo" vs "Carlos Exemplo"); `true` se ambos têm nome compatível; `false` se ao menos um é genérico.
    private static func sameCounterparty(_ a: [String], _ b: [String]) -> Bool? {
        if a.isEmpty || b.isEmpty { return false }
        let sa = Set(a), sb = Set(b)
        return (sa.isSubset(of: sb) || sb.isSubset(of: sa)) ? true : nil
    }

    /// O que já se sabe de uma conta: identificadores, lançamentos e onde o saldo inicial começa a valer.
    private struct Side {
        var refs: [String: Set<Int>] = [:]
        var known: [(day: Int, v: Int, n: Int)] = []
        var byValue: [Int: [Int]] = [:]
        var consumed: Set<Int> = []
        var from = "", inv = ""
        /// Cartão já tem compras ou dívida lançada (não apenas pagamento vindo do extrato).
        var hasCharges = false
        init(_ b: Budget, _ a: Account) {
            func record(_ day: Int, _ v: Int, _ n: Int, ref: String? = nil) {
                let idx = known.count
                known.append((day, v, n))
                byValue[v, default: []].append(idx)
                if let ref { refs[ref, default: []].insert(v) }
            }
            for t in b.txList where t.acc == a.id || t.to == a.id {
                if a.isCard && t.acc == a.id && (t.kind == .expense || ((t.kind == .start || t.kind == .adjust) && t.v > 0)) { hasCharges = true }
                if t.kind == .refund { record(Dates.number(t.date), t.v, 1, ref: t.ref) }      // o banco credita de uma vez
                else if t.isPurchase {
                    for l in Engine.expand(t, b.accounts) { record(Dates.number(l.date), -l.out, l.n, ref: t.ref) }
                } else { record(Dates.number(t.date), Engine.effect(t, on: a.id), 1, ref: t.ref) }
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
    private static func matchCard(_ cards: [Account], name: String, desc: String, potWordHit: Bool) -> CardMatch {
        guard !cards.isEmpty else { return .none }
        let fullHits = cards.filter { inside(name, plain($0.name)) }
        if fullHits.count == 1 { return .one(fullHits[0].id) }
        if fullHits.count > 1 { return .many(fullHits.map(\.id)) }
        // Conta de consumo (ex.: "Pagamento fatura Telefonia Lua") sem "cartao" nem nome completo do cartão: não vira transferência para cartão.
        if !name.contains("cartao") && (potWordHit || utilityBill.test(name)) { return .none }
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

    private struct PairKey: Hashable { var kind: TxKind; var v: Int }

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

        // Detecta identificadores repetidos no mesmo arquivo para lançamentos distintos (ex.: FITID bugado no OFX).
        var refSig: [String: (date: String, v: Int)] = [:], badRefs = Set<String>()
        for line in rows {
            guard let ref = line.ref, !ref.isEmpty else { continue }
            if let prev = refSig[ref] {
                if prev.v != line.v || prev.date != line.date { badRefs.insert(ref) }
            } else { refSig[ref] = (line.date, line.v) }
        }

        // Crédito de parcelamento no mesmo arquivo: o parcelamento novo entra marcado (parcela já projetada continua "já lançado").
        let hasRefinanceCredit = rows.contains { r in
            let rv = flip && r.kind == nil ? -r.v : r.v
            let isCredit = r.kind == .refund || (r.kind == nil && rv > 0)
            return isCredit && refinancedCredit.test(plain(r.desc))
        }

        // Índice O(1) para parear transferências/Pix entre contas próprias.
        var transferPool: [PairKey: [Tx]] = [:]
        for t in b.tx.values where (t.kind == .income || t.kind == .expense) && t.tax == 0 && !t.isSplit && b.accounts[t.acc]?.type == .cash {
            if moved.test(plain(t.desc)) { transferPool[PairKey(kind: t.kind, v: t.v), default: []].append(t) }
        }

        // Passo 1: prepara cada linha candidata antes de casar duplicados globalmente por menor distância de data.
        struct Draft {
            var index: Int
            var r: StatementRow
            var a: Account
            var own: Account?
            var v: Int
            var name: String
            var cat: String?
            var tx: Tx
            var skip: String?
            var warn: String?
            var blocked: Bool
            var choices: [String]
            var missingTarget: String?
            var sum: Int
            var day: Int
        }

        var drafts: [Draft] = []
        drafts.reserveCapacity(rows.count)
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
            let cleanRef = r.ref.flatMap { badRefs.contains($0) ? nil : $0 }
            var tx = Tx(kind: r.kind ?? (v < 0 ? .expense : card ? .refund : .income), acc: a.id, v: r.kind == .adjust ? r.v : abs(v), date: r.date, desc: r.desc, ref: cleanRef, clr: !r.json)
            var skip: String?, warn: String?, blocked = false, choices: [String] = [], missingTarget: String? = nil
            if let origRef = r.ref, badRefs.contains(origRef) {
                warn = "o banco repetiu o identificador \"\(origRef)\" em lançamentos diferentes; confira antes de importar"
            }
            if card && tx.kind == .expense {                // "3/10" na descrição: o valor é o da parcela
                if let n = r.n { tx.n = n; tx.first = r.first; if r.each { tx.v *= n } } else if let p = parcelOf(r.desc, date: r.date) { tx.n = p.n; tx.first = p.k; tx.v *= p.n }
            }
            if card { tx.inv = r.inv }
            if card && r.kind == nil && v > 0 && payment.test(name) { blocked = true; skip = "pagamento: lance pela conta" }
            if !card && r.kind == nil && tx.kind == .expense && cat == nil && cardPayment.test(name) {
                switch matchCard(cards, name: name, desc: r.desc, potWordHit: guesser.guessByWords(r.desc) != nil) {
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
            } else if r.date == s.from && tx.kind != .adjust { warn = warn ?? "mesmo dia do saldo inicial" }
            if tx.kind == .transfer, let to = tx.to.flatMap({ b.accounts[$0] }), to.isCard, r.date < side(to).from {
                tx.kind = .expense; tx.to = nil; warn = "fatura de antes do começo no app"   // não abate a dívida informada depois
            }
            let many = tx.n > 1, one = many ? Engine.parcels(tx.v, tx.n)[tx.first - 1] : tx.v
            let sum = tx.kind == .adjust ? tx.v : (tx.kind == .refund ? tx.v : (v < 0 || tx.kind == .expense || tx.kind == .transfer ? -one : one))
            drafts.append(Draft(index: i, r: r, a: a, own: own, v: v, name: name, cat: cat, tx: tx, skip: skip, warn: warn, blocked: blocked, choices: choices, missingTarget: missingTarget, sum: sum, day: Dates.number(tx.date)))
        }

        // Passo 2: pareia duplicados por conta priorizando a menor distância de data (exato primeiro), em O(N).
        var matchedDrafts = Set<Int>()
        var draftsByAcc: [String: [Int]] = [:]
        for di in drafts.indices where !drafts[di].blocked && drafts[di].own != nil {
            draftsByAcc[drafts[di].a.id, default: []].append(di)
        }
        for (aid, dIndices) in draftsByAcc {
            guard var s = sides[aid], !s.known.isEmpty else { continue }
            var candidates: [(dist: Int, draftIdx: Int, knownIdx: Int)] = []
            for di in dIndices {
                let d = drafts[di], many = d.tx.n > 1
                let vRange = many ? (d.sum - 2)...(d.sum + 2) : d.sum...d.sum
                for val in vRange {
                    guard let kList = s.byValue[val] else { continue }
                    for ki in kList {
                        let k = s.known[ki], loose = many && k.n > 1
                        if !loose && val != d.sum { continue }
                        let dist = abs(k.day - d.day)
                        if dist <= (loose ? 35 : 3) { candidates.append((dist, di, ki)) }
                    }
                }
            }
            candidates.sort { ($0.dist, $0.draftIdx, $0.knownIdx) < ($1.dist, $1.draftIdx, $1.knownIdx) }
            for c in candidates {
                if matchedDrafts.contains(c.draftIdx) || s.consumed.contains(c.knownIdx) { continue }
                matchedDrafts.insert(c.draftIdx)
                s.consumed.insert(c.knownIdx)
            }
            sides[aid] = s
        }

        // Passo 3: aplica resultado de duplicados, estorno de compra parcelada, transferência entre contas e categorias.
        var out: [ImportRow] = [], used = Set<String>(), owed = Engine.receivables(b)
        out.reserveCapacity(drafts.count)
        for di in drafts.indices {
            var d = drafts[di]
            let a = d.a, card = a.isCard, s = side(a)
            let refHit: Bool
            if let ref = d.tx.ref, let prevVals = s.refs[ref] {
                if prevVals.contains(d.sum) { refHit = true }
                else {
                    refHit = false
                    d.tx.ref = nil
                    d.warn = "o banco repetiu o identificador \"\(ref)\" em outro lançamento; confira antes de importar"
                }
            } else { refHit = false }

            if matchedDrafts.contains(di) || refHit { d.skip = "já lançado"; d.choices = [] }
            else if card && d.tx.kind == .expense && d.skip == nil && s.hasCharges && !hasRefinanceCredit && refinanced.test(d.name) {
                d.skip = "se a dívida já está no app, use Parcelei a fatura no cartão"
            }

            // Estorno total de compra parcelada no mesmo cartão: anula as parcelas mês a mês mantendo o crédito inteiro na fatura.
            if card && d.tx.kind == .refund && d.tx.n == 1 && d.skip == nil {
                let rName = cleanName(d.r.desc)
                let existingPurchases = b.txList.filter { $0.acc == a.id && $0.kind == .expense && $0.n > 1 }
                let batchPurchases = drafts.filter { $0.a.id == a.id && $0.tx.kind == .expense && $0.tx.n > 1 && $0.skip == nil }.map(\.tx)
                let matches = (existingPurchases + batchPurchases).filter { p in
                    let pName = cleanName(p.desc)
                    guard !pName.isEmpty && (inside(rName, pName) || inside(pName, rName)) else { return false }
                    let lines = Engine.expand(p, b.accounts)
                    let remainingTotal = lines.reduce(0) { $0 + $1.out }
                    return p.v == d.tx.v || remainingTotal == d.tx.v
                }
                if matches.count == 1, let p = matches.first {
                    let remaining = max(1, p.n - p.first + 1)
                    d.tx.n = remaining
                    d.tx.first = min(remaining, max(1, Dates.diff(Dates.month(p.date), Dates.month(d.tx.date)) + 1))
                    d.warn = "estorno de compra parcelada: anula as \(remaining) parcelas mês a mês"
                }
            }

            // Dinheiro que saiu de uma conta sua e entrou em outra: junta os dois lançamentos em uma transferência.
            if !card && d.own != nil && d.r.kind == nil && d.skip == nil && (d.tx.kind == .income || d.tx.kind == .expense) && moved.test(d.name) {
                let other: TxKind = d.tx.kind == .income ? .expense : .income, day = Dates.number(d.r.date)
                let myParty = counterparty(d.r.desc)
                func far(_ t: Tx) -> Int { abs(Dates.number(t.date) - day) }
                let rawCandidates = (transferPool[PairKey(kind: other, v: d.tx.v)] ?? []).compactMap { t -> (tx: Tx, exact: Bool, dist: Int)? in
                    if used.contains(t.id) || t.acc == a.id { return nil }
                    let dist = far(t)
                    if dist > 3 { return nil }
                    guard let match = sameCounterparty(myParty, counterparty(t.desc)) else { return nil }
                    return (t, match, dist)
                }
                let sorted = rawCandidates.sorted {
                    if $0.exact != $1.exact { return $0.exact && !$1.exact }
                    return ($0.dist, $0.tx.id) < ($1.dist, $1.tx.id)
                }
                let ambiguous = sorted.count >= 2 && sorted[0].exact == sorted[1].exact && sorted[0].dist == sorted[1].dist && !sorted[0].exact
                if !ambiguous, let pair = sorted.first?.tx {
                    used.insert(pair.id)
                    d.warn = "transferência entre \(b.accounts[pair.acc]?.name ?? "") e \(a.name): junta com o que já estava lançado"
                    // Com o id do que já existia, gravar troca aquele lançamento em vez de criar outro.
                    d.tx = Tx(id: pair.id, kind: .transfer, acc: other == .expense ? pair.acc : a.id, to: other == .expense ? a.id : pair.acc, v: d.tx.v, date: pair.date, desc: d.tx.desc, ref: pair.ref ?? d.tx.ref, clr: d.tx.clr)
                }
            }

            if d.tx.kind == .transfer && (card || d.tx.to == nil || d.tx.to == d.tx.acc) { d.blocked = true; d.skip = card ? "transferência precisa sair de uma conta" : "conta de destino não encontrada" }
            if d.tx.kind == .income && card { d.blocked = true; d.skip = "renda não entra em cartão" }
            if (d.tx.kind == .income || d.tx.kind == .transfer) && d.r.date > today { d.blocked = true; d.skip = "data futura" }
            if d.own == nil { d.skip = "não achei a conta \"\(d.r.acc ?? "")\"" }
            d.tx.note = d.r.note
            if d.tx.kind == .income && !d.r.pj && d.skip == nil, let due = Engine.payback(owed, value: d.tx.v, date: d.tx.date, text: d.r.desc) {
                d.tx.payback = due.id
                d.warn = "devolução de \(due.tx.who.isEmpty ? "quem dividiu com você" : due.tx.who)"
                var left = d.tx.v                                     // uma dívida não é paga duas vezes pelo mesmo arquivo
                for i in owed.indices where owed[i].id == due.id || owed[i].tx.who == due.tx.who { let use = min(left, owed[i].left); owed[i].left -= use; left -= use }
                owed.removeAll { $0.left == 0 }
            }
            if d.tx.kind == .income && d.r.pj {
                d.tx.tax = b.settings.taxCat == nil ? 0 : min(d.tx.v, d.r.tax ?? b.companyTax(d.tx.v))
                d.tx.taxCat = d.tx.tax > 0 ? b.settings.taxCat : nil
                if d.tx.tax == 0 { d.warn = d.warn ?? "escolha o pote do imposto em Configurações para separar o da PJ" }
            }
            if d.tx.isPurchase, let split = d.r.split { d.tx.split = split.map { p in SplitPart(cat: p.cat.flatMap { b.pot(named: $0)?.id }, v: p.v) } }
            else if d.tx.isPurchase { d.tx.cat = d.cat ?? guesser.guess(d.r.desc) }
            out.append(ImportRow(id: d.index, tx: d.tx, skip: d.skip, warn: d.skip == nil ? d.warn : nil, on: d.skip == nil, blocked: d.blocked, choices: d.choices, missingTarget: d.missingTarget))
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

    /// Contexto reutilizável para interpretar texto e sugerir potes sem recompilar expressões nem reordenar o histórico.
    public struct TextParser {
        private struct AccountEntry {
            let account: Account
            let firstCore: String?
            let fullNames: [String]
            let wordChecks: [(word: String, prep: Rx, notPlace: Bool)]
        }

        private let guesser: Guesser
        private let accounts: [AccountEntry]

        public init(_ b: Budget) {
            let guesser = Guesser(b)
            self.guesser = guesser
            self.accounts = b.accountList.filter { !$0.archived }.map { a in
                let plainName = Importer.plain(a.name)
                let core = plainName.split(separator: " ").map(String.init).filter { $0.count > 1 && !Importer.generic.test($0) }
                let fullNames = core.isEmpty ? [] : [plainName, core.joined(separator: " ")]
                let checks: [(word: String, prep: Rx, notPlace: Bool)] = core.isEmpty ? [] : core.compactMap { w in
                    guard w != "mercado" && w != "pago" else { return nil }
                    let prep = Rx(" (?:no|na|pelo|pela|conta|cartao|banco|credito|debito|pix) \(NSRegularExpression.escapedPattern(for: w)) ")
                    return (w, prep, guesser.guessByWords(w) == nil)
                }
                return AccountEntry(account: a, firstCore: core.first, fullNames: fullNames, wordChecks: checks)
            }
        }

        public func guessCat(_ desc: String) -> String? { guesser.guess(desc) }

        public func parseText(_ text: String, today: String, value: Int? = nil, usual: String? = nil) -> Tx {
            // Cada pedaço entendido vira uma marca: ¦ (valor, data, parcelas) ou § (conta). Preposição só sai quando está colada em uma marca.
            var s = " " + Importer.noise.replace(Importer.plain(text), " ") + " ", date = today, n = 1
            let each = Importer.perParcel.test(s)                  // "10x de 250" dá o valor da parcela
            if let m = Importer.times.first(s), let k = Int(m.groups[1] ?? ""), (1...48).contains(k) { n = k; s = s.replacingCharacters(in: m.range, with: " ¦ ") }
            if Importer.before.test(s) { date = Dates.add(days: -2, to: today); s = Importer.before.replaceFirst(s, " ¦ ") }
            else if Importer.yesterday.test(s) { date = Dates.add(days: -1, to: today); s = Importer.yesterday.replaceFirst(s, " ¦ ") }
            else if let m = Importer.onDay.first(s), let d = Int(m.groups[1] ?? ""), (1...31).contains(d) {
                let here = "\(Dates.month(today))-\(pad(d))", past = here <= today ? here : "\(Dates.add(Dates.month(today), -1))-\(pad(d))"
                if Dates.isDate(past) { date = past; s = s.replacingCharacters(in: m.range, with: " ¦ ") }
            }
            s = Importer.spaces.replace(Importer.todayWord.replaceFirst(s, " ¦ "), " ")

            // Conta: vale mais o nome inteiro, depois uma palavra dele após "no" ou "cartão", depois uma palavra solta que não pareça um lugar.
            var found: AccountEntry?, best = 0, cut = ""
            for entry in accounts {
                if entry.fullNames.isEmpty { continue }
                func look(_ w: String, _ score: Int) { if score + w.count > best { found = entry; best = score + w.count; cut = w } }
                for w in entry.fullNames where s.contains(" \(w) ") { look(w, 200) }
                for check in entry.wordChecks {        // "no mercado" é o lugar; a conta Mercado Pago só pelo nome inteiro
                    if check.prep.test(s) { look(check.word, 100) }
                    else if s.contains(" \(check.word) ") && check.notPlace { look(check.word, 0) }
                }
            }
            var acc = found?.account
            let wantsCard = n > 1 || Importer.credit.test(s), wantsCash = Importer.debit.test(s) || (acc != nil && (cut.hasPrefix("conta ") || s.contains(" conta \(cut) ")))
            if let found {                                         // "nubank" pode ser a conta ou o cartão
                if let r = s.range(of: " \(cut) ", options: .backwards) { s.replaceSubrange(r, with: " § ") }
                let twins = accounts.filter { $0.firstCore == found.firstCore }
                if let pick = twins.first(where: { $0.account.type == (wantsCash ? .cash : .card) }), wantsCard || wantsCash || twins.count > 1 { acc = pick.account }
            } else if let a = accounts.first(where: { $0.account.id == usual })?.account, (wantsCash ? !a.isCard : (!wantsCard || a.isCard)) { acc = a }
            else { acc = accounts.first { $0.account.type == (wantsCash ? .cash : .card) }?.account ?? accounts.first?.account }

            let nums = Importer.number.all(s), pick: Rx.Match?
            if let value { pick = nums.last(where: { $0.text.hasPrefix("r$") || Importer.money($0.groups[1]) == value }) } else {
                let tests: [(Rx.Match) -> Bool] = [{ $0.text.hasPrefix("r$") }, { Importer.isReal.test(String(s[$0.range.upperBound...])) }, { Importer.decimals.test($0.groups[1] ?? "") }]
                pick = tests.lazy.compactMap { t in nums.last(where: t) }.first ?? nums.last
            }
            var v = value ?? 0
            if let pick {
                if value == nil { v = Importer.money(pick.groups[1]) ?? 0; if n > 1 && each { v *= n } }
                s = s.replacingCharacters(in: pick.range, with: " ¦ ")
            }
            let income = Importer.gain.test(s)
            s = Importer.spaces.replace(Importer.verbs.replace(s, " ¦ "), " ")
            while true {
                let next = Importer.spaces.replace(Importer.kindAfter.replace(Importer.kindBefore.replace(Importer.linkAfter.replace(Importer.linkBefore.replace(s, " "), "$1"), " "), "$1"), " ")
                if next == s { break }
                s = next
            }
            let desc = Importer.ends.replace(Importer.spaces.replace(Importer.noise.replace(s, " "), " ").trimmingCharacters(in: .whitespaces), "")
            if income && acc?.type != .cash, let c = accounts.first(where: { $0.account.type == .cash })?.account { acc = c }
            if acc?.isCard != true { n = 1 }
            let typed = Importer.typedSpace.split(text)            // devolve os acentos que a pessoa digitou
            let full = desc.split(separator: " ").map { w in typed.first { Importer.plain($0) == w } ?? String(w) }.joined(separator: " ")
            return Tx(kind: income ? .income : .expense, acc: acc?.id ?? "", cat: income ? nil : guesser.guess(desc), v: v, date: date, desc: full.prefix(1).uppercased() + full.dropFirst(), n: n)
        }
    }

    /// "tênis 600 em 6x nubank" → rascunho para a pessoa conferir. Valor zero: não entendeu o valor.
    /// `value`: o valor já digitado à mão. A frase continua preenchendo o resto, e "Posto 24 horas" mantém o 24.
    /// `usual`: a conta que vale quando a frase não cita nenhuma.
    public static func parseText(_ b: Budget, _ text: String, today: String, value: Int? = nil, usual: String? = nil) -> Tx {
        TextParser(b).parseText(text, today: today, value: value, usual: usual)
    }
}
