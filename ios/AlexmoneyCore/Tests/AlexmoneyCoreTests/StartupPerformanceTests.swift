// Testes de carregamento local em passada única, verificação contábil, fila assíncrona do histórico e leitura assíncrona do Chaveiro.
import Foundation
import Testing
@testable import AlexmoneyCore

private func makeMultiYearFixture(years: Int = 3, txPerMonth: Int = 35, historyEvents: Int = 100) throws -> (budget: Budget, backupData: Data, history: [HistoryEvent], historyJSONL: Data) {
    var b = Budget()
    b.groups = ["Casa", "Dia a dia", "Lazer"]
    b.accounts["cc"] = Account(id: "cc", name: "Conta", type: .cash)
    b.accounts["nu"] = Account(id: "nu", name: "Nubank", type: .card, close: 5, due: 12)
    b.cats["mor"] = Pot(id: "mor", name: "Moradia", group: "Casa")
    b.cats["mer"] = Pot(id: "mer", name: "Mercado", group: "Dia a dia")
    b.cats["res"] = Pot(id: "res", name: "Restaurante", group: "Lazer")
    b.put(Tx(id: "t-start", kind: .start, acc: "cc", v: 500_000, date: "2023-01-01"))

    var events: [HistoryEvent] = []
    var prevBudget = Budget()
    var prevHash: String? = nil
    var seq = 1
    var txIdx = 1

    let totalMonths = years * 12
    for offset in 0..<totalMonths {
        let m = Dates.add("2023-01", offset)
        b.put(Tx(id: "inc-\(offset)", kind: .income, acc: "cc", v: 800_000, date: "\(m)-01", desc: "Salário"))
        b.assign(m, "mor", 250_000)
        b.assign(m, "mer", 200_000)
        b.assign(m, "res", 100_000)
        let pots = ["mor", "mer", "res"]
        for i in 0..<txPerMonth {
            let day = String(format: "%02d", (i % 27) + 1)
            let isCard = i % 3 == 0
            let pot = pots[i % pots.count]
            let tx = Tx(
                id: "t-\(txIdx)",
                kind: .expense,
                acc: isCard ? "nu" : "cc",
                cat: pot,
                v: 1_500 + (i * 100),
                date: "\(m)-\(day)",
                desc: "Compra \(txIdx)",
                n: (isCard && i == 0) ? 6 : 1
            )
            b.put(tx)
            txIdx += 1
        }
        if events.count < historyEvents, let ev = try History.makeEvent(
            seq: seq,
            at: "\(m)-28T10:00:00Z",
            action: "tx_add",
            source: .manual,
            label: "Lançamentos de \(m)",
            before: prevBudget,
            after: b,
            prevHash: prevHash
        ) {
            events.append(ev)
            prevHash = ev.hash
            seq += 1
            prevBudget = b
        }
    }

    // Completa a quantidade desejada de eventos de histórico com edições reais.
    while events.count < historyEvents {
        var next = b
        let id = "h-\(seq)"
        next.put(Tx(id: id, kind: .expense, acc: "cc", cat: "mer", v: 1_000, date: "2025-12-15", desc: "Histórico \(seq)"))
        if let ev = try History.makeEvent(
            seq: seq,
            at: "2025-12-15T12:00:00Z",
            action: "tx_add",
            source: .manual,
            label: "Compra \(seq)",
            before: b,
            after: next,
            prevHash: prevHash
        ) {
            events.append(ev)
            prevHash = ev.hash
            seq += 1
            b = next
        }
    }

    let backupData = try Backup.encode(b, today: "2025-12-20")
    let historyJSONL = try History.encodeJSONL(events)
    return (b, backupData, events, historyJSONL)
}

@Test("Backup.loadLocal produz orçamento e Engine.compute idênticos a Backup.load e fecha contabilidade")
func backupLoadLocalMatchesFullLoad() throws {
    let fixture = try makeMultiYearFixture(years: 3, txPerMonth: 20, historyEvents: 10)
    let full = try Backup.load(fixture.backupData)
    let local = try Backup.loadLocal(fixture.backupData)

    #expect(local == full)

    let calcFull = Engine.compute(full, until: "2026-12")
    let calcLocal = Engine.compute(local, until: "2026-12")
    #expect(calcLocal.months.keys.sorted() == calcFull.months.keys.sorted())
    for m in calcFull.months.keys {
        #expect(calcLocal.months[m]?.rta == calcFull.months[m]?.rta)
        #expect(calcLocal.months[m]?.cash == calcFull.months[m]?.cash)
        #expect(calcLocal.months[m]?.overCard == calcFull.months[m]?.overCard)
    }

    // Validação contábil no Calc único passa sem erro.
    try Backup.verifyAccounting(local, calc: calcLocal)
}

@Test("Backup.loadLocal rejeita arquivos inválidos e Backup.verifyAccounting detecta desequilíbrio")
func backupLoadLocalAndVerifyAccountingRejectInvalidFiles() throws {
    let notBackup = Data(#"{"app":"outro","docs":{"base":{"v":2,"cats":{}}}}"#.utf8)
    #expect(throws: BackupError.notABackup) { try Backup.loadLocal(notBackup) }

    let newer = Data(#"{"app":"alexmoney","meta":{"version":99},"docs":{"base":{"v":99,"cats":{}}}}"#.utf8)
    #expect(throws: BackupError.newer) { try Backup.loadLocal(newer) }

    let huge = Data(repeating: 0x20, count: Backup.maxBytes + 1)
    #expect(throws: BackupError.tooLarge) { try Backup.loadLocal(huge) }

    // Split inválido continua falhando em loadLocal.
    let badSplit = Data(#"{"app":"alexmoney","docs":{"base":{"v":1,"accounts":{"cc":{"name":"C","type":"cash"}},"cats":{"a":{"name":"A","group":"G"},"b":{"name":"B","group":"G"}}},"m-2026-01":{"tx":{"t":{"kind":"expense","acc":"cc","v":1000,"date":"2026-01-05","split":[{"cat":"a","v":400},{"cat":"b","v":400}]}}}}}"#.utf8)
    var splitThrew = false
    do { _ = try Backup.loadLocal(badSplit) } catch BackupError.corrupted { splitThrew = true }
    #expect(splitThrew)

    // card:fantasma em assigned passa por loadLocal mas falha em verifyAccounting sobre o Calc único.
    let ghostCard = Data(#"{"app":"alexmoney","docs":{"base":{"v":1,"accounts":{"cc":{"name":"C","type":"cash"}},"cats":{"a":{"name":"A","group":"G"}}},"m-2026-01":{"assigned":{"card:fantasma":500},"tx":{"s":{"kind":"start","acc":"cc","v":1000,"date":"2026-01-01"}}}}}"#.utf8)
    let loaded = try Backup.loadLocal(ghostCard)
    let calc = Engine.compute(loaded, until: "2027-01")
    var accountingThrew = false
    do { try Backup.verifyAccounting(loaded, calc: calc) } catch BackupError.corrupted { accountingThrew = true }
    #expect(accountingThrew)
}

@Test("HistoryStore carrega fora da main thread e enfileira mudanças preservando seq e cadeia SHA-256")
@MainActor
func historyStoreOffMainThreadAndBuffersPendingMutations() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("alexmoney-hist-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("alexmoney-historico.jsonl")

    var b0 = Budget()
    b0.accounts["cc"] = Account(id: "cc", name: "Conta", type: .cash)
    b0.cats["mer"] = Pot(id: "mer", name: "Mercado", group: "Dia a dia")
    var b1 = b0
    b1.put(Tx(id: "t1", kind: .start, acc: "cc", v: 50_000, date: "2026-01-01"))
    let e1 = try #require(try History.makeEvent(seq: 1, at: "2026-01-01T10:00:00Z", before: b0, after: b1))
    try History.encodeJSONL([e1]).write(to: file, options: .atomic)

    let gate = DispatchSemaphore(value: 0)
    final class FlagBox: @unchecked Sendable {
        var ranOffMain = false
    }
    let flags = FlagBox()

    let store = HistoryStore(loader: { url in
        flags.ranOffMain = !Thread.isMainThread
        gate.wait()
        return HistoryStore.defaultLoad(from: url)
    })

    store.beginLoad(from: file)
    #expect(store.state == .loading)
    #expect(!store.isReady)

    // Duas mudanças feitas imediatamente após o cold start, antes do History.verify terminar.
    var b2 = b1
    b2.put(Tx(id: "t2", kind: .expense, acc: "cc", cat: "mer", v: 5_000, date: "2026-01-02", desc: "Padaria"))
    var b3 = b2
    b3.put(Tx(id: "t3", kind: .expense, acc: "cc", cat: "mer", v: 3_000, date: "2026-01-03", desc: "Café"))

    store.append(at: "2026-01-02T10:00:00Z", action: "tx_add", source: .manual, label: "Padaria", before: b1, after: b2)
    store.append(at: "2026-01-03T10:00:00Z", action: "tx_add", source: .manual, label: "Café", before: b2, after: b3)

    // Libera o carregamento em background e aguarda prontidão.
    gate.signal()
    await store.waitUntilReady()

    #expect(flags.ranOffMain)
    #expect(store.state == .ready)
    #expect(store.events.count == 3)
    #expect(store.events.map(\.seq) == [1, 2, 3])
    #expect(store.events[1].prevHash == store.events[0].hash)
    #expect(store.events[2].prevHash == store.events[1].hash)
    try History.verify(store.events)

    // Confere que o arquivo JSONL em disco também tem cadeia íntegra com 3 eventos.
    let diskEvents = try History.decodeJSONL(Data(contentsOf: file))
    #expect(diskEvents == store.events)
    try History.verify(diskEvents)
}

@Test("HistoryStore com histórico corrompido marca unreadable, descarta fila e não sobrescreve o arquivo")
@MainActor
func historyStoreDoesNotOverwriteCorruptedFile() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("alexmoney-corrupt-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("alexmoney-historico.jsonl")

    let corrupted = Data("{\"corrompido\":true}\n".utf8)
    try corrupted.write(to: file, options: .atomic)

    let store = HistoryStore()
    store.beginLoad(from: file)

    var b1 = Budget()
    b1.accounts["cc"] = Account(id: "cc", name: "Conta", type: .cash)
    store.append(at: "2026-01-02T10:00:00Z", action: "account_add", source: .manual, label: "Conta", before: Budget(), after: b1)

    await store.waitUntilReady()
    #expect(store.state == .unreadable)
    #expect(store.isUnreadable)
    #expect(store.events.isEmpty)
    #expect(try Data(contentsOf: file) == corrupted)
}

@Test("HistoryStore.replace cancela carregamento anterior em andamento")
@MainActor
func historyStoreReplaceSupersedesInFlightLoad() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("alexmoney-replace-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("alexmoney-historico.jsonl")

    let gate = DispatchSemaphore(value: 0)
    let store = HistoryStore(loader: { _ in
        gate.wait()
        return .failure(HistoryError.invalidFormat)
    })

    store.beginLoad(from: file)
    #expect(store.state == .loading)

    store.replace(with: [])
    #expect(store.state == .ready)

    gate.signal()
    await store.waitUntilReady()
    #expect(store.state == .ready)
    #expect(!store.isUnreadable)
}

#if canImport(CryptoKit) && canImport(Combine) && canImport(Security)
@Test("SyncController não lê Chaveiro no init e carrega SyncConfig fora da main thread antes de sincronizar")
@MainActor
func syncControllerLoadsConfigOffMainThread() async {
    final class LoaderState: @unchecked Sendable {
        var calls = 0
        var ranOffMain = false
    }
    let state = LoaderState()
    let expected = SyncConfig(repo: "user/repo", token: "ghp_test", password: "password123")

    let controller = SyncController(config: nil, configLoader: {
        state.calls += 1
        state.ranOffMain = !Thread.isMainThread
        return expected
    })

    // Init não pode disparar leitura síncrona do Chaveiro.
    #expect(state.calls == 0)
    #expect(controller.config == nil)

    // automatic() carrega fora da main thread (sem host, encerra após carregar config).
    await controller.automatic()
    #expect(state.calls == 1)
    #expect(state.ranOffMain)
    #expect(controller.config == expected)

    // Chamada subsequente usa cache e não consulta Chaveiro de novo.
    await controller.loadConfigIfNeeded()
    #expect(state.calls == 1)
}
#endif
