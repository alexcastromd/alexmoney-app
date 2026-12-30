// Persistência serial em segundo plano: agrupa gravações do orçamento e encadeia o histórico em FIFO fora da main thread.
import Foundation

public struct HistoryJob: Sendable {
    public let action: String?
    public let source: HistorySource
    public let label: String?
    public let before: Budget
    public let after: Budget
    public let at: String

    public init(
        action: String?,
        source: HistorySource,
        label: String?,
        before: Budget,
        after: Budget,
        at: String = Dates.isoTimestamp()
    ) {
        self.action = action
        self.source = source
        self.label = label
        self.before = before
        self.after = after
        self.at = at
    }
}

public actor BudgetPersistence {
    public typealias WriteHandler = @Sendable (Data, URL, Data.WritingOptions) throws -> Void
    public typealias SaveResultHandler = @Sendable (Error?) async -> Void
    public typealias HistoryAppendedHandler = @Sendable ([HistoryEvent]) async -> Void

    private struct SaveRequest: Sendable {
        let budget: Budget
        let today: String
    }

    private enum HistoryOp: Sendable {
        case append(HistoryJob)
        case replace([HistoryEvent], unreadable: Bool, writeToDisk: Bool)
    }

    private final class Inbox: @unchecked Sendable {
        private let lock = NSLock()
        private var latestSave: SaveRequest?
        private var historyOps: [HistoryOp] = []
        private var flushWaiters: [CheckedContinuation<Void, Never>] = []
        private var isDraining = false

        func enqueue(save: SaveRequest?, history: [HistoryOp]) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if let save {
                latestSave = save
            }
            if !history.isEmpty {
                historyOps.append(contentsOf: history)
            }
            if isDraining {
                return false
            }
            isDraining = true
            return true
        }

        func registerFlush(_ continuation: CheckedContinuation<Void, Never>) -> Bool {
            lock.lock()
            let idle = !isDraining && latestSave == nil && historyOps.isEmpty
            if !idle {
                flushWaiters.append(continuation)
            }
            lock.unlock()
            if idle {
                continuation.resume()
            }
            return !idle
        }

        func takeBatch() -> (save: SaveRequest?, history: [HistoryOp], waiters: [CheckedContinuation<Void, Never>])? {
            lock.lock()
            let save = latestSave
            let ops = historyOps
            let waiters = flushWaiters
            latestSave = nil
            historyOps.removeAll(keepingCapacity: true)
            flushWaiters.removeAll(keepingCapacity: true)
            if save == nil && ops.isEmpty {
                isDraining = false
                lock.unlock()
                for waiter in waiters {
                    waiter.resume()
                }
                return nil
            }
            lock.unlock()
            return (save, ops, waiters)
        }
    }

    public static var defaultWriteOptions: Data.WritingOptions {
        #if os(iOS) || os(watchOS) || os(tvOS) || os(visionOS)
        return [.atomic, .completeFileProtectionUnlessOpen]
        #else
        return [.atomic]
        #endif
    }

    private let fileURL: URL
    private let historyURL: URL
    private let writeOptions: Data.WritingOptions
    private let writeBudget: WriteHandler
    private let onSaveResult: SaveResultHandler?
    private let onHistoryAppended: HistoryAppendedHandler?
    private let inbox = Inbox()

    private var history: [HistoryEvent] = []
    private var historyUnreadable = false

    public init(
        fileURL: URL,
        historyURL: URL,
        writeOptions: Data.WritingOptions = BudgetPersistence.defaultWriteOptions,
        writeBudget: WriteHandler? = nil,
        onSaveResult: SaveResultHandler? = nil,
        onHistoryAppended: HistoryAppendedHandler? = nil
    ) {
        self.fileURL = fileURL
        self.historyURL = historyURL
        self.writeOptions = writeOptions
        self.writeBudget = writeBudget ?? { data, url, options in
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: options)
        }
        self.onSaveResult = onSaveResult
        self.onHistoryAppended = onHistoryAppended
    }

    /// Enfileira a gravação do orçamento (coalescida) e os eventos de histórico (em FIFO estrito) sem bloquear quem chama.
    public nonisolated func enqueue(budget: Budget, today: String, history jobs: [HistoryJob] = []) {
        let shouldStart = inbox.enqueue(
            save: SaveRequest(budget: budget, today: today),
            history: jobs.map(HistoryOp.append)
        )
        if shouldStart {
            startDrain()
        }
    }

    /// Enfileira apenas uma nova tentativa de gravação do orçamento atual.
    public nonisolated func enqueueSave(budget: Budget, today: String) {
        enqueue(budget: budget, today: today, history: [])
    }

    /// Sincroniza o estado do histórico do ator em FIFO (ex.: após load, restore, reset, recover ou desfazer reset).
    public nonisolated func enqueueReplaceHistory(_ events: [HistoryEvent], unreadable: Bool, writeToDisk: Bool) {
        let shouldStart = inbox.enqueue(
            save: nil,
            history: [.replace(events, unreadable: unreadable, writeToDisk: writeToDisk)]
        )
        if shouldStart {
            startDrain()
        }
    }

    /// Barreira assíncrona: só retorna depois que todas as gravações e eventos enfileirados antes dela terminam no disco.
    public nonisolated func flush() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            _ = inbox.registerFlush(continuation)
        }
    }

    public func currentHistory() -> [HistoryEvent] {
        history
    }

    private nonisolated func startDrain() {
        Task.detached(priority: .userInitiated) { [self] in
            await self.drainLoop()
        }
    }

    private func drainLoop() async {
        while let batch = inbox.takeBatch() {
            var saveSucceeded = true

            if let save = batch.save {
                do {
                    let data = try Backup.encode(save.budget, today: save.today)
                    try writeBudget(data, fileURL, writeOptions)
                    if let onSaveResult {
                        await onSaveResult(nil)
                    }
                } catch {
                    saveSucceeded = false
                    if let onSaveResult {
                        await onSaveResult(error)
                    }
                }
            }

            if !batch.history.isEmpty {
                var appendedInBatch: [HistoryEvent] = []
                for op in batch.history {
                    switch op {
                    case .replace(let events, let unreadable, let writeToDisk):
                        // Flush any previously buffered appended lines before replacing history state.
                        if !appendedInBatch.isEmpty {
                            persistHistoryLines(appendedInBatch)
                            if let onHistoryAppended {
                                await onHistoryAppended(appendedInBatch)
                            }
                            appendedInBatch.removeAll(keepingCapacity: true)
                        }
                        history = events
                        historyUnreadable = unreadable
                        if writeToDisk {
                            try? saveFullHistory()
                        }

                    case .append(let job):
                        guard saveSucceeded, !historyUnreadable else { continue }
                        let nextSeq = (history.last?.seq ?? 0) + 1
                        let prevHash = history.last?.hash
                        guard let event = try? History.makeEvent(
                            seq: nextSeq,
                            at: job.at,
                            action: job.action,
                            source: job.source,
                            label: job.label,
                            before: job.before,
                            after: job.after,
                            prevHash: prevHash
                        ) else { continue }
                        history.append(event)
                        appendedInBatch.append(event)
                    }
                }

                if !appendedInBatch.isEmpty {
                    persistHistoryLines(appendedInBatch)
                    if let onHistoryAppended {
                        await onHistoryAppended(appendedInBatch)
                    }
                }
            }

            for waiter in batch.waiters {
                waiter.resume()
            }
        }
    }

    private func persistHistoryLines(_ events: [HistoryEvent]) {
        var payload = Data()
        for event in events {
            guard let line = try? History.encodeLine(event) else { return }
            payload.append(line)
        }
        guard !payload.isEmpty else { return }
        do {
            try FileManager.default.createDirectory(at: historyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: historyURL.path) {
                try payload.write(to: historyURL, options: writeOptions)
            } else {
                let handle = try FileHandle(forWritingTo: historyURL)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: payload)
                try handle.synchronize()
            }
        } catch {
            try? saveFullHistory()
        }
    }

    private func saveFullHistory() throws {
        try FileManager.default.createDirectory(at: historyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if history.isEmpty {
            if FileManager.default.fileExists(atPath: historyURL.path) {
                try FileManager.default.removeItem(at: historyURL)
            }
        } else {
            try History.encodeJSONL(history).write(to: historyURL, options: writeOptions)
        }
    }
}
