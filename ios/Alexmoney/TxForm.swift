import AlexmoneyCore
import SwiftUI

/// Novo gasto: a frase preenche valor, pote e conta, e cada um pode ser trocado à mão.
struct SaySheet: View {
    @Environment(AppModel.self) private var model
    var open: (Sheet) -> Void
    @State private var text = ""
    @State private var t = Tx()
    // O que a pessoa escolheu no toque não é trocado pela frase.
    @State private var pickedPot = false
    @State private var pickedAccount = false
    @FocusState private var focused: Bool

    var body: some View {
        let expense = t.kind == .expense
        FormSheet(title: expense ? "Novo gasto" : "Nova renda", confirm: "Lançar", enabled: t.v > 0, dirty: t.v > 0 || !text.isEmpty) {
            try model.budget.validate(t, today: model.today)
            model.change("\(expense ? model.potName(t.cat) : "Renda"): \(reais(t.v))") { $0.put(t) }
        } content: {
            Section {
                TextField("mercado 45,90 no itaú", text: $text, axis: .vertical).focused($focused).accessibilityLabel("O que aconteceu?")
            } header: { Text("O que aconteceu?") } footer: { Text(understood) }
            Section { AmountField(title: "Valor", value: $t.v, large: true) }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            if expense {
                Section { Chips(items: model.pots.map { ($0.id, $0.name) }, selection: t.cat) { t.cat = t.cat == $0 ? nil : $0; pickedPot = true } } header: { Text("Pote") } footer: {
                    if t.v > 0 && t.cat == nil { Hint("Sem pote por enquanto. Você pode escolher depois.", alert: true) }
                }
            }
            Section {
                Chips(items: (expense ? model.activeAccounts : model.cashAccounts).map { ($0.id, $0.name) }, selection: t.acc) {
                    t.acc = $0; pickedAccount = true
                    if !model.budget.isCard($0) { t.n = 1 }
                }
            } header: { Text(expense ? "Conta ou cartão" : "Entrou em") }
            Section { Button("Mais opções", systemImage: "slider.horizontal.3") { open(.newTx(Sheet.Draft(tx: t))) } } footer: { Text("Data, parcelas, renda, transferência, estorno e repetição.") }
        }
        .onAppear {
            if t.acc.isEmpty { t = Tx(acc: model.activeCards.first?.id ?? model.activeAccounts.first?.id ?? "", date: model.today) }
            focused = true
        }
        .onChange(of: text) { understand() }
    }

    private func understand() {
        var x = Importer.parseText(model.budget, text, today: model.today)
        if x.v == 0 { x.v = t.v }
        if x.kind == .expense {
            if pickedPot { x.cat = t.cat } else if let c = x.cat, model.budget.cats[c]?.hidden != false { x.cat = nil }
        }
        if pickedAccount, x.kind == .expense || !model.budget.isCard(t.acc) {
            x.acc = t.acc
            if !model.budget.isCard(x.acc) { x.n = 1 }
        }
        t = x
    }

    /// O que a frase trouxe além de valor, pote e conta.
    private var understood: String {
        if text.isEmpty { return "Escreva como falaria: \u{201C}tênis 600 em 6x nubank\u{201D}." }
        var p: [String] = []
        if !t.desc.isEmpty { p.append(t.desc) }
        if t.n > 1 && t.v > 0 { p.append("\(t.n)x de \(reais(Engine.parcels(t.v, t.n)[1]))") }
        p.append(t.date == model.today ? "hoje" : dayShort(t.date))
        return p.joined(separator: ", ")
    }
}

/// Opções em uma linha que rola; a escolhida fica à vista.
private struct Chips: View {
    var items: [(id: String, name: String)]
    var selection: String?
    var pick: (String) -> Void
    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(items, id: \.id) { item in
                        let on = item.id == selection
                        Button { pick(item.id) } label: {
                            Text(item.name).font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(minHeight: 44)
                                .foregroundStyle(on ? Color.onAct : Color.primary).background(on ? Color.act : Color.act.opacity(0.1), in: .capsule).contentShape(.capsule)
                        }
                        .buttonStyle(.plain).id(item.id).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden).contentMargins(.horizontal, 16, for: .scrollContent)
            .onChange(of: selection) { _, id in if let id { withAnimation { scroll.scrollTo(id, anchor: .center) } } }
        }
        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        .sensoryFeedback(.selection, trigger: selection)
    }
}

struct TxForm: View {
    enum Mode { case new(Tx?), edit(String), recurring(String), pay(String), interest(String) }
    @Environment(AppModel.self) private var model
    var mode: Mode

    var body: some View {
        let acc = model.activeCards.first?.id ?? model.activeAccounts.first?.id ?? "", blank = Tx(acc: acc, date: model.today), b = model.budget
        switch mode {
        case .new(let draft): TxEditor(initial: draft ?? blank)
        case .edit(let id): if let t = b.tx[id] { TxEditor(initial: t, isNew: false) }
        case .recurring(let id): if let r = b.recs[id] { TxEditor(initial: r.next(), isNew: false, rec: r) }
        case .pay(let card): TxEditor(initial: Tx(kind: .transfer, acc: model.cashAccounts.first?.id ?? "", to: card, v: model.card(card)?.toPay ?? 0, date: model.today, desc: "Pagamento da fatura"))
        case .interest(let card): TxEditor(initial: Tx(acc: card, cat: b.cats["jur"] == nil ? nil : "jur", date: model.today, desc: "Juros"))
        }
    }
}

extension Recurring {
    /// O modelo com a data da próxima vez, para mostrar no formulário.
    fileprivate func next() -> Tx { var t = tx; t.date = next; return t }
}

private struct TxEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let initial: Tx
    let isNew: Bool
    let rec: Recurring?
    @State private var t: Tx
    @State private var freq: Frequency?
    @State private var pj: Bool
    @State private var count: Int?
    @State private var first: Int?
    @State private var negative: Bool
    @State private var amount: Int
    @State private var nested: Sheet?
    @FocusState private var naming: Bool

    init(initial: Tx, isNew: Bool = true, rec: Recurring? = nil) {
        self.initial = initial
        self.isNew = isNew
        self.rec = rec
        self.t = initial
        self.freq = rec?.freq
        self.pj = initial.tax > 0
        self.count = initial.n
        self.first = initial.first
        self.negative = initial.v < 0
        self.amount = abs(initial.v)
    }

    private var fixed: Bool { initial.kind == .start || initial.kind == .adjust }
    /// Lançamento novo, ou agendado para entrar uma única vez.
    private var once: Bool { rec == nil || rec?.freq == .once }
    private var card: Account? { model.budget.accounts[t.acc].flatMap { $0.isCard ? $0 : nil } }
    private var accounts: [Account] { model.budget.accountList.filter { !$0.archived || $0.id == initial.acc || $0.id == initial.to } }
    private var cash: [Account] { accounts.filter { !$0.isCard } }

    /// O lançamento como vai ser gravado.
    private var result: Tx {
        var x = t
        x.v = negative && fixed ? -amount : amount
        x.n = card != nil && t.isPurchase ? count ?? 1 : 1
        x.first = card != nil && t.isPurchase ? first ?? 1 : 1
        if !x.isPurchase { x.split = nil; x.cat = nil }
        if card == nil || (t.kind != .expense && t.kind != .refund && !fixed) { x.inv = nil }
        if x.kind != .transfer { x.to = nil }
        x.taxCat = x.kind == .income && pj && x.tax > 0 ? model.budget.settings.taxCat ?? initial.taxCat : nil
        if x.taxCat == nil { x.tax = 0 }
        return x
    }

    var body: some View {
        FormSheet(title: rec != nil ? "Agendado" : isNew ? "Novo lançamento" : "Editar", dirty: result != initial || freq != rec?.freq, action: save) {
            if !fixed && rec == nil {
                Picker("Tipo", selection: Binding { t.kind } set: { setKind($0) }) {
                    Text("Gasto").tag(TxKind.expense); Text("Renda").tag(TxKind.income); Text("Transferir").tag(TxKind.transfer); Text("Estorno").tag(TxKind.refund)
                }
                .pickerStyle(.segmented).labelsHidden().listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            Section {
                AmountField(title: t.kind == .expense && (count ?? 1) > 1 ? "Valor total da compra" : "Valor", value: $amount, large: true)
            } footer: {
                if fixed { Text("\(TxRow.title(t.kind)) de \(model.accountName(t.acc))") }
            }
            if fixed {
                Section { DateRow(title: "Data", date: $t.date); Toggle("Valor negativo", isOn: $negative); TextRow(title: "Observação", text: $t.note) }
            } else {
                main
                if t.isPurchase && t.split != nil { splitting }
                if t.isPurchase && card != nil && once { invoice }
                if t.kind == .income && model.budget.settings.taxCat != nil { tax }
                if t.kind != .refund && t.split == nil && (isNew || rec != nil) {
                    Picker("Repetir", selection: $freq) {
                        if rec == nil { Text("Não repete").tag(Frequency?.none) } else { Text("Uma vez").tag(Frequency?.some(.once)) }
                        Text("Toda semana").tag(Frequency?.some(.week)); Text("Todo mês").tag(Frequency?.some(.month)); Text("Todo ano").tag(Frequency?.some(.year))
                    }
                }
                Section {
                    TextRow(title: "Observação", text: $t.note)
                    if rec == nil { Toggle("Conferido com o banco", isOn: $t.clr) }
                }
            }
            if !isNew && rec == nil && initial.kind == .expense {
                Button("Estornar esta compra") { nested = .newTx(Sheet.Draft(tx: Engine.refund(of: initial, model.budget.accounts, today: model.today))) }
            }
            if !isNew { Button(rec != nil ? (rec?.freq == .once ? "Apagar agendamento" : "Parar de repetir") : "Apagar lançamento", role: .destructive, action: delete) }
        }
        .sheets($nested)
        .onChange(of: amount) { if pj { suggestTax() } }
        .onChange(of: pj) { _, on in if on { suggestTax() } }
        .onChange(of: t.acc) { if !fixed { t.inv = nil } }
        .onChange(of: t.date) { if !fixed { t.inv = nil } }
        .onChange(of: naming) { _, on in
            if !on && t.isPurchase && t.cat == nil && t.split == nil, let c = Importer.guessCat(model.budget, t.desc), model.budget.cats[c]?.hidden == false { t.cat = c }
        }
    }

    private var main: some View {
        Section {
            LabeledContent(t.kind == .income ? "De onde veio" : "Descrição") { TextField("Opcional", text: $t.desc).multilineTextAlignment(.trailing).focused($naming) }
            if t.isPurchase && t.split == nil {
                PotPicker(title: "Pote", selection: $t.cat)
            }
            if t.kind == .transfer {
                AccountPicker(title: "De", accounts: cash, selection: $t.acc)
                AccountPicker(title: "Para", accounts: accounts, selection: Binding { t.to ?? "" } set: { t.to = $0.isEmpty ? nil : $0 })
            } else {
                AccountPicker(title: t.kind == .income ? "Entrou em" : "Conta ou cartão", accounts: t.kind == .income ? cash : accounts, selection: $t.acc)
            }
            DateRow(title: !once ? "Próxima vez" : "Data", date: $t.date)
            if t.kind == .expense && t.split == nil && rec == nil {
                Button("Dividir em vários potes") { withAnimation { t.split = [SplitPart(cat: t.cat, v: amount), SplitPart()] } }
            }
        }
    }

    private var splitting: some View {
        let left = amount - (t.split ?? []).reduce(0) { $0 + $1.v }
        return Section {
            ForEach((t.split ?? []).indices, id: \.self) { i in
                PotPicker(title: "Pote \(i + 1)", selection: part(i).cat)
                AmountField(title: "Valor \(i + 1)", value: part(i).v)
            }
            Button("Mais um pote") { withAnimation { t.split?.append(SplitPart(v: max(0, left))) } }
            Button("Não dividir") { withAnimation { t.cat = t.split?.first?.cat; t.split = nil } }
        } header: { Text("Dividir em potes") } footer: {
            Hint(left == 0 ? "Tudo dividido" : left > 0 ? "Falta dividir \(reais(left))" : "Passou \(reais(-left))", alert: left != 0)
        }
    }
    private func part(_ i: Int) -> Binding<SplitPart> {
        Binding { t.split.flatMap { i < $0.count ? $0[i] : nil } ?? SplitPart() } set: { if let n = t.split?.count, i < n { t.split?[i] = $0 } }
    }

    @ViewBuilder private var invoice: some View {
        if let card {
            let auto = Engine.invoiceOf(card, t.date), options = Set([-1, 0, 1].map { Dates.add(auto, $0) } + [t.inv ?? auto]).sorted(), n = count ?? 1
            Section {
                IntField(title: t.kind == .expense ? "Parcelas" : "Parcelas da compra", value: $count, prompt: "1")
                if n > 1 { IntField(title: t.kind == .expense ? "Começar na parcela" : "Quantas já caíram, com a deste mês", value: $first, prompt: "1") }
                Picker("Fatura", selection: Binding { t.inv ?? auto } set: { t.inv = $0 == auto ? nil : $0 }) {
                    ForEach(options, id: \.self) { Text("Vence \(dayShort(Engine.dueDate(card, $0)))").tag($0) }
                }
            } footer: {
                if t.kind == .refund && n > 1 { Text("Informe o valor total da compra. O que já caiu volta agora para o pote; as parcelas que ainda viriam são anuladas mês a mês.") }
                if t.kind == .expense && (2...48).contains(n) && amount > 0 { Text("\(n) parcelas de \(reais(Engine.parcels(amount, n)[1])). Cada mês do orçamento recebe só a sua.") }
            }
        }
    }

    private var tax: some View {
        Section {
            Toggle("Veio da PJ", isOn: $pj)
            if pj { AmountField(title: "Separar para impostos", value: $t.tax) }
        }
    }

    private func suggestTax() { t.tax = Int((Double(amount) * model.budget.settings.taxPct / 100).rounded()) }

    private func setKind(_ k: TxKind) {
        t.kind = k
        if (k == .income || k == .transfer) && card != nil { t.acc = model.cashAccounts.first?.id ?? "" }
        if k == .transfer && t.to == nil { t.to = model.activeCards.first?.id }
        if k == .refund || k == .income || k == .transfer { t.split = nil }
        if k == .refund { freq = nil }
    }

    private func save() throws {
        let x = result
        let later = x.date > model.today && !fixed          // data futura: só entra quando chegar
        if let f = freq ?? (later ? Frequency.once : nil) {
            try model.change(f == .once && later ? "Agendado para \(dayShort(x.date))" : "Agendado") {
                try $0.schedule(x, f, id: rec?.id, today: model.today)
                if !isNew && rec == nil { $0.tx[initial.id] = nil }      // o lançamento virou agendado
            }
            return
        }
        try model.budget.validate(x, today: model.today)
        model.change(isNew ? "Lançado" : "Alterado") { $0.put(x) }
    }

    private func delete() {
        if let rec { model.change(rec.freq == .once ? "Agendamento apagado" : "Não repete mais") { $0.recs[rec.id] = nil } } else { model.change("Apagado") { $0.tx[initial.id] = nil } }
        dismiss()
    }
}
