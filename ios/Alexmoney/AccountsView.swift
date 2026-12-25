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
            List {
                Group { cash; cards; loans; settings; closed }.listRowBackground(Color.card).listRowSeparator(.hidden)
            }
            .pageBackground()
            .navigationTitle("Contas")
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

    private var cash: some View {
        Section {
            ForEach(model.cashAccounts) { a in
                let v = Engine.accountBalance(model.budget, a.id), wait = v - Engine.clearedBalance(model.budget, a.id)
                Button { model.logFilter = .account(a.id); model.section = .log } label: {
                    Row(title: a.name, detail: wait != 0 ? "\(num(wait)) a conferir" : a.checked.map { "Conferida em \(dayShort($0))" } ?? "", value: num(v)) { EmptyView() }
                }
                .buttonStyle(.plain).swipeActions { edit(a) }.contextMenu { edit(a) }
            }
            Button("Adicionar conta", systemImage: "plus") { sheet = .newAccount(.cash) }
        } header: { GroupTitle(title: "Dinheiro", total: reais(model.cashAccounts.reduce(0) { $0 + Engine.accountBalance(model.budget, $1.id) })) }
    }

    private var cards: some View {
        Section {
            ForEach(model.activeCards) { c in
                NavigationLink(value: c.id) {
                    Row(title: c.card.name, detail: "Fecha dia \(c.card.close), vence dia \(c.card.due)", value: num(-(c.owed + c.future))) { EmptyView() }
                }
                .swipeActions { edit(c.card) }.contextMenu { edit(c.card) }
            }
            Button("Adicionar cartão", systemImage: "plus") { sheet = .newAccount(.card) }
        } header: { GroupTitle(title: "Cartões", total: reais(-model.activeCards.reduce(0) { $0 + $1.owed + $1.future })) } footer: {
            if !model.activeCards.isEmpty { Text("Toda a dívida, com as parcelas futuras.") }
        }
    }

    private var loans: some View {
        let list = model.budget.loanList.map { (loan: $0, status: Engine.loanStatus(model.budget, $0)) }
        return Section {
            ForEach(list, id: \.loan.id) { l in
                Button { sheet = .loan(l.loan.id) } label: { Row(title: l.loan.name, detail: "\(l.status.left) parcelas de \(num(l.loan.parcel))", value: num(-l.status.balance)) { EmptyView() } }.buttonStyle(.plain)
            }
            Button("Adicionar empréstimo", systemImage: "plus") { sheet = .loan(nil) }
        } header: { GroupTitle(title: "Empréstimos", total: reais(-list.reduce(0) { $0 + $1.status.balance })) } footer: { if !list.isEmpty { Text("O saldo é uma estimativa.") } }
    }

    private var settings: some View {
        Section {
            Button("Importar extrato", systemImage: "square.and.arrow.down") { sheet = .importFile }.disabled(model.activeAccounts.isEmpty)
            Button("Imposto da PJ: \(percentText(model.budget.settings.taxPct))%", systemImage: "building.columns") { sheet = .taxes }
            Button("Salvar cópia", systemImage: "square.and.arrow.up") { copy = (try? model.backup()).map { BackupDocument(data: $0) }; exporting = copy != nil }
            Button("Restaurar cópia", systemImage: "arrow.counterclockwise") { restoring = true }
        } header: { GroupTitle(title: "Ajustes") } footer: { Text("A cópia serve também na versão web. Ao restaurar, os itens dela substituem os atuais; o que você criou depois continua.") }
    }

    @ViewBuilder private var closed: some View {
        let old = model.budget.accountList.filter(\.archived)
        if !old.isEmpty {
            Section { ForEach(old) { a in Button { sheet = .account(a.id) } label: { Row(title: a.name) { EmptyView() } }.buttonStyle(.plain) } } header: { GroupTitle(title: "Encerradas") }
        }
    }

    private func edit(_ a: Account) -> some View { Button("Editar", systemImage: "pencil") { sheet = .account(a.id) }.tint(.brand) }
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

    var body: some View {
        FormSheet(title: old?.name ?? (isCard ? "Novo cartão" : "Nova conta"), dirty: name != (old?.name ?? "") || balance + closed + open != 0, action: save) {
            Section {
                TextRow(title: "Nome", text: $name, prompt: isCard ? "Nubank" : "Nubank conta")
                if isCard {
                    IntField(title: "Dia do fechamento", value: $close, prompt: "1 a 31")
                    IntField(title: "Dia do vencimento", value: $due, prompt: "1 a 31")
                }
            }
            if old == nil {
                Section {
                    if isCard {
                        AmountField(title: "Fatura fechada a pagar", value: $closed)
                        AmountField(title: "Fatura aberta até agora", value: $open)
                    } else {
                        DateRow(title: "Começar em", date: $from)
                        AmountField(title: "Saldo nesse dia", value: $balance)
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
            Section {
                TextRow(title: "Nome", text: $name, prompt: "FIES")
                AmountField(title: "Valor da parcela", value: $parcel)
                IntField(title: "Parcelas que faltam", value: $left)
                IntField(title: "Dia do vencimento", value: $day, prompt: "1 a 31")
                PercentField(title: "Juros ao mês, em %", value: $rate)
            } footer: {
                Text((old != nil ? "O app conta as parcelas pelo total gasto neste pote em cada mês. " : "Vou criar um pote com a parcela como meta mensal. ") + "O saldo é estimado pela tabela Price; o valor do contrato pode variar.")
            }
            if let old { Button("Remover", role: .destructive) { model.change("Removido; o pote continua") { $0.removeLoan(old.id) }; dismiss() } }
        }
    }
}

struct PercentField: View {
    var title: String
    @Binding var value: Double?
    var body: some View {
        LabeledContent(title) {
            TextField("0", value: $value, format: .number.precision(.fractionLength(0...4))).keyboardType(.decimalPad).multilineTextAlignment(.trailing).accessibilityLabel(title)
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
            Section { PercentField(title: "Separar de cada recebimento, em %", value: $pct) } footer: {
                Text("Inclua imposto e contador. Confirme a porcentagem com seu contador: depende do regime da empresa. Só vale para os próximos recebimentos.")
            }
        }
        .onAppear { pct = model.budget.settings.taxPct }
    }
}
