import AlexmoneyCore
import SwiftUI

struct AccountsView: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: Sheet?
    @State private var restoring = false
    @State private var failed = false
    @State private var copy: BackupDocument?
    @State private var exporting = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { band; cash; cards; loans; settings; closed }.padding(.bottom, 24)
            }
            .background(Color.page)
            .navigationTitle("Contas")
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
            .navigationDestination(for: String.self) { InvoiceView(id: $0) }
        }
        .sheets($sheet)
        .restoring(isPresented: $restoring, failed: $failed)
        .fileExporter(isPresented: $exporting, document: copy, contentType: .json, defaultFilename: "alexmoney-\(model.today)") { result in
            switch result {
            case .success: model.toast = .init(text: "Cópia salva")
            case .failure: model.toast = .init(text: "A cópia não foi salva")
            }
        }
    }

    private var money: Int { model.cashAccounts.reduce(0) { $0 + Engine.accountBalance(model.budget, $1.id) } }
    private var cardDebt: Int { model.activeCards.reduce(0) { $0 + $1.owed + $1.future } }
    private var loanDebt: Int { model.budget.loanList.reduce(0) { $0 + Engine.loanStatus(model.budget, $1).balance } }

    private var band: some View {
        let have = money, debt = cardDebt + loanDebt
        return Band(level: waterLevel(have, of: have + max(0, debt))) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) { Text("Patrimônio").font(.subheadline); Money(value: have - debt) }.accessibilityElement(children: .combine)
                HStack(spacing: 16) { stat("Em contas", have); stat("Em dívidas", debt) }
            }
        }
    }
    private func stat(_ title: String, _ v: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) { Text(title).font(.subheadline); Text(reais(v)).font(.headline).monospacedDigit() }
            .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
    private func header(_ title: String, _ total: Int? = nil) -> some View {
        GroupTitle(title: title, total: total.map(reais)).padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 10)
    }
    private func note(_ text: String) -> some View { Text(text).font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, 24).padding(.top, 8) }
    private func action(_ title: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 14) { Image(systemName: symbol).font(.title3).frame(width: 34).accessibilityHidden(true); Text(title).fontWeight(.medium) }.foregroundStyle(Color.brand).cardRow()
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var cash: some View {
        header("Dinheiro", model.cashAccounts.count > 1 ? money : nil)
        Fields {
            ForEach(model.cashAccounts) { a in
                let v = Engine.accountBalance(model.budget, a.id), wait = v - Engine.clearedBalance(model.budget, a.id)
                HStack(spacing: 0) {
                    Button { model.logFilter = .account(a.id); model.section = .log } label: {
                        Row(title: a.name, detail: wait != 0 ? "\(num(wait)) a conferir" : a.checked.map { "Conferida em \(dayShort($0))" } ?? "", value: num(v), valueColor: v < 0 ? .miss : .primary) { AccountIcon(account: a) }
                    }
                    .buttonStyle(.plain)
                    Menu {
                        Button("Conferir com o banco", systemImage: "checkmark.circle") { sheet = .reconcile(a.id) }
                        Button("Editar conta", systemImage: "pencil") { sheet = .account(a.id) }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(Color.soft).frame(width: 44, height: 44).contentShape(.rect) }
                        .accessibilityLabel("Opções de \(a.name)").padding(.trailing, -12)
                }
                .cardRow(minHeight: 64)
            }
            action("Adicionar conta", "plus.circle.fill") { sheet = .newAccount(.cash) }
        }
    }

    @ViewBuilder private var cards: some View {
        header("Cartões", model.activeCards.count > 1 ? -cardDebt : nil)
        if !model.activeCards.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(model.activeCards) { c in
                        NavigationLink(value: c.id) { PlasticCard(name: c.card.name, close: c.card.close, due: c.card.due, caption: "Dívida total", value: c.owed + c.future) }
                            .buttonStyle(.plain).containerRelativeFrame(.horizontal) { w, _ in min(320, w * 0.8) }
                            .contextMenu { Button("Editar cartão", systemImage: "pencil") { sheet = .account(c.id) } }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden).contentMargins(.horizontal, 20, for: .scrollContent)
            note("A dívida total inclui as parcelas futuras.")
        }
        Card { action("Adicionar cartão", "plus.circle.fill") { sheet = .newAccount(.card) } }.padding(.top, model.activeCards.isEmpty ? 0 : 12)
    }

    @ViewBuilder private var loans: some View {
        let list = model.budget.loanList
        header("Empréstimos", list.count > 1 ? -loanDebt : nil)
        Fields {
            ForEach(list) { l in
                let s = Engine.loanStatus(model.budget, l)
                Button { sheet = .loan(l.id) } label: {
                    VStack(spacing: 8) {
                        Row(title: l.name, detail: "\(s.left) parcelas de \(num(l.parcel))", value: num(-s.balance)) { Seal(symbol: model.symbol(l.cat), color: model.color(l.cat)) }
                        ProgressView(value: Double(max(0, l.left - s.left)), total: Double(max(1, l.left))).tint(model.color(l.cat)).accessibilityLabel("Parcelas pagas")
                    }
                    .cardRow(minHeight: 68)
                }
                .buttonStyle(.plain)
            }
            action("Adicionar empréstimo", "plus.circle.fill") { sheet = .loan(nil) }
        }
        if !list.isEmpty { note("O saldo é uma estimativa.") }
    }

    @ViewBuilder private var settings: some View {
        header("Ajustes")
        Fields {
            action("Importar extrato", "square.and.arrow.down") { sheet = .importFile }.disabled(model.activeAccounts.isEmpty)
            action("Imposto da PJ: \(percentText(model.budget.settings.taxPct))%", "building.columns") { sheet = .taxes }
            action("Salvar cópia", "square.and.arrow.up") { copy = (try? model.backup()).map { BackupDocument(data: $0) }; exporting = copy != nil }
            action("Restaurar cópia", "arrow.counterclockwise") { restoring = true }
        }
        note("A cópia serve também na versão web. Ao restaurar, os itens dela substituem os atuais; o que você criou depois continua.")
    }

    @ViewBuilder private var closed: some View {
        let old = model.budget.accountList.filter(\.archived)
        if !old.isEmpty {
            header("Encerradas")
            Fields { ForEach(old) { a in Button { sheet = .account(a.id) } label: { Row(title: a.name) { AccountIcon(account: a) }.cardRow() }.buttonStyle(.plain) } }
        }
    }
}

struct AccountForm: View {
    @Environment(AppModel.self) private var model
    var id: String?
    var type: AccountType
    var body: some View { AccountFields(old: id.flatMap { model.budget.accounts[$0] }, type: type) }
}

private struct AccountFields: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let old: Account?
    let type: AccountType
    @State private var name: String
    @State private var close: Int?
    @State private var due: Int?
    @State private var balance = 0
    @State private var from = Dates.from(.now)
    @State private var negative = false
    @State private var closed = 0
    @State private var open = 0
    @State private var archiveError: String?

    init(old: Account?, type: AccountType) {
        self.old = old
        self.type = old?.type ?? type
        self.name = old?.name ?? ""
        self.close = old?.isCard == true ? old?.close : nil
        self.due = old?.isCard == true ? old?.due : nil
    }

    private var isCard: Bool { type == .card }
    private var colors: (Color, Color) { CardColor.of(name) }

    var body: some View {
        FormSheet(title: old?.name ?? (isCard ? "Novo cartão" : "Nova conta"), dirty: name != (old?.name ?? "") || balance + closed + open != 0, action: save) {
            Section {
                if isCard {
                    let owed = old.flatMap { model.card($0.id) }.map { $0.owed + $0.future }
                    PlasticCard(name: name, close: close, due: due, caption: old == nil ? "Fatura aberta" : "Dívida total", value: owed ?? (open > 0 ? open : nil)).heroRow()
                } else if let old {
                    TotalPanel(title: name.isEmpty ? "Sua conta" : name, value: Engine.accountBalance(model.budget, old.id), note: "Saldo atual", color: colors.1, water: colors.0)
                } else {
                    AmountPanel(title: name.isEmpty ? "Saldo da conta" : "Saldo em \(name)", value: $balance, note: from == model.today ? "O que aparece no banco agora" : "No começo de \(dayShort(from))", color: colors.1, water: colors.0)
                }
            }
            if old == nil { Section { BankChips(name: $name) } }
            Section {
                TextRow(title: "Nome", symbol: "character.cursor.ibeam", text: $name, prompt: isCard ? "Nubank" : "Nubank conta")
                if isCard {
                    DayField(title: "Dia do fechamento", symbol: "calendar.badge.clock", value: $close)
                    DayField(title: "Dia do vencimento", symbol: "calendar.badge.exclamationmark", value: $due)
                }
            }
            if old == nil {
                Section {
                    if isCard {
                        AmountField(title: "Fatura fechada a pagar", symbol: "doc.text.fill", value: $closed)
                        AmountField(title: "Fatura aberta até agora", symbol: "doc.text", value: $open)
                    } else {
                        DateRow(title: "Começar em", symbol: "calendar", date: $from)
                        Toggle("Está no cheque especial", isOn: $negative)
                    }
                } footer: {
                    Text(isCard ? "Informe só o total e as compras anteriores a hoje não entram de novo ao importar. Se quiser ver compra por compra, deixe os dois em branco e importe as faturas. Lançando à mão uma compra parcelada em andamento, não inclua a parcela dela aqui."
                        : "Começando no meio do mês, use hoje e o saldo de agora. Se quiser ver o mês inteiro, use o dia 1, com o saldo do começo daquele dia, e importe o extrato desde então.")
                }
            }
            if let old {
                Section { Button(old.archived ? "Reabrir" : "Encerrar", role: old.archived ? nil : .destructive) { archive(old) } } footer: { if let archiveError { Hint(archiveError, alert: true) } }
            }
        }
    }

    private func save() throws {
        let name = name.trimmingCharacters(in: .whitespaces), today = model.today
        if name.isEmpty { throw Invalid("Dê um nome.") }
        var a = old ?? Account(id: Budget.newId(), name: name, type: type, ord: (model.budget.accountList.last?.ord ?? -1) + 1)
        a.name = name
        if isCard {
            guard let close, let due, (1...31).contains(close), (1...31).contains(due) else { throw Invalid("Informe os dias de fechamento e vencimento, de 1 a 31.") }
            if close == due { throw Invalid("Fechamento e vencimento não podem ser no mesmo dia.") }
            a.close = close; a.due = due
        }
        if old == nil && !isCard && from > today { throw Invalid("Comece hoje ou em um dia que já passou.") }
        model.change("Conta salva") { b in
            b.accounts[a.id] = a
            if old != nil { return }
            if isCard {
                let inv = Engine.invoiceOf(a, today)
                if closed > 0 { b.put(Tx(kind: .start, acc: a.id, v: closed, date: today, desc: "Fatura fechada que já existia", inv: Dates.add(inv, -1))) }
                if open > 0 { b.put(Tx(kind: .start, acc: a.id, v: open, date: today, desc: "Fatura aberta que já existia", inv: inv)) }
            } else { b.put(Tx(kind: .start, acc: a.id, v: negative ? -balance : balance, date: from, desc: "Saldo inicial")) }   // mesmo zerado: a data vale para a importação
        }
    }

    private func archive(_ a: Account) {
        if !a.archived {
            let set = model.calc.envelope(model.now, cardKey(a.id)).avail
            let left = a.isCard ? (model.card(a.id)?.list.contains { $0.open > 0 } ?? false) || set != 0 : Engine.accountBalance(model.budget, a.id) != 0
            if left { archiveError = a.isCard ? "Este cartão ainda tem fatura em aberto ou dinheiro separado." : "Zere o saldo antes de encerrar."; return }
        }
        model.change(a.archived ? "Reaberta" : "Encerrada") { $0.accounts[a.id]?.archived.toggle() }
        dismiss()
    }
}

struct LoanForm: View {
    @Environment(AppModel.self) private var model
    var id: String?
    var body: some View {
        let old = id.flatMap { model.budget.loans[$0] }
        LoanFields(old: old, left: old.map { Engine.loanStatus(model.budget, $0).left })
    }
}

private struct LoanFields: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let old: Loan?
    @State private var name: String
    @State private var parcel: Int
    @State private var left: Int?
    @State private var day: Int?
    @State private var rate: Double?

    init(old: Loan?, left: Int?) {
        self.old = old
        self.name = old?.name ?? ""
        self.parcel = old?.parcel ?? 0
        self.left = left
        self.day = old?.day
        self.rate = old?.rate
    }

    var body: some View {
        FormSheet(title: old?.name ?? "Novo empréstimo", dirty: name != (old?.name ?? "") || parcel != (old?.parcel ?? 0)) {
            try model.change("Empréstimo salvo") {
                try $0.saveLoan(id: old?.id, name: name.trimmingCharacters(in: .whitespaces), parcel: parcel, left: left ?? 0, rate: rate ?? 0, day: min(31, max(1, day ?? 1)), today: model.today)
            }
        } content: {
            let n = min(1200, max(0, left ?? 0)), total = max(old?.left ?? n, n, 1)
            let owed = Engine.loanStatus(Budget(), Loan(cat: "", parcel: parcel, left: n, rate: rate ?? 0, since: "")).balance
            Section {
                TotalPanel(title: name.isEmpty ? "Falta pagar" : "Falta pagar de \(name)", value: owed, note: n > 0 && parcel > 0 ? "\(n) parcelas de \(num(parcel))" : "Preencha a parcela e quantas faltam",
                           level: waterLevel(total - n, of: total))
            }
            Section {
                TextRow(title: "Nome", symbol: "character.cursor.ibeam", text: $name, prompt: "FIES")
                AmountField(title: "Valor da parcela", symbol: "banknote", value: $parcel)
                IntField(title: "Parcelas que faltam", symbol: "square.stack", value: $left)
                DayField(title: "Dia do vencimento", symbol: "calendar", value: $day)
                PercentField(title: "Juros ao mês, em %", symbol: "percent", value: $rate)
            } footer: {
                Text((old != nil ? "O app conta as parcelas pelo total gasto neste pote em cada mês. " : "Vou criar um pote com a parcela como meta mensal. ") + "O saldo é estimado pela tabela Price; o valor do contrato pode variar.")
            }
            if let old { Button("Remover", role: .destructive) { model.change("Removido; o pote continua") { $0.removeLoan(old.id) }; dismiss() } }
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
        FormSheet(title: "Imposto da PJ") {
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
