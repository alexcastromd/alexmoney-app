import AlexmoneyCore
import SwiftUI

struct AccountsView: View {
    @EnvironmentObject private var model: Model
    @Binding var entry: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                let w = model.wealth
                Band(main: Stat(title: "Saldo depois das faturas", value: w.net),
                     others: [Stat(title: "Em contas", value: w.cash), Stat(title: "Faturas atuais", value: w.bills), Stat(title: "Parcelas futuras", value: model.upcoming)]) {
                    Text("Contas").font(.system(size: 16, weight: .bold))
                } actions: {
                    Button("Lançar") { entry = true }.buttonStyle(BandButton())
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 12)], spacing: 12) {
                    ForEach(model.cashAccounts) { a in
                        tile(model.label(a), kind: "Conta", value: Engine.accountBalance(model.budget, a.id), note: "Saldo")
                    }
                    ForEach(model.activeCards) { c in
                        tile(c.card.name, kind: "Cartão", value: c.toPay, note: "Fatura atual · \(c.isOverdue ? "venceu" : "vence") \(dayShort(c.displayDue))")
                    }
                }
                recent
            }
            .padding(14)
        }
    }

    private func tile(_ name: String, kind: String, value: Int, note: String) -> some View {
        Card {
            bankColor(name).frame(height: 4)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    BankMark(name: name)
                    Text(name).fontWeight(.bold).lineLimit(1)
                    Spacer()
                    Text(kind).font(.system(size: 11)).foregroundStyle(Color.soft)
                }
                Text(num(value)).font(.system(size: 20, weight: .bold)).monospacedDigit().foregroundStyle(value < 0 ? Color.miss : Color.primary)
                Text(note).font(.system(size: 11)).foregroundStyle(Color.soft)
            }
            .padding(14)
        }
    }

    private var recent: some View {
        let list = Array(model.budget.txList.filter { $0.date <= model.today }.reversed().prefix(30))
        return Card {
            HStack {
                Text("Últimos lançamentos").frame(maxWidth: .infinity, alignment: .leading)
                Text("Data").frame(width: 70, alignment: .trailing)
                Text("Conta").frame(width: 130, alignment: .trailing)
                Text("Pote").frame(width: 130, alignment: .trailing)
                Text("Valor").frame(width: 100, alignment: .trailing)
            }
            .font(.system(size: 11)).foregroundStyle(Color.soft).padding(.horizontal, 14).padding(.vertical, 8)
            if list.isEmpty { Text("Nenhum lançamento").foregroundStyle(Color.soft).padding(14) }
            ForEach(list) { line($0) }
        }
    }

    private func line(_ t: Tx) -> some View {
        let out = t.kind == .expense || t.kind == .transfer
        let pot = t.isPurchase ? (t.isSplit ? "Dividido" : model.potName(t.cat)) : ""
        let fallback: String
        switch t.kind {
        case .income: fallback = "Renda"
        case .transfer: fallback = "Transferência para \(model.accountName(t.to))"
        case .refund: fallback = "Estorno"
        case .start: fallback = "Saldo inicial"
        case .adjust: fallback = "Ajuste"
        case .expense: fallback = "Gasto"
        }
        return HStack {
            Text(t.desc.isEmpty ? fallback : t.desc).fontWeight(.medium).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Text(dayShort(t.date)).frame(width: 70, alignment: .trailing)
            Text(model.accountName(t.acc)).lineLimit(1).frame(width: 130, alignment: .trailing)
            Text(pot).lineLimit(1).frame(width: 130, alignment: .trailing)
            Text(num(out ? -t.v : t.v)).fontWeight(.semibold).frame(width: 100, alignment: .trailing)
        }
        .monospacedDigit().padding(.horizontal, 14).padding(.vertical, 7)
        .overlay(alignment: .top) { Color.line.frame(height: 1) }
    }
}
