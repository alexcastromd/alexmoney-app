// Testes do ator de persistência em segundo plano: coalescência, fila FIFO de histórico, barreira flush e erro/retry.
import Foundation
import Testing
@testable import AlexmoneyCore

private final class AtomicCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return _value
    }

    @discardableResult
    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        _value += 1
        return _value
    }
}

private final class ResultRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _errors: [Bool] = []
    private var _events: [HistoryEvent] = []

    var errors: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return _errors
    }

    var events: [HistoryEvent] {
        lock.lock()
        defer { lock.unlock() }
        return _events
    }

    func recordError(_ hasError: Bool) {
        lock.lock()
        _errors.append(hasError)
        lock.unlock()
    }

    func appendEvents(_ newEvents: [HistoryEvent]) {
        lock.lock()
        _events.append(contentsOf: newEvents)
        lock.unlock()
    }
}

private func makeTempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("alexmoney-persistence-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

@Test("BudgetPersistence: coalescência de gravações rápidas e histórico FIFO verificado")
func persistenceCoalescingAndHistoryOrder() async throws {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let fileURL = dir.appendingPathComponent("alexmoney.json")
    let historyURL = dir.appendingPathComponent("alexmoney-historico.jsonl")
    let writeCount = AtomicCounter()
    let recorder = ResultRecorder()

    let persistence = BudgetPersistence(
        fileURL: fileURL,
        historyURL: historyURL,
        writeBudget: { data, url, options in
            let n = writeCount.increment()
            if n == 1 {
                // Pequena pausa na primeira escrita para garantir que edições seguintes se acumulem na fila.
                Thread.sleep(forTimeInterval: 0.05)
            }
            try data.write(to: url, options: options)
        },
        onSaveResult: { error in
            recorder.recordError(error != nil)
        },
        onHistoryAppended: { events in
            recorder.appendEvents(events)
        }
    )

    var b = mk([start(100_000)])
    let editCount = 8
    for i in 1...editCount {
        let before = b
        b.put(Tx(id: "t\(i)", kind: .expense, acc: "cc", cat: "mer", v: i * 100, date: "2026-01-10", desc: "Compra \(i)"))
        persistence.enqueue(
            budget: b,
            today: "2026-01-20",
            history: [HistoryJob(action: "tx", source: .manual, label: "Compra \(i)", before: before, after: b, at: "2026-01-20T10:00:0\(i)Z")]
        )
    }

    await persistence.flush()

    // Escritas rápidas devem coalescer: bem menos escritas em alexmoney.json do que o total de edições.
    #expect(writeCount.value < editCount)
    #expect(recorder.errors.allSatisfy { !$0 })

    // O orçamento salvo em disco deve ser exatamente o estado mais recente.
    let loaded = try Backup.load(Data(contentsOf: fileURL))
    #expect(loaded == b)
    #expect(loaded.tx.count == editCount + 1)

    // Todos os eventos de histórico devem estar em ordem FIFO contígua e passar em History.verify.
    let diskHistory = try History.decodeJSONL(Data(contentsOf: historyURL))
    try History.verify(diskHistory)
    #expect(diskHistory.count == editCount)
    #expect(diskHistory.map(\.seq) == Array(1...editCount))
    #expect(diskHistory.map(\.label) == (1...editCount).map { "Compra \($0)" })
    #expect(recorder.events == diskHistory)
}

@Test("BudgetPersistence: erro de gravação notifica falha e retry limpa o erro")
func persistenceErrorAndRetryRecovery() async throws {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let fileURL = dir.appendingPathComponent("alexmoney.json")
    let historyURL = dir.appendingPathComponent("alexmoney-historico.jsonl")
    let attempts = AtomicCounter()
    let recorder = ResultRecorder()

    struct SimulatedDiskError: Error {}

    let persistence = BudgetPersistence(
        fileURL: fileURL,
        historyURL: historyURL,
        writeBudget: { data, url, options in
            if attempts.increment() == 1 {
                throw SimulatedDiskError()
            }
            try data.write(to: url, options: options)
        },
        onSaveResult: { error in
            recorder.recordError(error != nil)
        }
    )

    let b = mk([start(50_000), buy("cc", "mer", 2_500, "2026-01-12")])
    persistence.enqueue(
        budget: b,
        today: "2026-01-20",
        history: [HistoryJob(action: "tx", source: .manual, label: "Teste", before: Budget(), after: b)]
    )
    await persistence.flush()

    // Primeira tentativa falha e não grava o histórico.
    #expect(recorder.errors == [true])
    #expect(!FileManager.default.fileExists(atPath: fileURL.path))
    #expect(!FileManager.default.fileExists(atPath: historyURL.path))

    // Retry re-enfileira e limpa o erro ao ter sucesso.
    persistence.enqueueSave(budget: b, today: "2026-01-20")
    await persistence.flush()

    #expect(recorder.errors == [true, false])
    let loaded = try Backup.load(Data(contentsOf: fileURL))
    #expect(loaded == b)
}

@Test("BudgetPersistence: replaceHistory sincroniza sequência após reset e restauração")
func persistenceReplaceHistorySync() async throws {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let fileURL = dir.appendingPathComponent("alexmoney.json")
    let historyURL = dir.appendingPathComponent("alexmoney-historico.jsonl")
    let persistence = BudgetPersistence(fileURL: fileURL, historyURL: historyURL)

    let b0 = Budget()
    let b1 = mk([start(10_000)])
    persistence.enqueue(budget: b1, today: "2026-01-20", history: [HistoryJob(action: "begin", source: .manual, label: "Início", before: b0, after: b1)])
    await persistence.flush()
    #expect(await persistence.currentHistory().count == 1)

    // Simula reset: limpa histórico e recomeça sequência em 1.
    persistence.enqueueReplaceHistory([], unreadable: false, writeToDisk: true)
    await persistence.flush()
    #expect(await persistence.currentHistory().isEmpty)
    #expect(!FileManager.default.fileExists(atPath: historyURL.path))

    var b2 = b1
    b2.put(Tx(id: "t1", kind: .expense, acc: "cc", cat: "mer", v: 500, date: "2026-01-15", desc: "Café"))
    persistence.enqueue(budget: b2, today: "2026-01-20", history: [HistoryJob(action: "tx", source: .manual, label: "Café", before: b1, after: b2)])
    await persistence.flush()

    let diskHistory = try History.decodeJSONL(Data(contentsOf: historyURL))
    try History.verify(diskHistory)
    #expect(diskHistory.count == 1)
    #expect(diskHistory[0].seq == 1)
    #expect(diskHistory[0].prevHash == nil)
}
