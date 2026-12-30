// Motor de cálculo. Funções puras, sem tela e sem rede. Todo valor é inteiro, em centavos.
// Mesmas regras de app/engine.js, explicadas em docs/REGRAS.md.
import Foundation

public let noCategory = "_"                                          // pseudocategoria "Sem pote"
public func cardKey(_ id: String) -> String { "card:" + id }         // pote de pagamento de um cartão
public func cardId(_ key: String) -> String? { key.hasPrefix("card:") ? String(key.dropFirst(5)) : nil }

enum EngineTrace {
    @TaskLocal static var onCompute: (() -> Void)?
}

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
    /// A parte desta linha que outra pessoa devolve; `own` é o que fica no pote.
    public var theirs: Int { tx.share == 0 || tx.isSplit || n > 1 ? 0 : tx.kind == .refund ? -tx.share : tx.share }
    public var own: Int { out - theirs }
    public var id: String { "\(tx.id)/\(part)/\(k)" }
}

public struct Envelope: Sendable {
    public struct CardOut: Sendable { public var acc: String; public var v: Int }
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
    /// Dinheiro que outras pessoas adiantaram e ainda não tem conta delas para pagar. Está nas contas, mas não é livre.
    public var held = 0
}

public struct Calc: Sendable {
    public var months: [String: MonthResult] = [:]
    public var start = "", until = ""
    public init() {}
    public func envelope(_ m: String, _ key: String) -> Envelope { months[m]?.cats[key] ?? Envelope() }
}

/// `need`: quanto ainda falta distribuir. `ask`: quanto a meta pede no mês.
public struct Need: Sendable {
    public var need: Int
    public var due: String?
    public var ask: Int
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
    /// Venceu, mas o mínimo foi pago até o vencimento: o que sobrou está no rotativo. Abaixo do mínimo, é atraso.
    public var revolving = false
    public init(inv: String, close: String, due: String) { self.inv = inv; self.close = close; self.due = due }
}

public struct Invoices: Sendable { public var list: [Invoice]; public var rolled: Int; public var credit: Int }

/// Estimativa de encargos de um saldo no rotativo (juros + IOF). Só visual: não entra na conta até ser lançado.
public struct RevolvingEstimate: Equatable, Sendable {
    public var balance: Int
    public var interest: Int
    public var iof: Int
    public var rate: Double
    public var days: Int
    public var total: Int { interest + iof }
    public init(balance: Int, interest: Int, iof: Int, rate: Double, days: Int) {
        self.balance = balance; self.interest = interest; self.iof = iof; self.rate = rate; self.days = days
    }
}

public struct CardStatus: Identifiable, Sendable {
    public var card: Account
    public var list: [Invoice]
    public var next: Invoice
    public var rolled: Int, toPay: Int, set: Int, missing: Int, owed: Int, future: Int, spare: Int
    /// Já é dívida e ninguém separou o dinheiro, mesmo que a próxima fatura esteja coberta.
    public var uncovered: Int
    public var id: String { card.id }
    /// Vencimento da fatura mais antiga em atraso; sem atraso, nada.
    public var lateSince: String? { list.first { $0.late }?.due }
    /// Há fatura vencida e não paga por inteiro (atraso ou rotativo).
    public var isOverdue: Bool { rolled > 0 && lateSince != nil }
    /// Data mostrada no cartão: o vencimento da fatura atrasada quando houver, senão o próximo.
    public var displayDue: String { isOverdue ? lateSince! : next.due }
    /// Quanto do saldo vencido veio de pagamento parcial (rotativo) e quanto veio sem nenhum pagamento (atraso).
    public var revolving: Int { list.filter(\.revolving).reduce(0) { $0 + $1.open } }
    public var unpaid: Int { rolled - revolving }
    /// Quanto ainda falta pagar para chegar ao mínimo sugerido da próxima fatura; zero se já chegou.
    public var minPayment: Int

    /// Quanto da fatura do mês `inv` já está pago ou tem dinheiro separado. A reserva cobre uma fatura de cada vez, da mais antiga
    /// para a mais nova: o mesmo dinheiro não aparece em dois meses. `reserve`: o separado até aquele mês.
    public func covered(_ inv: String, reserve: Int) -> Int {
        guard let i = list.first(where: { $0.inv == inv }) else { return 0 }
        let before = list.reduce(0) { $0 + ($1.inv < inv ? $1.open : 0) }
        return i.paid + min(i.open, max(0, reserve - before))
    }

    /// Tudo que está em aberto nas faturas depois da fatura atual (`next`).
    /// Somado a `toPay`, fecha o total devido no cartão (inclusive quando a atual já fechou e a próxima está aberta).
    public var upcoming: Int { list.filter { $0.inv > next.inv }.reduce(0) { $0 + $1.open } }
    /// Total devido no cartão (soma de todas as faturas em aberto).
    public var totalDue: Int { list.reduce(0) { $0 + $1.open } }
}

/// Resumo do topo de Contas: contas, faturas atuais dos cartões e empréstimos (só informativo).
public struct Wealth: Equatable, Sendable {
    public var cash: Int
    public var bills: Int
    public var loans: Int
    /// Saldo depois das faturas = contas − faturas atuais (empréstimos não entram).
    public var net: Int { cash - bills }
    public init(cash: Int, bills: Int, loans: Int) { self.cash = cash; self.bills = bills; self.loans = loans }
}

/// Parcelamento de fatura em andamento em um cartão (só informativo; já entra nas faturas do cartão).
public struct Refinancing: Identifiable, Equatable, Sendable {
    public var id: String
    public var cardId: String
    public var cardName: String
    public var parcel: Int
    public var left: Int
    public var total: Int
    public var balance: Int
    /// Mês da primeira parcela ("YYYY-MM").
    public var started: String
    public var ends: String
    public var done: Int { max(0, total - left) }
    public init(id: String, cardId: String, cardName: String, parcel: Int, left: Int, total: Int, balance: Int, started: String = "", ends: String) {
        self.id = id; self.cardId = cardId; self.cardName = cardName; self.parcel = parcel
        self.left = left; self.total = total; self.balance = balance; self.started = started; self.ends = ends
    }
}

/// Um gasto em que outra pessoa ainda deve `left`.
public struct Receivable: Equatable, Identifiable, Sendable {
    public var tx: Tx
    public var left: Int
    public var id: String { tx.id }
    public init(tx: Tx, left: Int) { self.tx = tx; self.left = left }
}

/// Dinheiro que `who` mandou a mais.
public struct Advance: Equatable, Identifiable, Sendable {
    public var who: String
    public var value: Int
    public var id: String { who }
}

/// Uma conta que não vai ter saldo para o que está marcado para sair dela.
public struct AccountGap: Equatable, Identifiable, Sendable {
    public var id: String
    /// O primeiro dia em que falta, e a conta que não passa.
    public var date: String, name: String
    public var lack: Int
}

/// Um pote de onde dá para tirar dinheiro. `locked`: já tem compromisso.
public struct Source: Equatable, Identifiable, Sendable { public var key: String; public var value: Int; public var locked: Bool; public var id: String { key } }

/// Quanto ficou sem dinheiro em um pote ou fatura. `minimum`: só em fatura, quanto falta para o pagamento mínimo.
public struct LeftOut: Equatable, Identifiable, Sendable {
    public var key: String
    public var value: Int
    public var minimum = 0
    public var id: String { key }
    public init(key: String, value: Int, minimum: Int = 0) { self.key = key; self.value = value; self.minimum = minimum }
}

/// Fim do mês anterior: sobra que passou nos potes, estouro que saiu do livre e estouro que ficou no cartão.
public struct Turnover: Equatable, Sendable { public var kept: Int, cash: Int, card: Int }

/// Um pote negativo separado entre gasto da conta (`overCash`) e gasto no cartão (`overCard`).
public struct NegativePot: Equatable, Identifiable, Sendable {
    public var id: String
    public var value: Int
    public init(id: String, value: Int) { self.id = id; self.value = value }
}

/// Lista de potes negativos separados entre gasto da conta e gasto no cartão.
public struct NegativePots: Equatable, Sendable {
    public var cash: [NegativePot]
    public var card: [NegativePot]
    public var cashTotal: Int { cash.reduce(0) { $0 + $1.value } }
    public var cardTotal: Int { card.reduce(0) { $0 + $1.value } }
    public init(cash: [NegativePot] = [], card: [NegativePot] = []) { self.cash = cash; self.card = card }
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
    /// Vencimento que vale: em sábado, domingo ou feriado, o pagamento vai para o dia útil seguinte (Lei 7.089/1983).
    public static func dueDate(_ card: Account, _ inv: String) -> String { Dates.businessDay(Dates.dayIn(inv, card.due)) }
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
            return parts.enumerated().flatMap { p, part -> [Line] in
                let all = parcels(part.v, n), back: [Int] = [all.prefix(first).reduce(0, +)] + Array(all.dropFirst(first))
                return back.enumerated().map { i, v -> Line in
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
        let sizes: [Int] = t.parts.indices.map { p in lines.filter { $0.part == p }.reduce(0) { $0 + $1.out } }
        let split: [SplitPart]? = t.isSplit ? t.parts.enumerated().map { SplitPart(cat: $1.cat, v: sizes[$0]) } : nil
        return Tx(kind: .refund, acc: t.acc, cat: t.cat, v: sizes.reduce(0, +), date: today, desc: t.desc.isEmpty ? "Estorno" : "Estorno \(t.desc)", n: n,
                  first: min(n, max(1, Dates.diff(Dates.month(t.date), Dates.month(today)) + 1)), split: split, share: t.share, who: t.who)
    }

    // ---------- a receber ----------
    /// Gastos em que outra pessoa ainda deve a parte dela, do mais antigo para o mais novo. A devolução quita o gasto indicado;
    /// o que sobrar dela, e os estornos, abatem os outros da mesma pessoa.
    public static func receivables(_ b: Budget) -> [Receivable] {
        var open: [Receivable] = [], spare: [(who: String, v: Int)] = []
        let txs = b.txList
        for t in txs where t.kind == .expense && t.share > 0 && !t.isSplit && t.n == 1 { open.append(Receivable(tx: t, left: t.share)) }
        func take(_ i: Int, _ v: inout Int) { let use = min(v, open[i].left); open[i].left -= use; v -= use }
        for t in txs where t.kind == .income {
            guard let id = t.payback, let i = open.firstIndex(where: { $0.id == id }) else { continue }
            var v = t.v
            take(i, &v)
            if v > 0 { spare.append((open[i].tx.who, v)) }
        }
        for t in txs where t.kind == .refund && t.share > 0 { spare.append((t.who, t.share)) }
        for t in txs where isTheirs(t) { spare.append((t.who, t.v)) }
        for s in spare {
            var v = s.v
            for i in open.indices where person(open[i].tx.who) == person(s.who) { take(i, &v) }
        }
        return open.filter { $0.left > 0 }
    }

    /// Dinheiro recebido que é de outra pessoa, sem dizer de qual gasto.
    static func isTheirs(_ t: Tx) -> Bool { t.kind == .income && t.payback == nil && !person(t.who).isEmpty }
    /// "Mãe" e "mae " são a mesma pessoa.
    static func person(_ who: String) -> String { Importer.plain(who).trimmingCharacters(in: .whitespaces) }

    /// Conta corrente de cada pessoa: o que ela deve, o que devolveu e o que mandou sem dizer de qual gasto.
    struct Tab {
        var name = "", owe = 0, back = 0, sent = 0
        /// O que ela mandou a mais. Sobra de devolução ligada a um gasto continua livre, como antes.
        var held: Int { max(0, min(sent, sent + back - owe)) }
        mutating func add(_ t: Tx) {
            if t.kind == .income { if t.payback != nil { back += t.v } else { sent += t.v; name = t.who } }
            else if !t.isSplit && t.n == 1 { owe += t.kind == .refund ? -t.share : t.share }
        }
    }
    /// De quem é o movimento, se for de outra pessoa.
    static func owner(_ t: Tx, _ b: Budget) -> String? {
        let who = t.payback.map { b.tx[$0]?.who ?? "" } ?? (t.share > 0 || isTheirs(t) ? t.who : "")
        let key = person(who)
        return key.isEmpty ? nil : key
    }
    /// Quem mandou dinheiro a mais, e quanto está guardado para as próximas contas dela.
    public static func advances(_ b: Budget) -> [Advance] {
        var tabs: [String: Tab] = [:]
        for t in b.txList { if let k = owner(t, b) { tabs[k, default: Tab()].add(t) } }
        return tabs.filter { $0.value.held > 0 }.sorted { $0.key < $1.key }.map { Advance(who: $0.value.name, value: $0.value.held) }
    }

    /// A dívida que um Pix recebido paga: o valor exato de um gasto, ou de tudo o que a pessoa deve.
    /// Sem o nome dela no texto, só vale se o texto falar de Pix ou transferência.
    public static func payback(_ open: [Receivable], value: Int, date: String, text: String) -> Receivable? {
        let said = " " + Importer.plain(text) + " "
        let moved = [" pix ", " transf", " ted "].contains { said.contains($0) }
        let fit = open.filter { r in
            guard r.tx.date <= date else { return false }
            let name = Importer.plain(r.tx.who), named = !name.isEmpty && said.contains(" \(name) ")
            let total = open.reduce(0) { $0 + ($1.tx.who == r.tx.who ? $1.left : 0) }
            return (named || moved) && (value == r.left || value == total)
        }
        return fit.first { $0.left == value } ?? fit.first
    }

    // ---------- orçamento ----------
    /// Calcula todos os meses, do primeiro lançamento até `until`.
    public static func compute(_ b: Budget, until: String) -> Calc {
        EngineTrace.onCompute?()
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
        var tabs: [String: Tab] = [:], held = 0
        while m <= until {
            calc.months[m] = computeMonth(
                b, m, accounts: accounts, cards: cards, byMonth: byMonth, lines: lines,
                carry: &carry, rta: &rta, lost: &lost, cash: &cash, tabs: &tabs, held: &held
            )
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

    /// Verdadeiro quando o valor livre para distribuir passa do dinheiro que realmente está nas contas no mês.
    public static func freeExceedsCash(_ calc: Calc, _ m: String) -> Bool {
        free(calc, m) > (calc.months[m]?.cash ?? 0)
    }

    /// Potes negativos no mês, separados entre gastos da conta (`overCash`) e gastos no cartão (`overCard`).
    public static func negativePots(_ b: Budget, _ calc: Calc, _ m: String) -> NegativePots {
        var cash: [NegativePot] = [], card: [NegativePot] = []
        for c in b.catList {
            let env = calc.envelope(m, c.id)
            if env.overCash > 0 { cash.append(NegativePot(id: c.id, value: env.overCash)) }
            if env.overCard > 0 { card.append(NegativePot(id: c.id, value: env.overCard)) }
        }
        return NegativePots(cash: cash, card: card)
    }

    /// Alocações para cobrir apenas o que saiu da conta a mais (`overCash`) nos potes e nos cartões ativos.
    /// Nunca cobre `overCard` (gastos no cartão que já estão na fatura).
    public static func coverCashOverspend(_ b: Budget, _ calc: Calc, _ m: String) -> [Allocation] {
        var out: [Allocation] = []
        for c in b.catList {
            let over = calc.envelope(m, c.id).overCash
            if over > 0 { out.append(Allocation(c.id, over)) }
        }
        for a in b.accountList where a.isCard && !a.archived {
            let key = cardKey(a.id), over = calc.envelope(m, key).overCash
            if over > 0 { out.append(Allocation(key, over)) }
        }
        return out
    }

    // ---------- metas ----------
    /// need = quanto ainda falta distribuir neste mês.
    /// Em mês futuro (depois de `current`), a sobra de agora não conta: ela ainda pode ser gasta.
    /// `coming`: gastos agendados que ainda vão cair neste mês.
    public static func targetNeed(_ cat: Pot, _ calc: Calc, _ m: String, current: String? = nil, coming: Int = 0) -> Need {
        let current = current ?? m, row = calc.envelope(m, cat.id), over = max(0, coming - row.avail)
        // A fatia de imposto da PJ também já foi separada: conta como distribuída.
        func put(_ e: Envelope) -> Int { e.assigned + e.inflow }
        guard let t = cat.target, cat.snooze != m, m >= (t.since ?? m) else { return Need(need: over, due: nil, ask: 0) }
        var need = 0, due: String?, ask = t.v, used = 0
        switch t.t {
        case .month:
            // Com um total a juntar, pede a parcela do mês até o saldo chegar lá. Se usar o dinheiro, volta a pedir.
            if let cap = t.cap, cap > 0 { ask = max(0, min(t.v, cap - row.carry)) }
            need = ask - put(row)
        case .refill: need = t.v - (m > current ? 0 : row.carry) - put(row)
        case .by:
            ask = 0
            guard var d = t.by else { break }
            if let rep = t.rep, rep > 0 { while d < m { d = Dates.add(d, rep) } }
            due = d
            if d >= m {
                // Conta o que foi distribuído no período, não o saldo: pagar o IPVA em 3 vezes não reabre a meta.
                let since = t.since ?? m, begin = t.rep.map { max(since, Dates.add(d, 1 - $0)) } ?? since
                var got = begin > current ? 0 : calc.envelope(begin, cat.id).carry, k = begin
                while k < m { got += put(calc.envelope(k, cat.id)); k = Dates.add(k, 1) }
                k = begin
                while k <= m { used += calc.envelope(k, cat.id).spent; k = Dates.add(k, 1) }
                if t.bal && begin <= current { got = row.carry }      // olha o saldo do pote: o que saiu volta a ser pedido
                let left = Dates.diff(m, d) + 1
                ask = (max(0, t.v - got) + left - 1) / left
                need = ask - put(row)
            }
        }
        return Need(need: max(0, need, over), due: due, ask: ask, used: t.bal ? 0 : max(0, used))
    }

    /// Quanto de `overCard` nos potes visíveis ficou descoberto em cada cartão (mesma ordem inversa de `compute`).
    private static func uncoveredOverCard(_ b: Budget, _ calc: Calc, _ m: String) -> [String: Int] {
        var out: [String: Int] = [:]
        for c in b.catList where !c.hidden {
            let env = calc.envelope(m, c.id)
            var gap = env.overCard
            if gap <= 0 { continue }
            for o in env.cardOut.reversed() {
                let miss = min(gap, max(0, o.v))
                gap -= miss
                if miss > 0 { out[o.acc, default: 0] += miss }
            }
        }
        return out
    }

    /// Quanto falta distribuir no mês: potes no vermelho, agendados, metas e, no mês atual, as faturas. Só no iPhone.
    public static func lacking(_ b: Budget, _ calc: Calc, _ m: String, today: String) -> Int {
        let now = Dates.month(today), soon = upcoming(b, m, today: today)
        var sum = b.catList.filter { !$0.hidden }.reduce(0) { $0 + targetNeed($1, calc, m, current: now, coming: soon[$1.id] ?? 0).need }
        if m == now {
            let uncovered = uncoveredOverCard(b, calc, m)
            for a in b.accountList where a.isCard && !a.archived {
                let missing = cardStatus(b, calc, a.id, today: today)?.missing ?? 0
                sum += max(0, missing - uncovered[a.id, default: 0])
            }
        }
        return sum
    }

    // ---------- faturas ----------
    /// Fechamento ou vencimento mudou: as compras de faturas já fechadas ficam onde estavam. Devolve lançamento → fatura.
    public static func pinInvoices(_ b: Budget, _ card: Account, today: String) -> [String: String] {
        guard let old = b.accounts[card.id], old.isCard else { return [:] }
        var out: [String: String] = [:]
        for t in b.tx.values where t.acc == card.id && t.kind != .transfer && t.inv == nil {
            let was = invoiceOf(old, t.date)
            if closeDate(old, was) <= today && invoiceOf(card, t.date) != was { out[t.id] = was }
        }
        return out
    }

    public static func invoices(_ b: Budget, _ cardId: String, today: String) -> Invoices {
        guard let card = b.accounts[cardId] else { return Invoices(list: [], rolled: 0, credit: 0) }
        var map: [String: Invoice] = [:], pool = 0, payments: [(date: String, v: Int)] = []
        func add(_ inv: String, _ l: Line?) {
            var i = map[inv] ?? Invoice(inv: inv, close: closeDate(card, inv), due: dueDate(card, inv))
            if let l { i.total += l.out; i.items.append(l) }
            map[inv] = i
        }
        for t in b.txList {
            if t.acc == cardId && t.kind == .refund {        // uma linha por parte, com o crédito inteiro
                let inv = t.inv ?? invoiceOf(card, t.date)
                for (p, x) in t.parts.enumerated() {
                    add(inv, Line(tx: t, cat: x.cat ?? noCategory, isCard: true, out: -x.v, month: Dates.month(t.date), date: t.date, inv: inv, k: 1, n: 1, part: p))
                }
            } else if t.acc == cardId && t.isPurchase {
                for l in expand(t, b.accounts) { add(l.inv ?? invoiceOf(card, l.date), l) }
            } else if t.acc == cardId && (t.kind == .start || t.kind == .adjust) {
                let inv = t.inv ?? invoiceOf(card, t.date)
                add(inv, Line(tx: t, cat: noCategory, isCard: true, out: t.v, month: Dates.month(t.date), date: t.date, inv: inv, k: 1, n: 1, part: 0))
            } else if t.kind == .transfer && t.to == cardId { pool += t.v; payments.append((t.date, t.v)) }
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
        // Vale o último vencimento que já passou, mesmo de um mês sem compras: não pagar o mínimo dele é atraso.
        var last = Dates.month(today)
        while dueDate(card, last) >= today { last = Dates.add(last, -1) }
        let due = dueDate(card, last), paid = payments.reduce(0) { $0 + ($1.date <= due ? $1.v : 0) }
        if paid >= minimumNeeded(all, upTo: last, pct: card.minimumPercent) {
            for x in all.indices where all[x].late { all[x].revolving = true }
        }
        return Invoices(list: all, rolled: rolled, credit: pool)
    }

    /// Quanto os pagamentos precisam somar, desde o começo, para cobrir o mínimo da fatura `inv`:
    /// tudo o que veio antes mais o mínimo dela, menos os créditos (estornos e parcelamento) já dados.
    private static func minimumNeeded(_ list: [Invoice], upTo inv: String, pct: Double) -> Int {
        var before = 0, credit = 0, current = Invoice(inv: inv, close: "", due: "")
        for i in list where i.inv <= inv {
            if i.total < 0 { credit -= i.total }
            if i.inv < inv { before += max(0, i.total) } else { current = i }
        }
        current.open = max(0, current.total)
        return max(0, minimumPayment(rolled: before, next: current, pct: pct) - credit)
    }

    /// Situação de um cartão hoje: próxima fatura a pagar, quanto já está separado e quanto falta.
    public static func cardStatus(_ b: Budget, _ calc: Calc, _ id: String, today: String) -> CardStatus? {
        guard let card = b.accounts[id], card.isCard else { return nil }
        let r = invoices(b, id, today: today), month = Dates.month(today), set = calc.envelope(month, cardKey(id)).avail
        let coming = r.list.filter { $0.due >= today }
        guard let next = coming.first(where: { $0.open > 0 }) ?? coming.first(where: { $0.status == .open }) ?? coming.first ?? r.list.last else { return nil }
        let toPay = next.open + r.rolled, limit = invoiceOf(card, today)
        let paidSoFar = b.tx.values.reduce(0) { $0 + ($1.kind == .transfer && $1.to == id ? $1.v : 0) }
        // Dívida lançada: tudo até a fatura aberta. Parcelas de faturas futuras ficam em `future`.
        let owed = r.list.filter { $0.inv <= limit }.reduce(0) { $0 + $1.open } - r.credit
        let future = r.list.filter { $0.inv > limit }.reduce(0) { $0 + $1.open }
        // Dívida deste mês e dos anteriores contra a reserva. `spare`: reserva maior que tudo o que já entrou no orçamento até este mês (ex.: depois de um estorno).
        var booked = 0
        for t in b.tx.values {
            if t.kind == .transfer { if t.to == id { booked -= t.v } }
            else if t.acc != id { continue }
            else if t.isPurchase { for l in expand(t, b.accounts) where l.month <= month { booked += l.out } }
            else if Dates.month(t.date) <= month { booked += t.v }
        }
        let debt = max(0, booked), missing = max(0, toPay - set)
        return CardStatus(card: card, list: r.list, next: next, rolled: r.rolled, toPay: toPay, set: set, missing: missing,
                          owed: owed, future: future, spare: max(0, set - debt), uncovered: max(missing, debt - set),
                          minPayment: max(0, min(toPay, minimumNeeded(r.list, upTo: next.inv, pct: card.minimumPercent) - paidSoFar)))
    }

    /// Pagamento mínimo sugerido: 100% do que veio em aberto de faturas anteriores, 100% das parcelas de parcelamento de fatura
    /// e `pct`% sobre o restante da fatura atual. O percentual é o do contrato de cada banco; 15% é só o padrão.
    public static func minimumPayment(rolled: Int, next: Invoice, pct: Double = 15) -> Int {
        let open = max(0, next.open), prev = max(0, rolled), toPay = open + prev
        guard toPay > 0 else { return 0 }
        let par = min(open, next.items.filter { $0.cat == "par" && $0.out > 0 }.reduce(0) { $0 + $1.out })
        let rest = open - par
        let part = rest > 0 && pct > 0 ? max(1, Int((Double(rest) * pct / 100).rounded())) : 0
        return min(toPay, prev + par + part)
    }

    /// Estimativa de juros e IOF de um saldo no rotativo (padrão: 15% a.m. em 30 dias; IOF PF = 0,38% + 0,0082%/dia).
    public static func revolvingEstimate(_ balance: Int, rate: Double = 15, days: Int = 30) -> RevolvingEstimate {
        let b = max(0, balance), d = max(0, days), r = max(0, rate)
        guard b > 0 else { return RevolvingEstimate(balance: 0, interest: 0, iof: 0, rate: r, days: d) }
        let interest = Int((Double(b) * (r / 100) * (Double(d) / 30)).rounded())
        let iof = Int((Double(b) * (0.0038 + 0.000082 * Double(min(d, 365)))).rounded())
        return RevolvingEstimate(balance: b, interest: interest, iof: iof, rate: r, days: d)
    }

    /// Estimativa de juros e IOF do cheque especial PF (Resolução CMN 4.765/2019: teto de 8% a.m. + IOF PF).
    public static func overdraftEstimate(_ used: Int, rate: Double = 8, days: Int = 30) -> RevolvingEstimate {
        revolvingEstimate(used, rate: rate, days: days)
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
    /// Saldo devedor estimado pela tabela Price.
    /// Cada mês com pagamento conta o total pago dividido pela parcela: multa pequena não conta, estorno desconta, atrasadas pagas juntas contam todas.
    /// O que passa das parcelas já vencidas é amortização: sai inteiro do saldo, sem juros, e encurta o prazo.
    public static func loanStatus(_ b: Budget, _ loan: Loan) -> (left: Int, balance: Int) {
        var by: [String: Int] = [:]
        for t in b.tx.values where t.isPurchase && t.date >= loan.since {
            for p in t.parts where p.cat == loan.cat { by[Dates.month(t.date), default: 0] += t.kind == .refund ? -p.v : p.v }
        }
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
        return (Int((n - 1e-6).rounded(.up)), Int(owe(n).rounded()))
    }
    /// Total de parcelas a guardar para que, com o que já foi pago, faltem `left`.
    public static func loanTotal(_ b: Budget, _ loan: Loan, left: Int) -> Int {
        if loanStatus(b, loan).left == left { return loan.left }
        var l = loan
        l.left = left
        while l.left < 1200 && loanStatus(b, l).left < left { l.left += 1 }
        return l.left
    }

    // ---------- saldo depois das faturas e faturas parceladas (iPhone) ----------
    /// Saldo depois das faturas = contas − faturas atuais. Empréstimos vêm juntos só como informação.
    public static func wealth(_ b: Budget, cards: [CardStatus]) -> Wealth {
        let cash = b.accountList.filter { !$0.isCard }.reduce(0) { $0 + accountBalance(b, $1.id) }
        let bills = cards.filter { !$0.card.archived }.reduce(0) { $0 + $1.toPay }
        let loans = b.loanList.reduce(0) { $0 + loanStatus(b, $1).balance }
        return Wealth(cash: cash, bills: bills, loans: loans)
    }
    public static func wealth(_ b: Budget, _ calc: Calc, today: String) -> Wealth {
        let active = b.accountList.filter { $0.isCard && !$0.archived }.compactMap { cardStatus(b, calc, $0.id, today: today) }
        return wealth(b, cards: active)
    }

    /// Faturas parceladas com parcelas ainda por vencer depois da fatura atual de cada cartão ativo.
    /// Compras parceladas comuns ficam de fora; parcelamentos criados no app (`cat == "par"`) ou importados entram sozinhos e somem ao acabar.
    public static func refinancings(_ b: Budget, cards: [CardStatus]) -> [Refinancing] {
        let byId = Dictionary(uniqueKeysWithValues: cards.filter { !$0.card.archived }.map { ($0.id, $0) })
        var out: [(ord: Double, item: Refinancing)] = []
        for t in b.txList {
            guard t.kind == .expense, let c = byId[t.acc],
                  t.cat == "par" || (t.n > 1 && Importer.isRefinanced(t.desc)) else { continue }
            var byInv: [String: Int] = [:]
            for l in expand(t, b.accounts) {
                let inv = l.inv ?? invoiceOf(c.card, l.date)
                if inv > c.next.inv { byInv[inv, default: 0] += l.out }
            }
            let future = byInv.sorted { $0.key < $1.key }
            guard let first = future.first, let last = future.last else { continue }
            let left = future.count, total = max(t.n, left)
            let balance = future.reduce(0) { $0 + $1.value }
            let started = Dates.add(last.key, -(total - 1))
            out.append((c.card.ord, Refinancing(id: t.id, cardId: c.id, cardName: c.card.name, parcel: first.value, left: left, total: total, balance: balance, started: started, ends: last.key)))
        }
        return out.sorted { ($0.ord, $0.item.ends, $0.item.id) < ($1.ord, $1.item.ends, $1.item.id) }.map(\.item)
    }
    public static func refinancings(_ b: Budget, _ calc: Calc, today: String) -> [Refinancing] {
        let active = b.accountList.filter { $0.isCard && !$0.archived }.compactMap { cardStatus(b, calc, $0.id, today: today) }
        return refinancings(b, cards: active)
    }

    // ---------- sugestões ----------
    /// De onde tirar dinheiro, do que faz menos falta para o que faz mais: potes sem meta, com meta e, por último (`locked`), os que já têm compromisso
    /// (imposto, empréstimo, parcelamento de fatura, meta com data, total a juntar). `soon`: agendados do mês, que ficam guardados.
    public static func sources(_ b: Budget, _ calc: Calc, _ m: String, for key: String? = nil, soon: [String: Int] = [:]) -> [Source] {
        let loans = Set(b.loans.values.map(\.cat))
        var out: [(source: Source, rank: Int, at: Int)] = []
        for (i, c) in b.catList.enumerated() where c.id != key {
            let locked = c.id == b.settings.taxCat || c.id == "par" || loans.contains(c.id) || c.target?.t == .by || (c.target?.cap ?? 0) > 0
            let v = calc.envelope(m, c.id).avail - (soon[c.id] ?? 0)
            if v > 0 { out.append((Source(key: c.id, value: v, locked: locked), locked ? 2 : c.target != nil ? 1 : 0, i)) }
        }
        return out.sorted { ($0.rank, -$0.source.value, $0.at) < ($1.rank, -$1.source.value, $1.at) }.map(\.source)
    }
    /// Distribuiu mais do que tem: quanto tirar de cada pote para o livre voltar a zero. Valores negativos.
    public static func takeBack(_ b: Budget, _ calc: Calc, _ m: String, today: String) -> [Allocation] {
        var lack = -free(calc, m), plan: [Allocation] = []
        for s in sources(b, calc, m, soon: upcoming(b, m, today: today)) {
            if lack <= 0 { break }
            let v = min(lack, s.value)
            plan.append(Allocation(s.key, -v)); lack -= v
        }
        return plan
    }

    // ---------- mês e metas ----------
    /// Como o mês anterior terminou.
    public static func turnover(_ calc: Calc, _ m: String) -> Turnover? {
        guard let p = calc.months[Dates.add(m, -1)] else { return nil }
        let kept = p.cats.reduce(0) { $0 + (cardId($1.key) == nil ? max(0, $1.value.avail) : 0) }
        return Turnover(kept: kept, cash: p.overCash, card: p.overCard)
    }
    /// Quanto as metas pedem no mês.
    public static func goalTotal(_ b: Budget, _ calc: Calc, _ m: String, current: String? = nil) -> Int {
        b.catList.filter { !$0.hidden && $0.target != nil }.reduce(0) { $0 + targetNeed($1, calc, m, current: current).ask }
    }
    /// Quanto o pote pode gastar no mês, pela meta mensal. Reserva e meta com data não são limite de gasto.
    public static func limit(_ c: Pot) -> Int? {
        guard let t = c.target, t.t != .by, t.cap == nil, t.v > 0 else { return nil }
        return t.v
    }
    /// Parcelas de cartão que já caem no mês, fora das metas: as de potes sem meta. Com as metas, são o que o mês já pede.
    public static func parcelTotal(_ b: Budget, _ m: String) -> Int {
        b.tx.values.filter { $0.kind == .expense && $0.n > 1 }.flatMap { expand($0, b.accounts) }
            .filter { $0.month == m && $0.isCard && (b.cats[$0.cat]?.target == nil || b.cats[$0.cat]?.hidden == true) }.reduce(0) { $0 + $1.out }
    }
    private static func past(_ calc: Calc, _ m: String) -> [Report.Flow] {
        report(calc, [3, 2, 1].map { Dates.add(m, -$0) }.filter { calc.months[$0] != nil }).flow
    }
    private static func mean(_ l: [Int]) -> Int { l.isEmpty ? 0 : Int((Double(l.reduce(0, +)) / Double(l.count)).rounded()) }
    /// Renda de um mês comum: a média dos últimos 3 meses com renda ou os agendados, o que for maior.
    public static func usualIncome(_ b: Budget, _ calc: Calc, _ m: String) -> Int {
        var sched = 0.0
        for r in b.recs.values where r.tx.kind == .income && r.freq != .once && !isTheirs(r.tx) {
            let v = Double(r.tx.v)
            sched += r.freq == .week ? v * 52 / 12 : r.freq == .year ? v / 12 : v
        }
        return max(Int(sched.rounded()), mean(past(calc, m).map(\.income).filter { $0 > 0 }))
    }
    /// Gasto de um mês comum: a média dos últimos 3 meses com gasto; sem histórico, o que as metas mensais pedem.
    public static func usualCost(_ b: Budget, _ calc: Calc, _ m: String) -> Int {
        let had = past(calc, m).map(\.out).filter { $0 > 0 }
        if !had.isEmpty { return mean(had) }
        return b.catList.reduce(0) { sum, c in
            guard !c.hidden, let t = c.target, t.t != .by, t.cap == nil else { return sum }
            return sum + t.v
        }
    }

    /// Executa o cálculo de um único mês, avançando o estado acumulado (`carry`, `rta`, `lost`, `cash`, `tabs`, `held`).
    private static func computeMonth(
        _ b: Budget,
        _ m: String,
        accounts: [String: Account],
        cards: [String],
        byMonth: [String: [Tx]],
        lines: [String: [Line]],
        carry: inout [String: Int],
        rta: inout Int,
        lost: inout Int,
        cash: inout Int,
        tabs: inout [String: Tab],
        held: inout Int
    ) -> MonthResult {
        var cats: [String: Envelope] = [:]
        for (id, v) in carry { cats[id, default: Envelope()].carry = v }
        for c in cards where cats[cardKey(c)] == nil { cats[cardKey(c)] = Envelope() }
        var income = 0, earned = 0, total = 0
        for (id, v) in b.assigned[m] ?? [:] where v != 0 { cats[id, default: Envelope()].assigned = v; total += v }

        var pay: [String: Int] = [:]
        for t in byMonth[m] ?? [] {
            if let k = owner(t, b) { tabs[k, default: Tab()].add(t) }
            let isCard = accounts[t.acc]?.isCard ?? false
            switch t.kind {
            case .income:
                if t.payback != nil || isTheirs(t) { income += t.v; cash += t.v; break }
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
        var positiveTheirs: [String: Int] = [:], refundTheirs: [String: Int] = [:]
        for l in lines[m] ?? [] {
            var c = cats[l.cat] ?? Envelope()
            if l.isCard {
                if let i = c.cardOut.firstIndex(where: { $0.acc == l.tx.acc }) { c.cardOut[i].v += l.own } else { c.cardOut.append(.init(acc: l.tx.acc, v: l.own)) }
                if l.theirs >= 0 {
                    positiveTheirs[l.tx.acc, default: 0] += l.theirs
                    income -= l.theirs
                } else {
                    refundTheirs[l.tx.acc, default: 0] += -l.theirs
                }
            } else {
                c.cashOut += l.own; cash -= l.out
                income -= l.theirs
            }
            cats[l.cat] = c
        }

        let potIds = cats.keys.filter { cardId($0) == nil }.sorted()
        var posFunded: [String: Int] = [:]
        for id in potIds {
            let c = cats[id]!
            let purchases = c.cardOut.reduce(0) { $0 + max(0, $1.v) }
            let avail0 = c.carry + c.assigned + c.inflow - (c.cashOut + purchases)
            var gap = min(max(0, -avail0), purchases)
            for o in c.cardOut.reversed() where o.v > 0 {
                let miss = min(gap, o.v)
                gap -= miss
                posFunded[o.acc, default: 0] += o.v - miss
            }
        }

        var released: [String: [String: Int]] = [:], releasedTheirs: [String: Int] = [:]
        for id in cards {
            let p = cats[cardKey(id)] ?? Envelope()
            var availReserve = max(0, p.carry + p.assigned + (posFunded[id] ?? 0) + (positiveTheirs[id] ?? 0) - (pay[id] ?? 0))
            for potId in potIds {
                guard availReserve > 0, let o = cats[potId]?.cardOut.first(where: { $0.acc == id }), o.v < 0 else { continue }
                let back = min(-o.v, availReserve)
                availReserve -= back
                released[potId, default: [:]][id] = back
            }
            if availReserve > 0, let req = refundTheirs[id], req > 0 {
                let back = min(req, availReserve)
                availReserve -= back
                releasedTheirs[id] = back
                income += back
            }
        }

        var funded: [String: Int] = [:]
        for id in potIds {
            var c = cats[id]!
            let purchases = c.cardOut.reduce(0) { $0 + max(0, $1.v) }
            let refunded = c.cardOut.reduce(0) { $0 + ($1.v < 0 ? (released[id]?[$1.acc] ?? 0) : 0) }
            c.spent = c.cashOut + purchases - refunded
            c.avail = c.carry + c.assigned + c.inflow - c.spent
            c.overCard = min(max(0, -c.avail), purchases)
            c.overCash = max(0, -c.avail) - c.overCard
            var gap = c.overCard
            for o in c.cardOut.reversed() {
                if o.v > 0 {
                    let miss = min(gap, o.v)
                    gap -= miss
                    funded[o.acc, default: 0] += o.v - miss
                } else if o.v < 0 {
                    funded[o.acc, default: 0] -= released[id]?[o.acc] ?? 0
                }
            }
            cats[id] = c
        }
        for id in cards {
            var p = cats[cardKey(id)] ?? Envelope()
            p.funded = (funded[id] ?? 0) + (positiveTheirs[id] ?? 0) - (releasedTheirs[id] ?? 0)
            p.paid = pay[id] ?? 0; p.spent = p.paid
            p.avail = p.carry + p.assigned + p.funded - p.paid
            p.overCash = max(0, -p.avail)
            cats[cardKey(id)] = p
        }

        let kept = tabs.values.reduce(0) { $0 + $1.held }
        income -= kept - held; held = kept
        rta += income - total - lost
        lost = 0; carry = [:]
        var overCard = 0
        for (id, c) in cats {
            lost += c.overCash; overCard += c.overCard
            if c.avail > 0 { carry[id] = c.avail }
        }
        return MonthResult(month: m, cats: cats, income: income, earned: earned, assigned: total, rta: rta, overCash: lost, overCard: overCard, cash: cash, held: held)
    }

    /// Distribui o dinheiro livre por prioridade. Devolve o que somar em cada pote, sem mudar o orçamento.
    /// Com dinheiro curto, o que está no fim da fila fica sem: veja `leftOut`.
    /// Com `within`, nenhum pote passa do valor planejado: com menos dinheiro, o corte segue a mesma ordem de prioridade.
    public static func autoAssign(_ b: Budget, _ m: String, today: String, until: String? = nil, within: [String: Int]? = nil) -> [Allocation] {
        let until = until ?? Dates.add(m, 12), now = Dates.month(today), soon = upcoming(b, m, today: today)
        var plan: [Allocation] = [], calc = compute(b, until: until), room = within
        let accounts = b.accounts
        let allCardIds = b.accountList.filter(\.isCard).map(\.id)

        // Identifica lançamentos de cartão divididos com outra pessoa no mês `m` e estornos futuros (`refundTheirs`),
        // que são o único caso em que mudar `assigned[m]` pode alterar `income` de meses futuros `k > m`.
        var positiveTheirs: [String: Int] = [:], refundTheirs: [String: Int] = [:]
        var hasFutureRefundTheirs = false
        for t in b.tx.values where t.isPurchase && t.share != 0 && !t.isSplit && t.n == 1 && accounts[t.acc]?.isCard == true {
            let tm = Dates.month(t.date)
            let theirs = t.kind == .refund ? -t.share : t.share
            if tm == m {
                if theirs >= 0 { positiveTheirs[t.acc, default: 0] += theirs }
                else { refundTheirs[t.acc, default: 0] += -theirs }
            } else if tm > m && tm <= until && theirs < 0 {
                hasFutureRefundTheirs = true
            }
        }

        // Estado pré-computado para fallback de meses `m...until` quando houver `refundTheirs` em meses futuros.
        var fallbackBudget = hasFutureRefundTheirs ? b : Budget()
        var fallbackByMonth: [String: [Tx]] = [:]
        var fallbackLines: [String: [Line]] = [:]
        var preCarry: [String: Int] = [:], preRta = 0, preLost = 0, preCash = 0, preHeld = 0
        var preTabs: [String: Tab] = [:]
        if hasFutureRefundTheirs {
            for t in b.txList {
                let tm = Dates.month(t.date)
                if tm < m {
                    if let k = owner(t, b) { preTabs[k, default: Tab()].add(t) }
                } else if tm <= until {
                    fallbackByMonth[tm, default: []].append(t)
                }
                if t.isPurchase {
                    for l in expand(t, accounts) where l.month >= m && l.month <= until {
                        fallbackLines[l.month, default: []].append(l)
                    }
                }
            }
            if let prev = calc.months[Dates.add(m, -1)] {
                for (id, c) in prev.cats where c.avail > 0 { preCarry[id] = c.avail }
                preRta = prev.rta; preLost = prev.overCash; preCash = prev.cash; preHeld = prev.held
            }
        }

        // Estado incremental do mês `m` (usado no caso comum `!hasFutureRefundTheirs`).
        var futureWorst = 0
        if !hasFutureRefundTheirs {
            var run = 0, k = Dates.add(m, 1)
            while k <= calc.until {
                if let x = calc.months[k] { run += x.assigned - x.income }
                futureWorst = max(futureWorst, run)
                k = Dates.add(k, 1)
            }
        }

        var posFunded: [String: Int] = [:]
        var potPosFunded: [String: [String: Int]] = [:]
        var refundPotsByCard: [String: [(potId: String, amount: Int)]] = [:]
        var hasRefundOnCard: Set<String> = []
        var released: [String: [String: Int]] = [:]
        var releasedTheirs: [String: Int] = [:]
        var potFunded: [String: [String: Int]] = [:]
        var cardFundedSum: [String: Int] = [:]

        if !hasFutureRefundTheirs, let mr = calc.months[m] {
            let potIds = mr.cats.keys.filter { cardId($0) == nil }.sorted()
            for id in potIds {
                guard let c = mr.cats[id], !c.cardOut.isEmpty else { continue }
                let purchases = c.cardOut.reduce(0) { $0 + max(0, $1.v) }
                if purchases > 0 {
                    let avail0 = c.carry + c.assigned + c.inflow - (c.cashOut + purchases)
                    var gap = min(max(0, -avail0), purchases), pf: [String: Int] = [:]
                    for o in c.cardOut.reversed() where o.v > 0 {
                        let miss = min(gap, o.v)
                        gap -= miss
                        pf[o.acc, default: 0] += o.v - miss
                        posFunded[o.acc, default: 0] += o.v - miss
                    }
                    potPosFunded[id] = pf
                }
                for o in c.cardOut where o.v < 0 {
                    refundPotsByCard[o.acc, default: []].append((potId: id, amount: -o.v))
                    hasRefundOnCard.insert(o.acc)
                }
            }
            for (cid, req) in refundTheirs where req > 0 { hasRefundOnCard.insert(cid) }
            for cid in allCardIds where hasRefundOnCard.contains(cid) {
                let p = mr.cats[cardKey(cid)] ?? Envelope()
                var availReserve = max(0, p.carry + p.assigned + (posFunded[cid] ?? 0) + (positiveTheirs[cid] ?? 0) - p.paid)
                for item in refundPotsByCard[cid] ?? [] {
                    guard availReserve > 0 else { break }
                    let back = min(item.amount, availReserve)
                    availReserve -= back
                    released[item.potId, default: [:]][cid] = back
                }
                if availReserve > 0, let req = refundTheirs[cid], req > 0 {
                    let back = min(req, availReserve)
                    availReserve -= back
                    releasedTheirs[cid] = back
                }
            }
            for id in potIds {
                guard let c = mr.cats[id], !c.cardOut.isEmpty else { continue }
                var gap = c.overCard, pf: [String: Int] = [:]
                for o in c.cardOut.reversed() {
                    if o.v > 0 {
                        let miss = min(gap, o.v)
                        gap -= miss
                        pf[o.acc, default: 0] += o.v - miss
                        cardFundedSum[o.acc, default: 0] += o.v - miss
                    } else if o.v < 0 {
                        let rel = released[id]?[o.acc] ?? 0
                        pf[o.acc, default: 0] -= rel
                        cardFundedSum[o.acc, default: 0] -= rel
                    }
                }
                potFunded[id] = pf
            }
        }

        func currentFree() -> Int {
            if hasFutureRefundTheirs { return free(calc, m) }
            guard let here = calc.months[m] else { return 0 }
            return here.rta - futureWorst
        }

        func applyIncremental(_ key: String, _ v: Int) {
            guard var mr = calc.months[m] else { return }
            mr.assigned += v
            mr.rta -= v

            func updateCardRefunds(_ cid: String, touchedPots: inout Set<String>, touchedCards: inout Set<String>) {
                guard hasRefundOnCard.contains(cid) else { return }
                let p = mr.cats[cardKey(cid)] ?? Envelope()
                var availReserve = max(0, p.carry + p.assigned + (posFunded[cid] ?? 0) + (positiveTheirs[cid] ?? 0) - p.paid)
                for item in refundPotsByCard[cid] ?? [] {
                    let back = availReserve > 0 ? min(item.amount, availReserve) : 0
                    availReserve -= back
                    let oldBack = released[item.potId]?[cid] ?? 0
                    if back != oldBack {
                        released[item.potId, default: [:]][cid] = back
                        touchedPots.insert(item.potId)
                    }
                }
                if let req = refundTheirs[cid], req > 0 {
                    let back = availReserve > 0 ? min(req, availReserve) : 0
                    availReserve -= back
                    let oldBack = releasedTheirs[cid] ?? 0
                    if back != oldBack {
                        releasedTheirs[cid] = back
                        let delta = back - oldBack
                        mr.income += delta
                        mr.rta += delta
                        touchedCards.insert(cid)
                    }
                }
            }

            func updatePotPass3(_ potId: String, touchedCards: inout Set<String>) {
                var c = mr.cats[potId] ?? Envelope()
                let oldOverCash = c.overCash, oldOverCard = c.overCard
                let purchases = c.cardOut.reduce(0) { $0 + max(0, $1.v) }
                let refunded = c.cardOut.reduce(0) { $0 + ($1.v < 0 ? (released[potId]?[$1.acc] ?? 0) : 0) }
                c.spent = c.cashOut + purchases - refunded
                c.avail = c.carry + c.assigned + c.inflow - c.spent
                c.overCard = min(max(0, -c.avail), purchases)
                c.overCash = max(0, -c.avail) - c.overCard
                mr.overCash += c.overCash - oldOverCash
                mr.overCard += c.overCard - oldOverCard
                mr.cats[potId] = c
                if !c.cardOut.isEmpty {
                    var gap = c.overCard, newF: [String: Int] = [:]
                    for o in c.cardOut.reversed() {
                        if o.v > 0 {
                            let miss = min(gap, o.v)
                            gap -= miss
                            newF[o.acc, default: 0] += o.v - miss
                        } else if o.v < 0 {
                            newF[o.acc, default: 0] -= released[potId]?[o.acc] ?? 0
                        }
                    }
                    let oldF = potFunded[potId] ?? [:]
                    for acc in Set(oldF.keys).union(newF.keys) {
                        let diff = (newF[acc] ?? 0) - (oldF[acc] ?? 0)
                        if diff != 0 {
                            cardFundedSum[acc, default: 0] += diff
                            touchedCards.insert(acc)
                        }
                    }
                    potFunded[potId] = newF
                }
            }

            func updateCardPass4(_ cid: String) {
                var p = mr.cats[cardKey(cid)] ?? Envelope()
                let oldOverCash = p.overCash
                p.funded = (cardFundedSum[cid] ?? 0) + (positiveTheirs[cid] ?? 0) - (releasedTheirs[cid] ?? 0)
                p.avail = p.carry + p.assigned + p.funded - p.paid
                p.overCash = max(0, -p.avail)
                mr.overCash += p.overCash - oldOverCash
                mr.cats[cardKey(cid)] = p
            }

            if let cid = cardId(key) {
                var p = mr.cats[key] ?? Envelope()
                p.assigned += v
                mr.cats[key] = p
                var touchedPots: Set<String> = [], touchedCards: Set<String> = [cid]
                updateCardRefunds(cid, touchedPots: &touchedPots, touchedCards: &touchedCards)
                for potId in touchedPots { updatePotPass3(potId, touchedCards: &touchedCards) }
                for c in touchedCards { updateCardPass4(c) }
            } else {
                var c = mr.cats[key] ?? Envelope()
                c.assigned += v
                mr.cats[key] = c
                var posTouchedCards: Set<String> = []
                if c.cardOut.contains(where: { $0.v > 0 }) {
                    let purchases = c.cardOut.reduce(0) { $0 + max(0, $1.v) }
                    let avail0 = c.carry + c.assigned + c.inflow - (c.cashOut + purchases)
                    var gap = min(max(0, -avail0), purchases), newPosF: [String: Int] = [:]
                    for o in c.cardOut.reversed() where o.v > 0 {
                        let miss = min(gap, o.v)
                        gap -= miss
                        newPosF[o.acc, default: 0] += o.v - miss
                    }
                    let oldPosF = potPosFunded[key] ?? [:]
                    for acc in Set(oldPosF.keys).union(newPosF.keys) {
                        let diff = (newPosF[acc] ?? 0) - (oldPosF[acc] ?? 0)
                        if diff != 0 {
                            posFunded[acc, default: 0] += diff
                            posTouchedCards.insert(acc)
                        }
                    }
                    potPosFunded[key] = newPosF
                }
                var touchedPots: Set<String> = [key], touchedCards: Set<String> = []
                for cid in posTouchedCards { updateCardRefunds(cid, touchedPots: &touchedPots, touchedCards: &touchedCards) }
                for potId in touchedPots { updatePotPass3(potId, touchedCards: &touchedCards) }
                for cid in touchedCards { updateCardPass4(cid) }
            }

            calc.months[m] = mr
        }

        func recomputeFromM() {
            var carry = preCarry, rta = preRta, lost = preLost, cash = preCash, tabs = preTabs, held = preHeld
            var cur = m
            while cur <= until {
                calc.months[cur] = computeMonth(
                    fallbackBudget, cur, accounts: accounts, cards: allCardIds,
                    byMonth: fallbackByMonth, lines: fallbackLines,
                    carry: &carry, rta: &rta, lost: &lost, cash: &cash, tabs: &tabs, held: &held
                )
                cur = Dates.add(cur, 1)
            }
        }

        func give(_ key: String, _ want: Int) {
            let v = min(want, currentFree(), room.map { $0[key] ?? 0 } ?? .max)
            if v <= 0 { return }
            if let left = room?[key] { room?[key] = left - v }
            if let i = plan.firstIndex(where: { $0.key == key }) { plan[i].value += v } else { plan.append(Allocation(key, v)) }
            if hasFutureRefundTheirs {
                fallbackBudget.assign(m, key, (fallbackBudget.assigned[m]?[key] ?? 0) + v)
                recomputeFromM()
            } else {
                applyIncremental(key, v)
            }
        }
        let cats = b.catList.filter { !$0.hidden }, ids = Set(cats.map(\.id))
        let cards = m == now ? b.accountList.filter { $0.isCard && !$0.archived } : []
        struct CardSnapshot { let toPay: Int; let minPayment: Int; let rolled: Int; let due: String }
        var cardCache: [String: CardSnapshot] = [:]
        for a in cards {
            if let st = cardStatus(b, calc, a.id, today: today) {
                cardCache[a.id] = CardSnapshot(toPay: st.toPay, minPayment: st.minPayment, rolled: st.rolled, due: st.next.due)
            }
        }
        func need(_ c: Pot, _ coming: Int = 0) -> Need { targetNeed(c, calc, m, current: now, coming: coming) }
        typealias Due = (date: String, key: String, want: () -> Int)
        func pay(_ queue: [Due]) {
            for q in queue.enumerated().sorted(by: { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }) { give(q.element.key, q.element.want()) }
        }
        func cardDate(_ id: String) -> String { cardCache[id].map { $0.rolled > 0 ? "" : $0.due } ?? "" }   // fatura vencida vem antes

        for c in cats { give(c.id, calc.envelope(m, c.id).overCash) }                           // 1. o que já saiu da conta a mais
        for c in cats where c.essential { give(c.id, need(c, soon[c.id] ?? 0).need) }           // 2. essenciais

        var debts: [Due] = []                                                                   // 3. o mínimo de cada dívida
        for l in b.loans.values.sorted(by: { $0.id < $1.id }) {
            if let c = cats.first(where: { $0.id == l.cat }) { debts.append((Dates.dayIn(m, max(1, l.day)), c.id, { need(c).need })) }
        }
        for a in cards {
            debts.append((cardDate(a.id), cardKey(a.id), { cardCache[a.id].map { $0.minPayment - calc.envelope(m, cardKey(a.id)).avail } ?? 0 }))
        }
        pay(debts)

        var bills: [Due] = [], sum: [String: Int] = [:]                                         // 4. as outras contas, por vencimento
        for u in comingList(b, m, today: today) where ids.contains(u.cat) {
            let total = sum[u.cat, default: 0] + u.v
            sum[u.cat] = total
            bills.append((u.date, u.cat, { total - calc.envelope(m, u.cat).avail }))
        }
        for c in cats where need(c).due == m { bills.append((m + "-31", c.id, { need(c).need })) }
        pay(bills)

        for c in cats { give(c.id, -calc.envelope(m, c.id).avail) }                             // 5. o resto das faturas (e o que estourou no cartão)
        pay(cards.map { a in (cardDate(a.id), cardKey(a.id), { cardCache[a.id].map { max(0, $0.toPay - calc.envelope(m, cardKey(a.id)).avail) } ?? 0 }) })
        var later: [Due] = []                                                                   // 6. as outras metas: primeiro as com data
        for c in cats { if let due = need(c).due, due > m { later.append((due, c.id, { need(c).need })) } }
        pay(later)
        for c in cats { give(c.id, need(c, soon[c.id] ?? 0).need) }
        if room != nil {                                                                        // o que a pessoa planejou além do que o app pediria
            for key in cats.map(\.id) + cards.map({ cardKey($0.id) }) { give(key, room?[key] ?? 0) }
        }
        return plan
    }

    /// O que continua faltando depois de distribuir: potes e, no mês atual, faturas. Só no iPhone.
    public static func leftOut(_ b: Budget, _ calc: Calc, _ m: String, today: String) -> [LeftOut] {
        let now = Dates.month(today), soon = upcoming(b, m, today: today)
        var out: [LeftOut] = []
        if m == now {
            let uncovered = uncoveredOverCard(b, calc, m)
            for a in b.accountList where a.isCard && !a.archived {
                guard let st = cardStatus(b, calc, a.id, today: today) else { continue }
                let cardNeed = max(0, st.missing - uncovered[a.id, default: 0])
                guard cardNeed > 0 else { continue }
                out.append(LeftOut(key: cardKey(a.id), value: cardNeed, minimum: min(cardNeed, max(0, st.minPayment - st.set))))
            }
        }
        for c in b.catList where !c.hidden {
            let v = targetNeed(c, calc, m, current: now, coming: soon[c.id] ?? 0).need
            if v > 0 { out.append(LeftOut(key: c.id, value: v)) }
        }
        return out
    }

    /// Outras formas de distribuir. Devolve diferenças a aplicar; pode passar do livre, a tela avisa.
    public static func assignLike(_ b: Budget, _ calc: Calc, _ m: String, _ mode: AssignMode) -> [Allocation] {
        let keys = b.catList.filter { !$0.hidden }.map(\.id) + b.accountList.filter { $0.isCard && !$0.archived }.map { cardKey($0.id) }
        let past = (1...3).map { Dates.add(m, -$0) }, had = past.filter { calc.months[$0] != nil }
        return keys.compactMap { k in
            if cardId(k) != nil && mode != .last && mode != .zero { return nil }
            var want = 0
            let came = calc.envelope(m, k).inflow          // imposto da PJ já entrou
            // Dinheiro que o "Parcelei a fatura" levou do cartão para o pote: não é distribuição, não se repete nem se desfaz.
            func parceled(_ month: String) -> Int {
                b.tx.values.reduce(0) { $0 + ($1.moved == 0 || Dates.month($1.date) != month ? 0 : k == "par" ? $1.moved : k == cardKey($1.acc) ? -$1.moved : 0) }
            }
            switch mode {
            case .last: want = calc.envelope(past[0], k).assigned - parceled(past[0])
            case .spent: want = max(0, calc.envelope(past[0], k).spent - came)
            case .avg:
                if !had.isEmpty { want = max(0, Int((Double(had.reduce(0) { $0 + calc.envelope($1, k).spent }) / Double(had.count)).rounded()) - came) }
            case .zero, .need: break
            }
            want += parceled(m)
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
    /// Lança as ocorrências que já venceram. Agendados com `ask` esperam confirmação e nunca entram sozinhos.
    /// O id é fixo por data, igual ao da versão web, para nunca duplicar.
    @discardableResult
    public static func postDue(_ b: inout Budget, today: String) -> Int {
        var count = 0
        for r in b.recList where !r.ask && r.next <= today {
            var date: String? = r.next, k = 0
            while let d = date, d <= today, k < 60 {
                var t = r.tx
                t.id = "r-\(r.id)-\(d)"; t.date = d
                b.put(t)
                date = r.following(d); k += 1
            }
            if let date { b.recs[r.id]?.next = date } else { b.recs[r.id] = nil }
            count += k
        }
        return count + postLoans(&b, today: today)
    }
    /// Dia em que a parcela de `m` debita.
    static func loanDue(_ l: Loan, _ m: String) -> String { Dates.businessDay(Dates.dayIn(m, max(1, l.day))) }
    /// Gasto agendado que sai de uma conta para o pote do empréstimo: ele vale no lugar do débito automático.
    public static func hasSchedule(_ b: Budget, _ cat: String) -> Bool {
        b.recs.values.contains { $0.tx.kind == .expense && $0.tx.cat == cat && !b.isCard($0.tx.acc) }
    }
    /// Lança as parcelas em débito automático. Cada mês é tratado uma vez só: o que a pessoa apagar não volta.
    private static func postLoans(_ b: inout Budget, today: String) -> Int {
        var count = 0
        for l in b.loanList {
            guard let acc = l.acc, var m = l.next, let a = b.accounts[acc], !a.isCard else { continue }
            var k = 0
            while loanDue(l, m) <= today && k < 60 {
                let raw = Dates.dayIn(m, max(1, l.day)), due = loanDue(l, m)
                if !a.archived && loanStatus(b, l).left > 0 && !loanPaidThisMonth(b, l, month: m) && !hasSchedule(b, l.cat) {
                    // Dia útil que cai no mês seguinte: a parcela continua contando no mês dela.
                    b.put(Tx(id: "loan-\(l.id)-\(m)", kind: .expense, acc: acc, cat: l.cat, v: l.parcel, date: Dates.month(due) == m ? due : raw, desc: l.name))
                    count += 1
                }
                m = Dates.add(m, 1); k += 1
            }
            if k > 0 { b.loans[l.id]?.next = m }
        }
        return count
    }

    /// Contas com saldo hoje que ficam sem dinheiro para o que sai delas nos próximos dias. O pote pode estar cheio e a conta, vazia.
    public static func accountGaps(_ b: Budget, today: String, days: Int = 7) -> [AccountGap] {
        let last = Dates.add(days: days, to: today)
        var moves: [String: [(date: String, v: Int, name: String)]] = [:]
        for r in b.recList {
            var date: String? = r.next, k = 0
            while let d = date, d <= last, k < 30 {
                let day = Dates.businessDay(d), name = r.tx.desc.isEmpty ? r.tx.cat.flatMap { b.cats[$0]?.name } ?? "Conta agendada" : r.tx.desc
                if d > today && day <= last {
                    moves[r.tx.acc, default: []].append((day, r.tx.kind == .income ? r.tx.v : -r.tx.v, name))
                    if r.tx.kind == .transfer, let to = r.tx.to { moves[to, default: []].append((day, r.tx.v, name)) }
                }
                date = r.following(d); k += 1
            }
        }
        for l in b.loanList {
            guard let acc = l.acc, let m = l.next, loanStatus(b, l).left > 0, !hasSchedule(b, l.cat), !loanPaidThisMonth(b, l, month: m) else { continue }
            let due = loanDue(l, m)
            if due > today && due <= last { moves[acc, default: []].append((due, -l.parcel, l.name)) }
        }
        return b.accountList.compactMap { a in
            guard !a.isCard, !a.archived, let list = moves[a.id] else { return nil }
            var v = accountBalance(b, a.id), low = 0, first: (date: String, name: String)?
            if v < 0 { return nil }                         // já está no vermelho: tem aviso próprio
            for x in list.sorted(by: { ($0.date, -$0.v) < ($1.date, -$1.v) }) {       // no mesmo dia, entra antes de sair
                v += x.v
                if v < 0 && first == nil { first = (x.date, x.name) }
                low = min(low, v)
            }
            return first.map { AccountGap(id: a.id, date: $0.date, name: $0.name, lack: -low) }
        }
    }
    /// Agendados marcados como "Perguntar antes" cuja data chegou e ainda não foram confirmados.
    public static func pendingConfirmations(_ b: Budget, today: String, includePostponed: Bool = false) -> [Recurring] {
        b.recList.filter { $0.ask && $0.next <= today && (includePostponed || $0.postponed != today) }
    }
    /// Diz se a parcela do empréstimo já tem pagamento suficiente registrado naquele mês.
    public static func loanPaidThisMonth(_ b: Budget, _ loan: Loan, month: String) -> Bool {
        let paid = b.tx.values.reduce(0) { sum, t in
            guard t.isPurchase, Dates.month(t.date) == month, loan.since.isEmpty || t.date >= loan.since else { return sum }
            return sum + t.parts.filter { $0.cat == loan.cat }.reduce(0) { $0 + (t.kind == .refund ? -$1.v : $1.v) }
        }
        return paid * 2 >= max(1, loan.parcel)
    }
    /// Gastos agendados que ainda vão cair no mês, por data.
    static func comingList(_ b: Budget, _ m: String, today: String) -> [(cat: String, date: String, v: Int)] {
        var out: [(cat: String, date: String, v: Int)] = []
        for r in b.recs.values where r.tx.kind == .expense {
            var date: String? = r.next, i = 0
            while let d = date, Dates.month(d) <= m, i < 400 {
                var t = r.tx
                t.date = d
                if d > today || r.ask { for l in expand(t, b.accounts) where l.month == m && l.cat != noCategory { out.append((l.cat, l.date, l.own)) } }
                date = r.following(d); i += 1
            }
        }
        return out.sorted { ($0.date, $0.cat, $0.v) < ($1.date, $1.cat, $1.v) }
    }
    public static func upcoming(_ b: Budget, _ m: String, today: String) -> [String: Int] {
        comingList(b, m, today: today).reduce(into: [:]) { $0[$1.cat, default: 0] += $1.v }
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
        let rel = "+*/".contains(s.first!) || (s.hasPrefix("-") && current >= 0)
        var sum = 0.0, v = rel ? Double(current) : 0        // vezes e dividir vêm antes de mais e menos
        for p in parts {
            let op = "+-*/".contains(p.first!) ? p.first! : "+"
            guard let n = Importer.money("+-*/".contains(p.first!) ? String(p.dropFirst()) : p).map(Double.init), !(op == "/" && n == 0) else { return nil }
            switch op {
            case "+": sum += v; v = n
            case "-": sum += v; v = -n
            case "*": v = v * n / 100
            default: v = v * 100 / n
            }
        }
        v += sum
        return abs(v) <= Double(maxAmount) ? Int((v + 0.5).rounded(.down)) : nil
    }
}
