import AlexmoneyCore
import SwiftUI

/// Registrar e editar: o essencial em poucas linhas e o resto numa barra presa ao teclado, sem rolar a tela.
struct TxForm: View {
    enum Mode { case new, edit(String), recurring(String), pay(String), interest(String), transfer(String), topUp(String), refund(String), receive(String) }
    @Environment(AppModel.self) private var model
    var mode: Mode

    var body: some View {
        let b = model.budget
        switch mode {
        case .new: TxEditor(initial: Tx(acc: usual, date: model.today), smart: true)
        case .edit(let id): if let t = b.tx[id] { TxEditor(initial: t, isNew: false) }
        case .recurring(let id): if let r = b.recs[id] { TxEditor(initial: r.next(), isNew: false, rec: r) }
        case .pay(let card): TxEditor(initial: Tx(kind: .transfer, acc: model.cashAccounts.first?.id ?? "", to: card, v: model.card(card)?.toPay ?? 0, date: model.today, desc: "Pagamento da fatura"))
        case .transfer(let id): TxEditor(initial: Tx(kind: .transfer, acc: id, to: model.cashAccounts.first { $0.id != id }?.id, date: model.today))
        case .topUp(let id):
            // Leva para a conta o que falta, da que tem mais saldo.
            let from = model.cashAccounts.filter { $0.id != id }.max { Engine.accountBalance(b, $0.id) < Engine.accountBalance(b, $1.id) }
            TxEditor(initial: Tx(kind: .transfer, acc: from?.id ?? "", to: id, v: Engine.accountGaps(b, today: model.today).first { $0.id == id }?.lack ?? 0, date: model.today))
        case .refund(let id): if let t = b.tx[id] { TxEditor(initial: Engine.refund(of: t, b.accounts, today: model.today)) }
        case .receive(let id):
            // Ao salvar, a dívida some da lista antes de a janela fechar: o formulário não pode depender dela.
            if let t = b.tx[id] {
                let left = Engine.receivables(b).first { $0.id == id }?.left ?? 0
                TxEditor(initial: Tx(kind: .income, acc: model.cashAccounts.first?.id ?? "", v: left, date: model.today, desc: owedTitle(Receivable(tx: t, left: left)), payback: id))
            }
        case .interest(let acc): TxEditor(initial: Tx(acc: acc, cat: b.cats["jur"] == nil ? nil : "jur", date: model.today, desc: b.isCard(acc) ? "Juros" : "Juros do cheque especial"))
        }
    }

    /// A conta aberta em Contas ou em Movimentos; senão, a do último gasto lançado à mão; senão, o primeiro cartão.
    private var usual: String {
        let active = Set(model.activeAccounts.map(\.id))
        if model.section != .log, let id = model.openAccount, active.contains(id) { return id }
        if model.section == .log, case .account(let id) = model.logFilter, active.contains(id) { return id }
        if let last = model.budget.txList.last(where: { $0.kind == .expense && $0.ref == nil && active.contains($0.acc) }) { return last.acc }
        return model.activeCards.first?.id ?? model.activeAccounts.first?.id ?? ""
    }
}

extension Recurring {
    /// O modelo com a data da próxima vez, para mostrar no formulário.
    fileprivate func next() -> Tx { var t = tx; t.date = next; return t }
}

/// O que a pessoa escolhe. Pagar fatura é uma transferência para um cartão.
private enum Move: CaseIterable {
    case expense, income, payment, transfer, refund
    var title: String {
        switch self {
        case .expense: "Gasto"
        case .income: "Renda"
        case .payment: "Pagamento de fatura"
        case .transfer: "Transferência"
        case .refund: "Estorno"
        }
    }
    var symbol: String {
        switch self {
        case .expense: "minus.square"
        case .income: "plus.square"
        case .payment: "creditcard.fill"
        case .transfer: "arrow.left.arrow.right"
        case .refund: "arrow.uturn.backward.square"
        }
    }
    var kind: TxKind {
        switch self {
        case .expense: .expense
        case .income: .income
        case .payment, .transfer: .transfer
        case .refund: .refund
        }
    }
    /// Fundo e água da faixa; texto branco é legível nos dois.
    var colors: (Color, Color) {
        switch self {
        case .expense: (.band, .water)
        case .income: (Color(hex: 0x0A4D37), Color(hex: 0x12764F))
        case .payment, .transfer: (Color(hex: 0x2B3568), Color(hex: 0x4654A0))
        case .refund: (Color(hex: 0x5C3D0E), Color(hex: 0x8A5F1A))
        }
    }
}

private struct TxEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let initial: Tx
    let isNew: Bool
    /// O que se escreve em "Onde foi" também preenche valor, pote, conta, data e parcelas.
    let smart: Bool
    let rec: Recurring?
    @State private var t: Tx
    @State private var amount: Int
    @State private var text: String
    @State private var freq: Frequency?
    @State private var ask: Bool
    /// Só no mensal: cai no enésimo dia útil, e não num dia fixo.
    @State private var nth: Int?
    /// Renda que é de outra pessoa: paga as contas dela e não conta como renda.
    @State private var theirs: Bool
    @State private var pj: Bool
    @State private var negative: Bool
    @State private var error: String?
    /// A parte da outra pessoa acompanha a metade do valor até ser digitada.
    @State private var sharing: Bool
    @State private var halved: Bool
    @State private var asking = false
    // O que a pessoa escolheu no toque não é trocado pela frase.
    @State private var parsed = 0                    // último valor que veio da frase
    @State private var locked = false
    @State private var pickedKind = false
    @State private var pickedPot: Bool
    @State private var pickedAccount = false
    @State private var pickedDate = false
    @State private var pickedParcels = false
    @State private var cardBefore: String?            // cartão a devolver quando volta de Renda para Gasto
    @State private var choosing: Choice?
    @State private var nested: Sheet?
    @State private var impactSnapshot: TxImpactSnapshot?
    @FocusState private var typing: Bool
    @FocusState private var naming: Bool
    @FocusState private var noting: Bool

    init(initial: Tx, isNew: Bool = true, smart: Bool = false, rec: Recurring? = nil) {
        self.initial = initial
        self.isNew = isNew
        self.smart = smart
        self.rec = rec
        self.t = initial
        self.amount = abs(initial.v)
        self.text = initial.desc
        self.freq = rec?.freq
        self.ask = rec?.ask ?? false
        self.nth = rec?.nth
        self.theirs = initial.kind == .income && !initial.who.isEmpty
        self.pj = initial.tax > 0
        self.negative = initial.v < 0
        self.pickedPot = initial.cat != nil
        self.sharing = initial.share > 0
        self.halved = initial.share == 0
    }

    private enum Choice: Hashable { case pot, date, split, share, owner, tax, note }

    private var fixed: Bool { initial.kind == .start || initial.kind == .adjust }
    /// Lançamento comum, ou agendado para entrar uma única vez.
    private var once: Bool { rec == nil || rec?.freq == .once }
    /// Data que ainda não chegou: o lançamento fica agendado e entra no dia.
    private var later: Bool { !fixed && t.date > model.today }
    /// Mostra a opção "Lançar sozinho" / "Perguntar antes" quando o lançamento será agendado.
    private var scheduling: Bool { !fixed && (rec != nil || later || (freq != nil && freq != .once)) }
    private var card: Account? { model.budget.accounts[t.acc].flatMap { $0.isCard ? $0 : nil } }
    private var accounts: [Account] { model.budget.accountList.filter { !$0.archived || $0.id == initial.acc || $0.id == initial.to } }
    private var cash: [Account] { accounts.filter { !$0.isCard } }
    private var move: Move {
        switch t.kind {
        case .income: .income
        case .transfer: model.budget.isCard(t.to) ? .payment : .transfer
        case .refund: .refund
        default: .expense
        }
    }
    private var moves: [Move] {
        Move.allCases.filter {
            switch $0 {
            case .payment: move == .payment || (!cash.isEmpty && !model.activeCards.isEmpty)
            case .transfer: move == .transfer || cash.count > 1
            case .income: move == .income || !cash.isEmpty
            default: true
            }
        }
    }

    /// O lançamento como vai ser gravado.
    private var result: Tx {
        var x = t
        x.v = negative && fixed ? -amount : amount
        if card == nil || !t.isPurchase { x.n = 1; x.first = 1 }
        if !x.isPurchase { x.split = nil; x.cat = nil }
        if card == nil || (t.kind != .expense && t.kind != .refund && !fixed) { x.inv = nil }
        if x.kind != .transfer { x.to = nil }
        x.taxCat = x.kind == .income && pj && x.tax > 0 ? model.budget.settings.taxCat ?? initial.taxCat : nil
        if x.taxCat == nil { x.tax = 0 }
        if !canShare || !sharing { x.share = 0; x.who = "" } else { x.who = x.who.trimmingCharacters(in: .whitespaces) }
        if x.kind != .income { x.payback = nil }
        if x.kind == .income && theirs && x.payback == nil { x.who = t.who.trimmingCharacters(in: .whitespaces) }
        if x.payback != nil || !x.who.isEmpty && x.kind == .income { x.tax = 0; x.taxCat = nil }
        return x
    }
    /// Gasto ou estorno à vista e de um pote só: dá para outra pessoa devolver uma parte.
    private var canShare: Bool { !fixed && t.isPurchase && t.split == nil && (card == nil || t.n == 1) }
    private var owed: [Receivable] { Engine.receivables(model.budget) }

    // ---------- tela ----------
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    hero
                    if fixed {
                        fixedFields
                        noteField
                    } else {
                        essentials
                        paymentFields
                        if t.kind == .refund && t.n > 1 {
                            Text("Conte a parcela deste mês. O que já caiu volta agora para o \(model.potWord); as que ainda viriam são canceladas mês a mês.")
                                .font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner)
                        }
                    }
                    if !isNew {
                        Fields {
                            if rec == nil && initial.kind == .expense && initial.n > 1 && card != nil {
                                Button("Antecipar parcelas", systemImage: "forward.end.fill") { nested = .anticipate(initial.id) }.disabled(dirty).cardRow()
                            }
                            if rec == nil && initial.kind == .expense {
                                Button("Estornar esta compra", systemImage: "arrow.uturn.backward") { nested = .refund(initial.id) }.disabled(dirty).cardRow()
                            }
                            Button(rec == nil ? "Apagar lançamento" : rec?.freq == .once ? "Apagar agendamento" : "Parar de repetir", systemImage: "trash", role: .destructive, action: delete).foregroundStyle(Color.miss).cardRow()
                        }
                    }
                }
                .padding(.bottom, 24)
            }
            .background(Color.page)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .bandBar(move.colors.0)
            .navigationDestination(item: $choosing) { chooser($0) }
            .toolbar {
                if !fixed && rec == nil { ToolbarItem(placement: .principal) { kindMenu } }
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { if dirty { asking = true } else { dismiss() } }
                        .confirmationDialog("Descartar o que você digitou?", isPresented: $asking, titleVisibility: .visible) {
                            Button("Descartar", role: .destructive) { dismiss() }
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(later && rec == nil ? "Agendar" : "Salvar", systemImage: "checkmark", action: submit)
                        .buttonStyle(.glassProminent).tint(Color.water).disabled(amount == 0 && initial.kind != .start)
                }
            }
            .safeAreaInset(edge: .bottom) { bottom }
        }
        .sheets($nested)
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(dirty)
        .sensoryFeedback(.error, trigger: error) { $1 != nil }
        .onAppear {
            if smart { typing = true }
            refreshImpactSnapshot()
        }
        .onChange(of: result) { error = nil }
        .onChange(of: amount) { if pj { suggestTax() }; if sharing && halved { t.share = amount / 2 } }
        .onChange(of: result.n) { _, n in if n > 1 { freq = once ? rec?.freq : nil } }
        .onChange(of: pj) { _, on in if on { suggestTax() } }
        .onChange(of: t.acc) { if !fixed { t.inv = nil }; refreshImpactSnapshot() }
        .onChange(of: t.date) { if !fixed { t.inv = nil }; refreshImpactSnapshot() }
        .onChange(of: t.inv) { refreshImpactSnapshot() }
        .onChange(of: t.cat) { refreshImpactSnapshot() }
        .onChange(of: freq) { _, f in if f != .month { nth = nil } }
        .onChange(of: t.to) { old, _ in fillPayment(before: old) }
        .onChange(of: text) { understand() }
        .onChange(of: naming) { _, on in if !on { tidy() } }
    }

    private var dirty: Bool { result != initial || freq != rec?.freq || ask != (rec?.ask ?? false) || nth != rec?.nth }
    private var title: String { rec != nil ? "Agendado" : fixed ? TxRow.title(initial.kind) : isNew ? "Registrar" : "Editar" }

    private var hero: some View {
        let i = impact
        let dual = dualPreview
        return Band(level: i.level, color: move.colors.0, water: move.colors.1) {
            VStack(spacing: 4) {
                CentsField(title: t.isPurchase && t.n > 1 ? "Valor total da compra" : "Valor", value: $amount, focus: $typing, size: 46)
                if fixed { Text(model.accountName(t.acc)).font(.subheadline.weight(.semibold)) } else if rec != nil { kindLabel }
                if !fixed && rec == nil {                     // altura fixa reservada: a tela não pula enquanto se digita
                    HStack(spacing: 6) {
                        if i.over { Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true) }
                        Text(i.note.isEmpty ? " " : i.note).lineLimit(1).minimumScaleFactor(0.8).monospacedDigit().contentTransition(.numericText())
                    }
                    .font(.subheadline.weight(.medium)).accessibilityHidden(i.note.isEmpty)
                    if model.envelopesMode && t.isPurchase && !later {
                        HStack(spacing: 6) {
                            if let dual, dual.alert {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(Color(hex: 0xFFB4A2))
                                    .accessibilityHidden(true)
                            }
                            Text(dual?.text ?? " ")
                                .lineLimit(1).minimumScaleFactor(0.75).monospacedDigit()
                                .foregroundStyle(dual?.alert == true ? Color(hex: 0xFFB4A2) : .white.opacity(0.88))
                                .contentTransition(.numericText())
                        }
                        .font(.caption.weight(.medium))
                        .frame(height: 18)
                        .accessibilityHidden(dual == nil)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func refreshImpactSnapshot() {
        guard model.envelopesMode && !fixed && rec == nil else { impactSnapshot = nil; return }
        impactSnapshot = Engine.txImpactSnapshot(
            model.budget,
            model.calc,
            for: result,
            original: isNew ? nil : initial,
            today: model.today,
            cards: model.activeCards
        )
    }

    /// Segunda linha instantânea (O(1)) no Modo Envelopes: Nas contas hoje + Sobra após faturas + peso futuro de parcelas.
    private var dualPreview: (text: String, alert: Bool)? {
        guard model.envelopesMode, t.isPurchase, !later, amount > 0, let snap = impactSnapshot else { return nil }
        let prev = Engine.previewTxImpact(snapshot: snap, draft: result, accounts: model.budget.accounts)
        var parts: [String] = []
        if let cash = prev.cashTodayAfter {
            parts.append("Contas: \(num(cash))")
        }
        parts.append("Após faturas: \(num(prev.sobraAposFaturasAfter))")
        if prev.futureMonthsCount > 0 && prev.futureMonthlyCommitted > 0 {
            parts.append("+\(num(prev.futureMonthlyCommitted))/mês (\(prev.futureMonthsCount)x)")
        }
        return (parts.joined(separator: " · "), prev.sobraNegative || (prev.cashTodayAfter ?? 0) < 0)
    }
    /// O tipo fica no alto, no lugar do título, para o valor subir.
    private var kindMenu: some View {
        Menu {
            Picker("Tipo", selection: Binding { move } set: { choose($0) }) { ForEach(moves, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) } }
        } label: { kindLabel }
        .buttonStyle(.plain).accessibilityLabel("Tipo: \(move.title)")
    }
    private var kindLabel: some View {
        HStack(spacing: 6) {
            Text(move.title)
            if rec == nil { Image(systemName: "chevron.up.chevron.down").font(.footnote) }
        }
        .font(.headline).foregroundStyle(.white).padding(.horizontal, 18).frame(minHeight: 44)
        .glassEffect(.clear.interactive(), in: .capsule).contentShape(.capsule)
    }

    /// O efeito no pote enquanto se digita: a água da faixa é o que ainda sobra nele.
    private var impact: (note: String, level: Double?, over: Bool) {
        if fixed || rec != nil { return ("", nil, false) }
        if later { return (ask ? "Fica agendado; pergunto em \(dayShort(t.date))" : "Fica agendado e entra em \(dayShort(t.date))", nil, false) }
        switch move {
        case .income where theirs && t.payback == nil: return (t.who.isEmpty ? "Diga de quem é" : "Fica para as contas de \(t.who)", nil, false)
        case .income:
            if model.envelopesMode {
                return (t.payback == nil ? "Entra na conta" : "Volta para a conta", nil, false)
            }
            return (t.payback == nil ? "Entra no dinheiro livre" : "Volta para o dinheiro livre", nil, false)
        case .transfer: return ("Não muda os \(model.potWord)s", nil, false)
        case .payment:
            guard let c = model.card(t.to ?? "") else { return ("", nil, false) }
            if isNew && amount > 0 && amount < c.toPay { return ("Fica \(reais(c.toPay - amount)) \(amount < c.minPayment ? "em atraso" : "no rotativo")", nil, true) }
            return ("Fatura de \(reais(c.toPay)), vence \(dayShort(c.next.due))", nil, false)
        case .expense, .refund: break
        }
        if let parts = t.split {
            let left = amount - parts.reduce(0) { $0 + $1.v }
            return left == 0 ? ("Dividido em \(parts.count) \(model.potWord)s", nil, false) : (left > 0 ? "Falta dividir \(reais(left))" : "Dividiu \(reais(-left)) a mais", nil, true)
        }
        if t.isPurchase && !t.isSplit && t.cat == nil && amount > 0 { return ("\(model.noPotName), escolha um", nil, true) }
        guard !t.isSplit, let cat = t.cat, let line = Engine.expand(result, model.budget.accounts).first else { return ("", nil, false) }
        if model.envelopesMode {
            let envM = Engine.envelopeMonth(of: line, accounts: model.budget.accounts)
            if !Engine.countsInEnvelopes(model.budget, cat) {
                return ("Fora dos envelopes", nil, false)
            }
            let s = impactSnapshot?.month == envM ? impactSnapshot!.summary : model.envelopeSummary(envM)
            let old = impactSnapshot?.month == envM ? impactSnapshot!.oldCategorySpent
                : (isNew ? 0 : Engine.expand(initial, model.budget.accounts).filter { $0.cat == cat && Engine.envelopeMonth(of: $0, accounts: model.budget.accounts) == envM }.reduce(0) { $0 + $1.own })
            if s.availableLimit(cat) == 0 {
                if s.total > 0 {
                    let afterTotal = s.left + old - line.own
                    if afterTotal < 0 {
                        return ("Passa \(reais(-afterTotal)) do valor do mês", nil, true)
                    }
                    return ("Sai só do total do mês", nil, false)
                }
                return ("Sem limite definido", nil, false)
            }
            let before = s.remaining(cat) + old, after = before - line.own, name = model.potName(cat)
            if after < 0 { return ("Passa \(reais(-after)) do envelope \(name)", 0.05, true) }
            let how = result.n > 1 && t.kind == .expense ? "\(result.n)x de \(num(Engine.parcels(amount, result.n)[1])), sobram" : result.share > 0 && t.kind == .expense ? "Sua parte é \(num(amount - result.share)), sobram" : "Sobram"
            return ("\(how) \(reais(after)) em \(name)", waterLevel(after, of: max(before, after)), false)
        }
        guard model.calc.months[line.month] != nil else { return ("", nil, false) }
        let old = isNew ? 0 : Engine.expand(initial, model.budget.accounts).filter { $0.cat == cat && $0.month == line.month }.reduce(0) { $0 + $1.own }
        let before = model.available(line.month, cat) + old, after = before - line.own, name = model.potName(cat)
        if after < 0 { return ("Passa \(reais(-after)) do \(model.potWord) \(name)", 0.05, true) }
        let how = result.n > 1 && t.kind == .expense ? "\(result.n)x de \(num(Engine.parcels(amount, result.n)[1])), sobram" : result.share > 0 && t.kind == .expense ? "Sua parte é \(num(amount - result.share)), sobram" : "Sobram"
        return ("\(how) \(reais(after)) em \(name)", waterLevel(after, of: max(before, after)), false)
    }

    // ---------- linhas ----------
    /// Total ou mínimo num toque, e o que acontece ao pagar menos.
    @ViewBuilder private var paymentFields: some View {
        if move == .payment && isNew && rec == nil, let c = model.card(t.to ?? ""), c.toPay > 0 {
            let minPay = c.minPayment
            VStack(alignment: .leading, spacing: 6) {
                if minPay > 0 && minPay < c.toPay {
                    HStack(spacing: 10) {
                        paymentOption("Total", value: c.toPay)
                        paymentOption("Mínimo sugerido", value: minPay)
                    }
                }
                if amount > 0 && amount < c.toPay {
                    let est = Engine.revolvingEstimate(c.toPay - amount, rate: c.card.revolvingRate)
                    Text(amount < minPay ? "Abaixo do mínimo: multa, atraso e cerca de \(reais(est.total)) em 30 dias." : "Em 30 dias, juros e IOF de cerca de \(reais(est.total)).")
                        .font(.footnote).foregroundStyle(amount < minPay ? Color.miss : Color.soft).padding(.horizontal, inner - side)
                }
            }
            .padding(.horizontal, side)
        }
    }

    private func paymentOption(_ title: String, value: Int) -> some View {
        let selected = amount == value
        return Button { amount = value; typing = false } label: {
            VStack(spacing: 2) {
                Text(title).font(.caption.weight(.semibold))
                Text(reais(value)).font(.subheadline.weight(.bold)).monospacedDigit()
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10).padding(.horizontal, 12)
            .foregroundStyle(selected ? .white : Color.primary)
            .background(selected ? Color.brand : Color.card, in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// As linhas que todo lançamento tem. Cada escolha abre um menu ali mesmo, sem trocar de tela nem fechar o teclado.
    private var essentials: some View {
        Fields {
            if t.isPurchase { if let n = t.split?.count { splitLine(n) } else { potLine } }
            if t.kind == .transfer {
                accountLine("Sai de", t.acc, cash) { t.acc = $0 }
                accountLine(move == .payment ? "Cartão" : "Vai para", t.to ?? "", accounts.filter { $0.isCard == (move == .payment) && $0.id != t.acc }) { t.to = $0 }
            }
            if !(move == .payment && isNew) { whereLine }         // o pagamento já se chama "Pagamento da fatura"
            if t.kind != .transfer {
                accountLine(t.kind == .income ? "Entrou em" : "Conta", t.acc, t.kind == .income ? cash : accounts) { t.acc = $0; pickedAccount = true; cardBefore = nil }
            }
            dateLine
            if freq == .month { dayLine }
            if scheduling { askLine }
        }
        .sensoryFeedback(.selection, trigger: t.cat)
    }

    /// Num dia fixo do mês, ou num dia útil, como o salário.
    private var dayLine: some View {
        let label = nth.map { "\($0)º dia útil" } ?? "Dia \(Dates.day(t.date))"
        return Menu {
            Picker("Todo mês", selection: Binding { nth } set: { pickNth($0) }) {
                Text("Num dia fixo").tag(Int?.none)
                ForEach(1...10, id: \.self) { Text("\($0)º dia útil").tag(Int?.some($0)) }
            }
        } label: { line("Todo mês", label) { FieldIcon(symbol: "calendar.badge.clock") } }
        .menuOrder(.fixed).buttonStyle(.plain).accessibilityLabel("Todo mês: \(label)")
    }
    /// Em um lançamento novo, hoje também pode ser o dia.
    private func pickNth(_ n: Int?) {
        if let n { setDate(Dates.nextBusinessDay(n, after: isNew ? Dates.add(days: -1, to: model.today) : model.today)) }
        nth = n
    }

    private var askLine: some View {
        let label = ask ? "Perguntar antes" : "Lançar sozinho"
        return Menu {
            Picker("Na data", selection: $ask) {
                Text("Lançar sozinho").tag(false)
                Text("Perguntar antes").tag(true)
            }
        } label: { line("Na data", label) { FieldIcon(symbol: ask ? "questionmark.circle" : "bolt.circle") } }
        .menuOrder(.fixed).buttonStyle(.plain).accessibilityLabel("Na data: \(label)")
    }
    /// Ícone, nome à esquerda, o que foi escolhido à direita.
    private func line<Icon: View>(_ title: String, _ value: String, alert: Bool = false, @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: 14) {
            icon().frame(width: 34)
            Text(title).foregroundStyle(Color.primary)
            HStack(spacing: 6) {
                Text(value).lineLimit(1).foregroundStyle(alert ? Color.miss : Color.soft)
                Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.soft).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .cardRow()
    }

    private var potMonth: String {
        if model.envelopesMode, let card {
            return t.inv ?? Engine.invoiceOf(card, t.date)
        }
        return Dates.month(t.date)
    }

    private var potLine: some View {
        let m = potMonth
        let envSummary = model.envelopesMode ? model.envelopeSummary(m) : nil
        return Menu {
            ForEach(quickPots) { p in
                let hasLimit = !model.envelopesMode || (envSummary?.availableLimit(p.id) ?? 0) > 0
                Toggle(isOn: Binding { t.cat == p.id } set: { _ in t.cat = p.id; pickedPot = true }) {
                    Text(p.name)
                    Text(hasLimit ? reais(model.available(m, p.id)) : "Sem limite")
                    Image(systemName: model.symbol(p.id))
                }
            }
            Divider()
            Button("Todos os \(model.potWord)s", systemImage: "square.grid.2x2") { open(.pot) }
        } label: {
            line(model.potWord.capitalizedFirst, t.cat == nil ? "Escolher" : model.potName(t.cat), alert: t.cat == nil && amount > 0) {
                if let c = t.cat { Seal(symbol: model.symbol(c), color: model.color(c)) } else { FieldIcon(symbol: "tray") }
            }
        }
        .menuOrder(.fixed).buttonStyle(.plain).accessibilityLabel("\(model.potWord.capitalizedFirst): \(t.cat == nil ? "escolher" : model.potName(t.cat))")
    }
    private func splitLine(_ n: Int) -> some View {
        Button { open(.split) } label: { line("\(model.potWord.capitalizedFirst)s", "\(n) \(model.potWord)s") { FieldIcon(symbol: "arrow.triangle.branch") } }.buttonStyle(.plain)
    }
    /// Os potes dos últimos gastos; o escolhido sempre aparece.
    private var quickPots: [Pot] {
        let most = 5
        var ids: [String] = []
        for x in model.budget.txList.reversed() where x.kind == .expense {
            if let c = visible(x.cat), !ids.contains(c) { ids.append(c) }
            if ids.count == most { break }
        }
        for p in model.budget.catList where ids.count < most && !p.hidden && !ids.contains(p.id) { ids.append(p.id) }
        if let c = t.cat, model.budget.cats[c] != nil, !ids.contains(c) { if ids.count == most { ids[most - 1] = c } else { ids.append(c) } }
        return ids.compactMap { model.budget.cats[$0] }
    }

    private var whereLine: some View {
        let title = t.isPurchase ? "Onde foi" : t.kind == .income ? "De onde veio" : "Descrição"
        return HStack(spacing: 14) {
            FieldIcon(symbol: t.isPurchase ? "storefront" : "text.alignleft").frame(width: 34)
            TextField(smart && move == .expense && naming ? "Mercado 45,90 no Itaú" : title, text: $text)
                .focused($naming).submitLabel(.done).accessibilityLabel(title)
            if smart && move == .expense && naming && !text.isEmpty, let x = past {
                Button { reuse(x) } label: {
                    Text(x.desc.count > 18 ? "\(x.desc.prefix(17))…" : x.desc).font(.subheadline.weight(.semibold)).lineLimit(1).foregroundStyle(Color.act)
                        .padding(.horizontal, 12).frame(minHeight: 34).background(Color.act.opacity(0.12), in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(.plain).fixedSize().accessibilityLabel("Usar \(x.desc)")
            }
        }
        .cardRow()
    }

    private func accountLine(_ title: String, _ id: String, _ list: [Account], pick: @escaping (String) -> Void) -> some View {
        let a = model.budget.accounts[id], banks = list.filter { !$0.isCard }, cards = list.filter(\.isCard)
        return Menu {
            if !banks.isEmpty { Section("Contas") { ForEach(banks) { accountItem($0, id, pick) } } }
            if !cards.isEmpty { Section("Cartões") { ForEach(cards) { accountItem($0, id, pick) } } }
        } label: {
            line(title, a == nil ? "Escolher" : model.accountTag(id)) {
                if let a { AccountIcon(account: a) } else { FieldIcon(symbol: "building.columns") }
            }
        }
        .menuOrder(.fixed).buttonStyle(.plain).accessibilityLabel("\(title): \(a == nil ? "escolher" : model.accountTag(id))")
    }
    private func accountItem(_ a: Account, _ id: String, _ pick: @escaping (String) -> Void) -> some View {
        let c = model.card(a.id)
        return Toggle(isOn: Binding { a.id == id } set: { _ in pick(a.id) }) {
            Text(a.label)
            Text(c.map { "\(reais($0.toPay)), vence \(dayShort($0.next.due))" } ?? reais(Engine.accountBalance(model.budget, a.id)))
            Image(systemName: a.isCard ? "creditcard" : "building.columns")
        }
    }

    private var dateLine: some View {
        Menu {
            Button("Hoje") { setDate(model.today) }
            Button("Ontem") { setDate(Dates.add(days: -1, to: model.today)) }
            Button("Outro dia", systemImage: "calendar") { open(.date) }
        } label: { line(once ? "Data" : "Próxima vez", dateLabel) { FieldIcon(symbol: "calendar") } }
        .menuOrder(.fixed).buttonStyle(.plain).accessibilityLabel("\(once ? "Data" : "Próxima vez"): \(dateLabel)")
    }
    private var dateLabel: String {
        t.date == model.today ? "Hoje" : t.date == Dates.add(days: -1, to: model.today) ? "Ontem" : t.date.prefix(4) == model.today.prefix(4) ? dayShort(t.date) : dayNumeric(t.date)
    }
    private func setDate(_ d: String) { t.date = d; pickedDate = true; nth = nil }

    /// Fecha o teclado antes de abrir uma página dentro da mesma janela.
    private func open(_ c: Choice) { typing = false; naming = false; choosing = c }
    @ViewBuilder private func chooser(_ c: Choice) -> some View {
        switch c {
        case .pot: PotChooser(month: potMonth, selection: Binding { t.cat } set: { t.cat = $0; pickedPot = true })
        case .date:
            ScrollView {
                Card {
                    DatePicker("Data", selection: Binding { Dates.date(t.date) } set: { setDate(Dates.from($0)) }, in: Dates.date("2000-01-01")...Dates.date("2100-12-31"), displayedComponents: .date)
                        .datePickerStyle(.graphical).labelsHidden().padding(.horizontal, 12)
                }
            }
            .background(Color.page)
            .navigationTitle(once ? "Data" : "Próxima vez")
            .navigationBarTitleDisplayMode(.inline)
        case .split:
            page("Dividir em \(model.potWord)s") { splitting }
                .onDisappear {                                    // abriu e voltou sem dividir nada
                    if let parts = t.split, parts.count == 2, parts[1].v == 0, parts[1].cat == nil { t.cat = parts[0].cat; t.split = nil }
                }
        case .share: page("Outra pessoa") { sharingFields }
        case .owner: page("De outra pessoa") { ownerFields }
        case .tax: page("Renda da PJ") { taxField }
        case .note: page("Nota") { noteField.onAppear { noting = true } }
        }
    }
    private func page<V: View>(_ title: String, @ViewBuilder _ content: () -> V) -> some View {
        ScrollView { VStack(spacing: 12) { content() }.padding(.vertical, 16) }
            .background(Color.page)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }

    private var dateRow: some View {
        FieldRow(title: !once ? "Próxima vez" : "Data") { FieldIcon(symbol: "calendar") } content: {
            Text(t.date == model.today ? "Hoje" : t.date == Dates.add(days: -1, to: model.today) ? "Ontem" : dayLong(t.date).capitalizedFirst).lineLimit(1)
        } trailing: {
            DatePicker("Data", selection: Binding { Dates.date(t.date) } set: { t.date = Dates.from($0); pickedDate = true }, in: Dates.date("2000-01-01")...Dates.date("2100-12-31"), displayedComponents: .date).labelsHidden()
        }
    }

    private var sharingFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            Fields {
                Toggle("Outra pessoa paga parte", isOn: Binding { sharing } set: { share($0) }).cardRow()
                if sharing {
                    TextRow(title: "Quem", text: $t.who, prompt: "Nome").cardRow()
                    AmountField(title: "Parte dessa pessoa", value: Binding { t.share } set: { if $0 != t.share { halved = false; t.share = $0 } }).cardRow()
                }
            }
            if sharing && amount > 0 && t.share != amount && t.kind == .expense {
                Button("Essa pessoa paga tudo") { halved = false; t.share = amount }.buttonStyle(.bordered).padding(.horizontal, inner)
            }
            if sharing && t.share > 0 && t.share <= amount {
                Text(t.kind == .refund ? "Abate \(reais(t.share)) do que essa pessoa deve." : "O \(model.potWord) conta \(reais(amount - t.share)). Os outros \(reais(t.share)) ficam em A receber.")
                    .font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner)
            }
        }
    }
    private var ownerFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            Fields {
                Toggle("O dinheiro é de outra pessoa", isOn: Binding { theirs } set: { own($0) }).cardRow()
                if theirs { TextRow(title: "Quem", text: $t.who, prompt: "Nome").cardRow() }
            }
            Text(model.envelopesMode
                 ? "Paga o que essa pessoa deve e guarda o resto para as próximas contas dela. Não conta como sua renda nem nos seus gastos."
                 : "Paga o que essa pessoa deve e guarda o resto para as próximas contas dela. Não conta como sua renda nem entra no dinheiro livre.")
                .font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner)
        }
    }
    private func own(_ on: Bool) {
        withAnimation { theirs = on }
        if on { pj = false }
        if on && t.who.isEmpty { t.who = model.budget.txList.last { !$0.who.isEmpty }?.who ?? "" }
    }
    private func share(_ on: Bool) {
        withAnimation { sharing = on }
        if on && t.share == 0 { t.share = amount / 2; halved = true }
        // O nome da última vez: quem divide costuma ser sempre a mesma pessoa.
        if on && t.who.isEmpty { t.who = model.budget.txList.last { !$0.who.isEmpty }?.who ?? "" }
    }

    private var fixedFields: some View {
        Fields {
            dateRow
            Toggle("Valor negativo", isOn: $negative).cardRow()
        }
    }

    // ---------- barra das opções ----------
    /// Fica presa em cima do teclado, sempre à vista. O botão usado muda de cor e mostra o que foi escolhido.
    private var bottom: some View {
        VStack(spacing: 8) {
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(.subheadline.weight(.medium)).foregroundStyle(Color.miss)
                    .padding(.horizontal, 16).padding(.vertical, 10).background(Color.card, in: .rect(cornerRadius: 18))
            }
            if !fixed { bar }
        }
        .padding(.horizontal, 16).padding(.bottom, 8).frame(maxWidth: .infinity)
    }
    private var bar: some View {
        HStack(spacing: 0) {
            if let card, t.isPurchase, once { cardOptions(card) }
            if t.kind != .refund && (isNew || rec != nil) {
                Menu {
                    Picker("Repetir", selection: $freq) {
                        if rec == nil { Text("Nunca").tag(Frequency?.none) } else { Text("Uma vez").tag(Frequency?.some(.once)) }
                        Text("Toda semana").tag(Frequency?.some(.week)); Text("Todo mês").tag(Frequency?.some(.month)); Text("Todo ano").tag(Frequency?.some(.year))
                    }
                } label: { option(freqLabel, "repeat", on: freq != nil && freq != .once) }
                .menuOrder(.fixed).off(!canRepeat).accessibilityLabel("Repetir: \(freqLabel)")
            }
            if (t.kind == .expense && once) || (t.isPurchase && t.split != nil) {
                Button { if t.split == nil { divide() }; open(.split) } label: { option(t.split.map { "\($0.count) \(model.potWord)s" } ?? "Dividir", "arrow.triangle.branch", on: t.split != nil) }
                    .off(!canSplit && t.split == nil).accessibilityLabel("Dividir em vários \(model.potWord)s")
            }
            if t.isPurchase {
                Button { if !sharing { share(true) }; open(.share) } label: { option(sharing && !t.who.isEmpty ? t.who : "Pessoa", "person.2", on: sharing && canShare) }
                    .off(!canShare).accessibilityLabel("Outra pessoa paga parte")
            }
            if t.kind == .income && t.payback == nil {
                Button { if !theirs { own(true) }; open(.owner) } label: { option(theirs && !t.who.isEmpty ? t.who : "Pessoa", "person", on: theirs) }
                    .accessibilityLabel("O dinheiro é de outra pessoa")
            }
            if canTax {
                Button { pj = true; open(.tax) } label: { option("PJ", "building.columns", on: pj) }.accessibilityLabel("Veio da PJ")
            }
            if t.kind == .income && rec == nil && !theirs && (!owed.isEmpty || t.payback != nil) { paybackOption }
            Button { open(.note) } label: { option("Nota", "note.text", on: !t.note.isEmpty) }
        }
        .buttonStyle(.plain).padding(4)
        .glassEffect(.regular, in: .capsule)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
    private var paybackOption: some View {
        let list = owed
        return Menu {
            Picker("Devolução de", selection: $t.payback) {
                Text("Nenhuma").tag(String?.none)
                ForEach(list) { r in Text("\(owedTitle(r)), \(reais(r.left))").tag(String?.some(r.id)) }
                if let id = t.payback, !list.contains(where: { $0.id == id }) {
                    Text(model.budget.tx[id].map { $0.desc.isEmpty ? "Conta dividida" : $0.desc } ?? "Conta apagada").tag(String?.some(id))
                }
            }
        } label: { option("Devolução", "person.2", on: t.payback != nil) }
        .menuOrder(.fixed)
    }
    @ViewBuilder private func cardOptions(_ card: Account) -> some View {
        let auto = Engine.invoiceOf(card, t.date), invoices = Set([-1, 0, 1].map { Dates.add(auto, $0) } + [t.inv ?? auto]).sorted()
        Menu {
            if t.n > 1 {
                Picker(t.kind == .expense ? "Começar na parcela" : "Quantas já caíram", selection: $t.first) { ForEach(1...t.n, id: \.self) { Text("\($0) de \(t.n)").tag($0) } }.pickerStyle(.menu)
            }
            Picker("Parcelas", selection: Binding { t.n } set: { t.n = $0; t.first = min(t.first, $0); pickedParcels = true }) {
                Text("À vista").tag(1)
                ForEach(2...48, id: \.self) { n in Text(amount > 0 ? "\(n)x de \(num(Engine.parcels(amount, n)[1]))" : "\(n)x").tag(n) }
            }
            .pickerStyle(.inline)
        } label: { option(t.n > 1 ? "\(t.n)x" : "Parcelas", "square.stack", on: t.n > 1) }
        .menuOrder(.fixed).off(sharing && t.n == 1).accessibilityLabel("Parcelas: \(t.n == 1 ? "à vista" : "\(t.n)")")
        Menu {
            Picker("Fatura", selection: Binding { t.inv ?? auto } set: { t.inv = $0 == auto ? nil : $0 }) {
                ForEach(invoices, id: \.self) { Text("Vence \(dayShort(Engine.dueDate(card, $0)))").tag($0) }
            }
        } label: { option(t.inv.map { dayShort(Engine.dueDate(card, $0)) } ?? "Fatura", "doc.text", on: t.inv != nil) }
        .menuOrder(.fixed).accessibilityLabel("Fatura que vence \(dayShort(Engine.dueDate(card, t.inv ?? auto)))")
    }
    private func option(_ title: String, _ symbol: String, on: Bool) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(height: 22).accessibilityHidden(true)
            Text(title).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 3).frame(maxWidth: 88, minHeight: 50)
        .foregroundStyle(on ? Color.onAct : Color.primary).background(on ? Color.act : .clear, in: .capsule).contentShape(.capsule)
    }
    private var freqLabel: String {
        switch freq {
        case .week: "Semanal"
        case .month: "Mensal"
        case .year: "Anual"
        case .once, nil: "Repetir"
        }
    }
    private func divide() { t.split = [SplitPart(cat: t.cat, v: amount), SplitPart()]; freq = once ? rec?.freq : nil }
    private var taxField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Fields {
                Toggle("Veio da PJ", isOn: $pj).cardRow()
                if pj { AmountField(title: "Separar para impostos", value: $t.tax).cardRow() }
            }
        }
    }
    private var noteField: some View {
        Fields { TextField("Observação", text: $t.note, axis: .vertical).lineLimit(1...6).focused($noting).accessibilityLabel("Observação").cardRow() }
    }

    private var canSplit: Bool { t.kind == .expense && t.split == nil && once && !sharing }
    private var canTax: Bool { t.kind == .income && t.payback == nil && !theirs && model.budget.settings.taxCat != nil }
    private var canRepeat: Bool { t.kind != .refund && t.split == nil && result.n == 1 && (isNew || rec != nil) }

    @ViewBuilder private var splitting: some View {
        if t.isPurchase, let parts = t.split {
            let left = amount - parts.reduce(0) { $0 + $1.v }
            VStack(alignment: .leading, spacing: 8) {
                Fields {
                    ForEach(parts.indices, id: \.self) { i in
                        VStack(spacing: 4) {
                            LabeledContent("\(model.potWord.capitalizedFirst) \(i + 1)") { PotPicker(title: "\(model.potWord.capitalizedFirst) \(i + 1)", selection: part(i).cat).labelsHidden().pickerStyle(.menu) }
                            AmountField(title: "Valor", value: part(i).v)
                        }
                        .cardRow()
                    }
                    Button("Mais um \(model.potWord)", systemImage: "plus") { withAnimation { t.split?.append(SplitPart(v: max(0, left))) } }.cardRow()
                    Button("Não dividir", systemImage: "xmark") { choosing = nil; t.cat = t.split?.first?.cat; t.split = nil }.cardRow()
                }
                Hint(left == 0 ? "Tudo dividido" : left > 0 ? "Falta dividir \(reais(left))" : "Passou \(reais(-left))", alert: left != 0).font(.footnote).padding(.horizontal, inner)
            }
        }
    }
    private func part(_ i: Int) -> Binding<SplitPart> {
        Binding { t.split.flatMap { i < $0.count ? $0[i] : nil } ?? SplitPart() } set: { if let n = t.split?.count, i < n { t.split?[i] = $0 } }
    }

    // ---------- frase e sugestões ----------
    /// O último lugar que combina com o que está sendo escrito.
    private var past: Tx? {
        let q = Importer.plain(t.desc)
        guard !q.isEmpty else { return nil }
        return model.budget.txList.last {
            guard $0.kind == .expense, !$0.isSplit, !$0.desc.isEmpty else { return false }
            let name = Importer.plain($0.desc)
            return name != q && name.contains(q)
        }
    }
    private func reuse(_ x: Tx) {
        locked = true
        if !pickedPot, let c = visible(x.cat) { t.cat = c }       // conta e pote escolhidos no toque ficam
        if !pickedAccount && model.activeAccounts.contains(where: { $0.id == x.acc }) { t.acc = x.acc }
        t.desc = x.desc; text = x.desc
        naming = false
        if amount == 0 { typing = true }
    }

    private func visible(_ c: String?) -> String? { c.flatMap { model.budget.cats[$0]?.hidden == false ? $0 : nil } }

    private func understand() {
        if !smart || locked || t.kind == .transfer {
            t.desc = text
            if t.isPurchase && t.split == nil && isNew && !pickedPot { t.cat = visible(Importer.guessCat(model.budget, text)) }
            return
        }
        // Valor digitado à mão não é trocado; conta, data, parcelas e nome continuam vindo da frase.
        let byHand = amount != 0 && amount != parsed
        let x = Importer.parseText(model.budget, text, today: model.today, value: byHand ? amount : nil, usual: initial.acc)
        if !byHand { parsed = x.v; amount = x.v }
        t.desc = x.desc
        if !pickedKind && t.split == nil { t.kind = x.kind }
        if !pickedDate { t.date = x.date }
        if t.isPurchase && !pickedPot { t.cat = visible(x.cat) }
        if !pickedAccount && (t.isPurchase || !model.budget.isCard(x.acc)) { t.acc = x.acc }
        if t.kind == .income && card != nil { t.acc = model.cashAccounts.first?.id ?? "" }
        if !pickedParcels { t.n = card != nil && t.kind == .expense ? x.n : 1; t.first = 1 }
    }
    /// Ao sair do campo, fica só o nome: o resto da frase já foi para as outras linhas.
    private func tidy() {
        if smart && !locked && amount != 0 { locked = true; text = t.desc }
        if t.isPurchase && t.cat == nil && t.split == nil && !pickedPot { t.cat = visible(Importer.guessCat(model.budget, t.desc)) }
    }

    // ---------- ações ----------
    private func choose(_ m: Move) {
        pickedKind = true
        withAnimation { t.kind = m.kind }
        if (t.kind == .income || t.kind == .transfer) && card != nil { cardBefore = t.acc; t.acc = model.cashAccounts.first?.id ?? "" }
        else if t.isPurchase, let c = cardBefore { t.acc = c; cardBefore = nil }
        if m == .payment && !model.budget.isCard(t.to) { t.to = model.activeCards.first?.id }
        if m == .transfer && (t.to == nil || t.to == t.acc || model.budget.isCard(t.to)) { t.to = model.cashAccounts.first { $0.id != t.acc }?.id }
        if m != .payment && m != .transfer { t.to = nil }
        if m != .expense { t.split = nil }
        if m == .refund { freq = nil }
    }
    /// O pagamento já vem com o total da fatura, até a pessoa digitar outro valor.
    private func fillPayment(before old: String?) {
        guard isNew else { return }
        let was = old.flatMap { model.card($0)?.toPay }
        if move == .payment { if amount == 0 || amount == was { amount = max(0, model.card(t.to ?? "")?.toPay ?? 0) } }
        else if let was, amount == was { amount = 0 }
    }
    private func suggestTax() { t.tax = Int((Double(amount) * model.budget.settings.taxPct / 100).rounded()) }

    private func submit() {
        tidy()
        do { try save(); dismiss() } catch let e as Invalid { withAnimation { error = e.message } } catch { self.error = "Não foi possível salvar." }
    }
    private func save() throws {
        var x = result
        if x.kind == .income && theirs && x.payback == nil && x.who.isEmpty { throw Invalid("Diga de quem é o dinheiro.") }
        if isNew && move == .payment && x.desc.isEmpty { x.desc = "Pagamento da fatura" }
        if let f = freq ?? (later || rec != nil ? Frequency.once : nil) {
            try model.change(f != .once ? "Agendado" : later ? "Agendado para \(dayShort(x.date))" : "\(move.title): \(reais(x.v))") {
                try $0.schedule(x, f, id: rec?.id, ask: ask, nth: f == .month ? nth : nil, today: model.today)
                if !isNew && rec == nil { $0.tx[initial.id] = nil }      // o lançamento virou agendado
            }
            return
        }
        try model.budget.validate(x, today: model.today)
        model.change(!isNew ? "Alterado" : x.kind == .expense && !x.isSplit ? "\(model.potName(x.cat)): \(reais(x.v))" : "\(move.title): \(reais(x.v))") { $0.put(x) }
    }
    private func delete() {
        if let rec { model.change(rec.freq == .once ? "Agendamento apagado" : "Não repete mais") { $0.recs[rec.id] = nil } } else { model.change("Apagado") { $0.tx[initial.id] = nil } }
        dismiss()
    }
}

/// Janela para mudar a data de um agendado sem mexer no saldo.
struct RescheduleSheet: View {
    @Environment(AppModel.self) private var model
    var id: String
    @State private var newDate = ""

    var body: some View {
        let rec = model.budget.recs[id]
        let title = rec.map { $0.tx.desc.isEmpty ? ($0.tx.cat.map(model.potName) ?? TxRow.title($0.tx.kind)) : $0.tx.desc } ?? "Agendado"
        let chosen = newDate.isEmpty ? (rec?.next ?? model.today) : newDate
        FormSheet(title: "Mudar data", confirm: "Salvar data", enabled: rec != nil, dirty: rec != nil && chosen != rec?.next) {
            guard rec != nil else { throw Invalid("Agendamento não encontrado.") }
            try model.change("Data alterada para \(dayShort(chosen))") {
                try $0.rescheduleScheduled(id, to: chosen)
            }
        } content: {
            if let r = rec {
                Section {
                    Row(title: title, detail: "Estava em \(dayShort(r.next))", value: reais(r.tx.v)) {
                        Seal(symbol: r.tx.kind == .income ? "arrow.down.left" : "calendar", color: r.tx.kind == .income ? .potGreen : .brand)
                    }
                }
                Section {
                    DatePicker("Nova data", selection: Binding { Dates.date(chosen) } set: { newDate = Dates.from($0) },
                               in: Dates.date("2000-01-01")...Dates.date("2100-12-31"), displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                        .padding(.horizontal, 12)
                } footer: {
                    Text(r.freq == .once
                         ? "Só muda o dia previsto; o saldo só muda depois que você confirmar."
                         : "Muda só esta vez; as próximas continuam no dia combinado.")
                }
            } else {
                Text("Agendamento não encontrado.").foregroundStyle(Color.soft)
            }
        }
        .onAppear { if newDate.isEmpty { newDate = rec?.next ?? model.today } }
    }
}

/// Escolher o pote vendo quanto tem em cada um.
private struct PotChooser: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var month: String
    @Binding var selection: String?
    @State private var query = ""

    var body: some View {
        let q = Importer.plain(query)
        let all = model.budget.catList.filter { (!$0.hidden || $0.id == selection) && (q.isEmpty || Importer.plain($0.name).contains(q)) }
        List {
            Group {
                ForEach(model.budget.groupList.filter { g in all.contains { $0.group == g } }, id: \.self) { g in
                    Section(g) { ForEach(all.filter { $0.group == g }) { row($0) } }
                }
                if q.isEmpty { Button("Deixar sem \(model.potWord)", systemImage: "tray") { selection = nil; dismiss() } }
            }
            .listRowBackground(Color.card)
        }
        .pageBackground()
        .searchable(text: $query, prompt: "Buscar \(model.potWord)")
        .navigationTitle(model.potWord.capitalizedFirst)
        .navigationBarTitleDisplayMode(.inline)
    }
    private func row(_ p: Pot) -> some View {
        let hasLimit = !model.envelopesMode || (model.envelopeSummary(month).values[p.id] ?? 0) > 0
        let v = model.available(month, p.id)
        return Button { selection = p.id; dismiss() } label: {
            HStack(spacing: 8) {
                Row(
                    title: p.name,
                    value: hasLimit ? num(v) : "Sem limite",
                    valueColor: !hasLimit ? .soft : v < 0 ? .miss : v > 0 ? .good : .soft
                ) { Seal(symbol: model.symbol(p.id), color: model.color(p.id)) }
                if p.id == selection { Image(systemName: "checkmark").fontWeight(.bold).foregroundStyle(Color.brand).accessibilityHidden(true) }
            }
        }
        .buttonStyle(.plain).accessibilityAddTraits(p.id == selection ? .isSelected : [])
    }
}

/// "Ana, Luz": quem deve e de quê.
func owedTitle(_ r: Receivable) -> String {
    [r.tx.who, r.tx.desc].filter { !$0.isEmpty }.joined(separator: ", ").ifEmpty("Conta dividida")
}
extension String {
    fileprivate func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
}
extension View {
    /// Opção que não combina com o que já foi escolhido: continua no lugar, apagada.
    fileprivate func off(_ on: Bool) -> some View { disabled(on).opacity(on ? 0.35 : 1) }
}
