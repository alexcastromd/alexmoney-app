// Motor de cálculo. Funções puras, sem tela e sem rede. Todo valor é inteiro, em centavos.
// Mesmas regras de app/engine.js, explicadas em docs/REGRAS.md.
import Foundation

public let noCategory = "_"                                          // pseudocategoria "Sem pote"
public func cardKey(_ id: String) -> String { "card:" + id }         // pote de pagamento de um cartão
public func cardId(_ key: String) -> String? { key.hasPrefix("card:") ? String(key.dropFirst(5)) : nil }

/// Uma parcela de um lançamento, com o seu mês de orçamento e a sua fatura.
public struct Line: Identifiable, Sendable {
    public var tx: Tx
    public var cat: String
    public var isCard: Bool
    public var out: Int
    public var month: String
    public var date: String
    public var inv: String?
    public var k: Int
    public var n: Int
    public var part: Int
    public var id: String { "\(tx.id)/\(part)/\(k)" }
}

public struct Envelope: Sendable {
    /// `miss`: parte da compra que o pote não cobriu.
    public struct CardOut: Sendable { public var acc: String; public var v: Int; public var miss = 0 }
    public var carry = 0, assigned = 0, inflow = 0, cashOut = 0
    public var cardOut: [CardOut] = []
    public var spent = 0, avail = 0, overCash = 0, overCard = 0
    public var funded = 0, paid = 0
    public init() {}
}

public struct MonthResult: Sendable {
    public var month: String
    public var cats: [String: Envelope]
    public var income: Int, earned: Int, assigned: Int
    public var rta: Int, overCash: Int, overCard: Int, cash: Int
}

public struct Calc: Sendable {
    public var months: [String: MonthResult] = [:]
    public var start = "", until = ""
    public init() {}
    public func envelope(_ m: String, _ key: String) -> Envelope { months[m]?.cats[key] ?? Envelope() }
}

/// Resumo do mês. `missing` é o que Distribuir daria com dinheiro de sobra.
public struct MonthSummary: Sendable { public var goals = 0, missing = 0, assigned = 0, spent = 0
    /// O que já foi distribuído nos meses seguintes.
    public var ahead: [Allocation] = []
    public init() {}
}

/// `need`: quanto ainda falta distribuir. `ask`: quanto a meta pede no mês, já tendo recebido ou não.
public struct Need: Sendable { public var need: Int; public var due: String?; public var ask: Int
    /// Quanto já saiu do pote no período de uma meta com data (pode ter sido para outra coisa).
    public var used = 0
}

public enum InvoiceStatus: Sendable { case open, closed, late, past, future }

public struct Invoice: Identifiable, Sendable {
    public var inv: String
    public var close: String, due: String
    public var total = 0, paid = 0, open = 0
    public var late = false
    public var status: InvoiceStatus = .future
    public var items: [Line] = []
    public var id: String { inv }
    public init(inv: String, close: String, due: String) { self.inv = inv; self.close = close; self.due = due }
}

public struct Invoices: Sendable { public var list: [Invoice]; public var rolled: Int; public var credit: Int }

public struct CardStatus: Identifiable, Sendable {
    public var card: Account
    public var list: [Invoice]
    public var next: Invoice
    public var rolled: Int, toPay: Int, set: Int, missing: Int, bare: Int, owed: Int, future: Int, spare: Int
    public var id: String { card.id }
}

public enum AssignMode: String, CaseIterable, Sendable { case need, last, spent, avg, zero }

public struct Report: Sendable {
    public struct Flow: Identifiable, Sendable { public var month: String; public var income: Int; public var out: Int; public var id: String { month } }
    public var cats: [String: Int]
    public var flow: [Flow]
    public var total: Int { cats.values.reduce(0, +) }
}

public enum Engine {
    // ---------- cartão ----------
    /// Mês de vencimento da fatura em que uma compra cai. Compra no dia do fechamento já vai para a próxima.
    public static func invoiceOf(_ card: Account, _ date: String) -> String {
        let m = Dates.month(date), closing = date < Dates.dayIn(m, card.close) ? m : Dates.add(m, 1)
        return card.due > card.close ? closing : Dates.add(closing, 1)
    }
    public static func dueDate(_ card: Account, _ inv: String) -> String { Dates.dayIn(inv, card.due) }
    public static func closeDate(_ card: Account, _ inv: String) -> String { Dates.dayIn(card.due > card.close ? inv : Dates.add(inv, -1), card.close) }

    /// Divide o total em n parcelas; os centavos que sobram ficam na primeira.
    public static func parcels(_ total: Int, _ n: Int) -> [Int] {
        let n = max(1, n), base = floorDiv(total, n)
        return (0..<n).map { $0 == 0 ? total - base * (n - 1) : base }
    }

    /// Um gasto (ou estorno) vira uma linha por parcela, cada uma com seu mês de orçamento e sua fatura.
    public static func expand(_ tx: Tx, _ accounts: [String: Account]) -> [Line] {
        let sign = tx.kind == .refund ? -1 : 1
        let card = accounts[tx.acc].flatMap { $0.isCard ? $0 : nil }
        let n = card == nil ? 1 : max(1, tx.n), first = min(max(1, tx.first), n)
        let m0 = Dates.month(tx.date), inv0 = card.map { tx.inv ?? invoiceOf($0, tx.date) }
        // Compra dividida: cada parte tem a sua categoria e as suas parcelas.
        let parts = tx.parts
        // Estorno de compra parcelada: `first` = parcelas que já caíram. Elas voltam agora; as outras anulam, mês a mês,
        // as parcelas que ainda viriam. O crédito entra inteiro em uma fatura só.
        if sign < 0 && n > 1 {
            return parts.enumerated().flatMap { p, part in
                let all = parcels(part.v, n), back = [all.prefix(first).reduce(0, +)] + all.dropFirst(first)
                return back.enumerated().map { i, v in
                    let m = Dates.add(m0, i)
                    return Line(tx: tx, cat: part.cat ?? noCategory, isCard: true, out: -v, month: m,
                                date: i == 0 ? tx.date : Dates.dayIn(m, Dates.day(tx.date)), inv: inv0, k: first + i, n: n, part: p)
                }
            }
        }
        return parts.enumerated().flatMap { p, part in
            parcels(part.v, n).dropFirst(first - 1).enumerated().map { i, v in
                let m = Dates.add(m0, i)
                return Line(tx: tx, cat: part.cat ?? noCategory, isCard: card != nil, out: sign * v, month: m,
                            date: i == 0 ? tx.date : Dates.dayIn(m, Dates.day(tx.date)), inv: inv0.map { Dates.add($0, i) }, k: first + i, n: n, part: p)
            }
        }
    }

    /// Rascunho do estorno total de uma compra, já com as parcelas que caíram até hoje.
    public static func refund(of t: Tx, _ accounts: [String: Account], today: String) -> Tx {
        let lines = expand(t, accounts), n = lines.first.map { $0.n - $0.k + 1 } ?? 1
        let sizes = t.parts.indices.map { p in lines.reduce(0) { $0 + ($1.part == p ? $1.out : 0) } }
        return Tx(kind: .refund, acc: t.acc, cat: t.cat, v: sizes.reduce(0, +), date: today, desc: t.desc.isEmpty ? "Estorno" : "Estorno \(t.desc)", n: n,
                  first: min(n, max(1, Dates.diff(Dates.month(t.date), Dates.month(today)) + 1)), split: t.isSplit ? t.parts.enumerated().map { SplitPart(cat: $1.cat, v: sizes[$0]) } : nil)
    }

    // ---------- orçamento ----------
    /// Calcula todos os meses, do primeiro lançamento até `until`.
    public static func compute(_ b: Budget, until: String) -> Calc {
        let accounts = b.accounts, txs = b.txList
        let cards = b.accountList.filter(\.isCard).map(\.id)
        var lines: [String: [Line]] = [:], byMonth: [String: [Tx]] = [:]
        for t in txs {
            byMonth[Dates.month(t.date), default: []].append(t)
            if t.isPurchase { for l in expand(t, accounts) { lines[l.month, default: []].append(l) } }
        }
        let assignedMonths = b.assigned.filter { $0.value.values.contains { $0 != 0 } }.keys
        let start = min(until, txs.first.map { Dates.month($0.date) } ?? until, assignedMonths.min() ?? until)

        var calc = Calc()
        calc.start = start; calc.until = until
        var carry: [String: Int] = [:], rta = 0, lost = 0, cash = 0, m = start
        while m <= until {
            var cats: [String: Envelope] = [:]
            for (id, v) in carry { cats[id, default: Envelope()].carry = v }
            for c in cards where cats[cardKey(c)] == nil { cats[cardKey(c)] = Envelope() }
            var income = 0, earned = 0, total = 0
            for (id, v) in b.assigned[m] ?? [:] where v != 0 { cats[id, default: Envelope()].assigned = v; total += v }

            var pay: [String: Int] = [:]
            for t in byMonth[m] ?? [] {
                let isCard = accounts[t.acc]?.isCard ?? false
                switch t.kind {
                case .income:
                    // A fatia de imposto da PJ entra direto no pote de impostos; só o resto fica livre.
                    var tax = 0
                    if let k = t.taxCat, t.tax != 0 { tax = t.tax; cats[k, default: Envelope()].inflow += tax }
                    income += t.v - tax; earned += t.v - tax; cash += t.v
                case .start, .adjust:
                    if !isCard { income += t.v; cash += t.v }
                case .transfer:
                    if let to = t.to, accounts[to]?.isCard == true { pay[to, default: 0] += t.v; cash -= t.v }
                case .expense, .refund: break
                }
            }
            for l in lines[m] ?? [] {
                var c = cats[l.cat] ?? Envelope()
                if l.isCard {
                    if let i = c.cardOut.firstIndex(where: { $0.acc == l.tx.acc }) { c.cardOut[i].v += l.out } else { c.cardOut.append(.init(acc: l.tx.acc, v: l.out)) }
                } else { c.cashOut += l.out; cash -= l.out }
                cats[l.cat] = c
            }

            var funded: [String: Int] = [:]
            for (id, env) in cats where cardId(id) == nil {
                var c = env
                c.spent = c.cashOut + c.cardOut.reduce(0) { $0 + $1.v }
                c.avail = c.carry + c.assigned + c.inflow - c.spent
                // Dinheiro cobre primeiro o que já saiu da conta; o que falta fica no crédito, até o total gasto no cartão.
                c.overCard = min(max(0, -c.avail), c.cardOut.reduce(0) { $0 + max(0, $1.v) })
                c.overCash = max(0, -c.avail) - c.overCard
                var gap = c.overCard
                for i in c.cardOut.indices.reversed() {  // o cartão usado por último fica descoberto primeiro
                    let o = c.cardOut[i], miss = min(gap, max(0, o.v))
                    gap -= miss; c.cardOut[i].miss = miss
                    funded[o.acc, default: 0] += o.v - miss
                }
                cats[id] = c
            }
            for id in cards {
                var p = cats[cardKey(id)] ?? Envelope()
                p.funded = funded[id] ?? 0; p.paid = pay[id] ?? 0; p.spent = p.paid
                p.avail = p.carry + p.assigned + p.funded - p.paid
                p.overCash = max(0, -p.avail)
                cats[cardKey(id)] = p
            }

            rta += income - total - lost
            lost = 0; carry = [:]
            var overCard = 0
            for (id, c) in cats {
                lost += c.overCash; overCard += c.overCard
                if c.avail > 0 { carry[id] = c.avail }
            }
            calc.months[m] = MonthResult(month: m, cats: cats, income: income, earned: earned, assigned: total, rta: rta, overCash: lost, overCard: overCard, cash: cash)
            m = Dates.add(m, 1)
        }
        return calc
    }

    /// "Livre para distribuir" no mês: desconta o que já foi distribuído em meses futuros
    /// sem renda desses mesmos meses para bancar.
    public static func free(_ calc: Calc, _ m: String) -> Int {
        guard let here = calc.months[m] else { return 0 }
        var run = 0, worst = 0, k = Dates.add(m, 1)
        while k <= calc.until {
            if let x = calc.months[k] { run += x.assigned - x.income }
            worst = max(worst, run)
            k = Dates.add(k, 1)
        }
        return here.rta - worst
    }

    /// Quanto faltará no mês seguinte por causa dos estouros de `m`, mesmo que hoje o livre pareça bastar.
    public static func shortfall(_ calc: Calc, _ m: String) -> Int {
        guard let here = calc.months[m], here.overCash > 0 else { return 0 }
        var run = here.overCash, worst = 0, k = Dates.add(m, 1)
        while k <= calc.until {
            if let x = calc.months[k] { run += x.assigned - x.income }
            worst = max(worst, run)
            k = Dates.add(k, 1)
        }
        return max(0, worst - here.rta) - max(0, -free(calc, m))
    }

    // ---------- metas ----------
    /// need = quanto ainda falta distribuir neste mês.
    /// Em mês futuro (depois de `current`), a sobra de agora não conta: ela ainda pode ser gasta.
    /// `coming`: gastos agendados que ainda vão cair neste mês.
    public static func targetNeed(_ cat: Pot, _ calc: Calc, _ m: String, current: String? = nil, coming: Int = 0) -> Need {
        let current = current ?? m, row = calc.envelope(m, cat.id), over = max(0, coming - row.avail)
        guard let t = cat.target, cat.snooze != m, m >= (t.since ?? m) else { return Need(need: over, due: nil, ask: 0) }
        var need = 0, due: String?, ask = t.v, used = 0
        switch t.t {
        case .month: need = t.v - row.assigned
        case .refill:
            ask = max(0, t.v - (m > current ? 0 : row.carry)); need = ask - row.assigned
        case .by:
            ask = 0
            guard var d = t.by else { break }
            if let rep = t.rep, rep > 0 { while d < m { d = Dates.add(d, rep) } }
            due = d
            if d >= m {
                // Conta o que foi distribuído no período, não o saldo: pagar o IPVA em 3 vezes não reabre a meta.
                let since = t.since ?? m, begin = t.rep.map { max(since, Dates.add(d, 1 - $0)) } ?? since
                var got = begin > current ? 0 : calc.envelope(begin, cat.id).carry, k = begin
                while k < m { got += calc.envelope(k, cat.id).assigned; k = Dates.add(k, 1) }
                k = begin
                while k <= m { used += calc.envelope(k, cat.id).spent; k = Dates.add(k, 1) }
                if t.bal && begin <= current { got = row.carry }      // olha o saldo: o que saiu volta a ser pedido
                let left = Dates.diff(m, d) + 1
                ask = (max(0, t.v - got) + left - 1) / left
                need = ask - row.assigned
            }
        }
        return Need(need: max(0, need, over), due: due, ask: ask, used: t.bal ? 0 : max(0, used))
    }

    /// Total das metas, o que falta, distribuído, gasto e o que já foi distribuído nos meses seguintes.
    public static func summary(_ b: Budget, _ calc: Calc, _ m: String, today: String) -> MonthSummary {
        let now = Dates.month(today), soon = upcoming(b, m, today: today)
        var r = MonthSummary(), miss: [String: Int] = [:]
        for c in b.catList where !c.hidden {
            let n = targetNeed(c, calc, m, current: now, coming: soon[c.id] ?? 0)
            r.goals += n.ask; r.missing += n.need
            for o in calc.envelope(m, c.id).cardOut { miss[o.acc, default: 0] += o.miss }
        }
        // Cobrir o pote já separa o dinheiro da fatura: esse pedaço não conta duas vezes.
        if m == now {
            for a in b.accountList where a.isCard && !a.archived { r.missing += max(0, (cardStatus(b, calc, a.id, today: today)?.bare ?? 0) - (miss[a.id] ?? 0)) }
        }
        for (id, c) in calc.months[m]?.cats ?? [:] where cardId(id) == nil { r.spent += c.spent }
        r.assigned = calc.months[m]?.assigned ?? 0
        var k = Dates.add(m, 1)
        while k <= calc.until {
            if let v = calc.months[k]?.assigned, v != 0 { r.ahead.append(Allocation(k, v)) }
            k = Dates.add(k, 1)
        }
        return r
    }

    // ---------- faturas ----------
    public static func invoices(_ b: Budget, _ cardId: String, today: String) -> Invoices {
        guard let card = b.accounts[cardId] else { return Invoices(list: [], rolled: 0, credit: 0) }
        var map: [String: Invoice] = [:], pool = 0
        func add(_ inv: String, _ l: Line?) {
            var i = map[inv] ?? Invoice(inv: inv, close: closeDate(card, inv), due: dueDate(card, inv))
            if let l { i.total += l.out; i.items.append(l) }
            map[inv] = i
        }
        for t in b.txList {
            if t.acc == cardId && t.kind == .refund {        // uma linha por parte, com o crédito inteiro
                for (p, x) in t.parts.enumerated() {
                    let inv = t.inv ?? invoiceOf(card, t.date)
                    add(inv, Line(tx: t, cat: x.cat ?? noCategory, isCard: true, out: -x.v, month: Dates.month(t.date), date: t.date, inv: inv, k: 1, n: 1, part: p))
                }
            } else if t.acc == cardId && t.isPurchase {
                for l in expand(t, b.accounts) { add(l.inv ?? invoiceOf(card, l.date), l) }
            } else if t.acc == cardId && (t.kind == .start || t.kind == .adjust) {
                let inv = t.inv ?? invoiceOf(card, t.date)
                add(inv, Line(tx: t, cat: noCategory, isCard: true, out: t.v, month: Dates.month(t.date), date: t.date, inv: inv, k: 1, n: 1, part: 0))
            } else if t.kind == .transfer && t.to == cardId { pool += t.v }
        }
        let open = invoiceOf(card, today)
        add(open, nil)                                       // a fatura aberta sempre aparece
        var all = map.values.sorted { $0.inv < $1.inv }, rolled = 0
        for i in all where i.total < 0 { pool -= i.total }   // fatura negativa vira crédito
        for x in all.indices {                               // pagamentos quitam sempre a fatura mais antiga primeiro
            var i = all[x]
            let owed = max(0, i.total)
            i.paid = min(pool, owed); pool -= i.paid; i.open = owed - i.paid
            i.late = i.due < today && i.open > 0
            if i.late { rolled += i.open }
            i.status = i.due < today ? (i.open > 0 ? .late : .past) : today < i.close ? (i.inv == open ? .open : .future) : .closed
            all[x] = i
        }
        return Invoices(list: all, rolled: rolled, credit: pool)
    }

    /// Situação de um cartão hoje: próxima fatura a pagar, quanto já está separado e quanto falta.
    public static func cardStatus(_ b: Budget, _ calc: Calc, _ id: String, today: String) -> CardStatus? {
        guard let card = b.accounts[id], card.isCard else { return nil }
        let r = invoices(b, id, today: today), month = Dates.month(today), set = calc.envelope(month, cardKey(id)).avail
        let coming = r.list.filter { $0.due >= today }
        guard let next = coming.first(where: { $0.open > 0 }) ?? coming.first(where: { $0.status == .open }) ?? coming.first ?? r.list.last else { return nil }
        let toPay = next.open + r.rolled, limit = invoiceOf(card, today)
        // Dívida lançada: tudo até a fatura aberta. Parcelas de faturas futuras ficam em `future`.
        let owed = r.list.filter { $0.inv <= limit }.reduce(0) { $0 + $1.open } - r.credit
        let future = r.list.filter { $0.inv > limit }.reduce(0) { $0 + $1.open }
        // Sobra: reserva maior que tudo o que já entrou no orçamento até este mês (ex.: depois de um estorno).
        var booked = 0
        for t in b.tx.values {
            if t.kind == .transfer { if t.to == id { booked -= t.v } }
            else if t.acc != id { continue }
            else if t.isPurchase { for l in expand(t, b.accounts) where l.month <= month { booked += l.out } }
            else if Dates.month(t.date) <= month { booked += t.v }
        }
        // missing: falta para a próxima fatura. bare: falta para toda a dívida que já entrou no orçamento.
        let missing = max(0, toPay - set)
        return CardStatus(card: card, list: r.list, next: next, rolled: r.rolled, toPay: toPay, set: set, missing: missing, bare: max(missing, booked - set),
                          owed: owed, future: future, spare: max(0, set - max(0, booked)))
    }

    /// Quanto um lançamento muda o saldo de uma conta.
    public static func effect(_ t: Tx, on acc: String) -> Int {
        (t.acc == acc ? (t.kind == .expense || t.kind == .transfer ? -t.v : t.v) : 0) + (t.to == acc ? t.v : 0)
    }
    public static func accountBalance(_ b: Budget, _ acc: String) -> Int { b.tx.values.reduce(0) { $0 + effect($1, on: acc) } }
    public static func clearedBalance(_ b: Budget, _ acc: String) -> Int {
        b.tx.values.reduce(0) { $0 + ($1.clr || $1.kind == .start || $1.kind == .adjust ? effect($1, on: acc) : 0) }
    }

    // ---------- empréstimos ----------
    /// Parcelas pagas: soma o que saiu do pote em cada mês e divide pelo valor da parcela, arredondando.
    /// Assim, um pagamento pequeno não vale uma parcela, e juros ou desconto de poucos reais não atrapalham.
    public static func loanPaid(_ b: Budget, _ loan: Loan) -> Int {
        if loan.parcel <= 0 { return 0 }
        var by: [String: Int] = [:]
        for t in b.tx.values where t.isPurchase && t.date >= loan.since {
            for p in t.parts where p.cat == loan.cat { by[Dates.month(t.date), default: 0] += t.kind == .refund ? -p.v : p.v }
        }
        return by.values.reduce(0) { $0 + (2 * max(0, $1) + loan.parcel) / (2 * loan.parcel) }
    }
    /// Saldo devedor estimado pelas parcelas que faltam (tabela Price).
    public static func loanStatus(_ b: Budget, _ loan: Loan) -> (left: Int, balance: Int) {
        let left = max(0, loan.left - loanPaid(b, loan)), r = loan.rate / 100, p = Double(loan.parcel)
        return (left, Int((r > 0 ? p * (1 - pow(1 + r, Double(-left))) / r : p * Double(left)).rounded()))
    }

    // ---------- sugestões ----------
    /// De onde tirar para cobrir um estouro: o maior saldo entre potes sem compromisso marcado.
    public static func coverSource(_ b: Budget, _ calc: Calc, _ m: String, _ key: String) -> Pot? {
        let locked = Set([key] + [b.settings.taxCat].compactMap { $0 } + b.loans.values.map(\.cat))
        func spare(_ c: Pot) -> Int { calc.envelope(m, c.id).avail }
        return b.catList.filter { !locked.contains($0.id) && $0.target?.t != .by && spare($0) > 0 }.max { spare($0) < spare($1) }
    }

    /// Distribui o dinheiro livre por prioridade. Devolve o que somar em cada pote, sem mudar o orçamento.
    public static func autoAssign(_ b: Budget, _ m: String, today: String, until: String? = nil) -> [Allocation] {
        let until = until ?? Dates.add(m, 12), now = Dates.month(today), soon = upcoming(b, m, today: today)
        var s = b, plan: [Allocation] = [], calc = compute(s, until: until)
        func give(_ key: String, _ want: Int) {
            let v = min(want, free(calc, m))
            if v <= 0 { return }
            s.assign(m, key, (s.assigned[m]?[key] ?? 0) + v)
            if let i = plan.firstIndex(where: { $0.key == key }) { plan[i].value += v } else { plan.append(Allocation(key, v)) }
            calc = compute(s, until: until)
        }
        let cats = b.catList.filter { !$0.hidden }
        for c in cats { give(c.id, -calc.envelope(m, c.id).avail) }                             // 1. estouros
        if m == now {                                                                          // 2. faturas, pelo vencimento
            let cs = b.accountList.filter { $0.isCard && !$0.archived }.compactMap { cardStatus(s, calc, $0.id, today: today) }
            for c in cs.sorted(by: { $0.next.due < $1.next.due }) { give(cardKey(c.id), cardStatus(s, calc, c.id, today: today)?.missing ?? 0) }
        }
        let loans = Set(b.loans.values.map(\.cat))                                              // 3. empréstimos, metas com data, mensais
        let ranked = cats.enumerated().map { i, c in
            (c: c, rank: loans.contains(c.id) ? 0 : c.target?.t == .by ? 1 : 2, due: targetNeed(c, calc, m, current: now).due ?? "9", i: i)
        }.sorted { ($0.rank, $0.due, $0.i) < ($1.rank, $1.due, $1.i) }
        for x in ranked { give(x.c.id, targetNeed(x.c, calc, m, current: now, coming: soon[x.c.id] ?? 0).need) }
        if m == now { for a in b.accountList where a.isCard && !a.archived { give(cardKey(a.id), cardStatus(s, calc, a.id, today: today)?.bare ?? 0) } }   // 4. resto da dívida
        return plan
    }

    /// Outras formas de distribuir. Devolve diferenças a aplicar; pode passar do livre, a tela avisa.
    public static func assignLike(_ b: Budget, _ calc: Calc, _ m: String, _ mode: AssignMode) -> [Allocation] {
        let keys = b.catList.filter { !$0.hidden }.map(\.id) + b.accountList.filter { $0.isCard && !$0.archived }.map { cardKey($0.id) }
        let past = (1...3).map { Dates.add(m, -$0) }, had = past.filter { calc.months[$0] != nil }
        return keys.compactMap { k in
            if cardId(k) != nil && mode != .last && mode != .zero { return nil }
            var want = 0
            switch mode {
            case .last: want = calc.envelope(past[0], k).assigned
            case .spent: want = max(0, calc.envelope(past[0], k).spent)
            case .avg:
                if !had.isEmpty { want = max(0, Int((Double(had.reduce(0) { $0 + calc.envelope($1, k).spent }) / Double(had.count)).rounded())) }
            case .zero, .need: break
            }
            let now = calc.envelope(m, k).assigned
            return want == now ? nil : Allocation(k, want - now)
        }
    }

    // ---------- agendados ----------
    /// `.once` é um lançamento com data futura: entra uma vez e sai da lista.
    public static func nextDate(_ freq: Frequency, day: Int? = nil, after date: String) -> String? {
        if freq == .once { return nil }
        if freq == .week { return Dates.add(days: 7, to: date) }
        return Dates.dayIn(Dates.add(Dates.month(date), freq == .year ? 12 : 1), day ?? Dates.day(date))
    }
    /// Lança as ocorrências que já venceram. O id é fixo por data, igual ao da versão web, para nunca duplicar.
    @discardableResult
    public static func postDue(_ b: inout Budget, today: String) -> Int {
        var count = 0
        for r in b.recList where r.next <= today {
            var date: String? = r.next, k = 0
            while let d = date, d <= today, k < 60 {
                var t = r.tx
                t.id = "r-\(r.id)-\(d)"; t.date = d
                b.put(t)
                date = nextDate(r.freq, day: r.day, after: d); k += 1
            }
            if let date { b.recs[r.id]?.next = date } else { b.recs[r.id] = nil }
            count += k
        }
        return count
    }
    public static func upcoming(_ b: Budget, _ m: String, today: String) -> [String: Int] {
        var out: [String: Int] = [:]
        for r in b.recs.values where r.tx.kind == .expense {
            var date: String? = r.next, i = 0
            while let d = date, Dates.month(d) <= m, i < 400 {
                var t = r.tx
                t.date = d
                if d > today { for l in expand(t, b.accounts) where l.month == m && l.cat != noCategory { out[l.cat, default: 0] += l.out } }
                date = nextDate(r.freq, day: r.day, after: d); i += 1
            }
        }
        return out
    }

    // ---------- relatórios ----------
    /// Idade do dinheiro: média de dias entre a entrada do dinheiro e as 10 últimas saídas em que ele foi usado.
    public static func moneyAge(_ b: Budget) -> Int? {
        var ins: [(d: Int, v: Int)] = [], head = 0, ages: [Double] = []
        for t in b.txList {
            let flow = t.kind == .transfer ? (b.isCard(t.to) ? -t.v : 0) : b.isCard(t.acc) ? 0 : t.kind == .expense ? -t.v : t.v
            let day = Dates.number(t.date)
            if flow > 0 { ins.append((day, flow)) }
            if flow < 0 {
                var left = -flow, sum = 0
                while left > 0 && head < ins.count {
                    let use = min(left, ins[head].v)
                    sum += use * (day - ins[head].d); ins[head].v -= use; left -= use
                    if ins[head].v == 0 { head += 1 }
                }
                if -flow - left > 0 { ages.append(Double(sum) / Double(-flow - left)) }
            }
        }
        let last = ages.suffix(10)
        return last.isEmpty ? nil : Int((last.reduce(0, +) / Double(last.count)).rounded())
    }

    /// Gasto por categoria e renda × gasto nos meses pedidos.
    public static func report(_ calc: Calc, _ months: [String]) -> Report {
        var r = Report(cats: [:], flow: [])
        for m in months {
            var out = 0, tax = 0
            for (id, c) in calc.months[m]?.cats ?? [:] {
                tax += c.inflow
                if cardId(id) == nil && c.spent != 0 { r.cats[id, default: 0] += c.spent; out += c.spent }
            }
            r.flow.append(.init(month: m, income: (calc.months[m]?.earned ?? 0) + tax, out: out))
        }
        return r
    }

    /// "100+50", "+50" (soma ao atual) e "-20" (tira do atual).
    public static func mathAmount(_ text: String, current: Int) -> Int? {
        let s = Rx.math.space.replace(text, "")
        if s.isEmpty { return 0 }
        let parts = Rx.math.part.all(s).map(\.text)
        if parts.isEmpty || parts.joined() != s { return nil }
        let rel = s.hasPrefix("+") || (s.hasPrefix("-") && current >= 0)
        var v = rel ? Double(current) : 0, term = 0.0      // × e ÷ vêm antes de + e −
        for p in parts {
            let op = "+-*/".contains(p.first!) ? p.first! : "+"
            guard let n = Importer.money("+-*/".contains(p.first!) ? String(p.dropFirst()) : p).map(Double.init), !(op == "/" && n == 0) else { return nil }
            switch op {
            case "+": v += term; term = n
            case "-": v += term; term = -n
            case "*": term = term * n / 100
            default: term = term * 100 / n
            }
        }
        v += term
        return abs(v) <= Double(maxAmount) ? Int((v + 0.5).rounded(.down)) : nil
    }
}
