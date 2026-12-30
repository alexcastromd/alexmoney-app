import AlexmoneyCore
import SwiftUI

/// Modo Envelopes: quanto ainda resta em cada um no mês.
struct EnvelopesView: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: Sheet?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if model.activeAccounts.isEmpty { FirstAccounts(sheet: $sheet) } else { content }
                }
                .padding(.bottom, 24)
            }
            .background(Color.page)
            .navigationTitle("Envelopes")
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
            .toolbar {
                if !model.activeAccounts.isEmpty {
                    if model.month >= model.now {
                        ToolbarItem(placement: .topBarLeading) { Button("Definir o mês", systemImage: "pencil") { sheet = .planEnvelopes } }
                    }
                    ToolbarItem(placement: .principal) { MonthButton(month: model.month) { m in withAnimation { model.month = m } } }
                    ToolbarItem(placement: .topBarTrailing) { Button("Novo envelope", systemImage: "plus") { sheet = .editPot(nil) } }
                }
            }
        }
        .sheets($sheet)
    }

    @ViewBuilder private var content: some View {
        let s = model.envelopeSummary(model.month)
        EnvelopeBand(summary: s, month: model.month)
        if s.total == 0 && model.month >= model.now {
            Button { sheet = .planEnvelopes } label: { Text("Definir o mês").frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent).controlSize(.large).padding(.horizontal, side).padding(.top, 20)
        }
        let mine = model.budget.catList.filter { (s.values[$0.id] ?? 0) > 0 }
        if !mine.isEmpty {
            SmallTitle(title: "Envelopes", total: "Resta")
            Card { ForEach(mine) { p in row(p.id, s) } }
        }
        let outside = s.spent.keys.filter { (s.values[$0] ?? 0) == 0 }.sorted { (s.spent[$0]!, $1) > (s.spent[$1]!, $0) }
        if !outside.isEmpty {
            SmallTitle(title: "Sem envelope", total: reais(s.outside))
            Card { ForEach(outside, id: \.self) { row($0, s) } }
        }
        Text("Todo gasto sai do envelope, também o do cartão. Pagar a fatura não conta de novo. Cada mês começa com os mesmos valores.")
            .font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner).padding(.top, 10)
    }

    private func row(_ key: String, _ s: EnvelopeSummary) -> some View {
        let value = s.values[key] ?? 0, spent = s.spent[key] ?? 0, left = s.remaining(key), coming = s.coming[key] ?? 0
        var detail = value == 0 ? "Gasto no mês" : left < 0 ? "Passou \(num(-left)) de \(num(value))" : "Gastou \(num(spent)) de \(num(value))"
        if coming > 0 { detail += " · vai cair \(num(coming))" }
        return Button { sheet = .envelope(key) } label: {
            Row(title: model.potName(key), detail: detail, value: num(value == 0 ? spent : left),
                valueColor: value > 0 && left < 0 ? .miss : .primary, detailColor: value > 0 && left < 0 ? .miss : .soft) {
                MiniEnvelope(color: value > 0 && left < 0 ? .miss : model.color(key))
            }
            .cardRow()
        }
        .buttonStyle(.plain)
    }
}

/// A faixa do topo do modo, igual no Início e nos Envelopes.
struct EnvelopeBand: View {
    var summary: EnvelopeSummary
    var month: String
    var body: some View {
        let s = summary
        Band {
            VStack(spacing: 2) {
                Text(s.total == 0 ? "Gastei em \(monthName(month))" : s.left < 0 ? "Passou do valor de \(monthName(month))" : "Ainda posso gastar em \(monthName(month))").font(.subheadline)
                Money(value: s.total == 0 ? s.spentTotal : abs(s.left))
                if s.total > 0 { Text("Gastei \(num(s.spentTotal)) de \(num(s.total))").font(.footnote).monospacedDigit() }
                if s.comingTotal > 0 { Text("Ainda vão cair \(num(s.comingTotal))").font(.footnote).monospacedDigit() }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }
    }
}

/// O envelope pequeno, na cor do pote.
struct MiniEnvelope: View {
    var color: Color
    @ScaledMetric private var width = 30.0
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: width * 0.16).fill(color.opacity(0.16))
            RoundedRectangle(cornerRadius: width * 0.16).stroke(color, lineWidth: 1.8)
            Path { p in
                p.move(to: CGPoint(x: 1, y: 2)); p.addLine(to: CGPoint(x: width / 2, y: width * 0.42)); p.addLine(to: CGPoint(x: width - 1, y: 2))
            }
            .stroke(color, lineWidth: 1.8)
        }
        .frame(width: width, height: width * 0.72)
        .accessibilityHidden(true)
    }
}

/// Um envelope: quanto resta e o que saiu dele no mês.
struct EnvelopeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var key: String
    @State private var sheet: Sheet?

    var body: some View {
        let s = model.envelopeSummary(model.month), value = s.values[key] ?? 0, spent = s.spent[key] ?? 0, left = s.remaining(key)
        let lines = model.budget.txList.reversed().filter(\.isPurchase).flatMap { t in
            Engine.expand(t, model.budget.accounts).filter { $0.month == model.month && $0.cat == key }
        }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Band {
                        VStack(spacing: 2) {
                            Text(value == 0 ? "Gasto no mês" : left < 0 ? "Passou" : "Resta").font(.subheadline)
                            Money(value: value == 0 ? spent : abs(left))
                            if value > 0 { Text("Gastou \(num(spent)) de \(num(value))").font(.footnote).monospacedDigit() }
                            if let c = s.coming[key], c > 0 { Text("Ainda vai cair \(num(c))").font(.footnote).monospacedDigit() }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    if model.month >= model.now && key != noCategory {
                        Button { sheet = .planEnvelopes } label: { Text("Mudar o valor").frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered).controlSize(.large).padding(.horizontal, side).padding(.top, 16)
                    }
                    SmallTitle(title: "Neste mês")
                    Card {
                        ForEach(lines) { l in
                            Button { sheet = .tx(l.tx.id) } label: {
                                TxRow(tx: l.tx, line: l, detail: dayShort(l.date) + (l.n > 1 ? ", parcela \(l.k) de \(l.n)" : ""), value: l.tx.kind == .refund ? abs(l.own) : -l.own).cardRow()
                            }
                            .buttonStyle(.plain)
                        }
                        if lines.isEmpty { Text("Nada lançado").foregroundStyle(Color.soft).cardRow() }
                    }
                }
                .padding(.bottom, 24)
            }
            .background(Color.page)
            .navigationTitle(model.potName(key))
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                if key != noCategory { ToolbarItem(placement: .primaryAction) { Button("Editar envelope", systemImage: "pencil") { sheet = .editPot(key) } } }
            }
            .sheets($sheet)
        }
    }
}

/// Quanto quero gastar no mês, dividido em envelopes.
struct EnvelopePlanSheet: View {
    @Environment(AppModel.self) private var model
    @State private var total = 0
    @State private var values: [String: Int] = [:]
    @State private var loaded: (total: Int, values: [String: Int])?
    @State private var suggested = false
    @State private var sheet: Sheet?
    @State private var month = ""

    var body: some View {
        let pots = model.pots.filter { $0.id != "par" && $0.id != model.budget.settings.taxCat }
        let divided = values.values.reduce(0, +), left = total - divided
        FormSheet(title: month.isEmpty ? "Definir o mês" : monthName(month).capitalizedFirst,
                  enabled: total > 0 || divided > 0,
                  dirty: loaded.map { $0.total != total || $0.values != values } ?? false) {
            let t = total > 0 ? total : divided, v = values
            model.change("Envelopes salvos") { $0.setEnvelopes(month, total: t, values: v) }
        } content: {
            Section {
                AmountPanel(title: "Quanto quero gastar no mês", value: $total,
                            note: total == 0 ? "" : left > 0 ? "Sem envelope: \(num(left))" : left < 0 ? "Os envelopes passam \(num(-left))" : "Tudo dividido")
            } footer: {
                Hint(suggested ? "Preenchi com as metas e o que você costuma gastar. Mude o que quiser." : "É um plano: o dinheiro não precisa estar na conta.")
            }
            if total < divided {
                Section { Button("Usar \(reais(divided)) como valor do mês") { hideKeyboard(); total = divided } }
            }
            Section("Dividir em envelopes") {
                ForEach(pots) { p in
                    HStack(spacing: 12) {
                        MiniEnvelope(color: model.color(p.id))
                        AmountField(title: p.name, value: Binding { values[p.id] ?? 0 } set: { values[p.id] = $0 == 0 ? nil : $0 })
                    }
                }
                Button("Novo envelope", systemImage: "plus") { sheet = .editPot(nil) }
            }
        }
        .sheets($sheet)
        .onAppear {
            if loaded != nil { return }
            month = max(model.month, model.now)
            var plan = Engine.envelopePlan(model.budget, month)
            let t = plan.removeValue(forKey: envelopeTotalKey)
            if t == nil && plan.isEmpty {
                plan = Engine.envelopeSuggestion(model.budget, month)
                suggested = !plan.isEmpty
            }
            values = plan
            total = t ?? plan.values.reduce(0, +)
            loaded = (total, values)
        }
    }
}
