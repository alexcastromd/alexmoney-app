// Auxiliares puros usados pelos formulários para manter sugestões, parcelas e linhas em cache.
import Foundation

/// Um gasto recente já normalizado para busca de sugestões sem reordenar o histórico a cada tecla.
public struct RecentMerchant: Equatable, Sendable {
    public let key: String
    public let tx: Tx

    public init(key: String, tx: Tx) {
        self.key = key
        self.tx = tx
    }
}

public enum FormHelpers {
    /// Linhas de compra de um pote em um mês específico; para faturas de cartão, retorna vazio.
    public static func potLines(txList: [Tx], accounts: [String: Account], month: String, key: String) -> [Line] {
        guard cardId(key) == nil else { return [] }
        return txList.filter(\.isPurchase)
            .flatMap { Engine.expand($0, accounts) }
            .filter { $0.month == month && $0.cat == key }
    }

    /// Índice deduplicado dos gastos mais recentes (em ordem do mais novo para o mais antigo).
    public static func indexRecentMerchants(_ txList: [Tx]) -> [RecentMerchant] {
        var seen = Set<String>()
        var index: [RecentMerchant] = []
        for x in txList.reversed() where x.kind == .expense && !x.isSplit && !x.desc.isEmpty {
            let key = Importer.plain(x.desc)
            if key.isEmpty || !seen.insert(key).inserted { continue }
            index.append(RecentMerchant(key: key, tx: x))
        }
        return index
    }

    /// Filtra o índice de gastos recentes pela consulta atual, mantendo a mesma ordem e limite.
    public static func matchingMerchants(in index: [RecentMerchant], query: String, limit: Int = 8) -> [Tx] {
        guard limit > 0 else { return [] }
        let q = Importer.plain(query)
        var list: [Tx] = []
        list.reserveCapacity(min(limit, index.count))
        for entry in index {
            if entry.key == q || (!q.isEmpty && !entry.key.contains(q)) { continue }
            list.append(entry.tx)
            if list.count == limit { break }
        }
        return list
    }

    /// Rótulo de uma opção de parcelamento (ex.: "3x de 33,33", ou "3x" quando o valor é zero).
    public static func parcelLabel(amount: Int, n: Int, format: (Int) -> String) -> String {
        guard amount > 0 else { return "\(n)x" }
        let parts = Engine.parcels(amount, n)
        let value = parts.count > 1 ? parts[1] : parts[0]
        return "\(n)x de \(format(value))"
    }

    /// Todos os rótulos de parcelamento para o intervalo informado (padrão: 2...48).
    public static func parcelLabels(amount: Int, range: ClosedRange<Int> = 2...48, format: (Int) -> String) -> [String] {
        range.map { parcelLabel(amount: amount, n: $0, format: format) }
    }
}
