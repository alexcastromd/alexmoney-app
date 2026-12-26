// Leitura e escrita da cópia: { app, date, docs: { base, "m-2026-01": { assigned, tx } } }.
// Dentro de `docs`, um item nulo é um item apagado.
import Foundation

let maxAmount = 1_000_000_000_000   // teto por valor, para uma conta nunca estourar o inteiro

public enum BackupError: Error { case notABackup, newer }

extension KeyedDecodingContainer {
    fileprivate func get<T: Decodable>(_ key: Key, _ fallback: T) throws -> T { try decodeIfPresent(T.self, forKey: key) ?? fallback }
    fileprivate func opt<T: Decodable>(_ key: Key) throws -> T? { try decodeIfPresent(T.self, forKey: key) }
}

private func check(_ ok: Bool) throws { if !ok { throw BackupError.notABackup } }
private func amount(_ v: Int) throws -> Int { try check(abs(v) <= maxAmount); return v }

extension Tx: Codable {
    enum CodingKeys: String, CodingKey { case kind, acc, to, cat, v, date, desc, n, first, inv, ref, tax, taxCat, split, clr, note, moved, share, who, payback }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(kind: try c.decode(TxKind.self, forKey: .kind), acc: try c.get(.acc, ""), to: try c.opt(.to), cat: try c.opt(.cat),
                  v: try amount(c.decode(Int.self, forKey: .v)), date: try c.get(.date, ""), desc: try c.get(.desc, ""),
                  n: min(48, max(1, try c.get(.n, 1))), first: max(1, try c.get(.first, 1)), inv: try c.opt(.inv), ref: try c.opt(.ref),
                  tax: try amount(c.get(.tax, 0)), taxCat: try c.opt(.taxCat), split: try c.opt(.split), clr: try c.get(.clr, false), note: try c.get(.note, ""), moved: try amount(c.get(.moved, 0)),
                  share: try amount(c.get(.share, 0)), who: try c.get(.who, ""), payback: try c.opt(.payback))
        if let inv { try check(Dates.isMonth(inv)) }
        for p in split ?? [] { _ = try amount(p.v) }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind); try c.encode(acc, forKey: .acc); try c.encode(to, forKey: .to); try c.encode(cat, forKey: .cat)
        try c.encode(v, forKey: .v); try c.encode(date, forKey: .date); try c.encode(desc, forKey: .desc)
        try c.encode(n, forKey: .n); try c.encode(first, forKey: .first); try c.encode(inv, forKey: .inv); try c.encode(ref, forKey: .ref)
        try c.encode(tax, forKey: .tax); try c.encode(taxCat, forKey: .taxCat); try c.encode(split, forKey: .split); try c.encode(clr, forKey: .clr); try c.encode(note, forKey: .note)
        if moved != 0 { try c.encode(moved, forKey: .moved) }
        if share != 0 { try c.encode(share, forKey: .share); try c.encode(who, forKey: .who) }
        if let payback { try c.encode(payback, forKey: .payback) }
    }
}

extension Account: Codable {
    enum CodingKeys: String, CodingKey { case name, type, close, due, ord, archived, checked, minPct, rate }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try c.get(.name, ""), type: try c.decode(AccountType.self, forKey: .type), close: min(31, max(1, try c.get(.close, 1))), due: min(31, max(1, try c.get(.due, 1))),
                  ord: try c.get(.ord, 0), archived: try c.get(.archived, false), checked: try c.opt(.checked),
                  minPct: try c.opt(.minPct).map { min(100, max(1, $0)) }, rate: try c.opt(.rate).map { min(30, max(0, $0)) })
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name); try c.encode(type, forKey: .type); try c.encode(ord, forKey: .ord)
        try c.encode(archived, forKey: .archived); try c.encode(checked, forKey: .checked)
        if isCard {
            try c.encode(close, forKey: .close); try c.encode(due, forKey: .due)
            try c.encodeIfPresent(minPct, forKey: .minPct); try c.encodeIfPresent(rate, forKey: .rate)
        }
    }
}

extension Goal: Codable {
    enum CodingKeys: String, CodingKey { case t, v, by, rep, since, cap, bal }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(t: try c.decode(GoalKind.self, forKey: .t), v: try amount(c.decode(Int.self, forKey: .v)), by: try c.opt(.by), rep: try c.opt(.rep), since: try c.opt(.since), cap: try c.opt(.cap), bal: try c.get(.bal, false))
        if let cap { try check(cap > 0 && cap <= maxAmount) }
        if let by { try check(Dates.isMonth(by)) }
        if let since { try check(Dates.isMonth(since)) }
        if let rep { try check(rep > 0 && rep <= 120) }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(t, forKey: .t); try c.encode(v, forKey: .v); try c.encode(by, forKey: .by); try c.encode(rep, forKey: .rep); try c.encode(since, forKey: .since); try c.encode(cap, forKey: .cap); try c.encode(bal, forKey: .bal)
    }
}

extension Pot: Codable {
    enum CodingKeys: String, CodingKey { case name, group, words, ord, hidden, target, icon, note, snooze, pinned, essential }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try c.get(.name, ""), group: try c.get(.group, "Geral"), words: try c.get(.words, ""), ord: try c.get(.ord, 0), hidden: try c.get(.hidden, false),
                  target: try c.opt(.target), icon: try c.opt(.icon), note: try c.get(.note, ""), snooze: try c.opt(.snooze), pinned: try c.get(.pinned, false),
                  essential: try c.get(.essential, false))
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name); try c.encode(group, forKey: .group); try c.encode(words, forKey: .words); try c.encode(ord, forKey: .ord)
        try c.encode(hidden, forKey: .hidden); try c.encode(target, forKey: .target); try c.encode(icon, forKey: .icon)
        try c.encode(note, forKey: .note); try c.encode(snooze, forKey: .snooze)
        if pinned { try c.encode(pinned, forKey: .pinned) }
        if essential { try c.encode(essential, forKey: .essential) }
    }
}

extension Loan: Codable {
    enum CodingKeys: String, CodingKey { case name, cat, parcel, left, rate, day, since }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try c.get(.name, ""), cat: try c.decode(String.self, forKey: .cat), parcel: try amount(c.decode(Int.self, forKey: .parcel)), left: min(1200, max(0, try c.get(.left, 0))),
                  rate: try c.get(.rate, 0), day: try c.get(.day, 1), since: try c.get(.since, ""))
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name); try c.encode(cat, forKey: .cat); try c.encode(parcel, forKey: .parcel); try c.encode(left, forKey: .left)
        try c.encode(rate, forKey: .rate); try c.encode(day, forKey: .day); try c.encode(since, forKey: .since)
    }
}

extension Recurring: Codable {
    enum CodingKeys: String, CodingKey { case freq, day, next }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self), next = try c.decode(String.self, forKey: .next)
        try check(Dates.isDate(next))
        self.init(tx: try Tx(from: decoder), freq: try c.decode(Frequency.self, forKey: .freq), day: try c.opt(.day), next: next)
    }
    public func encode(to encoder: Encoder) throws {
        try tx.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(freq, forKey: .freq); try c.encode(day, forKey: .day); try c.encode(next, forKey: .next)
    }
}

extension Settings: Codable {
    enum CodingKeys: String, CodingKey { case taxCat, taxPct }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(taxCat: try c.opt(.taxCat), taxPct: min(100, max(0, try c.get(.taxPct, 0))))
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(taxCat, forKey: .taxCat); try c.encode(taxPct, forKey: .taxPct)
    }
}

private struct BaseDoc: Codable {
    var v: Int? = 1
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
}

private struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

/// O que o iPhone guarda fora do orçamento e vai junto na cópia. A versão web ignora.
public struct Phone: Codable, Equatable, Sendable {
    public var theme: String?
    /// Mês cuja virada a pessoa já viu.
    public var turned: String?
    /// O orçamento guardado (de antes de "Apagar tudo" ou de restaurar), no mesmo formato da cópia.
    public var previous: String?
    public init(theme: String? = nil, turned: String? = nil, previous: String? = nil) { self.theme = theme; self.turned = turned; self.previous = previous }
}

/// Uma cópia lida, ainda não aplicada.
public struct Backup {
    /// Dia em que a cópia foi feita; vazio se o arquivo não diz.
    public private(set) var date = ""
    public private(set) var phone = Phone()
    private var base = BaseDoc()
    private var months: [String: MonthDoc] = [:]

    private struct File: Codable {
        var app: String
        var date: String?
        var docs: Docs
        var iphone: Phone?
    }
    private struct Docs: Codable {
        var base: BaseDoc
        var months: [String: MonthDoc]
        init(base: BaseDoc, months: [String: MonthDoc]) { self.base = base; self.months = months }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            base = try c.decode(BaseDoc.self, forKey: AnyKey("base")); months = [:]
            for k in c.allKeys where k.stringValue != "base" {
                let m = String(k.stringValue.dropFirst(2))
                try check(k.stringValue.hasPrefix("m-") && Dates.isMonth(m))
                months[m] = try c.decode(MonthDoc.self, forKey: k)
            }
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: AnyKey.self)
            try c.encode(base, forKey: AnyKey("base"))
            for (m, d) in months { try c.encode(d, forKey: AnyKey("m-" + m)) }
        }
    }

    public init(_ data: Data) throws {
        guard let f = try? JSONDecoder().decode(File.self, from: data), f.app == "alexmoney" else { throw BackupError.notABackup }
        if (f.docs.base.v ?? 1) > 1 { throw BackupError.newer }      // feita por um app mais novo: abrir perderia dados
        guard f.docs.base.cats != nil else { throw BackupError.notABackup }
        for d in f.docs.months.values {
            for case let t? in (d.tx ?? [:]).values { try check(Dates.isDate(t.date)) }
            for case let v? in (d.assigned ?? [:]).values { _ = try amount(v) }
        }
        date = f.date ?? ""; phone = f.iphone ?? Phone(); base = f.docs.base; months = f.docs.months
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
        }
    }

    public static func encode(_ b: Budget, today: String, phone: Phone? = nil) throws -> Data {
        let base = BaseDoc(settings: b.settings, groups: b.groups, accounts: b.accounts.mapValues { $0 }, cats: b.cats.mapValues { $0 }, loans: b.loans.mapValues { $0 }, recs: b.recs.mapValues { $0 })
        var months: [String: MonthDoc] = [:]
        for (m, a) in b.assigned { months[m] = MonthDoc(assigned: a.mapValues { $0 }, tx: [:]) }
        for (k, t) in b.tx { months[Dates.month(t.date), default: MonthDoc(assigned: [:], tx: [:])].tx?[k] = t }
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return try e.encode(File(app: "alexmoney", date: today, docs: Docs(base: base, months: months), iphone: phone))
    }

    /// O orçamento só com o que está na cópia.
    public func budget() -> Budget {
        var b = Budget()
        apply(to: &b)
        return b
    }

    public static func load(_ data: Data) throws -> Budget { try Backup(data).budget() }
}
