import AlexmoneyCore
import SwiftUI

/// Registrar um gasto ou uma renda.
struct EntryView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.dismiss) private var dismiss
    @State private var kind = TxKind.expense
    @State private var value = ""
    @State private var desc = ""
    @State private var date = Date()
    @State private var account = ""
    @State private var pot = noCategory
    @State private var parcels = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Lançar").font(.headline)
            Form {
                Picker("Tipo", selection: $kind) { Text("Gasto").tag(TxKind.expense); Text("Renda").tag(TxKind.income) }.pickerStyle(.segmented)
                TextField("Valor", text: $value, prompt: Text("0,00"))
                TextField("Onde foi", text: $desc)
                DatePicker("Data", selection: $date, displayedComponents: .date)
                Picker("Conta", selection: $account) { ForEach(accounts) { Text($0.isCard ? "Cartão \($0.name)" : model.label($0)).tag($0.id) } }
                if kind == .expense {
                    Picker("Pote", selection: $pot) {
                        Text("Sem pote").tag(noCategory)
                        ForEach(model.pots) { Text($0.name).tag($0.id) }
                    }
                    if model.budget.isCard(account) { Stepper("Parcelas: \(parcels)", value: $parcels, in: 1...48) }
                }
            }
            HStack {
                Spacer()
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Salvar", action: save).keyboardShortcut(.defaultAction).disabled((Importer.money(value) ?? 0) <= 0 || account.isEmpty)
            }
        }
        .padding(20).frame(width: 380)
        .onAppear { account = accounts.first?.id ?? "" }
        .onChange(of: kind) { _ in if !accounts.contains(where: { $0.id == account }) { account = accounts.first?.id ?? "" } }
    }

    /// Renda não entra em cartão.
    private var accounts: [Account] { kind == .income ? model.cashAccounts : model.activeAccounts }

    private func save() {
        let expense = kind == .expense
        let t = Tx(kind: kind, acc: account, cat: expense ? pot : nil, v: Importer.money(value) ?? 0, date: Dates.from(date), desc: desc.trimmingCharacters(in: .whitespaces),
                   n: expense && model.budget.isCard(account) ? parcels : 1)
        if model.add(t) { dismiss() }
    }
}
