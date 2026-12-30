// [Compartilhado: Potes e Envelopes] Estado principal do app iOS, persistência local, histórico, sincronização e `mode: AppMode`.
import AlexmoneyCore
import Foundation
import Observation
#if canImport(UIKit)
import UIKit
#endif

/// Estado do app: o orçamento, o que é calculado a partir dele e a gravação em disco.
@MainActor @Observable
final class AppModel: SyncHost {
    /// Um só para as telas e para os Atalhos, que rodam no mesmo app.
    static let shared = AppModel()
    struct Toast: Equatable { var id = UUID(); var text: String; var canUndo = false; var failed = false }
    /// `add` é o botão de registrar na barra: abre a janela e nunca fica escolhido.
    enum Section: Hashable { case home, month, log, accounts, add }

    static let hideDebtsKey = "ocultar-dividas"
    /// Oculta empréstimos, faturas parceladas e parcelas futuras em todas as telas, lembrando a escolha.
    var hideDebts: Bool { didSet { UserDefaults.standard.set(hideDebts, forKey: Self.hideDebtsKey) } }
    private(set) var budget = Budget()
    private(set) var calc = Calc()
    private(set) var cards: [CardStatus] = []          // todos, inclusive encerrados
    private(set) var refinancings: [Refinancing] = []
    private(set) var coming: [String: Int] = [:]
    /// O que vence e o que entra no próximo mês, e qual dinheiro paga cada conta.
    private(set) var outlook = Outlook(until: "")
    /// O próximo dinheiro agendado e o que a pessoa planejou para ele.
    private(set) var incomeAhead: IncomeAhead?
    private(set) var planStatus: PlanStatus?
    /// Contas que ficam sem saldo nos próximos dias, e o que outras pessoas mandaram adiantado.
    private(set) var accountGaps: [AccountGap] = []
    private(set) var advances: [Advance] = []
    @ObservationIgnored private var planned: (budget: Budget, today: String)?
    private(set) var history: [HistoryEvent] = []
    private(set) var isDemo = false
    private(set) var today = Dates.from(.now)
    /// O arquivo existe mas não pôde ser lido: nada é gravado por cima dele.
    private(set) var unreadable = false
    private var historyUnreadable = false
    @ObservationIgnored private var lastLoadAt: Date?
    private static let loadRetryWindow: TimeInterval = 2
    private(set) var saveError: String?
    /// Há um orçamento guardado antes de "Apagar tudo".
    private(set) var hasPrevious = false
    var toast: Toast?
    /// Arquivo que chegou de fora e espera a vez de abrir.
    struct Arrival: Identifiable { let id = UUID(); var text: String; var copy: Backup? }
    var arrival: Arrival?
    var section = Section.home
    /// Modo de uso atual: Potes (orçamento com dinheiro real) ou Envelopes (limite mensal de gastos).
    /// Os lançamentos são os mesmos nos dois modos.
    var mode: AppMode {
        didSet {
            UserDefaults.standard.set(mode == .envelopes, forKey: AppMode.key)
            if mode != oldValue {
                planEditing = false
                planFilter = .all
                envelopeFilter = .all
                recalc()
            }
        }
    }
    /// Atalho booleano para `mode == .envelopes`.
    var envelopesMode: Bool {
        get { mode == .envelopes }
        set { mode = newValue ? .envelopes : .pots }
    }
    /// Resumos em cache do mês atual e do mês selecionado na aba Envelopes.
    private(set) var currentEnvelopes = EnvelopeSummary()
    private(set) var monthEnvelopes = EnvelopeSummary()
    /// "pote" ou "envelope", conforme o modo.
    var potWord: String { mode.itemSingular }
    var noPotName: String { mode.noItem }
    func envelopeSummary(_ m: String) -> EnvelopeSummary {
        if m == month && !monthEnvelopes.month.isEmpty { return monthEnvelopes }
        if m == now && !currentEnvelopes.month.isEmpty { return currentEnvelopes }
        return Engine.envelopes(budget, m, today: today)
    }
    /// Quanto resta no pote (ou no envelope) para escolher ao registrar.
    func available(_ m: String, _ id: String) -> Int { envelopesMode ? envelopeSummary(m).remaining(id) : calc.envelope(m, id).avail }
    var planFilter = MonthView.Filter.all
    var envelopeFilter = EnvelopesView.Filter.all
    /// A folha de distribuir está aberta.
    var planEditing = false
    var showingSettings = false
    /// Um atalho pediu a tela de registrar.
    var quickEntry = false
    var logFilter = LogFilter.all
    /// Conta ou cartão aberto em Contas: um gasto novo já começa nele.
    var openAccount: String?
    var month: String {
        didSet {
            if !Dates.isReasonableMonth(month) {
                month = Dates.isReasonableMonth(oldValue) ? oldValue : now
                return
            }
            if month != oldValue { recalc() }
        }
    }
    private var previous: Budget?
    private var previousMode: AppMode?
    @ObservationIgnored lazy var sync: SyncController = { let s = SyncController(); s.host = self; return s }()
    @ObservationIgnored private lazy var persistence: BudgetPersistence = {
        BudgetPersistence(
            fileURL: Self.file,
            historyURL: Self.historyFile,
            onSaveResult: { [weak self] error in
                await MainActor.run {
                    guard let self else { return }
                    self.saveError = error == nil ? nil : Self.saveErrorMessage
                }
            },
            onHistoryAppended: { [weak self] events in
                await MainActor.run {
                    guard let self, !self.historyUnreadable else { return }
                    self.history.append(contentsOf: events)
                }
            }
        )
    }()
    private var previousHistory: [HistoryEvent]?
    /// Respostas do guia do começo, enquanto ele está aberto.
    var guide: Guide?
    private(set) var guidePlan: Guide.Preview?
    private(set) var hasDraft = false
    private var finished: Guide?                      // para o "Desfazer" devolver o rascunho

    enum LogFilter: Hashable { case all, noPot, account(String) }

    init() {
        // Lê antes da primeira renderização para não mostrar valores por um instante ao abrir o app.
        hideDebts = UserDefaults.standard.bool(forKey: Self.hideDebtsKey)
        mode = AppMode.current
        month = Dates.month(Dates.from(.now))
        load()
    }

    var now: String { Dates.month(today) }
    var activeCards: [CardStatus] { cards.filter { !$0.card.archived } }
    var activeAccounts: [Account] { budget.accountList.filter { !$0.archived } }
    var cashAccounts: [Account] { activeAccounts.filter { !$0.isCard } }
    var pots: [Pot] { budget.catList.filter { !$0.hidden } }
    var free: Int { Engine.free(calc, month) }
    /// Há dinheiro em potes para devolver quando o livre fica negativo; senão são as contas que estão no vermelho.
    var canFix: Bool { (pots.map(\.id) + activeCards.map { cardKey($0.id) }).contains { envelope($0).avail > 0 } }
    /// Dinheiro nas contas hoje, sem cartões.
    var cashToday: Int { cashAccounts.reduce(0) { $0 + Engine.accountBalance(budget, $1.id) } }
    /// Saldo depois das faturas = contas − faturas atuais (empréstimos só como informação).
    var wealth: Wealth { Engine.wealth(budget, cards: activeCards) }

    func envelope(_ key: String) -> Envelope { calc.envelope(month, key) }
    func card(_ id: String) -> CardStatus? { cards.first { $0.id == id } }
    func need(_ p: Pot) -> Need { Engine.targetNeed(p, calc, month, current: now, coming: coming[p.id] ?? 0) }
    var goalTotal: Int { Engine.goalTotal(budget, calc, now) }
    /// Parcelas do cartão neste mês que nenhuma meta conta.
    var parcelTotal: Int { Engine.parcelTotal(budget, now) }
    var usualIncome: Int { Engine.usualIncome(budget, calc, now) }
    func accountName(_ id: String?) -> String { id.flatMap { budget.accounts[$0]?.label } ?? "Conta removida" }
    /// Fora de Contas, o cartão se identifica quando há também uma conta do mesmo banco.
    func accountTag(_ id: String?) -> String {
        let name = accountName(id)
        return budget.isCard(id) && budget.accountList.contains { !$0.isCard && BankPicker.same($0.label, name) } ? "Cartão \(name)" : name
    }
    func potName(_ id: String?) -> String {
        guard let id, id != noCategory else { return noPotName }
        if let c = cardId(id) { return "Fatura \(accountName(c))" }
        return budget.cats[id]?.name ?? "\(potWord.capitalizedFirst) removido"
    }

    // ---------- mudanças ----------
    /// Põe ou tira um pote do Início.
    func essential(_ id: String, _ on: Bool) { change(on ? "Marcado como essencial" : "Deixou de ser essencial") { $0.cats[id]?.essential = on } }
    func pin(_ id: String, _ on: Bool) { change(on ? "Fixado no Início" : "Tirado do Início") { $0.cats[id]?.pinned = on } }

    /// Aplica uma mudança, grava e guarda o estado anterior para "Desfazer".
    func change(_ message: String? = nil, action: String? = nil, source: HistorySource = .manual, label: String? = nil, _ edit: (inout Budget) throws -> Void) rethrows {
        let before = budget
        var b = budget
        try edit(&b)
        let afterUser = b
        let posted = Engine.postDue(&b, today: today)
        let afterDue = b
        previous = budget; previousHistory = nil; previousMode = nil; finished = nil
        budget = b
        recalc()
        var jobs = [HistoryJob(action: action, source: source, label: label ?? message, before: before, after: afterUser)]
        if posted > 0 {
            jobs.append(HistoryJob(action: "scheduled_post", source: .scheduled, label: "Lançamento agendado lançado", before: afterUser, after: afterDue))
        }
        enqueuePersist(history: jobs)
        toast = message.map { Toast(text: $0, canUndo: true) }
    }

    func undo() {
        guard let p = previous else { return }
        let before = budget
        let restoredHistory = previousHistory
        let restoredMode = previousMode
        budget = p; previous = nil; previousHistory = nil; previousMode = nil; toast = nil
        if let restoredMode, restoredMode != mode {
            mode = restoredMode
        } else {
            recalc()
        }
        if let g = finished {
            saveDraft(g); finished = nil
            enqueuePersist(history: [HistoryJob(action: "undo", source: .system, label: "Ação desfeita", before: before, after: p)])
        } else if guide != nil && !p.isEmpty {
            guide = nil; guidePlan = nil; hasDraft = false
            try? FileManager.default.removeItem(at: Self.draft)
            if let restoredHistory {
                history = restoredHistory
                historyUnreadable = false
                persistence.enqueueReplaceHistory(restoredHistory, unreadable: false, writeToDisk: true)
            }
            enqueuePersist()
            discardPrevious()   // desfez o "Apagar tudo"
        } else if let restoredHistory {
            history = restoredHistory
            historyUnreadable = false
            persistence.enqueueReplaceHistory(restoredHistory, unreadable: false, writeToDisk: true)
            enqueuePersist()
        } else {
            enqueuePersist(history: [HistoryJob(action: "undo", source: .system, label: "Ação desfeita", before: before, after: p)])
        }
    }

    /// O dia virou com o app aberto: as datas andam e os agendados entram.
    func refreshDay() {
        let d = Dates.from(.now)
        if d == today { return }
        let followed = month == now
        today = d
        if followed { month = now }
        if var g = guide { g.resume(today: d); guide = g }
        postDueIfNeeded()
    }

    private func postDueIfNeeded() {
        guard !unreadable && !budget.isEmpty else {
            recalc()
            return
        }
        let before = budget
        var b = budget
        let posted = Engine.postDue(&b, today: today)
        guard posted > 0 else {
            recalc()
            return
        }
        previous = before; previousHistory = nil; finished = nil
        budget = b
        recalc()
        enqueuePersist(history: [HistoryJob(action: "scheduled_post", source: .scheduled, label: "Lançamento agendado lançado", before: before, after: b)])
    }

    private func recalc() {
        calc = Engine.compute(budget, until: max(month, Dates.add(now, 12)))
        cards = budget.accountList.filter(\.isCard).compactMap { Engine.cardStatus(budget, calc, $0.id, today: today) }
        refinancings = Engine.refinancings(budget, cards: cards)
        coming = Engine.upcoming(budget, month, today: today)
        // Refazer o plano custa mais que o resto: trocar de mês na tela não muda nada nele.
        if planned?.budget != budget || planned?.today != today {
            accountGaps = Engine.accountGaps(budget, today: today)
            advances = Engine.advances(budget)
            incomeAhead = Engine.incomeAhead(budget, today: today)
            planStatus = Engine.planStatus(budget, calc, today: today)
            planned = (budget, today)
        }
        outlook = Engine.outlook(budget, calc, today: today, plan: envelopesMode ? nil : planStatus, pooled: envelopesMode)
        currentEnvelopes = Engine.envelopes(budget, now, today: today)
        monthEnvelopes = month == now ? currentEnvelopes : Engine.envelopes(budget, month, today: today)
        rescheduleNotices()
    }

    /// Dados fictícios ou arquivo ilegível não mexem nos avisos já marcados.
    func rescheduleNotices() {
        if !isDemo && !unreadable { DueNotices.schedule(Engine.reminders(budget, today: today)) }
    }

    // ---------- atalhos ----------
    /// O que chegou de um atalho: o texto da notificação, ou os campos da Carteira.
    struct Notice: Codable, Equatable {
        var text = "", value = "", place = "", from = ""
        var date = Dates.from(.now)
        var at = Date.now.timeIntervalSince1970
        /// Conta e pote escolhidos na lista do atalho.
        var account: String?
        var pot: String?
        /// Digitado pela pessoa: duas compras iguais seguidas são mesmo duas.
        var manual: Bool?
    }
    private static let queue = "atalhos", last = "atalho-ultimo"

    /// Com o iPhone bloqueado o orçamento não abre: o aviso espera e entra quando o app for aberto.
    func logNotice(_ n: Notice) async -> String {
        refreshDay()
        if unreadable, lastLoadAt.map({ abs(Date.now.timeIntervalSince($0)) >= Self.loadRetryWindow }) ?? true {
            load()
        }
        if unreadable || isDemo || guide != nil {
            var waiting = waitingNotices()
            waiting.append(n)
            UserDefaults.standard.set(try? JSONEncoder().encode(waiting), forKey: Self.queue)
            await flushPersistence()
            return "Guardado. Entra quando você abrir o app."
        }
        if budget.isEmpty {
            await flushPersistence()
            return "Monte seu orçamento no app antes de usar o atalho."
        }
        return await record(n)
    }

    private enum ParsedNotice {
        case ok(Tx, key: String)
        case skip(String)
    }

    func drainNotices() {
        if unreadable || isDemo || guide != nil || budget.isEmpty { return }
        let waiting = waitingNotices()
        if waiting.isEmpty { return }
        let before = budget
        var b = budget
        var seen = UserDefaults.standard.dictionary(forKey: Self.last) as? [String: Double] ?? [:]
        var mutated = false
        for n in waiting {
            guard case .ok(let t, let key) = parseNotice(n, in: b, seen: seen) else { continue }
            do {
                try b.validate(t, today: today)
                b.put(t)
                seen = markSeen(seen, key: key, at: n.at)
                mutated = true
            } catch {
                continue
            }
        }
        if !mutated {
            UserDefaults.standard.removeObject(forKey: Self.queue)
            return
        }
        let afterUser = b
        Engine.postDue(&b, today: today)
        let afterDue = b
        budget = b
        previous = before; previousHistory = nil; finished = nil
        recalc()
        UserDefaults.standard.set(seen, forKey: Self.last)
        UserDefaults.standard.removeObject(forKey: Self.queue)
        var jobs = [HistoryJob(action: "shortcut", source: .shortcut, label: "Lançado pelo atalho", before: before, after: afterUser)]
        if afterDue != afterUser {
            jobs.append(HistoryJob(action: "scheduled_post", source: .scheduled, label: "Lançamento agendado lançado", before: afterUser, after: afterDue))
        }
        enqueuePersist(history: jobs)
        toast = Toast(text: "Lançado pelo atalho", canUndo: true)
    }

    private func waitingNotices() -> [Notice] {
        UserDefaults.standard.data(forKey: Self.queue).flatMap { try? JSONDecoder().decode([Notice].self, from: $0) } ?? []
    }

    private func parseNotice(_ n: Notice, in b: Budget, seen: [String: Double]) -> ParsedNotice {
        let read: BankNotice?
        if let v = Importer.money(n.value), v > 0 {
            read = BankNotice(kind: .expense, v: v, place: n.place, card: n.account.flatMap { b.accounts[$0]?.isCard } ?? !Importer.plain(n.from).contains("debito"))
        } else { read = Importer.readNotice(n.text) }
        guard let read else { return .skip("Não reconheci uma compra nesse texto. Nada foi lançado.") }
        guard var t = Importer.entry(b, read, text: n.text, from: n.from, today: n.date) else { return .skip("Cadastre a conta ou o cartão no app antes.") }
        if let a = n.account, b.accounts[a] != nil { t.acc = a; if !b.isCard(a) { t.n = 1 } }
        if t.kind == .expense, let p = n.pot, b.cats[p] != nil { t.cat = p }
        // A Carteira e o app do banco podem avisar a mesma compra, um logo depois do outro.
        let key = "\(t.kind.rawValue) \(t.v)"
        if n.manual != true, let before = seen[key], abs(n.at - before) < 120 { return .skip("Essa compra já foi lançada.") }
        return .ok(t, key: key)
    }

    private func markSeen(_ seen: [String: Double], key: String, at: Double) -> [String: Double] {
        seen.filter { abs(at - $0.value) < 120 }.merging([key: at]) { $1 }
    }

    private func record(_ n: Notice) async -> String {
        let seen = UserDefaults.standard.dictionary(forKey: Self.last) as? [String: Double] ?? [:]
        let t: Tx, key: String
        switch parseNotice(n, in: budget, seen: seen) {
        case .ok(let parsed, let k): t = parsed; key = k
        case .skip(let message):
            await flushPersistence()
            return message
        }
        do { try change("Lançado pelo atalho", action: "shortcut", source: .shortcut) { b in try b.validate(t, today: today); b.put(t) } }
        catch {
            await flushPersistence()
            return (error as? Invalid)?.message ?? "Não consegui lançar."
        }
        await flushPersistence()
        if saveError != nil { return "Lançado, mas não consegui salvar. Abra o app." }
        UserDefaults.standard.set(markSeen(seen, key: key, at: n.at), forKey: Self.last)
        return "Lançado \(reais(t.v))" + (t.desc.isEmpty ? "" : " em \(t.desc)") + ", \(accountName(t.acc))."
    }

    /// Respostas dos atalhos de saldo, sempre do mês atual.
    func spokenFree() -> String {
        refreshDay()
        if unreadable { load() }
        if unreadable || budget.isEmpty { return "Abra o Alexmoney primeiro." }
        if envelopesMode {
            let s = envelopeSummary(now)
            if s.total == 0 { return "Você gastou \(reais(s.spentTotal)) neste mês." }
            return s.left < 0 ? "Passou \(reais(-s.left)) do valor do mês." : "Ainda pode gastar \(reais(s.left))."
        }
        let v = Engine.free(calc, now)
        return v < 0 ? "Faltam \(reais(-v))." : "Para distribuir: \(reais(v))."
    }
    func spokenBalance(_ id: String) -> String {
        refreshDay()
        if unreadable { load() }
        if unreadable || budget.isEmpty { return "Abra o Alexmoney primeiro." }
        guard let p = budget.cats[id] else { return "Não achei esse \(potWord)." }
        if envelopesMode {
            let s = envelopeSummary(now)
            guard let limit = s.values[id], limit > 0 else {
                let spent = s.spent[id] ?? 0
                return spent > 0 ? "\(p.name) não tem limite neste mês; você já gastou \(reais(spent))." : "\(p.name) não tem envelope neste mês."
            }
            let rem = s.remaining(id)
            return rem < 0 ? "\(p.name) passou \(reais(-rem)) do limite." : "\(p.name): ainda pode gastar \(reais(rem))."
        }
        return "\(p.name): \(reais(available(now, id)))."
    }

    // ---------- sincronização ----------
    var syncFolder: URL { .applicationSupportDirectory }
    func syncSnapshot() async -> (budget: Budget, history: [HistoryEvent])? {
        await flushPersistence()
        return unreadable || isDemo || guide != nil || historyUnreadable ? nil : (budget, history)
    }
    func syncApply(_ plan: SyncPlan) async -> Bool {
        if await syncSnapshot() == nil { return false }
        let before = budget
        var b = budget
        do { try SyncMerge.apply(plan, to: &b) } catch { return false }
        let merged = b
        Engine.postDue(&b, today: today)
        if b == before { return true }
        budget = b; recalc()
        var jobs = [HistoryJob(action: "sync", source: .system, label: "Sincronizado", before: before, after: merged)]
        if b != merged {
            jobs.append(HistoryJob(action: "scheduled_post", source: .scheduled, label: "Lançamento agendado lançado", before: merged, after: b))
        }
        enqueuePersist(history: jobs)
        await flushPersistence()
        if saveError != nil { budget = before; recalc(); return false }
        previous = nil; previousHistory = nil; finished = nil; toast = nil      // desfazer depois apagaria na nuvem o que veio de lá
        return true
    }

    // ---------- disco e histórico ----------
    private static let file = URL.applicationSupportDirectory.appending(path: "alexmoney.json")
    private static let old = URL.applicationSupportDirectory.appending(path: "alexmoney-anterior.json")
    private static let historyFile = URL.applicationSupportDirectory.appending(path: "alexmoney-historico.jsonl")
    private static let oldHistory = URL.applicationSupportDirectory.appending(path: "alexmoney-historico-anterior.jsonl")
    private static let saveErrorMessage = "Não consegui salvar. Suas últimas mudanças ainda estão só nesta tela."

    private func load() {
        lastLoadAt = .now
        isDemo = false; previous = nil; previousHistory = nil; unreadable = false; historyUnreadable = false
        budget = Budget(); history = []
        if FileManager.default.fileExists(atPath: Self.file.path) {
            do { budget = try Backup.load(Data(contentsOf: Self.file)) } catch { unreadable = true }
        }
        if FileManager.default.fileExists(atPath: Self.historyFile.path) {
            do {
                let parsed = try History.decodeJSONL(Data(contentsOf: Self.historyFile))
                try History.verify(parsed)
                history = parsed
            } catch {
                historyUnreadable = true
            }
        }
        persistence.enqueueReplaceHistory(history, unreadable: historyUnreadable, writeToDisk: false)
        hasDraft = FileManager.default.fileExists(atPath: Self.draft.path)
        hasPrevious = FileManager.default.fileExists(atPath: Self.old.path)
        postDueIfNeeded()
        previous = nil
    }

    private func enqueuePersist(history jobs: [HistoryJob] = []) {
        if isDemo || unreadable { return }
        persistence.enqueue(budget: budget, today: today, history: historyUnreadable ? [] : jobs)
    }

    func flushPersistence() async {
        await persistence.flush()
    }

    private func saveHistory() throws {
        try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        if history.isEmpty {
            if FileManager.default.fileExists(atPath: Self.historyFile.path) {
                try FileManager.default.removeItem(at: Self.historyFile)
            }
        } else {
            try History.encodeJSONL(history).write(to: Self.historyFile, options: [.atomic, .completeFileProtectionUnlessOpen])
        }
    }

    private func saveOldHistory() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        if historyUnreadable, fm.fileExists(atPath: Self.historyFile.path) {
            try Data(contentsOf: Self.historyFile).write(to: Self.oldHistory, options: [.atomic, .completeFileProtectionUnlessOpen])
        } else if !history.isEmpty {
            try History.encodeJSONL(history).write(to: Self.oldHistory, options: [.atomic, .completeFileProtectionUnlessOpen])
        } else if fm.fileExists(atPath: Self.oldHistory.path) {
            try fm.removeItem(at: Self.oldHistory)
        }
    }

    func retry() { if unreadable { load() } else { enqueuePersist() } }
    func backup() throws -> Data { try Backup.encode(budget, today: today) }
    var exportFilename: String { "alexmoney-\(Dates.exportStamp())" }

    /// A cópia que a pessoa leva: orçamento, ajustes do iPhone e histórico de ações (sem o orçamento anterior guardado).
    func exportCopy() async throws -> Data {
        await flushPersistence()
        let saved = UserDefaults.standard
        let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return try Backup.encode(
            budget,
            today: today,
            phone: Phone(
                theme: saved.string(forKey: Theme.key),
                turned: saved.string(forKey: "virada"),
                hideDebts: hideDebts,
                dueNotices: saved.bool(forKey: DueNotices.key),
                envelopesMode: envelopesMode
            ),
            history: history,
            exportedAt: Dates.isoTimestamp(),
            appVersion: appVersion,
            source: "ios",
            pretty: true
        )
    }
    func unreadableFile() -> Data? { try? Data(contentsOf: Self.file) }

    /// Restaurar troca o orçamento inteiro e o histórico pela cópia. Os de agora ficam guardados em outro arquivo, como em "Apagar tudo".
    /// O orçamento antigo que cópias v1 trazem não é importado.
    /// Também é a saída quando o arquivo está ilegível.
    func restore(_ copy: Backup) async throws {
        await flushPersistence()
        let fm = FileManager.default
        let broken = unreadable
        if broken {                                   // o arquivo que não abriu fica guardado, com outro nome
            let stamp = Int(Date.now.timeIntervalSince1970)
            try fm.moveItem(at: Self.file, to: .applicationSupportDirectory.appending(path: "alexmoney-ilegivel-\(stamp).json"))
            if historyUnreadable, fm.fileExists(atPath: Self.historyFile.path) {
                try? fm.moveItem(at: Self.historyFile, to: .applicationSupportDirectory.appending(path: "alexmoney-historico-ilegivel-\(stamp).jsonl"))
            }
        } else if !budget.isEmpty {                   // sem conseguir guardar o atual, nada é trocado
            try backup().write(to: Self.old, options: [.atomic, .completeFileProtectionUnlessOpen])
            try saveOldHistory()
            hasPrevious = true
        }
        unreadable = false; historyUnreadable = false
        if let theme = copy.phone.theme { UserDefaults.standard.set(theme, forKey: Theme.key) }
        if let turned = copy.phone.turned { UserDefaults.standard.set(turned, forKey: "virada") }
        if let hide = copy.phone.hideDebts { hideDebts = hide }
        if let due = copy.phone.dueNotices { UserDefaults.standard.set(due, forKey: DueNotices.key) }
        guide = nil; guidePlan = nil; logFilter = .all; openAccount = nil
        let oldHistory = history
        let oldMode = mode
        history = copy.history
        try saveHistory()
        persistence.enqueueReplaceHistory(history, unreadable: false, writeToDisk: false)
        let restored = copy.budget()
        var afterDue = restored
        Engine.postDue(&afterDue, today: today)
        previous = broken ? nil : budget; previousHistory = broken ? nil : oldHistory; previousMode = broken ? nil : oldMode; finished = nil
        budget = afterDue
        let targetMode: AppMode
        if let env = copy.phone.envelopesMode {
            targetMode = env ? .envelopes : .pots
        } else if restored.envelopes.isEmpty {
            targetMode = .pots
        } else {
            targetMode = mode
        }
        if targetMode != mode {
            mode = targetMode       // didSet já chama recalc() com o budget novo
        } else {
            recalc()
        }
        let jobs = afterDue != restored ? [HistoryJob(action: "scheduled_post", source: .scheduled, label: "Lançamento agendado lançado", before: restored, after: afterDue)] : []
        enqueuePersist(history: jobs)
        await flushPersistence()
        toast = Toast(text: "Cópia restaurada", canUndo: !broken)
        sync.forget()
    }

    /// Uma cópia ou um arquivo para importar, vindo do botão Compartilhar.
    func receive(_ data: Data) {
        if isDemo { leaveDemo() }
        do { arrival = Arrival(text: "", copy: try Backup(data)) }
        catch BackupError.newer {
            toast = Toast(text: "Esta cópia é de uma versão mais nova do app", failed: true)
        } catch BackupError.tooLarge {
            toast = Toast(text: "Este arquivo é grande demais para ser uma cópia do Alexmoney", failed: true)
        } catch BackupError.corrupted(let detail) {
            toast = Toast(text: "Cópia inválida: \(detail)", failed: true)
        } catch {
            if unreadable { toast = Toast(text: "Antes, restaure uma cópia para recuperar seus dados", failed: true) }
            else { arrival = Arrival(text: Importer.decode(data)) }
        }
    }

    /// Tira os dados do app e abre o guia. O orçamento e o histórico ficam em outro arquivo, para recuperar depois.
    func reset() async {
        if isDemo { return }
        await flushPersistence()
        do {
            try backup().write(to: Self.old, options: [.atomic, .completeFileProtectionUnlessOpen])
            try saveOldHistory()
            hasPrevious = true
            for f in [Self.file, Self.draft, Self.historyFile] where FileManager.default.fileExists(atPath: f.path) {
                try FileManager.default.removeItem(at: f)
            }
        } catch { toast = Toast(text: "Não consegui apagar. Tente de novo.", failed: true); return }
        previous = budget; previousHistory = history; history = []; historyUnreadable = false
        persistence.enqueueReplaceHistory([], unreadable: false, writeToDisk: false)
        finished = nil; budget = Budget(); saveError = nil
        logFilter = .all; showingSettings = false; section = .home; month = now
        recalc()
        openGuide()
        sync.forget()
        toast = Toast(text: "Tudo apagado", canUndo: true)
    }

    /// Volta ao orçamento de antes do "Apagar tudo". O atual, se houver, toma o lugar dele no arquivo guardado.
    func recover() async {
        await flushPersistence()
        do {
            let b = try Backup.load(Data(contentsOf: Self.old))
            let oldHist: [HistoryEvent]
            if FileManager.default.fileExists(atPath: Self.oldHistory.path),
               let parsed = try? History.decodeJSONL(Data(contentsOf: Self.oldHistory)),
               (try? History.verify(parsed)) != nil {
                oldHist = parsed
            } else {
                oldHist = []
            }
            let current: Data? = try budget.isEmpty ? nil : backup()
            let currentHist: Data? = (!budget.isEmpty && !history.isEmpty) ? try? History.encodeJSONL(history) : nil
            guide = nil; guidePlan = nil; showingSettings = false; section = .home; month = now; logFilter = .all
            history = oldHist; historyUnreadable = false
            sync.forget()
            try saveHistory()
            persistence.enqueueReplaceHistory(oldHist, unreadable: false, writeToDisk: false)
            var afterDue = b
            Engine.postDue(&afterDue, today: today)
            budget = afterDue
            recalc()
            let jobs = afterDue != b ? [HistoryJob(action: "scheduled_post", source: .scheduled, label: "Lançamento agendado lançado", before: b, after: afterDue)] : []
            enqueuePersist(history: jobs)
            await flushPersistence()
            previous = nil; previousHistory = nil; toast = Toast(text: "Orçamento recuperado")      // a volta é por Configurações
            if saveError != nil { return }
            if let current {
                try current.write(to: Self.old, options: [.atomic, .completeFileProtectionUnlessOpen])
                if let currentHist {
                    try currentHist.write(to: Self.oldHistory, options: [.atomic, .completeFileProtectionUnlessOpen])
                } else if FileManager.default.fileExists(atPath: Self.oldHistory.path) {
                    try FileManager.default.removeItem(at: Self.oldHistory)
                }
            } else { discardPrevious() }
        } catch { toast = Toast(text: "Não consegui recuperar. Tente de novo.", failed: true) }
    }
    func discardPrevious() {
        try? FileManager.default.removeItem(at: Self.old)
        try? FileManager.default.removeItem(at: Self.oldHistory)
        hasPrevious = FileManager.default.fileExists(atPath: Self.old.path)
    }

    // ---------- guia do começo ----------
    private var suggested: [String: Int]?             // última divisão sugerida, para não apagar os ajustes da pessoa
    private static let draft = URL.applicationSupportDirectory.appending(path: "alexmoney-guia.json")
    var guideBase: Budget { isDemo || budget.isEmpty ? Seed.starter() : budget }

    func openGuide() {
        var g = (try? Data(contentsOf: Self.draft)).flatMap { try? JSONDecoder().decode(Guide.self, from: $0) } ?? Guide(today: today)
        g.resume(today: today)
        if envelopesMode && g.step == .give { g.step = .pots }
        guide = g
        go(to: g.step)
    }
    func guideNext() { if let g = guide, let s = Guide.Step(rawValue: g.step.rawValue + 1) { go(to: s) } }
    func guideBack() {
        guard let g = guide else { return }
        if let s = Guide.Step(rawValue: g.step.rawValue - 1) { go(to: s) } else { saveDraft(g); guide = nil }
    }
    private func go(to step: Guide.Step) {
        guard var g = guide else { return }
        g.step = step
        if step == .give {
            let p = g.preview(on: guideBase, today: today)
            guidePlan = p
            let fresh = p.rows.reduce(into: [String: Int]()) { $0[$1.id] = $1.plan }
            let same = suggested.map { $0 == fresh } ?? (!g.give.isEmpty && Set(g.give.keys) == Set(fresh.keys))
            if !same || g.give.isEmpty { g.give = fresh }     // só refaz se as respostas mudaram
            suggested = fresh
        }
        guide = g
        saveDraft(g)
    }
    func finishGuide() {
        guard let g = guide, !isDemo else { return }
        let base = guideBase
        let useEnvelopes = envelopesMode
        change("Orçamento montado", action: "guide", source: .guide) { $0 = g.finish(on: base, today: today, envelopes: useEnvelopes) }
        finished = g; guide = nil; guidePlan = nil; month = now; section = .home
        Task { [weak self] in
            guard let self else { return }
            await self.flushPersistence()
            if self.saveError != nil {
                self.saveDraft(g)          // sem gravar o orçamento, as respostas continuam guardadas
                return
            }
            if self.guide == nil {
                self.hasDraft = false
                try? FileManager.default.removeItem(at: Self.draft)
            }
        }
    }
    /// O app saiu da tela: o que foi digitado na etapa atual não se perde, e gravações pendentes terminam no disco.
    func pause() {
        if let g = guide { saveDraft(g) }
        flushInBackground()
    }
    private func flushInBackground() {
        #if canImport(UIKit)
        let token = BackgroundTaskToken(name: "AlexmoneySaveFlush")
        Task {
            await persistence.flush()
            token.end()
        }
        #else
        Task { await persistence.flush() }
        #endif
    }
    /// O rascunho fica em outro arquivo: o orçamento só muda ao concluir.
    private func saveDraft(_ g: Guide) {
        if isDemo { return }
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(g).write(to: Self.draft, options: [.atomic, .completeFileProtectionUnlessOpen])
            hasDraft = true
        } catch { hasDraft = false }
    }
    #if DEBUG
    func photoGuide(_ step: Guide.Step) { guide = .sample(today: today, step: step); go(to: step) }
    #endif

    func begin() { change(action: "begin", source: .manual, label: "Orçamento iniciado") { $0 = Seed.starter() } }
    func startDemo() {
        guide = nil; showingSettings = false; isDemo = true; previous = nil
        budget = Seed.demo(today: today)
        for id in ["mer", "res", "via"] { budget.cats[id]?.pinned = true }
        month = now; section = .home
        if envelopesMode {
            var vals = Engine.envelopeSuggestion(budget, now)
            if vals["via"] == nil { vals["via"] = 40_000 }
            let total = max(500_000, vals.values.reduce(0, +) + 50_000)
            budget.setEnvelopes(now, total: total, values: vals)
        }
        change { _ in }
    }
    func leaveDemo() { guide = nil; showingSettings = false; toast = nil; month = now; section = .home; load() }
}

#if canImport(UIKit)
@MainActor
private final class BackgroundTaskToken {
    private var id: UIBackgroundTaskIdentifier = .invalid

    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            Task { @MainActor in self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        let current = id
        id = .invalid
        UIApplication.shared.endBackgroundTask(current)
    }
}
#endif
