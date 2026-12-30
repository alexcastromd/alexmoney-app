// Mudanças que mexem em mais de um lugar do orçamento.
import Foundation

public struct Invalid: Error, Equatable, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
}

extension Budget {
    /// Confere um lançamento antes de gravar.
    public func validate(_ t: Tx, today: String) throws {
        if (t.v == 0 && t.kind != .start) || (t.kind != .start && t.kind != .adjust && t.v < 0) { throw Invalid("Informe um valor maior que zero.") }
        if !Dates.isDate(t.date) { throw Invalid("Informe a data.") }
        if accounts[t.acc] == nil { throw Invalid("Escolha a conta.") }
        if t.kind == .transfer && (t.to == nil || t.to == t.acc) { throw Invalid("Escolha duas contas diferentes.") }
        if (t.kind == .transfer || t.kind == .income) && isCard(t.acc) { throw Invalid("Escolha uma conta, não um cartão.") }
        if let s = t.split, s.reduce(0, { $0 + $1.v }) != t.v { throw Invalid("As partes precisam somar o valor total.") }
        if t.kind != .start && t.kind != .adjust && t.date > today { throw Invalid("Esta data ainda não chegou. Agende o lançamento.") }
        if !(1...48).contains(t.n) { throw Invalid("Use de 1 a 48 parcelas.") }
        if !(1...t.n).contains(t.first) { throw Invalid("A parcela inicial precisa estar dentro do total.") }
        if t.share != 0 && (!t.isPurchase || t.isSplit || t.n > 1) { throw Invalid("Só dá para dividir com alguém um gasto à vista e de um pote só.") }
        if t.share < 0 || t.share > t.v && t.share != 0 { throw Invalid("A parte da outra pessoa não pode passar do valor.") }
        if t.tax < 0 || t.tax > t.v && t.kind == .income { throw Invalid("O imposto não pode passar do valor recebido.") }
    }

    /// Guarda o modelo de um lançamento agendado; se a data já chegou e não for "perguntar antes", o primeiro entra na hora.
    public mutating func schedule(_ t: Tx, _ freq: Frequency, id: String? = nil, ask: Bool = false, nth: Int? = nil, today: String) throws {
        if t.v <= 0 { throw Invalid("Informe um valor maior que zero.") }
        try validate(t, today: max(today, t.date))
        let once = freq == .once
        if !once && t.n > 1 { throw Invalid("Compra parcelada não pode repetir.") }
        if !once && t.isSplit { throw Invalid("Compra dividida não pode repetir.") }
        if !once && id != nil && !ask && t.date <= today { throw Invalid("A próxima vez precisa ser uma data futura.") }
        if let nth, !(1...10).contains(nth) { throw Invalid("Use do 1º ao 10º dia útil.") }
        let key = id ?? Self.newId()
        var model = t
        model.id = ""; model.date = ""; model.ref = nil; model.clr = false; model.payback = nil
        if !once { model.inv = nil; model.split = nil; model.first = 1 }
        // Dia 31 aparece como 28 em fevereiro: sem trocar a data, o dia combinado continua valendo.
        let day = recs[key].flatMap { $0.next == t.date ? $0.day : nil }
        let postponed = ask && recs[key]?.next == t.date ? recs[key]?.postponed : nil
        recs[key] = Recurring(id: key, tx: model, freq: freq, day: day, next: t.date, ask: ask, postponed: postponed, nth: nth)
        Engine.postDue(&self, today: today)
    }

    /// Confirma ("Sim") um agendado que pergunta antes: lança o movimento e avança (ou encerra) o agendamento.
    public mutating func confirmScheduled(_ id: String, on date: String? = nil, today: String) throws {
        guard let r = recs[id] else { throw Invalid("Agendamento não encontrado.") }
        let txDate = date ?? r.next
        if !Dates.isDate(txDate) { throw Invalid("Informe a data.") }
        if txDate > today { throw Invalid("Esta data ainda não chegou.") }
        var t = r.tx
        t.id = "r-\(r.id)-\(r.next)"
        t.date = txDate
        try validate(t, today: today)
        put(t)
        if let next = r.following(r.next) {
            recs[id]?.next = next
            recs[id]?.postponed = nil
        } else {
            recs[id] = nil
        }
    }

    /// Adia ("Ainda não") a pergunta para o dia seguinte, sem mexer na data prevista nem no saldo.
    public mutating func postponeScheduled(_ id: String, today: String) {
        guard recs[id] != nil else { return }
        recs[id]?.postponed = today
    }

    /// Troca a próxima data ("Mudar data") sem mexer no saldo; em repetição, mantém o dia combinado dos próximos meses.
    public mutating func rescheduleScheduled(_ id: String, to newDate: String) throws {
        guard let r = recs[id] else { throw Invalid("Agendamento não encontrado.") }
        guard Dates.isDate(newDate) else { throw Invalid("Informe a data.") }
        recs[id]?.next = newDate
        if r.freq == .once { recs[id]?.day = Dates.day(newDate) }
        recs[id]?.postponed = nil
    }

    /// Lança o pagamento da parcela do empréstimo no pote certo, sem descontar `loan.left` (o motor já conta pelo gasto).
    public mutating func payLoan(_ id: String, acc: String, value: Int? = nil, date: String, today: String) throws {
        guard let loan = loans[id] else { throw Invalid("Empréstimo não encontrado.") }
        guard Engine.loanStatus(self, loan).left > 0 else { throw Invalid("Este empréstimo já foi quitado.") }
        guard let a = accounts[acc], !a.isCard else { throw Invalid("Escolha uma conta, não um cartão.") }
        let amount = value ?? loan.parcel
        guard amount > 0 else { throw Invalid("Informe um valor maior que zero.") }
        guard Dates.isDate(date) else { throw Invalid("Informe a data.") }
        guard date <= today else { throw Invalid("Esta data ainda não chegou.") }
        if !loan.since.isEmpty && date < loan.since { throw Invalid("A data não pode ser anterior ao início do empréstimo.") }
        let dateMonth = Dates.month(date)
        let prev = Dates.add(dateMonth, -1)
        let prevRaw = Dates.dayIn(prev, max(1, loan.day))
        let prevDue = Engine.loanDue(loan, prev)
        let isRollover = Dates.month(prevDue) == dateMonth
            && (loan.since.isEmpty || prevRaw >= loan.since)
            && !Engine.loanPaidThisMonth(self, loan, month: prev)
        let m: String
        let txDate: String
        if isRollover {
            m = prev
            txDate = prevRaw
        } else {
            m = dateMonth
            txDate = date
        }
        guard !Engine.loanPaidThisMonth(self, loan, month: m) else { throw Invalid("A parcela deste mês já foi paga.") }
        let baseId = "loan-\(loan.id)-\(m)"
        var txId = baseId
        var seq = 2
        while tx[txId] != nil {
            txId = "\(baseId)-\(seq)"
            seq += 1
        }
        let t = Tx(id: txId, kind: .expense, acc: acc, cat: loan.cat, v: amount, date: txDate, desc: loan.name)
        try validate(t, today: today)
        put(t)
        // Se havia agendado de gasto para o mesmo pote neste mês, avança para não lançar em dobro depois.
        for r in recList where r.tx.kind == .expense && r.tx.cat == loan.cat && Dates.month(r.next) == m {
            if let next = r.following(r.next) {
                recs[r.id]?.next = next
                recs[r.id]?.postponed = nil
            } else {
                recs[r.id] = nil
            }
        }
    }

    /// Altera um cartão ou conta. Mudar o fechamento não mexe nas faturas já fechadas.
    public mutating func saveAccount(_ a: Account, today: String) {
        for (id, inv) in Engine.pinInvoices(self, a, today: today) { tx[id]?.inv = inv }
        accounts[a.id] = a
    }

    /// Quanto do dinheiro separado no cartão deixa de ser preciso se `value` da fatura for parcelado.
    /// O que cobre o resto da dívida (entrada e compras novas) continua no cartão.
    public func refinanceMove(value: Int, status: CardStatus) -> Int {
        max(0, min(value, status.set - max(0, status.owed - value)))
    }

    /// O banco parcelou a fatura: tira o valor da atual e cria as parcelas nas próximas.
    /// O dinheiro que já estava separado passa para o pote do parcelamento e vai pagando as parcelas.
    public mutating func refinance(card id: String, value: Int, parcels n: Int, parcel p: Int, status: CardStatus, today: String) throws {
        if value <= 0 || value > status.toPay { throw Invalid("O valor parcelado precisa ficar entre zero e o total da fatura.") }
        if !(1...48).contains(n) || p <= 0 { throw Invalid("Informe o número e o valor das parcelas.") }
        var pot = cats["par"] ?? Pot(id: "par", name: "Parcelamento de fatura", group: "Dívidas", words: "parcelamento", ord: Double(cats.count))
        pot.hidden = false
        cats["par"] = pot
        if !groups.contains(pot.group) { groups.append(pot.group) }
        let month = Dates.month(today), moved = refinanceMove(value: value, status: status)
        if moved > 0 {
            for (key, v) in [(cardKey(id), -moved), ("par", moved)] { assign(month, key, (assigned[month]?[key] ?? 0) + v) }
        }
        put(Tx(kind: .adjust, acc: id, v: -value, date: today, desc: "Fatura parcelada", inv: status.next.inv, moved: moved))
        put(Tx(acc: id, cat: "par", v: n * p, date: today, desc: "Parcelamento de fatura", n: n, inv: Dates.add(status.next.inv, 1)))
    }

    /// Cria ou altera um empréstimo e o pote dele. `left` vale a partir de agora.
    /// Quando é empréstimo novo e já existe pote com o mesmo nome sem outro empréstimo ligado, reaproveita esse pote.
    @discardableResult
    public mutating func saveLoan(id: String?, name: String, parcel: Int, left: Int, rate: Double, day: Int, today: String) throws -> String {
        if name.isEmpty || parcel <= 0 || !(1...1200).contains(left) { throw Invalid("Preencha nome, valor da parcela e quantas faltam.") }
        if rate < 0 || rate > 30 { throw Invalid("Confira os juros: use a taxa ao mês.") }
        let old = id.flatMap { loans[$0] }, key = id ?? Self.newId(), group = "Dívidas", month = Dates.month(today)
        let linked = Set(loans.values.map(\.cat))
        let existingPot = old == nil ? pot(named: name).flatMap { linked.contains($0.id) ? nil : $0 } : nil
        let cat = old?.cat ?? existingPot?.id ?? Self.newId()
        // `left` vale a partir de agora: pagamentos já lançados não descontam de novo.
        var loan = Loan(id: key, name: name, cat: cat, parcel: parcel, left: old?.left ?? left, rate: rate, day: day, since: old?.since ?? today, acc: old?.acc, next: old?.next)
        loan.left = Engine.loanTotal(self, loan, left: left)
        loans[key] = loan
        var c = cats[cat] ?? Pot(id: cat, name: name, group: group, words: Importer.plain(name), ord: 60)
        c.name = name
        c.hidden = false
        if c.words.isEmpty { c.words = Importer.plain(name) }
        c.target = Goal(t: .month, v: parcel, since: c.target?.since ?? month)
        cats[cat] = c
        if !groups.contains(c.group) { groups.append(c.group) }
        return key
    }

    /// Liga ou desliga o débito automático. Vale da próxima parcela em diante: o que já venceu não é lançado sozinho.
    public mutating func setLoanDebit(_ id: String, acc: String?, today: String) throws {
        guard let l = loans[id] else { throw Invalid("Empréstimo não encontrado.") }
        guard let acc else { loans[id]?.acc = nil; loans[id]?.next = nil; return }
        guard let a = accounts[acc], !a.isCard, !a.archived else { throw Invalid("Escolha a conta do débito.") }
        loans[id]?.acc = acc
        if l.acc == nil || l.next == nil {
            let m = Dates.month(today)
            let prev = Dates.add(m, -1)
            let prevRaw = Dates.dayIn(prev, max(1, l.day))
            let prevDue = Engine.loanDue(l, prev)
            let prevAhead = Dates.month(prevDue) == m
                && (l.since.isEmpty || prevRaw >= l.since)
                && prevDue >= today
                && !Engine.loanPaidThisMonth(self, l, month: prev)
            if prevAhead {
                loans[id]?.next = prev
            } else {
                let ahead = Engine.loanDue(l, m) >= today && !Engine.loanPaidThisMonth(self, l, month: m)
                loans[id]?.next = ahead ? m : Dates.add(m, 1)
            }
        }
        Engine.postDue(&self, today: today)
    }

    public mutating func removeLoan(_ id: String) {
        guard let l = loans.removeValue(forKey: id) else { return }
        cats[l.cat]?.target = nil
    }

    /// Se o pote já foi usado, só esconde, para o histórico continuar. Devolve true se escondeu.
    public mutating func removeCategory(_ id: String, available: Int) throws -> Bool {
        if available != 0 { throw Invalid("Este pote ainda tem saldo. Mova o dinheiro ou cubra o estouro antes.") }
        let used = recs.values.contains { $0.tx.cat == id || $0.tx.taxCat == id }
            || tx.values.contains { t in t.cat == id || t.taxCat == id || (t.split ?? []).contains { $0.cat == id } }
            || assigned.values.contains { ($0[id] ?? 0) != 0 }
        for m in Array(envelopes.keys) { setEnvelope(m, id, 0) }
        if used { cats[id]?.hidden = true; cats[id]?.target = nil } else { cats[id] = nil }
        return used
    }

    /// Leva potes para outra posição, no mesmo grupo ou em outro. `before` nulo: fim do grupo.
    public mutating func moveCategories(_ ids: [String], to group: String, before: String?) {
        if let before, ids.contains(before) { return }
        let moving = ids.compactMap { cats[$0] }
        var all = catList.filter { !ids.contains($0.id) }
        let at = before.flatMap { b in all.firstIndex { $0.id == b } } ?? all.lastIndex { $0.group == group }.map { $0 + 1 } ?? all.count
        all.insert(contentsOf: moving.map { var c = $0; c.group = group; return c }, at: at)
        for (i, c) in all.enumerated() { cats[c.id]?.ord = Double(i); cats[c.id]?.group = c.group }
        if !groups.contains(group) { groups.append(group) }
    }

    /// Dá outro nome a um grupo. Se o nome já é de outro grupo, os dois viram um só.
    public mutating func renameGroup(_ old: String, to new: String) {
        let name = new.trimmingCharacters(in: .whitespaces)
        if name.isEmpty || name == old { return }
        var order: [String] = []
        for g in groupList.map({ $0 == old ? name : $0 }) where !order.contains(g) { order.append(g) }
        for c in catList where c.group == old { cats[c.id]?.group = name }
        groups = order
    }

    /// Põe os grupos na ordem pedida; os que ficaram de fora vão para o fim.
    public mutating func reorderGroups(_ order: [String]) {
        groups = order + groupList.filter { !order.contains($0) }
    }
}
