import AlexmoneyCore
import Foundation

/// Estado do app no Mac: o orçamento, o que é calculado a partir dele e a gravação em disco.
/// Os arquivos têm o mesmo formato dos do iPhone.
@MainActor final class Model: ObservableObject, SyncHost {
    enum Section: String, CaseIterable { case plan = "Plano", accounts = "Contas", sync = "Sincronizar" }

    @Published var section = Section.plan
    @Published var envelopesMode = UserDefaults.standard.bool(forKey: "modoEnvelopes") {
        didSet {
            UserDefaults.standard.set(envelopesMode, forKey: "modoEnvelopes")
            if envelopesMode != oldValue { recalc() }
        }
    }
    @Published private(set) var budget = Budget()
    @Published private(set) var calc = Calc()
    @Published private(set) var cards: [CardStatus] = []
    @Published private(set) var envSummary = EnvelopeSummary()
    @Published private(set) var envBridge = EnvelopeBridge()
    @Published private(set) var today = Dates.from(Date())
    @Published var month = Dates.month(Dates.from(Date())) { didSet { if month != oldValue { recalc() } } }
    /// Aviso de erro que a tela mostra.
    @Published var problem: String?
    /// O arquivo existe mas não abriu: nada é gravado por cima dele.
    @Published private(set) var unreadable = false
    @Published private(set) var canUndo = false

    private var history: [HistoryEvent] = []
    private var historyUnreadable = false
    private var phone = Phone()                 // ajustes do iPhone que vieram na cópia, para devolver ao exportar
    private var previous: Budget?
    private let folder: URL
    lazy var sync: SyncController = { let s = SyncController(); s.host = self; return s }()

    private var file: URL { folder.appendingPathComponent("alexmoney.json") }
    private var historyFile: URL { folder.appendingPathComponent("alexmoney-historico.jsonl") }
    private var phoneFile: URL { folder.appendingPathComponent("iphone.json") }

    init(folder: URL? = nil) {
        if let folder { self.folder = folder }
        else if let dir = ProcessInfo.processInfo.environment["ALEXMONEY_DIR"] { self.folder = URL(fileURLWithPath: dir, isDirectory: true) }
        else {
            self.folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Alexmoney", isDirectory: true)
        }
        load()
    }

    // ---------- leitura ----------
    var now: String { Dates.month(today) }
    var activeAccounts: [Account] { budget.accountList.filter { !$0.archived } }
    var cashAccounts: [Account] { activeAccounts.filter { !$0.isCard } }
    var activeCards: [CardStatus] { cards.filter { !$0.card.archived } }
    var pots: [Pot] { budget.catList.filter { !$0.hidden } }
    var free: Int { Engine.free(calc, month) }
    var inPots: Int { pots.reduce(0) { $0 + max(0, envelope($1.id).avail) } }
    var forBills: Int { activeCards.reduce(0) { $0 + max(0, envelope(cardKey($1.id)).avail) } }
    var cashToday: Int { cashAccounts.reduce(0) { $0 + Engine.accountBalance(budget, $1.id) } }
    var wealth: Wealth { Engine.wealth(budget, cards: activeCards) }
    var upcoming: Int { activeCards.reduce(0) { $0 + $1.upcoming } }
    func envelope(_ key: String) -> Envelope { calc.envelope(month, key) }
    func accountName(_ id: String?) -> String { id.flatMap { budget.accounts[$0].map(label) } ?? "Conta removida" }
    /// Como no iPhone: "Nubank conta" aparece só como "Nubank".
    func label(_ a: Account) -> String { !a.isCard && a.name.hasSuffix(" conta") ? String(a.name.dropLast(6)) : a.name }
    func potName(_ id: String?) -> String {
        guard let id, id != noCategory else { return "Sem pote" }
        if let c = cardId(id) { return "Fatura \(accountName(c))" }
        return budget.cats[id]?.name ?? "Pote removido"
    }

    // ---------- mudanças ----------
    private func change(_ label: String, action: String? = nil, _ edit: (inout Budget) throws -> Void) throws {
        if unreadable { throw Invalid("Não consegui abrir seus dados. Importe uma cópia.") }
        let before = budget
        var b = budget
        try edit(&b)
        let afterUser = b
        _ = Engine.postDue(&b, today: today)
        if b == before { return }
        try write(b)                              // sem gravar, nada muda na tela
        previous = before; canUndo = true
        budget = b
        appendHistory(action: action, source: .manual, label: label, before: before, after: afterUser)
        appendHistory(action: "scheduled_post", source: .scheduled, label: "Lançamento agendado lançado", before: afterUser, after: b)
        recalc()
    }

    private func attempt(_ work: () throws -> Void) -> Bool {
        do { try work(); return true }
        catch let e as Invalid { problem = e.message }
        catch { problem = "Não consegui salvar: \(error.localizedDescription)" }
        return false
    }

    func assign(_ key: String, _ value: Int) {
        let m = month
        _ = attempt { try change("Dinheiro distribuído") { $0.assign(m, key, value) } }
    }

    func setEnvelopeLimit(_ key: String, _ value: Int) {
        let m = month
        _ = attempt { try change("Envelope alterado") { $0.updateEnvelope(m, key, value) } }
    }

    func toggleRollover(_ key: String) {
        let m = now
        let on = !(budget.envelopeRollovers[key]?.enabled == true)
        _ = attempt { try change(on ? "Acumula no próximo mês" : "Zera todo mês") { $0.setEnvelopeRollover(key, enabled: on, since: m) } }
    }

    func add(_ t: Tx) -> Bool {
        attempt { try change("Lançamento") { b in try b.validate(t, today: today); b.put(t) } }
    }

    func undo() {
        guard let p = previous else { return }
        let before = budget
        _ = attempt {
            try write(p)
            budget = p; previous = nil; canUndo = false
            appendHistory(action: "undo", source: .system, label: "Ação desfeita", before: before, after: p)
            recalc()
        }
    }

    /// O dia virou com o app aberto.
    func refreshDay() {
        let d = Dates.from(Date())
        if d == today { return }
        let followed = month == now
        today = d
        if followed { month = now }
        if !unreadable && !budget.isEmpty { _ = attempt { try change("Lançamento agendado lançado", action: "scheduled_post") { _ in } } }
        recalc()
    }

    private func recalc() {
        calc = Engine.compute(budget, until: max(month, Dates.add(now, 12)))
        cards = budget.accountList.filter(\.isCard).compactMap { Engine.cardStatus(budget, calc, $0.id, today: today) }
        envSummary = Engine.envelopes(budget, month, today: today)
        if envelopesMode {
            envBridge = Engine.envelopeBridge(budget, calc, month, today: today, summary: envSummary, cards: activeCards)
        } else {
            envBridge = EnvelopeBridge()
        }
    }

    // ---------- cópia ----------
    /// Troca o orçamento inteiro pelo da cópia. O de antes fica guardado em outro arquivo.
    func restore(_ copy: Backup) -> Bool {
        attempt {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let stamp = Dates.exportStamp()
            for (url, name) in [(file, "alexmoney-antes-\(stamp)-\(UUID().uuidString.prefix(4)).json"), (historyFile, "historico-antes-\(stamp)-\(UUID().uuidString.prefix(4)).jsonl")]
            where FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.copyItem(at: url, to: folder.appendingPathComponent(name))
            }
            let restored = copy.budget()
            var b = restored
            _ = Engine.postDue(&b, today: today)
            try write(b)
            unreadable = false; historyUnreadable = false
            budget = b; previous = nil; canUndo = false
            history = copy.history
            try saveHistory()
            phone = copy.phone; phone.previous = nil
            if let mode = copy.phone.envelopesMode { envelopesMode = mode }
            try JSONEncoder().encode(phone).write(to: phoneFile, options: .atomic)
            appendHistory(action: "scheduled_post", source: .scheduled, label: "Lançamento agendado lançado", before: restored, after: b)
            month = now
            recalc()
            sync.forget()
        }
    }

    // ---------- sincronização ----------
    var syncFolder: URL { folder }
    func syncSnapshot() -> (budget: Budget, history: [HistoryEvent])? { unreadable ? nil : (budget, history) }
    func syncApply(_ plan: SyncPlan) -> Bool {
        attempt {
            let before = budget
            var b = budget
            try SyncMerge.apply(plan, to: &b)
            let merged = b
            _ = Engine.postDue(&b, today: today)
            if b == before { return }
            try write(b)
            budget = b; previous = nil; canUndo = false       // desfazer depois apagaria na nuvem o que veio de lá
            appendHistory(action: "sync", source: .system, label: "Sincronizado", before: before, after: merged)
            appendHistory(action: "scheduled_post", source: .scheduled, label: "Lançamento agendado lançado", before: merged, after: b)
            recalc()
        }
    }

    /// A cópia para restaurar no iPhone.
    func exportCopy() throws -> Data {
        var p = phone
        p.envelopesMode = envelopesMode
        return try Backup.encode(budget, today: today, phone: p, history: history, exportedAt: Dates.isoTimestamp(),
                          appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, source: "mac", pretty: true)
    }

    // ---------- disco ----------
    private func load() {
        if FileManager.default.fileExists(atPath: file.path) {
            do { budget = try Backup.load(Data(contentsOf: file)) } catch { unreadable = true; problem = "Não consegui abrir seus dados. O arquivo continua no Mac e nada foi apagado." }
        }
        if FileManager.default.fileExists(atPath: historyFile.path) {
            do {
                let parsed = try History.decodeJSONL(Data(contentsOf: historyFile))
                try History.verify(parsed)
                history = parsed
            } catch { historyUnreadable = true }
        }
        if let data = try? Data(contentsOf: phoneFile), let saved = try? JSONDecoder().decode(Phone.self, from: data) { phone = saved }
        recalc()
        if !unreadable && !budget.isEmpty { _ = attempt { try change("Lançamento agendado lançado", action: "scheduled_post") { _ in } } }
        previous = nil; canUndo = false
    }

    private func write(_ b: Budget) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Backup.encode(b, today: today).write(to: file, options: .atomic)
    }

    private func saveHistory() throws {
        if history.isEmpty {
            if FileManager.default.fileExists(atPath: historyFile.path) { try FileManager.default.removeItem(at: historyFile) }
        } else {
            try History.encodeJSONL(history).write(to: historyFile, options: .atomic)
        }
    }

    private func appendHistory(action: String?, source: HistorySource, label: String, before: Budget, after: Budget) {
        if historyUnreadable { return }
        guard let event = try? History.makeEvent(seq: (history.last?.seq ?? 0) + 1, at: Dates.isoTimestamp(), action: action, source: source,
                                                 label: label, before: before, after: after, prevHash: history.last?.hash) else { return }
        history.append(event)
        do { try saveHistory() } catch { problem = "Salvei a mudança, mas não o histórico dela." }
    }
}
