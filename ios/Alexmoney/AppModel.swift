import AlexmoneyCore
import Foundation
import Observation

/// Estado do app: o orçamento, o que é calculado a partir dele e a gravação em disco.
@MainActor @Observable
final class AppModel {
    /// Um só para as telas e para os Atalhos, que rodam no mesmo app.
    static let shared = AppModel()
    struct Toast: Equatable { var id = UUID(); var text: String; var canUndo = false; var failed = false }
    /// `add` é o botão de registrar na barra: abre a janela e nunca fica escolhido.
    enum Section: Hashable { case home, month, log, accounts, add }

    static let hideDebtsKey = "ocultar-dividas"
    /// Oculta Patrimônio, Empréstimos, Faturas parceladas e parcelas futuras em todas as telas, lembrando a escolha.
    var hideDebts: Bool { didSet { UserDefaults.standard.set(hideDebts, forKey: Self.hideDebtsKey) } }
    private(set) var budget = Budget()
    private(set) var calc = Calc()
    private(set) var cards: [CardStatus] = []          // todos, inclusive encerrados
    private(set) var refinancings: [Refinancing] = []
    private(set) var coming: [String: Int] = [:]
    private(set) var isDemo = false
    private(set) var today = Dates.from(.now)
    /// O arquivo existe mas não pôde ser lido: nada é gravado por cima dele.
    private(set) var unreadable = false
    private(set) var saveError: String?
    /// Há um orçamento guardado antes de "Apagar tudo".
    private(set) var hasPrevious = false
    var toast: Toast?
    /// Arquivo que chegou de fora e espera a vez de abrir.
    struct Arrival: Identifiable { let id = UUID(); var text: String; var copy: Backup? }
    var arrival: Arrival?
    var section = Section.home
    var planFilter = MonthView.Filter.all
    /// A folha de distribuir está aberta.
    var planEditing = false
    var showingSettings = false
    var logFilter = LogFilter.all
    /// Conta ou cartão aberto em Contas: um gasto novo já começa nele.
    var openAccount: String?
    var month: String { didSet { if month != oldValue { recalc() } } }
    private var previous: Budget?
    /// Respostas do guia do começo, enquanto ele está aberto.
    var guide: Guide?
    private(set) var guidePlan: Guide.Preview?
    private(set) var hasDraft = false
    private var finished: Guide?                      // para o "Desfazer" devolver o rascunho

    enum LogFilter: Hashable { case all, noPot, account(String) }

    init() {
        // Lê antes da primeira renderização para não mostrar valores por um instante ao abrir o app.
        hideDebts = UserDefaults.standard.bool(forKey: Self.hideDebtsKey)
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
    /// Patrimônio = contas − faturas atuais − empréstimos.
    var wealth: Wealth { Engine.wealth(budget, cards: activeCards) }

    func envelope(_ key: String) -> Envelope { calc.envelope(month, key) }
    func card(_ id: String) -> CardStatus? { cards.first { $0.id == id } }
    func need(_ p: Pot) -> Need { Engine.targetNeed(p, calc, month, current: now, coming: coming[p.id] ?? 0) }
    var goalTotal: Int { Engine.goalTotal(budget, calc, now) }
    var usualIncome: Int { Engine.usualIncome(budget, calc, now) }
    func accountName(_ id: String?) -> String { id.flatMap { budget.accounts[$0]?.label } ?? "Conta removida" }
    /// Fora de Contas, o cartão se identifica quando há também uma conta do mesmo banco.
    func accountTag(_ id: String?) -> String {
        let name = accountName(id)
        return budget.isCard(id) && budget.accountList.contains { !$0.isCard && BankPicker.same($0.label, name) } ? "Cartão \(name)" : name
    }
    func potName(_ id: String?) -> String {
        guard let id, id != noCategory else { return "Sem pote" }
        if let c = cardId(id) { return "Fatura \(accountName(c))" }
        return budget.cats[id]?.name ?? "Pote removido"
    }

    // ---------- mudanças ----------
    /// Põe ou tira um pote do Início.
    func essential(_ id: String, _ on: Bool) { change(on ? "Marcado como essencial" : "Deixou de ser essencial") { $0.cats[id]?.essential = on } }
    func pin(_ id: String, _ on: Bool) { change(on ? "Fixado no Início" : "Tirado do Início") { $0.cats[id]?.pinned = on } }

    /// Aplica uma mudança, grava e guarda o estado anterior para "Desfazer".
    func change(_ message: String? = nil, _ edit: (inout Budget) throws -> Void) rethrows {
        var b = budget
        try edit(&b)
        Engine.postDue(&b, today: today)
        previous = budget; finished = nil
        budget = b
        recalc(); save()
        toast = message.map { Toast(text: $0, canUndo: true) }
    }

    func undo() {
        guard let p = previous else { return }
        budget = p; previous = nil; toast = nil
        recalc(); save()
        if let g = finished { saveDraft(g); finished = nil }
        else if guide != nil && !p.isEmpty { guide = nil; guidePlan = nil; hasDraft = false; try? FileManager.default.removeItem(at: Self.draft); discardPrevious() }   // desfez o "Apagar tudo"
    }

    /// O dia virou com o app aberto: as datas andam e os agendados entram.
    func refreshDay() {
        let d = Dates.from(.now)
        if d == today { return }
        let followed = month == now
        today = d
        if followed { month = now }
        if var g = guide { g.resume(today: d); guide = g }
        if !unreadable && !budget.isEmpty { change { _ in } } else { recalc() }
    }

    private func recalc() {
        calc = Engine.compute(budget, until: max(month, Dates.add(now, 12)))
        cards = budget.accountList.filter(\.isCard).compactMap { Engine.cardStatus(budget, calc, $0.id, today: today) }
        refinancings = Engine.refinancings(budget, cards: cards)
        coming = Engine.upcoming(budget, month, today: today)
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
    }
    private static let queue = "atalhos", last = "atalho-ultimo"

    /// Com o iPhone bloqueado o orçamento não abre: o aviso espera e entra quando o app for aberto.
    func logNotice(_ n: Notice) -> String {
        refreshDay()
        if unreadable { load() }
        if unreadable || isDemo || guide != nil {
            var waiting = waitingNotices()
            waiting.append(n)
            UserDefaults.standard.set(try? JSONEncoder().encode(waiting), forKey: Self.queue)
            return "Guardado. Entra quando você abrir o app."
        }
        if budget.isEmpty { return "Monte seu orçamento no app antes de usar o atalho." }
        return record(n)
    }

    func drainNotices() {
        if unreadable || isDemo || guide != nil || budget.isEmpty { return }
        let waiting = waitingNotices()
        UserDefaults.standard.removeObject(forKey: Self.queue)
        for n in waiting { _ = record(n) }
    }

    private func waitingNotices() -> [Notice] {
        UserDefaults.standard.data(forKey: Self.queue).flatMap { try? JSONDecoder().decode([Notice].self, from: $0) } ?? []
    }

    private func record(_ n: Notice) -> String {
        let read: BankNotice?
        if let v = Importer.money(n.value), v > 0 {
            read = BankNotice(kind: .expense, v: v, place: n.place, card: !Importer.plain(n.from).contains("debito"))
        } else { read = Importer.readNotice(n.text) }
        guard let read else { return "Não reconheci uma compra nesse texto. Nada foi lançado." }
        guard let t = Importer.entry(budget, read, text: n.text, from: n.from, today: n.date) else { return "Cadastre a conta ou o cartão no app antes." }
        // A Carteira e o app do banco podem avisar a mesma compra, um logo depois do outro.
        let key = "\(t.kind.rawValue) \(t.v)", seen = UserDefaults.standard.dictionary(forKey: Self.last) as? [String: Double] ?? [:]
        if let before = seen[key], abs(n.at - before) < 120 { return "Essa compra já foi lançada." }
        do { try change("Lançado pelo atalho") { b in try b.validate(t, today: today); b.put(t) } }
        catch { return (error as? Invalid)?.message ?? "Não consegui lançar." }
        UserDefaults.standard.set(seen.filter { abs(n.at - $0.value) < 120 }.merging([key: n.at]) { $1 }, forKey: Self.last)
        if saveError != nil { return "Lançado, mas não consegui salvar. Abra o app." }
        return "Lançado \(reais(t.v))" + (t.desc.isEmpty ? "" : " em \(t.desc)") + ", \(accountName(t.acc))."
    }

    // ---------- disco ----------
    private static let file = URL.applicationSupportDirectory.appending(path: "alexmoney.json")
    private static let old = URL.applicationSupportDirectory.appending(path: "alexmoney-anterior.json")

    private func load() {
        isDemo = false; previous = nil; unreadable = false; budget = Budget()
        if FileManager.default.fileExists(atPath: Self.file.path) {
            do { budget = try Backup.load(Data(contentsOf: Self.file)) } catch { unreadable = true }
        }
        hasDraft = FileManager.default.fileExists(atPath: Self.draft.path)
        hasPrevious = FileManager.default.fileExists(atPath: Self.old.path)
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
    /// A cópia que a pessoa leva: o orçamento e o que o iPhone guarda fora dele.
    func exportCopy() throws -> Data {
        let kept = FileManager.default.fileExists(atPath: Self.old.path) ? String(decoding: try Data(contentsOf: Self.old), as: UTF8.self) : nil
        let saved = UserDefaults.standard
        return try Backup.encode(budget, today: today, phone: Phone(theme: saved.string(forKey: Theme.key), turned: saved.string(forKey: "virada"), previous: kept))
    }
    func unreadableFile() -> Data? { try? Data(contentsOf: Self.file) }

    /// Restaurar troca o orçamento inteiro pela cópia. O de agora fica guardado em outro arquivo, como em "Apagar tudo".
    /// O orçamento guardado que a cópia leva só entra se esse lugar estiver livre.
    /// Também é a saída quando o arquivo está ilegível.
    func restore(_ copy: Backup) throws {
        let broken = unreadable
        if broken {                                   // o arquivo que não abriu fica guardado, com outro nome
            let stamp = Int(Date.now.timeIntervalSince1970)
            try FileManager.default.moveItem(at: Self.file, to: .applicationSupportDirectory.appending(path: "alexmoney-ilegivel-\(stamp).json"))
        } else if !budget.isEmpty {                   // sem conseguir guardar o atual, nada é trocado
            try backup().write(to: Self.old, options: [.atomic, .completeFileProtectionUnlessOpen])
            hasPrevious = true
        }
        unreadable = false
        if !hasPrevious, let kept = copy.phone.previous.map({ Data($0.utf8) }), (try? Backup(kept)) != nil,
           (try? kept.write(to: Self.old, options: [.atomic, .completeFileProtectionUnlessOpen])) != nil {
            hasPrevious = true
        }
        if let theme = copy.phone.theme { UserDefaults.standard.set(theme, forKey: Theme.key) }
        if let turned = copy.phone.turned { UserDefaults.standard.set(turned, forKey: "virada") }
        guide = nil; guidePlan = nil; logFilter = .all; openAccount = nil
        change("Cópia restaurada") { $0 = copy.budget() }
        if broken { previous = nil; toast = Toast(text: "Cópia restaurada") }   // não há orçamento anterior para voltar
    }

    /// Uma cópia ou um arquivo para importar, vindo do botão Compartilhar.
    func receive(_ data: Data) {
        if isDemo { leaveDemo() }
        do { arrival = Arrival(text: "", copy: try Backup(data)) } catch BackupError.newer {
            toast = Toast(text: "Esta cópia é de uma versão mais nova do app", failed: true)
        } catch {
            if unreadable { toast = Toast(text: "Antes, restaure uma cópia para recuperar seus dados", failed: true) }
            else { arrival = Arrival(text: Importer.decode(data)) }
        }
    }

    /// Tira os dados do app e abre o guia. O orçamento fica em outro arquivo, para a pessoa poder recuperar depois.
    func reset() {
        if isDemo { return }
        do {
            try backup().write(to: Self.old, options: [.atomic, .completeFileProtectionUnlessOpen])
            hasPrevious = true
            for f in [Self.file, Self.draft] where FileManager.default.fileExists(atPath: f.path) { try FileManager.default.removeItem(at: f) }
        } catch { toast = Toast(text: "Não consegui apagar. Tente de novo.", failed: true); return }
        previous = budget; finished = nil; budget = Budget(); saveError = nil
        logFilter = .all; showingSettings = false; section = .home; month = now
        recalc()
        openGuide()
        toast = Toast(text: "Tudo apagado", canUndo: true)
    }

    /// Volta ao orçamento de antes do "Apagar tudo". O atual, se houver, toma o lugar dele no arquivo guardado.
    func recover() {
        do {
            let b = try Backup.load(Data(contentsOf: Self.old))
            let current: Data? = try budget.isEmpty ? nil : backup()
            guide = nil; guidePlan = nil; showingSettings = false; section = .home; month = now; logFilter = .all
            change { $0 = b }
            previous = nil; toast = Toast(text: "Orçamento recuperado")      // a volta é por Configurações
            if saveError != nil { return }
            if let current { try current.write(to: Self.old, options: [.atomic, .completeFileProtectionUnlessOpen]) } else { discardPrevious() }
        } catch { toast = Toast(text: "Não consegui recuperar. Tente de novo.", failed: true) }
    }
    func discardPrevious() {
        try? FileManager.default.removeItem(at: Self.old)
        hasPrevious = FileManager.default.fileExists(atPath: Self.old.path)
    }

    // ---------- guia do começo ----------
    private var suggested: [String: Int]?             // última divisão sugerida, para não apagar os ajustes da pessoa
    private static let draft = URL.applicationSupportDirectory.appending(path: "alexmoney-guia.json")
    var guideBase: Budget { isDemo || budget.isEmpty ? Seed.starter() : budget }

    func openGuide() {
        var g = (try? Data(contentsOf: Self.draft)).flatMap { try? JSONDecoder().decode(Guide.self, from: $0) } ?? Guide(today: today)
        g.resume(today: today)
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
        change("Orçamento montado") { $0 = g.finish(on: base, today: today) }
        finished = g; guide = nil; guidePlan = nil; month = now; section = .home
        if saveError != nil { saveDraft(g); return }          // sem gravar o orçamento, as respostas continuam guardadas
        hasDraft = false
        try? FileManager.default.removeItem(at: Self.draft)
    }
    /// O app saiu da tela: o que foi digitado na etapa atual não se perde.
    func pause() { if let g = guide { saveDraft(g) } }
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

    func begin() { change { $0 = Seed.starter() } }
    func startDemo() { guide = nil; showingSettings = false; isDemo = true; previous = nil; budget = Seed.demo(today: today); for id in ["mer", "res", "via"] { budget.cats[id]?.pinned = true }; month = now; section = .home; change { _ in } }
    func leaveDemo() { guide = nil; showingSettings = false; toast = nil; month = now; section = .home; load() }
}
