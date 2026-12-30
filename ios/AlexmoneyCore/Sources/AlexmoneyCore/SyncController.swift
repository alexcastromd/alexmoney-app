// O vai e vem da sincronização, igual no Mac e no iPhone.
#if canImport(CryptoKit) && canImport(Combine) && canImport(Security)
import Combine
import Foundation

/// O que o app precisa oferecer para sincronizar.
@MainActor public protocol SyncHost: AnyObject {
    /// Aguarda o histórico local ficar pronto antes de montar o snapshot.
    func waitForSyncReady() async
    /// O orçamento e o histórico de agora; nada quando não dá para sincronizar.
    func syncSnapshot() -> (budget: Budget, history: [HistoryEvent])?
    /// Grava aqui o que veio da nuvem. Devolve falso se não conseguiu.
    func syncApply(_ plan: SyncPlan) -> Bool
    var syncFolder: URL { get }
}

public extension SyncHost {
    func waitForSyncReady() async {}
}

@MainActor public final class SyncController: ObservableObject {
    @Published public private(set) var config: SyncConfig?
    @Published public private(set) var working = false
    /// O que espera a confirmação da pessoa.
    @Published public var review: SyncPlan?
    @Published public private(set) var message = ""
    @Published public private(set) var failed = false

    public weak var host: SyncHost?
    private let api: URL
    private let store: Bool
    private let configLoader: @Sendable () -> SyncConfig?
    private var configLoaded: Bool
    private var configGeneration: UInt64 = 0
    private var configLoadTask: Task<Void, Never>?
    private var checked = Date.distantPast
    private var dismissed: [SyncItem]?

    /// `config`, `api` e `configLoader` só mudam nos testes, para não mexer no Chaveiro nem no GitHub de verdade.
    public init(
        config: SyncConfig? = nil,
        api: URL = URL(string: "https://api.github.com")!,
        configLoader: (@Sendable () -> SyncConfig?)? = nil
    ) {
        self.api = api
        store = config == nil
        self.configLoader = configLoader ?? { SyncKeychain.load() }
        self.config = config
        self.configLoaded = config != nil
    }

    /// Carrega a configuração do Chaveiro fora do `@MainActor` sob demanda.
    public func loadConfigIfNeeded() async {
        if configLoaded { return }
        if let task = configLoadTask {
            await task.value
            return
        }
        let gen = configGeneration
        let loader = configLoader
        let background = Task.detached(priority: .utility) {
            loader()
        }
        let task = Task { @MainActor [weak self] in
            let loaded = await background.value
            guard let self, self.configGeneration == gen else { return }
            self.config = loaded
            self.configLoaded = true
            self.configLoadTask = nil
        }
        configLoadTask = task
        await task.value
    }

    private var baseFile: URL? { host?.syncFolder.appendingPathComponent("sync-base.json") }
    private func session(_ c: SyncConfig) -> SyncSession { SyncSession(remote: SyncGitHub(config: c, api: api)) }

    /// Confere a chave e a senha antes de guardar.
    public func connect(_ c: SyncConfig) async {
        if c.password.count < 8 { return say("Use uma senha com pelo menos 8 letras ou números.", failed: true) }
        working = true
        defer { working = false }
        do {
            let s = session(c)
            try await s.remote.check()
            if let found = try await s.remote.fetch() { _ = try SyncFile.open(found.data, password: c.password) }
            if store { try SyncKeychain.save(c) }
            forget()
            configLoadTask?.cancel()
            configLoadTask = nil
            configGeneration &+= 1
            configLoaded = true
            config = c
            say("Conectado.")
        } catch { say(error.localizedDescription, failed: true) }
        if config == c { await check(quiet: false) }
    }

    public func disconnect() {
        if store { SyncKeychain.delete() }
        forget()
        configLoadTask?.cancel()
        configLoadTask = nil
        configGeneration &+= 1
        configLoaded = true
        config = nil; review = nil
        say("Sincronização desligada neste aparelho. O que está na nuvem continua lá.")
    }

    /// Depois de restaurar uma cópia, o último estado em comum deixa de valer: juntar sem ele nunca apaga nada.
    public func forget() {
        if let f = baseFile { try? FileManager.default.removeItem(at: f) }
        dismissed = nil
    }

    /// Ao abrir o app: olha em silêncio e só aparece se houver algo para confirmar.
    public func automatic() async {
        if Date().timeIntervalSince(checked) < 60 { return }
        await check(quiet: true)
    }

    public func check(quiet: Bool) async {
        await loadConfigIfNeeded()
        guard config != nil, !working, review == nil, let host else { return }
        await host.waitForSyncReady()
        guard let config, !working, review == nil, let now = host.syncSnapshot() else { return }
        working = true
        defer { working = false }
        checked = Date()
        do {
            let base = baseFile.flatMap { try? Data(contentsOf: $0) }.flatMap { try? SyncFile.decodeLocal($0) }
            let local = SyncState(budget: now.budget, times: SyncMerge.times(now.history))
            let plan = try await session(config).prepare(base: base, local: local)
            if plan.isUpToDate {
                try save(plan.merged)
                say("Tudo em dia.")
            } else if plan.incoming.isEmpty && plan.outgoing.isEmpty && plan.version == nil {
                say("Nada para enviar ainda.")
            } else if !quiet || plan.incoming + plan.outgoing != dismissed {
                review = plan
                say("")
            }
        } catch { if !quiet { say(error.localizedDescription, failed: true) } }
    }

    public func later() {
        if let p = review { dismissed = p.incoming + p.outgoing }
        review = nil
    }

    public func confirm() async {
        guard let plan = review, let config, !working, let host else { return }
        review = nil
        working = true
        var again = false
        do {
            if try await session(config).upload(plan, today: Dates.from(Date())) {
                if host.syncApply(plan) {
                    try save(plan.merged)
                    say("Sincronizado.")
                } else {
                    say("A nuvem recebeu, mas não consegui gravar aqui. Sincronize de novo.", failed: true)
                }
            } else { again = true }
        } catch { say(error.localizedDescription, failed: true) }
        working = false
        if again {
            await check(quiet: false)
            if review != nil { say("A nuvem mudou enquanto você conferia. Confira de novo.") }
        }
    }

    private func save(_ s: SyncState) throws {
        guard let f = baseFile else { return }
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SyncFile.encodeLocal(s, today: Dates.from(Date())).write(to: f, options: .atomic)
    }

    private func say(_ text: String, failed: Bool = false) {
        message = text
        self.failed = failed
    }
}
#endif
