import AlexmoneyCore
import SwiftUI

/// Tela de um cartão: as faturas, o que já está separado e o que falta.
struct InvoiceView: View {
    @Environment(AppModel.self) private var model
    var id: String
    @State private var selected: String?
    @State private var sheet: Sheet?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let c = model.card(id) { content(c) } else { Text("Cartão removido").padding(20) }
            }
            .padding(.bottom, 24)
        }
        .background(Color.page)
        .navigationTitle(model.accountName(id))
        .navigationBarTitleDisplayMode(.inline)
        .bandBar(CardColor.of(model.accountName(id)).1)
        .toolbar {
            ToolbarItem(placement: .pinned) {
                Menu("Mais ações", systemImage: "ellipsis") {
                    Button("Parcelei a fatura", systemImage: "square.split.2x1") { sheet = .refinance(id) }
                    Button("Lançar juros", systemImage: "percent") { sheet = .interest(id) }
                    Button("Conferir com o banco", systemImage: "checkmark.circle") { sheet = .checkInvoice(id) }
                    Button("Editar cartão", systemImage: "pencil") { sheet = .account(id) }
                }
            }
        }
        .sheets($sheet)
        .opened(id)
    }

    @ViewBuilder private func content(_ c: CardStatus) -> some View {
        let inv = selected ?? c.next.inv, isNext = inv == c.next.inv, colors = CardColor.of(c.card.name)
        let i = c.list.first { $0.inv == inv } ?? Invoice(inv: inv, close: Engine.closeDate(c.card, inv), due: Engine.dueDate(c.card, inv))
        let water: Double? = !model.envelopesMode && isNext && c.toPay > 0 ? min(1, max(0, Double(c.set) / Double(c.toPay))) * 0.8 : nil       // o que já foi separado
        Band(level: water, color: colors.1, water: colors.0) {
            VStack(alignment: .leading, spacing: 14) {
                MonthStrip(selection: inv, lists: [c.list]) { m in withAnimation { selected = m } }
                VStack(alignment: .leading, spacing: 2) {
                    let headerText: String = {
                        if isNext {
                            if c.isOverdue { return "Fatura atual · venceu em \(dayMonth(c.displayDue))" }
                            return "Fatura atual · \(i.due < model.today ? "venceu" : "vence") \(dayShort(i.due))" + (model.today < i.close ? ", fecha \(dayShort(i.close))" : "")
                        }
                        return "\(i.due < model.today ? "Venceu" : "Vence") \(dayShort(i.due))" + (model.today < i.close ? ", fecha \(dayShort(i.close))" : "")
                    }()
                    let headerSpoken: String = isNext && c.isOverdue ? "Fatura atual, venceu em \(dayShort(c.displayDue))" : headerText
                    Text(headerText)
                        .font(.subheadline)
                        .accessibilityLabel(headerSpoken)
                    Money(value: isNext ? c.toPay : i.status == .late ? i.open : i.total)
                    if model.envelopesMode && isNext {
                        Text(title(i.status)).font(.subheadline).monospacedDigit()
                    } else {
                        Text(status(c, i, isNext: isNext)).font(.subheadline).monospacedDigit()
                    }
                    if isNext {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("Parcelas futuras").foregroundStyle(.white.opacity(0.82))
                            if model.hideDebts {
                                Text(hiddenText).fontWeight(.semibold).accessibilityLabel(hiddenSpoken)
                            } else {
                                Text(reais(c.upcoming)).fontWeight(.semibold).monospacedDigit()
                            }
                        }
                        .font(.footnote)
                        .padding(.top, 6)
                    }
                }
                .accessibilityElement(children: .combine)
                if isNext {
                    HStack(spacing: 12) {
                        HeroButton(title: "Pagar") { sheet = .pay(id) }
                        if !model.envelopesMode { HeroButton(title: "Separar", filled: false) { model.month = model.now; sheet = .pot(cardKey(id)) } }
                    }
                }
            }
        }
        if isNext && c.rolled > 0 {
            let est = Engine.revolvingEstimate(c.rolled, rate: c.card.revolvingRate)
            let headline = c.revolving > 0 && c.unpaid == 0
                ? "No rotativo: \(reais(c.revolving))" + (c.lateSince.map { ", venceu \(dayShort($0))" } ?? "")
                : c.revolving > 0
                ? "Inclui \(reais(c.revolving)) no rotativo e \(reais(c.unpaid)) em atraso"
                : "Inclui \(reais(c.rolled)) de fatura vencida em aberto" + (c.lateSince.map { ", venceu \(dayShort($0))" } ?? "")
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Label(headline, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.miss)
                    Text("Estimativa de encargos em 30 dias: ~\(reais(est.total)) (juros ~\(percentText(c.card.revolvingRate))% a.m. + IOF). Na próxima fatura é preciso quitar esse saldo ou parcelar.")
                        .font(.footnote).foregroundStyle(Color.soft)
                    HStack(spacing: 10) {
                        Button("Lançar juros", systemImage: "percent") { sheet = .interest(id) }
                            .font(.footnote.weight(.semibold)).buttonStyle(.bordered)
                        Button("Parcelei a fatura", systemImage: "square.split.2x1") { sheet = .refinance(id) }
                            .font(.footnote.weight(.semibold)).buttonStyle(.bordered)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .padding(.top, 20)
        }
        if isNext { makeup(c) }
        GroupTitle(title: "Compras", total: reais(i.total)).padding(.horizontal, side).padding(.top, 24).padding(.bottom, 10)
        Card {
            ForEach(i.items.reversed()) { l in
                Button { sheet = .tx(l.tx.id) } label: {
                    TxRow(tx: l.tx, line: l, detail: dayShort(l.date) + (l.n > 1 ? ", parcela \(l.k) de \(l.n)" : ""), value: l.out).cardRow()
                }
                .buttonStyle(.plain)
            }
            if i.items.isEmpty { Text("Nada lançado").foregroundStyle(Color.soft).cardRow() }
        }
        Card {
            if isNext && c.toPay > 0 && c.minPayment > 0 && c.minPayment < c.toPay {
                LabeledContent("Pagamento mínimo sugerido", value: reais(c.minPayment)).cardRow()
            }
            LabeledContent("Fatura atual", value: reais(c.toPay)).cardRow()
            if model.hideDebts {
                LabeledContent("Parcelas futuras") { Text(hiddenText).accessibilityLabel(hiddenSpoken) }.cardRow()
            } else {
                LabeledContent("Parcelas futuras", value: reais(c.upcoming)).cardRow()
            }
            if !model.envelopesMode && c.uncovered > 0 { LabeledContent("Dívida sem dinheiro separado") { Text(reais(c.uncovered)).foregroundStyle(Color.miss) }.cardRow() }
            if !model.envelopesMode && c.spare > 0 { LabeledContent("Separado a mais", value: reais(c.spare)).cardRow() }
        }
        .padding(.top, 20)
    }

    /// Com qual dinheiro a fatura é paga e quanto dela é dívida de antes.
    @ViewBuilder private func makeup(_ c: CardStatus) -> some View {
        let bills = model.outlook.bills.filter { $0.source == .invoice(card: id) }
        let ready = bills.reduce(0) { $0 + $1.ready }, expected = bills.reduce(0) { $0 + $1.expected }, missing = bills.reduce(0) { $0 + $1.missing }
        if ready + expected + missing == c.toPay && c.toPay > 0 {
            GroupTitle(title: "Com qual dinheiro").padding(.horizontal, side).padding(.top, 24).padding(.bottom, 10)
            Card {
                if ready > 0 { LabeledContent("Já tem", value: reais(ready)).cardRow() }
                if expected > 0 { LabeledContent("Com o que vai entrar", value: reais(expected)).cardRow() }
                if missing > 0 { LabeledContent("Falta") { Text(reais(missing)).foregroundStyle(Color.miss) }.cardRow() }
            }
            if !model.envelopesMode { Text("Separar não tira dinheiro da conta. Pagar tira.").font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner).padding(.top, 8) }
        }
        let m = Engine.makeup(c)
        if m.overdue > 0 || m.refinancing > 0 || m.installments > 0 {
            let pctNote = m.committedPercent > 0 ? "\(m.committedPercent)% já comprometido" : nil
            GroupTitle(title: "De onde vem", total: pctNote).padding(.horizontal, side).padding(.top, 24).padding(.bottom, 10)
            Card {
                let overdueAndRef = m.overdue + m.refinancing
                if overdueAndRef > 0 {
                    LabeledContent(m.refinancing > 0 && m.overdue > 0 ? "Faturas parceladas e em aberto" : m.refinancing > 0 ? "Faturas parceladas" : "Fatura anterior em aberto",
                                   value: reais(overdueAndRef)).cardRow()
                }
                if m.installments > 0 { LabeledContent("Parcelas antigas", value: reais(m.installments)).cardRow() }
                if m.new > 0 { LabeledContent("Compras novas do mês", value: reais(m.new)).cardRow() }
                if m.credits < 0 { LabeledContent("Estornos e créditos", value: reais(m.credits)).cardRow() }
                if m.paid < 0 { LabeledContent("Já pago", value: reais(m.paid)).cardRow() }
            }
        }
        if model.envelopesMode && c.toPay > 0 {
            let br = model.envelopeBridge(model.now)
            let th = br.thermometer
            GroupTitle(title: "Cobertura de caixa").padding(.horizontal, side).padding(.top, 24).padding(.bottom, 10)
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(th.missing == 0 ? "Caixa cobre as faturas" : "Falta para cobrir no caixa")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(th.missing == 0 ? Color.good : Color.primary)
                        Spacer()
                        Text(th.missing == 0 ? reais(th.billsTotal) : reais(th.missing))
                            .font(.subheadline.weight(.bold)).monospacedDigit()
                            .foregroundStyle(th.missing == 0 ? Color.good : Color.miss)
                    }
                    EnvelopeBar(spent: th.covered, limit: max(1, th.billsTotal), color: th.missing == 0 ? .good : .potBlue, height: 8)
                    Text("Caixa disponível hoje cobre \(reais(th.covered)) de \(reais(th.billsTotal)) em faturas.")
                        .font(.footnote).foregroundStyle(Color.soft).monospacedDigit()
                    if th.missing > 0 {
                        if let months = th.monthsToExit, months > 0 {
                            Text("No ritmo atual (sobra de \(reais(th.monthlySurplus))/mês), cerca de \(months) \(months == 1 ? "mês" : "meses") para sair do float — considerando manter a sobra sem novas parcelas ou juros.")
                                .font(.caption).foregroundStyle(Color.soft)
                        } else {
                            Text("Ajuste o plano abaixo da renda para criar sobra mensal e sair do float.")
                                .font(.caption).foregroundStyle(Color.soft)
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
    }

    private func status(_ c: CardStatus, _ i: Invoice, isNext: Bool) -> String {
        if !isNext {
            if i.revolving { return "No rotativo, de \(reais(i.total))" }
            return i.status == .late ? "\(title(i.status)), de \(reais(i.total))" : title(i.status)
        }
        if c.missing > 0 { return "\(num(max(0, min(c.set, c.toPay)))) separados, falta \(num(c.missing))" }
        if c.rolled > 0 { return c.revolving > 0 && c.unpaid == 0 ? "No rotativo, o dinheiro já está separado" : "Atrasada, o dinheiro já está separado" }
        return "Coberta"
    }

    private func title(_ s: InvoiceStatus) -> String {
        switch s {
        case .open: "Fatura aberta"
        case .closed: "Fatura fechada"
        case .late: "Fatura vencida em aberto"
        case .past: "Fatura paga"
        case .future: "Fatura futura"
        }
    }
}

struct CheckInvoiceSheet: View {
    @Environment(AppModel.self) private var model
    var card: String
    @State private var total = 0
    @State private var zero = false                  // o banco mostra a fatura zerada
    var body: some View {
        if let i = model.card(card)?.next {
            FormSheet(title: "Conferir fatura", enabled: total > 0 || zero, dirty: total != 0 || zero) {
                if total == i.total {
                    model.change("Fatura conferida") { $0.accounts[card]?.checked = model.today }
                    return
                }
                model.change("Ajuste criado") {
                    $0.put(Tx(kind: .adjust, acc: card, v: total - i.total, date: model.today, desc: "Ajuste de conferência", inv: i.inv))
                    $0.accounts[card]?.checked = model.today
                }
            } content: {
                let colors = CardColor.of(model.accountName(card))
                Section { AmountPanel(title: "Total que aparece no banco", value: $total, note: "No app: \(reais(i.total))", color: colors.1, water: colors.0) } footer: {
                    Text("No app, a fatura que vence em \(dayShort(i.due)) soma \(reais(i.total)). Se for diferente, o melhor é achar o lançamento que falta. Ao salvar, crio um ajuste com a diferença, sem \(model.potWord).")
                }
                if total == 0 {
                    Section {
                        if !zero { Button("A fatura está zerada") { hideKeyboard(); zero = true } }
                    } footer: { if zero { Hint(i.total == 0 ? "Bate com o app." : "Diferença de \(reais(-i.total)). Ao salvar, crio um ajuste.", alert: i.total != 0) } }
                }
            }
            .onChange(of: total) { if total > 0 { zero = false } }
        }
    }
}

struct RefinanceSheet: View {
    @Environment(AppModel.self) private var model
    var card: String
    @State private var value = 0
    @State private var downPayment = 0
    @State private var downAcc = ""
    @State private var count: Int?
    @State private var parcel = 0
    var body: some View {
        if let c = model.card(card) {
            let financed = max(0, value - downPayment)
            FormSheet(title: "Parcelei a fatura", dirty: count != nil || parcel != 0 || downPayment != 0) {
                try model.change("Fatura parcelada") {
                    try $0.refinance(
                        card: card,
                        value: value,
                        parcels: count ?? 0,
                        parcel: parcel,
                        status: c,
                        today: model.today,
                        downPayment: downPayment,
                        downPaymentAcc: downPayment > 0 ? downAcc : nil
                    )
                }
            } content: {
                let colors = CardColor.of(c.card.name)
                Section { AmountPanel(title: "Valor total do acordo", value: $value, note: "Fatura: \(reais(c.toPay))", color: colors.1, water: colors.0) }
                if !model.cashAccounts.isEmpty {
                    Section {
                        AmountField(title: "Entrada à vista (opcional)", symbol: "banknote", value: $downPayment)
                        if downPayment > 0 {
                            AccountPicker(title: "Saiu de", symbol: "building.columns", accounts: model.cashAccounts, selection: $downAcc)
                        }
                    } footer: {
                        Text("Se o banco pediu uma entrada agora, ela entra no ciclo atual e apenas as parcelas futuras vão para os próximos meses.")
                    }
                }
                Section {
                    IntField(title: "Número de parcelas", symbol: "square.stack", value: $count)
                    AmountField(title: "Valor de cada parcela", symbol: "banknote", value: $parcel)
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        let extra = min(48, max(0, count ?? 0)) * parcel - financed
                        if extra > 0 { Hint("Você vai pagar \(reais(extra)) a mais de juros e encargos.", alert: true) }
                        Hint("Esse valor sai da fatura atual e as parcelas novas entram nas próximas.")
                        let moved = model.budget.refinanceMove(value: min(max(0, financed), c.toPay), status: c)
                        if !model.envelopesMode && moved > 0 { Hint("\(reais(moved)) que já estavam separados passam para o pote do parcelamento e vão pagando as parcelas.") }
                    }
                }
            }
            .onAppear {
                value = c.toPay
                if downAcc.isEmpty { downAcc = model.cashAccounts.first?.id ?? "" }
            }
        }
    }
}
