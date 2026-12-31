// Previsão do Início: o que vence, com qual dinheiro dá para pagar e quanto falta. Só informa: não distribui nem muda o orçamento.
import Foundation

/// Uma conta, parcela ou fatura que vence no período.
public struct Bill: Equatable, Identifiable, Sendable {
    public var id: String
    /// Dia de pagar. O que já venceu fica com a data de hoje.
    public var date: String
    public var name: String
    public var amount: Int
    public var source: Reminder.Source
    /// Vencimento original, só do que já venceu.
    public var overdue: String?
    /// Dinheiro que já existe: o do próprio pote e o livre.
    public var ready = 0
    /// Dinheiro que ainda vai entrar no período.
    public var expected = 0
    /// Dia em que entra o que completa o valor; pode ser depois do vencimento.
    public var completeOn: String?
    public var missing: Int { amount - ready - expected }
    /// O dinheiro só completa depois do vencimento.
    public var isLate: Bool { completeOn.map { $0 > date } ?? false }
    public init(id: String, date: String, name: String, amount: Int, source: Reminder.Source, overdue: String? = nil) {
        self.id = id; self.date = date; self.name = name; self.amount = amount; self.source = source; self.overdue = overdue
    }
}

/// Dinheiro agendado para entrar.
public struct Inflow: Equatable, Identifiable, Sendable {
    public var id: String, date: String, name: String, value: Int, rec: String
    /// Dia em que o agendado é lançado; `date` é o dia útil.
    public var posted = ""
}

public struct Outlook: Equatable, Sendable {
    public var until: String
    public var bills: [Bill]
    public var inflows: [Inflow]
    /// O que sobra sem destino no fim do período.
    public var left: Int
    public var missing: Int { bills.reduce(0) { $0 + $1.missing } }
    public init(until: String, bills: [Bill] = [], inflows: [Inflow] = [], left: Int = 0) { self.until = until; self.bills = bills; self.inflows = inflows; self.left = left }
}

/// De onde vem o valor de uma fatura. As partes somam o total a pagar.
public struct InvoiceMakeup: Equatable, Sendable {
    /// Em aberto de faturas que já venceram.
    public var overdue = 0
    /// Parcelas de faturas parceladas (acordos).
    public var refinancing = 0
    /// Parcelas antigas de compras parceladas de outros meses.
    public var installments = 0
    /// Compras, encargos e ajustes novos desta fatura.
    public var new = 0
    /// Estornos e créditos, negativo.
    public var credits = 0
    /// O que já foi pago desta fatura, negativo.
    public var paid = 0
    /// Tudo o que já veio comprometido de ciclos anteriores (vencido + acordos + parcelas antigas).
    public var committed: Int { overdue + refinancing + installments }
    /// Total bruto de entradas da fatura antes de créditos e pagamentos.
    public var grossTotal: Int { overdue + refinancing + installments + new }
    /// Percentual da fatura já comprometido antes de novas compras (0 a 100).
    public var committedPercent: Int {
        if grossTotal <= 0 { return 0 }
        return min(100, max(0, Int((Double(committed) / Double(grossTotal) * 100).rounded())))
    }
    public var total: Int { overdue + refinancing + installments + new + credits + paid }
}

extension Engine {
    /// Um mês à frente: cada conta mensal e cada renda mensal aparecem ao menos uma vez.
    public static let outlookDays = 31

    /// Cada conta usa primeiro o dinheiro do próprio pote, depois o livre e, por fim, o que entrar, em ordem de data.
    /// O mesmo dinheiro nunca paga duas contas, e o que está em outros potes não é usado.
    /// Com `plan`, a previsão segue o que a pessoa planejou para o dinheiro que vai entrar: o que foi para os potes não paga contas.
    public static func outlook(_ b: Budget, _ calc: Calc, today: String, days: Int = outlookDays, plan: PlanStatus? = nil, pooled: Bool = false) -> Outlook {
        let last = Dates.add(days: days, to: today), month = Dates.month(today)
        var bills = self.bills(b, today: today, days: days)
        let inflows = self.inflows(b, today: today, days: days)

        // O estouro em dinheiro deste mês sai do livre no mês que vem.
        var cash = free(calc, month) - (calc.months[month]?.overCash ?? 0), coming = 0
        var own: [String: Int] = [:]
        // No modo Envelopes não há dinheiro separado por pote: usa o saldo das contas do orçamento,
        // menos o dinheiro de outras pessoas e o saldo acumulado das provisões seletivas.
        if pooled {
            let cashOnBudget = b.accountList
                .filter { !$0.isCard && !$0.archived && !$0.offBudget }
                .reduce(0) { $0 + accountBalance(b, $1.id) }
            let held = calc.months[month]?.held ?? 0
            let provisions = envelopeCarryRemaining(b, month)
            cash = cashOnBudget - held - provisions
        }
        func key(_ x: Bill) -> String? {
            switch x.source {
            case .invoice(let c): return cardKey(c)
            case .scheduled(let id): return b.recs[id].flatMap { $0.tx.isSplit ? nil : $0.tx.cat }
            case .loan(let id): return b.loans[id]?.cat
            }
        }
        for x in bills where !pooled { if let k = key(x) { own[k] = max(0, calc.envelope(month, k).avail) } }

        // O que outra pessoa adiantou só paga contas dela.
        var held: [String: Int] = [:]
        for a in advances(b) { held[person(a.who), default: 0] += a.value }

        // Dinheiro reservado pelo plano: o que já existe sai do livre, e o resto sai do que entrar no mês dele.
        var planned = Dictionary((plan?.items ?? []).map { ($0.key, $0.value) }, uniquingKeysWith: +)
        func isPlanned(_ x: Inflow) -> Bool { Dates.month(x.posted) == plan?.month && b.recs[x.rec].map { !isTheirs($0.tx) } == true }
        let total = plan?.total ?? 0
        var owed = min(total, inflows.filter(isPlanned).reduce(0) { $0 + $1.value })
        var saved = min(total - owed, max(0, cash)), arrived = 0
        cash -= saved
        /// Usa na conta o que o plano reservou para ela.
        func follow(_ i: Int) {
            guard let k = key(bills[i]), let want = planned[k], want > 0 else { return }
            let now = min(saved, want, bills[i].missing)
            saved -= now; bills[i].ready += now
            let later = min(arrived, want - now, bills[i].missing)
            arrived -= later; bills[i].expected += later
            planned[k] = want - now - later
        }

        var open: [Int] = [], i = 0, j = 0
        while i < bills.count || j < inflows.count {
            // No mesmo dia, o dinheiro entra antes de a conta sair.
            if j < inflows.count && (i == bills.count || inflows[j].date <= bills[i].date) {
                let hole = min(max(0, -cash), inflows[j].value)      // o que já está no vermelho é coberto antes
                let hold = isPlanned(inflows[j]) ? min(owed, inflows[j].value - hole) : 0
                cash += hole; owed -= hold; arrived += hold; coming += inflows[j].value - hole - hold
                for x in open {                             // o que ficou para trás vem primeiro
                    follow(x)
                    let v = min(coming, bills[x].missing)
                    bills[x].expected += v; coming -= v
                    if bills[x].missing == 0 { bills[x].completeOn = inflows[j].date }
                }
                open.removeAll { bills[$0].missing == 0 }
                j += 1
            } else {
                if case .scheduled(let id) = bills[i].source, let t = b.recs[id]?.tx, t.share > 0, let h = held[person(t.who)] {
                    let v = min(h, t.share)
                    bills[i].ready = v; held[person(t.who)] = h - v
                }
                if let k = key(bills[i]) {
                    let v = min(own[k] ?? 0, bills[i].missing)
                    bills[i].ready += v; own[k, default: 0] -= v
                }
                follow(i)
                let have = min(max(0, cash), bills[i].missing)
                cash -= have; bills[i].ready += have
                let v = min(coming, bills[i].missing)
                coming -= v; bills[i].expected += v
                if bills[i].missing > 0 { open.append(i) } else if bills[i].expected > 0 { bills[i].completeOn = inflows[j - 1].date }
                i += 1
            }
        }
        return Outlook(until: last, bills: bills, inflows: inflows, left: max(0, cash) + coming)
    }

    /// O que vence no período, com o que já venceu e não foi pago em primeiro lugar.
    private static func bills(_ b: Budget, today: String, days: Int) -> [Bill] {
        var out: [Bill] = [], rolled: [String: Int] = [:]
        for card in b.accountList where card.isCard && !card.archived {
            let r = invoices(b, card.id, today: today)
            guard r.rolled > 0, let first = r.list.first(where: \.late) else { continue }
            rolled[card.id] = r.rolled
            out.append(Bill(id: "vencida-\(card.id)", date: today, name: "Fatura \(card.name)", amount: r.rolled, source: .invoice(card: card.id), overdue: first.due))
        }
        for r in reminders(b, today: today, days: days) {
            var amount = r.amount
            if case .invoice(let c) = r.source { amount -= rolled.removeValue(forKey: c) ?? 0 }      // a vencida já tem a sua linha
            if amount > 0 { out.append(Bill(id: r.id, date: r.due, name: r.name, amount: amount, source: r.source)) }
        }
        for r in pendingConfirmations(b, today: today, includePostponed: true) where r.tx.kind == .expense && !b.isCard(r.tx.acc) && Dates.businessDay(r.next) < today {
            let name = r.tx.desc.isEmpty ? r.tx.cat.flatMap { b.cats[$0]?.name } ?? "Conta agendada" : r.tx.desc
            out.append(Bill(id: "agendado-\(r.id)-\(r.next)", date: today, name: name, amount: r.tx.v, source: .scheduled(r.id), overdue: r.next))
        }
        let scheduled = Set(b.recs.values.filter { $0.tx.kind == .expense && !b.isCard($0.tx.acc) }.compactMap(\.tx.cat)), month = Dates.month(today)
        for l in b.loanList where !scheduled.contains(l.cat) && loanStatus(b, l).left > 0 && !loanPaidThisMonth(b, l, month: month) {
            let due = Dates.businessDay(Dates.dayIn(month, max(1, l.day)))
            if due < today && due >= l.since { out.append(Bill(id: "emprestimo-\(l.id)-\(month)", date: today, name: l.name, amount: l.parcel, source: .loan(l.id), overdue: due)) }
        }
        return out.sorted { ($0.date, $0.overdue ?? "9", $0.id) < ($1.date, $1.overdue ?? "9", $1.id) }
    }

    /// Separa o que é dívida/compromisso de antes do que é compra nova na fatura atual.
    public static func makeup(_ c: CardStatus) -> InvoiceMakeup {
        var m = InvoiceMakeup(overdue: c.rolled)
        if c.next.open == 0 && c.next.paid == 0 && c.next.total <= 0 { return m }        // fatura vazia ou só com crédito
        for l in c.next.items {
            if l.out < 0 { m.credits += l.out }
            else if l.tx.cat == "par" || (l.n > 1 && Importer.isRefinanced(l.tx.desc)) { m.refinancing += l.out }
            else if l.k > 1 { m.installments += l.out }
            else { m.new += l.out }
        }
        m.paid = -c.next.paid
        return m
    }
}
