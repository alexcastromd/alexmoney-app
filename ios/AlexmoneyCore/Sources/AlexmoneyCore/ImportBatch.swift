// Importação em lote: ordena vários arquivos, detecta contas/cartões que faltam e resolve conflitos antes de gravar.
import Foundation

/// Conta ou cartão citado por um extrato, fatura ou transferência que ainda não existe no app nem nos outros arquivos.
public struct MissingAccount: Equatable, Identifiable, Sendable {
    public enum Action: Equatable, Sendable {
        case create
        case useExisting(String)
        /// Só para destino de transferência (ex.: pagamento de fatura de um cartão fora do app).
        case asExpense
    }

    public var id: String
    public var rawName: String
    public var name: String
    public var type: AccountType
    /// Conta: saldo inicial e data do primeiro lançamento.
    public var balance = 0
    public var date: String
    /// Cartão: vencimento sugerido pela fatura (se houver) e fechamento pedido à pessoa, sem inventar.
    public var close: Int?
    public var due: Int?
    /// Verdadeiro quando só apareceu como destino ("para") de uma transferência.
    public var fromTransfer = false
    public var action: Action = .create
    /// Só cria depois da confirmação da pessoa.
    public var confirmed = false
    /// Verdadeiro quando o nome escolhido colide com conta/cartão do outro tipo.
    public var collision = false

    public var validationError: String? {
        guard action == .create else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Dê um nome." }
        if collision { return "Já existe \(type == .card ? "uma conta" : "um cartão") com esse nome. Renomeie ou escolha existente." }
        if type == .card {
            guard let close, (1...31).contains(close) else { return "Informe o dia do fechamento." }
            guard let due, (1...31).contains(due) else { return "Informe o dia do vencimento." }
            if close == due { return "Fechamento e vencimento não podem ser no mesmo dia." }
        }
        return nil
    }

    public var canConfirmCreate: Bool { action == .create && validationError == nil }
}

/// Resolução manual de um item de conta/cartão quando há conflito de nome com o outro tipo.
public enum ItemResolution: Equatable, Sendable {
    case rename(String)
    case useExisting(String)
}

/// Chave estável de um lançamento dentro de um lote.
public struct BatchRowKey: Hashable, Sendable {
    public var fileIndex: Int
    public var rowId: Int
    public init(fileIndex: Int, rowId: Int) { self.fileIndex = fileIndex; self.rowId = rowId }
}

/// Edições feitas pela pessoa em uma linha da tela de conferência.
public struct BatchRowEdit: Equatable, Sendable {
    public var on: Bool?
    public var catSet = false
    public var cat: String?
    public var clearPayback = false
    public var pj: Bool?
    public var paymentChoice: Importer.PaymentChoice?
    public init() {}
}

/// Escolha da pessoa quando um pote ou cartão da distribuição não existe ou serve para mais de um.
public enum DistributionResolution: Equatable, Sendable {
    /// Escolheu um destino específico (`pot.id` ou `cardKey(card.id)`).
    case target(String)
    /// Pulou esta linha.
    case skip
}

/// Escolha da pessoa quando há linhas repetidas para o mesmo pote/cartão e mês.
public enum DistributionDuplicateChoice: Equatable, Sendable {
    /// Usar o valor da linha com este `id`.
    case keep(String)
    /// Não alterar este pote/cartão neste mês.
    case skip
}

/// Estado editável de uma importação (um ou vários arquivos).
public struct ImportBatchState: Equatable, Sendable {
    public var files: [ImportFile] = []
    /// Conta escolhida na tela (usada para arquivos sem cabeçalho e agendados sem conta).
    public var usualAccount = ""
    /// Troca de sinal manual (OFX/CSV/JSON sem "tipo").
    public var flipOverride: Bool?
    /// Itens desmarcados pela pessoa (chave = id estável do BatchItem).
    public var disabledItems: Set<String> = []
    /// Renomeação ou mapeamento de conta/cartão com conflito de nome.
    public var itemResolutions: [String: ItemResolution] = [:]
    /// Contas/cartões que faltam, com as edições e confirmações da pessoa.
    public var missing: [String: MissingAccount] = [:]
    /// Edições por lançamento (desmarcar, trocar pote, escolher cartão em pagamento ambíguo, etc.).
    public var rowEdits: [BatchRowKey: BatchRowEdit] = [:]
    /// Linhas de distribuição desmarcadas pela pessoa (chave = id estável da DistributionRowPlan).
    public var disabledDistributions: Set<String> = []
    /// Resolução manual de nome inexistente ou ambíguo na distribuição.
    public var distributionResolutions: [String: DistributionResolution] = [:]
    /// Escolha da pessoa para linhas repetidas do mesmo pote/cartão e mês (chave = "\(month)|\(targetKey)").
    public var distributionDuplicates: [String: DistributionDuplicateChoice] = [:]

    public init(files: [ImportFile] = [], usualAccount: String = "") {
        self.files = files
        self.usualAccount = usualAccount
    }
}

/// Item (pote, conta, cartão, agendado ou empréstimo) dentro do plano de importação.
public struct BatchItem: Equatable, Identifiable, Sendable {
    public var id: String
    public var fileIndex: Int
    public var item: ImportItem
    public var originalName: String
    public var known: Bool
    public var collision: Bool
    public var problem: String?
    public var warning: String? = nil
    public var on: Bool
}

/// Erro estrutural de um arquivo inteiro (ex.: JSON truncado ou mistura de fatura e extrato).
public struct FileError: Equatable, Identifiable, Sendable {
    public var id: Int
    public var fileName: String?
    public var message: String
    public init(id: Int, fileName: String?, message: String) { self.id = id; self.fileName = fileName; self.message = message }
}

/// Resultado planejado de um arquivo de lançamentos (extrato ou fatura).
public struct BatchFilePlan: Identifiable, Sendable {
    public var id: Int { fileIndex }
    public var fileIndex: Int
    public var fileName: String?
    public var source: ImportFile.Source?
    public var accountName: String?
    public var invoiceMonth: String?
    public var gap: Int?
    public var flip: Bool
    public var resolvedAccountId: String?
    public var missingAccountId: String?
    /// Arquivo sem cabeçalho de conta (CSV/OFX) com mais de uma conta no app: precisa perguntar qual conta usar.
    public var needsAccountChoice: Bool
    public var rows: [ImportRow]
}

/// Uma linha planejada de distribuição em um mês.
public struct DistributionRowPlan: Equatable, Identifiable, Sendable {
    public enum Status: Equatable, Sendable {
        case ready
        case notFound
        case ambiguous([String])
        case duplicate(groupKey: String)
    }

    public var id: String
    public var fileIndex: Int
    public var month: String
    public var kind: DistributionRow.TargetKind
    public var rawName: String
    public var value: Int
    /// Chave no `Budget.assigned` (`pot.id` ou `cardKey(card.id)`), quando resolvida.
    public var targetKey: String?
    /// Nome legível do pote ou "Fatura <Cartão>".
    public var targetName: String?
    /// Valor distribuído antes desta importação.
    public var currentValue: Int
    public var status: Status
    public var duplicateGroup: String?
    public var skipped: Bool
    public var on: Bool
    public var unchanged: Bool { targetKey != nil && currentValue == value }
}

/// Grupo de linhas repetidas para o mesmo pote ou cartão no mesmo mês.
public struct DistributionDuplicateGroup: Equatable, Identifiable, Sendable {
    public var id: String
    public var month: String
    public var targetKey: String
    public var targetName: String
    public var kind: DistributionRow.TargetKind
    public var currentValue: Int
    public var rowIds: [String]
    public var choice: DistributionDuplicateChoice?
}

/// Resumo de distribuição em um mês, com "Livre para distribuir" antes e depois.
public struct DistributionMonthPlan: Equatable, Identifiable, Sendable {
    public var id: String { month }
    public var month: String
    public var freeBefore: Int
    public var freeAfter: Int
    /// Quanto falta de dinheiro livre quando o total distribuído passa do livre (> 0 se passa).
    public var shortfall: Int
    public var rows: [DistributionRowPlan]
    public var duplicates: [DistributionDuplicateGroup]
    public var exceedsFree: Bool { shortfall > 0 }
}

/// Plano completo de uma importação em lote, pronto para conferência na tela ou gravação.
public struct ImportBatchPlan: Sendable {
    public var base: Budget
    public var staged: Budget
    public var items: [BatchItem]
    public var missing: [MissingAccount]
    public var files: [BatchFilePlan]
    public var distributionMonths: [DistributionMonthPlan]
    public var groupOrder: [String] = []
    public var warnings: [String] = []
    public var fileErrors: [FileError]
    public var rejected: [RejectedItem]
    public var bad: Int
    public var defaultAccount: String
    /// Quantos itens, lançamentos e distribuições serão efetivamente gravados.
    public var activeItemCount: Int { items.filter { $0.on && $0.problem == nil }.count + missing.filter { $0.action == .create && $0.confirmed && $0.validationError == nil }.count }
    public var activeRowCount: Int { allRows.filter { $0.on && !$0.blocked }.count }
    public var allRows: [ImportRow] { files.flatMap(\.rows) }
    public var allDistributions: [DistributionRowPlan] { distributionMonths.flatMap(\.rows) }
    public var activeDistributionCount: Int { allDistributions.filter(\.on).count }
    public var exceedsFree: Bool { distributionMonths.contains(where: \.exceedsFree) }
    public var unresolvedDistributionDuplicates: Int {
        distributionMonths.flatMap(\.duplicates).filter { $0.choice == nil }.count
    }
    public var canImport: Bool { activeItemCount > 0 || activeRowCount > 0 || activeDistributionCount > 0 || !groupOrder.isEmpty }
}

public enum ImportBatch {
    private static let cardHint = Rx("fatura|cartao|pagto cartao|pgto cartao|credito")

    /// Ordem de processamento dos arquivos de lançamentos:
    /// extratos/outros primeiro, depois faturas da mais antiga para a mais nova.
    public static func orderedFileIndices(_ files: [ImportFile]) -> [Int] {
        let statements = files.indices.filter { files[$0].source != .invoice }
        let invoices = files.indices.filter { files[$0].source == .invoice }.sorted { a, b in
            let fa = files[a], fb = files[b]
            let ka = (fa.invoiceMonth ?? "9999-99", fa.invoiceDue ?? "9999-99-99", a)
            let kb = (fb.invoiceMonth ?? "9999-99", fb.invoiceDue ?? "9999-99-99", b)
            return ka < kb
        }
        return statements + invoices
    }

    /// Monta o plano completo (sem alterar o orçamento original), processando na ordem:
    /// 1. potes  2. contas e cartões  3. extratos  4. faturas (mais antiga -> mais nova)  5. agendados  6. empréstimos.
    public static func plan(on budget: Budget, state: ImportBatchState, today: String) -> ImportBatchPlan {
        let files = state.files
        var fileErrors: [FileError] = []
        var allRejected: [RejectedItem] = []
        for (fi, f) in files.enumerated() {
            if let err = f.error { fileErrors.append(FileError(id: fi, fileName: f.fileName, message: err)) }
            for r in f.rejected {
                allRejected.append(RejectedItem(id: allRejected.count, title: r.title, reason: r.reason, fileName: f.fileName))
            }
        }
        let bad = files.reduce(0) { $0 + $1.bad }

        // Coleta todos os itens com chave estável por (arquivo, índice no arquivo).
        struct RawItem { let id: String; let fileIndex: Int; let item: ImportItem }
        var potRaw: [RawItem] = [], cashRaw: [RawItem] = [], cardRaw: [RawItem] = [], schedRaw: [RawItem] = [], loanRaw: [RawItem] = []
        for (fi, f) in files.enumerated() {
            for (ii, it) in f.items.enumerated() {
                let raw = RawItem(id: "\(fi):\(ii)", fileIndex: fi, item: it)
                switch it.what {
                case .pot: potRaw.append(raw)
                case .account(let r): if r.type == .cash { cashRaw.append(raw) } else { cardRaw.append(raw) }
                case .schedule: schedRaw.append(raw)
                case .loan: loanRaw.append(raw)
                }
            }
        }

        // Base: em app vazio, se vier algum pote ativo, substitui os potes iniciais.
        let hasActivePots = potRaw.contains { !state.disabledItems.contains($0.id) }
        let base: Budget = !(budget.isEmpty && budget.accounts.isEmpty) ? budget : (hasActivePots ? Budget() : Seed.starter())
        var working = base
        var plannedItems: [BatchItem] = []
        var aliases: [String: String] = [:]

        // Coleta ordem dos grupos de todos os arquivos, mantendo a primeira grafia.
        var mergedGroupOrder: [String] = []
        var seenGroups: Set<String> = []
        for f in files {
            for g in f.groupOrder {
                let key = Importer.plain(g)
                if !key.isEmpty && seenGroups.insert(key).inserted { mergedGroupOrder.append(g) }
            }
        }
        var potOrders: [(potId: String, order: Int)] = []
        var batchWarnings: [String] = []

        // 1. Potes
        for raw in potRaw {
            let on = !state.disabledItems.contains(raw.id)
            let known = base.has(raw.item)
            var next = working
            var problem: String?
            var warning: String?
            do {
                try next.apply(raw.item, today: today)
                if on {
                    working = next
                    if case .pot(let r) = raw.item.what, let order = r.order, let potId = working.pot(named: r.name)?.id {
                        potOrders.append((potId: potId, order: order))
                    }
                }
            } catch { problem = (error as? Invalid)?.message ?? "Não consegui ler." }
            let origName: String
            if case .pot(let r) = raw.item.what {
                origName = r.name
                if let bad = r.unknownIcon, problem == nil {
                    let msg = known
                        ? "Ícone \"\(bad)\" não existe; mantive o atual."
                        : "Ícone \"\(bad)\" não existe; usei o sugerido pelo nome."
                    warning = msg
                    if on { batchWarnings.append("\(r.name): \(msg)") }
                }
            } else {
                origName = ""
            }
            plannedItems.append(BatchItem(id: raw.id, fileIndex: raw.fileIndex, item: raw.item, originalName: origName, known: known, collision: false, problem: problem, warning: warning, on: on && problem == nil))
        }

        // 2. Contas e cartões vindos dos arquivos
        for raw in cashRaw + cardRaw {
            guard case .account(var accRow) = raw.item.what else { continue }
            let origName = accRow.name
            let typeKey = accRow.type == .card ? "card" : "cash"
            let on = !state.disabledItems.contains(raw.id)
            let resolution = state.itemResolutions[raw.id]
            if case .useExisting(let existingId) = resolution, working.accounts[existingId] != nil {
                aliases["\(typeKey):\(Importer.plain(origName))"] = existingId
                aliases[Importer.plain(origName)] = existingId
                plannedItems.append(BatchItem(id: raw.id, fileIndex: raw.fileIndex, item: raw.item, originalName: origName, known: true, collision: false, problem: nil, on: false))
                continue
            }
            if case .rename(let renamed) = resolution {
                let trimmed = renamed.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { accRow.name = trimmed }
            }
            var adjusted = raw.item
            adjusted.what = .account(accRow)
            let known = working.has(adjusted)
            let collision = working.collidesOtherType(accRow)
            var next = working
            var problem: String?
            do {
                try next.apply(adjusted, today: today)
                if on {
                    working = next
                    if let created = working.accounts.values.first(where: { $0.type == accRow.type && Importer.plain($0.name) == Importer.plain(accRow.name) }) {
                        aliases["\(typeKey):\(Importer.plain(origName))"] = created.id
                        if aliases[Importer.plain(origName)] == nil { aliases[Importer.plain(origName)] = created.id }
                    }
                }
            } catch {
                problem = (error as? Invalid)?.message ?? "Não consegui ler."
            }
            plannedItems.append(BatchItem(id: raw.id, fileIndex: raw.fileIndex, item: adjusted, originalName: origName, known: known, collision: collision, problem: problem, on: on && problem == nil))
        }

        // 2b. Detectar contas e cartões citados em extratos, faturas e transferências que não existem no app nem nos arquivos
        let ordered = orderedFileIndices(files)
        var detectedMissing: [MissingAccount] = []
        var seenMissing: Set<String> = []

        func findAccount(_ name: String, type: AccountType) -> String? {
            let p = Importer.plain(name)
            let tk = type == .card ? "card" : "cash"
            if let id = aliases["\(tk):\(p)"], working.accounts[id] != nil { return id }
            if let id = aliases[p], let a = working.accounts[id], a.type == type { return id }
            let fake = ImportFile(rows: [])
            var f = fake; f.source = type == .card ? .invoice : .statement; f.account = name
            return Importer.account(working, for: f)
        }

        func registerMissing(_ candidate: MissingAccount) {
            guard !seenMissing.contains(candidate.id) else { return }
            seenMissing.insert(candidate.id)
            var m = state.missing[candidate.id] ?? candidate
            // Mantém metadados úteis caso o estado ainda não os tivesse
            if m.rawName.isEmpty { m.rawName = candidate.rawName }
            if m.type == .cash && m.date.isEmpty { m.date = candidate.date }
            m.collision = m.action == .create && working.accounts.values.contains { $0.type != m.type && Importer.plain($0.name) == Importer.plain(m.name) }
            detectedMissing.append(m)
        }

        // Primeiro: contas de extratos e cartões de faturas
        for fi in ordered {
            let f = files[fi]
            guard !f.rows.isEmpty, let source = f.source, let rawName = f.account, !rawName.isEmpty else { continue }
            let type: AccountType = source == .invoice ? .card : .cash
            if findAccount(rawName, type: type) != nil { continue }
            let key = "\(type == .card ? "card" : "cash"):\(Importer.plain(rawName))"
            let earliest = f.rows.map(\.date).min() ?? today
            let suggestedDue = source == .invoice ? f.invoiceDue.map(Dates.day) : nil
            let cand = MissingAccount(
                id: key,
                rawName: rawName,
                name: type == .cash ? Importer.cashName(rawName) : rawName,
                type: type,
                balance: type == .cash ? (f.startBalance ?? 0) : 0,
                date: earliest,
                close: nil,
                due: suggestedDue,
                fromTransfer: false,
                action: .create,
                confirmed: false
            )
            registerMissing(cand)
        }

        // Segundo: destinos ("para") de transferências que não existem no app nem nos arquivos
        for fi in ordered {
            let f = files[fi]
            for r in f.rows where r.kind == .transfer {
                guard let toName = r.to, !toName.isEmpty else { continue }
                let p = Importer.plain(toName)
                let exists = working.accountList.contains { !$0.archived && Importer.plain($0.name) == p }
                    || aliases["card:\(p)"] != nil || aliases["cash:\(p)"] != nil || aliases[p] != nil
                    || seenMissing.contains("card:\(p)") || seenMissing.contains("cash:\(p)")
                if exists { continue }
                let isCard = cardHint.test(Importer.plain(r.desc)) || !Importer.plain(toName).contains("conta")
                let type: AccountType = isCard ? .card : .cash
                let key = "\(type == .card ? "card" : "cash"):\(p)"
                let cand = MissingAccount(
                    id: key,
                    rawName: toName,
                    name: type == .cash ? Importer.cashName(toName) : toName,
                    type: type,
                    balance: 0,
                    date: r.date,
                    close: nil,
                    due: nil,
                    fromTransfer: true,
                    action: .create,
                    confirmed: false
                )
                registerMissing(cand)
            }
        }

        // Aplicar contas/cartões faltantes que a pessoa já confirmou criar ou mapeou
        var expenseTargets: Set<String> = []
        for idx in detectedMissing.indices {
            var m = detectedMissing[idx]
            let tk = m.type == .card ? "card" : "cash"
            let rawPlain = Importer.plain(m.rawName)
            m.collision = m.action == .create && working.accounts.values.contains { $0.type != m.type && Importer.plain($0.name) == Importer.plain(m.name) }
            switch m.action {
            case .useExisting(let id):
                if working.accounts[id] != nil {
                    aliases["\(tk):\(rawPlain)"] = id
                    aliases[rawPlain] = id
                }
            case .asExpense:
                expenseTargets.insert(rawPlain)
            case .create:
                if m.confirmed && m.validationError == nil {
                    let row = AccountRow(
                        name: m.name.trimmingCharacters(in: .whitespacesAndNewlines),
                        type: m.type,
                        close: m.close ?? 1,
                        due: m.due ?? 1,
                        balance: m.balance,
                        date: m.date
                    )
                    var next = working
                    if (try? next.apply(ImportItem(what: .account(row)), today: today)) != nil {
                        working = next
                        if let created = working.accounts.values.first(where: { $0.type == m.type && Importer.plain($0.name) == Importer.plain(row.name) }) {
                            aliases["\(tk):\(rawPlain)"] = created.id
                            if aliases[rawPlain] == nil { aliases[rawPlain] = created.id }
                        }
                    }
                }
            }
            detectedMissing[idx] = m
        }

        let defaultAcc: String = {
            if !state.usualAccount.isEmpty, working.accounts[state.usualAccount] != nil { return state.usualAccount }
            let open = working.accountList.filter { !$0.archived }
            return open.first(where: { !$0.isCard })?.id ?? open.first?.id ?? ""
        }()

        // 3 e 4. Extratos primeiro, depois faturas da mais antiga para a mais nova
        let openAccounts = working.accountList.filter { !$0.archived }
        var filePlans: [BatchFilePlan] = []
        for fi in ordered {
            let f = files[fi]
            if f.rows.isEmpty && f.gap == nil { continue }
            let resolvedAcc: String?
            var missingId: String? = nil
            var needsAccountChoice = false
            if let source = f.source, let rawName = f.account, !rawName.isEmpty {
                let type: AccountType = source == .invoice ? .card : .cash
                resolvedAcc = findAccount(rawName, type: type)
                if resolvedAcc == nil { missingId = "\(type == .card ? "card" : "cash"):\(Importer.plain(rawName))" }
            } else if !state.usualAccount.isEmpty, working.accounts[state.usualAccount] != nil {
                resolvedAcc = state.usualAccount
            } else if !f.rows.contains(where: { $0.acc == nil }) {
                resolvedAcc = defaultAcc.isEmpty ? nil : defaultAcc
            } else if openAccounts.count == 1 {
                resolvedAcc = openAccounts[0].id
            } else {
                // CSV/OFX ou lista sem conta com 2+ contas no app: pergunta em vez de adivinhar a primeira.
                resolvedAcc = nil
                needsAccountChoice = true
            }

            let loose = f.rows.filter { $0.kind == nil }
            let flip: Bool
            if let source = f.source { flip = source == .invoice }
            else if let ov = state.flipOverride { flip = ov }
            else { flip = !loose.isEmpty && (resolvedAcc.map { working.isCard($0) } == true || loose[0].json) && loose.filter { $0.v > 0 }.count * 2 > loose.count }

            var proposed: [ImportRow] = []
            if let accId = resolvedAcc, working.accounts[accId] != nil {
                var inputRows = f.rows
                // Regra 6: saldo_anterior positivo quando a fatura anterior não está no app e não veio como item.
                if let prevRow = Importer.previousBalanceRow(working, cardId: accId, file: f, today: today) {
                    inputRows.insert(prevRow, at: 0)
                }
                var choicesForFile: [Int: Importer.PaymentChoice] = [:]
                for (k, edit) in state.rowEdits where k.fileIndex == fi {
                    if let c = edit.paymentChoice { choicesForFile[k.rowId] = c }
                }
                proposed = Importer.propose(
                    working, accId, inputRows, flip: flip, today: today,
                    aliases: aliases, expenseTargets: expenseTargets, paymentChoices: choicesForFile
                )
                for idx in proposed.indices {
                    proposed[idx].fileIndex = fi
                    let key = BatchRowKey(fileIndex: fi, rowId: proposed[idx].id)
                    if let edit = state.rowEdits[key] {
                        if let on = edit.on, !proposed[idx].blocked { proposed[idx].on = on }
                        if edit.catSet { proposed[idx].tx.cat = edit.cat }
                        if edit.clearPayback { proposed[idx].tx.payback = nil; proposed[idx].warn = nil }
                        if let pj = edit.pj, proposed[idx].tx.kind == .income {
                            proposed[idx].tx.tax = pj ? working.companyTax(proposed[idx].tx.v) : 0
                            proposed[idx].tx.taxCat = proposed[idx].tx.tax > 0 ? working.settings.taxCat : nil
                        }
                    }
                    if proposed[idx].on && !proposed[idx].blocked {
                        working.put(proposed[idx].tx)
                    }
                }
            }
            filePlans.append(BatchFilePlan(
                fileIndex: fi, fileName: f.fileName, source: f.source, accountName: f.account,
                invoiceMonth: f.invoiceMonth, gap: f.gap, flip: flip,
                resolvedAccountId: resolvedAcc, missingAccountId: missingId,
                needsAccountChoice: needsAccountChoice, rows: proposed
            ))
        }

        // 5. Agendados
        for raw in schedRaw {
            let on = !state.disabledItems.contains(raw.id)
            let known = working.has(raw.item)
            var next = working
            var problem: String?
            do {
                try next.apply(raw.item, usual: defaultAcc.isEmpty ? nil : defaultAcc, today: today, aliases: aliases)
                if on { working = next }
            } catch { problem = (error as? Invalid)?.message ?? "Não consegui ler." }
            let origName: String = if case .schedule(let r) = raw.item.what { r.desc } else { "" }
            plannedItems.append(BatchItem(id: raw.id, fileIndex: raw.fileIndex, item: raw.item, originalName: origName, known: known, collision: false, problem: problem, on: on && problem == nil))
        }

        // 6. Empréstimos
        for raw in loanRaw {
            let on = !state.disabledItems.contains(raw.id)
            let known = working.has(raw.item)
            var next = working
            var problem: String?
            do {
                try next.apply(raw.item, today: today, aliases: aliases)
                if on { working = next }
            } catch { problem = (error as? Invalid)?.message ?? "Não consegui ler." }
            let origName: String = if case .loan(let r) = raw.item.what { r.name } else { "" }
            plannedItems.append(BatchItem(id: raw.id, fileIndex: raw.fileIndex, item: raw.item, originalName: origName, known: known, collision: false, problem: problem, on: on && problem == nil))
        }

        // 6b. Ordem dos grupos, ordem dos potes dentro do grupo e remoção de grupos vazios.
        let hasActivePot = potRaw.contains { !state.disabledItems.contains($0.id) }
        if !mergedGroupOrder.isEmpty { working.applyGroupOrder(mergedGroupOrder) }
        if !potOrders.isEmpty { working.applyPotOrders(potOrders) }
        if !mergedGroupOrder.isEmpty || hasActivePot { working.pruneEmptyGroups() }

        // 7. Distribuição nos potes e cartões (sempre por último, depois de contas, cartões, potes, lançamentos, agendados e empréstimos)
        struct RawDist { let id: String; let fileIndex: Int; let row: DistributionRow }
        var rawDist: [RawDist] = []
        for (fi, f) in files.enumerated() {
            for (di, d) in f.distributions.enumerated() {
                rawDist.append(RawDist(id: "\(fi):d:\(di)", fileIndex: fi, row: d))
            }
        }

        var distributionMonths: [DistributionMonthPlan] = []
        if !rawDist.isEmpty {
            let workingBeforeDist = working
            let activePots = workingBeforeDist.catList.filter { !$0.hidden }
            let activeCards = workingBeforeDist.accountList.filter { !$0.archived && $0.isCard }

            var plannedRows: [DistributionRowPlan] = []
            for raw in rawDist {
                let r = raw.row
                let q = Importer.plain(r.name)
                var targetKey: String? = nil
                var targetName: String? = nil
                var status: DistributionRowPlan.Status = .notFound
                var skipped = false

                // Resolução automática por nome exato normalizado (sem diferenciar maiúsculas, acentos e espaços extras).
                func resolveAuto() {
                    if r.kind == .pot {
                        let matches = activePots.filter { Importer.plain($0.name) == q }
                        if matches.count == 1 {
                            targetKey = matches[0].id
                            targetName = matches[0].name
                            status = .ready
                        } else if matches.count > 1 {
                            status = .ambiguous(matches.map(\.id))
                        } else {
                            status = .notFound
                        }
                    } else {
                        var matches = activeCards.filter { Importer.plain($0.name) == q }
                        if matches.isEmpty, let aliasId = aliases["card:\(q)"], let c = workingBeforeDist.accounts[aliasId], !c.archived && c.isCard {
                            matches = [c]
                        }
                        if matches.count == 1 {
                            targetKey = cardKey(matches[0].id)
                            targetName = "Fatura \(matches[0].name)"
                            status = .ready
                        } else if matches.count > 1 {
                            status = .ambiguous(matches.map { cardKey($0.id) })
                        } else {
                            status = .notFound
                        }
                    }
                }

                if let manual = state.distributionResolutions[raw.id] {
                    switch manual {
                    case .skip:
                        resolveAuto()
                        targetKey = nil
                        targetName = nil
                        skipped = true
                    case .target(let key):
                        if r.kind == .pot, let p = workingBeforeDist.cats[key], !p.hidden {
                            targetKey = p.id
                            targetName = p.name
                            status = .ready
                        } else if r.kind == .card, let cid = cardId(key), let c = workingBeforeDist.accounts[cid], !c.archived && c.isCard {
                            targetKey = key
                            targetName = "Fatura \(c.name)"
                            status = .ready
                        } else {
                            resolveAuto()
                        }
                    }
                } else {
                    resolveAuto()
                }

                let currentValue = targetKey.map { workingBeforeDist.assigned[r.month]?[$0] ?? 0 } ?? 0
                let on = status == .ready && !skipped && !state.disabledDistributions.contains(raw.id)
                plannedRows.append(DistributionRowPlan(
                    id: raw.id,
                    fileIndex: raw.fileIndex,
                    month: r.month,
                    kind: r.kind,
                    rawName: r.name,
                    value: r.value,
                    targetKey: targetKey,
                    targetName: targetName,
                    currentValue: currentValue,
                    status: status,
                    duplicateGroup: nil,
                    skipped: skipped,
                    on: on
                ))
            }

            // Detecta linhas repetidas para o mesmo pote/cartão e mês (sem somar: pede para escolher).
            var groupOrder: [String] = []
            var byGroup: [String: [Int]] = [:]
            for idx in plannedRows.indices {
                guard let key = plannedRows[idx].targetKey, !plannedRows[idx].skipped else { continue }
                let gk = "\(plannedRows[idx].month)|\(key)"
                if byGroup[gk] == nil { groupOrder.append(gk) }
                byGroup[gk, default: []].append(idx)
            }

            var dupGroupsByMonth: [String: [DistributionDuplicateGroup]] = [:]
            for gk in groupOrder {
                guard let indices = byGroup[gk], indices.count > 1 else { continue }
                let first = plannedRows[indices[0]]
                let rowIds = indices.map { plannedRows[$0].id }
                let validChoice: DistributionDuplicateChoice? = {
                    guard let c = state.distributionDuplicates[gk] else { return nil }
                    if case .keep(let cid) = c, !rowIds.contains(cid) { return nil }
                    return c
                }()
                dupGroupsByMonth[first.month, default: []].append(DistributionDuplicateGroup(
                    id: gk,
                    month: first.month,
                    targetKey: first.targetKey!,
                    targetName: first.targetName ?? first.rawName,
                    kind: first.kind,
                    currentValue: first.currentValue,
                    rowIds: rowIds,
                    choice: validChoice
                ))
                for idx in indices {
                    plannedRows[idx].duplicateGroup = gk
                    switch validChoice {
                    case nil:
                        plannedRows[idx].status = .duplicate(groupKey: gk)
                        plannedRows[idx].on = false
                    case .skip:
                        plannedRows[idx].status = .duplicate(groupKey: gk)
                        plannedRows[idx].skipped = true
                        plannedRows[idx].on = false
                    case .keep(let chosenId):
                        if plannedRows[idx].id == chosenId {
                            plannedRows[idx].status = .ready
                            plannedRows[idx].skipped = false
                            plannedRows[idx].on = !state.disabledDistributions.contains(chosenId)
                        } else {
                            plannedRows[idx].status = .duplicate(groupKey: gk)
                            plannedRows[idx].skipped = true
                            plannedRows[idx].on = false
                        }
                    }
                }
            }

            // Aplica cada linha ativa substituindo o valor do pote/cartão naquele mês (valor 0 zera).
            for row in plannedRows where row.on {
                guard let key = row.targetKey else { continue }
                working.assign(row.month, key, row.value)
                if working.assigned[row.month]?.isEmpty == true {
                    working.assigned.removeValue(forKey: row.month)
                }
            }

            let monthsSorted = Array(Set(plannedRows.map(\.month))).sorted()
            let nowMonth = Dates.month(today)
            let maxMonth = max(
                nowMonth,
                monthsSorted.last ?? nowMonth,
                workingBeforeDist.assigned.keys.max() ?? nowMonth,
                workingBeforeDist.txList.last.map { Dates.month($0.date) } ?? nowMonth
            )
            let calcBefore = Engine.compute(workingBeforeDist, until: maxMonth)
            let calcAfter = Engine.compute(working, until: maxMonth)

            for m in monthsSorted {
                let freeBefore = Engine.free(calcBefore, m)
                let freeAfter = Engine.free(calcAfter, m)
                let shortfall = (freeAfter < 0 && freeAfter < freeBefore) ? -freeAfter : 0
                distributionMonths.append(DistributionMonthPlan(
                    month: m,
                    freeBefore: freeBefore,
                    freeAfter: freeAfter,
                    shortfall: shortfall,
                    rows: plannedRows.filter { $0.month == m },
                    duplicates: dupGroupsByMonth[m] ?? []
                ))
            }
        }

        return ImportBatchPlan(
            base: base,
            staged: working,
            items: plannedItems,
            missing: detectedMissing,
            files: filePlans,
            distributionMonths: distributionMonths,
            groupOrder: mergedGroupOrder,
            warnings: batchWarnings,
            fileErrors: fileErrors,
            rejected: allRejected,
            bad: bad,
            defaultAccount: defaultAcc
        )
    }

    /// Grava o plano confirmado no orçamento (o `staged` já representa o resultado exato da ordem 1..7).
    public static func commit(_ plan: ImportBatchPlan, into budget: inout Budget) {
        budget = plan.staged
    }
}
