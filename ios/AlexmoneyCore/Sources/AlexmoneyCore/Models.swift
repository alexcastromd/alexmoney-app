// Dados do orçamento. Todo valor é inteiro, em centavos.
// O formato em JSON é o mesmo da cópia baixada na versão web, nos dois sentidos.
import Foundation

public enum TxKind: String, Codable, Sendable { case expense, income, transfer, refund, start, adjust }
public enum AccountType: String, Codable, Sendable { case cash, card }
public enum GoalKind: String, Codable, Sendable { case month, refill, by }
public enum Frequency: String, Codable, CaseIterable, Sendable { case once, week, month, year }

public struct SplitPart: Codable, Equatable, Sendable {
    public var cat: String?
    public var v: Int
    public init(cat: String? = nil, v: Int = 0) { self.cat = cat; self.v = v }
    enum CodingKeys: String, CodingKey { case cat, v }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(cat, forKey: .cat); try c.encode(v, forKey: .v)
    }
}

public struct Tx: Equatable, Identifiable, Sendable {
    public var id = ""
    public var kind: TxKind = .expense
    public var acc = ""
    public var to: String?
    public var cat: String?
    public var v = 0
    public var date = ""
    public var desc = ""
    /// Total de parcelas e a parcela em que o lançamento começa.
    public var n = 1
    public var first = 1
    /// Fatura escolhida à mão; sem valor, vale a regra do fechamento.
    public var inv: String?
    public var ref: String?
    public var tax = 0
    public var taxCat: String?
    public var split: [SplitPart]?
    /// Conferido com o banco.
    public var clr = false
    /// Observação da pessoa sobre este lançamento.
    public var note = ""
    /// Só em "Fatura parcelada": quanto do dinheiro separado passou do cartão para o pote do parcelamento.
    public var moved = 0
    /// Só em gasto e estorno: a parte do valor que outra pessoa devolve depois, e quem é ela. O pote conta só o resto.
    /// Em renda, `who` sozinho é dinheiro dessa pessoa: paga o que ela deve, e a sobra fica guardada para as próximas contas dela.
    public var share = 0
    public var who = ""
    /// Só em renda: o gasto que esta devolução paga. Entra no livre, mas não é renda nova.
    public var payback: String?

    public init(id: String = "", kind: TxKind = .expense, acc: String = "", to: String? = nil, cat: String? = nil, v: Int = 0, date: String = "", desc: String = "",
                n: Int = 1, first: Int = 1, inv: String? = nil, ref: String? = nil, tax: Int = 0, taxCat: String? = nil, split: [SplitPart]? = nil, clr: Bool = false, note: String = "", moved: Int = 0, share: Int = 0, who: String = "", payback: String? = nil) {
        self.id = id; self.kind = kind; self.acc = acc; self.to = to; self.cat = cat; self.v = v; self.date = date; self.desc = desc
        self.n = n; self.first = first; self.inv = inv; self.ref = ref; self.tax = tax; self.taxCat = taxCat; self.split = split; self.clr = clr; self.note = note; self.moved = moved
        self.share = share; self.who = who; self.payback = payback
    }

    public var isPurchase: Bool { kind == .expense || kind == .refund }
    public var isSplit: Bool { !(split ?? []).isEmpty }
    /// As partes de uma compra; sem divisão, uma só.
    public var parts: [SplitPart] { if let split, !split.isEmpty { return split } else { return [SplitPart(cat: cat, v: v)] } }
    /// Gasto ou estorno com alguma parte ainda sem pote.
    public var lacksPot: Bool { isPurchase && parts.contains { $0.cat == nil || $0.cat == noCategory } }
}

public struct Account: Equatable, Identifiable, Sendable {
    public var id = ""
    public var name = ""
    public var type: AccountType = .cash
    public var close = 1
    public var due = 1
    public var ord = 0.0
    public var archived = false
    public var checked: String?
    /// Do contrato do cartão: pagamento mínimo e juros do rotativo ao mês, em %. Sem valor, vale o padrão de 15%.
    public var minPct: Double?
    public var rate: Double?
    /// Conta de reserva ou investimento fora do caixa operacional dos envelopes.
    public var offBudget = false
    public var minimumPercent: Double { minPct ?? 15 }
    public var revolvingRate: Double { rate ?? 15 }
    public init(id: String = "", name: String, type: AccountType, close: Int = 1, due: Int = 1, ord: Double = 0, archived: Bool = false, checked: String? = nil, minPct: Double? = nil, rate: Double? = nil, offBudget: Bool = false) {
        self.id = id; self.name = name; self.type = type; self.close = close; self.due = due; self.ord = ord; self.archived = archived; self.checked = checked; self.minPct = minPct; self.rate = rate; self.offBudget = type == .cash ? offBudget : false
    }
    public var isCard: Bool { type == .card }
}

public struct Goal: Equatable, Sendable {
    public var t: GoalKind
    public var v: Int
    public var by: String?
    public var rep: Int?
    public var since: String?
    /// Total a juntar: a meta de todo mês para de pedir quando o pote chega nele.
    public var cap: Int?
    /// Meta com data que olha o saldo do pote: o que saiu antes da data volta a ser pedido.
    public var bal: Bool
    public init(t: GoalKind, v: Int, by: String? = nil, rep: Int? = nil, since: String? = nil, cap: Int? = nil, bal: Bool = false) { self.t = t; self.v = v; self.by = by; self.rep = rep; self.since = since; self.cap = cap; self.bal = bal }
}

public struct Pot: Equatable, Identifiable, Sendable {
    public var id = ""
    public var name = ""
    public var group = ""
    public var words = ""
    public var ord = 0.0
    public var hidden = false
    public var target: Goal?
    public var icon: String?
    public var note = ""
    /// Mês em que a meta foi adiada.
    public var snooze: String?
    /// Aparece no Início. Só no iPhone.
    public var pinned = false
    /// Vem antes das dívidas na sugestão de divisão. Só no iPhone.
    public var essential = false
    public init(id: String = "", name: String, group: String = "", words: String = "", ord: Double = 0, hidden: Bool = false, target: Goal? = nil, icon: String? = nil, note: String = "", snooze: String? = nil, pinned: Bool = false, essential: Bool = false) {
        self.id = id; self.name = name; self.group = group; self.words = words; self.ord = ord; self.hidden = hidden; self.target = target; self.icon = icon; self.note = note; self.snooze = snooze; self.pinned = pinned; self.essential = essential
    }
}

public struct Loan: Equatable, Identifiable, Sendable {
    public var id = ""
    public var name = ""
    public var cat = ""
    public var parcel = 0
    public var left = 0
    /// Juros ao mês, em %.
    public var rate = 0.0
    public var day = 1
    public var since = ""
    /// Conta de onde a parcela debita sozinha; sem valor, a pessoa registra o pagamento.
    public var acc: String?
    /// Próximo mês ("AAAA-MM") que o débito automático ainda vai lançar.
    public var next: String?
    public init(id: String = "", name: String = "", cat: String, parcel: Int, left: Int, rate: Double = 0, day: Int = 1, since: String, acc: String? = nil, next: String? = nil) {
        self.id = id; self.name = name; self.cat = cat; self.parcel = parcel; self.left = left; self.rate = rate; self.day = day; self.since = since; self.acc = acc; self.next = next
    }
}

/// Modelo de um lançamento que se repete ou que ainda vai entrar uma vez.
public struct Recurring: Equatable, Identifiable, Sendable {
    public var id = ""
    public var tx: Tx
    public var freq: Frequency
    public var day: Int
    public var next: String
    /// Quando verdadeiro, pergunta antes de lançar na data em vez de lançar sozinho.
    public var ask = false
    /// Data (AAAA-MM-DD) em que a pessoa tocou "Ainda não" para ocultar o aviso só naquele dia.
    public var postponed: String?
    /// Só no mensal: cai no enésimo dia útil do mês, e não num dia fixo.
    public var nth: Int?
    public init(id: String = "", tx: Tx, freq: Frequency, day: Int? = nil, next: String, ask: Bool = false, postponed: String? = nil, nth: Int? = nil) {
        self.id = id; self.tx = tx; self.freq = freq; self.day = day ?? Dates.day(next); self.next = next; self.ask = ask; self.postponed = postponed
        self.nth = freq == .month ? nth : nil
    }
    /// A vez seguinte à de `date`; nada, se for uma vez só.
    public func following(_ date: String) -> String? {
        if freq == .month, let nth { return Dates.businessDay(nth, of: Dates.add(Dates.month(date), 1)) }
        return Engine.nextDate(freq, day: day, after: date)
    }
}

/// Configuração de provisão seletiva (acúmulo mês a mês) de um envelope.
/// `enabled = false` fica salvo explicitamente para a sincronização nunca ressuscitar uma opção desativada.
public struct EnvelopeRollover: Equatable, Sendable {
    public var enabled: Bool
    /// Mês de início do acúmulo ("AAAA-MM"). Nunca retroage antes deste mês.
    public var since: String
    public init(enabled: Bool = true, since: String) {
        self.enabled = enabled
        self.since = since
    }
}

public struct Settings: Equatable, Sendable {
    public var taxCat: String?
    public var taxPct = 0.0
    /// Para onde vai o próximo dinheiro. Só no iPhone.
    public var plan: IncomePlan?
    /// Piso mínimo de renda mensal líquida (opcional, útil para renda variável nos Envelopes).
    public var incomeFloor: Int?
    public init(taxCat: String? = nil, taxPct: Double = 0, plan: IncomePlan? = nil, incomeFloor: Int? = nil) {
        self.taxCat = taxCat; self.taxPct = taxPct; self.plan = plan; self.incomeFloor = incomeFloor
    }
}

public struct Budget: Equatable, Sendable {
    public var settings = Settings()
    public var groups: [String] = []
    public var accounts: [String: Account] = [:]
    public var cats: [String: Pot] = [:]
    public var loans: [String: Loan] = [:]
    public var recs: [String: Recurring] = [:]
    /// Mês → pote → valor distribuído. A fatura de um cartão usa a chave `cardKey`.
    public var assigned: [String: [String: Int]] = [:]
    /// Só no Modo Envelopes: mês → `envelopeTotalKey` ou pote → valor. Não mexe no dinheiro.
    public var envelopes: [String: [String: Int]] = [:]
    /// Só no Modo Envelopes: pote → provisão seletiva (acúmulo positivo a partir de `since`).
    public var envelopeRollovers: [String: EnvelopeRollover] = [:]
    public var tx: [String: Tx] = [:]
    public init() {}

    public var isEmpty: Bool { cats.isEmpty }
    public var txList: [Tx] { tx.values.sorted { ($0.date, $0.id) < ($1.date, $1.id) } }
    public var accountList: [Account] { accounts.values.sorted { ($0.ord, $0.id) < ($1.ord, $1.id) } }
    public var catList: [Pot] { cats.values.sorted { ($0.ord, $0.id) < ($1.ord, $1.id) } }
    public var loanList: [Loan] { loans.values.sorted { ($0.name, $0.id) < ($1.name, $1.id) } }
    public var recList: [Recurring] { recs.values.sorted { ($0.next, $0.id) < ($1.next, $1.id) } }
    /// Grupos na ordem escolhida, mais os que só aparecem em potes.
    public var groupList: [String] {
        var out = groups
        for c in catList where !out.contains(c.group) { out.append(c.group) }
        return out
    }
    public func isCard(_ id: String?) -> Bool { id.flatMap { accounts[$0] }?.isCard ?? false }

    public static func newId() -> String {
        String(Int(Date().timeIntervalSince1970 * 1000), radix: 36) + String((0..<5).compactMap { _ in "abcdefghijklmnopqrstuvwxyz0123456789".randomElement() })
    }

    @discardableResult
    public mutating func put(_ t: Tx) -> String {
        var t = t
        if t.id.isEmpty { t.id = Self.newId() }
        tx[t.id] = t
        return t.id
    }
    public mutating func assign(_ month: String, _ key: String, _ v: Int) { assigned[month, default: [:]][key] = v == 0 ? nil : v }
    public mutating func add(_ plan: [Allocation], in month: String) {
        for a in plan { assign(month, a.key, (assigned[month]?[a.key] ?? 0) + a.value) }
    }
}

public struct Allocation: Equatable, Identifiable, Sendable {
    public var key: String
    public var value: Int
    public var id: String { key }
    public init(_ key: String, _ value: Int) { self.key = key; self.value = value }
}
