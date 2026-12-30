import AlexmoneyCore
import SwiftUI

struct AccountsView: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: Sheet?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { band; cash; cards; loans; refinancings; settings; closed }.padding(.bottom, 24)
            }
            .background(Color.page)
            .navigationTitle("Contas")
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
            .navigationDestination(for: String.self) { if model.budget.isCard($0) { InvoiceView(id: $0) } else { AccountView(id: $0) } }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { model.hideDebts.toggle() } label: { Image(systemName: model.hideDebts ? "eye.slash" : "eye") }
                        .accessibilityLabel(model.hideDebts ? "Mostrar empréstimos e parcelas futuras" : "Ocultar empréstimos e parcelas futuras")
                    Button("Configurações", systemImage: "gearshape") { model.showingSettings = true }
                }
            }
        }
        .sheets($sheet)
    }

    private var money: Int { model.cashAccounts.reduce(0) { $0 + Engine.accountBalance(model.budget, $1.id) } }
    private var cardsCurrent: Int { model.activeCards.reduce(0) { $0 + $1.toPay } }
    private var cardsFuture: Int { model.activeCards.reduce(0) { $0 + $1.upcoming } }
    private var loanDebt: Int { model.budget.loanList.reduce(0) { $0 + Engine.loanStatus(model.budget, $1).balance } }

    private var band: some View {
        let w = model.wealth
        return Band {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) { Text("Saldo depois das faturas").font(.subheadline); Money(value: w.net) }.accessibilityElement(children: .combine)
                HStack(spacing: 16) { stat("Em contas", w.cash); stat("Faturas atuais", w.bills) }
            }
        }
    }
    private func stat(_ title: String, _ v: Int, hidden: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.subheadline)
            if hidden {
                Text(hiddenText).font(.headline).accessibilityLabel(hiddenSpoken)
            } else {
                Text(reais(v)).font(.headline).monospacedDigit()
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
    private func header(_ title: String, _ total: Int? = nil, hidden: Bool = false) -> some View {
        GroupTitle(title: title, total: total.map(reais), hidden: hidden).padding(.horizontal, side).padding(.top, 24).padding(.bottom, 10)
    }
    private func textHeader(_ title: String, _ total: String? = nil, hidden: Bool = false) -> some View {
        GroupTitle(title: title, total: total, hidden: hidden).padding(.horizontal, side).padding(.top, 24).padding(.bottom, 10)
    }
    private func note(_ text: String, spoken: String? = nil) -> some View {
        Text(text).font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner).padding(.top, 8)
            .accessibilityLabel(spoken ?? text)
    }
    private func action(_ title: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 14) { Image(systemName: symbol).font(.title3).frame(width: 34).accessibilityHidden(true); Text(title).fontWeight(.medium) }.foregroundStyle(Color.brand).cardRow()
        }
        .buttonStyle(.plain)
    }

    /// As contas são linhas de uma lista só; o formato de cartão fica para o cartão de crédito.
    @ViewBuilder private var cash: some View {
        header("Contas", model.cashAccounts.count > 1 ? money : nil)
        Fields {
            ForEach(model.cashAccounts) { a in
                let v = Engine.accountBalance(model.budget, a.id), wait = v - Engine.clearedBalance(model.budget, a.id)
                let over = v < 0 && a.name != BankPicker.wallet
                let checked = a.checked.map { "Conferida em \(dayShort($0))" } ?? "Ainda não conferida"
                NavigationLink(value: a.id) {
                    AccountRow(name: a.label, value: v, note: over ? "No cheque especial" : wait != 0 ? "\(num(wait)) a conferir" : checked, alert: over)
                        .cardRow(minHeight: 68)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if over { Button("Lançar juros", systemImage: "percent") { sheet = .interest(a.id) } }
                    Button("Conferir com o banco", systemImage: "checkmark.circle") { sheet = .reconcile(a.id) }
                    Button("Editar conta", systemImage: "pencil") { sheet = .account(a.id) }
                }
            }
            action("Conta ou cartão", "plus") { sheet = .newAccount(.cash) }
        }
    }

    @ViewBuilder private var cards: some View {
        if !model.activeCards.isEmpty {
            header("Cartões", model.activeCards.count > 1 ? -cardsCurrent : nil)
            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(model.activeCards) { c in
                        let dueText = c.isOverdue ? "venceu em \(dayMonth(c.displayDue))" : "vence \(dayShort(c.displayDue))"
                        let dueSpoken = c.isOverdue ? "venceu em \(dayShort(c.displayDue))" : "vence \(dayShort(c.displayDue))"
                        NavigationLink(value: c.id) {
                            PlasticCard(name: c.card.name, close: c.card.close, due: c.card.due, caption: "Fatura atual", value: c.toPay, dueText: dueText, dueSpoken: dueSpoken, future: c.upcoming, hideFuture: model.hideDebts)
                        }
                            .buttonStyle(.plain).containerRelativeFrame(.horizontal) { w, _ in min(320, w * 0.8) }
                            .contextMenu { Button("Editar cartão", systemImage: "pencil") { sheet = .account(c.id) } }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden).contentMargins(.horizontal, side, for: .scrollContent)
            if model.activeCards.count > 1 {
                if model.hideDebts {
                    note("O total acima soma só as faturas atuais. Parcelas futuras: \(hiddenText).",
                         spoken: "O total acima soma só as faturas atuais. Parcelas futuras: \(hiddenSpoken).")
                } else {
                    note(cardsFuture > 0
                        ? "O total acima soma só as faturas atuais. Parcelas futuras: \(reais(cardsFuture))."
                        : "O total acima soma só as faturas atuais.")
                }
            }
        }
    }

    @ViewBuilder private var loans: some View {
        let list = model.budget.loanList
        header("Empréstimos", list.count > 1 ? -loanDebt : nil, hidden: list.count > 1 && model.hideDebts)
        Fields {
            ForEach(list) { l in
                let s = Engine.loanStatus(model.budget, l)
                let paidThisMonth = Engine.loanPaidThisMonth(model.budget, l, month: model.now)
                let unit = s.left == 1 ? "parcela" : "parcelas"
                let detail = model.hideDebts ? "\(s.left) \(unit) de \(hiddenText)" : "\(s.left) \(unit) de \(num(l.parcel))"
                let detailSpoken = model.hideDebts ? "\(s.left) \(unit) de \(hiddenSpoken)" : nil
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Button { sheet = .loan(l.id) } label: {
                            Row(title: l.name, detail: detail, value: model.hideDebts ? hiddenText : num(-s.balance),
                                detailSpoken: detailSpoken, valueSpoken: model.hideDebts ? hiddenSpoken : nil) { Seal(symbol: model.symbol(l.cat), color: model.color(l.cat)) }
                        }
                        .buttonStyle(.plain)
                        if s.left > 0 {
                            if paidThisMonth {
                                Text("Pago neste mês")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.good)
                                    .fixedSize()
                            } else if !model.cashAccounts.isEmpty {
                                Button("Paguei") { sheet = .payLoan(l.id) }
                                    .buttonStyle(.bordered)
                                    .accessibilityLabel("Paguei parcela de \(l.name)")
                            }
                        }
                    }
                    if !model.hideDebts {
                        ProgressView(value: Double(max(0, l.left - s.left)), total: Double(max(1, l.left))).tint(model.color(l.cat)).accessibilityLabel("Parcelas pagas")
                    }
                }
                .cardRow(minHeight: 68)
            }
            action("Adicionar empréstimo", "plus.circle.fill") { sheet = .loan(nil) }
        }
        if !list.isEmpty { note("Só informação; não entra no saldo acima. O saldo é uma estimativa.") }
    }

    @ViewBuilder private var refinancings: some View {
        let list = model.refinancings
        if !list.isEmpty {
            let monthly = list.reduce(0) { $0 + $1.parcel }
            textHeader("Faturas parceladas", "\(reais(monthly)) por mês", hidden: model.hideDebts)
            Fields {
                ForEach(list) { p in
                    let word = p.left == 1 ? "Falta 1 parcela de" : "Faltam \(p.left) parcelas de"
                    let detail = model.hideDebts ? "\(word) \(hiddenText)" : "\(word) \(num(p.parcel))"
                    let spokenDetail = model.hideDebts ? "\(word) \(hiddenSpoken)" : detail
                    NavigationLink(value: p.cardId) {
                        VStack(spacing: 8) {
                            HStack(spacing: 12) {
                                Seal(symbol: "square.split.2x1.fill", color: CardColor.of(p.cardName).0)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text(p.cardName).fontWeight(.medium).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                        if model.hideDebts {
                                            Text(hiddenText).fontWeight(.semibold).accessibilityLabel(hiddenSpoken)
                                        } else {
                                            Text(num(-p.balance)).fontWeight(.semibold).monospacedDigit().fixedSize()
                                        }
                                    }
                                    Text(detail).font(.subheadline).foregroundStyle(Color.soft).monospacedDigit()
                                        .accessibilityLabel(spokenDetail)
                                    Text(p.started.isEmpty ? "Até \(monthNum(p.ends))" : "Desde \(monthNum(p.started)) · até \(monthNum(p.ends))").font(.caption).foregroundStyle(Color.soft)
                                }
                            }
                            .contentShape(.rect)
                            .accessibilityElement(children: .combine)
                            if !model.hideDebts {
                                ProgressView(value: Double(max(0, p.done)), total: Double(max(1, p.total)))
                                    .tint(CardColor.of(p.cardName).0).accessibilityLabel("Parcelas pagas")
                            }
                        }
                        .cardRow(minHeight: 68)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { Button("Editar lançamento", systemImage: "pencil") { sheet = .tx(p.id) } }
                }
            }
            note("Só informação; já incluído nas faturas dos cartões e fora do saldo acima.")
        }
    }

    @ViewBuilder private var settings: some View {
        header("Mais")
        Fields {
            action("Importar", "square.and.arrow.down") { sheet = .importFile }
            action("Configurações", "gearshape") { model.showingSettings = true }
        }
    }

    @ViewBuilder private var closed: some View {
        let old = model.budget.accountList.filter(\.archived)
        if !old.isEmpty {
            header("Encerradas")
            Fields { ForEach(old) { a in Button { sheet = .account(a.id) } label: { Row(title: a.label) { AccountIcon(account: a) }.cardRow() }.buttonStyle(.plain) } }
        }
    }
}

/// Tela de uma conta: o saldo, o que dá para fazer e os últimos movimentos.
struct AccountView: View {
    @Environment(AppModel.self) private var model
    var id: String
    @State private var sheet: Sheet?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let a = model.budget.accounts[id] { content(a) } else { Text("Conta removida").padding(20) }
            }
            .padding(.bottom, 24)
        }
        .background(Color.page)
        .navigationTitle("Conta")
        .navigationBarTitleDisplayMode(.inline)
        .bandBar()
        .toolbar {
            if model.budget.accounts[id] != nil {
                ToolbarItem(placement: .pinned) { Button("Editar conta", systemImage: "pencil") { sheet = .account(id) } }
            }
        }
        .sheets($sheet)
        .opened(id)
    }

    @ViewBuilder private func content(_ a: Account) -> some View {
        let v = Engine.accountBalance(model.budget, id), wait = v - Engine.clearedBalance(model.budget, id)
        let list = model.budget.txList.filter { $0.acc == id || $0.to == id }
        AccountPanel(name: a.label, note: wait != 0 ? "\(num(wait)) ainda não conferidos" : a.checked.map { "Conferida em \(dayShort($0))" } ?? "Ainda não conferida com o banco") { Money(value: v) }
            .accessibilityElement(children: .combine).padding(.horizontal, side).padding(.top, 16)
        if v < 0 && a.name != BankPicker.wallet {
            let est = Engine.overdraftEstimate(-v)
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Label("No cheque especial: \(reais(-v))", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.miss)
                    Text("Em 30 dias, a estimativa de encargos é de até \(reais(est.total)) (teto de 8% a.m. + IOF). Alguns bancos oferecem dias sem juros; lance o valor real quando aparecer no extrato.")
                        .font(.footnote).foregroundStyle(Color.soft)
                    Button("Lançar juros", systemImage: "percent") { sheet = .interest(id) }
                        .font(.footnote.weight(.semibold)).buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .padding(.top, 16)
        }
        HStack(spacing: 12) {
            quick("Conferir", "checkmark.circle") { sheet = .reconcile(id) }
            if a.name != BankPicker.wallet { quick("Importar", "square.and.arrow.down") { sheet = .importInto(id) } }
            if model.cashAccounts.count > 1 { quick("Transferir", "arrow.left.arrow.right") { sheet = .transfer(id) } }
        }
        .padding(.horizontal, side).padding(.top, 16)
        GroupTitle(title: "Movimentos").padding(.horizontal, side).padding(.top, 24).padding(.bottom, 10)
        Fields {
            ForEach(list.suffix(10).reversed()) { t in
                Button { sheet = .tx(t.id) } label: { TxRow(tx: t, detail: detail(t), value: Engine.effect(t, on: id)).cardRow() }.buttonStyle(.plain)
            }
            if list.isEmpty { Text("Nenhum lançamento").foregroundStyle(Color.soft).cardRow() }
            else { Button { model.logFilter = .account(id); model.section = .log } label: { Text("Ver tudo").fontWeight(.medium).foregroundStyle(Color.brand).cardRow() }.buttonStyle(.plain) }
        }
    }

    private func detail(_ t: Tx) -> String {
        var p = [dayShort(t.date)]
        if t.kind == .transfer { p.append(t.to == id ? "de \(model.accountTag(t.acc))" : "para \(model.accountTag(t.to))") }
        if t.isPurchase { p.append(t.isSplit ? "\(t.split!.count) \(model.mode.itemPlural)" : model.potName(t.cat)) }
        return p.joined(separator: ", ")
    }
    private func quick(_ title: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 8) { Image(systemName: symbol).font(.title3).accessibilityHidden(true); Text(title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7) }
                .foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: 80).background(Color.card, in: .rect(cornerRadius: 20)).contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }
}

private struct Opened: ViewModifier {
    @Environment(AppModel.self) private var model
    var id: String
    func body(content: Content) -> some View {
        content.onAppear { model.openAccount = id }.onDisappear { if model.openAccount == id { model.openAccount = nil } }
    }
}
extension View {
    /// Enquanto esta conta ou cartão está na tela, Registrar já começa nele.
    func opened(_ id: String) -> some View { modifier(Opened(id: id)) }
}

struct AccountForm: View {
    @Environment(AppModel.self) private var model
    var id: String?
    var type: AccountType
    var body: some View {
        if let id {
            if let old = model.budget.accounts[id] {
                AccountFields(old: old, type: type)
            } else {
                FormSheet(title: "Conta", confirm: nil, action: {}) {
                    Text("Conta não encontrada.").foregroundStyle(Color.soft)
                }
            }
        } else {
            AccountFields(old: nil, type: type)
        }
    }
}

private struct AccountFields: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let old: Account?
    @State private var type: AccountType
    /// Conta nova: primeiro o banco, depois o resto.
    @State private var picked: Bool
    /// O nome fica à vista quando não é um banco da lista ou quando já existe.
    @State private var naming = false
    @State private var bank = ""
    @FocusState private var typing: Bool
    @State private var name: String
    @State private var close: Int?
    @State private var due: Int?
    @State private var minPct: Double?
    @State private var rate: Double?
    @State private var balance = 0
    @State private var from = Dates.from(.now)
    @State private var negative = false
    @State private var closed = 0
    @State private var open = 0
    @State private var archiveError: String?

    init(old: Account?, type: AccountType) {
        self.old = old
        self.type = old?.type ?? type
        self.picked = old != nil
        self.name = old?.label ?? ""
        self.close = old?.isCard == true ? old?.close : nil
        self.due = old?.isCard == true ? old?.due : nil
        self.minPct = old?.minPct
        self.rate = old?.rate
    }

    private var isCard: Bool { type == .card }
    /// O nome gravado diz quando é conta, para a importação não confundir com o cartão.
    private var full: String {
        let n = name.trimmingCharacters(in: .whitespaces)
        if let old, n == old.label { return old.name }
        return n.isEmpty ? "" : BankPicker.title(n, card: isCard)
    }
    private func used(_ full: String, _ t: AccountType? = nil) -> Bool {
        let t = t ?? type
        return model.budget.accounts.values.contains { $0.id != old?.id && (BankPicker.same($0.name, full) || ($0.type == t && BankPicker.same($0.label, t == .card ? full : BankPicker.short(full)))) }
    }

    private var goBack: (() -> Void)? {
        if old != nil || !picked { return nil }
        return { hideKeyboard(); withAnimation { picked = false; name = "" } }
    }
    private func choose(_ b: String) {
        bank = b; name = b
        if b == BankPicker.wallet { type = .cash } else if b == "XP" { type = .card }
        else if !b.isEmpty && used(full) {                  // já tem a conta: deve ser o cartão, e vice-versa
            let other: AccountType = isCard ? .cash : .card
            if !used(BankPicker.title(b, card: other == .card), other) { type = other }
        }
        naming = b.isEmpty || used(full)
        withAnimation { picked = true }
        if b.isEmpty { typing = true }
    }

    var body: some View {
        FormSheet(title: old?.label ?? "Adicionar", confirm: !picked ? nil : old != nil ? "Salvar" : isCard ? "Adicionar cartão" : "Adicionar conta", dirty: name != (old?.label ?? "") || (old?.isCard == true && (close != old?.close || due != old?.due)) || minPct != old?.minPct || rate != old?.rate || balance + closed + open != 0, back: goBack, action: save) {
            if !picked { Section { BankGrid(pick: choose).heroRow() } header: { Text("Qual banco?") } } else { fields }
        }
        .onChange(of: type) { if old == nil && !name.isEmpty && used(full) { naming = true } }
    }

    @ViewBuilder private var fields: some View {
        if old == nil && bank != BankPicker.wallet {
            Section {
                Picker("Tipo", selection: $type) { Text("Conta").tag(AccountType.cash); Text("Cartão").tag(AccountType.card) }.pickerStyle(.segmented).controlSize(.large).heroRow()
            }
        }
        Section {
            if isCard {
                if let c = old.flatMap({ model.card($0.id) }) {
                    let dueText = c.isOverdue ? "venceu em \(dayMonth(c.displayDue))" : "vence \(dayShort(c.displayDue))"
                    let dueSpoken = c.isOverdue ? "venceu em \(dayShort(c.displayDue))" : "vence \(dayShort(c.displayDue))"
                    PlasticCard(name: name, close: close, due: due, caption: "Fatura atual", value: c.toPay, dueText: dueText, dueSpoken: dueSpoken, future: c.upcoming, hideFuture: model.hideDebts).heroRow()
                } else {
                    PlasticCard(name: name, close: close, due: due, caption: "Fatura aberta", value: open > 0 ? open : nil).heroRow()
                }
            } else if let old {
                AccountPanel(name: name, caption: "Saldo atual") { Money(value: Engine.accountBalance(model.budget, old.id)) }
            } else {
                AccountAmount(name: name, caption: from == model.today ? "Quanto tem agora" : "Quanto tinha no começo de \(dayShort(from))", value: $balance)
            }
        }
        if old != nil || isCard || naming {
            Section {
                if old != nil || naming { TextRow(title: "Nome", symbol: "character.cursor.ibeam", text: $name, prompt: "Nubank").focused($typing) }
                if isCard {
                    DayField(title: "Dia do fechamento", symbol: "calendar.badge.clock", value: $close)
                    DayField(title: "Dia do vencimento", symbol: "calendar.badge.exclamationmark", value: $due)
                }
            } footer: { if old == nil && !name.isEmpty && used(full) { Hint("Você já tem \(name). Dê outro nome para esta, como \(name) PJ.", alert: true) } else if isCard && old != nil { Text("Mudar o fechamento vale da fatura aberta em diante. As que já fecharam não mudam.") } }
        }
        if isCard {
            Section {
                PercentField(title: "Pagamento mínimo, em %", symbol: "percent", value: $minPct)
                PercentField(title: "Juros do rotativo ao mês, em %", symbol: "chart.line.uptrend.xyaxis", value: $rate)
            } header: { Text("Do seu contrato") } footer: { Text("Estão na fatura. Em branco, o app usa 15% nos dois.") }
        }
        if old == nil {
            Section {
                if isCard {
                    AmountField(title: "Fatura fechada a pagar", symbol: "doc.text.fill", value: $closed)
                    AmountField(title: "Fatura aberta até agora", symbol: "doc.text", value: $open)
                } else {
                    DateRow(title: "Começar em", symbol: "calendar", date: $from)
                    if name != BankPicker.wallet { Toggle("Está no cheque especial", isOn: $negative) }
                }
            } footer: {
                Text(isCard ? "Se for importar as faturas para ver cada compra, deixe os dois em branco."
                    : "Para ver o mês inteiro, use o dia 1 com o saldo daquele dia.")
            }
        }
        if let old {
            Section { Button(old.archived ? "Reabrir" : "Encerrar", role: old.archived ? nil : .destructive) { archive(old) } } footer: { if let archiveError { Hint(archiveError, alert: true) } }
        }
    }

    private func save() throws {
        if let old, model.budget.accounts[old.id] == nil { throw Invalid("Conta não encontrada.") }
        let name = full, today = model.today
        if name.isEmpty { throw Invalid("Dê um nome.") }
        if name != old?.name && used(name) { throw Invalid("Você já tem \(self.name). Dê outro nome.") }
        var a = old ?? Account(id: Budget.newId(), name: name, type: type, ord: (model.budget.accountList.last?.ord ?? -1) + 1)
        a.name = name
        if isCard {
            guard let close, let due, (1...31).contains(close), (1...31).contains(due) else { throw Invalid("Informe os dias de fechamento e vencimento, de 1 a 31.") }
            if close == due { throw Invalid("Fechamento e vencimento não podem ser no mesmo dia.") }
            a.close = close; a.due = due
            if let minPct, !(1...100).contains(minPct) { throw Invalid("O pagamento mínimo vai de 1 a 100%.") }
            if let rate, !(0...30).contains(rate) { throw Invalid("Confira os juros: use a taxa ao mês.") }
            a.minPct = minPct; a.rate = rate
        }
        if old == nil && !isCard && from > today { throw Invalid("Comece hoje ou em um dia que já passou.") }
        model.change("Conta salva") { b in
            b.saveAccount(a, today: today)
            if old != nil { return }
            if isCard {
                let inv = Engine.invoiceOf(a, today)
                if closed > 0 { b.put(Tx(kind: .start, acc: a.id, v: closed, date: today, desc: "Fatura fechada que já existia", inv: Dates.add(inv, -1))) }
                if open > 0 { b.put(Tx(kind: .start, acc: a.id, v: open, date: today, desc: "Fatura aberta que já existia", inv: inv)) }
            } else { b.put(Tx(kind: .start, acc: a.id, v: negative && a.name != BankPicker.wallet ? -balance : balance, date: from, desc: "Saldo inicial")) }   // mesmo zerado: a data vale para a importação
        }
    }

    private func archive(_ a: Account) {
        guard model.budget.accounts[a.id] != nil else { archiveError = "Conta não encontrada."; return }
        if !a.archived {
            if a.isCard {
                let openInvoices = model.card(a.id)?.list.contains { $0.open > 0 } ?? false
                if model.envelopesMode {
                    let hasDebt = openInvoices || (model.card(a.id)?.toPay ?? 0) > 0 || (model.card(a.id)?.upcoming ?? 0) > 0
                    if hasDebt { archiveError = "Este cartão ainda tem fatura ou parcelas em aberto."; return }
                } else {
                    let set = model.calc.envelope(model.now, cardKey(a.id)).avail
                    if openInvoices || set != 0 { archiveError = "Este cartão ainda tem fatura em aberto ou dinheiro separado."; return }
                }
            } else if Engine.accountBalance(model.budget, a.id) != 0 {
                archiveError = "Zere o saldo antes de encerrar."
                return
            }
        }
        model.change(a.archived ? "Reaberta" : "Encerrada") { $0.accounts[a.id]?.archived.toggle() }
        dismiss()
    }
}

struct LoanForm: View {
    @Environment(AppModel.self) private var model
    var id: String?
    @State private var loaded: (loan: Loan, left: Int)?

    var body: some View {
        if let id {
            if let entry = loaded ?? model.budget.loans[id].map({ (loan: $0, left: Engine.loanStatus(model.budget, $0).left) }) {
                LoanFields(old: entry.loan, left: entry.left)
                    .onAppear { if loaded == nil { loaded = entry } }
            } else {
                FormSheet(title: "Empréstimo", confirm: nil, action: {}) {
                    Text("Empréstimo não encontrado.").foregroundStyle(Color.soft)
                }
            }
        } else {
            LoanFields(old: nil, left: nil)
        }
    }
}

private struct PayingLoan: Identifiable { let id: String }

private struct LoanFields: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let old: Loan?
    @State private var name: String
    @State private var parcel: Int
    @State private var left: Int?
    @State private var day: Int?
    @State private var rate: Double?
    @State private var paying: PayingLoan?
    @State private var auto: Bool
    @State private var acc: String
    private let start: Int?

    init(old: Loan?, left: Int?) {
        self.old = old
        self.start = left
        self.name = old?.name ?? ""
        self.parcel = old?.parcel ?? 0
        self.left = left
        self.day = old?.day
        self.rate = old?.rate
        self.auto = old?.acc != nil
        self.acc = old?.acc ?? ""
    }

    var body: some View {
        let paidThisMonth = old.map { Engine.loanPaidThisMonth(model.budget, $0, month: model.now) } ?? false
        let isNew = old == nil
        let useEnvelopes = model.envelopesMode
        let currentMonth = model.now
        FormSheet(title: old?.name ?? "Novo empréstimo", dirty: dirty) {
            if let old, model.budget.loans[old.id] == nil { throw Invalid("Empréstimo não encontrado.") }
            try model.change("Empréstimo salvo") {
                let key = try $0.saveLoan(id: old?.id, name: name.trimmingCharacters(in: .whitespaces), parcel: parcel, left: left ?? 0, rate: rate ?? 0, day: min(31, max(1, day ?? 1)), today: model.today)
                try $0.setLoanDebit(key, acc: auto ? acc : nil, today: model.today)
                if isNew && useEnvelopes, let cat = $0.loans[key]?.cat, parcel > 0 {
                    $0.updateEnvelope(currentMonth, cat, parcel)
                }
            }
        } content: {
            let n = min(1200, max(0, left ?? 0)), total = max(old?.left ?? n, n, 1)
            let owed = Engine.loanStatus(Budget(), Loan(cat: "", parcel: parcel, left: n, rate: rate ?? 0, since: "")).balance
            let hide = old != nil && model.hideDebts
            let unit = n == 1 ? "parcela" : "parcelas"
            let noteText = n > 0 && parcel > 0 ? (hide ? "\(n) \(unit) de \(hiddenText)" : "\(n) \(unit) de \(num(parcel))") : "Preencha a parcela e quantas faltam"
            let noteSpoken = n > 0 && parcel > 0 && hide ? "\(n) \(unit) de \(hiddenSpoken)" : nil
            Section {
                TotalPanel(title: name.isEmpty ? "Falta pagar" : "Falta pagar de \(name)", value: owed, note: noteText, noteSpoken: noteSpoken, hidden: hide,
                           level: waterLevel(total - n, of: total))
            }
            if let old, (start ?? 0) > 0, !paidThisMonth, !model.cashAccounts.isEmpty {
                Section {
                    Button("Paguei a parcela deste mês", systemImage: "checkmark.circle.fill") { paying = PayingLoan(id: old.id) }
                        .foregroundStyle(Color.brand)
                }
            }
            Section {
                TextRow(title: "Nome", symbol: "character.cursor.ibeam", text: $name, prompt: "Faculdade")
                AmountField(title: "Valor da parcela", symbol: "banknote", value: $parcel)
                IntField(title: "Parcelas que faltam", symbol: "square.stack", value: $left)
                DayField(title: "Dia do vencimento", symbol: "calendar", value: $day)
                PercentField(title: "Juros ao mês, em %", symbol: "percent", value: $rate)
            } footer: {
                let intro = old != nil
                    ? "O app conta as parcelas pelo total gasto neste \(model.potWord) em cada mês. "
                    : model.envelopesMode
                    ? "Vou criar um envelope com o valor da parcela. "
                    : "Vou criar um pote com a parcela como meta mensal. "
                Text(intro + "O saldo é estimado pela tabela Price; o valor do contrato pode variar.")
            }
            if !model.cashAccounts.isEmpty {
                Section {
                    Toggle("Débito automático", isOn: Binding { auto } set: { on in
                        withAnimation { auto = on }
                        if on && !model.cashAccounts.contains(where: { $0.id == acc }) { acc = model.cashAccounts.first?.id ?? "" }
                    })
                    if auto { AccountPicker(title: "Sai de", symbol: "building.columns", accounts: model.cashAccounts, selection: $acc) }
                } footer: { Text(autoNote) }
            }
            if let old { Button("Remover", role: .destructive) { model.change("Removido; o \(model.potWord) continua") { $0.removeLoan(old.id) }; dismiss() } }
        }
        .sheet(item: $paying) { PayLoanSheet(id: $0.id) }
    }
    private var dirty: Bool {
        let debit: String? = auto ? acc : nil
        if name != (old?.name ?? "") || parcel != (old?.parcel ?? 0) || debit != old?.acc { return true }
        return left != start || day != old?.day || rate != old?.rate
    }
    private var autoNote: String {
        if !auto { return "Ligue se o banco debita a parcela sozinho." }
        if let old, Engine.hasSchedule(model.budget, old.cat) { return "Já há um gasto agendado neste \(model.potWord), e ele vale no lugar do débito automático. Apague o agendado para usar este." }
        return "O app lança a parcela no vencimento ou no dia útil seguinte, a partir da próxima. Se o banco não debitar, apague o lançamento."
    }
}

/// Registra o pagamento de uma parcela de empréstimo no pote certo e desconta uma parcela sem contar em dobro.
struct PayLoanSheet: View {
    @Environment(AppModel.self) private var model
    var id: String
    @State private var acc = ""
    @State private var amount = 0
    @State private var date = ""
    @State private var loaded = false

    var body: some View {
        let loan = model.budget.loans[id]
        let status = loan.map { Engine.loanStatus(model.budget, $0) }
        let chosenDate = date.isEmpty ? model.today : date
        FormSheet(title: loan.map { "Pagar \($0.name)" } ?? "Pagar parcela", confirm: "Confirmar pagamento", enabled: loan != nil && !acc.isEmpty && amount > 0) {
            guard let loan else { throw Invalid("Empréstimo não encontrado.") }
            try model.change("Parcela paga: \(loan.name)") {
                try $0.payLoan(id, acc: acc, value: amount, date: chosenDate, today: model.today)
            }
        } content: {
            if let loan, let s = status {
                Section {
                    TotalPanel(
                        title: loan.name,
                        value: amount,
                        note: "\(model.potWord.capitalizedFirst): \(model.potName(loan.cat)) · vão faltar \(max(0, s.left - 1)) \(max(0, s.left - 1) == 1 ? "parcela" : "parcelas")"
                    )
                }
                Section {
                    AccountPicker(title: "Saiu de", symbol: "building.columns", accounts: model.cashAccounts, selection: $acc)
                    AmountField(title: "Valor pago", symbol: "banknote", value: $amount)
                    DateRow(title: "Data", symbol: "calendar", date: Binding { chosenDate } set: { date = $0 })
                } footer: {
                    Text("O app lança o gasto no \(model.potWord) do empréstimo e desconta uma parcela sozinho, sem contar em dobro.")
                }
            } else {
                Text("Empréstimo não encontrado.").foregroundStyle(Color.soft)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            acc = model.cashAccounts.first?.id ?? ""
            amount = loan?.parcel ?? 0
            date = model.today
        }
    }
}

struct PercentField: View {
    var title: String
    var symbol: String?
    @Binding var value: Double?
    var body: some View {
        FieldLine(title: title, symbol: symbol) {
            TextField("0", value: $value, format: .number.precision(.fractionLength(0...4))).keyboardType(.decimalPad).accessibilityLabel(title)
        }
    }
}

struct TaxSheet: View {
    @Environment(AppModel.self) private var model
    @State private var pct: Double?
    var body: some View {
        FormSheet(title: "Imposto da PJ", dirty: pct != nil && pct != model.budget.settings.taxPct) {
            guard let pct, (0...60).contains(pct) else { throw Invalid("Use um valor de 0 a 60.") }
            model.change("Porcentagem salva") { $0.settings.taxPct = pct }
        } content: {
            let p = min(60, max(0, pct ?? 0))
            Section { TotalPanel(title: "De cada R$ 1.000 recebidos, separo", value: Int((p * 1_000).rounded()), color: Color(hex: 0x0A4D37), water: Color(hex: 0x12764F), level: 0.08 + p / 100) }
            Section { PercentField(title: "Imposto, em %", symbol: "percent", value: $pct) } footer: {
                Text("Inclua imposto e contador. Confirme a porcentagem com seu contador: depende do regime da empresa. Só vale para os próximos recebimentos.")
            }
        }
        .onAppear { pct = model.budget.settings.taxPct }
    }
}
