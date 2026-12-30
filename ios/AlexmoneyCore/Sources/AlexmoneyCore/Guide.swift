// Guia do começo: guarda as respostas e monta o orçamento inicial. As mesmas regras de app/guide.js.
import Foundation

public struct Guide: Codable, Equatable, Sendable {
    public enum Step: Int, Codable, CaseIterable, Sendable { case start, cash, cards, income, loans, pots, give }

    public struct Cash: Codable, Equatable, Identifiable, Sendable {
        public var id: String, name = "", v = 0, negative = false
        public init(id: String = Budget.newId(), name: String = "", v: Int = 0, negative: Bool = false) { self.id = id; self.name = name; self.v = v; self.negative = negative }
        var isBlank: Bool { name.isBlank && v == 0 && !negative }
    }
    public struct Card: Codable, Equatable, Identifiable, Sendable {
        public var id: String, name = "", close: Int?, due: Int?, closed = 0, open = 0
        public init(id: String = Budget.newId(), name: String = "", close: Int? = nil, due: Int? = nil, closed: Int = 0, open: Int = 0) {
            self.id = id; self.name = name; self.close = close; self.due = due; self.closed = closed; self.open = open
        }
        var isBlank: Bool { name.isBlank && close == nil && due == nil && closed == 0 && open == 0 }
    }
    public struct Income: Codable, Equatable, Identifiable, Sendable {
        public var id: String, desc = "", v = 0, day: Int?, acc = "", company = false
        public init(id: String = Budget.newId(), desc: String = "", v: Int = 0, day: Int? = nil, acc: String = "", company: Bool = false) {
            self.id = id; self.desc = desc; self.v = v; self.day = day; self.acc = acc; self.company = company
        }
        var isBlank: Bool { desc.isBlank && v == 0 && day == nil && !company }
    }
    public struct Debt: Codable, Equatable, Identifiable, Sendable {
        public var id: String, name = "", parcel = 0, left: Int?, day: Int?
        public init(id: String = Budget.newId(), name: String = "", parcel: Int = 0, left: Int? = nil, day: Int? = nil) { self.id = id; self.name = name; self.parcel = parcel; self.left = left; self.day = day }
        var isBlank: Bool { name.isBlank && parcel == 0 && left == nil && day == nil }
    }
    public struct Answer: Codable, Equatable, Sendable {
        public var v = 0, done = false
        public init(v: Int = 0, done: Bool = false) { self.v = v; self.done = done }
    }
    public struct Extra: Codable, Equatable, Identifiable, Sendable {
        public var id: String, name = "", answer = Answer()
        public init(id: String = Budget.newId(), name: String = "", answer: Answer = Answer()) { self.id = id; self.name = name; self.answer = answer }
        var isBlank: Bool { name.isBlank && answer == Answer() }
    }

    public var step = Step.start
    public var day: String
    /// Começar no dia 1, e não hoje.
    public var fromFirst = false
    public var cash = [Cash()]
    public var cards = [Card()]
    public var income = [Income()]
    public var loans = [Debt()]
    public var pots: [String: Answer] = [:]
    public var extra: [Extra] = []
    public var give: [String: Int] = [:]

    public init(today: String) { day = today }

    public var filledCash: [Cash] { cash.filter { !$0.isBlank } }
    public var filledCards: [Card] { cards.filter { !$0.isBlank } }
    public var filledIncome: [Income] { income.filter { !$0.isBlank } }
    public var filledLoans: [Debt] { loans.filter { !$0.isBlank } }
    public var given: Int { give.values.reduce(0, +) }

    /// Outro dia: os saldos precisam ser revistos.
    public mutating func resume(today: String) {
        if day == today { return }
        day = today
        if step.rawValue > Step.cash.rawValue { step = .cash }
    }

    /// Potes que têm dinheiro por regra própria não entram na pergunta "quanto por mês".
    public static func askable(_ b: Budget) -> [Pot] { b.catList.filter { !$0.hidden && !["jur", "par", b.settings.taxCat].contains($0.id) } }

    /// Quanto a pessoa planeja gastar por mês, com as parcelas dos empréstimos, e quanto entra, já sem o imposto da PJ.
    public func monthly(on b: Budget) -> (plan: Int, income: Int) {
        let asked = Set(Self.askable(b).map(\.id))
        let plan = pots.reduce(0) { $0 + (asked.contains($1.key) ? $1.value.v : 0) } + extra.reduce(0) { $0 + $1.answer.v } + loans.reduce(0) { $0 + $1.parcel }
        return (plan, income.reduce(0) { $0 + $1.v - tax(of: $1, on: b) })
    }
    private func tax(of r: Income, on b: Budget) -> Int { r.company && b.settings.taxCat != nil ? Int((Double(r.v) * b.settings.taxPct / 100).rounded()) : 0 }

    /// O que falta corrigir na etapa.
    public func problem(_ at: Step? = nil, envelopes: Bool = false) -> String? {
        func bad(_ d: Int?) -> Bool { d.map { !(1...31).contains($0) } ?? true }
        func wrong(_ v: Int) -> Bool { v < 0 || v > maxAmount }
        switch at ?? step {
        case .start, .give: break
        case .cash:
            if filledCash.isEmpty { return "Informe pelo menos uma conta. Dinheiro na carteira também vale." }
            for a in filledCash {
                if a.name.isBlank { return "Dê um nome para cada conta." }
                if wrong(a.v) { return "Confira o saldo de \(a.name)." }
            }
        case .cards:
            for c in cards where !c.isBlank {
                if c.name.isBlank { return "Dê um nome para cada cartão." }
                if bad(c.close) || bad(c.due) { return "Informe os dias de fechamento e vencimento de \(c.name), de 1 a 31." }
                if c.close == c.due { return "Em \(c.name), fechamento e vencimento não podem ser no mesmo dia." }
                if wrong(c.closed) || wrong(c.open) { return "Confira os valores da fatura de \(c.name)." }
            }
        case .income:
            for r in income where !r.isBlank { if r.v == 0 || wrong(r.v) || bad(r.day) { return "Informe o valor e o dia de cada renda." } }
        case .loans:
            for l in loans where !l.isBlank {
                if l.name.isBlank || l.parcel == 0 || wrong(l.parcel) || !(1...1200).contains(l.left ?? 0) { return "Preencha nome, valor da parcela e quantas parcelas faltam." }
                if l.day != nil && bad(l.day) { return "O dia do vencimento vai de 1 a 31." }
            }
        case .pots:
            let item = envelopes ? "envelope" : "pote"
            let items = envelopes ? "envelopes" : "potes"
            if pots.values.contains(where: { wrong($0.v) }) { return "Confira os valores dos \(items)." }
            for p in extra where !p.isBlank { if p.name.isBlank || wrong(p.answer.v) { return "Dê um nome e um valor para cada \(item) novo." } }
        }
        return nil
    }

    // Os do dia a dia pedem o que falta para voltar ao valor; os outros acumulam de um mês para o outro.
    private static let refill: Set<String> = ["mer", "com", "tra", "sau", "laz", "rou", "pre", "est"]

    /// Monta o orçamento a partir das respostas, ainda sem distribuir. `base` traz os potes já existentes.
    public func build(on base: Budget, today: String) -> Budget {
        var b = base
        let m = Dates.month(today), begin = fromFirst ? "\(m)-01" : today
        var ord = 0.0
        for a in filledCash {
            b.accounts[a.id] = Account(id: a.id, name: a.name.trimmed, type: .cash, ord: ord)
            b.put(Tx(id: a.id + "s", kind: .start, acc: a.id, v: a.negative ? -a.v : a.v, date: begin, desc: "Saldo inicial"))
            ord += 1
        }
        for c in cards where !c.isBlank {
            let card = Account(id: c.id, name: c.name.trimmed, type: .card, close: c.close ?? 1, due: c.due ?? 1, ord: ord), inv = Engine.invoiceOf(card, today)
            b.accounts[c.id] = card
            if c.closed > 0 { b.put(Tx(id: c.id + "p", kind: .start, acc: c.id, v: c.closed, date: today, desc: "Fatura fechada que já existia", inv: Dates.add(inv, -1))) }
            if c.open > 0 { b.put(Tx(id: c.id + "o", kind: .start, acc: c.id, v: c.open, date: today, desc: "Fatura aberta que já existia", inv: inv)) }
            ord += 1
        }
        for r in income where !r.isBlank {
            let d = r.day ?? 1, here = Dates.dayIn(m, d), known = filledCash.contains { $0.id == r.acc }
            let tax = tax(of: r, on: b)
            let tx = Tx(kind: .income, acc: known ? r.acc : filledCash.first?.id ?? "", v: r.v, desc: r.desc.isBlank ? "Renda" : r.desc.trimmed, tax: tax, taxCat: tax > 0 ? b.settings.taxCat : nil)
            b.recs[r.id] = Recurring(id: r.id, tx: tx, freq: .month, day: d, next: here > today ? here : Dates.dayIn(Dates.add(m, 1), d))
        }
        func goal(_ t: GoalKind, _ v: Int) -> Goal { Goal(t: t, v: v, since: m) }
        func group(_ name: String) -> String { if !b.groups.contains(name) { b.groups.append(name) }; return name }
        for l in loans where !l.isBlank {
            let cat = l.id + "c", name = l.name.trimmed
            b.loans[l.id] = Loan(id: l.id, name: name, cat: cat, parcel: l.parcel, left: l.left ?? 1, day: l.day ?? 1, since: today)
            let paid = l.day.map { Dates.dayIn(m, $0) < today } ?? false          // a parcela deste mês já passou
            b.cats[cat] = Pot(id: cat, name: name, group: group("Dívidas"), words: Importer.plain(name), ord: 60, target: goal(.month, l.parcel), snooze: paid ? m : nil)
        }
        for (id, p) in pots where p.v > 0 && b.cats[id] != nil {
            b.cats[id]?.target = goal(Self.refill.contains(id) ? .refill : .month, p.v)
            b.cats[id]?.snooze = p.done ? m : nil
        }
        for (i, p) in extra.filter({ !$0.isBlank }).enumerated() {
            b.cats[p.id] = Pot(id: p.id, name: p.name.trimmed, group: group("Pessoal"), ord: Double(50 + i), target: p.answer.v > 0 ? goal(.month, p.answer.v) : nil, snooze: p.answer.done ? m : nil)
        }
        return b
    }

    /// Quanto há para distribuir e a sugestão, na ordem de Engine.autoAssign.
    public struct Preview: Sendable {
        public var budget: Budget
        public var money: Int
        /// Renda que ainda cai neste mês.
        public var coming: Int
        public var rows: [Item]
        public struct Item: Identifiable, Sendable {
            public var id: String, name: String, need: Int, done: Bool, plan: Int
        }
    }
    public func preview(on base: Budget, today: String) -> Preview {
        let b = build(on: base, today: today), m = Dates.month(today), calc = Engine.compute(b, until: Dates.add(m, 12))
        let plan = Engine.autoAssign(b, m, today: today).reduce(into: [String: Int]()) { $0[$1.key, default: 0] += $1.value }
        var rows: [Preview.Item] = []
        for a in b.accountList where a.isCard {
            rows.append(.init(id: cardKey(a.id), name: "Fatura \(a.name)", need: Engine.cardStatus(b, calc, a.id, today: today)?.toPay ?? 0, done: false, plan: plan[cardKey(a.id)] ?? 0))
        }
        for c in b.catList where c.target != nil || plan[c.id] != nil {
            rows.append(.init(id: c.id, name: c.name, need: c.target?.v ?? 0, done: c.snooze == m, plan: plan[c.id] ?? 0))
        }
        let coming = b.recs.values.filter { Dates.month($0.next) == m }.reduce(0) { $0 + $1.tx.v - $1.tx.tax }
        return Preview(budget: b, money: Engine.free(calc, m), coming: coming, rows: rows)
    }

    /// Junta o que a pessoa distribuiu ao orçamento montado (no Modo Potes) ou cria os envelopes do mês (no Modo Envelopes).
    public func finish(on base: Budget, today: String, envelopes: Bool = false) -> Budget {
        var b = build(on: base, today: today)
        let m = Dates.month(today)
        if envelopes {
            var values: [String: Int] = [:]
            for (id, a) in pots where a.v > 0 && b.cats[id] != nil {
                values[id] = a.v
            }
            for p in extra where !p.isBlank && p.answer.v > 0 {
                values[p.id] = p.answer.v
            }
            for l in loans where !l.isBlank && l.parcel > 0 {
                values[l.id + "c"] = l.parcel
            }
            if !values.isEmpty {
                b.setEnvelopes(m, total: values.values.reduce(0, +), values: values)
            }
            return b
        }
        for (key, v) in give where v > 0 { b.assign(m, key, v) }
        return b
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var isBlank: Bool { trimmed.isEmpty }
}
