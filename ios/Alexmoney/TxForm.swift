import AlexmoneyCore
import SwiftUI

/// Registrar e editar: o que se usa sempre cabe acima do teclado; o resto são botões na própria tela.
struct TxForm: View {
    enum Mode { case new, edit(String), recurring(String), pay(String), interest(String), transfer(String), refund(String), receive(String) }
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
    @FocusState private var typing: Bool
    @FocusState private var naming: Bool
    @State private var noteOpen = false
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
        self.pj = initial.tax > 0
        self.negative = initial.v < 0
        self.pickedPot = initial.cat != nil
        self.sharing = initial.share > 0
        self.halved = initial.share == 0
    }

    private enum Choice: Hashable { case pot, account, from, to, date }

    private var fixed: Bool { initial.kind == .start || initial.kind == .adjust }
    /// Lançamento comum, ou agendado para entrar uma única vez.
    private var once: Bool { rec == nil || rec?.freq == .once }
    /// Data que ainda não chegou: o lançamento fica agendado e entra no dia.
    private var later: Bool { !fixed && t.date > model.today }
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
        if x.payback != nil { x.tax = 0; x.taxCat = nil }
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
                        paymentFields
                        if t.isPurchase { if t.split == nil { potStrip } else { splitting } }
                        if t.kind != .transfer { accountAndDate }
                        main
                        options
                        sharingFields
                        taxField
                        if noteOpen || !t.note.isEmpty { noteField }
                    }
                    if !isNew {
                        Fields {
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
            }
            .safeAreaInset(edge: .bottom) { SaveBar(title: later && rec == nil ? "Agendar" : "Salvar", enabled: amount > 0 || initial.kind == .start, error: error, action: submit) }
        }
        .sheets($nested)
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(dirty)
        .sensoryFeedback(.error, trigger: error) { $1 != nil }
        .onAppear { if smart { typing = true } }
        .onChange(of: result) { error = nil }
        .onChange(of: amount) { if pj { suggestTax() }; if sharing && halved { t.share = amount / 2 } }
        .onChange(of: result.n) { _, n in if n > 1 { freq = once ? rec?.freq : nil } }
        .onChange(of: pj) { _, on in if on { suggestTax() } }
        .onChange(of: t.acc) { if !fixed { t.inv = nil } }
        .onChange(of: t.date) { if !fixed { t.inv = nil } }
        .onChange(of: t.to) { old, _ in fillPayment(before: old) }
        .onChange(of: text) { understand() }
        .onChange(of: naming) { _, on in if !on { tidy() } }
    }

    private var dirty: Bool { result != initial || freq != rec?.freq }
    private var title: String { rec != nil ? "Agendado" : fixed ? TxRow.title(initial.kind) : isNew ? "Registrar" : "Editar" }

    private var hero: some View {
        let i = impact
        return Band(level: i.level, color: move.colors.0, water: move.colors.1) {
            VStack(spacing: 4) {
                CentsField(title: t.isPurchase && t.n > 1 ? "Valor total da compra" : "Valor", value: $amount, focus: $typing)
                if fixed { Text(model.accountName(t.acc)).font(.subheadline.weight(.semibold)) } else if rec != nil { kindLabel }
                if !fixed && rec == nil {                     // a linha fica reservada: a tela não pula enquanto se digita
                    HStack(spacing: 6) {
                        if i.over { Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true) }
                        Text(i.note.isEmpty ? " " : i.note).lineLimit(1).minimumScaleFactor(0.8).monospacedDigit().contentTransition(.numericText())
                    }
                    .font(.subheadline.weight(.medium)).accessibilityHidden(i.note.isEmpty)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
    /// O tipo fica no alto, no lugar do título, para o valor subir.
    private var kindMenu: some View {
        Menu {
            Picker("Tipo", selection: Binding { move } set: { choose($0) }) { ForEach(moves, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) } }
        } label: { kindLabel }
        .buttonStyle(.plain).accessibilityLabel("Tipo: \(move.title)")
    }
    private var kindLabel: some View {
        HStack(spacing: 8) {
            Image(systemName: move.symbol)
            Text(move.title)
            if rec == nil { Image(systemName: "chevron.up.chevron.down").font(.footnote) }
        }
        .font(.headline).foregroundStyle(.white).padding(.horizontal, 18).frame(minHeight: 40).background(.black.opacity(0.22), in: .capsule).contentShape(.capsule)
    }

    /// O efeito no pote enquanto se digita: a água da faixa é o que ainda sobra nele.
    private var impact: (note: String, level: Double?, over: Bool) {
        if fixed || rec != nil { return ("", nil, false) }
        if later { return ("Fica agendado e entra em \(dayShort(t.date))", nil, false) }
        switch move {
        case .income: return (t.payback == nil ? "Entra no dinheiro livre" : "Volta para o dinheiro livre", nil, false)
        case .transfer: return ("Não muda os potes", nil, false)
        case .payment:
            guard let c = model.card(t.to ?? "") else { return ("", nil, false) }
            if isNew && amount > 0 && amount < c.toPay { return ("Fica \(reais(c.toPay - amount)) \(amount < c.minPayment ? "em atraso" : "no rotativo")", nil, true) }
            return ("Fatura de \(reais(c.toPay)), vence \(dayShort(c.next.due))", nil, false)
        case .expense, .refund: break
        }
        if t.isPurchase && !t.isSplit && t.cat == nil && amount > 0 { return ("Sem pote, escolha um", nil, true) }
        guard !t.isSplit, let cat = t.cat, let line = Engine.expand(result, model.budget.accounts).first, model.calc.months[line.month] != nil else { return ("", nil, false) }
        let old = isNew ? 0 : Engine.expand(initial, model.budget.accounts).filter { $0.cat == cat && $0.month == line.month }.reduce(0) { $0 + $1.own }
        let before = model.calc.envelope(line.month, cat).avail + old, after = before - line.own, name = model.potName(cat)
        if after < 0 { return ("Passa \(reais(-after)) do pote \(name)", 0.05, true) }
        return ("Sobram \(reais(after)) em \(name)", waterLevel(after, of: max(before, after)), false)
    }

    // ---------- linhas ----------
    @ViewBuilder private var paymentFields: some View {
        if move == .payment && isNew && rec == nil, let c = model.card(t.to ?? ""), c.toPay > 0 {
            let minPay = c.minPayment
            VStack(alignment: .leading, spacing: 12) {
                if minPay > 0 && minPay < c.toPay {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            paymentOption("Total", value: c.toPay)
                            paymentOption("Mínimo", value: minPay)
                        }
                        .padding(.horizontal, side)
                        Text("Mínimo sugerido (\(percentText(c.card.minimumPercent))% + rotativo/parcelas). Se o banco mostrar outro valor, digite acima.")
                            .font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner)
                    }
                }
                if amount > 0 && amount < c.toPay {
                    let rest = c.toPay - amount, est = Engine.revolvingEstimate(rest, rate: c.card.revolvingRate), short = amount < minPay
                    Card {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(short ? "Fica em atraso: \(reais(rest))" : "Vai para o rotativo: \(reais(rest))", systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.miss)
                            if short {
                                Text("Abaixo do mínimo sugerido (\(reais(minPay))): pode gerar multa de 2% e atraso.")
                                    .font(.footnote.weight(.medium)).foregroundStyle(Color.miss)
                            }
                            Text("Esse valor continua como dívida na próxima fatura. Em 30 dias, a estimativa de encargos é de \(reais(est.total)) (juros ~\(percentText(c.card.revolvingRate))% a.m. + IOF).")
                                .font(.footnote).foregroundStyle(Color.soft)
                            Text(short ? "Lance os juros e a multa reais quando a fatura fechar." : "Pela regra do Banco Central, o saldo só fica no rotativo até a próxima fatura: lá precisa quitar ou parcelar. Lance os juros reais quando a fatura fechar.")
                                .font(.footnote).foregroundStyle(Color.soft)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                    }
                }
            }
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

    private var main: some View {
        Fields {
            FieldRow(title: t.isPurchase ? "Onde foi" : t.kind == .income ? "De onde veio" : "Descrição") { FieldIcon(symbol: t.isPurchase ? "storefront" : "text.alignleft") } content: {
                TextField(smart && move == .expense ? "Mercado 45,90 no Itaú" : t.kind == .income ? "Salário" : "Opcional", text: $text)
                    .focused($naming).submitLabel(.done).accessibilityLabel("Descrição")
            } trailing: { EmptyView() }
            if smart && move == .expense && naming && !past.isEmpty { suggestions }
            if t.kind == .transfer {
                accountRow("Sai de", t.acc, .from)
                accountRow(move == .payment ? "Cartão" : "Vai para", t.to ?? "", .to)
                dateRow
            }
        }
    }

    // ---------- potes à vista ----------
    /// Os quatro potes dos últimos gastos; o escolhido sempre aparece.
    private var quickPots: [Pot] {
        var ids: [String] = []
        for x in model.budget.txList.reversed() where x.kind == .expense {
            if let c = visible(x.cat), !ids.contains(c) { ids.append(c) }
            if ids.count == 4 { break }
        }
        for p in model.budget.catList where ids.count < 4 && !p.hidden && !ids.contains(p.id) { ids.append(p.id) }
        if let c = t.cat, model.budget.cats[c] != nil, !ids.contains(c) { if ids.count == 4 { ids[3] = c } else { ids.append(c) } }
        return ids.compactMap { model.budget.cats[$0] }
    }
    private var potStrip: some View {
        Card {
            HStack(alignment: .top, spacing: 2) {
                ForEach(quickPots) { p in
                    let v = model.calc.envelope(Dates.month(t.date), p.id).avail, on = t.cat == p.id
                    Button { t.cat = p.id; pickedPot = true } label: {
                        potCell(p.name, num(v), v < 0 ? .miss : v > 0 ? .good : .soft, on: on) { Seal(symbol: model.symbol(p.id), color: model.color(p.id)) }
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
                Button { open(.pot) } label: { potCell("Todos", " ", .soft, on: false) { Seal(symbol: "square.grid.2x2", color: .potGray) } }
                    .buttonStyle(.plain).accessibilityLabel("Todos os potes")
            }
            .padding(.horizontal, 6).padding(.vertical, 2)
        }
        .sensoryFeedback(.selection, trigger: t.cat)
    }
    private func potCell<Icon: View>(_ name: String, _ value: String, _ valueColor: Color, on: Bool, @ViewBuilder icon: () -> Icon) -> some View {
        VStack(spacing: 2) {
            icon()
            Text(name).font(.caption2).lineLimit(1)
            Text(value).font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(valueColor).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 6).padding(.horizontal, 2)
        .background(on ? Color.act.opacity(0.12) : .clear, in: .rect(cornerRadius: 14))
        .overlay { if on { RoundedRectangle(cornerRadius: 14).strokeBorder(Color.act, lineWidth: 2) } }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    // ---------- conta e data lado a lado ----------
    private var accountAndDate: some View {
        let a = model.budget.accounts[t.acc]
        return HStack(spacing: 8) {
            Button { open(.account) } label: {
                HStack(spacing: 10) {
                    if let a { AccountIcon(account: a) } else { FieldIcon(symbol: "building.columns") }
                    Text(a == nil ? "Escolher conta" : model.accountTag(t.acc)).foregroundStyle(a == nil ? Color.soft : Color.primary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).frame(minHeight: 48)
                .background(Color.card, in: .rect(cornerRadius: 18)).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityLabel("\(t.kind == .income ? "Entrou em" : "Conta ou cartão"): \(a == nil ? "escolher" : model.accountTag(t.acc))")
            Menu {
                Button("Hoje") { setDate(model.today) }
                Button("Ontem") { setDate(Dates.add(days: -1, to: model.today)) }
                Button("Outro dia", systemImage: "calendar") { open(.date) }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "calendar").foregroundStyle(Color.soft)
                    Text(dateLabel).lineLimit(1)
                }
                .padding(.horizontal, 14).frame(minHeight: 48)
                .background(Color.card, in: .rect(cornerRadius: 18)).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityLabel("\(once ? "Data" : "Próxima vez"): \(dateLabel)")
        }
        .padding(.horizontal, side)
    }
    private var dateLabel: String {
        t.date == model.today ? "Hoje" : t.date == Dates.add(days: -1, to: model.today) ? "Ontem" : t.date.prefix(4) == model.today.prefix(4) ? dayShort(t.date) : dayNumeric(t.date)
    }
    private func setDate(_ d: String) { t.date = d; pickedDate = true }

    /// Fecha o teclado antes de sair: se ele voltasse junto com a tela, cobriria o Salvar.
    private func open(_ c: Choice) { typing = false; naming = false; choosing = c }
    @ViewBuilder private func chooser(_ c: Choice) -> some View {
        switch c {
        case .pot: PotChooser(month: Dates.month(t.date), selection: Binding { t.cat } set: { t.cat = $0; pickedPot = true })
        case .from: AccountChooser(title: "Sai de", accounts: cash, selection: $t.acc)
        case .to: AccountChooser(title: move == .payment ? "Cartão" : "Vai para", accounts: accounts.filter { $0.isCard == (move == .payment) && $0.id != t.acc }, selection: Binding { t.to ?? "" } set: { t.to = $0 })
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
        case .account: AccountChooser(title: t.kind == .income ? "Entrou em" : "Conta ou cartão", accounts: t.kind == .income ? cash : accounts, selection: Binding { t.acc } set: { t.acc = $0; pickedAccount = true; cardBefore = nil })
        }
    }

    private func accountRow(_ title: String, _ id: String, _ choice: Choice) -> some View {
        let a = model.budget.accounts[id]
        return Button { open(choice) } label: {
            FieldRow(title: title) {
                if let a { AccountIcon(account: a) } else { FieldIcon(symbol: "building.columns") }
            } content: { Text(a == nil ? "Escolher" : model.accountTag(id)).foregroundStyle(a == nil ? Color.soft : Color.primary).lineLimit(1) } trailing: { Chevron() }
        }
        .buttonStyle(.plain)
    }

    private var dateRow: some View {
        FieldRow(title: !once ? "Próxima vez" : "Data") { FieldIcon(symbol: "calendar") } content: {
            Text(t.date == model.today ? "Hoje" : t.date == Dates.add(days: -1, to: model.today) ? "Ontem" : dayLong(t.date).capitalizedFirst).lineLimit(1)
        } trailing: {
            DatePicker("Data", selection: Binding { Dates.date(t.date) } set: { t.date = Dates.from($0); pickedDate = true }, in: Dates.date("2000-01-01")...Dates.date("2100-12-31"), displayedComponents: .date).labelsHidden()
        }
    }

    @ViewBuilder private var sharingFields: some View {
        if canShare && sharing {
            VStack(alignment: .leading, spacing: 8) {
                Fields {
                    FieldRow(title: "Quem paga parte") { FieldIcon(symbol: "person") } content: {
                        TextField("Nome", text: $t.who).submitLabel(.done).accessibilityLabel("Quem paga parte")
                    } trailing: { EmptyView() }
                    AmountField(title: "Parte dessa pessoa", value: Binding { t.share } set: { if $0 != t.share { halved = false; t.share = $0 } }).padding(.leading, 48).cardRow(minHeight: 56)
                }
                if t.share > 0 && t.share <= amount {
                    Text(t.kind == .refund ? "Abate \(reais(t.share)) do que essa pessoa deve." : "O pote conta \(reais(amount - t.share)). Os outros \(reais(t.share)) ficam em A receber.")
                        .font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner)
                }
            }
        }
    }
    private func share(_ on: Bool) {
        typing = false; naming = false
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

    // ---------- botões das opções ----------
    private var options: some View {
        let list = owed
        return VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                if let card, t.isPurchase, once { cardOptions(card) }
                if canRepeat {
                    Menu {
                        Picker("Repetir", selection: $freq) {
                            if rec == nil { Text("Nunca").tag(Frequency?.none) } else { Text("Uma vez").tag(Frequency?.some(.once)) }
                            Text("Toda semana").tag(Frequency?.some(.week)); Text("Todo mês").tag(Frequency?.some(.month)); Text("Todo ano").tag(Frequency?.some(.year))
                        }
                    } label: { option(freqLabel, "repeat", on: freq != nil && freq != .once) }
                    .accessibilityLabel("Repetir: \(freq == nil ? "nunca" : freqLabel)")
                }
                if canShare {
                    Button { share(!sharing) } label: { option(sharing && !t.who.isEmpty ? "\(t.who) paga" : "Outra pessoa", "person.2", on: sharing) }
                        .accessibilityLabel("Outra pessoa paga parte").accessibilityAddTraits(sharing ? .isSelected : [])
                }
                if canSplit || (t.isPurchase && t.split != nil) {
                    Button { divide() } label: { option(t.split == nil ? "Dividir" : "Dividido", "arrow.triangle.branch", on: t.split != nil) }
                        .accessibilityLabel("Dividir em vários potes").accessibilityAddTraits(t.split != nil ? .isSelected : [])
                }
                if canTax {
                    Button { typing = false; naming = false; withAnimation { pj.toggle() } } label: { option("Veio da PJ", "building.columns", on: pj) }
                        .accessibilityAddTraits(pj ? .isSelected : [])
                }
                if t.kind == .income && rec == nil && (!list.isEmpty || t.payback != nil) {
                    Menu {
                        Picker("Devolução de", selection: $t.payback) {
                            Text("Nenhuma").tag(String?.none)
                            ForEach(list) { r in Text("\(owedTitle(r)), \(reais(r.left))").tag(String?.some(r.id)) }
                            if let id = t.payback, !list.contains(where: { $0.id == id }) {
                                Text(model.budget.tx[id].map { $0.desc.isEmpty ? "Conta dividida" : $0.desc } ?? "Conta apagada").tag(String?.some(id))
                            }
                        }
                    } label: { option("Devolução", "person.2", on: t.payback != nil) }
                }
                Button { typing = false; naming = false; if noteOpen && t.note.isEmpty { noteOpen = false } else { noteOpen = true } } label: {
                    option("Observação", "note.text", on: !t.note.isEmpty)
                }
            }
            .buttonStyle(.plain)
            if card != nil && t.isPurchase && once && t.n > 1 {
                Text(t.kind == .expense ? "Cada mês do orçamento recebe só a sua parcela." : "Conte a parcela deste mês. O que já caiu volta agora para o pote; as que ainda viriam são canceladas mês a mês.")
                    .font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner - side)
            }
        }
        .padding(.horizontal, side)
    }
    @ViewBuilder private func cardOptions(_ card: Account) -> some View {
        let auto = Engine.invoiceOf(card, t.date), invoices = Set([-1, 0, 1].map { Dates.add(auto, $0) } + [t.inv ?? auto]).sorted()
        let buying = t.kind == .expense
        Menu {
            Picker(buying ? "Parcelas" : "Parcelas da compra", selection: Binding { t.n } set: { typing = false; naming = false; t.n = $0; t.first = min(t.first, $0); pickedParcels = true }) {
                Text("À vista").tag(1)
                ForEach(2...48, id: \.self) { n in Text(amount > 0 ? "\(n)x de \(num(Engine.parcels(amount, n)[1]))" : "\(n)x").tag(n) }
            }
        } label: { option(t.n == 1 ? "Parcelas" : amount > 0 ? "\(t.n)x de \(num(Engine.parcels(amount, t.n)[1]))" : "\(t.n)x", "square.stack", on: t.n > 1) }
        .accessibilityLabel("Parcelas: \(t.n == 1 ? "à vista" : "\(t.n)")")
        if t.n > 1 {
            Menu {
                Picker(buying ? "Começar na parcela" : "Quantas já caíram, com a deste mês", selection: $t.first) { ForEach(1...t.n, id: \.self) { Text("\($0) de \(t.n)").tag($0) } }
            } label: { option(buying ? "Começa na \(t.first)" : "Já caíram \(t.first)", "forward.end", on: t.first > 1) }
        }
        Menu {
            Picker("Fatura", selection: Binding { t.inv ?? auto } set: { t.inv = $0 == auto ? nil : $0 }) {
                ForEach(invoices, id: \.self) { Text("Vence \(dayShort(Engine.dueDate(card, $0)))").tag($0) }
            }
        } label: { option("Vence \(dayShort(Engine.dueDate(card, t.inv ?? auto)))", "doc.text", on: t.inv != nil) }
    }
    private func option(_ title: String, _ symbol: String, on: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(title).lineLimit(1).minimumScaleFactor(0.7).monospacedDigit()
        }
        .font(.footnote.weight(.semibold)).padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 40)
        .foregroundStyle(on ? Color.onAct : Color.act).background(on ? Color.act : Color.card, in: .rect(cornerRadius: 14)).contentShape(.rect)
    }
    private var freqLabel: String {
        switch freq {
        case .week: "Toda semana"
        case .month: "Todo mês"
        case .year: "Todo ano"
        case .once: "Uma vez"
        case nil: "Repetir"
        }
    }
    private func divide() {
        typing = false; naming = false
        withAnimation {
            if let parts = t.split { t.cat = parts.first?.cat; t.split = nil }
            else { t.split = [SplitPart(cat: t.cat, v: amount), SplitPart()]; freq = once ? rec?.freq : nil }
        }
    }
    @ViewBuilder private var taxField: some View {
        if canTax && pj { Fields { AmountField(title: "Separar para impostos", value: $t.tax).cardRow(minHeight: 56) } }
    }
    private var noteField: some View {
        Fields {
            FieldRow(title: "Observação") { FieldIcon(symbol: "note.text") } content: {
                TextField("Opcional", text: $t.note).focused($noting).submitLabel(.done).accessibilityLabel("Observação")
                    .onAppear { if noteOpen && t.note.isEmpty { noting = true } }
            } trailing: { EmptyView() }
        }
    }

    private var canSplit: Bool { t.kind == .expense && t.split == nil && once && !sharing }
    private var canTax: Bool { t.kind == .income && t.payback == nil && model.budget.settings.taxCat != nil }
    private var canRepeat: Bool { t.kind != .refund && t.split == nil && result.n == 1 && (isNew || rec != nil) }

    @ViewBuilder private var splitting: some View {
        if t.isPurchase, let parts = t.split {
            let left = amount - parts.reduce(0) { $0 + $1.v }
            VStack(alignment: .leading, spacing: 8) {
                Fields {
                    ForEach(parts.indices, id: \.self) { i in
                        VStack(spacing: 4) {
                            LabeledContent("Pote \(i + 1)") { PotPicker(title: "Pote \(i + 1)", selection: part(i).cat).labelsHidden().pickerStyle(.menu) }
                            AmountField(title: "Valor", value: part(i).v)
                        }
                        .cardRow()
                    }
                    Button("Mais um pote", systemImage: "plus") { withAnimation { t.split?.append(SplitPart(v: max(0, left))) } }.cardRow()
                    Button("Não dividir", systemImage: "xmark") { withAnimation { t.cat = t.split?.first?.cat; t.split = nil } }.cardRow()
                }
                Hint(left == 0 ? "Tudo dividido" : left > 0 ? "Falta dividir \(reais(left))" : "Passou \(reais(-left))", alert: left != 0).font(.footnote).padding(.horizontal, inner)
            }
        }
    }
    private func part(_ i: Int) -> Binding<SplitPart> {
        Binding { t.split.flatMap { i < $0.count ? $0[i] : nil } ?? SplitPart() } set: { if let n = t.split?.count, i < n { t.split?[i] = $0 } }
    }

    // ---------- frase e sugestões ----------
    /// Logo abaixo do campo: aparecer ou sumir não empurra o que se está digitando.
    private var suggestions: some View {
        let list = past
        return Chips(items: list.map { .init(id: $0.id, name: $0.desc, color: model.color($0.cat ?? noCategory)) }, selection: nil) { id in
            if let x = list.first(where: { $0.id == id }) { reuse(x) }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
    /// Os últimos lugares, sem repetir; ao digitar, só os que combinam.
    private var past: [Tx] {
        let q = Importer.plain(t.desc)
        var seen = Set<String>(), list: [Tx] = []
        for x in model.budget.txList.reversed() where x.kind == .expense && !x.isSplit && !x.desc.isEmpty {
            let name = Importer.plain(x.desc)
            if name == q || (!q.isEmpty && !name.contains(q)) || !seen.insert(name).inserted { continue }
            list.append(x)
            if list.count == 8 { break }
        }
        return list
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
        if isNew && move == .payment && x.desc.isEmpty { x.desc = "Pagamento da fatura" }
        if let f = freq ?? (later || rec != nil ? Frequency.once : nil) {
            try model.change(f != .once ? "Agendado" : later ? "Agendado para \(dayShort(x.date))" : "\(move.title): \(reais(x.v))") {
                try $0.schedule(x, f, id: rec?.id, today: model.today)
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
                if q.isEmpty { Button("Deixar sem pote", systemImage: "tray") { selection = nil; dismiss() } }
            }
            .listRowBackground(Color.card)
        }
        .pageBackground()
        .searchable(text: $query, prompt: "Buscar pote")
        .navigationTitle("Pote")
        .navigationBarTitleDisplayMode(.inline)
    }
    private func row(_ p: Pot) -> some View {
        let v = model.calc.envelope(month, p.id).avail
        return Button { selection = p.id; dismiss() } label: {
            HStack(spacing: 8) {
                Row(title: p.name, value: num(v), valueColor: v < 0 ? .miss : v > 0 ? .good : .soft) { Seal(symbol: model.symbol(p.id), color: model.color(p.id)) }
                if p.id == selection { Image(systemName: "checkmark").fontWeight(.bold).foregroundStyle(Color.brand).accessibilityHidden(true) }
            }
        }
        .buttonStyle(.plain).accessibilityAddTraits(p.id == selection ? .isSelected : [])
    }
}

private struct AccountChooser: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var title: String
    var accounts: [Account]
    @Binding var selection: String

    var body: some View {
        List {
            Group {
                let cash = accounts.filter { !$0.isCard }, cards = accounts.filter(\.isCard)
                if !cash.isEmpty { Section("Contas") { ForEach(cash) { row($0) } } }
                if !cards.isEmpty { Section("Cartões") { ForEach(cards) { row($0) } } }
            }
            .listRowBackground(Color.card)
        }
        .pageBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
    private func row(_ a: Account) -> some View {
        let c = model.card(a.id)
        return Button { selection = a.id; dismiss() } label: {
            HStack(spacing: 8) {
                Row(title: a.label, detail: c.map { "Vence \(dayShort($0.next.due))" } ?? "Saldo", value: num(c?.toPay ?? Engine.accountBalance(model.budget, a.id))) { AccountIcon(account: a) }
                if a.id == selection { Image(systemName: "checkmark").fontWeight(.bold).foregroundStyle(Color.brand).accessibilityHidden(true) }
            }
        }
        .buttonStyle(.plain).accessibilityAddTraits(a.id == selection ? .isSelected : [])
    }
}

/// "Ana, Luz": quem deve e de quê.
func owedTitle(_ r: Receivable) -> String {
    [r.tx.who, r.tx.desc].filter { !$0.isEmpty }.joined(separator: ", ").ifEmpty("Conta dividida")
}
extension String {
    fileprivate func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
}
