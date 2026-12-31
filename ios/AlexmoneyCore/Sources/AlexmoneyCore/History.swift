// Histórico imutável de ações sobre o orçamento (antes e depois por item), com cadeia SHA-256.
import Foundation

public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let i = try? c.decode(Int64.self) { self = .int(i) }
        else if let d = try? c.decode(Double.self) {
            guard d.isFinite else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Número JSON não finito")
            }
            self = .double(d)
        }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else if let o = try? c.decode([String: JSONValue].self) { self = .object(o) }
        else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Valor JSON inválido")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .int(let i): try c.encode(i)
        case .double(let d):
            guard d.isFinite else {
                throw EncodingError.invalidValue(d, .init(codingPath: encoder.codingPath, debugDescription: "Número JSON não finito"))
            }
            try c.encode(d)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    public static func fromEncodable<T: Encodable>(_ value: T) throws -> JSONValue {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }

    /// Serialização determinística sem espaços, com chaves ordenadas por código UTF-8 e sem escapar `/`.
    public func canonicalString() -> String {
        var out = ""
        writeCanonical(into: &out)
        return out
    }

    public func canonicalData() -> Data {
        Data(canonicalString().utf8)
    }

    private func writeCanonical(into out: inout String) {
        switch self {
        case .null:
            out.append("null")
        case .bool(let b):
            out.append(b ? "true" : "false")
        case .int(let i):
            out.append(String(i))
        case .double(let d):
            if !d.isFinite {
                out.append("null")
            } else if d == 0 {
                out.append("0")
            } else if d.rounded(.towardZero) == d, d >= Double(Int64.min), d < Double(Int64.max) {
                out.append(String(Int64(d)))
            } else {
                out.append(String(d))
            }
        case .string(let s):
            Self.writeEscapedString(s, into: &out)
        case .array(let items):
            out.append("[")
            for (idx, item) in items.enumerated() {
                if idx > 0 { out.append(",") }
                item.writeCanonical(into: &out)
            }
            out.append("]")
        case .object(let dict):
            out.append("{")
            let keys = dict.keys.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
            for (idx, key) in keys.enumerated() {
                if idx > 0 { out.append(",") }
                Self.writeEscapedString(key, into: &out)
                out.append(":")
                (dict[key] ?? .null).writeCanonical(into: &out)
            }
            out.append("}")
        }
    }

    private static let hexDigits = Array("0123456789abcdef".utf8)

    private static func writeEscapedString(_ s: String, into out: inout String) {
        out.append("\"")
        var plain: [UInt8] = []
        plain.reserveCapacity(s.utf8.count)
        func flush() {
            if !plain.isEmpty {
                out.append(String(decoding: plain, as: UTF8.self))
                plain.removeAll(keepingCapacity: true)
            }
        }
        for byte in s.utf8 {
            switch byte {
            case 0x22: flush(); out.append("\\\"")
            case 0x5c: flush(); out.append("\\\\")
            case 0x08: flush(); out.append("\\b")
            case 0x0c: flush(); out.append("\\f")
            case 0x0a: flush(); out.append("\\n")
            case 0x0d: flush(); out.append("\\r")
            case 0x09: flush(); out.append("\\t")
            case 0x00..<0x20:
                flush()
                out.append("\\u00")
                out.append(Character(UnicodeScalar(hexDigits[Int(byte >> 4)])))
                out.append(Character(UnicodeScalar(hexDigits[Int(byte & 0x0f)])))
            default:
                plain.append(byte)
            }
        }
        flush()
        out.append("\"")
    }

    /// Para dois objetos JSON, devolve apenas os campos que mudaram (ausente vira `null`).
    public static func fieldDiff(before: JSONValue, after: JSONValue) -> (before: JSONValue, after: JSONValue)? {
        if before == after { return nil }
        guard case .object(let bObj) = before, case .object(let aObj) = after else {
            return (before, after)
        }
        var bDiff: [String: JSONValue] = [:]
        var aDiff: [String: JSONValue] = [:]
        for key in Set(bObj.keys).union(aObj.keys) {
            let bv = bObj[key] ?? .null
            let av = aObj[key] ?? .null
            if bv != av {
                bDiff[key] = bv
                aDiff[key] = av
            }
        }
        if bDiff.isEmpty && aDiff.isEmpty { return nil }
        return (.object(bDiff), .object(aDiff))
    }
}

public enum HistorySource: String, Codable, Equatable, Sendable {
    case manual
    case importFile
    case shortcut
    case scheduled
    case guide
    case system
}

public enum HistoryEntity: String, Codable, Equatable, Sendable {
    case tx
    case account
    case pot
    case loan
    case rec
    case assigned
    case envelope
    case envelopeRollover
    case settings
    case groups
}

public enum HistoryOp: String, Codable, Equatable, Sendable {
    case add
    case edit
    case remove
}

public struct HistoryChange: Codable, Equatable, Sendable {
    public var entity: HistoryEntity
    public var id: String
    public var op: HistoryOp
    public var before: JSONValue?
    public var after: JSONValue?

    public init(entity: HistoryEntity, id: String, op: HistoryOp, before: JSONValue? = nil, after: JSONValue? = nil) {
        self.entity = entity
        self.id = id
        self.op = op
        self.before = before
        self.after = after
    }

    enum CodingKeys: String, CodingKey { case entity, id, op, before, after }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(entity, forKey: .entity)
        try c.encode(id, forKey: .id)
        try c.encode(op, forKey: .op)
        try c.encodeIfPresent(before, forKey: .before)
        try c.encodeIfPresent(after, forKey: .after)
    }
}

public struct HistoryEvent: Codable, Equatable, Sendable {
    public var seq: Int
    public var at: String
    public var action: String
    public var source: HistorySource
    public var label: String
    public var changes: [HistoryChange]
    public var prevHash: String?
    public var hash: String?

    public init(seq: Int, at: String, action: String, source: HistorySource, label: String, changes: [HistoryChange], prevHash: String? = nil, hash: String? = nil) {
        self.seq = seq
        self.at = at
        self.action = action
        self.source = source
        self.label = label
        self.changes = changes
        self.prevHash = prevHash
        self.hash = hash
    }

    enum CodingKeys: String, CodingKey { case seq, at, action, source, label, changes, prevHash, hash }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(seq, forKey: .seq)
        try c.encode(at, forKey: .at)
        try c.encode(action, forKey: .action)
        try c.encode(source, forKey: .source)
        try c.encode(label, forKey: .label)
        try c.encode(changes, forKey: .changes)
        try c.encodeIfPresent(prevHash, forKey: .prevHash)
        try c.encodeIfPresent(hash, forKey: .hash)
    }
}

public enum HistoryError: Error, Equatable, Sendable {
    case invalidSequence
    case invalidHash
    case invalidFormat
}

public enum History {
    private struct HashPayload: Encodable {
        var seq: Int
        var at: String
        var action: String
        var source: HistorySource
        var label: String
        var changes: [HistoryChange]
        var prevHash: String?

        enum CodingKeys: String, CodingKey { case seq, at, action, source, label, changes, prevHash }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(seq, forKey: .seq)
            try c.encode(at, forKey: .at)
            try c.encode(action, forKey: .action)
            try c.encode(source, forKey: .source)
            try c.encode(label, forKey: .label)
            try c.encode(changes, forKey: .changes)
            try c.encodeIfPresent(prevHash, forKey: .prevHash)
        }
    }

    private static func diffDict<T: Equatable & Encodable>(
        entity: HistoryEntity,
        before: [String: T],
        after: [String: T],
        into changes: inout [HistoryChange]
    ) throws {
        for key in Set(before.keys).union(after.keys) {
            let b = before[key]
            let a = after[key]
            switch (b, a) {
            case (nil, let x?):
                changes.append(HistoryChange(entity: entity, id: key, op: .add, after: try JSONValue.fromEncodable(x)))
            case (let x?, nil):
                changes.append(HistoryChange(entity: entity, id: key, op: .remove, before: try JSONValue.fromEncodable(x)))
            case (let bx?, let ax?):
                guard bx != ax else { continue }
                let bj = try JSONValue.fromEncodable(bx)
                let aj = try JSONValue.fromEncodable(ax)
                if let d = JSONValue.fieldDiff(before: bj, after: aj) {
                    changes.append(HistoryChange(entity: entity, id: key, op: .edit, before: d.before, after: d.after))
                }
            case (nil, nil):
                break
            }
        }
    }

    private static func flattenAssigned(_ assigned: [String: [String: Int]]) -> [String: Int] {
        var out: [String: Int] = [:]
        for (month, map) in assigned {
            for (key, value) in map where value != 0 {
                out["\(month)/\(key)"] = value
            }
        }
        return out
    }

    /// Calcula apenas as diferenças reais entre dois estados do orçamento.
    public static func diff(from before: Budget, to after: Budget) throws -> [HistoryChange] {
        if before == after { return [] }
        var changes: [HistoryChange] = []

        if before.settings != after.settings {
            let bj = try JSONValue.fromEncodable(before.settings)
            let aj = try JSONValue.fromEncodable(after.settings)
            if let d = JSONValue.fieldDiff(before: bj, after: aj) {
                changes.append(HistoryChange(entity: .settings, id: "settings", op: .edit, before: d.before, after: d.after))
            }
        }

        if before.groups != after.groups {
            changes.append(HistoryChange(
                entity: .groups,
                id: "groups",
                op: .edit,
                before: .array(before.groups.map { .string($0) }),
                after: .array(after.groups.map { .string($0) })
            ))
        }

        try diffDict(entity: .account, before: before.accounts, after: after.accounts, into: &changes)
        try diffDict(entity: .pot, before: before.cats, after: after.cats, into: &changes)
        try diffDict(entity: .loan, before: before.loans, after: after.loans, into: &changes)
        try diffDict(entity: .rec, before: before.recs, after: after.recs, into: &changes)
        try diffDict(entity: .tx, before: before.tx, after: after.tx, into: &changes)
        try diffDict(entity: .envelopeRollover, before: before.envelopeRollovers, after: after.envelopeRollovers, into: &changes)

        let bAssign = flattenAssigned(before.assigned)
        let aAssign = flattenAssigned(after.assigned)
        for key in Set(bAssign.keys).union(aAssign.keys) {
            let bv = bAssign[key]
            let av = aAssign[key]
            switch (bv, av) {
            case (nil, let x?):
                changes.append(HistoryChange(entity: .assigned, id: key, op: .add, after: .int(Int64(x))))
            case (let x?, nil):
                changes.append(HistoryChange(entity: .assigned, id: key, op: .remove, before: .int(Int64(x))))
            case (let bx?, let ax?) where bx != ax:
                changes.append(HistoryChange(entity: .assigned, id: key, op: .edit, before: .int(Int64(bx)), after: .int(Int64(ax))))
            default:
                break
            }
        }

        let bEnv = flattenAssigned(before.envelopes)
        let aEnv = flattenAssigned(after.envelopes)
        for key in Set(bEnv.keys).union(aEnv.keys) {
            let bv = bEnv[key]
            let av = aEnv[key]
            switch (bv, av) {
            case (nil, let x?):
                changes.append(HistoryChange(entity: .envelope, id: key, op: .add, after: .int(Int64(x))))
            case (let x?, nil):
                changes.append(HistoryChange(entity: .envelope, id: key, op: .remove, before: .int(Int64(x))))
            case (let bx?, let ax?) where bx != ax:
                changes.append(HistoryChange(entity: .envelope, id: key, op: .edit, before: .int(Int64(bx)), after: .int(Int64(ax))))
            default:
                break
            }
        }

        return changes.sorted { ($0.entity.rawValue, $0.id) < ($1.entity.rawValue, $1.id) }
    }

    public static func inferAction(_ changes: [HistoryChange]) -> String {
        guard let first = changes.first else { return "change" }
        let entities = Set(changes.map(\.entity))
        if entities.count == 1 {
            let ops = Set(changes.map(\.op))
            if ops.count == 1 {
                return "\(first.entity.rawValue)_\(first.op.rawValue)"
            }
            return "\(first.entity.rawValue)_update"
        }
        return "batch_update"
    }

    public static func inferLabel(_ changes: [HistoryChange]) -> String {
        guard let first = changes.first else { return "Alteração" }
        let entities = Set(changes.map(\.entity))
        if changes.count == 1 {
            let name: String
            switch first.entity {
            case .tx: name = "Lançamento"
            case .account: name = "Conta ou cartão"
            case .pot: name = "Pote"
            case .loan: name = "Empréstimo"
            case .rec: name = "Agendamento"
            case .assigned: name = "Distribuição"
            case .envelope: name = "Envelope"
            case .envelopeRollover: name = "Provisão"
            case .settings: name = "Ajustes"
            case .groups: name = "Grupos"
            }
            switch first.op {
            case .add: return "\(name) criado"
            case .edit: return "\(name) alterado"
            case .remove: return "\(name) removido"
            }
        }
        if entities.count == 1 && first.entity == .assigned {
            return "Distribuição ajustada"
        }
        return "\(changes.count) alterações"
    }

    public static func hash(of event: HistoryEvent) throws -> String {
        let payload = HashPayload(
            seq: event.seq,
            at: event.at,
            action: event.action,
            source: event.source,
            label: event.label,
            changes: event.changes,
            prevHash: event.prevHash
        )
        let json = try JSONValue.fromEncodable(payload)
        return SHA256.hex(json.canonicalData())
    }

    public static func makeEvent(
        seq: Int,
        at: String,
        action: String? = nil,
        source: HistorySource = .manual,
        label: String? = nil,
        before: Budget,
        after: Budget,
        prevHash: String? = nil
    ) throws -> HistoryEvent? {
        let changes = try diff(from: before, to: after)
        if changes.isEmpty { return nil }
        let resolvedAction = (action?.isEmpty == false) ? action! : inferAction(changes)
        let resolvedLabel = (label?.isEmpty == false) ? label! : inferLabel(changes)
        var event = HistoryEvent(
            seq: seq,
            at: at,
            action: resolvedAction,
            source: source,
            label: resolvedLabel,
            changes: changes,
            prevHash: prevHash,
            hash: nil
        )
        event.hash = try hash(of: event)
        return event
    }

    public static func verify(_ events: [HistoryEvent]) throws {
        var lastSeq = 0
        var lastHash: String?
        var chainActive = false
        for event in events {
            guard event.seq > lastSeq else { throw HistoryError.invalidSequence }
            guard !event.at.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw HistoryError.invalidFormat }
            guard !event.changes.isEmpty else { throw HistoryError.invalidFormat }
            if let h = event.hash {
                if chainActive || event.prevHash != nil {
                    guard event.prevHash == lastHash else { throw HistoryError.invalidHash }
                }
                let expected = try hash(of: event)
                guard h == expected else { throw HistoryError.invalidHash }
                chainActive = true
                lastHash = h
            } else if chainActive {
                throw HistoryError.invalidHash
            }
            lastSeq = event.seq
        }
    }

    public static func encodeLine(_ event: HistoryEvent) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(event)
        data.append(0x0a)
        return data
    }

    public static func encodeJSONL(_ events: [HistoryEvent]) throws -> Data {
        var out = Data()
        for event in events {
            out.append(try encodeLine(event))
        }
        return out
    }

    public static func decodeJSONL(_ data: Data) throws -> [HistoryEvent] {
        guard let text = String(data: data, encoding: .utf8) else { throw HistoryError.invalidFormat }
        let decoder = JSONDecoder()
        var events: [HistoryEvent] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            guard let event = try? decoder.decode(HistoryEvent.self, from: Data(line.utf8)) else {
                throw HistoryError.invalidFormat
            }
            events.append(event)
        }
        return events
    }
}
