// Leitura e escrita da cópia v2: { app, date, meta, docs, iphone?, history? }.
// Continua lendo cópias v1 (web e iPhone antigos), inclusive com itens nulos e `iphone.previous`.
import Foundation

let maxAmount = 1_000_000_000_000   // teto por valor, para uma conta nunca estourar o inteiro

public enum BackupError: Error, Equatable, Sendable {
    case notABackup
    case newer
    case corrupted(String)
    case tooLarge
}

extension KeyedDecodingContainer {
    fileprivate func get<T: Decodable>(_ key: Key, _ fallback: T) throws -> T { try decodeIfPresent(T.self, forKey: key) ?? fallback }
    fileprivate func opt<T: Decodable>(_ key: Key) throws -> T? { try decodeIfPresent(T.self, forKey: key) }
}

private func check(_ ok: Bool, _ message: String = "Os dados da cópia estão inválidos.") throws {
    if !ok { throw BackupError.corrupted(message) }
}
private func amount(_ v: Int) throws -> Int {
    try check(abs(v) <= maxAmount, "Um valor da cópia passa do limite permitido.")
    return v
}

extension Tx: Codable {
    enum CodingKeys: String, CodingKey { case kind, acc, to, cat, v, date, desc, n, first, inv, ref, tax, taxCat, split, clr, note, moved, share, who, payback }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let n = try c.get(.n, 1)
        let first = try c.get(.first, 1)
        try check((1...48).contains(n), "Número de parcelas fora do limite (1 a 48).")
        try check((1...n).contains(first), "Parcela inicial fora do total de parcelas.")
        let v = try amount(c.decode(Int.self, forKey: .v))
        let tax = try amount(c.get(.tax, 0))
        let moved = try amount(c.get(.moved, 0))
        let share = try amount(c.get(.share, 0))
        let inv = try c.opt(.inv) as String?
        if let inv { try check(Dates.isReasonableMonth(inv), "Mês de fatura inválido em um lançamento.") }
        let split = try c.opt(.split) as [SplitPart]?
        for p in split ?? [] { _ = try amount(p.v) }
        self.init(
            kind: try c.decode(TxKind.self, forKey: .kind),
            acc: try c.get(.acc, ""),
            to: try c.opt(.to),
            cat: try c.opt(.cat),
            v: v,
            date: try c.get(.date, ""),
            desc: try c.get(.desc, ""),
            n: n,
            first: first,
            inv: inv,
            ref: try c.opt(.ref),
            tax: tax,
            taxCat: try c.opt(.taxCat),
            split: split,
            clr: try c.get(.clr, false),
            note: try c.get(.note, ""),
            moved: moved,
            share: share,
            who: try c.get(.who, ""),
            payback: try c.opt(.payback)
        )
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(acc, forKey: .acc)
        try c.encodeIfPresent(to, forKey: .to)
        try c.encodeIfPresent(cat, forKey: .cat)
        try c.encode(v, forKey: .v)
        if !date.isEmpty { try c.encode(date, forKey: .date) }
        if !desc.isEmpty { try c.encode(desc, forKey: .desc) }
        if n != 1 { try c.encode(n, forKey: .n) }
        if first != 1 { try c.encode(first, forKey: .first) }
        try c.encodeIfPresent(inv, forKey: .inv)
        try c.encodeIfPresent(ref, forKey: .ref)
        if tax != 0 { try c.encode(tax, forKey: .tax) }
        try c.encodeIfPresent(taxCat, forKey: .taxCat)
        try c.encodeIfPresent(split, forKey: .split)
        if clr { try c.encode(clr, forKey: .clr) }
        if !note.isEmpty { try c.encode(note, forKey: .note) }
        if moved != 0 { try c.encode(moved, forKey: .moved) }
        if share != 0 {
            try c.encode(share, forKey: .share)
            if !who.isEmpty { try c.encode(who, forKey: .who) }
        } else if kind == .income && !who.isEmpty { try c.encode(who, forKey: .who) }
        try c.encodeIfPresent(payback, forKey: .payback)
    }
}

extension Account: Codable {
    enum CodingKeys: String, CodingKey { case name, type, close, due, ord, archived, checked, minPct, rate }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let close = try c.get(.close, 1)
        let due = try c.get(.due, 1)
        try check((1...31).contains(close), "Dia de fechamento inválido em um cartão.")
        try check((1...31).contains(due), "Dia de vencimento inválido em um cartão.")
        let checked = try c.opt(.checked) as String?
        if let checked, !checked.isEmpty {
            try check(Dates.isReasonableDate(checked), "Data de conferência inválida em uma conta.")
        }
        let minPct = try c.opt(.minPct) as Double?
        if let minPct { try check(minPct >= 1 && minPct <= 100, "Percentual mínimo inválido em um cartão.") }
        let rate = try c.opt(.rate) as Double?
        if let rate { try check(rate >= 0 && rate <= 30, "Taxa de juros inválida em um cartão.") }
        self.init(
            name: try c.get(.name, ""),
            type: try c.decode(AccountType.self, forKey: .type),
            close: close,
            due: due,
            ord: try c.get(.ord, 0),
            archived: try c.get(.archived, false),
            checked: checked,
            minPct: minPct,
            rate: rate
        )
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(type, forKey: .type)
        if ord != 0 { try c.encode(ord, forKey: .ord) }
        if archived { try c.encode(archived, forKey: .archived) }
        try c.encodeIfPresent(checked, forKey: .checked)
        if isCard {
            try c.encode(close, forKey: .close)
            try c.encode(due, forKey: .due)
            try c.encodeIfPresent(minPct, forKey: .minPct)
            try c.encodeIfPresent(rate, forKey: .rate)
        }
    }
}

extension Goal: Codable {
    enum CodingKeys: String, CodingKey { case t, v, by, rep, since, cap, bal }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let v = try amount(c.decode(Int.self, forKey: .v))
        let by = try c.opt(.by) as String?
        let since = try c.opt(.since) as String?
        let rep = try c.opt(.rep) as Int?
        let cap = try c.opt(.cap) as Int?
        if let cap { try check(cap > 0 && cap <= maxAmount, "Limite de meta inválido.") }
        if let by { try check(Dates.isReasonableMonth(by), "Mês-alvo inválido em uma meta.") }
        if let since { try check(Dates.isReasonableMonth(since), "Mês inicial inválido em uma meta.") }
        if let rep { try check(rep > 0 && rep <= 120, "Repetição inválida em uma meta.") }
        self.init(
            t: try c.decode(GoalKind.self, forKey: .t),
            v: v,
            by: by,
            rep: rep,
            since: since,
            cap: cap,
            bal: try c.get(.bal, false)
        )
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(t, forKey: .t)
        try c.encode(v, forKey: .v)
        try c.encodeIfPresent(by, forKey: .by)
        try c.encodeIfPresent(rep, forKey: .rep)
        try c.encodeIfPresent(since, forKey: .since)
        try c.encodeIfPresent(cap, forKey: .cap)
        if bal { try c.encode(bal, forKey: .bal) }
    }
}

extension Pot: Codable {
    enum CodingKeys: String, CodingKey { case name, group, words, ord, hidden, target, icon, note, snooze, pinned, essential }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let snooze = try c.opt(.snooze) as String?
        if let snooze, !snooze.isEmpty {
            try check(Dates.isReasonableMonth(snooze), "Mês de adiamento inválido em um pote.")
        }
        self.init(
            name: try c.get(.name, ""),
            group: try c.get(.group, "Geral"),
            words: try c.get(.words, ""),
            ord: try c.get(.ord, 0),
            hidden: try c.get(.hidden, false),
            target: try c.opt(.target),
            icon: try c.opt(.icon),
            note: try c.get(.note, ""),
            snooze: snooze,
            pinned: try c.get(.pinned, false),
            essential: try c.get(.essential, false)
        )
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        // Mantém `group` sempre gravado porque a leitura usa "Geral" quando o campo falta.
        try c.encode(group, forKey: .group)
        if !words.isEmpty { try c.encode(words, forKey: .words) }
        if ord != 0 { try c.encode(ord, forKey: .ord) }
        if hidden { try c.encode(hidden, forKey: .hidden) }
        try c.encodeIfPresent(target, forKey: .target)
        try c.encodeIfPresent(icon, forKey: .icon)
        if !note.isEmpty { try c.encode(note, forKey: .note) }
        try c.encodeIfPresent(snooze, forKey: .snooze)
        if pinned { try c.encode(pinned, forKey: .pinned) }
        if essential { try c.encode(essential, forKey: .essential) }
    }
}

extension Loan: Codable {
    enum CodingKeys: String, CodingKey { case name, cat, parcel, left, rate, day, since, acc, next }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let parcel = try amount(c.decode(Int.self, forKey: .parcel))
        let left = try c.get(.left, 0)
        let rate = try c.get(.rate, 0.0)
        let day = try c.get(.day, 1)
        let since = try c.get(.since, "")
        try check(parcel >= 0, "Valor de parcela inválido em um empréstimo.")
        try check((0...1200).contains(left), "Número de parcelas restantes inválido em um empréstimo.")
        try check(rate >= 0 && rate <= 100, "Taxa de juros inválida em um empréstimo.")
        try check((1...31).contains(day), "Dia de vencimento inválido em um empréstimo.")
        if !since.isEmpty { try check(Dates.isReasonableDate(since), "Data de início inválida em um empréstimo.") }
        let next = try c.opt(.next) as String?
        if let next { try check(Dates.isReasonableMonth(next), "Mês do débito automático inválido em um empréstimo.") }
        self.init(name: try c.get(.name, ""), cat: try c.decode(String.self, forKey: .cat), parcel: parcel, left: left, rate: rate, day: day, since: since, acc: try c.opt(.acc), next: next)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if !name.isEmpty { try c.encode(name, forKey: .name) }
        try c.encode(cat, forKey: .cat)
        try c.encode(parcel, forKey: .parcel)
        try c.encode(left, forKey: .left)
        if rate != 0 { try c.encode(rate, forKey: .rate) }
        try c.encode(day, forKey: .day)
        if !since.isEmpty { try c.encode(since, forKey: .since) }
        try c.encodeIfPresent(acc, forKey: .acc)
        try c.encodeIfPresent(next, forKey: .next)
    }
}

extension Recurring: Codable {
    enum CodingKeys: String, CodingKey { case freq, day, next, ask, postponed, nth }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let next = try c.decode(String.self, forKey: .next)
        try check(Dates.isReasonableDate(next), "Próxima data inválida em um agendamento.")
        let day = try c.opt(.day) as Int?
        if let day { try check((1...31).contains(day), "Dia inválido em um agendamento.") }
        let ask = try c.get(.ask, false)
        let postponed = try c.opt(.postponed) as String?
        if let postponed, !postponed.isEmpty {
            try check(Dates.isReasonableDate(postponed), "Data de adiamento inválida em um agendamento.")
        }
        let nth = try c.opt(.nth) as Int?
        if let nth { try check((1...10).contains(nth), "Dia útil inválido em um agendamento.") }
        self.init(tx: try Tx(from: decoder), freq: try c.decode(Frequency.self, forKey: .freq), day: day, next: next, ask: ask, postponed: postponed, nth: nth)
    }
    public func encode(to encoder: Encoder) throws {
        try tx.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(freq, forKey: .freq)
        try c.encode(day, forKey: .day)
        try c.encode(next, forKey: .next)
        if ask { try c.encode(ask, forKey: .ask) }
        try c.encodeIfPresent(postponed, forKey: .postponed)
        try c.encodeIfPresent(nth, forKey: .nth)
    }
}

extension IncomePlan: Codable {
    enum CodingKeys: String, CodingKey { case month, date, values }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let month = try c.decode(String.self, forKey: .month), date = try c.decode(String.self, forKey: .date)
        try check(Dates.isReasonableMonth(month) && Dates.isReasonableDate(date), "Data inválida no plano do próximo dinheiro.")
        self.init(month: month, date: date, values: try c.get(.values, [String: Int]()).mapValues(amount))
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(month, forKey: .month)
        try c.encode(date, forKey: .date)
        try c.encode(values, forKey: .values)
    }
}

extension Settings: Codable {
    enum CodingKeys: String, CodingKey { case taxCat, taxPct, plan }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let pct = try c.get(.taxPct, 0.0)
        try check(pct >= 0 && pct <= 100, "Percentual de imposto inválido.")
        self.init(taxCat: try c.opt(.taxCat), taxPct: pct, plan: try c.opt(.plan))
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(taxCat, forKey: .taxCat)
        if taxPct != 0 { try c.encode(taxPct, forKey: .taxPct) }
        try c.encodeIfPresent(plan, forKey: .plan)
    }
}

private struct BaseDoc: Codable {
    var v: Int? = Backup.currentVersion
    var settings: Settings?
    var groups: [String]?
    var accounts: [String: Account?]?
    var cats: [String: Pot?]?
    var loans: [String: Loan?]?
    var recs: [String: Recurring?]?
}

private struct MonthDoc: Codable {
    var assigned: [String: Int?]?
    var tx: [String: Tx?]?
    var envelopes: [String: Int?]?

    enum CodingKeys: String, CodingKey { case assigned, tx, envelopes }
    init(assigned: [String: Int?]? = nil, tx: [String: Tx?]? = nil) {
        self.assigned = assigned
        self.tx = tx
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let assigned, !assigned.isEmpty { try c.encode(assigned, forKey: .assigned) }
        if let tx, !tx.isEmpty { try c.encode(tx, forKey: .tx) }
        if let envelopes, !envelopes.isEmpty { try c.encode(envelopes, forKey: .envelopes) }
    }
}

private struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

public struct BackupCounts: Codable, Equatable, Sendable {
    public var accounts: Int
    public var pots: Int
    public var loans: Int
    public var recs: Int
    public var tx: Int
    public var months: Int
    public var events: Int
    public init(accounts: Int, pots: Int, loans: Int, recs: Int, tx: Int, months: Int, events: Int) {
        self.accounts = accounts
        self.pots = pots
        self.loans = loans
        self.recs = recs
        self.tx = tx
        self.months = months
        self.events = events
    }
}

public struct BackupIntegrity: Codable, Equatable, Sendable {
    public var algorithm: String
    public var docs: String
    public var iphone: String?
    public var history: String?
    public init(algorithm: String = "sha256", docs: String, iphone: String? = nil, history: String? = nil) {
        self.algorithm = algorithm
        self.docs = docs
        self.iphone = iphone
        self.history = history
    }

    enum CodingKeys: String, CodingKey { case algorithm, docs, iphone, history }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(algorithm, forKey: .algorithm)
        try c.encode(docs, forKey: .docs)
        try c.encodeIfPresent(iphone, forKey: .iphone)
        try c.encodeIfPresent(history, forKey: .history)
    }
}

public struct BackupMeta: Codable, Equatable, Sendable {
    public var version: Int
    public var exportedAt: String?
    public var source: String?
    public var appVersion: String?
    public var counts: BackupCounts?
    public var integrity: BackupIntegrity?
    public init(version: Int, exportedAt: String? = nil, source: String? = nil, appVersion: String? = nil, counts: BackupCounts? = nil, integrity: BackupIntegrity? = nil) {
        self.version = version
        self.exportedAt = exportedAt
        self.source = source
        self.appVersion = appVersion
        self.counts = counts
        self.integrity = integrity
    }

    enum CodingKeys: String, CodingKey { case version, exportedAt, source, appVersion, counts, integrity }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try c.encodeIfPresent(exportedAt, forKey: .exportedAt)
        try c.encodeIfPresent(source, forKey: .source)
        try c.encodeIfPresent(appVersion, forKey: .appVersion)
        try c.encodeIfPresent(counts, forKey: .counts)
        try c.encodeIfPresent(integrity, forKey: .integrity)
    }
}

/// O que o iPhone guarda fora do orçamento e vai junto na cópia. A versão web ignora.
public struct Phone: Codable, Equatable, Sendable {
    public var theme: String?
    /// Mês cuja virada a pessoa já viu.
    public var turned: String?
    /// Botão de olho em Contas (ocultar empréstimos, faturas parceladas e parcelas futuras).
    public var hideDebts: Bool?
    /// Avisos locais de vencimento.
    public var dueNotices: Bool?
    /// Preferência de modo no iPhone (true = Envelopes, false = Potes).
    public var envelopesMode: Bool?
    /// Mantido só para ler cópias v1 antigas. Nunca é gravado na exportação.
    public var previous: String?

    public init(theme: String? = nil, turned: String? = nil, hideDebts: Bool? = nil, dueNotices: Bool? = nil, envelopesMode: Bool? = nil, previous: String? = nil) {
        self.theme = theme
        self.turned = turned
        self.hideDebts = hideDebts
        self.dueNotices = dueNotices
        self.envelopesMode = envelopesMode
        self.previous = previous
    }

    public var isEmpty: Bool {
        theme == nil && turned == nil && hideDebts == nil && dueNotices == nil && envelopesMode == nil
    }

    enum CodingKeys: String, CodingKey { case theme, turned, hideDebts, dueNotices, envelopesMode, previous }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(theme, forKey: .theme)
        try c.encodeIfPresent(turned, forKey: .turned)
        try c.encodeIfPresent(hideDebts, forKey: .hideDebts)
        try c.encodeIfPresent(dueNotices, forKey: .dueNotices)
        try c.encodeIfPresent(envelopesMode, forKey: .envelopesMode)
        // `previous` nunca é exportado para não vazar o orçamento antigo dentro de uma cópia nova.
    }
}

/// Uma cópia lida, ainda não aplicada.
public struct Backup {
    /// A versão 3 é a cópia com envelopes: um app antigo recusa, em vez de apagá-los sem avisar.
    public static let currentVersion = 3
    public static let maxBytes = 50 * 1024 * 1024

    /// Dia em que a cópia foi feita; vazio se o arquivo não diz.
    public private(set) var date = ""
    public private(set) var meta: BackupMeta?
    public private(set) var phone = Phone()
    public private(set) var history: [HistoryEvent] = []
    public private(set) var warnings: [String] = []
    public private(set) var hasVerifiedIntegrity = false

    private var base = BaseDoc()
    private var months: [String: MonthDoc] = [:]

    private struct File: Codable {
        var app: String
        var date: String?
        var meta: BackupMeta?
        var docs: Docs
        var iphone: Phone?
        var history: [HistoryEvent]?

        enum CodingKeys: String, CodingKey { case app, date, meta, docs, iphone, history }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(app, forKey: .app)
            try c.encodeIfPresent(date, forKey: .date)
            try c.encodeIfPresent(meta, forKey: .meta)
            try c.encode(docs, forKey: .docs)
            try c.encodeIfPresent(iphone, forKey: .iphone)
            if let history, !history.isEmpty { try c.encode(history, forKey: .history) }
        }
    }

    private struct Docs: Codable {
        var base: BaseDoc
        var months: [String: MonthDoc]
        init(base: BaseDoc, months: [String: MonthDoc]) { self.base = base; self.months = months }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            base = try c.decode(BaseDoc.self, forKey: AnyKey("base"))
            months = [:]
            for k in c.allKeys where k.stringValue != "base" {
                let m = String(k.stringValue.dropFirst(2))
                try check(k.stringValue.hasPrefix("m-") && Dates.isReasonableMonth(m), "Documento de mês inválido: \(k.stringValue).")
                months[m] = try c.decode(MonthDoc.self, forKey: k)
            }
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: AnyKey.self)
            try c.encode(base, forKey: AnyKey("base"))
            for (m, d) in months { try c.encode(d, forKey: AnyKey("m-" + m)) }
        }
    }

    private static func countLive<T>(_ dict: [String: T?]?) -> Int {
        (dict ?? [:]).values.reduce(0) { $0 + ($1 == nil ? 0 : 1) }
    }

    public init(_ data: Data) throws {
        if data.count > Self.maxBytes { throw BackupError.tooLarge }

        guard let root = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .object(let rootObj) = root,
              rootObj["app"] == .string("alexmoney") else {
            throw BackupError.notABackup
        }

        // Checa a versão antes de decodificar o resto para não confundir cópia futura com corrompida.
        if case .object(let metaObj)? = rootObj["meta"],
           case .int(let mv)? = metaObj["version"],
           mv > Int64(Self.currentVersion) {
            throw BackupError.newer
        }
        if case .object(let docsObj)? = rootObj["docs"],
           case .object(let baseObj)? = docsObj["base"],
           case .int(let bv)? = baseObj["v"],
           bv > Int64(Self.currentVersion) {
            throw BackupError.newer
        }

        let f: File
        do {
            f = try JSONDecoder().decode(File.self, from: data)
        } catch let e as BackupError {
            throw e
        } catch {
            throw BackupError.corrupted("A estrutura da cópia está danificada.")
        }

        if (f.meta?.version ?? 1) > Self.currentVersion || (f.docs.base.v ?? 1) > Self.currentVersion {
            throw BackupError.newer
        }
        guard f.docs.base.cats != nil else {
            throw BackupError.corrupted("A lista de potes não foi encontrada.")
        }
        if let d = f.date, !d.isEmpty {
            try check(Dates.isReasonableDate(d), "Data da cópia inválida.")
        }

        // 1. Verifica lacres SHA-256 sobre os blocos brutos recebidos (em forma canônica).
        if let integrity = f.meta?.integrity {
            try check(integrity.algorithm == "sha256", "Formato de verificação não suportado.")
            guard let rawDocs = rootObj["docs"], SHA256.hex(rawDocs.canonicalData()) == integrity.docs else {
                throw BackupError.corrupted("Os dados principais foram alterados ou corrompidos.")
            }
            if let expectedPhone = integrity.iphone {
                guard let rawPhone = rootObj["iphone"], SHA256.hex(rawPhone.canonicalData()) == expectedPhone else {
                    throw BackupError.corrupted("Os ajustes do iPhone foram alterados ou corrompidos.")
                }
            } else if rootObj["iphone"] != nil {
                throw BackupError.corrupted("Ajustes do iPhone sem código de verificação.")
            }
            if let expectedHistory = integrity.history {
                guard let rawHistory = rootObj["history"], SHA256.hex(rawHistory.canonicalData()) == expectedHistory else {
                    throw BackupError.corrupted("O histórico de ações foi alterado ou corrompido.")
                }
            } else if rootObj["history"] != nil {
                throw BackupError.corrupted("Histórico de ações sem código de verificação.")
            }
            hasVerifiedIntegrity = true
        }

        // 2. Verifica contagens declaradas no cabeçalho.
        let hist = f.history ?? []
        if let counts = f.meta?.counts {
            let liveTx = f.docs.months.values.reduce(0) { $0 + Self.countLive($1.tx) }
            let actual = BackupCounts(
                accounts: Self.countLive(f.docs.base.accounts),
                pots: Self.countLive(f.docs.base.cats),
                loans: Self.countLive(f.docs.base.loans),
                recs: Self.countLive(f.docs.base.recs),
                tx: liveTx,
                months: f.docs.months.count,
                events: hist.count
            )
            try check(counts == actual, "A quantidade de itens não bate com o cabeçalho da cópia.")
        }

        // 3. Verifica integridade sequencial e cadeia de hashes do histórico.
        if !hist.isEmpty {
            do {
                try History.verify(hist)
            } catch {
                throw BackupError.corrupted("O histórico de ações está incompleto ou foi alterado.")
            }
        }

        // 4. Valida campos básicos em cada mês.
        try Self.validateMonths(f.docs.months)

        date = f.date ?? ""
        meta = f.meta
        phone = f.iphone ?? Phone()
        history = hist
        base = f.docs.base
        months = f.docs.months

        // 5. Valida regras de consistência, referências órfãs e fechamento contábil.
        let built = budget()
        let (foundWarnings, hasOrphanAccount) = try Self.validateDomain(built)
        if let (_, lastMonth) = try Self.accountingSpan(built) {
            let calc = Engine.compute(built, until: lastMonth)
            try Self.verifyAccounting(built, calc: calc, hasOrphanAccount: hasOrphanAccount)
        }

        warnings = foundWarnings
    }

    private static func validateMonths(_ months: [String: MonthDoc]) throws {
        for d in months.values {
            for case let t? in (d.tx ?? [:]).values {
                try check(Dates.isReasonableDate(t.date), "Data inválida em um lançamento.")
            }
            for case let v? in (d.assigned ?? [:]).values {
                _ = try amount(v)
            }
            for case let v? in (d.envelopes ?? [:]).values {
                try check(try amount(v) >= 0, "Um envelope está negativo.")
            }
        }
    }

    private static func validateDomain(_ built: Budget) throws -> (warnings: [String], hasOrphanAccount: Bool) {
        var foundWarnings: Set<String> = []
        var hasOrphanAccount = false

        func validPotRef(_ id: String?) -> Bool {
            guard let id, id != noCategory else { return true }
            return built.cats[id] != nil
        }

        if !validPotRef(built.settings.taxCat) {
            foundWarnings.insert("O pote de imposto da PJ não existe mais.")
        }
        for l in built.loans.values where !validPotRef(l.cat) {
            foundWarnings.insert("Um empréstimo aponta para um pote removido.")
        }
        for envMap in built.envelopes.values {
            for k in envMap.keys where k != envelopeTotalKey && !validPotRef(k) {
                foundWarnings.insert("Um envelope aponta para uma categoria removida.")
            }
        }
        for r in built.recs.values where built.accounts[r.tx.acc] == nil {
            foundWarnings.insert("Um agendamento aponta para uma conta removida.")
        }

        for t in built.tx.values {
            if let split = t.split, !split.isEmpty {
                for p in split {
                    try check(p.v >= 0, "Uma parte de compra dividida está negativa.")
                    if !validPotRef(p.cat) {
                        foundWarnings.insert("Uma compra dividida aponta para um pote removido.")
                    }
                }
                let sum = split.reduce(0) { $0 + $1.v }
                try check(sum == t.v, "As partes de uma compra dividida não somam o total.")
            }
            try check(t.share >= 0 && (t.share == 0 || t.share <= t.v), "A parte de outra pessoa passa do valor do gasto.")
            try check(t.tax >= 0 && (t.kind != .income || t.tax <= t.v), "O imposto da renda é inválido.")

            if built.accounts[t.acc] == nil {
                hasOrphanAccount = true
                foundWarnings.insert("Um lançamento aponta para uma conta removida.")
            }
            if t.kind == .transfer {
                try check(t.to != nil && t.to != t.acc, "Uma transferência está sem destino válido.")
                if let acc = built.accounts[t.acc] {
                    try check(!acc.isCard, "Uma transferência não pode sair de um cartão.")
                }
                if let to = t.to, built.accounts[to] == nil {
                    hasOrphanAccount = true
                    foundWarnings.insert("Uma transferência aponta para uma conta removida.")
                }
            }
            if t.kind == .income, let acc = built.accounts[t.acc] {
                try check(!acc.isCard, "Uma renda não pode entrar direto em um cartão.")
            }
            if !validPotRef(t.cat) {
                foundWarnings.insert("Um lançamento aponta para um pote removido.")
            }
            if !validPotRef(t.taxCat) {
                foundWarnings.insert("Um lançamento aponta para um pote de imposto removido.")
            }
            if let payback = t.payback, built.tx[payback] == nil {
                foundWarnings.insert("Uma devolução aponta para um gasto que não existe mais.")
            }
        }

        return (foundWarnings.sorted(), hasOrphanAccount)
    }

    private static func accountingSpan(_ built: Budget) throws -> (first: String, last: String)? {
        guard !built.tx.isEmpty || !built.assigned.isEmpty else { return nil }
        var firstMonth: String?
        var lastMonth: String?
        func record(_ m: String) {
            if let f = firstMonth { if m < f { firstMonth = m } } else { firstMonth = m }
            if let l = lastMonth { if m > l { lastMonth = m } } else { lastMonth = m }
        }
        for m in built.assigned.keys { record(m) }
        for t in built.tx.values {
            record(Dates.month(t.date))
            if t.isPurchase {
                for l in Engine.expand(t, built.accounts) { record(l.month) }
            }
        }
        guard let first = firstMonth, let last = lastMonth else { return nil }
        try check(Dates.diff(first, last) <= 2400, "O período da cópia é grande demais para validar.")
        return (first, last)
    }

    /// Verifica o fechamento contábil sobre um `Calc` já calculado, sem executar `Engine.compute` de novo.
    public static func verifyAccounting(_ built: Budget, calc: Calc, hasOrphanAccount: Bool? = nil) throws {
        guard let (_, lastMonth) = try accountingSpan(built) else { return }
        for m in calc.months.values {
            let pots = m.cats.values.reduce(0) { $0 + $1.avail }
            let total = m.rta + pots + m.overCard
            try check(total == m.cash, "Os números do orçamento não fecham.")
        }
        let orphan = hasOrphanAccount ?? built.tx.values.contains { t in
            built.accounts[t.acc] == nil || (t.kind == .transfer && t.to != nil && built.accounts[t.to!] == nil)
        }
        if !orphan {
            let cashAccountsTotal = built.accounts.values.filter { !$0.isCard }.reduce(0) { $0 + Engine.accountBalance(built, $1.id) }
            if lastMonth <= calc.until {
                try check((calc.months[lastMonth]?.cash ?? 0) == cashAccountsTotal, "Os números do orçamento não fecham.")
            } else {
                let hasCashTxAfterUntil = built.tx.values.contains { t in
                    !(built.accounts[t.acc]?.isCard ?? false) && Dates.month(t.date) > calc.until
                }
                if !hasCashTxAfterUntil, let untilMonth = calc.months[calc.until] {
                    try check(untilMonth.cash == cashAccountsTotal, "Os números do orçamento não fecham.")
                }
            }
        }
    }

    private static func buildBudget(base: BaseDoc, months: [String: MonthDoc]) -> Budget {
        var b = Budget()
        if let s = base.settings { b.settings = s }
        if let g = base.groups { b.groups = g + b.groups.filter { !g.contains($0) } }
        for (k, v) in base.accounts ?? [:] { b.accounts[k] = v.map { var x = $0; x.id = k; return x } }
        for (k, v) in base.cats ?? [:] { b.cats[k] = v.map { var x = $0; x.id = k; return x } }
        for (k, v) in base.loans ?? [:] { b.loans[k] = v.map { var x = $0; x.id = k; return x } }
        for (k, v) in base.recs ?? [:] { b.recs[k] = v.map { var x = $0; x.id = k; return x } }
        for d in months.values { for (k, t) in d.tx ?? [:] where t == nil { b.tx[k] = nil } }
        for (m, d) in months {
            for case let (k, t?) in d.tx ?? [:] { var x = t; x.id = k; b.tx[k] = x }
            for (k, v) in d.assigned ?? [:] { b.assign(m, k, v ?? 0) }
            for (k, v) in d.envelopes ?? [:] { b.setEnvelope(m, k, v ?? 0) }
        }
        return b
    }

    /// Leitura em passada única do arquivo local do próprio app (`alexmoney.json`), sem redecodificar `JSONValue`,
    /// sem calcular SHA-256 canônico e sem rodar `Engine.compute` em duplicidade.
    /// Chame `verifyAccounting(_:calc:)` sobre o `Calc` produzido pelo `recalc()` para fechar a validação contábil.
    public static func loadLocal(_ data: Data) throws -> Budget {
        if data.count > Self.maxBytes { throw BackupError.tooLarge }
        let f: File
        do {
            f = try JSONDecoder().decode(File.self, from: data)
        } catch let e as BackupError {
            throw e
        } catch {
            throw BackupError.corrupted("A estrutura da cópia está danificada.")
        }
        guard f.app == "alexmoney" else { throw BackupError.notABackup }
        if (f.meta?.version ?? 1) > Self.currentVersion || (f.docs.base.v ?? 1) > Self.currentVersion {
            throw BackupError.newer
        }
        guard f.docs.base.cats != nil else {
            throw BackupError.corrupted("A lista de potes não foi encontrada.")
        }
        if let d = f.date, !d.isEmpty {
            try check(Dates.isReasonableDate(d), "Data da cópia inválida.")
        }
        try validateMonths(f.docs.months)
        let built = buildBudget(base: f.docs.base, months: f.docs.months)
        _ = try validateDomain(built)
        return built
    }

    /// Os itens da cópia substituem os atuais; o que não está nela continua.
    public func apply(to b: inout Budget) {
        if let s = base.settings { b.settings = s }
        if let g = base.groups { b.groups = g + b.groups.filter { !g.contains($0) } }
        for (k, v) in base.accounts ?? [:] { b.accounts[k] = v.map { var x = $0; x.id = k; return x } }
        for (k, v) in base.cats ?? [:] { b.cats[k] = v.map { var x = $0; x.id = k; return x } }
        for (k, v) in base.loans ?? [:] { b.loans[k] = v.map { var x = $0; x.id = k; return x } }
        for (k, v) in base.recs ?? [:] { b.recs[k] = v.map { var x = $0; x.id = k; return x } }
        // Um lançamento que mudou de mês aparece apagado em um documento e vivo em outro: os vivos entram por último.
        for d in months.values { for (k, t) in d.tx ?? [:] where t == nil { b.tx[k] = nil } }
        for (m, d) in months {
            for case let (k, t?) in d.tx ?? [:] { var x = t; x.id = k; b.tx[k] = x }
            for (k, v) in d.assigned ?? [:] { b.assign(m, k, v ?? 0) }
            for (k, v) in d.envelopes ?? [:] { b.setEnvelope(m, k, v ?? 0) }
        }
    }

    public static func encode(
        _ b: Budget,
        today: String,
        phone: Phone? = nil,
        history: [HistoryEvent] = [],
        exportedAt: String? = nil,
        appVersion: String? = nil,
        source: String = "ios",
        pretty: Bool = false
    ) throws -> Data {
        let version = b.envelopes.isEmpty && !history.contains { $0.changes.contains { $0.entity == .envelope } } ? 2 : currentVersion
        let base = BaseDoc(
            v: version,
            settings: b.settings,
            groups: b.groups,
            accounts: b.accounts.mapValues { $0 },
            cats: b.cats.mapValues { $0 },
            loans: b.loans.mapValues { $0 },
            recs: b.recs.mapValues { $0 }
        )
        var months: [String: MonthDoc] = [:]
        for (m, a) in b.assigned {
            let nonZero = a.filter { $0.value != 0 }.mapValues { Optional($0) }
            if !nonZero.isEmpty {
                months[m] = MonthDoc(assigned: nonZero, tx: [:])
            }
        }
        for (k, t) in b.tx {
            let m = Dates.month(t.date)
            var doc = months[m] ?? MonthDoc(assigned: [:], tx: [:])
            var txs = doc.tx ?? [:]
            txs[k] = t
            doc.tx = txs
            months[m] = doc
        }
        for (m, e) in b.envelopes where !e.isEmpty {
            var doc = months[m] ?? MonthDoc(assigned: [:], tx: [:])
            doc.envelopes = e.mapValues { Optional($0) }
            months[m] = doc
        }
        months = months.filter { !($0.value.assigned ?? [:]).isEmpty || !($0.value.tx ?? [:]).isEmpty || !($0.value.envelopes ?? [:]).isEmpty }

        let docs = Docs(base: base, months: months)
        let cleanPhone = phone.flatMap { $0.isEmpty ? nil : $0 }
        let docsHash = SHA256.hex(try JSONValue.fromEncodable(docs).canonicalData())
        let phoneHash = try cleanPhone.map { SHA256.hex(try JSONValue.fromEncodable($0).canonicalData()) }
        let historyHash = history.isEmpty ? nil : SHA256.hex(try JSONValue.fromEncodable(history).canonicalData())

        let counts = BackupCounts(
            accounts: b.accounts.count,
            pots: b.cats.count,
            loans: b.loans.count,
            recs: b.recs.count,
            tx: b.tx.count,
            months: months.count,
            events: history.count
        )
        let integrity = BackupIntegrity(algorithm: "sha256", docs: docsHash, iphone: phoneHash, history: historyHash)
        let meta = BackupMeta(
            version: version,
            exportedAt: exportedAt,
            source: source,
            appVersion: appVersion,
            counts: counts,
            integrity: integrity
        )

        let e = JSONEncoder()
        e.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        return try e.encode(File(app: "alexmoney", date: today, meta: meta, docs: docs, iphone: cleanPhone, history: history.isEmpty ? nil : history))
    }

    /// O orçamento só com o que está na cópia.
    public func budget() -> Budget {
        var b = Budget()
        apply(to: &b)
        return b
    }

    public static func load(_ data: Data) throws -> Budget { try Backup(data).budget() }
}
