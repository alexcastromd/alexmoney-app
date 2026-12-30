// Testes de mesclagem de sincronização (conflitos, timestamps ISO-8601, itens idênticos e sincronização inicial).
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

struct SyncMergeTests {
    private func sampleRemote() -> Budget {
        var remote = Budget()
        remote.cats["p1"] = Pot(id: "p1", name: "Mercado")
        remote.accounts["r1"] = Account(id: "r1", name: "Conta Nuvem", type: .cash)
        return remote
    }

    @Test("Sincronização inicial sem potes locais preserva contas e lançamentos locais")
    func initialSyncPreservesPotlessLocalBudget() throws {
        var local = Budget()
        local.accounts["a1"] = Account(id: "a1", name: "Conta Local", type: .cash)
        local.tx["t1"] = Tx(id: "t1", kind: .start, acc: "a1", v: 100_000, date: "2026-01-01")

        let remote = sampleRemote()
        let plan = try SyncMerge.plan(
            base: nil,
            local: SyncState(budget: local),
            remote: SyncState(budget: remote),
            version: "v1"
        )

        #expect(plan.merged.budget.accounts["a1"] != nil)
        #expect(plan.merged.budget.tx["t1"]?.v == 100_000)
        #expect(plan.merged.budget.cats["p1"] != nil)
        #expect(plan.merged.budget.accounts["r1"] != nil)
        let outgoingIds = Set(plan.outgoing.map(\.id))
        #expect(outgoingIds.contains("account|a1"))
        #expect(outgoingIds.contains("tx|t1"))
    }

    @Test("Sincronização inicial com orçamento local realmente em branco adota a nuvem")
    func initialSyncAdoptsRemoteWhenLocalIsBlank() throws {
        let remote = sampleRemote()
        let plan = try SyncMerge.plan(
            base: nil,
            local: SyncState(budget: Budget()),
            remote: SyncState(budget: remote),
            version: "v1"
        )

        #expect(plan.merged.budget == remote)
        #expect(plan.outgoing.isEmpty)
    }

    @Test("Orçamento local com meses vazios ou zeros em assigned ainda conta como em branco")
    func initialSyncTreatsZeroOnlyAssignedAsBlank() throws {
        var local = Budget()
        local.assigned = [
            "2026-01": [:],
            "2026-02": ["p1": 0],
        ]

        let remote = sampleRemote()
        let plan = try SyncMerge.plan(
            base: nil,
            local: SyncState(budget: local),
            remote: SyncState(budget: remote),
            version: "v1"
        )

        #expect(plan.merged.budget == remote)
        #expect(plan.outgoing.isEmpty)
    }

    @Test("Orçamento local sem potes com settings, groups, loans, recs ou assigned não é apagado")
    func initialSyncPreservesPotlessLocalOtherFields() throws {
        let remote = sampleRemote()

        var onlySettings = Budget()
        onlySettings.settings = Settings(taxCat: "imp", taxPct: 12.5)
        let settingsPlan = try SyncMerge.plan(base: nil, local: SyncState(budget: onlySettings), remote: SyncState(budget: remote), version: "v1")
        #expect(settingsPlan.merged.budget.settings == onlySettings.settings)
        #expect(settingsPlan.outgoing.contains { $0.id == "settings|settings" })

        var onlyGroups = Budget()
        onlyGroups.groups = ["Casa", "Dia a dia"]
        let groupsPlan = try SyncMerge.plan(base: nil, local: SyncState(budget: onlyGroups), remote: SyncState(budget: remote), version: "v1")
        #expect(groupsPlan.merged.budget.groups == onlyGroups.groups)
        #expect(groupsPlan.outgoing.contains { $0.id == "groups|groups" })

        var onlyLoans = Budget()
        onlyLoans.loans["l1"] = Loan(id: "l1", name: "Carro", cat: "p1", parcel: 50_000, left: 10, since: "2026-01-01")
        let loansPlan = try SyncMerge.plan(base: nil, local: SyncState(budget: onlyLoans), remote: SyncState(budget: remote), version: "v1")
        #expect(loansPlan.merged.budget.loans["l1"] != nil)
        #expect(loansPlan.outgoing.contains { $0.id == "loan|l1" })

        var onlyRecs = Budget()
        onlyRecs.recs["rec1"] = Recurring(id: "rec1", tx: Tx(acc: "r1", v: 10_000, desc: "Internet"), freq: .month, next: "2026-02-15")
        let recsPlan = try SyncMerge.plan(base: nil, local: SyncState(budget: onlyRecs), remote: SyncState(budget: remote), version: "v1")
        #expect(recsPlan.merged.budget.recs["rec1"] != nil)
        #expect(recsPlan.outgoing.contains { $0.id == "rec|rec1" })

        var onlyAssigned = Budget()
        onlyAssigned.assign("2026-01", "p1", 25_000)
        let assignedPlan = try SyncMerge.plan(base: nil, local: SyncState(budget: onlyAssigned), remote: SyncState(budget: remote), version: "v1")
        #expect(assignedPlan.merged.budget.assigned["2026-01"]?["p1"] == 25_000)
        #expect(assignedPlan.outgoing.contains { $0.id == "assigned|2026-01/p1" })
    }
}

#if canImport(CryptoKit) && canImport(CommonCrypto) && canImport(Security)
@Test("SyncFile.seal(localData:password:) faz round-trip por SyncFile.open e SyncFile.decodeLocal lê o payload salvo")
func syncFileSealPreEncodedLocalDataRoundTrips() throws {
    let state = SyncState(
        budget: sampleBudget(),
        times: [
            "tx|t1": "2026-01-10T12:00:00Z",
            "tx|t2": "2026-01-11T12:00:00Z",
        ]
    )
    let encoded = try SyncFile.encodeLocalWithCopy(state, today: "2026-01-15")
    #expect(try Backup.load(encoded.copy) == state.budget)

    let sealed = try SyncFile.seal(localData: encoded.localData, password: "senha-forte-123")
    let opened = try SyncFile.open(sealed, password: "senha-forte-123")
    #expect(opened == state)

    let baseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("alexmoney-sync-test-\(UUID().uuidString)")
        .appendingPathComponent("sync-base.json")
    defer { try? FileManager.default.removeItem(at: baseURL.deletingLastPathComponent()) }
    try FileManager.default.createDirectory(at: baseURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try encoded.localData.write(to: baseURL, options: .atomic)
    let decoded = try SyncFile.decodeLocal(try Data(contentsOf: baseURL))
    #expect(decoded == state)
}

@Test("SyncSession.upload rejeita orçamento inválido quando needsUpload é true e pula validação quando é false")
func syncSessionUploadGatesValidationOnNeedsUpload() async throws {
    var invalidBudget = sampleBudget()
    invalidBudget.put(Tx(id: "bad-transfer", kind: .transfer, acc: "cc", v: 1_000, date: "2026-01-12", desc: "Sem destino"))
    let invalidState = SyncState(budget: invalidBudget)

    let session = SyncSession(
        remote: SyncGitHub(
            config: SyncConfig(repo: "dono/repo", token: "tok", password: "senha-forte-123"),
            api: URL(string: "http://127.0.0.1:1")!
        )
    )

    let pullOnlyPlan = SyncPlan(
        local: sampleBudget(),
        merged: invalidState,
        incoming: [SyncItem(id: "tx|bad-transfer", title: "Sem destino", change: "novo", value: -1_000)],
        outgoing: [],
        conflicts: 0,
        version: "v1"
    )
    #expect(!pullOnlyPlan.needsUpload)
    let skipped = try await session.upload(pullOnlyPlan, today: "2026-01-15")
    #expect(skipped)

    let uploadPlan = SyncPlan(
        local: invalidBudget,
        merged: invalidState,
        incoming: [],
        outgoing: [SyncItem(id: "tx|bad-transfer", title: "Sem destino", change: "novo", value: -1_000)],
        conflicts: 0,
        version: "v1"
    )
    #expect(uploadPlan.needsUpload)
    await #expect(throws: BackupError.self) {
        _ = try await session.upload(uploadPlan, today: "2026-01-15")
    }
}
#endif
