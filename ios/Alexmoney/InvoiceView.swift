import AlexmoneyCore
import SwiftUI

/// Tela de um cartão: as faturas, o que já está separado e o que falta.
struct InvoiceView: View {
    @Environment(AppModel.self) private var model
    var id: String
    @State private var selected: String?
    @State private var sheet: Sheet?

    var body: some View {
        List {
            if let c = model.card(id) { content(c) } else { Text("Cartão removido") }
        }
        .listSectionSpacing(12)
        .navigationTitle(model.accountName(id))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarPinnedTrailing) {
                Menu("Mais ações", systemImage: "ellipsis") {
                    Button("Parcelei a fatura", systemImage: "square.split.2x1") { sheet = .refinance(id) }
                    Button("Lançar juros", systemImage: "percent") { sheet = .interest(id) }
                    Button("Conferir com o banco", systemImage: "checkmark.circle") { sheet = .checkInvoice(id) }
                    Button("Editar cartão", systemImage: "pencil") { sheet = .account(id) }
                }
            }
        }
        .sheets($sheet)
    }

    @ViewBuilder private func content(_ c: CardStatus) -> some View {
        let inv = selected ?? c.next.inv, isNext = inv == c.next.inv, colors = CardColor.of(c.card.name)
        let i = c.list.first { $0.inv == inv } ?? Invoice(inv: inv, close: Engine.closeDate(c.card, inv), due: Engine.dueDate(c.card, inv))
        Section {
            Hero(level: isNext ? (c.toPay > 0 ? min(1, max(0, Double(c.set) / Double(c.toPay))) * 0.8 : 0.8) : 0.08, band: colors.1, water: colors.0) {
                VStack(alignment: .leading, spacing: 12) {
                    MonthStrip(selection: inv, lists: [c.list]) { m in withAnimation { selected = m } }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isNext ? (c.missing > 0 ? "Falta separar" : "Fatura coberta") : title(i.status)).font(.subheadline)
                        Money(value: isNext ? (c.missing > 0 ? c.missing : c.toPay) : i.total)
                        if isNext { Text("\(reais(max(0, min(c.set, c.toPay)))) separados de \(reais(c.toPay))").font(.footnote) }
                        Text("Vence \(dayShort(i.due))" + (model.today < i.close ? ", fecha \(dayShort(i.close))" : "")).font(.footnote)
                    }
                    .accessibilityElement(children: .combine)
                    if isNext {
                        HStack {
                            HeroButton(title: "Pagar") { sheet = .pay(id) }
                            HeroButton(title: "Separar", filled: false) { model.month = model.now; sheet = .pot(cardKey(id)) }
                        }
                    }
                }
            }
        }
        if isNext && c.rolled > 0 {
            Label("Inclui \(reais(c.rolled)) de fatura vencida em aberto", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.miss)
        }
        Section {
            ForEach(i.items.reversed()) { l in
                Button { sheet = .tx(l.tx.id) } label: {
                    TxRow(tx: l.tx, line: l, detail: dayShort(l.date) + (l.n > 1 ? ", parcela \(l.k) de \(l.n)" : ""), value: l.out)
                }
                .buttonStyle(.plain)
            }
            if i.items.isEmpty { Text("Nada lançado").foregroundStyle(.secondary) }
        } header: {
            HStack { Text("Fatura de \(monthLong(i.inv))"); Spacer(); Text(reais(i.total)).monospacedDigit() }.textCase(nil)
        }
        Section {
            LabeledContent("Dívida até a fatura aberta", value: reais(c.owed))
            LabeledContent("Parcelas depois dela", value: reais(c.future))
            if c.spare > 0 { LabeledContent("Separado a mais", value: reais(c.spare)) }
        }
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
    var body: some View {
        if let i = model.card(card)?.next {
            FormSheet(title: "Conferir fatura", enabled: total > 0, dirty: total != 0) {
                if total == i.total { model.toast = .init(text: "A fatura bate com o banco"); return }
                model.change("Ajuste criado") { $0.put(Tx(kind: .adjust, acc: card, v: total - i.total, date: model.today, desc: "Ajuste de conferência", inv: i.inv)) }
            } content: {
                Section { AmountField(title: "Total que aparece no banco", value: $total, large: true) } footer: {
                    Text("No app, a fatura que vence em \(dayShort(i.due)) soma \(reais(i.total)). Se for diferente, o melhor é achar o lançamento que falta. Ao salvar, crio um ajuste com a diferença, sem pote.")
                }
            }
        }
    }
}

struct RefinanceSheet: View {
    @Environment(AppModel.self) private var model
    var card: String
    @State private var value = 0
    @State private var count: Int?
    @State private var parcel = 0
    var body: some View {
        if let c = model.card(card) {
            FormSheet(title: "Parcelei a fatura", dirty: count != nil || parcel != 0) {
                try model.change("Fatura parcelada") { try $0.refinance(card: card, value: value, parcels: count ?? 0, parcel: parcel, status: c, today: model.today) }
            } content: {
                Section { AmountField(title: "Valor parcelado pelo banco", value: $value, large: true) }
                Section {
                    IntField(title: "Número de parcelas", value: $count)
                    AmountField(title: "Valor de cada parcela", value: $parcel)
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        let extra = min(48, max(0, count ?? 0)) * parcel - value
                        if extra > 0 { Hint("Você vai pagar \(reais(extra)) a mais de juros e encargos.", alert: true) }
                        Hint("Esse valor sai da fatura atual e as parcelas novas entram nas próximas.")
                    }
                }
            }
            .onAppear { value = c.toPay }
        }
    }
}
