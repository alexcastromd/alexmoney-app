// Leitura de extratos (OFX, CSV), duplicados e lançamento por texto. Funções puras.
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
    public init(date: String, v: Int, desc: String, ref: String? = nil) { self.date = date; self.v = v; self.desc = desc; self.ref = ref }
}

public struct ImportRow: Identifiable, Sendable {
    public var id: Int
    public var tx: Tx
    public var skip: String?
    public var on: Bool
    /// Pagamento que aparece na fatura: deve ser lançado pela conta, não daqui.
    public var isCardPayment: Bool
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
    private static let hId = [Rx("^(identificador|id|documento)$")], hParcel = [Rx("^parcela")], parcelCell = Rx("\\d\\s*(/|de)\\s*\\d"), balance = Rx("^saldo\\b")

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

    public static func parseFile(_ text: String) -> [StatementRow] { isOFX.test(text) ? parseOFX(text) : parseCSV(text) }

    // ---------- nomes e categorias ----------
    private static let parcel = Rx("(?:parcela|parc\\.?)?\\s*\\(?\\b(\\d{1,2})\\s*(?:/|de)\\s*(\\d{1,2})\\b\\)?", ci: true), symbols = Rx("[\\d*#./-]+")
    public static func parcelOf(_ desc: String) -> (k: Int, n: Int)? {
        guard let g = parcel.first(desc)?.groups, let k = Int(g[1] ?? ""), let n = Int(g[2] ?? ""), k >= 1, n >= 2, k <= n, n <= 48 else { return nil }
        return (k, n)
    }
    static func cleanName(_ desc: String) -> String {
        spaces.replace(symbols.replace(parcel.replaceFirst(plain(desc), " "), " "), " ").trimmingCharacters(in: .whitespaces)
    }

    /// Aprende com o que já foi categorizado: mesmo nome → mesma categoria da última vez.
    struct Guesser {
        let past: [(name: String, cat: String)], words: [(cat: String, res: [Rx])]
        init(_ b: Budget) {
            past = b.txList.reversed().compactMap { t in t.desc.isEmpty || t.isSplit ? nil : t.cat.map { (cleanName(t.desc), $0) } }
            words = b.catList.filter { !$0.hidden }.map { c in
                (c.id, c.words.split(separator: ",").map { Rx("(^|\\W)" + NSRegularExpression.escapedPattern(for: plain(String($0)))) })
            }
        }
        func guess(_ desc: String) -> String? {
            let name = cleanName(desc)
            if name.isEmpty { return nil }
            var loose: String?
            for p in past {
                if p.name == name { return p.cat }
                if loose == nil && p.name.count > 3 && (name.contains(p.name) || p.name.contains(name)) { loose = p.cat }
            }
            return loose ?? words.first { $0.res.contains { $0.test(name) } }?.cat
        }
    }
    public static func guessCat(_ b: Budget, _ desc: String) -> String? { Guesser(b).guess(desc) }

    private static let payment = Rx("pagamento|pagto|pgto"), cardPayment = Rx("fatura|cartao de credito|pagto cartao|pgto cartao")

    /// Transforma linhas do arquivo em lançamentos propostos, marcando os que já existem.
    /// flip: a fatura traz compras como valores positivos (CSV do Nubank).
    public static func propose(_ b: Budget, _ accId: String, _ rows: [StatementRow], flip: Bool) -> [ImportRow] {
        let card = b.isCard(accId), guesser = Guesser(b)
        var refs = Set<String>(), known: [(day: Int, v: Int, n: Int)] = []
        for t in b.txList where t.acc == accId || t.to == accId {
            if let r = t.ref { refs.insert(r) }
            if t.isPurchase {
                if t.kind == .refund { known.append((Dates.number(t.date), t.v, 1)); continue }   // o banco credita de uma vez
                for l in Engine.expand(t, b.accounts) { known.append((Dates.number(l.date), -l.out, l.n)) }
            } else { known.append((Dates.number(t.date), Engine.effect(t, on: accId), 1)) }
        }
        let cards = b.accountList.filter { $0.isCard && !$0.archived }
        return rows.enumerated().map { i, r in
            let v = flip ? -r.v : r.v, name = plain(r.desc), par = card ? parcelOf(r.desc) : nil, day = Dates.number(r.date)
            let hit = known.firstIndex { k in
                let loose = par != nil && k.n > 1
                return abs(k.v - v) <= (loose ? 2 : 0) && abs(k.day - day) <= (loose ? 35 : 3)
            }
            var skip = (r.ref.map(refs.contains) ?? false) || hit != nil ? "já lançado" : nil
            if let hit { known.remove(at: hit) }            // cada lançamento existente só "consome" uma linha
            var tx = Tx(kind: v < 0 ? .expense : card ? .refund : .income, acc: accId, v: abs(v), date: r.date, desc: r.desc, ref: r.ref, clr: true)
            let isPayment = card && v > 0 && payment.test(name)
            if isPayment { skip = skip ?? "pagamento: lance pela conta" }
            if !card && v < 0 && cardPayment.test(name), let to = cards.first(where: { name.contains(plain($0.name).split(separator: " ").first ?? "\u{0}") }) ?? cards.first {
                tx.kind = .transfer; tx.to = to.id
            }
            if tx.isPurchase { tx.cat = guesser.guess(r.desc) }
            if let par, tx.kind == .expense { tx.n = par.n; tx.first = par.k; tx.v *= par.n }
            return ImportRow(id: i, tx: tx, skip: skip, on: skip == nil, isCardPayment: isPayment)
        }
    }

    // ---------- frase ----------
    private static let perParcel = Rx("\\d ?x de "), times = Rx("\\b(?:em |de )?(\\d{1,2}) ?x\\b"), onDay = Rx("\\bdia (\\d{1,2})\\b")
    private static let before = Rx("\\banteontem\\b"), yesterday = Rx("\\bontem\\b"), todayWord = Rx("\\bhoje\\b"), generic = Rx("^(conta|cartao|de|do|da)$")
    private static let credit = Rx("\\b(credito|cartao)\\b"), debit = Rx("\\b(pix|debito|dinheiro)\\b"), gain = Rx("\\b(recebi|caiu|entrou|salario|bolsa)\\b")
    private static let number = Rx("(?:r\\$ ?)?((?:\\d{1,3}(?:\\.\\d{3})+|\\d+)(?:[.,]\\d{1,2})?)(?= |$)")
    private static let filler = Rx("\\b(reais|real|no|na|em|de|do|da|com|pix|debito|credito|cartao|gastei|paguei|comprei|recebi|caiu|entrou)\\b")

    /// "tênis 600 em 6x nubank" → rascunho para a pessoa conferir. Valor zero: não entendeu o valor.
    public static func parseText(_ b: Budget, _ text: String, today: String) -> Tx {
        var s = " " + plain(text) + " ", date = today, n = 1
        let each = perParcel.test(s)                          // "10x de 250" dá o valor da parcela
        let accs = b.accountList.filter { !$0.archived }
        if let m = times.first(s), let k = Int(m.groups[1] ?? ""), (1...48).contains(k) { n = k; s = s.replacingCharacters(in: m.range, with: " ") }
        if before.test(s) { date = Dates.add(days: -2, to: today); s = before.replaceFirst(s, " ") }
        else if yesterday.test(s) { date = Dates.add(days: -1, to: today); s = yesterday.replaceFirst(s, " ") }
        else if let m = onDay.first(s), let d = Int(m.groups[1] ?? ""), (1...31).contains(d) {
            let here = "\(Dates.month(today))-\(pad(d))", past = here <= today ? here : "\(Dates.add(Dates.month(today), -1))-\(pad(d))"
            if Dates.isDate(past) { date = past; s = s.replacingCharacters(in: m.range, with: " ") }
        }
        s = todayWord.replaceFirst(s, " ")

        var acc: Account?, best = 0
        for a in accs {
            let name = plain(a.name)
            for w in [name] + name.split(separator: " ").map(String.init) where w.count > 1 && w.count > best && !generic.test(w) && s.contains(" \(w) ") { acc = a; best = w.count }
        }
        let wantsCard = n > 1 || credit.test(s), wantsCash = debit.test(s)
        func firstWord(_ a: Account) -> String { plain(a.name).split(separator: " ").first.map(String.init) ?? "" }
        if let found = acc {                                  // "nubank" pode ser a conta ou o cartão
            let twins = accs.filter { firstWord($0) == firstWord(found) }
            if let pick = twins.first(where: { $0.type == (wantsCash ? .cash : .card) }), wantsCard || wantsCash || twins.count > 1 { acc = pick }
            for w in plain(acc!.name).split(separator: " ") { if let r = s.range(of: " \(w) ") { s.replaceSubrange(r, with: " ") } }
        } else { acc = accs.first { $0.type == (wantsCash ? .cash : .card) } ?? accs.first }

        let nums = number.all(s)
        var v = 0
        if let pick = nums.first(where: { $0.text.hasPrefix("r$") }) ?? nums.last {
            v = money(pick.groups[1]) ?? 0
            s = s.replacingCharacters(in: pick.range, with: " ")
            if n > 1 && each { v *= n }
        }
        let income = gain.test(s)
        let desc = spaces.replace(filler.replace(s, " "), " ").trimmingCharacters(in: .whitespaces)
        if income && acc?.type != .cash, let c = accs.first(where: { $0.type == .cash }) { acc = c }
        if acc?.isCard != true { n = 1 }
        let typed = text.split(whereSeparator: \.isWhitespace).map(String.init)       // devolve os acentos que a pessoa digitou
        let full = desc.split(separator: " ").map { w in typed.first { plain($0) == w } ?? String(w) }.joined(separator: " ")
        return Tx(kind: income ? .income : .expense, acc: acc?.id ?? "", cat: income ? nil : guessCat(b, desc), v: v, date: date, desc: full.prefix(1).uppercased() + full.dropFirst(), n: n)
    }
}
