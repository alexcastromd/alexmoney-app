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
        let m = Dates.month(date)
        guard !Engine.loanPaidThisMonth(self, loan, month: m) else { throw Invalid("A parcela deste mês já foi paga.") }
        let baseId = "loan-\(loan.id)-\(m)"
        var txId = baseId
        var seq = 2
        while tx[txId] != nil {
            txId = "\(baseId)-\(seq)"
            seq += 1
        }
        let t = Tx(id: txId, kind: .expense, acc: acc, cat: loan.cat, v: amount, date: date, desc: loan.name)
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

    /// O banco parcelou a fatura: tira o valor parcelado da fatura (abatendo primeiro o que venceu) e cria as parcelas nas próximas.
    /// Se houve entrada à vista (`downPayment`), ela entra como pagamento normal da fatura no ciclo atual (sem duplicar nas parcelas futuras).
    /// O dinheiro que já estava separado passa para o pote do parcelamento e vai pagando as parcelas.
    public mutating func refinance(card id: String, value: Int, parcels n: Int, parcel p: Int, status: CardStatus, today: String, downPayment: Int = 0, downPaymentAcc: String? = nil) throws {
        if value <= 0 || value > status.toPay { throw Invalid("O valor parcelado precisa ficar entre zero e o total da fatura.") }
        if downPayment < 0 || downPayment >= value { throw Invalid("A entrada precisa ser menor que o valor total do acordo.") }
        if downPayment > 0 {
            guard let acc = downPaymentAcc, let account = accounts[acc], !account.isCard, !account.archived else {
                throw Invalid("Escolha a conta de onde saiu a entrada.")
            }
        }
        if !(1...48).contains(n) || p <= 0 { throw Invalid("Informe o número e o valor das parcelas.") }
        var pot = cats["par"] ?? Pot(id: "par", name: "Parcelamento de fatura", group: "Dívidas", words: "parcelamento", ord: Double(cats.count))
        pot.hidden = false
        cats["par"] = pot
        if !groups.contains(pot.group) { groups.append(pot.group) }

        if downPayment > 0, let acc = downPaymentAcc {
            put(Tx(kind: .transfer, acc: acc, to: id, v: downPayment, date: today, desc: "Entrada do parcelamento"))
        }

        let financed = value - downPayment
        let month = Dates.month(today), moved = refinanceMove(value: financed, status: status)
        if moved > 0 {
            for (key, v) in [(cardKey(id), -moved), ("par", moved)] { assign(month, key, (assigned[month]?[key] ?? 0) + v) }
        }
        // Abate primeiro faturas vencidas (mais antigas primeiro) para não deixar atraso fantasma.
        var leftToCredit = financed
        var movedLeft = moved
        let overdueList = status.list.filter { $0.late && $0.open > 0 }
        for inv in overdueList {
            if leftToCredit <= 0 { break }
            let cut = min(leftToCredit, inv.open)
            let mv = min(movedLeft, cut)
            put(Tx(kind: .adjust, acc: id, v: -cut, date: today, desc: "Fatura parcelada", inv: inv.inv, moved: mv))
            leftToCredit -= cut
            movedLeft -= mv
        }
        if leftToCredit > 0 {
            put(Tx(kind: .adjust, acc: id, v: -leftToCredit, date: today, desc: "Fatura parcelada", inv: status.next.inv, moved: movedLeft))
        }
        put(Tx(acc: id, cat: "par", v: n * p, date: today, desc: "Parcelamento de fatura", n: n, inv: Dates.add(status.next.inv, 1)))
    }

    /// Antecipa parcelas futuras de uma compra no cartão para a fatura aberta atual, aplicando eventual desconto
    /// sem criar renda artificial e liberando as faturas futuras.
    public mutating func anticipateInstallments(txId: String, fromParcel: Int, discount: Int = 0, targetInvoice: String? = nil, today: String) throws {
        guard let original = tx[txId] else { throw Invalid("Compra não encontrada.") }
        guard original.kind == .expense, let card = accounts[original.acc], card.isCard, original.n > 1 else {
            throw Invalid("Só é possível antecipar compras parceladas no cartão.")
        }
        guard (original.first...original.n).contains(fromParcel) else {
            throw Invalid("Escolha uma parcela válida para antecipar.")
        }
        guard discount >= 0 else { throw Invalid("O desconto não pode ser negativo.") }

        let allLines = Engine.expand(original, accounts)
        let keptLines = allLines.filter { $0.k < fromParcel }
        let anticipatedLines = allLines.filter { $0.k >= fromParcel }
        guard !anticipatedLines.isEmpty else { throw Invalid("Não há parcelas a antecipar.") }

        let grossAnticipated = anticipatedLines.reduce(0) { $0 + $1.out }
        guard discount <= grossAnticipated else { throw Invalid("O desconto não pode passar do valor das parcelas antecipadas.") }
        let netAnticipated = grossAnticipated - discount
        let targetInv = targetInvoice ?? Engine.invoiceOf(card, today)

        // Encurta ou remove a compra original para manter apenas as parcelas anteriores à antecipação.
        if keptLines.isEmpty {
            tx[txId] = nil
        } else {
            var updated = original
            let keptCount = fromParcel - original.first
            updated.n = keptCount
            updated.first = 1
            if original.isSplit {
                var byPart: [Int: Int] = [:]
                for l in keptLines { byPart[l.part, default: 0] += l.out }
                updated.split = original.parts.enumerated().compactMap { idx, part -> SplitPart? in
                    let sum = byPart[idx] ?? 0
                    if sum <= 0 { return nil }
                    return SplitPart(cat: part.cat, v: sum)
                }
                updated.v = keptLines.reduce(0) { $0 + $1.out }
            } else {
                updated.v = keptLines.reduce(0) { $0 + $1.out }
            }
            // Preserva a fatura da primeira parcela mantida.
            updated.inv = original.inv ?? Engine.invoiceOf(card, original.date)
            tx[txId] = updated
        }

        // Lança o valor líquido antecipado na fatura aberta atual (sem criar renda).
        if netAnticipated > 0 {
            let descBase = original.desc.isEmpty ? "parcelas" : original.desc
            let label = discount > 0 ? "Antecipação \(descBase) (com desconto)" : "Antecipação \(descBase)"
            if original.isSplit {
                var byPart: [Int: Int] = [:]
                for l in anticipatedLines { byPart[l.part, default: 0] += l.out }
                var newParts: [SplitPart] = []
                var assignedSum = 0
                let partIndices = original.parts.indices.filter { (byPart[$0] ?? 0) > 0 }
                for (pos, idx) in partIndices.enumerated() {
                    let raw = byPart[idx] ?? 0
                    let share: Int
                    if pos == partIndices.count - 1 {
                        share = netAnticipated - assignedSum
                    } else {
                        share = Int((Double(raw) * Double(netAnticipated) / Double(grossAnticipated)).rounded())
                    }
                    assignedSum += share
                    if share > 0 {
                        newParts.append(SplitPart(cat: original.parts[idx].cat, v: share))
                    }
                }
                put(Tx(kind: .expense, acc: original.acc, cat: nil, v: netAnticipated, date: today, desc: label, n: 1, first: 1, inv: targetInv, split: newParts))
            } else {
                put(Tx(kind: .expense, acc: original.acc, cat: original.cat, v: netAnticipated, date: today, desc: label, n: 1, first: 1, inv: targetInv))
            }
        }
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
            let ahead = Engine.loanDue(l, m) >= today && !Engine.loanPaidThisMonth(self, l, month: m)
            loans[id]?.next = ahead ? m : Dates.add(m, 1)
        }
        Engine.postDue(&self, today: today)
    }

    public mutating func removeLoan(_ id: String) {
        guard let l = loans.removeValue(forKey: id) else { return }
        cats[l.cat]?.target = nil
    }

    /// Se o pote/envelope já foi usado, só esconde, para o histórico continuar. Devolve true se escondeu.
    /// No Modo Envelopes (`ignoreBalance: true`, `fromMonth: now`):
    /// - o saldo do Modo Potes não impede a remoção;
    /// - preserva `Pot.target` caso o usuário volte para Potes;
    /// - não apaga retroativamente limites de meses passados (`m < fromMonth`).
    public mutating func removeCategory(_ id: String, available: Int, ignoreBalance: Bool = false, fromMonth: String? = nil) throws -> Bool {
        if !ignoreBalance && available != 0 { throw Invalid("Este pote ainda tem saldo. Mova o dinheiro ou cubra o estouro antes.") }
        let hasPastEnvelope = fromMonth.map { from in
            envelopes.contains { $0.key < from && ($0.value[id] ?? 0) != 0 }
        } ?? false
        let used = recs.values.contains { $0.tx.cat == id || $0.tx.taxCat == id }
            || tx.values.contains { t in t.cat == id || t.taxCat == id || (t.split ?? []).contains { $0.cat == id } }
            || assigned.values.contains { ($0[id] ?? 0) != 0 }
            || hasPastEnvelope
        if let from = fromMonth {
            let hadInherited = envelopes[from] == nil && (Engine.envelopePlan(self, from)[id] ?? 0) > 0
            if hadInherited {
                updateEnvelope(from, id, 0)
            }
            for m in Array(envelopes.keys) where m >= from {
                setEnvelope(m, id, 0)
            }
        } else {
            for m in Array(envelopes.keys) { setEnvelope(m, id, 0) }
        }
        if used {
            cats[id]?.hidden = true
            if !ignoreBalance { cats[id]?.target = nil }
            if let existing = envelopeRollovers[id], existing.enabled {
                envelopeRollovers[id] = EnvelopeRollover(enabled: false, since: fromMonth ?? existing.since)
            }
        } else {
            cats[id] = nil
            envelopeRollovers[id] = nil
        }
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
