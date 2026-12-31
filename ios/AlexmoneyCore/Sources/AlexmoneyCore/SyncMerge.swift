// Junta o que mudou neste aparelho com o que está na nuvem, a partir do último estado em comum.
import Foundation

/// O que vai para a nuvem e o que fica guardado como "último estado em comum".
public struct SyncState: Equatable, Sendable {
    public var budget: Budget
    /// Quando cada item mudou pela última vez: "tipo|id" → data e hora ISO.
    public var times: [String: String]
    public init(budget: Budget = Budget(), times: [String: String] = [:]) { self.budget = budget; self.times = times }
}

/// Uma linha da conferência.
public struct SyncItem: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var change: String          // "novo", "mudou" ou "apagado"
    public var value: Int?
}

public struct SyncPlan: Sendable {
    /// Como estava neste aparelho quando a conta foi feita.
    public var local: Budget
    public var merged: SyncState
    /// O que muda aqui.
    public var incoming: [SyncItem]
    /// O que muda na nuvem.
    public var outgoing: [SyncItem]
    /// Itens mudados dos dois lados: valeu o mais recente.
    public var conflicts: Int
    /// Versão do arquivo da nuvem em que a conta se baseou; sem arquivo, nada.
    public var version: String?
    public var needsUpload: Bool { version == nil || !outgoing.isEmpty }
    public var isUpToDate: Bool { version != nil && incoming.isEmpty && outgoing.isEmpty }
}

public enum SyncMerge {
    static func key(_ c: HistoryChange) -> String { "\(c.entity.rawValue)|\(c.id)" }

    /// A data da última mudança de cada item, tirada do histórico. Sincronizar não conta como mudança da pessoa.
    public static func times(_ history: [HistoryEvent]) -> [String: String] {
        var out: [String: String] = [:]
        for e in history where e.action != "sync" { for c in e.changes { out[key(c)] = e.at } }
        return out
    }

    private static func date(_ iso: String?, using formatter: ISO8601DateFormatter) -> Date {
        iso.flatMap { formatter.date(from: $0) } ?? .distantPast
    }

    private static func copy(_ c: HistoryChange, from s: Budget, into b: inout Budget) {
        switch c.entity {
        case .settings: b.settings = s.settings
        case .groups: b.groups = s.groups
        case .account: b.accounts[c.id] = s.accounts[c.id]
        case .pot: b.cats[c.id] = s.cats[c.id]
        case .loan: b.loans[c.id] = s.loans[c.id]
        case .rec: b.recs[c.id] = s.recs[c.id]
        case .tx: b.tx[c.id] = s.tx[c.id]
        case .assigned:
            let parts = c.id.split(separator: "/", maxSplits: 1).map(String.init)
            if parts.count == 2 { b.assign(parts[0], parts[1], s.assigned[parts[0]]?[parts[1]] ?? 0) }
        case .envelope:
            let parts = c.id.split(separator: "/", maxSplits: 1).map(String.init)
            if parts.count == 2 { b.setEnvelope(parts[0], parts[1], s.envelopes[parts[0]]?[parts[1]] ?? 0) }
        case .envelopeRollover:
            b.envelopeRollovers[c.id] = s.envelopeRollovers[c.id]
        }
    }

    private static func isBlank(_ budget: Budget) -> Bool {
        budget.cats.isEmpty
            && budget.accounts.isEmpty
            && budget.tx.isEmpty
            && budget.loans.isEmpty
            && budget.recs.isEmpty
            && budget.groups.isEmpty
            && budget.settings == Settings()
            && budget.envelopes.isEmpty
            && budget.envelopeRollovers.isEmpty
            && !budget.assigned.values.contains { month in
                month.values.contains { $0 != 0 }
            }
    }

    /// `base`: o último estado em comum. `remote` e `version`: o que está na nuvem, se já houver.
    public static func plan(base: SyncState?, local: SyncState, remote: SyncState?, version: String?) throws -> SyncPlan {
        guard let remote else {
            return SyncPlan(local: local.budget, merged: local, incoming: [], outgoing: try items(from: Budget(), to: local.budget), conflicts: 0, version: nil)
        }
        // Aparelho novo, ainda sem nada: fica igual à nuvem.
        let isBlankLocal = base == nil && isBlank(local.budget)
        let start = isBlankLocal ? remote.budget : (base?.budget ?? Budget())
        let mine = isBlankLocal ? [] : try History.diff(from: start, to: local.budget)
        let theirs = try History.diff(from: start, to: remote.budget)
        let l = Dictionary(mine.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a })
        let r = Dictionary(theirs.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a })
        var merged = start, times = remote.times, conflicts = 0
        var formatter: ISO8601DateFormatter?
        for k in Set(l.keys).union(r.keys) {
            let useMine: Bool
            if let a = l[k], let b = r[k] {
                if a.after != b.after || a.op != b.op {
                    // Em meses que eram herdados em `start`, `updateEnvelope` materializa os valores herdados junto com a edição real.
                    // Se um lado só repetiu o valor herdado e o outro mudou de verdade, aceita a edição real sem gerar conflito falso.
                    let inheritedResolution: Bool?
                    if a.entity == .envelope {
                        let parts = a.id.split(separator: "/", maxSplits: 1).map(String.init)
                        if parts.count == 2 && start.envelopes[parts[0]] == nil {
                            let inherited = Engine.envelopePlan(start, parts[0])[parts[1]] ?? 0
                            let localVal = local.budget.envelopes[parts[0]]?[parts[1]] ?? 0
                            let remoteVal = remote.budget.envelopes[parts[0]]?[parts[1]] ?? 0
                            if localVal == inherited && remoteVal != inherited {
                                inheritedResolution = false
                            } else if remoteVal == inherited && localVal != inherited {
                                inheritedResolution = true
                            } else {
                                inheritedResolution = nil
                            }
                        } else {
                            inheritedResolution = nil
                        }
                    } else {
                        inheritedResolution = nil
                    }
                    if let resolved = inheritedResolution {
                        useMine = resolved
                    } else {
                        conflicts += 1
                        let f = formatter ?? ISO8601DateFormatter()
                        formatter = f
                        useMine = date(local.times[k], using: f) >= date(remote.times[k], using: f)
                    }
                } else {
                    useMine = remote.times[k] == nil && local.times[k] != nil
                }
            } else {
                // Caso especial: mês herdado em `start` onde um lado zerou o envelope (materializando o mês sem a chave)
                // e o outro lado materializou o mesmo mês mantendo o valor herdado sem alterá-lo. Não ressuscitar o zerado.
                let single = l[k] ?? r[k]
                if let ch = single, ch.entity == .envelope {
                    let parts = ch.id.split(separator: "/", maxSplits: 1).map(String.init)
                    if parts.count == 2 && start.envelopes[parts[0]] == nil {
                        let m = parts[0], keyName = parts[1]
                        let inherited = Engine.envelopePlan(start, m)[keyName] ?? 0
                        let fromLocal = l[k] != nil
                        let otherMaterialized = fromLocal ? (remote.budget.envelopes[m] != nil) : (local.budget.envelopes[m] != nil)
                        let thisVal = fromLocal ? (local.budget.envelopes[m]?[keyName] ?? 0) : (remote.budget.envelopes[m]?[keyName] ?? 0)
                        if otherMaterialized && thisVal == inherited {
                            continue
                        }
                    }
                }
                useMine = l[k] != nil
            }
            guard let change = useMine ? l[k] : r[k] else { continue }
            copy(change, from: useMine ? local.budget : remote.budget, into: &merged)
            if useMine { times[k] = local.times[k] }
        }
        // Proteção contra reset (`resetEnvelopesToInherited`) em um aparelho combinado com edição de 1 envelope no outro:
        // evita deixar o mês com envelopes vivos mas `_total == nil` (teto R$ 0).
        for (m, envDict) in merged.envelopes where !envDict.isEmpty && envDict[envelopeTotalKey] == nil {
            let prevTotal = Engine.envelopePlan(merged, Dates.add(m, -1))[envelopeTotalKey] ?? 0
            let sumVals = envDict.filter { $0.key != envelopeTotalKey }.values.reduce(0, +)
            let fallback = prevTotal > 0 ? prevTotal : sumVals
            if fallback > 0 {
                merged.setEnvelope(m, envelopeTotalKey, fallback)
            }
        }
        return SyncPlan(local: local.budget, merged: SyncState(budget: merged, times: times),
                        incoming: try items(from: local.budget, to: merged), outgoing: try items(from: remote.budget, to: merged),
                        conflicts: conflicts, version: version)
    }

    static func items(from a: Budget, to b: Budget) throws -> [SyncItem] {
        try History.diff(from: a, to: b).map { c in
            let now = c.op == .remove ? a : b
            var title = "", value: Int?
            switch c.entity {
            case .tx:
                let t = now.tx[c.id]
                title = t.map { $0.desc.isEmpty ? "Lançamento de \($0.date.suffix(2))/\($0.date.dropFirst(5).prefix(2))" : $0.desc } ?? "Lançamento"
                value = t.map { $0.kind == .expense || $0.kind == .transfer ? -$0.v : $0.v }
            case .account: title = "Conta \(now.accounts[c.id]?.name ?? "")"
            case .pot: title = "Pote \(now.cats[c.id]?.name ?? "")"
            case .loan: title = "Empréstimo \(now.loans[c.id]?.name ?? "")"
            case .rec: title = "Agendado \(now.recs[c.id]?.tx.desc ?? "")"
            case .settings: title = "Imposto e ajustes"
            case .groups: title = "Ordem dos grupos"
            case .assigned:
                let parts = c.id.split(separator: "/", maxSplits: 1).map(String.init)
                if parts.count == 2 {
                    let name = cardId(parts[1]).map { "fatura \(now.accounts[$0]?.name ?? "")" } ?? now.cats[parts[1]]?.name ?? "pote"
                    title = "Distribuído em \(name) (\(parts[0].suffix(2))/\(parts[0].prefix(4)))"
                    value = b.assigned[parts[0]]?[parts[1]] ?? 0
                }
            case .envelope:
                let parts = c.id.split(separator: "/", maxSplits: 1).map(String.init)
                if parts.count == 2 {
                    let name = parts[1] == envelopeTotalKey ? "do mês" : (now.cats[parts[1]]?.name ?? "")
                    title = (name.isEmpty ? "Envelope" : "Envelope \(name)") + " (\(parts[0].suffix(2))/\(parts[0].prefix(4)))"
                    value = b.envelopes[parts[0]]?[parts[1]] ?? 0
                }
            case .envelopeRollover:
                let name = now.cats[c.id]?.name ?? ""
                title = name.isEmpty ? "Provisão" : "Provisão \(name)"
            }
            let change: String
            switch c.op {
            case .add: change = "novo"
            case .edit: change = "mudou"
            case .remove: change = "apagado"
            }
            return SyncItem(id: key(c), title: title.trimmingCharacters(in: .whitespaces), change: change, value: value)
        }
    }
}

extension SyncMerge {
    /// Aplica aqui só o que veio da nuvem, sem apagar o que foi lançado enquanto a sincronização corria.
    public static func apply(_ plan: SyncPlan, to b: inout Budget) throws {
        for c in try History.diff(from: plan.local, to: plan.merged.budget) { copy(c, from: plan.merged.budget, into: &b) }
    }
}
