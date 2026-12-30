// Instantâneo derivado e imutável para leitura rápida nas telas.
// Recalculado uma única vez por mutação em AppModel.recalc(); mantém Budget como struct pura.
import Foundation

/// Situação pré-calculada de um empréstimo (parcelas restantes e saldo devedor pela tabela Price).
public struct LoanStatus: Equatable, Sendable {
    public var left: Int
    public var balance: Int
    public init(left: Int, balance: Int) {
        self.left = left
        self.balance = balance
    }
}

/// Grupo de potes pré-ordenado.
public struct PotGroup: Equatable, Identifiable, Sendable {
    public var name: String
    public var pots: [Pot]
    public var id: String { name }
    public init(name: String, pots: [Pot]) {
        self.name = name
        self.pots = pots
    }
}

/// Modelo de leitura imutável com listas ordenadas, saldos, empréstimos, lembretes, tags e índice de busca.
public struct DerivedSnapshot: Sendable {
    public let revision: Int

    // Listas pré-ordenadas (evitam reordenar dicionários de Budget em cada renderização).
    public let transactions: [Tx]
    public let transactionsReversed: [Tx]
    public let accounts: [Account]
    public let activeAccounts: [Account]
    public let cashAccounts: [Account]
    public let archivedAccounts: [Account]
    public let activeCards: [CardStatus]
    public let pots: [Pot]
    public let visiblePots: [Pot]
    public let hiddenPots: [Pot]
    public let pinnedPots: [Pot]
    public let loans: [Loan]
    public let recurring: [Recurring]
    public let groups: [String]
    public let visiblePotGroups: [PotGroup]

    // Saldos calculados em passagem única sobre budget.tx.values.
    public let accountBalances: [String: Int]
    public let clearedBalances: [String: Int]

    // Empréstimos.
    public let loanStatuses: [String: LoanStatus]
    public let loanPaidThisMonth: [String: Bool]
    public let totalLoanDebt: Int

    // Resumos e pendências.
    public let cashToday: Int
    public let wealth: Wealth
    public let receivables: [Receivable]
    public let lacksPotCount: Int
    public let pendingConfirmations: [Recurring]
    public let pendingConfirmationsAll: [Recurring]
    public let reminders: [Reminder]
    public let upcomingThisMonth: [Scheduled]

    // Mapa O(1) de identificação de contas/cartões fora da aba Contas.
    public let accountTags: [String: String]

    // Texto normalizado em minúsculas para busca em Movimentos, indexado por tx.id.
    public let searchIndex: [String: String]

    public init() {
        self.revision = 0
        self.transactions = []
        self.transactionsReversed = []
        self.accounts = []
        self.activeAccounts = []
        self.cashAccounts = []
        self.archivedAccounts = []
        self.activeCards = []
        self.pots = []
        self.visiblePots = []
        self.hiddenPots = []
        self.pinnedPots = []
        self.loans = []
        self.recurring = []
        self.groups = []
        self.visiblePotGroups = []
        self.accountBalances = [:]
        self.clearedBalances = [:]
        self.loanStatuses = [:]
        self.loanPaidThisMonth = [:]
        self.totalLoanDebt = 0
        self.cashToday = 0
        self.wealth = Wealth(cash: 0, bills: 0, loans: 0)
        self.receivables = []
        self.lacksPotCount = 0
        self.pendingConfirmations = []
        self.pendingConfirmationsAll = []
        self.reminders = []
        self.upcomingThisMonth = []
        self.accountTags = [:]
        self.searchIndex = [:]
    }

    public init(budget: Budget, cards: [CardStatus], today: String, revision: Int = 0) {
        self.revision = revision
        let now = Dates.month(today)

        // 1. Listas ordenadas (mesmos critérios de Budget.*List).
        let transactions = budget.tx.values.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
        let accounts = budget.accounts.values.sorted { ($0.ord, $0.id) < ($1.ord, $1.id) }
        let pots = budget.cats.values.sorted { ($0.ord, $0.id) < ($1.ord, $1.id) }
        let loans = budget.loans.values.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
        let recurring = budget.recs.values.sorted { ($0.next, $0.id) < ($1.next, $1.id) }

        var groups = budget.groups
        var groupSet = Set(groups)
        for c in pots where groupSet.insert(c.group).inserted {
            groups.append(c.group)
        }

        let activeAccounts = accounts.filter { !$0.archived }
        let cashAccounts = activeAccounts.filter { !$0.isCard }
        let archivedAccounts = accounts.filter(\.archived)
        let activeCards = cards.filter { !$0.card.archived }
        let visiblePots = pots.filter { !$0.hidden }
        let hiddenPots = pots.filter(\.hidden)
        let pinnedPots = visiblePots.filter(\.pinned)

        var potsByGroup: [String: [Pot]] = [:]
        for p in visiblePots {
            potsByGroup[p.group, default: []].append(p)
        }
        let visiblePotGroups = groups.compactMap { g -> PotGroup? in
            guard let list = potsByGroup[g], !list.isEmpty else { return nil }
            return PotGroup(name: g, pots: list)
        }

        self.transactions = transactions
        self.transactionsReversed = Array(transactions.reversed())
        self.accounts = accounts
        self.activeAccounts = activeAccounts
        self.cashAccounts = cashAccounts
        self.archivedAccounts = archivedAccounts
        self.activeCards = activeCards
        self.pots = pots
        self.visiblePots = visiblePots
        self.hiddenPots = hiddenPots
        self.pinnedPots = pinnedPots
        self.loans = loans
        self.recurring = recurring
        self.groups = groups
        self.visiblePotGroups = visiblePotGroups

        // 2. Tags de contas em O(A): cartões recebem prefixo "Cartão " quando existe conta com o mesmo nome.
        var cashPlainLabels = Set<String>()
        var accountLabels: [String: String] = Dictionary(minimumCapacity: accounts.count)
        for a in accounts {
            let label = Self.accountLabel(a)
            accountLabels[a.id] = label
            if !a.isCard {
                cashPlainLabels.insert(Importer.plain(label))
            }
        }
        var accountTags: [String: String] = Dictionary(minimumCapacity: accounts.count)
        for a in accounts {
            let label = accountLabels[a.id] ?? a.name
            if a.isCard && cashPlainLabels.contains(Importer.plain(label)) {
                accountTags[a.id] = "Cartão \(label)"
            } else {
                accountTags[a.id] = label
            }
        }
        self.accountTags = accountTags

        // 3. Passagem única sobre transações: saldos totais, saldos conferidos, pagamentos de empréstimos,
        // contagem de lançamentos sem pote e índice de busca.
        var accountBalances: [String: Int] = [:]
        var clearedBalances: [String: Int] = [:]
        let loanCats = Set(loans.map(\.cat))
        var loanPaymentsByCat: [String: [(date: String, month: String, value: Int)]] = [:]
        var lacksPotCount = 0
        var searchIndex: [String: String] = Dictionary(minimumCapacity: transactions.count)

        var potNameCache: [String: String] = Dictionary(minimumCapacity: pots.count + 1)
        potNameCache[noCategory] = "Sem pote"
        for p in pots {
            potNameCache[p.id] = p.name
        }
        func resolvePotName(_ id: String) -> String {
            if let cached = potNameCache[id] { return cached }
            if let c = cardId(id) {
                let name = "Fatura \(accountLabels[c] ?? "Conta removida")"
                potNameCache[id] = name
                return name
            }
            return "Pote removido"
        }

        for t in transactions {
            let deltaAcc = (t.kind == .expense || t.kind == .transfer) ? -t.v : t.v
            accountBalances[t.acc, default: 0] += deltaAcc
            if let to = t.to {
                accountBalances[to, default: 0] += t.v
            }
            if t.clr || t.kind == .start || t.kind == .adjust {
                clearedBalances[t.acc, default: 0] += deltaAcc
                if let to = t.to {
                    clearedBalances[to, default: 0] += t.v
                }
            }

            if t.lacksPot {
                lacksPotCount += 1
            }

            if !loanCats.isEmpty && t.isPurchase {
                let m = Dates.month(t.date)
                for p in t.parts {
                    if let cat = p.cat, loanCats.contains(cat) {
                        loanPaymentsByCat[cat, default: []].append((t.date, m, t.kind == .refund ? -p.v : p.v))
                    }
                }
            }

            var tokens: [String] = []
            tokens.reserveCapacity(6)
            if !t.desc.isEmpty { tokens.append(t.desc) }
            if !t.note.isEmpty { tokens.append(t.note) }
            let amountTokens = Self.amountSearchTokens(abs(t.v))
            tokens.append(amountTokens.plain)
            if let grouped = amountTokens.grouped {
                tokens.append(grouped)
            }
            if let cat = t.cat {
                tokens.append(resolvePotName(cat))
            }
            if let split = t.split {
                for part in split {
                    if let cat = part.cat {
                        tokens.append(resolvePotName(cat))
                    }
                }
            }
            searchIndex[t.id] = Importer.plain(tokens.joined(separator: " "))
        }

        self.accountBalances = accountBalances
        self.clearedBalances = clearedBalances
        self.lacksPotCount = lacksPotCount
        self.searchIndex = searchIndex

        // 4. Empréstimos (mesma fórmula Price de Engine.loanStatus e mesma regra de Engine.loanPaidThisMonth).
        var loanStatuses: [String: LoanStatus] = Dictionary(minimumCapacity: loans.count)
        var loanPaidThisMonth: [String: Bool] = Dictionary(minimumCapacity: loans.count)
        var totalLoanDebt = 0

        for loan in loans {
            var by: [String: Int] = [:]
            if let entries = loanPaymentsByCat[loan.cat] {
                for entry in entries where entry.date >= loan.since {
                    by[entry.month, default: 0] += entry.value
                }
            }
            let status = Self.computeLoanStatus(loan, paymentsByMonth: by)
            loanStatuses[loan.id] = status
            loanPaidThisMonth[loan.id] = (by[now] ?? 0) * 2 >= max(1, loan.parcel)
            totalLoanDebt += status.balance
        }

        self.loanStatuses = loanStatuses
        self.loanPaidThisMonth = loanPaidThisMonth
        self.totalLoanDebt = totalLoanDebt

        // 5. Resumos financeiros.
        let cashToday = cashAccounts.reduce(0) { $0 + (accountBalances[$1.id] ?? 0) }
        let wealthCash = accounts.filter { !$0.isCard }.reduce(0) { $0 + (accountBalances[$1.id] ?? 0) }
        let bills = activeCards.reduce(0) { $0 + $1.toPay }
        self.cashToday = cashToday
        self.wealth = Wealth(cash: wealthCash, bills: bills, loans: totalLoanDebt)

        // 6. A receber (reutilizando transações já ordenadas).
        self.receivables = Self.computeReceivables(transactions: transactions)

        // 7. Confirmações pendentes, agendados do mês atual e lembretes de 7 dias (reutilizando cards).
        let pendingAll = recurring.filter { $0.ask && $0.next <= today }
        self.pendingConfirmationsAll = pendingAll
        self.pendingConfirmations = pendingAll.filter { $0.postponed != today }
        self.reminders = Engine.reminders(budget, today: today, days: 7, cards: cards)
        self.upcomingThisMonth = Self.computeScheduled(recurring: recurring, in: now).filter { !($0.rec.ask && $0.date <= today) }
    }

    public func accountBalance(_ id: String) -> Int {
        accountBalances[id] ?? 0
    }

    public func clearedBalance(_ id: String) -> Int {
        clearedBalances[id] ?? 0
    }

    public func loanStatus(_ id: String) -> LoanStatus {
        loanStatuses[id] ?? LoanStatus(left: 0, balance: 0)
    }

    public func isLoanPaidThisMonth(_ id: String) -> Bool {
        loanPaidThisMonth[id] ?? false
    }

    public func searchText(for txId: String) -> String {
        searchIndex[txId] ?? ""
    }

    // MARK: - Helpers puros

    private static func accountLabel(_ a: Account) -> String {
        if a.isCard { return a.name }
        return a.name.hasSuffix(" conta") && a.name != "Minha conta" ? String(a.name.dropLast(6)) : a.name
    }

    /// Formata centavos não-negativos em "1234,56" e "1.234,56" sem custo de NumberFormatter/Decimal.
    private static func amountSearchTokens(_ centsAbs: Int) -> (plain: String, grouped: String?) {
        let whole = centsAbs / 100
        let cents = centsAbs % 100
        let centsStr = cents < 10 ? "0\(cents)" : "\(cents)"
        let wholeStr = String(whole)
        let plain = "\(wholeStr),\(centsStr)"
        guard whole >= 1_000 else { return (plain, nil) }

        var grouped = ""
        grouped.reserveCapacity(wholeStr.count + wholeStr.count / 3 + 3)
        var rem = wholeStr.count % 3
        if rem == 0 { rem = 3 }
        var idx = wholeStr.startIndex
        while idx < wholeStr.endIndex {
            let next = wholeStr.index(idx, offsetBy: rem)
            if !grouped.isEmpty { grouped.append(".") }
            grouped.append(contentsOf: wholeStr[idx..<next])
            idx = next
            rem = 3
        }
        grouped.append(",")
        grouped.append(centsStr)
        return (plain, grouped)
    }

    private static func computeLoanStatus(_ loan: Loan, paymentsByMonth by: [String: Int]) -> LoanStatus {
        let parcel = Double(max(1, loan.parcel)), r = loan.rate / 100
        func owe(_ n: Double) -> Double { r > 0 ? parcel * (1 - pow(1 + r, -n)) / r : parcel * n }
        var n = Double(loan.left), done = 0
        for m in by.keys.sorted() {
            let paid = Double(by[m] ?? 0), whole = Int((paid / parcel + 0.5).rounded(.down))
            let due = loan.since.isEmpty ? whole : Dates.diff(Dates.month(loan.since), m) + 1 - done, k = min(whole, due)
            n -= Double(k); done += k
            if whole > k && n > 0 {
                let rest = owe(n) - (paid - Double(k) * parcel)
                n = rest <= 0 ? 0 : r > 0 ? -log(1 - rest * r / parcel) / log(1 + r) : rest / parcel
            }
        }
        n = max(0, min(Double(loan.left), n))
        return LoanStatus(left: Int((n - 1e-6).rounded(.up)), balance: Int(owe(n).rounded()))
    }

    private static func computeReceivables(transactions txs: [Tx]) -> [Receivable] {
        var open: [Receivable] = [], spare: [(who: String, v: Int)] = []
        for t in txs where t.kind == .expense && t.share > 0 && !t.isSplit && t.n == 1 {
            open.append(Receivable(tx: t, left: t.share))
        }
        func take(_ i: Int, _ v: inout Int) {
            let use = min(v, open[i].left)
            open[i].left -= use
            v -= use
        }
        for t in txs where t.kind == .income {
            guard let id = t.payback, let i = open.firstIndex(where: { $0.id == id }) else { continue }
            var v = t.v
            take(i, &v)
            if v > 0 { spare.append((open[i].tx.who, v)) }
        }
        for t in txs where t.kind == .refund && t.share > 0 {
            spare.append((t.who, t.share))
        }
        for t in txs where Engine.isTheirs(t) {
            spare.append((t.who, t.v))
        }
        for s in spare {
            var v = s.v
            for i in open.indices where Engine.person(open[i].tx.who) == Engine.person(s.who) { take(i, &v) }
        }
        return open.filter { $0.left > 0 }
    }

    private static func computeScheduled(recurring: [Recurring], in m: String) -> [Scheduled] {
        var out: [Scheduled] = []
        for r in recurring {
            var date: String? = r.next, k = 0
            while let d = date, Dates.month(d) <= m, k < 600 {
                if Dates.month(d) == m { out.append(Scheduled(rec: r, date: d)) }
                date = r.following(d); k += 1
            }
        }
        return out.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }
}
