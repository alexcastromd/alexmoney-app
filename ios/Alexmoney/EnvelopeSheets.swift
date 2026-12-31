// [Modo Envelopes] Folhas de detalhe de um envelope (`EnvelopeSheet`) e de definição do plano mensal (`EnvelopePlanSheet`).
// Espelho equivalente a `PotSheet` e `DistributeSheet` no Modo Potes.
import AlexmoneyCore
import SwiftUI

/// Um envelope: quanto resta, edição rápida do limite, histórico de 6 meses, agendados e gastos do mês.
struct EnvelopeSheet: View {
    @Environment(AppModel.self) private var model
    var key: String

    var body: some View {
        let initial = model.envelopeSummary(model.month).values[key] ?? 0
        EnvelopeEditor(key: key, savedLimit: initial)
    }
}

private struct EnvelopeEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let key: String
    let savedLimit: Int
    @State private var limit: Int
    @State private var sheet: Sheet?
    // Dados derivados guardados em estado para não re-varrer todos os lançamentos a cada toque no Stepper.
    @State private var history: [EnvelopeHistoryPoint] = []
    @State private var avg3m = 0
    @State private var lastSpent = 0
    @State private var committed = 0
    @State private var upcomingItems: [ComingItem] = []

    init(key: String, savedLimit: Int) {
        self.key = key
        self.savedLimit = savedLimit
        self.limit = savedLimit
    }

    var body: some View {
        let m = model.month
        let s = model.envelopeSummary(m)
        let pot = model.budget.cats[key]
        let carry = s.carry[key] ?? 0
        let rolloverOn = model.budget.envelopeRollovers[key]?.enabled == true
        let availLimit = carry + limit
        let spent = s.spent[key] ?? 0
        let coming = s.coming[key] ?? 0
        let left = availLimit - spent
        let projected = availLimit - spent - coming
        let over = availLimit > 0 && left < 0
        let canEdit = m >= model.now && key != noCategory
        let lines = model.budget.txList.reversed().filter(\.isPurchase).flatMap { t in
            Engine.expand(t, model.budget.accounts).filter {
                Engine.envelopeMonth(of: $0, accounts: model.budget.accounts) == m && $0.cat == key && !($0.n > 1 && Importer.isRefinanced(t.desc))
            }
        }
        let dirty = canEdit && limit != savedLimit
        let newDivided = s.divided - savedLimit + limit
        let excessOverTotal = s.total > 0 ? max(0, newDivided - s.total) : 0

        FormSheet(
            title: model.potName(key),
            confirm: dirty ? "Salvar limite" : nil,
            enabled: dirty,
            dirty: dirty
        ) {
            model.change("\(model.potName(key)): \(limit > 0 ? reais(limit) : "sem limite")") {
                $0.updateEnvelope(m, key, limit)
            }
        } content: {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 18) {
                        MiniEnvelope(color: over ? .miss : model.color(key), width: 64)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(availLimit == 0 ? "Gasto no mês" : over ? "Passou" : m < model.now ? "Sobrou" : "Resta")
                                .font(.subheadline)
                                .foregroundStyle(over ? Color.miss : Color.soft)
                            Text(reais(availLimit == 0 ? spent : abs(left)))
                                .font(.title.weight(.bold))
                                .lineLimit(1).minimumScaleFactor(0.5)
                                .foregroundStyle(over ? Color.miss : Color.primary)
                                .contentTransition(.numericText(value: Double(availLimit == 0 ? spent : left)))
                            if availLimit > 0 {
                                Text("Gastou \(num(spent)) de \(num(availLimit))").font(.subheadline).foregroundStyle(Color.soft)
                            }
                            if carry > 0 {
                                Text("Inclui \(reais(carry)) acumulados de meses anteriores").font(.footnote).foregroundStyle(Color.good)
                            }
                            if coming > 0 {
                                let projText = projected < 0 ? " · passa \(num(-projected))" : " · sobram \(num(projected))"
                                Text("Ainda vai cair \(num(coming))" + (availLimit > 0 ? projText : ""))
                                    .font(.footnote)
                                    .foregroundStyle(availLimit > 0 && projected < 0 ? Color.miss : Color.soft)
                            }
                        }
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if availLimit > 0 {
                        EnvelopeBar(spent: spent, coming: coming, limit: availLimit, color: over ? .miss : model.color(key), height: 8)
                    }
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))

            if canEdit {
                Section {
                    HStack(spacing: 12) {
                        AmountField(title: "Limite em \(monthName(m))", value: $limit)
                        Stepper("Limite, de 10 em 10 reais", value: Binding { max(0, limit) } set: { limit = max(0, $0) }, step: 1_000).labelsHidden()
                    }
                    if avg3m > 0 || lastSpent > 0 || committed > 0 || limit > 0 {
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                if avg3m > 0 { chip("Média 3m \(num(avg3m))", avg3m) }
                                if lastSpent > 0 { chip("Mês passado \(num(lastSpent))", lastSpent) }
                                if committed > 0 { chip("Comprometido \(num(committed))", committed) }
                                if limit > 0 { chip("Sem limite", 0) }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if excessOverTotal > 0 {
                            Hint("Com esse valor, os envelopes passam \(reais(excessOverTotal)) do valor do mês.", alert: true)
                        }
                        Hint(s.isInherited
                             ? "Mês repetindo o plano de \(monthName(s.planMonth ?? m)). Salvar aqui cria um plano próprio de \(monthName(m)) em diante."
                             : "Mudar o limite vale para \(monthName(m)) e para os próximos meses sem plano próprio.")
                    }
                }

                Section {
                    Picker("Virada do mês", selection: Binding { rolloverOn } set: { on in
                        model.change(on ? "Acumula no próximo mês" : "Zera todo mês") {
                            $0.setEnvelopeRollover(key, enabled: on, since: model.now)
                        }
                    }) {
                        Text("Zera todo mês").tag(false)
                        Text("Acumula no próximo mês").tag(true)
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(rolloverOn
                         ? "Sobras positivas acumulam a partir de \(monthName(model.budget.envelopeRollovers[key]?.since ?? model.now)). Ideal para IPVA, saúde ou manutenção."
                         : "No dia 1º o envelope recomeça do limite cheio. Ideal para mercado, transporte e dia a dia.")
                }
            }

            if !upcomingItems.isEmpty {
                Section("Ainda vão cair") {
                    ForEach(upcomingItems) { item in
                        Button {
                            if let recId = item.recId { sheet = .recurring(recId) }
                            else if let loanId = item.loanId { sheet = .loan(loanId) }
                        } label: {
                            Row(title: item.name, detail: dayShort(item.date), value: num(item.value)) {
                                Seal(symbol: item.loanId != nil ? "banknote.fill" : "calendar", color: model.color(key))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            let activeHist = history.filter { $0.month <= model.now && ($0.spent > 0 || $0.limit > 0) }
            if !activeHist.isEmpty {
                let monthsWithLimit = activeHist.filter { $0.limit > 0 }
                let withinCount = monthsWithLimit.filter { $0.spent <= $0.limit }.count
                let avgHist = activeHist.reduce(0) { $0 + $1.spent } / max(1, activeHist.count)
                Section("Últimos 6 meses") {
                    LabeledContent("Média mensal gasta", value: reais(avgHist))
                    if !monthsWithLimit.isEmpty {
                        LabeledContent("Dentro do limite", value: "\(withinCount) de \(monthsWithLimit.count) \(monthsWithLimit.count == 1 ? "mês" : "meses")")
                    }
                }
            }

            if let note = pot?.note, !note.isEmpty {
                Section("Anotação") { Text(note) }
            }

            Section("Neste mês") {
                ForEach(lines) { l in
                    Button { sheet = .tx(l.tx.id) } label: {
                        TxRow(
                            tx: l.tx,
                            line: l,
                            detail: "\(dayShort(l.date)), \(model.accountName(l.tx.acc))" + (l.n > 1 ? ", parcela \(l.k) de \(l.n)" : ""),
                            value: l.tx.kind == .refund ? abs(l.own) : -l.own
                        )
                    }
                    .buttonStyle(.plain)
                }
                if lines.isEmpty { Text("Nada lançado").foregroundStyle(Color.soft) }
            }

            if let pot {
                Section {
                    Button(pot.pinned ? "Tirar do Início" : "Fixar no Início", systemImage: pot.pinned ? "pin.slash" : "pin") {
                        model.pin(key, !pot.pinned)
                    }
                    .disabled(dirty)
                    Button("Editar envelope", systemImage: "pencil") { sheet = .editPot(key) }
                }
            }
        }
        .overlay(alignment: .bottom) { ToastView(inset: 96) }
        .sheets($sheet)
        .onAppear { reloadStats(for: m) }
        .onChange(of: model.budget) { _, _ in reloadStats(for: model.month) }
        .onChange(of: model.month) { _, newMonth in reloadStats(for: newMonth) }
        .onChange(of: savedLimit) { _, v in limit = v }
        .onChange(of: model.budget.cats[key] == nil && key != noCategory) { _, gone in if gone { dismiss() } }
    }

    private func reloadStats(for m: String) {
        history = Engine.envelopeHistory(model.budget, key: key, until: m, count: 6)
        avg3m = Engine.envelopeAverage(model.budget, key: key, before: m, months: 3)
        lastSpent = Engine.envelopeSpent(model.budget, Dates.add(m, -1))[key] ?? 0
        committed = Engine.envelopeCommitted(model.budget, m, today: model.today)[key] ?? 0
        upcomingItems = comingItems(in: m)
    }

    private func chip(_ title: String, _ value: Int) -> some View {
        Button(title) { withAnimation { limit = value } }.buttonStyle(.bordered).font(.footnote)
    }

    private struct ComingItem: Identifiable {
        var id: String
        var name: String
        var date: String
        var value: Int
        var recId: String? = nil
        var loanId: String? = nil
    }

    private func comingItems(in month: String) -> [ComingItem] {
        if month < model.now { return [] }
        var out: [ComingItem] = []
        for s in Engine.scheduled(model.budget, in: month) where s.rec.tx.kind == .expense {
            if month == model.now && s.date < model.today && !s.rec.ask { continue }
            var tx = s.rec.tx
            tx.date = s.date
            let matched = Engine.expand(tx, model.budget.accounts)
                .filter { Engine.envelopeMonth(of: $0, accounts: model.budget.accounts) == month && $0.cat == key }
                .reduce(0) { $0 + $1.own }
            guard matched > 0 else { continue }
            let name = s.rec.tx.desc.isEmpty ? model.potName(key) : s.rec.tx.desc
            out.append(ComingItem(id: s.id, name: name, date: s.date, value: matched, recId: s.rec.id))
        }
        let scheduledCats = Set(model.budget.recs.values.filter { $0.tx.kind == .expense && !model.budget.isCard($0.tx.acc) }.compactMap(\.tx.cat))
        for l in model.budget.loanList where l.cat == key && !scheduledCats.contains(l.cat) {
            let status = Engine.loanStatus(model.budget, l)
            if status.left <= 0 || Engine.loanPaidThisMonth(model.budget, l, month: month) { continue }
            let paidNow = Engine.loanPaidThisMonth(model.budget, l, month: model.now)
            let offset = Dates.diff(model.now, month) - (paidNow ? 1 : 0)
            if offset >= 0 && offset < status.left {
                let d = Dates.businessDay(Dates.dayIn(month, l.day))
                out.append(ComingItem(id: "loan:\(l.id)", name: l.name, date: d, value: l.parcel, loanId: l.id))
            }
        }
        return out.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }
}

/// Quanto quero gastar no mês, dividido em envelopes por grupo, com presets rápidos.
struct EnvelopePlanSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var total = 0
    @State private var values: [String: Int] = [:]
    @State private var incomeFloor = 0
    @State private var loaded: (total: Int, values: [String: Int], floor: Int)?
    @State private var suggested = false
    @State private var sheet: Sheet?
    @State private var month = ""
    @State private var lastSpentByPot: [String: Int] = [:]
    @State private var committedByPot: [String: Int] = [:]
    @State private var canResetInherited = false
    @State private var hasOlderPlan = false
    @State private var knownCatIds: Set<String> = []

    private static let presets: [(EnvelopePlanPreset, String)] = [
        (.suggested, "Sugestão do app"),
        (.lastSpent, "Gasto do mês passado"),
        (.avg3m, "Média de 3 meses"),
        (.committed, "Já comprometido no mês"),
        (.zero, "Zerar envelopes"),
    ]

    var body: some View {
        let pots = model.pots.filter { $0.id != "par" && $0.id != model.budget.settings.taxCat }
        let grouped = model.budget.groupList
            .map { g in (name: g, pots: pots.filter { $0.group == g }) }
            .filter { !$0.pots.isEmpty }
        let divided = values.values.reduce(0, +)
        let left = total - divided
        let activeMonth = month.isEmpty ? max(model.month, model.now) : month
        let br = model.envelopeBridge(activeMonth)
        // Evita salvar um dicionário vazio sobre um plano herdado (o que faria o mês anterior voltar silenciosamente).
        let canSave = (total > 0 || divided > 0) || (!hasOlderPlan && (loaded?.total ?? 0) > 0)

        FormSheet(
            title: month.isEmpty ? "Definir o mês" : monthName(month).capitalizedFirst,
            enabled: canSave,
            dirty: loaded.map { $0.total != total || $0.values != values || $0.floor != incomeFloor } ?? false
        ) {
            let t = total > 0 ? total : divided
            let v = values
            let fl = incomeFloor
            model.change("Envelopes salvos") {
                $0.setEnvelopes(month, total: t, values: v)
                $0.settings.incomeFloor = fl > 0 ? fl : nil
            }
        } content: {
            Section {
                AmountPanel(
                    title: "Quanto quero gastar no mês",
                    value: $total,
                    note: total == 0 ? "" : left > 0 ? "Sem envelope: \(num(left))" : left < 0 ? "Os envelopes passam \(num(-left))" : "Tudo dividido"
                )
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if br.maxSafeCap > 0 && total > br.maxSafeCap {
                        Hint("Passa \(reais(total - br.maxSafeCap)) do máximo seguro do mês (\(reais(br.maxSafeCap))).", alert: true)
                    } else if br.maxSafeCap > 0 {
                        Hint("Máximo seguro do mês: \(reais(br.maxSafeCap))" + (br.floor.total > 0 ? " · Já comprometido: \(reais(br.floor.total))" : ""))
                    }
                    if hasOlderPlan && total == 0 && divided == 0 {
                        Hint("Para voltar ao plano anterior, toque em Repetir o plano anterior.")
                    }
                    Hint(suggested
                         ? "Preenchi com seus compromissos e o que você costuma gastar. Mude o que quiser."
                         : "É um plano: o dinheiro não precisa estar na conta.")
                }
            }

            Section {
                if br.maxSafeCap > 0 && total > br.maxSafeCap {
                    Button("Usar máximo do mês (\(reais(br.maxSafeCap)))") { hideKeyboard(); total = br.maxSafeCap }
                }
                Menu {
                    ForEach(Self.presets, id: \.0) { preset, title in
                        Button(title) { apply(preset) }
                    }
                } label: {
                    Label("Preencher com sugestão", systemImage: "sparkles")
                }
                if total < divided {
                    Button("Usar \(reais(divided)) como valor do mês") { hideKeyboard(); total = divided }
                }
                if canResetInherited {
                    Button("Repetir o plano anterior", role: .destructive) {
                        model.change("Voltando ao plano anterior") { $0.resetEnvelopesToInherited(month) }
                        dismiss()
                    }
                }
            }

            Section {
                AmountField(title: "Piso de renda mensal (opcional)", symbol: "arrow.down.to.line", value: $incomeFloor)
            } footer: {
                Text("Se sua renda varia mês a mês, informe o mínimo garantido para ancorar o teto sem contar com meses fora da curva.")
            }

            ForEach(grouped, id: \.name) { g in
                Section(g.name) {
                    ForEach(g.pots) { p in
                        let hint = referenceHint(for: p.id)
                        HStack(spacing: 12) {
                            MiniEnvelope(color: model.color(p.id))
                            VStack(alignment: .leading, spacing: 2) {
                                AmountField(
                                    title: p.name,
                                    value: Binding { values[p.id] ?? 0 } set: { values[p.id] = $0 == 0 ? nil : $0 }
                                )
                                if let hint {
                                    Text(hint).font(.caption).foregroundStyle(Color.soft).monospacedDigit()
                                }
                            }
                        }
                    }
                }
            }

            Section {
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
            incomeFloor = model.budget.settings.incomeFloor ?? 0
            loaded = (total, values, incomeFloor)
            lastSpentByPot = Engine.envelopeSpent(model.budget, Dates.add(month, -1))
            committedByPot = Engine.envelopeCommitted(model.budget, month, today: model.today)
            let hasOwn = model.budget.envelopes[month] != nil
            hasOlderPlan = model.budget.envelopes.keys.contains { $0 < month }
            canResetInherited = hasOwn && hasOlderPlan
            knownCatIds = Set(model.budget.cats.keys)
        }
        .onChange(of: sheet) { old, new in
            // Ao voltar de "Novo envelope", traz o limite recém-criado para não sobrescrevê-lo ao salvar o mês.
            if old == .editPot(nil) && new == nil && !month.isEmpty {
                let currentIds = Set(model.budget.cats.keys)
                let added = currentIds.subtracting(knownCatIds)
                if !added.isEmpty {
                    let envMap = model.budget.envelopes[month] ?? [:]
                    for id in added {
                        if let v = envMap[id], v > 0 {
                            values[id] = v
                            total = max(total, values.values.reduce(0, +))
                        }
                    }
                    knownCatIds = currentIds
                }
            }
        }
    }

    private func apply(_ preset: EnvelopePlanPreset) {
        hideKeyboard()
        let result = Engine.envelopePreset(model.budget, month, preset, today: model.today)
        withAnimation {
            values = result.values
            total = result.total
            suggested = preset == .suggested
        }
    }

    private func referenceHint(for id: String) -> String? {
        var parts: [String] = []
        if let last = lastSpentByPot[id], last > 0 { parts.append("Mês passado: \(num(last))") }
        if let comm = committedByPot[id], comm > 0 { parts.append("Comprometido: \(num(comm))") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Diagnóstico inicial não-destrutivo com 4 números: apenas sugere o modo ideal sem alterar configurações sozinho.
struct DiagnosticSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var cashToday = 0
    @State private var monthlyIncome = 0
    @State private var fixedCashBills = 0
    @State private var invoicesAndParcels = 0
    @State private var loaded = false

    var body: some View {
        let result = Engine.diagnoseMode(ModeDiagnosticInput(
            cashToday: cashToday,
            monthlyIncome: monthlyIncome,
            fixedCashBills: fixedCashBills,
            invoicesAndParcels: invoicesAndParcels
        ))
        let hasInput = cashToday != 0 || monthlyIncome > 0 || fixedCashBills > 0 || invoicesAndParcels > 0

        NavigationStack {
            Form {
                Section {
                    AmountField(title: "Nas contas hoje", symbol: "building.columns", value: $cashToday)
                    AmountField(title: "Renda mensal líquida", symbol: "arrow.down.left", value: $monthlyIncome)
                    AmountField(title: "Fixos pagos em conta", symbol: "calendar", value: $fixedCashBills)
                    AmountField(title: "Fatura + parcelas do mês", symbol: "creditcard", value: $invoicesAndParcels)
                } header: {
                    Text("Seus 4 números do mês")
                } footer: {
                    Text("Nada é salvo nem alterado automaticamente. Serve apenas para indicar qual modo se encaixa melhor hoje.")
                }

                if hasInput {
                    Section("Sugestão para o seu momento") {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(result.title, systemImage: result.suggested == .potsOrEnvelopes ? "checkmark.circle.fill" : "envelope.fill")
                                .font(.headline)
                                .foregroundStyle(result.suggested == .envelopesContainment ? Color.miss : Color.brand)
                            Text(result.detail).font(.subheadline).foregroundStyle(Color.soft)
                            LabeledContent("Sobra após faturas e fixos") {
                                Text(reais(result.postInvoiceSurplus))
                                    .fontWeight(.semibold).monospacedDigit()
                                    .foregroundStyle(result.postInvoiceSurplus < 0 ? Color.miss : Color.good)
                            }
                            .font(.subheadline)
                            .padding(.top, 4)
                        }
                        .padding(.vertical, 4)

                        if result.suggested == .potsOrEnvelopes {
                            Button("Usar Modo Potes") { model.mode = .pots; dismiss() }
                            Button("Usar Modo Envelopes") { model.mode = .envelopes; dismiss() }
                        } else {
                            Button("Usar Modo Envelopes") { model.mode = .envelopes; dismiss() }
                            Button("Continuar no Modo Potes") { model.mode = .pots; dismiss() }
                                .foregroundStyle(Color.soft)
                        }
                    }
                }
            }
            .pageBackground()
            .navigationTitle("Qual modo escolher?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if !model.budget.isEmpty {
                    let pre = Engine.prefillDiagnostic(model.budget, model.calc, today: model.today)
                    cashToday = max(0, pre.cashToday)
                    monthlyIncome = pre.monthlyIncome
                    fixedCashBills = pre.fixedCashBills
                    invoicesAndParcels = pre.invoicesAndParcels
                }
            }
        }
    }
}

/// Antecipação de parcelas futuras no cartão com desconto opcional (sem inflar renda).
struct AnticipateSheet: View {
    @Environment(AppModel.self) private var model
    var txId: String
    @State private var fromParcel = 2
    @State private var discount = 0
    @State private var loaded = false

    var body: some View {
        if let tx = model.budget.tx[txId], let card = model.budget.accounts[tx.acc], card.isCard, tx.n > 1 {
            let lines = Engine.expand(tx, model.budget.accounts)
            let gross = lines.filter { $0.k >= fromParcel }.reduce(0) { $0 + $1.out }
            let net = max(0, gross - discount)
            let targetInv = Engine.invoiceOf(card, model.today)

            FormSheet(title: "Antecipar parcelas", confirm: "Antecipar", enabled: gross > 0 && discount <= gross, dirty: true) {
                try model.change("Parcelas antecipadas") {
                    try $0.anticipateInstallments(txId: txId, fromParcel: fromParcel, discount: discount, targetInvoice: targetInv, today: model.today)
                }
            } content: {
                Section {
                    TotalPanel(
                        title: "Entra na fatura de \(monthName(targetInv))",
                        value: net,
                        note: discount > 0 ? "Original \(reais(gross)) · desconto \(reais(discount))" : "Parcelas \(fromParcel) a \(tx.n) de \(tx.desc.isEmpty ? "compra" : tx.desc)"
                    )
                }
                Section {
                    Picker("Antecipar a partir da parcela", selection: $fromParcel) {
                        ForEach(tx.first...tx.n, id: \.self) { k in
                            Text("Parcela \(k) de \(tx.n)").tag(k)
                        }
                    }
                    AmountField(title: "Desconto do banco (opcional)", symbol: "tag", value: $discount)
                } footer: {
                    Text("As parcelas futuras são encerradas e o valor líquido entra na fatura aberta atual, sem aumentar artificialmente sua renda.")
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                let nextFuture = lines.first { ( $0.inv ?? targetInv ) > targetInv }?.k
                fromParcel = nextFuture ?? min(tx.n, tx.first + 1)
            }
        }
    }
}
