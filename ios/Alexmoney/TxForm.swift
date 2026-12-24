import AlexmoneyCore
import SwiftUI

/// Uma frase vira lançamento: a pessoa vê o que foi entendido antes de confirmar.
struct SaySheet: View {
    @Environment(AppModel.self) private var model
    var open: (Sheet) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let t = text.isEmpty ? nil : Importer.parseText(model.budget, text, today: model.today)
        FormSheet(title: "O que aconteceu?", confirm: "Lançar", enabled: (t?.v ?? 0) > 0) {
            guard let t else { return }
            try model.budget.validate(t, today: model.today)
            model.change("Lançado") { $0.put(t) }
        } content: {
            Section {
                TextField("tênis 600 em 6x nubank", text: $text, axis: .vertical).font(.title3).focused($focused).accessibilityLabel("Descreva o lançamento")
            } footer: { if t == nil { Text("Escreva como falaria: o valor, as parcelas, a conta e o dia.") } }
            if let t {
                Section("Entendi assim") {
                    LabeledContent(TxRow.title(t.kind), value: t.desc.isEmpty ? "Sem descrição" : t.desc)
                    LabeledContent("Valor") { if t.v > 0 { Text(reais(t.v)) } else { Hint("Qual valor?", alert: true) } }
                    if t.n > 1 && t.v > 0 { LabeledContent("Parcelas", value: "\(t.n)x de \(reais(Engine.parcels(t.v, t.n)[1]))") }
                    LabeledContent("Conta", value: model.accountName(t.acc))
                    if t.kind == .expense { LabeledContent("Pote") { if t.cat == nil { Hint("Sem pote", alert: true) } else { Text(model.potName(t.cat)) } } }
                    LabeledContent("Dia", value: t.date == model.today ? "Hoje" : dayShort(t.date))
                }
            }
            Section { Button("Preencher campo a campo") { open(.newTx(t.map { Sheet.Draft(tx: $0) })) } }
        }
        .onAppear { focused = true }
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
    private var card: Account? { model.budget.accounts[t.acc].flatMap { $0.isCard ? $0 : nil } }
    private var accounts: [Account] { model.budget.accountList.filter { !$0.archived || $0.id == initial.acc || $0.id == initial.to } }
    private var cash: [Account] { accounts.filter { !$0.isCard } }

    /// O lançamento como vai ser gravado.
    private var result: Tx {
        var x = t
        x.v = negative && fixed ? -amount : amount
        x.n = card != nil && t.kind == .expense ? count ?? 1 : 1
        x.first = card != nil && t.kind == .expense ? first ?? 1 : 1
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
                Section { DateRow(title: "Data", date: $t.date); Toggle("Valor negativo", isOn: $negative) }
            } else {
                main
                if t.isPurchase && t.split != nil { splitting }
                if t.isPurchase && card != nil && rec == nil { invoice }
                if t.kind == .income && model.budget.settings.taxCat != nil { tax }
                if t.kind != .refund && t.split == nil && (isNew || rec != nil) {
                    Picker("Repetir", selection: $freq) {
                        if rec == nil { Text("Não repete").tag(Frequency?.none) }
                        Text("Toda semana").tag(Frequency?.some(.week)); Text("Todo mês").tag(Frequency?.some(.month)); Text("Todo ano").tag(Frequency?.some(.year))
                    }
                }
            }
            if !isNew { Button(rec != nil ? "Parar de repetir" : "Apagar lançamento", role: .destructive, action: delete) }
        }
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
            DateRow(title: rec != nil ? "Próxima vez" : "Data", date: $t.date)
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
                if t.kind == .expense {
                    IntField(title: "Parcelas", value: $count, prompt: "1")
                    if n > 1 { IntField(title: "Começar na parcela", value: $first, prompt: "1") }
                }
                Picker("Fatura", selection: Binding { t.inv ?? auto } set: { t.inv = $0 == auto ? nil : $0 }) {
                    ForEach(options, id: \.self) { Text("Vence \(dayShort(Engine.dueDate(card, $0)))").tag($0) }
                }
            } footer: {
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
        if let f = freq {
            try model.change("Agendado") { try $0.schedule(x, f, id: rec?.id, today: model.today) }
            return
        }
        try model.budget.validate(x, today: model.today)
        model.change(isNew ? "Lançado" : "Alterado") { $0.put(x) }
    }

    private func delete() {
        if let rec { model.change("Não repete mais") { $0.recs[rec.id] = nil } } else { model.change("Apagado") { $0.tx[initial.id] = nil } }
        dismiss()
    }
}
