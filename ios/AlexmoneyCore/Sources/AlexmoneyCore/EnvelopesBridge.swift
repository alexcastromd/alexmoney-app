// [Modo Envelopes] Ponte Híbrida ao Caixa: conecta o plano de limites ao saldo real das contas e faturas
// sem transformar o Modo Envelopes em Zero-Based. Tudo em centavos inteiros; compatível com Swift 5.8.
import Foundation

/// Tudo o que já vem descontado neste ciclo antes de qualquer gasto novo.
public struct EnvelopeFloor: Equatable, Sendable {
    /// Saldo que ficou em aberto de faturas anteriores (pagamento parcial ou atraso).
    public var overdueInvoices = 0
    /// Parcelas de faturas parceladas (acordos) caindo neste mês.
    public var refinancingParcels = 0
    /// Parcelas antigas de compras parceladas (`k > 1`) caindo neste mês.
    public var oldInstallments = 0
    /// Parcelas de empréstimos e gastos fixos agendados na conta neste mês.
    public var loansAndFixed = 0

    public init(overdueInvoices: Int = 0, refinancingParcels: Int = 0, oldInstallments: Int = 0, loansAndFixed: Int = 0) {
        self.overdueInvoices = overdueInvoices
        self.refinancingParcels = refinancingParcels
        self.oldInstallments = oldInstallments
        self.loansAndFixed = loansAndFixed
    }

    /// O que está fora dos envelopes de categoria (só isso reduz o teto recorrente, evitando dupla contagem).
    public var offEnvelope: Int { overdueInvoices + refinancingParcels }
    /// O que já vem comprometido dentro dos envelopes de categoria.
    public var inEnvelope: Int { oldInstallments + loansAndFixed }
    /// Total já comprometido no mês.
    public var total: Int { offEnvelope + inEnvelope }
}

/// Termômetro de cobertura de caixa das faturas (saída do float).
public struct FloatThermometer: Equatable, Sendable {
    /// Total das faturas em aberto a pagar agora.
    public var billsTotal = 0
    /// Caixa operacional disponível hoje (contas do orçamento − terceiros − provisões acumuladas).
    public var cashAvailable = 0
    /// Quanto das faturas o caixa hoje já cobre.
    public var covered = 0
    /// Quanto ainda falta em reais para cobrir as faturas sem depender do próximo salário.
    public var missing = 0
    /// Sobra mensal estimada no plano atual.
    public var monthlySurplus = 0
    /// Meses estimados para sair do float mantendo a sobra atual sem novas parcelas ou juros; nulo se não há sobra.
    public var monthsToExit: Int? = nil

    public init(billsTotal: Int = 0, cashAvailable: Int = 0, covered: Int = 0, missing: Int = 0, monthlySurplus: Int = 0, monthsToExit: Int? = nil) {
        self.billsTotal = billsTotal
        self.cashAvailable = cashAvailable
        self.covered = covered
        self.missing = missing
        self.monthlySurplus = monthlySurplus
        self.monthsToExit = monthsToExit
    }

    public var ratio: Double {
        if billsTotal <= 0 { return 1 }
        return min(1, max(0, Double(covered) / Double(billsTotal)))
    }
}

/// Retrato da conexão híbrida entre o plano de envelopes e a liquidez real das contas/faturas.
public struct EnvelopeBridge: Equatable, Sendable {
    public var month = ""
    /// Saldo atual nas contas bancárias incluídas no orçamento (exclui contas `offBudget`).
    public var cashOnBudget = 0
    /// Dinheiro adiantado por outras pessoas (guardado em conta, mas não é seu).
    public var held = 0
    /// Saldo acumulado das provisões seletivas ainda intacto neste mês.
    public var provisionsCarryRemaining = 0
    /// Quanto falta em conta para lastrear integralmente as provisões acumuladas.
    public var provisionsShortfall = 0
    /// Soma das faturas atuais em aberto (`toPay`) de todos os cartões ativos.
    public var openInvoices = 0
    /// Rendas líquidas agendadas que ainda vão entrar neste mês.
    public var scheduledIncomeRemaining = 0
    /// Contas fixas e empréstimos em conta que ainda vão sair neste mês.
    public var fixedCashRemaining = 0
    /// Data da próxima renda agendada (para esclarecer que o plano conta com o próximo salário).
    public var nextIncomeDate: String? = nil
    /// Tudo o que já vem descontado no mês.
    public var floor = EnvelopeFloor()
    /// Caixa hoje depois das faturas e provisões (antes das próximas rendas).
    public var cashAfterInvoicesToday = 0
    /// Sobra após faturas contando o caixa hoje + rendas agendadas − faturas − fixos em conta.
    public var sobraAposFaturas = 0
    /// Renda mensal líquida de referência (piso configurado ou renda líquida comum).
    public var incomeBase = 0
    /// Teto seguro para o plano de envelopes do mês (sem bug do alvo móvel e com regra assimétrica de sobra).
    public var maxSafeCap = 0
    /// Excedente protegido em conta acima do teto recorrente ("Sobra para sair do float").
    public var floatSurplus = 0
    /// Quanto do teto seguro ainda fica livre para compras novas depois de parcelas antigas e fixos dentro dos envelopes.
    public var allocatableMargin = 0
    /// Quanto o plano atual passa do máximo seguro do mês (0 se cabe).
    public var planOverMax = 0
    /// Verdadeiro quando há fatura vencida em aberto ou déficit de caixa (contenção sem bloquear cartão).
    public var containmentMode = false
    /// Verdadeiro quando o caixa livre após faturas já passa de 10% da renda (sugestão voluntária de conhecer Potes).
    public var readyForPots = false
    /// Cobertura de caixa das faturas.
    public var thermometer = FloatThermometer()
    /// Contas ou cartões com conferência vencida (> 14 dias) ou fatura fechada ainda sem conferir.
    public var staleAccountIds: [String] = []

    public init() {}
}

/// Retrato pré-calculado para o Preview Duplo no Registrar gasto (atualização O(1) a cada dígito).
public struct TxImpactSnapshot: Equatable, Sendable {
    public var month: String
    public var summary: EnvelopeSummary
    public var bridge: EnvelopeBridge
    /// Quanto o lançamento original (em edição) já contribuía no gasto da categoria deste mês.
    public var oldCategorySpent: Int
    /// Quanto o lançamento original (em edição) já impactava em conta ou fatura atual.
    public var oldCashImpact: Int
    public var oldInvoiceImpact: Int

    public init(month: String, summary: EnvelopeSummary, bridge: EnvelopeBridge, oldCategorySpent: Int = 0, oldCashImpact: Int = 0, oldInvoiceImpact: Int = 0) {
        self.month = month
        self.summary = summary
        self.bridge = bridge
        self.oldCategorySpent = oldCategorySpent
        self.oldCashImpact = oldCashImpact
        self.oldInvoiceImpact = oldInvoiceImpact
    }
}

/// Resultado instantâneo do Preview Duplo antes de confirmar um gasto.
public struct TxImpactPreview: Equatable, Sendable {
    /// Novo saldo do envelope (ou nulo se categoria sem limite).
    public var envelopeRemaining: Int?
    public var envelopeOver: Bool
    /// Novo saldo em "Nas contas hoje" (preenchido apenas para dinheiro/Pix/débito em conta do orçamento).
    public var cashTodayAfter: Int?
    /// Nova "Sobra após faturas" depois deste lançamento.
    public var sobraAposFaturasAfter: Int
    public var sobraNegative: Bool
    /// Quanto cada parcela futura adiciona ao "Já comprometido" dos meses seguintes (cartão em Nx).
    public var futureMonthlyCommitted: Int
    /// Quantos meses futuros receberão parcelas além desta.
    public var futureMonthsCount: Int

    public init(envelopeRemaining: Int?, envelopeOver: Bool, cashTodayAfter: Int?, sobraAposFaturasAfter: Int, sobraNegative: Bool, futureMonthlyCommitted: Int, futureMonthsCount: Int) {
        self.envelopeRemaining = envelopeRemaining
        self.envelopeOver = envelopeOver
        self.cashTodayAfter = cashTodayAfter
        self.sobraAposFaturasAfter = sobraAposFaturasAfter
        self.sobraNegative = sobraNegative
        self.futureMonthlyCommitted = futureMonthlyCommitted
        self.futureMonthsCount = futureMonthsCount
    }
}

/// Entrada do diagnóstico inicial não-destrutivo (4 números).
public struct ModeDiagnosticInput: Equatable, Sendable {
    public var cashToday: Int
    public var monthlyIncome: Int
    public var fixedCashBills: Int
    public var invoicesAndParcels: Int

    public init(cashToday: Int = 0, monthlyIncome: Int = 0, fixedCashBills: Int = 0, invoicesAndParcels: Int = 0) {
        self.cashToday = cashToday
        self.monthlyIncome = monthlyIncome
        self.fixedCashBills = fixedCashBills
        self.invoicesAndParcels = invoicesAndParcels
    }
}

/// Sugestão não-destrutiva de modo de uso (nunca altera configurações sozinho).
public enum SuggestedMode: String, Equatable, Sendable {
    case potsOrEnvelopes
    case envelopesConnected
    case envelopesContainment
}

public struct ModeDiagnosticResult: Equatable, Sendable {
    public var suggested: SuggestedMode
    public var postInvoiceSurplus: Int
    public var title: String
    public var detail: String

    public init(suggested: SuggestedMode, postInvoiceSurplus: Int, title: String, detail: String) {
        self.suggested = suggested
        self.postInvoiceSurplus = postInvoiceSurplus
        self.title = title
        self.detail = detail
    }
}

extension Engine {
    /// Calcula tudo o que já vem descontado no mês `month` (saldo anterior em aberto, acordos de fatura, parcelas antigas e fixos/empréstimos).
    public static func envelopeFloor(_ b: Budget, _ calc: Calc, _ month: String, today: String, cards: [CardStatus]? = nil) -> EnvelopeFloor {
        let now = Dates.month(today)
        let activeCards = cards ?? b.accountList.filter { $0.isCard && !$0.archived }.compactMap { cardStatus(b, calc, $0.id, today: today) }
        var floor = EnvelopeFloor()

        if month == now {
            floor.overdueInvoices = activeCards.reduce(0) { $0 + $1.rolled }
        }

        for t in b.tx.values where t.kind == .expense {
            let isRef = t.cat == "par" || (t.n > 1 && Importer.isRefinanced(t.desc))
            for l in expand(t, b.accounts) {
                let m = envelopeMonth(of: l, accounts: b.accounts)
                if m != month { continue }
                if isRef {
                    floor.refinancingParcels += l.own
                } else if l.isCard && l.k > 1 && countsInEnvelopes(b, l.cat) {
                    floor.oldInstallments += l.own
                }
            }
        }

        // Empréstimos + gastos fixos agendados em conta para este mês.
        var fixedCatIds = Set<String>()
        for l in b.loanList {
            let status = loanStatus(b, l)
            if status.left <= 0 { continue }
            if month >= now {
                let paidNow = loanPaidThisMonth(b, l, month: now)
                let offset = Dates.diff(now, month) - (paidNow ? 1 : 0)
                if offset >= 0 && offset < status.left {
                    floor.loansAndFixed += l.parcel
                    fixedCatIds.insert(l.cat)
                }
            } else if loanPaidThisMonth(b, l, month: month) {
                floor.loansAndFixed += l.parcel
                fixedCatIds.insert(l.cat)
            }
        }
        // Agendados recorrentes em conta no mês (evitando duplicar empréstimos já somados acima).
        for r in b.recs.values where r.tx.kind == .expense && !b.isCard(r.tx.acc) && r.freq != .once {
            if let cat = r.tx.cat, fixedCatIds.contains(cat) { continue }
            var date: String? = r.next, i = 0
            while let d = date, Dates.month(d) <= month, i < 120 {
                if Dates.month(d) == month {
                    floor.loansAndFixed += r.tx.v - r.tx.share
                }
                date = r.following(d); i += 1
            }
        }

        return floor
    }

    /// Calcula a Ponte Híbrida ao Caixa para o Modo Envelopes no mês `month`.
    public static func envelopeBridge(
        _ b: Budget,
        _ calc: Calc,
        _ month: String,
        today: String,
        summary: EnvelopeSummary? = nil,
        cards: [CardStatus]? = nil
    ) -> EnvelopeBridge {
        var br = EnvelopeBridge()
        br.month = month
        let s = summary ?? envelopes(b, month, today: today)
        let activeCards = cards ?? b.accountList.filter { $0.isCard && !$0.archived }.compactMap { cardStatus(b, calc, $0.id, today: today) }
        let now = Dates.month(today)

        // 1. Caixa operacional (contas ativas incluídas no orçamento) e terceiros.
        br.cashOnBudget = b.accountList
            .filter { !$0.isCard && !$0.archived && !$0.offBudget }
            .reduce(0) { $0 + accountBalance(b, $1.id) }
        br.held = advances(b).reduce(0) { $0 + $1.value }
        br.provisionsCarryRemaining = s.carryRemainingTotal
        let netBeforeProvisions = max(0, br.cashOnBudget - br.held)
        br.provisionsShortfall = max(0, br.provisionsCarryRemaining - netBeforeProvisions)

        // 2. Faturas em aberto e compromissos já descontados.
        br.openInvoices = activeCards.reduce(0) { $0 + $1.toPay }
        br.floor = envelopeFloor(b, calc, month, today: today, cards: activeCards)

        // 3. Rendas líquidas agendadas e fixos em conta ainda por cair no mês.
        var nextIn: String? = nil
        var schedIncome = 0
        for r in b.recs.values where r.tx.kind == .income && !isTheirs(r.tx) {
            if let acc = b.accounts[r.tx.acc], acc.offBudget { continue }
            var date: String? = r.next, i = 0
            while let d = date, Dates.month(d) <= month, i < 120 {
                let eff = Dates.businessDay(d)
                if Dates.month(d) == month && (d > today || r.ask) {
                    let net = max(0, r.tx.v - r.tx.tax)
                    schedIncome += net
                    if nextIn == nil || eff < nextIn! { nextIn = eff }
                }
                date = r.following(d); i += 1
            }
        }
        // Se não há mais renda neste mês, procura a próxima nos próximos 31 dias para mensagem de contexto.
        if nextIn == nil {
            let until = Dates.add(days: outlookDays, to: today)
            for r in b.recs.values where r.tx.kind == .income && !isTheirs(r.tx) {
                if let acc = b.accounts[r.tx.acc], acc.offBudget { continue }
                let eff = Dates.businessDay(r.next)
                if eff >= today && eff <= until {
                    if nextIn == nil || eff < nextIn! { nextIn = eff }
                }
            }
        }
        br.scheduledIncomeRemaining = schedIncome
        br.nextIncomeDate = nextIn

        var fixedCash = 0
        if month >= now {
            for r in b.recs.values where r.tx.kind == .expense && !b.isCard(r.tx.acc) {
                if let acc = b.accounts[r.tx.acc], acc.offBudget { continue }
                var date: String? = r.next, i = 0
                while let d = date, Dates.month(d) <= month, i < 120 {
                    if Dates.month(d) == month && (d > today || r.ask) {
                        fixedCash += r.tx.v - r.tx.share
                    }
                    date = r.following(d); i += 1
                }
            }
            let scheduledCats = Set(b.recs.values.filter { $0.tx.kind == .expense && !b.isCard($0.tx.acc) }.compactMap(\.tx.cat))
            for l in b.loanList where !scheduledCats.contains(l.cat) {
                let status = loanStatus(b, l)
                if status.left <= 0 || loanPaidThisMonth(b, l, month: month) { continue }
                let paidNow = loanPaidThisMonth(b, l, month: now)
                let offset = Dates.diff(now, month) - (paidNow ? 1 : 0)
                if offset >= 0 && offset < status.left {
                    fixedCash += l.parcel
                }
            }
        }
        br.fixedCashRemaining = fixedCash

        // 4. Retrato de caixa hoje e Sobra após faturas.
        let operationalCash = br.cashOnBudget - br.held - br.provisionsCarryRemaining
        br.cashAfterInvoicesToday = operationalCash - br.openInvoices
        br.sobraAposFaturas = br.cashAfterInvoicesToday + br.scheduledIncomeRemaining - br.fixedCashRemaining

        // 5. Compensação de Pix/cartão planejados (elimina o bug do "alvo móvel").
        var cashSpentByCat: [String: Int] = [:]
        var cardSpentInOpenBillsByCat: [String: Int] = [:]
        let openInvByCard = Dictionary(uniqueKeysWithValues: activeCards.map { ($0.id, $0.next.inv) })
        for t in b.tx.values where t.isPurchase {
            for l in expand(t, b.accounts) {
                if envelopeMonth(of: l, accounts: b.accounts) != month { continue }
                if !countsInEnvelopes(b, l.cat) || (l.n > 1 && Importer.isRefinanced(t.desc)) { continue }
                if l.isCard {
                    if let nextInv = openInvByCard[l.tx.acc], nextInv == month {
                        cardSpentInOpenBillsByCat[l.cat, default: 0] += l.own
                    }
                } else {
                    if let acc = b.accounts[l.tx.acc], acc.offBudget { continue }
                    cashSpentByCat[l.cat, default: 0] += l.own
                }
            }
        }

        // Quanto do gasto em conta e na fatura aberta já estava dentro do limite planejado do mês.
        var plannedCashFromMonth = 0
        var plannedCardFromMonth = 0
        var remainingUnassigned = max(0, s.unassigned)
        let allCats = Set(cashSpentByCat.keys).union(cardSpentInOpenBillsByCat.keys).sorted()
        for cat in allCats {
            let carry = s.carry[cat] ?? 0
            let limit = s.values[cat] ?? 0
            let cashSpent = max(0, cashSpentByCat[cat] ?? 0)
            let cardSpent = max(0, cardSpentInOpenBillsByCat[cat] ?? 0)
            let totalCatSpent = cashSpent + cardSpent
            if totalCatSpent <= 0 { continue }

            // Parte coberta pelo carry já compensou via `provisionsCarryRemaining`; aqui compensamos a parte do mês.
            let carryUsed = min(carry, totalCatSpent)
            let monthPart = totalCatSpent - carryUsed
            let allowedInMonth: Int
            if limit > 0 {
                allowedInMonth = min(limit, monthPart)
            } else if remainingUnassigned > 0 {
                let take = min(remainingUnassigned, monthPart)
                remainingUnassigned -= take
                allowedInMonth = take
            } else {
                allowedInMonth = 0
            }
            // Distribui `allowedInMonth` proporcionalmente (ou priorizando o que já saiu do caixa).
            let cashAfterCarry = max(0, cashSpent - min(carryUsed, cashSpent))
            let plannedCash = min(allowedInMonth, cashAfterCarry)
            let plannedCard = min(allowedInMonth - plannedCash, max(0, cardSpent - max(0, carryUsed - cashSpent)))
            plannedCashFromMonth += plannedCash
            plannedCardFromMonth += plannedCard
        }

        // Capacidade pelo caixa: invariante a Pix/débito dentro do plano e a pagamento de fatura; encolhe na hora em estouros ou quedas de saldo.
        let cashCapacity = operationalCash + br.scheduledIncomeRemaining - (br.openInvoices - plannedCardFromMonth) + plannedCashFromMonth

        // 6. Regra assimétrica de sobra: déficit aperta o teto; sobra positiva fica protegida como "Sobra para sair do float".
        let usual = usualIncomeForEnvelopes(b, calc, month)
        let floorIncome = b.settings.incomeFloor ?? 0
        br.incomeBase = floorIncome > 0 ? floorIncome : usual

        if br.incomeBase > 0 {
            let incomeCapacity = max(0, br.incomeBase - br.floor.offEnvelope)
            br.maxSafeCap = max(0, min(incomeCapacity, cashCapacity))
            br.floatSurplus = max(0, cashCapacity - incomeCapacity)
        } else {
            br.maxSafeCap = max(0, cashCapacity)
            br.floatSurplus = 0
        }

        br.allocatableMargin = max(0, br.maxSafeCap - br.floor.inEnvelope)
        br.planOverMax = s.total > 0 ? max(0, s.total - br.maxSafeCap) : 0
        br.containmentMode = br.floor.overdueInvoices > 0 || cashCapacity < 0
        br.readyForPots = br.incomeBase > 0
            && br.floor.overdueInvoices == 0
            && br.cashAfterInvoicesToday > (br.incomeBase / 10)

        // 7. Termômetro de saída do float.
        let cashForBills = max(0, operationalCash)
        let covered = min(br.openInvoices, cashForBills)
        let missing = max(0, br.openInvoices - covered)
        let plannedTotal = s.total > 0 ? s.total : s.divided
        let monthlySurplus = br.incomeBase > 0 ? max(0, br.incomeBase - plannedTotal - br.floor.offEnvelope) : 0
        let monthsToExit: Int?
        if missing == 0 {
            monthsToExit = 0
        } else if monthlySurplus > 0 {
            monthsToExit = (missing + monthlySurplus - 1) / monthlySurplus
        } else {
            monthsToExit = nil
        }
        br.thermometer = FloatThermometer(
            billsTotal: br.openInvoices,
            cashAvailable: cashForBills,
            covered: covered,
            missing: missing,
            monthlySurplus: monthlySurplus,
            monthsToExit: monthsToExit
        )

        // 8. Guardrail 3: contas sem conferir há > 14 dias ou cartões com fatura fechada ainda sem conferir.
        let staleCutoff = Dates.add(days: -14, to: today)
        var stale: [String] = []
        for a in b.accountList where !a.archived && !a.offBudget {
            if a.isCard {
                if let st = activeCards.first(where: { $0.id == a.id }), st.next.status == .closed || st.rolled > 0 {
                    if a.checked == nil || a.checked! < st.next.close {
                        stale.append(a.id)
                    }
                }
            } else {
                let hasTx = b.tx.values.contains { $0.acc == a.id || $0.to == a.id }
                if hasTx && (a.checked == nil || a.checked! < staleCutoff) {
                    stale.append(a.id)
                }
            }
        }
        br.staleAccountIds = stale

        return br
    }

    /// Monta o retrato pré-calculado do mês para o formulário de gasto atualizar em O(1).
    public static func txImpactSnapshot(
        _ b: Budget,
        _ calc: Calc,
        for draft: Tx,
        original: Tx?,
        today: String,
        cards: [CardStatus]? = nil
    ) -> TxImpactSnapshot {
        let firstLine = expand(draft, b.accounts).first
        let targetMonth: String
        if let firstLine {
            targetMonth = envelopeMonth(of: firstLine, accounts: b.accounts)
        } else {
            targetMonth = Dates.month(draft.date)
        }
        let s = envelopes(b, targetMonth, today: today)
        let br = envelopeBridge(b, calc, targetMonth, today: today, summary: s, cards: cards)

        var oldCatSpent = 0
        var oldCash = 0
        var oldInv = 0
        if let original, original.isPurchase {
            for l in expand(original, b.accounts) {
                if envelopeMonth(of: l, accounts: b.accounts) == targetMonth {
                    if let cat = draft.cat, l.cat == cat { oldCatSpent += l.own }
                    if l.isCard {
                        oldInv += l.out
                    } else if b.accounts[l.tx.acc]?.offBudget != true {
                        oldCash += l.out
                    }
                }
            }
        }
        return TxImpactSnapshot(
            month: targetMonth,
            summary: s,
            bridge: br,
            oldCategorySpent: oldCatSpent,
            oldCashImpact: oldCash,
            oldInvoiceImpact: oldInv
        )
    }

    /// Avalia instantaneamente (O(1)) o Preview Duplo de um gasto sobre `snapshot`.
    public static func previewTxImpact(
        snapshot: TxImpactSnapshot,
        draft: Tx,
        accounts: [String: Account]
    ) -> TxImpactPreview {
        let acc = accounts[draft.acc]
        let isCard = acc?.isCard ?? false
        let isOffBudgetCash = !isCard && (acc?.offBudget ?? false)
        let sign = draft.kind == .refund ? -1 : 1
        let n = isCard ? max(1, draft.n) : 1
        let first = min(max(1, draft.first), n)
        let parcelAmounts = parcels(draft.v, n)
        let firstParcel = sign * (parcelAmounts.dropFirst(first - 1).first ?? draft.v)
        let ownFirst = firstParcel - (draft.share == 0 || draft.isSplit || n > 1 ? 0 : sign * draft.share)

        let envRem: Int?
        let envOver: Bool
        if let cat = draft.cat, !draft.isSplit, snapshot.summary.availableLimit(cat) > 0 {
            let after = snapshot.summary.remaining(cat) + snapshot.oldCategorySpent - ownFirst
            envRem = after
            envOver = after < 0
        } else {
            envRem = nil
            envOver = false
        }

        let cashAfter: Int?
        let sobraAfter: Int
        if isCard {
            cashAfter = nil
            // Apenas altera a Sobra após faturas deste ciclo se cair na fatura atual aberta.
            let cardDelta = firstParcel - snapshot.oldInvoiceImpact
            sobraAfter = snapshot.bridge.sobraAposFaturas - cardDelta
        } else if isOffBudgetCash {
            cashAfter = nil
            sobraAfter = snapshot.bridge.sobraAposFaturas
        } else {
            let cashDelta = firstParcel - snapshot.oldCashImpact
            cashAfter = snapshot.bridge.cashOnBudget - cashDelta
            sobraAfter = snapshot.bridge.sobraAposFaturas - cashDelta
        }

        let futureMonths = isCard && draft.kind == .expense ? max(0, n - first) : 0
        let futureParcel = futureMonths > 0 ? (parcelAmounts.last ?? 0) : 0

        return TxImpactPreview(
            envelopeRemaining: envRem,
            envelopeOver: envOver,
            cashTodayAfter: cashAfter,
            sobraAposFaturasAfter: sobraAfter,
            sobraNegative: sobraAfter < 0,
            futureMonthlyCommitted: futureParcel,
            futureMonthsCount: futureMonths
        )
    }

    /// Diagnóstico inicial não-destrutivo com 4 números (apenas sugere o modo; nunca altera configurações).
    public static func diagnoseMode(_ input: ModeDiagnosticInput) -> ModeDiagnosticResult {
        let surplus = input.cashToday + input.monthlyIncome - input.fixedCashBills - input.invoicesAndParcels
        if surplus < 0 {
            return ModeDiagnosticResult(
                suggested: .envelopesContainment,
                postInvoiceSurplus: surplus,
                title: "Envelopes (Contenção)",
                detail: "A fatura e os fixos passam do que entra neste mês. O Modo Envelopes ajusta o teto de novas compras sem travar seu cartão."
            )
        }
        if input.monthlyIncome > 0 && surplus * 10 <= input.monthlyIncome {
            return ModeDiagnosticResult(
                suggested: .envelopesConnected,
                postInvoiceSurplus: surplus,
                title: "Envelopes conectado ao caixa",
                detail: "Você consegue pagar tudo, mas sobra até 10% da renda depois da fatura. O Modo Envelopes acompanha seu caixa e ajuda a montar folga."
            )
        }
        return ModeDiagnosticResult(
            suggested: .potsOrEnvelopes,
            postInvoiceSurplus: surplus,
            title: "Modo Potes ou Envelopes",
            detail: "Você tem folga acima de 10% da renda depois das faturas. Pode escolher livremente o Modo Potes (dinheiro real) ou o Modo Envelopes."
        )
    }

    /// Pré-preenche os 4 números do diagnóstico a partir do orçamento atual.
    public static func prefillDiagnostic(_ b: Budget, _ calc: Calc, today: String) -> ModeDiagnosticInput {
        let m = Dates.month(today)
        let br = envelopeBridge(b, calc, m, today: today)
        return ModeDiagnosticInput(
            cashToday: br.cashOnBudget,
            monthlyIncome: br.incomeBase,
            fixedCashBills: br.floor.loansAndFixed,
            invoicesAndParcels: br.openInvoices
        )
    }
}
