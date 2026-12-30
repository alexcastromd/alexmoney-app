// Carregamento e verificação do histórico fora da main thread, com fila para mudanças feitas logo após abrir o app.
import Foundation

@MainActor
public final class HistoryStore {
    public enum State: Equatable, Sendable {
        case idle
        case loading
        case ready
        case unreadable
    }

    public struct PendingMutation: Sendable {
        public var at: String
        public var action: String?
        public var source: HistorySource
        public var label: String?
        public var before: Budget
        public var after: Budget

        public init(at: String, action: String?, source: HistorySource, label: String?, before: Budget, after: Budget) {
            self.at = at
            self.action = action
            self.source = source
            self.label = label
            self.before = before
            self.after = after
        }
    }

    public private(set) var events: [HistoryEvent] = []
    public private(set) var state: State = .idle

    public var isReady: Bool { state == .ready || state == .unreadable }
    public var isUnreadable: Bool { state == .unreadable }

    private var generation: UInt64 = 0
    private var loadTask: Task<Void, Never>?
    private var pending: [PendingMutation] = []
    private var fileURL: URL?
    private let loader: @Sendable (URL) -> Result<[HistoryEvent], Error>
    private let writer: (@MainActor (HistoryEvent, URL, [HistoryEvent]) -> Void)?
    private let writeOptions: Data.WritingOptions
    private let onUpdate: (@MainActor ([HistoryEvent], State) -> Void)?

    public init(
        writeOptions: Data.WritingOptions = [.atomic],
        loader: (@Sendable (URL) -> Result<[HistoryEvent], Error>)? = nil,
        writer: (@MainActor (HistoryEvent, URL, [HistoryEvent]) -> Void)? = nil,
        onUpdate: (@MainActor ([HistoryEvent], State) -> Void)? = nil
    ) {
        self.writeOptions = writeOptions
        self.loader = loader ?? { Self.defaultLoad(from: $0) }
        self.writer = writer
        self.onUpdate = onUpdate
    }

    nonisolated public static func defaultLoad(from url: URL) -> Result<[HistoryEvent], Error> {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .success([])
        }
        do {
            let data = try Data(contentsOf: url)
            let parsed = try History.decodeJSONL(data)
            try History.verify(parsed)
            return .success(parsed)
        } catch {
            return .failure(error)
        }
    }

    /// Inicia leitura e verificação do JSONL fora do `@MainActor`.
    public func beginLoad(from url: URL) {
        loadTask?.cancel()
        generation &+= 1
        let gen = generation
        fileURL = url
        events = []
        pending = []
        state = .loading
        onUpdate?(events, state)

        let loader = self.loader
        let background = Task.detached(priority: .utility) {
            loader(url)
        }
        loadTask = Task { @MainActor [weak self] in
            let result = await background.value
            guard let self, self.generation == gen else { return }
            self.finishLoad(result)
        }
    }

    /// Aguarda a leitura/verificação em andamento e a gravação das mudanças enfileiradas.
    public func waitUntilReady() async {
        while let task = loadTask {
            await task.value
        }
    }

    /// Registra uma mudança; se o histórico ainda estiver sendo verificado, guarda na fila para manter `seq` e `prevHash`.
    public func append(
        at: String = Dates.isoTimestamp(),
        action: String?,
        source: HistorySource,
        label: String?,
        before: Budget,
        after: Budget
    ) {
        let mutation = PendingMutation(at: at, action: action, source: source, label: label, before: before, after: after)
        switch state {
        case .loading:
            pending.append(mutation)
        case .ready:
            if appendImmediate(mutation) {
                onUpdate?(events, state)
            }
        case .idle, .unreadable:
            break
        }
    }

    /// Substitui o histórico em memória e descarta qualquer carregamento anterior ainda em andamento.
    public func replace(with newEvents: [HistoryEvent], unreadable: Bool = false) {
        loadTask?.cancel()
        loadTask = nil
        generation &+= 1
        pending = []
        events = unreadable ? [] : newEvents
        state = unreadable ? .unreadable : .ready
        onUpdate?(events, state)
    }

    private func finishLoad(_ result: Result<[HistoryEvent], Error>) {
        loadTask = nil
        switch result {
        case .success(let verified):
            events = verified
            state = .ready
            let queued = pending
            pending = []
            for mutation in queued {
                _ = appendImmediate(mutation)
            }
            onUpdate?(events, state)
        case .failure:
            events = []
            pending = []
            state = .unreadable
            onUpdate?(events, state)
        }
    }

    @discardableResult
    private func appendImmediate(_ mutation: PendingMutation) -> Bool {
        let nextSeq = (events.last?.seq ?? 0) + 1
        let prevHash = events.last?.hash
        guard let event = try? History.makeEvent(
            seq: nextSeq,
            at: mutation.at,
            action: mutation.action,
            source: mutation.source,
            label: mutation.label,
            before: mutation.before,
            after: mutation.after,
            prevHash: prevHash
        ) else {
            return false
        }
        events.append(event)
        if let url = fileURL {
            if let writer {
                writer(event, url, events)
            } else {
                appendLine(event, to: url)
            }
        }
        return true
    }

    private func appendLine(_ event: HistoryEvent, to url: URL) {
        guard let line = try? History.encodeLine(event) else { return }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !fm.fileExists(atPath: url.path) {
                try line.write(to: url, options: writeOptions)
            } else {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: line)
                try handle.synchronize()
            }
        } catch {
            if let full = try? History.encodeJSONL(events) {
                try? full.write(to: url, options: writeOptions)
            }
        }
    }
}
