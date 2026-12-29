import Testing
@testable import AlexmoneyCore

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
