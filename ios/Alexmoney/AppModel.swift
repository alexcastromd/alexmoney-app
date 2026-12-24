import AlexmoneyCore
import Foundation
import Observation

/// Estado do app: o orçamento, o que é calculado a partir dele e a gravação em disco.
@MainActor @Observable
final class AppModel {
    struct Toast: Equatable { var id = UUID(); var text: String; var canUndo = false }
    enum Section: Hashable { case month, log, accounts, analysis }

    private(set) var budget = Budget()
    private(set) var calc = Calc()
    private(set) var cards: [CardStatus] = []          // todos, inclusive encerrados
    private(set) var coming: [String: Int] = [:]
    private(set) var summary = MonthSummary()
    private(set) var isDemo = false
    private(set) var today = Dates.from(.now)
    /// O arquivo existe mas não pôde ser lido: nada é gravado por cima dele.
    private(set) var unreadable = false
    private(set) var saveError: String?
    var toast: Toast?
    /// Distância do aviso até a borda de baixo: sobe quando o teclado de valores está aberto.
    var toastBottom = 72.0
    var section = Section.month
    var logFilter = LogFilter.all
    var month: String { didSet { if month != oldValue { recalc() } } }
    private var previous: Budget?

    enum LogFilter: Hashable { case all, noPot, account(String) }

    init() {
        month = Dates.month(Dates.from(.now))
        load()
    }

    var now: String { Dates.month(today) }
    var activeCards: [CardStatus] { cards.filter { !$0.card.archived } }
    var activeAccounts: [Account] { budget.accountList.filter { !$0.archived } }
    var cashAccounts: [Account] { activeAccounts.filter { !$0.isCard } }
    var pots: [Pot] { budget.catList.filter { !$0.hidden } }
    var free: Int { Engine.free(calc, month) }

    func envelope(_ key: String) -> Envelope { calc.envelope(month, key) }
    func card(_ id: String) -> CardStatus? { cards.first { $0.id == id } }
    func need(_ p: Pot) -> Need { Engine.targetNeed(p, calc, month, current: now, coming: coming[p.id] ?? 0) }
    /// Quanto falta em um pote ou fatura neste mês.
    func lack(_ key: String) -> Int {
        if let c = cardId(key) { return month == now ? card(c)?.bare ?? 0 : 0 }
        return budget.cats[key].map { need($0).need } ?? 0
    }
    func accountName(_ id: String?) -> String { id.flatMap { budget.accounts[$0]?.name } ?? "Conta removida" }
    func potName(_ id: String?) -> String {
        guard let id, id != noCategory else { return "Sem pote" }
        if let c = cardId(id) { return "Fatura \(accountName(c))" }
        return budget.cats[id]?.name ?? "Pote removido"
    }

    // ---------- mudanças ----------
    /// Aplica uma mudança, grava e guarda o estado anterior para "Desfazer".
    func change(_ message: String? = nil, _ edit: (inout Budget) throws -> Void) rethrows {
        var b = budget
        try edit(&b)
        Engine.postDue(&b, today: today)
        previous = budget
        budget = b
        recalc(); save()
        toast = message.map { Toast(text: $0, canUndo: true) }
    }

    func undo() {
        guard let p = previous else { return }
        budget = p; previous = nil; toast = nil
        recalc(); save()
    }

    /// O dia virou com o app aberto: as datas andam e os agendados entram.
    func refreshDay() {
        let d = Dates.from(.now)
        if d == today { return }
        let followed = month == now
        today = d
        if followed { month = now }
        if !unreadable && !budget.isEmpty { change { _ in } } else { recalc() }
    }

    private func recalc() {
        calc = Engine.compute(budget, until: max(month, Dates.add(now, 12)))
        cards = budget.accountList.filter(\.isCard).compactMap { Engine.cardStatus(budget, calc, $0.id, today: today) }
        coming = Engine.upcoming(budget, month, today: today)
        summary = Engine.summary(budget, calc, month, today: today)
    }

    // ---------- disco ----------
    private static let file = URL.applicationSupportDirectory.appending(path: "alexmoney.json")

    private func load() {
        isDemo = false; previous = nil; unreadable = false; budget = Budget()
        if FileManager.default.fileExists(atPath: Self.file.path) {
            do { budget = try Backup.load(Data(contentsOf: Self.file)) } catch { unreadable = true }
        }
        if budget.isEmpty { recalc() } else { change { _ in } }
        previous = nil
    }

    private func save() {
        if isDemo || unreadable { return }
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try backup().write(to: Self.file, options: [.atomic, .completeFileProtectionUnlessOpen])
            saveError = nil
        } catch { saveError = "Não consegui salvar. Suas últimas mudanças ainda estão só nesta tela." }
    }

    func retry() { if unreadable { load() } else { save() } }
    func backup() throws -> Data { try Backup.encode(budget, today: today) }
    func unreadableFile() -> Data? { try? Data(contentsOf: Self.file) }

    /// Restaurar uma cópia também é a saída quando o arquivo está ilegível.
    func restore(_ data: Data) throws {
        let copy = try Backup(data)
        unreadable = false
        change("Cópia restaurada") { copy.apply(to: &$0) }
    }

    func begin() { change { $0 = Seed.starter() } }
    func startDemo() { isDemo = true; previous = nil; budget = Seed.demo(today: today); month = now; section = .month; change { _ in } }
    func leaveDemo() { toast = nil; month = now; section = .month; load() }
}
