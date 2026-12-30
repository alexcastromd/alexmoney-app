// Testes de mesclagem de sincronização (conflitos, timestamps ISO-8601 e itens idênticos sem base).
import Foundation
import Testing
@testable import AlexmoneyCore

private func sampleBudget() -> Budget {
    var b = Budget()
    b.accounts["cc"] = Account(id: "cc", name: "Conta", type: .cash)
    b.cats["mer"] = Pot(id: "mer", name: "Mercado", group: "Dia a dia")
    b.cats["laz"] = Pot(id: "laz", name: "Lazer", group: "Dia a dia")
    b.put(Tx(id: "t1", kind: .expense, acc: "cc", cat: "mer", v: 5_000, date: "2026-01-10", desc: "Padaria"))
    b.put(Tx(id: "t2", kind: .expense, acc: "cc", cat: "laz", v: 2_000, date: "2026-01-11", desc: "Cinema"))
    return b
}

@Test("SyncMerge.plan resolve conflitos escolhendo o timestamp ISO-8601 mais recente")
func syncMergeConflictsResolvedByNewerTimestamp() throws {
    let baseBudget = sampleBudget()

    var localBudget = baseBudget
    localBudget.tx["t1"]?.desc = "Padaria Local"
    localBudget.tx["t2"]?.desc = "Cinema Local"

    var remoteBudget = baseBudget
    remoteBudget.tx["t1"]?.desc = "Padaria Nuvem"
    remoteBudget.tx["t2"]?.desc = "Cinema Nuvem"

    let plan = try SyncMerge.plan(
        base: SyncState(budget: baseBudget),
        local: SyncState(budget: localBudget, times: [
            "tx|t1": "2026-01-10T12:00:00Z",
            "tx|t2": "2026-01-11T08:00:00-03:00", // 11:00:00Z
        ]),
        remote: SyncState(budget: remoteBudget, times: [
            "tx|t1": "2026-01-10T11:59:59Z",
            "tx|t2": "2026-01-11T12:00:00Z",
        ]),
        version: "v1"
    )

    #expect(plan.conflicts == 2)
    #expect(plan.merged.budget.tx["t1"]?.desc == "Padaria Local")
    #expect(plan.merged.times["tx|t1"] == "2026-01-10T12:00:00Z")
    #expect(plan.merged.budget.tx["t2"]?.desc == "Cinema Nuvem")
    #expect(plan.merged.times["tx|t2"] == "2026-01-11T12:00:00Z")
}

@Test("SyncMerge.plan favorece mudança local quando timestamps são iguais")
func syncMergeEqualTimestampsFavorLocal() throws {
    let baseBudget = sampleBudget()

    var localBudget = baseBudget
    localBudget.tx["t1"]?.desc = "Local Empate"
    localBudget.tx["t2"]?.desc = "Local Mesmo Instante"

    var remoteBudget = baseBudget
    remoteBudget.tx["t1"]?.desc = "Nuvem Empate"
    remoteBudget.tx["t2"]?.desc = "Nuvem Mesmo Instante"

    let plan = try SyncMerge.plan(
        base: SyncState(budget: baseBudget),
        local: SyncState(budget: localBudget, times: [
            "tx|t1": "2026-01-10T12:00:00Z",
            "tx|t2": "2026-01-11T09:00:00-03:00", // equivale a 12:00:00Z
        ]),
        remote: SyncState(budget: remoteBudget, times: [
            "tx|t1": "2026-01-10T12:00:00Z",
            "tx|t2": "2026-01-11T12:00:00Z",
        ]),
        version: "v1"
    )

    #expect(plan.conflicts == 2)
    #expect(plan.merged.budget.tx["t1"]?.desc == "Local Empate")
    #expect(plan.merged.times["tx|t1"] == "2026-01-10T12:00:00Z")
    #expect(plan.merged.budget.tx["t2"]?.desc == "Local Mesmo Instante")
    #expect(plan.merged.times["tx|t2"] == "2026-01-11T09:00:00-03:00")
}

@Test("SyncMerge.plan trata timestamps inválidos ou ausentes como distantPast")
func syncMergeInvalidOrMissingTimestampsFallbackToDistantPast() throws {
    let baseBudget = sampleBudget()

    var localBudget = baseBudget
    localBudget.tx["t1"]?.desc = "Local Sem Data"
    localBudget.tx["t2"]?.desc = "Local Data Valida"
    localBudget.cats["mer"]?.name = "Mercado Local Invalido"

    var remoteBudget = baseBudget
    remoteBudget.tx["t1"]?.desc = "Nuvem Data Valida"
    remoteBudget.tx["t2"]?.desc = "Nuvem Data Invalida"
    remoteBudget.cats["mer"]?.name = "Mercado Nuvem Sem Data"

    let plan = try SyncMerge.plan(
        base: SyncState(budget: baseBudget),
        local: SyncState(budget: localBudget, times: [
            "tx|t2": "2026-01-11T10:00:00Z",
            "pot|mer": "nao-e-iso8601",
        ]),
        remote: SyncState(budget: remoteBudget, times: [
            "tx|t1": "2026-01-10T10:00:00Z",
            "tx|t2": "invalido",
        ]),
        version: "v1"
    )

    #expect(plan.conflicts == 3)
    // Local ausente (.distantPast) perde para remoto válido.
    #expect(plan.merged.budget.tx["t1"]?.desc == "Nuvem Data Valida")
    #expect(plan.merged.times["tx|t1"] == "2026-01-10T10:00:00Z")
    // Local válido vence remoto inválido (.distantPast).
    #expect(plan.merged.budget.tx["t2"]?.desc == "Local Data Valida")
    #expect(plan.merged.times["tx|t2"] == "2026-01-11T10:00:00Z")
    // Ambos caem em .distantPast -> empate favorece local.
    #expect(plan.merged.budget.cats["mer"]?.name == "Mercado Local Invalido")
    #expect(plan.merged.times["pot|mer"] == "nao-e-iso8601")
}

@Test("SyncMerge.plan com base nil e itens idênticos não conta conflito e preserva metadata de horário")
func syncMergeIdenticalItemsWithNilBase() throws {
    let budget = sampleBudget()

    let plan = try SyncMerge.plan(
        base: nil,
        local: SyncState(budget: budget, times: [
            "tx|t1": "2026-01-10T15:00:00Z",
            "tx|t2": "2026-01-11T15:00:00Z",
            "pot|mer": "2026-01-09T10:00:00Z",
        ]),
        remote: SyncState(budget: budget, times: [
            "tx|t1": "2026-01-10T09:00:00Z",
            // tx|t2 ausente no remoto: deve preservar o horário local sem precisar parsear datas
        ]),
        version: "v1"
    )

    #expect(plan.conflicts == 0)
    #expect(plan.incoming.isEmpty)
    #expect(plan.outgoing.isEmpty)
    #expect(plan.isUpToDate)
    #expect(plan.merged.budget == budget)
    // Quando o remoto já tem horário para item idêntico, mantém o remoto sem parsear datas.
    #expect(plan.merged.times["tx|t1"] == "2026-01-10T09:00:00Z")
    // Quando o remoto não tem horário mas o local tem, preserva o horário local.
    #expect(plan.merged.times["tx|t2"] == "2026-01-11T15:00:00Z")
    #expect(plan.merged.times["pot|mer"] == "2026-01-09T10:00:00Z")
    // Quando ambos não têm horário, continua ausente.
    #expect(plan.merged.times["account|cc"] == nil)
}
