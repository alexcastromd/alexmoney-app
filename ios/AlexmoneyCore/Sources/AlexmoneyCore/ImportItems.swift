// O que o JSON traz além de lançamentos: contas, cartões, potes, empréstimos e agendados. O formato está em docs/IMPORTAR.md.
import Foundation

public struct AccountRow: Equatable, Sendable {
    public var key = Budget.newId()
    public var name: String, type: AccountType
    public var close = 1, due = 1
    /// Conta: saldo e o dia dele (sem dia, hoje). Cartão: o que já se deve na fatura fechada e na aberta.
    public var balance = 0
    public var date: String?
    public var closed = 0, open = 0
    public var minPct: Double?
    public var rate: Double?
}

public struct PotRow: Equatable, Sendable {
    public var key = Budget.newId()
    public var name: String
    public var group: String?
    public var icon: String? = nil
    /// Preenchido quando o JSON trouxe uma chave de ícone desconhecida, para avisar sem recusar o pote.
    public var unknownIcon: String? = nil
    /// Posição desejada dentro do grupo (opcional).
    public var order: Int? = nil
    public var words: [String] = []
    public var goal: Goal?
    /// Dinheiro que já está separado para este pote. Só vale para pote novo.
    public var saved = 0
}

/// Um empréstimo no arquivo. Sem juros ou dia, ficam os que o app já tem.
public struct LoanRow: Equatable, Sendable {
    public var name: String, parcel: Int, left: Int
    public var rate: Double?
    public var day: Int?
}

public struct ScheduleRow: Equatable, Sendable {
    public var key = Budget.newId()
    public var kind = TxKind.expense
    public var v: Int, desc: String
    public var acc: String?, to: String?, cat: String?
    public var n = 1, note = "", pj = false
    public var freq = Frequency.once
    public var next: String
    public var ask: Bool? = nil
}

public struct ImportItem: Equatable, Identifiable, Sendable {
    public enum What: Equatable, Sendable { case account(AccountRow), pot(PotRow), loan(LoanRow), schedule(ScheduleRow) }
    public var id = 0
    public var what: What
    public var on = true
    /// Contas e potes entram antes dos lançamentos, que podem citar os dois.
    public var first: Bool { switch what { case .account, .pot: return true; case .loan, .schedule: return false } }
}

/// Uma linha do bloco "distribuicao" no JSON: substitui o valor distribuído no pote ou reserva do cartão naquele mês.
public struct DistributionRow: Equatable, Sendable {
    public enum TargetKind: Equatable, Sendable { case pot, card }
    public var month: String
    public var kind: TargetKind
    public var name: String
    /// Total distribuído no mês, em centavos (>= 0; zero zera).
    public var value: Int
    public init(month: String, kind: TargetKind, name: String, value: Int) {
        self.month = month; self.kind = kind; self.name = name; self.value = value
    }
}

extension Importer {
    /// As listas que não são de lançamentos, na ordem em que entram.
    private static let readers: [(keys: [String], label: String, read: (JSONValue) -> Result<ImportItem.What, Invalid>)] = [
        (["contas"], "Conta", { jsonAccount($0, .cash).map { .account($0) } }),
        (["cartoes"], "Cartão", { jsonAccount($0, .card).map { .account($0) } }),
        (["potes"], "Pote", { jsonPot($0).map { .pot($0) } }),
        (["emprestimos", "emprestimo"], "Empréstimo", { jsonLoan($0).map { .loan($0) } }),
        (["agendados"], "Agendado", { jsonSchedule($0).map { .schedule($0) } }),
    ]
    static let itemKeys = Set(readers.flatMap(\.keys))
    static let distributionKeys: Set<String> = ["distribuicao", "distribuicoes"]
    static let groupKeys: Set<String> = ["grupos"]

    static func groups(_ o: Fields) -> (groups: [String], rejected: [RejectedItem], found: Bool) {
        guard let raw = o.all["grupos"] else { return ([], [], false) }
        guard case .list(let list) = raw else {
            return ([], [RejectedItem(id: 0, title: "Grupos", reason: "O campo \"grupos\" precisa ser uma lista.")], true)
        }
        var out: [String] = [], seen: Set<String> = [], rejected: [RejectedItem] = []
        for (idx, item) in list.enumerated() {
            guard case .text(let rawName) = item else {
                rejected.append(RejectedItem(id: rejected.count, title: "Grupo #\(idx + 1)", reason: "Nome de grupo inválido."))
                continue
            }
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty { continue }
            let key = plain(name)
            if seen.insert(key).inserted { out.append(name) }
        }
        return (out, rejected, true)
    }

    static func items(_ o: Fields) -> (items: [ImportItem], rejected: [RejectedItem]) {
        var out: [ImportItem] = [], rejected: [RejectedItem] = []
        for r in readers {
            for k in r.keys {
                var list: [JSONValue] = []
                if case .list(let l)? = o.all[k] { list = l } else if case .object? = o.all[k] { list = [o.all[k]!] }
                for x in list {
                    switch r.read(x) {
                    case .success(let w): out.append(ImportItem(id: out.count, what: w))
                    case .failure(let e):
                        let title = Fields(x)?.text("descricao", "nome", "name") ?? r.label
                        rejected.append(RejectedItem(id: rejected.count, title: title, reason: e.message))
                    }
                }
            }
        }
        return (out, rejected)
    }

    static func distributions(_ o: Fields) -> (rows: [DistributionRow], rejected: [RejectedItem], found: Bool) {
        var out: [DistributionRow] = [], rejected: [RejectedItem] = [], found = false
        for k in ["distribuicao", "distribuicoes"] {
            guard let raw = o.all[k] else { continue }
            found = true
            let list: [JSONValue]
            switch raw {
            case .list(let l): list = l
            case .object: list = [raw]
            default:
                rejected.append(RejectedItem(id: rejected.count, title: "Distribuição", reason: "O campo \"distribuicao\" precisa ser uma lista."))
                continue
            }
            for (idx, x) in list.enumerated() {
                switch jsonDistribution(x) {
                case .success(let row): out.append(row)
                case .failure(let e):
                    let f = Fields(x)
                    let target = f?.text("pote") ?? f?.text("cartao")
                    let mes = f?.text("mes")
                    let title: String
                    if let target, let mes { title = "\(target) (\(mes))" }
                    else if let target { title = target }
                    else if let mes { title = "Distribuição (\(mes))" }
                    else { title = "Distribuição #\(idx + 1)" }
                    rejected.append(RejectedItem(id: rejected.count, title: title, reason: e.message))
                }
            }
        }
        return (out, rejected, found)
    }

    private static func jsonDistribution(_ item: JSONValue) -> Result<DistributionRow, Invalid> {
        guard let o = Fields(item) else { return .failure(Invalid("Linha de distribuição inválida.")) }
        guard let rawMonth = o.text("mes") else { return .failure(Invalid("Falta o mês (use AAAA-MM).")) }
        guard Dates.isReasonableMonth(rawMonth) else { return .failure(Invalid("Mês inválido (\(rawMonth)). Use AAAA-MM.")) }
        let potName = o.text("pote")
        let cardName = o.text("cartao")
        if potName != nil && cardName != nil {
            return .failure(Invalid("Informe só pote ou só cartão na mesma linha, não os dois."))
        }
        guard potName != nil || cardName != nil else {
            return .failure(Invalid("Informe o nome do pote ou do cartão."))
        }
        guard let rawVal = o.all["valor"] else { return .failure(Invalid("Falta o valor.")) }
        let centsValue: Int
        switch rawVal {
        case .number(let d):
            guard d.isFinite else { return .failure(Invalid("Valor inválido.")) }
            if d < 0 { return .failure(Invalid("Valor não pode ser negativo.")) }
            guard d * 100 <= Double(maxAmount) else { return .failure(Invalid("Valor muito alto.")) }
            centsValue = Int((d * 100 + 0.5).rounded(.down))
        case .text(let raw):
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return .failure(Invalid("Falta o valor.")) }
            guard let v = money(trimmed) else { return .failure(Invalid("Valor inválido (\(trimmed)).")) }
            let hasNegSign = trimmed.hasPrefix("-") || trimmed.hasPrefix("\u{2212}") || trimmed.hasPrefix("\u{2013}")
                || trimmed.hasSuffix("-") || (trimmed.hasPrefix("(") && trimmed.hasSuffix(")")) || trimmed.uppercased().hasSuffix("D")
            if v < 0 || hasNegSign { return .failure(Invalid("Valor não pode ser negativo.")) }
            centsValue = v
        default:
            return .failure(Invalid("Valor inválido."))
        }
        let kind: DistributionRow.TargetKind = potName != nil ? .pot : .card
        return .success(DistributionRow(month: rawMonth, kind: kind, name: potName ?? cardName!, value: centsValue))
    }

    /// O nome da conta diz que é conta, para não se confundir com o cartão do mesmo banco.
    public static func cashName(_ bank: String) -> String {
        let q = plain(bank)
        return ["carteira", "dinheiro", "poupanca", "cofre", "conta"].contains { q.contains($0) } ? bank : "\(bank) conta"
    }

    private static func dayOf(_ s: String?) -> Int? { s.flatMap { Int($0) }.flatMap { (1...31).contains($0) ? $0 : nil } }

    private static func jsonAccount(_ item: JSONValue, _ type: AccountType) -> Result<AccountRow, Invalid> {
        guard let o = Fields(item), let name = o.text("nome") else { return .failure(Invalid("Falta o nome.")) }
        if type == .cash {
            var r = AccountRow(name: cashName(name), type: .cash)
            if o.text("saldo") != nil {
                guard let v = o.cents("saldo") else { return .failure(Invalid("Saldo inválido.")) }
                r.balance = v
            }
            if let d = o.text("data") {
                guard let parsed = toDate(d) else { return .failure(Invalid("Data inválida (\(d)).")) }
                r.date = parsed
            }
            return .success(r)
        }
        guard let close = dayOf(o.text("fechamento")), let due = dayOf(o.text("vencimento")) else {
            return .failure(Invalid("Informe os dias de fechamento e vencimento (1 a 31)."))
        }
        if close == due { return .failure(Invalid("Fechamento e vencimento não podem ser no mesmo dia.")) }
        var r = AccountRow(name: name, type: .card, close: close, due: due)
        r.closed = max(0, o.cents("fatura fechada") ?? 0); r.open = max(0, o.cents("fatura aberta") ?? 0)
        func percent(_ s: String?) -> Double? { s.flatMap { Double($0.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) } }
        r.minPct = percent(o.text("minimo")).flatMap { (1...100).contains($0) ? $0 : nil }
        r.rate = percent(o.text("juros")).flatMap { (0...30).contains($0) ? $0 : nil }
        return .success(r)
    }

    private static let goals: [String: GoalKind] = ["mensal": .month, "completar": .refill, "data": .by]
    private static func jsonPot(_ item: JSONValue) -> Result<PotRow, Invalid> {
        guard let o = Fields(item), let name = o.text("nome") else { return .failure(Invalid("Falta o nome do pote.")) }
        var r = PotRow(name: name, group: o.text("grupo"))
        if let rawIcon = o.text("icone", "icon") {
            let norm = plain(rawIcon)
            if PotIcons.isValid(norm) { r.icon = norm } else { r.unknownIcon = rawIcon }
        }
        if let rawOrder = o.all["ordem"] ?? o.all["order"] {
            switch rawOrder {
            case .number(let d):
                guard d.isFinite, d == d.rounded(), d >= 0, d <= 100_000 else {
                    return .failure(Invalid("Ordem inválida no pote."))
                }
                r.order = Int(d)
            case .text(let s):
                let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    guard let v = Int(trimmed), v >= 0, v <= 100_000 else {
                        return .failure(Invalid("Ordem inválida no pote."))
                    }
                    r.order = v
                }
            case .other:
                break
            default:
                return .failure(Invalid("Ordem inválida no pote."))
            }
        }
        r.words = (o.text("palavras") ?? "").split(separator: ",").map { plain(String($0)) }.filter { !$0.isEmpty }
        r.saved = max(0, o.cents("guardado") ?? 0)
        if let m = Fields(o.all["meta"]) {
            guard let t = m.text("tipo").flatMap({ goals[plain($0)] }), let v = m.cents("valor"), v > 0 else {
                return .failure(Invalid("Meta inválida."))
            }
            var g = Goal(t: t, v: v)
            if t == .by {
                guard let by = m.text("ate").flatMap({ Dates.isMonth($0) ? $0 : toDate($0).map(Dates.month) }) else {
                    return .failure(Invalid("Data da meta inválida."))
                }
                g.by = by; g.rep = m.text("repete").map(plain) == "ano" ? 12 : nil
            }
            if t == .month, let cap = m.cents("total"), cap > 0 { g.cap = cap }
            r.goal = g
        }
        return .success(r)
    }

    private static func jsonLoan(_ item: JSONValue) -> Result<LoanRow, Invalid> {
        guard let o = Fields(item), let name = o.text("nome", "name") else { return .failure(Invalid("Falta o nome do empréstimo.")) }
        guard let parcel = o.cents("parcela", "valor da parcela"), parcel > 0 else { return .failure(Invalid("Valor da parcela inválido.")) }
        guard let left = o.text("faltam", "parcelas restantes").flatMap({ Int($0) }), (1...1200).contains(left) else {
            return .failure(Invalid("Faltam precisa ser de 1 a 1200 parcelas."))
        }
        var row = LoanRow(name: name, parcel: parcel, left: left)
        if let s = o.text("juros", "juros ao mes") {
            guard let r = Double(s.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)), r >= 0, r <= 30 else {
                return .failure(Invalid("Juros precisam estar entre 0 e 30% ao mês."))
            }
            row.rate = r
        }
        if let s = o.text("dia") {
            guard let d = dayOf(s) else { return .failure(Invalid("Dia de vencimento inválido (\(s)).")) }
            row.day = d
        }
        return .success(row)
    }

    private static let repeats: [String: Frequency] = ["nao": .once, "semana": .week, "mes": .month, "ano": .year]
    private static func jsonSchedule(_ item: JSONValue) -> Result<ScheduleRow, Invalid> {
        guard let o = Fields(item) else { return .failure(Invalid("Agendado inválido.")) }
        guard let rawDate = o.text("proxima", "data"), let next = toDate(rawDate) else {
            return .failure(Invalid("Data inválida\(o.text("proxima", "data").map { " (\($0))" } ?? "")."))
        }
        guard let v = o.cents("valor"), v != 0 else { return .failure(Invalid("Valor precisa ser diferente de zero.")) }
        var r = ScheduleRow(v: abs(v), desc: o.text("descricao", "nome") ?? "", next: next)
        if let s = o.text("tipo") {
            guard let k = kinds[plain(s)], k != .refund else { return .failure(Invalid("Tipo \"\(s)\" não aceito em agendado.")) }
            r.kind = k
        }
        if let s = o.text("repete") {
            guard let f = repeats[plain(s)] else { return .failure(Invalid("Repetição \"\(s)\" não aceita (use nao, semana, mes ou ano).")) }
            r.freq = f
        }
        if let s = o.text("parcelas") {
            guard let n = Int(s), (1...48).contains(n), n == 1 || r.freq == .once else {
                return .failure(Invalid("Parcelas só valem de 1 a 48 quando não se repete."))
            }
            r.n = n
        }
        r.acc = o.text("conta", "cartao"); r.to = o.text("para"); r.cat = o.text("pote")
        r.note = o.text("observacao") ?? ""; r.pj = o.flag("pj")
        if o.all["perguntar"] != nil { r.ask = o.flag("perguntar") }
        return .success(r)
    }
}

extension Budget {
    private func same(_ a: String, _ b: String) -> Bool { Importer.plain(a) == Importer.plain(b) }
    public func pot(named name: String) -> Pot? { catList.first { same($0.name, name) && !$0.hidden } ?? catList.first { same($0.name, name) } }
    /// O empréstimo de mesmo nome, se já existe: importar atualiza em vez de criar outro.
    public func loan(named name: String) -> Loan? { loanList.first { same($0.name, name) } }
    /// `cash`: renda e transferência saem de conta. "Nubank" acha "Nubank conta" se o outro for cartão.
    func account(named name: String, cash: Bool, aliases: [String: String] = [:]) -> Account? {
        let p = Importer.plain(name)
        if !cash, let id = aliases["card:\(p)"], let a = accounts[id], !a.archived { return a }
        if let id = aliases["cash:\(p)"], let a = accounts[id], !a.archived { return a }
        if let id = aliases[p], let a = accounts[id], !a.archived, (!cash || !a.isCard) { return a }
        let open = accountList.filter { !$0.archived && (!cash || !$0.isCard) }
        return open.first { same($0.name, name) } ?? open.first { same($0.name, Importer.cashName(name)) }
    }
    private func recurring(like r: ScheduleRow) -> Recurring? { r.desc.isEmpty ? nil : recList.first { $0.tx.kind == r.kind && $0.freq == r.freq && same($0.tx.desc, r.desc) } }
    /// O imposto que a renda da PJ separa, pela porcentagem de Configurações.
    func companyTax(_ v: Int) -> Int { settings.taxCat == nil ? 0 : min(v, max(0, Int((Double(v) * settings.taxPct / 100).rounded()))) }

    /// Já existe um item com esse nome: importar muda o que está lá.
    public func has(_ item: ImportItem) -> Bool {
        switch item.what {
        case .account(let r): return accounts.values.contains { $0.type == r.type && same($0.name, r.name) }
        case .pot(let r): return pot(named: r.name) != nil
        case .loan(let r): return loan(named: r.name) != nil
        case .schedule(let r): return recurring(like: r) != nil
        }
    }

    /// Verdadeiro se já existe conta ou cartão do OUTRO tipo com o mesmo nome.
    public func collidesOtherType(_ r: AccountRow) -> Bool {
        accounts.values.contains { $0.type != r.type && same($0.name, r.name) }
    }

    /// `usual`: conta escolhida na tela, para o agendado que não diz a dele.
    public mutating func apply(_ item: ImportItem, usual: String? = nil, today: String, aliases: [String: String] = [:]) throws {
        guard Dates.isReasonableDate(today) else { throw Invalid("Data inválida.") }
        switch item.what {
        case .account(let r): try add(r, today: today)
        case .pot(let r): try add(r, today: today)
        case .loan(let r):
            let old = loan(named: r.name)
            try saveLoan(id: old?.id, name: old?.name ?? r.name, parcel: r.parcel, left: r.left, rate: r.rate ?? old?.rate ?? 0, day: r.day ?? old?.day ?? 1, today: today)
        case .schedule(let r): try add(r, usual: usual, today: today, aliases: aliases)
        }
    }

    private mutating func add(_ r: AccountRow, today: String) throws {
        if var a = accounts.values.first(where: { $0.type == r.type && same($0.name, r.name) }) {
            if !a.isCard { throw Invalid("Já existe; o saldo dela não muda.") }
            a.close = r.close; a.due = r.due
            a.minPct = r.minPct ?? a.minPct; a.rate = r.rate ?? a.rate
            return saveAccount(a, today: today)
        }
        if accounts.values.contains(where: { same($0.name, r.name) }) { throw Invalid("Já existe uma conta com esse nome.") }
        let from = r.date ?? today
        if from > today { throw Invalid("O saldo tem uma data que ainda não chegou.") }
        let a = Account(id: r.key, name: r.name, type: r.type, close: r.close, due: r.due, ord: (accountList.last?.ord ?? -1) + 1, minPct: r.minPct, rate: r.rate)
        accounts[a.id] = a
        if !a.isCard { put(Tx(id: a.id + "s", kind: .start, acc: a.id, v: r.balance, date: from, desc: "Saldo inicial")); return }
        let inv = Engine.invoiceOf(a, today)
        if r.closed > 0 { put(Tx(id: a.id + "p", kind: .start, acc: a.id, v: r.closed, date: today, desc: "Fatura fechada que já existia", inv: Dates.add(inv, -1))) }
        if r.open > 0 { put(Tx(id: a.id + "o", kind: .start, acc: a.id, v: r.open, date: today, desc: "Fatura aberta que já existia", inv: inv)) }
    }

    private mutating func add(_ r: PotRow, today: String) throws {
        let old = pot(named: r.name), month = Dates.month(today)
        if var c = old {
            // Regra 8: pote existente muda só grupo, ícone válido e ordem (e volta a aparecer se estava oculto).
            // Nunca altera palavras, meta, distribuição, saldo, gastos, anotação, fixado ou essencial.
            c.hidden = false
            if let g = r.group { c.group = groupList.first { same($0, g) } ?? g }
            if let icon = r.icon { c.icon = icon }
            cats[c.id] = c
            if !groups.contains(c.group) { groups.append(c.group) }
            return
        }
        let resolvedGroup = r.group.map { g in groupList.first { same($0, g) } ?? g } ?? "Geral"
        var c = Pot(id: r.key, name: r.name, group: resolvedGroup, words: r.words.joined(separator: ","), ord: (catList.last?.ord ?? 0) + 1, icon: r.icon)
        if var g = r.goal {
            if g.t == .by && g.rep == nil && (g.by ?? "") < month { throw Invalid("A data da meta já passou.") }
            g.since = month
            c.target = g
        }
        cats[c.id] = c
        if !groups.contains(c.group) { groups.append(c.group) }
        if r.saved > 0 { assign(month, c.id, r.saved) }
    }

    /// Reordena os grupos colocando `incoming` na frente (casando grafia existente) e os demais no fim.
    public mutating func applyGroupOrder(_ incoming: [String]) {
        guard !incoming.isEmpty else { return }
        let existing = groupList
        var next: [String] = []
        var seen: Set<String> = []
        for raw in incoming {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = Importer.plain(trimmed)
            guard seen.insert(key).inserted else { continue }
            let spelling = existing.first { Importer.plain($0) == key } ?? trimmed
            next.append(spelling)
        }
        for g in existing {
            let key = Importer.plain(g)
            if seen.insert(key).inserted { next.append(g) }
        }
        groups = next
    }

    /// Aplica a posição (`ordem`) de cada pote dentro do seu grupo e renumera `ord` na ordem final dos grupos.
    public mutating func applyPotOrders(_ orders: [(potId: String, order: Int)]) {
        guard !orders.isEmpty else { return }
        var requested: [String: (order: Int, seq: Int)] = [:]
        for (seq, entry) in orders.enumerated() where cats[entry.potId] != nil {
            requested[entry.potId] = (entry.order, seq)
        }
        let allGroups = groupList
        var globalIndex = 0
        for g in allGroups {
            let inGroup = catList.filter { $0.group == g }
            let explicit = inGroup.compactMap { pot -> (pot: Pot, order: Int, seq: Int)? in
                guard let req = requested[pot.id] else { return nil }
                return (pot, req.order, req.seq)
            }.sorted { ($0.order, $0.seq) < ($1.order, $1.seq) }
            if explicit.isEmpty {
                for pot in inGroup {
                    cats[pot.id]?.ord = Double(globalIndex)
                    globalIndex += 1
                }
                continue
            }
            let explicitIds = Set(explicit.map(\.pot.id))
            var merged = inGroup.filter { !explicitIds.contains($0.id) }
            let base = explicit.map(\.order).min() == 0 ? 0 : 1
            var minSlot = 0
            for item in explicit {
                let slot = min(max(item.order - base, minSlot), merged.count)
                merged.insert(item.pot, at: slot)
                minSlot = slot + 1
            }
            for pot in merged {
                cats[pot.id]?.ord = Double(globalIndex)
                globalIndex += 1
            }
        }
    }

    /// Remove da lista `groups` qualquer grupo que ficou sem potes visíveis.
    public mutating func pruneEmptyGroups() {
        let nonEmpty = Set(cats.values.filter { !$0.hidden }.map(\.group))
        groups = groups.filter { nonEmpty.contains($0) }
    }

    private mutating func add(_ r: ScheduleRow, usual: String?, today: String, aliases: [String: String] = [:]) throws {
        guard Dates.isReasonableDate(today), Dates.isReasonableDate(r.next) else { throw Invalid("Data inválida.") }
        let cash = r.kind != .expense
        guard let acc = r.acc == nil ? usual.flatMap({ accounts[$0] }) : account(named: r.acc ?? "", cash: cash, aliases: aliases) else { throw Invalid(r.acc.map { "Não achei a conta \"\($0)\"." } ?? "Escolha a conta.") }
        var t = Tx(kind: r.kind, acc: acc.id, v: r.v, date: r.next, desc: r.desc, n: acc.isCard ? r.n : 1, note: r.note)
        if r.kind == .transfer {
            guard let to = r.to.flatMap({ account(named: $0, cash: false, aliases: aliases) }) else { throw Invalid("Não achei a conta de destino.") }
            t.to = to.id
        }
        if r.kind == .expense { t.cat = r.cat.flatMap { pot(named: $0)?.id } ?? Importer.guessCat(self, r.desc) }
        if r.kind == .income && r.pj { t.tax = companyTax(r.v); t.taxCat = t.tax > 0 ? settings.taxCat : nil }
        // Data que passou em algo que se repete: vale a próxima vez, sem lançar as que já foram.
        let day = Dates.day(r.next)
        let maxScheduleSteps = 2400
        var steps = 0
        while t.date < today {
            guard steps < maxScheduleSteps,
                  let next = Engine.nextDate(r.freq, day: day, after: t.date),
                  next > t.date else {
                throw Invalid("A data já passou.")
            }
            t.date = next
            steps += 1
        }
        guard Dates.isReasonableDate(t.date) else { throw Invalid("Data inválida.") }
        try validate(t, today: t.date)
        let existing = recurring(like: r)
        let key = existing?.id ?? r.key, next = t.date
        let ask = r.ask ?? existing?.ask ?? false
        let postponed = ask && existing?.next == next ? existing?.postponed : nil
        t.date = ""
        recs[key] = Recurring(id: key, tx: t, freq: r.freq, day: day, next: next, ask: ask, postponed: postponed, nth: existing?.nth)
    }
}
