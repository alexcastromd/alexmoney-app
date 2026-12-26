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
        if t.tax < 0 || t.tax > t.v && t.kind == .income { throw Invalid("O imposto não pode passar do valor recebido.") }
    }

    /// Guarda o modelo de um lançamento agendado; se a data já chegou, o primeiro entra na hora.
    public mutating func schedule(_ t: Tx, _ freq: Frequency, id: String? = nil, today: String) throws {
        if t.v <= 0 { throw Invalid("Informe um valor maior que zero.") }
        try validate(t, today: max(today, t.date))
        let once = freq == .once
        if !once && t.n > 1 { throw Invalid("Compra parcelada não pode repetir.") }
        if !once && t.isSplit { throw Invalid("Compra dividida não pode repetir.") }
        if !once && id != nil && t.date <= today { throw Invalid("A próxima vez precisa ser uma data futura.") }
        let key = id ?? Self.newId()
        var model = t
        model.id = ""; model.date = ""; model.ref = nil; model.clr = false
        if !once { model.inv = nil; model.split = nil; model.first = 1 }
        // Dia 31 aparece como 28 em fevereiro: sem trocar a data, o dia combinado continua valendo.
        let day = recs[key].flatMap { $0.next == t.date ? $0.day : nil }
        recs[key] = Recurring(id: key, tx: model, freq: freq, day: day, next: t.date)
        Engine.postDue(&self, today: today)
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
    public mutating func saveLoan(id: String?, name: String, parcel: Int, left: Int, rate: Double, day: Int, today: String) throws {
        if name.isEmpty || parcel <= 0 || !(1...1200).contains(left) { throw Invalid("Preencha nome, valor da parcela e quantas faltam.") }
        if rate < 0 || rate > 30 { throw Invalid("Confira os juros: use a taxa ao mês.") }
        let old = id.flatMap { loans[$0] }, key = id ?? Self.newId(), cat = old?.cat ?? Self.newId(), group = "Dívidas", month = Dates.month(today)
        // `left` vale a partir de agora: pagamentos já lançados não descontam de novo.
        var loan = Loan(id: key, name: name, cat: cat, parcel: parcel, left: old?.left ?? left, rate: rate, day: day, since: old?.since ?? today)
        loan.left = Engine.loanTotal(self, loan, left: left)
        loans[key] = loan
        var c = cats[cat] ?? Pot(id: cat, name: name, group: group, words: Importer.plain(name), ord: 60)
        c.name = name
        c.target = Goal(t: .month, v: parcel, since: c.target?.since ?? month)
        cats[cat] = c
        if !groups.contains(c.group) { groups.append(c.group) }
    }

    /// O empréstimo de mesmo nome, se já existe: importar atualiza em vez de criar outro.
    public func loan(named name: String) -> Loan? { loanList.first { Importer.plain($0.name) == Importer.plain(name) } }
    public mutating func importLoan(_ r: LoanRow, today: String) throws {
        let old = loan(named: r.name)
        try saveLoan(id: old?.id, name: old?.name ?? r.name, parcel: r.parcel, left: r.left, rate: r.rate ?? old?.rate ?? 0, day: r.day ?? old?.day ?? 1, today: today)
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
}
