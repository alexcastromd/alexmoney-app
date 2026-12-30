// [Modo Potes: PotSheet, CoverSheet, DistributeSheet, IncomePlanSheet] | [Compartilhado: PotForm (se adapta a `AppMode`)]
import AlexmoneyCore
import SwiftUI

/// O pote por dentro: quanto tem, a meta, o que foi gasto e quanto distribuir.
struct PotSheet: View {
    @Environment(AppModel.self) private var model
    var key: String
    var body: some View { PotEditor(key: key, assigned: model.envelope(key).assigned) }
}

private struct PotEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let key: String
    let saved: Int
    @State private var assigned: Int
    @State private var moving = 0
    @State private var target = ""
    @State private var nested: Sheet?
    @State private var lines: [Line] = []

    init(key: String, assigned: Int) {
        self.key = key
        self.saved = assigned
        self.assigned = assigned
    }

    var body: some View {
        let m = model.month, env = model.envelope(key), card = cardId(key), pot = model.budget.cats[key], status = card.flatMap { m == model.now ? model.card($0) : nil }
        let base = env.carry + (card != nil ? env.funded : env.inflow), spent = max(0, env.spent)
        let goal = card != nil ? status.map { $0.toPay + spent } ?? 0 : pot?.target?.cap ?? pot?.target?.v ?? 0
        let need = card != nil ? status?.missing ?? 0 : pot.map { model.need($0).need } ?? 0
        let lack = max(0, -env.avail), avail = base + assigned - env.spent, free = model.free - (assigned - saved), left = need - (assigned - saved)
        let cardSpent = env.cardOut.reduce(0) { $0 + max(0, $1.v) }
        let previewOverCard = card == nil ? min(max(0, -avail), cardSpent) : 0
        let previewOverCash = card == nil ? max(0, -avail) - previewOverCard : max(0, -avail)
        let pending = assigned != saved                // mover ou adiar agora descartaria o valor digitado
        let hole = card != nil ? need : lack, used = pot.map { model.need($0).used } ?? 0

        FormSheet(title: model.potName(key), enabled: assigned != saved, dirty: assigned != saved) {
            model.change("\(model.potName(key)): \(reais(assigned))") { $0.assign(m, key, assigned) }
        } content: {
            Section {
                HStack(alignment: .bottom, spacing: 24) {
                    Jar(level: Double(avail) / Double(max(goal, base + assigned, 1)), color: model.color(key), over: previewOverCash > 0, symbol: model.symbol(key), width: 112, moving: true)
                    VStack(alignment: .leading, spacing: 2) {
                        if previewOverCash > 0 {
                            Text("Faltam").foregroundStyle(Color.miss)
                            Text(reais(previewOverCash)).font(.title.weight(.bold)).lineLimit(1).minimumScaleFactor(0.5)
                                .foregroundStyle(Color.miss).contentTransition(.numericText(value: Double(avail)))
                            if previewOverCard > 0 {
                                Text("\(reais(previewOverCard)) no cartão, já está na fatura").font(.footnote).foregroundStyle(Color.soft)
                            }
                        } else if previewOverCard > 0 {
                            Text("No cartão, já está na fatura").foregroundStyle(Color.soft)
                            Text(reais(previewOverCard)).font(.title.weight(.bold)).lineLimit(1).minimumScaleFactor(0.5)
                                .foregroundStyle(Color.primary).contentTransition(.numericText(value: Double(avail)))
                        } else {
                            Text(card != nil ? "Separado" : "Disponível").foregroundStyle(Color.soft)
                            Text(reais(abs(avail))).font(.title.weight(.bold)).lineLimit(1).minimumScaleFactor(0.5)
                                .foregroundStyle(Color.primary).contentTransition(.numericText(value: Double(avail)))
                        }
                        Group {
                            Text(goal > 0 ? "\(card != nil ? "Fatura" : "Meta"): \(reais(goal))" : "Sem meta")
                            if card == nil && env.spent > 0 && base + assigned > 0 { Text("Gastou \(num(env.spent)) de \(num(base + assigned))") } else { Text("\(card != nil ? "Pago" : "Gasto no mês"): \(num(env.spent))") }
                            if base != 0 { Text("Veio de antes: \(num(base))") }
                        }
                        .font(.subheadline).foregroundStyle(Color.soft)
                    }
                    .monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
            Section {
                HStack(spacing: 12) {
                    AmountField(title: "Distribuído", value: $assigned)
                    Stepper("Distribuído, de 10 em 10 reais", value: $assigned, step: 1_000).labelsHidden()
                }
                level(top: max(card != nil ? goal : pot?.target?.v ?? 0, saved + need, saved) + 50_000)
                if card != nil || pot?.target != nil {
                    if left > 0 { Button("Completar \(card != nil ? "a fatura" : "a meta") com \(num(left))") { withAnimation { assigned = saved + need } } }
                } else if min(left, free) > 0 {         // sem meta, só o que gastou a mais, até onde o livre alcança
                    Button("Cobrir com o dinheiro livre: \(num(min(left, free)))") { withAnimation { assigned += min(left, free) } }
                }
                if hole > 0 { Button("Cobrir com outro pote") { nested = .cover(key) }.disabled(pending) }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if free < 0 { Hint("Passa do dinheiro livre em \(reais(-free)).", alert: true) } else { Hint("Continuam livres \(reais(free)) em \(monthName(m)).") }
                    if card == nil {
                        if previewOverCash > 0 { Hint("Faltam \(reais(previewOverCash)). Se não cobrir, sai do dinheiro do mês que vem.", alert: true) }
                        if previewOverCard > 0 { Hint("\(reais(previewOverCard)) no cartão, já está na fatura.", alert: false) }
                    }
                }
            }

            if used > 0 {
                Section {
                    Button("Repor o que saiu") {
                        model.change("A meta voltou a pedir o que saiu") { $0.cats[key]?.target?.bal = true }
                        dismiss()
                    }
                    .disabled(pending)
                } footer: { Hint("Já saíram \(reais(used)) do que você juntou para esta meta. Se não foi para ela, peça esse valor de novo.") }
            }

            if env.avail > 0 {
                Section("Passar para outro pote") {
                    AmountField(title: "Valor", value: $moving)
                    Picker("Para", selection: $target) {
                        Text("Escolha").tag("")
                        ForEach(model.pots.filter { $0.id != key }) { Text($0.name).tag($0.id) }
                        ForEach(model.activeCards.filter { cardKey($0.id) != key }) { Text("Fatura \($0.card.name)").tag(cardKey($0.id)) }
                    }
                    Button("Mover") {
                        model.change("Movido") { $0.add([Allocation(key, -moving), Allocation(target, moving)], in: m) }
                        dismiss()
                    }
                    .disabled(pending || moving <= 0 || moving > env.avail || target.isEmpty)
                    if pending { Hint("Salve o valor distribuído antes de mover.") }
                    if moving > env.avail { Hint("Este pote só tem \(reais(env.avail)).", alert: true) }
                }
            }
            if let note = pot?.note, !note.isEmpty { Section("Anotação") { Text(note) } }

            if !lines.isEmpty {
                Section("Gastos do mês") {
                    ForEach(lines) { l in
                        Button { nested = .tx(l.tx.id) } label: {
                            TxRow(tx: l.tx, line: l, detail: "\(dayShort(l.date)), \(model.accountName(l.tx.acc))" + (l.n > 1 ? ", parcela \(l.k) de \(l.n)" : ""), value: -l.own)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if let pot {
                Section {
                    if pot.target != nil {
                        let on = pot.snooze == m
                        Button(on ? "Retomar meta" : "Adiar meta neste mês", systemImage: on ? "play" : "moon.zzz") {
                            model.change(on ? "Meta retomada" : "Meta adiada neste mês") { $0.cats[key]?.snooze = on ? nil : m }
                            dismiss()
                        }
                        .disabled(pending)
                    }
                    Button(pot.pinned ? "Tirar do Início" : "Fixar no Início", systemImage: pot.pinned ? "pin.slash" : "pin") { model.pin(key, !pot.pinned) }
                        .disabled(pending)
                    Button("Editar pote", systemImage: "pencil") { nested = .editPot(key) }
                }
            }
        }
        .overlay(alignment: .bottom) { ToastView(inset: 96) }
        .sheets($nested)
        .onAppear { refreshLines() }
        .onChange(of: model.budget.tx) { refreshLines() }
        .onChange(of: model.budget.accounts) { refreshLines() }
        .onChange(of: model.month) { refreshLines() }
        .onChange(of: saved) { _, v in assigned = v }          // cobriu, moveu ou desfez
        .onChange(of: model.budget.cats[key] == nil && card == nil) { _, gone in if gone { dismiss() } }
    }

    private func refreshLines() {
        guard cardId(key) == nil else { lines = []; return }
        let m = model.month
        lines = model.budget.txList.filter(\.isPurchase).flatMap { Engine.expand($0, model.budget.accounts) }.filter { $0.month == m && $0.cat == key }
    }

    /// Arrastar anda de 10 em 10 reais; o valor exato se digita no campo.
    private func level(top: Int) -> some View {
        let low = min(0, saved, assigned), high = max(top, assigned)
        return Slider(value: Binding { Double(assigned) } set: { assigned = min(high, max(low, Int(($0 / 1_000).rounded()) * 1_000)) }, in: Double(low)...Double(high)) {
            Text("Distribuído")
        } minimumValueLabel: { Text(num(low)) } maximumValueLabel: { Text(num(high)) }
            .font(.footnote).foregroundStyle(Color.soft).monospacedDigit()
            .accessibilityValue(reais(assigned))
            .sensoryFeedback(.selection, trigger: assigned)
    }
}

// ---------- criar e editar ----------
struct PotForm: View {
    @Environment(AppModel.self) private var model
    var id: String?
    var body: some View {
        let new = Pot(name: "", group: model.budget.groupList.first ?? "Geral")
        let targetMonth = max(model.month, model.now)
        let currentEnvLimit = id.flatMap { model.envelopeSummary(targetMonth).values[$0] } ?? 0
        PotFormFields(
            id: id,
            initial: id.flatMap { model.budget.cats[$0] } ?? new,
            now: model.now,
            envelopesMode: model.envelopesMode,
            targetMonth: targetMonth,
            initialEnvLimit: currentEnvLimit
        )
    }
}

private struct PotFormFields: View {
    @Environment(AppModel.self) private var model
    let id: String?
    let initial: Pot
    let envelopesMode: Bool
    let targetMonth: String
    let initialEnvLimit: Int
    @State private var p: Pot
    @State private var envLimit: Int
    @State private var kind: GoalKind?
    @State private var value: Int
    @State private var by: String
    @State private var yearly: Bool
    @State private var refill: Bool
    @State private var capped: Bool
    @State private var cap: Int
    @State private var newGroup = ""
    @State private var addingGroup = false
    @State private var removeError: String?
    @State private var monthOptions: [MonthOption] = []
    @State private var monthRangeKey = ""
    @State private var usualCost = 0
    @Environment(\.dismiss) private var dismiss
    private let startBy: String

    private struct MonthOption: Identifiable { var id: String { month }; var month: String; var label: String }

    init(id: String?, initial: Pot, now: String, envelopesMode: Bool = false, targetMonth: String = "", initialEnvLimit: Int = 0) {
        self.id = id
        self.initial = initial
        self.envelopesMode = envelopesMode
        self.targetMonth = targetMonth.isEmpty ? now : targetMonth
        self.initialEnvLimit = initialEnvLimit
        self.p = initial
        self.envLimit = initialEnvLimit
        self.kind = initial.target?.t
        self.value = initial.target?.v ?? 0
        let by = initial.target?.by ?? Dates.add(now, 6)
        self.startBy = by
        self.by = by
        self.yearly = initial.target?.rep != nil
        self.refill = initial.target?.bal ?? false
        self.capped = initial.target?.cap != nil
        self.cap = initial.target?.cap ?? 0
    }

    private var word: String { envelopesMode ? "envelope" : "pote" }
    private var isDirty: Bool {
        if envelopesMode {
            return p != initial || envLimit != initialEnvLimit || (addingGroup && !newGroup.isEmpty)
        }
        return p != initial || kind != initial.target?.t || value != (initial.target?.v ?? 0) || (capped ? cap : 0) != (initial.target?.cap ?? 0) || refill != (initial.target?.bal ?? false) || (kind == .by && (by != startBy || yearly != (initial.target?.rep != nil))) || (addingGroup && !newGroup.isEmpty)
    }

    var body: some View {
        FormSheet(title: id == nil ? "Novo \(word)" : "Editar \(word)", dirty: isDirty, action: save) {
            let look = PotIcon.find(PotIcon.key(id ?? "", p)), env = id.map { model.envelope($0) } ?? Envelope()
            let full = max(kind == nil ? 0 : kind == .month && capped ? cap : value, env.carry + env.assigned + env.inflow)
            let level = full > 0 ? max(0, Double(env.avail) / Double(full)) : 0
            Section {
                VStack(spacing: 10) {
                    if envelopesMode {
                        MiniEnvelope(color: look.color, width: 72)
                        Text(p.name.isEmpty ? "Seu envelope" : p.name).font(.title2.weight(.bold)).foregroundStyle(p.name.isEmpty ? Color.soft : Color.primary)
                        Text(envLimit > 0 ? "Limite de \(reais(envLimit))" : "Sem limite no mês").font(.subheadline).foregroundStyle(Color.soft).monospacedDigit()
                    } else {
                        Jar(level: level, color: look.color, symbol: look.symbol, width: 104, moving: true)
                        Text(p.name.isEmpty ? "Seu pote" : p.name).font(.title2.weight(.bold)).foregroundStyle(p.name.isEmpty ? Color.soft : Color.primary)
                        Text(kind == nil || value == 0 ? "Sem meta" : "Meta de \(reais(value))").font(.subheadline).foregroundStyle(Color.soft).monospacedDigit()
                    }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 8).animation(.smooth, value: look.key).heroRow()
            }
            Section {
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(PotIcon.all, id: \.key) { i in
                            let on = i.key == PotIcon.key(id ?? "", p)
                            Button { p.icon = i.key } label: { Seal(symbol: i.symbol, color: i.color).padding(7).overlay { if on { RoundedRectangle(cornerRadius: 14).strokeBorder(.tint, lineWidth: 2) } } }
                                .buttonStyle(.plain).accessibilityLabel("Ícone de \(i.label)").accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
                .scrollIndicators(.hidden)
                TextRow(title: "Nome", symbol: "character.cursor.ibeam", text: $p.name, prompt: "Mercado")
                if addingGroup { TextRow(title: "Novo grupo", symbol: "folder", text: $newGroup, prompt: "Nome do grupo") } else {
                    Picker(selection: $p.group) { ForEach(model.budget.groupList.contains(p.group) ? model.budget.groupList : model.budget.groupList + [p.group], id: \.self) { Text($0) } } label: { FieldLabel(title: "Grupo", symbol: "folder") }
                    Button("Criar outro grupo") { addingGroup = true }
                }
            }
            if envelopesMode {
                if id == nil || Engine.countsInEnvelopes(model.budget, id!) {
                    Section {
                        AmountField(title: "Limite em \(monthName(targetMonth))", symbol: "banknote", value: $envLimit)
                    } footer: {
                        Hint("Deixe zero se quiser só acompanhar os gastos sem limite mensal. Repete nos próximos meses.")
                    }
                }
            } else {
                Section {
                    Picker(selection: $kind) {
                        Text("Sem meta").tag(GoalKind?.none)
                        Text("Guardar todo mês").tag(GoalKind?.some(.month))
                        Text("Completar até").tag(GoalKind?.some(.refill))
                        Text("Juntar até uma data").tag(GoalKind?.some(.by))
                    } label: { FieldLabel(title: "Meta", symbol: "target") }
                    if kind != nil { AmountField(title: "Valor", symbol: "banknote", value: $value) }
                    if kind == .month {
                        Toggle("Parar ao juntar um total", isOn: $capped.animation())
                        if capped {
                            AmountField(title: "Total", symbol: "flag.checkered", value: $cap)
                            if usualCost > 0 { ForEach([3, 6], id: \.self) { n in Button("\(n) meses de gastos: \(reais(n * usualCost))") { cap = n * usualCost } } }
                        }
                    }
                    if kind == .by {
                        Picker("Até", selection: $by) { ForEach(monthOptions) { Text($0.label).tag($0.month) } }
                        Toggle("Repete todo ano", isOn: $yearly)
                        Toggle("Repor o que sair antes da data", isOn: $refill)
                    }
                } footer: { if let kind { Text(help(kind)) } }
                Section {
                    Toggle("Essencial", isOn: $p.essential)
                } footer: { Text("Com pouco dinheiro, a divisão põe este pote antes das dívidas, como mercado, moradia e saúde.") }
            }
            Section {
                TextRow(title: "Palavras", symbol: "text.magnifyingglass", text: $p.words, prompt: "padaria, feira")
                TextRow(title: "Anotação", symbol: "note.text", text: $p.note)
            } footer: { Text("Lançamentos com estas palavras caem neste \(word). Separe por vírgula.") }
            if let id, id != model.budget.settings.taxCat, !model.budget.loans.values.contains(where: { $0.cat == id }) {
                Section {
                    Button("Remover \(word)", role: .destructive) { remove(id) }
                } footer: { if let removeError { Hint(removeError, alert: true) } }
            }
        }
        .onAppear {
            refreshMonthOptions()
            if capped { refreshUsualCost() }
        }
        .onChange(of: by) { refreshMonthOptions() }
        .onChange(of: capped) { _, on in if on { refreshUsualCost() } }
        .onChange(of: model.budget) { if capped { refreshUsualCost() } }
        .onChange(of: model.now) {
            refreshMonthOptions()
            if capped { refreshUsualCost() }
        }
    }

    private func refreshMonthOptions() {
        guard !envelopesMode else { return }
        let from = min(by, model.now)
        let count = max(121, Dates.diff(from, by) + 1)
        let key = "\(from):\(count)"
        guard key != monthRangeKey else { return }
        monthRangeKey = key
        monthOptions = (0..<count).map { i in
            let m = Dates.add(from, i)
            return MonthOption(month: m, label: monthLong(m))
        }
    }

    private func refreshUsualCost() {
        guard !envelopesMode else { return }
        usualCost = Engine.usualCost(model.budget, model.calc, model.now)
    }

    private func help(_ k: GoalKind) -> String {
        switch k {
        case .month: capped ? "Pede o valor todo mês até juntar o total. Se você usar o dinheiro, volta a pedir." : "Pede o valor cheio todo mês. O dinheiro vai acumulando."
        case .refill: "Pede só o que falta para voltar ao valor."
        case .by: "Divide o que falta pelos meses até a data. Se você paga em partes antes do prazo, deixe “Repor” desligado."
        }
    }

    private func save() throws {
        var c = p
        c.name = c.name.trimmingCharacters(in: .whitespaces)
        if addingGroup { c.group = newGroup.trimmingCharacters(in: .whitespaces) }
        if c.name.isEmpty || c.group.isEmpty { throw Invalid("Dê um nome para o \(word) e para o grupo.") }
        if !envelopesMode {
            if kind != nil && value <= 0 { throw Invalid("Informe o valor da meta.") }
            if kind == .month && capped && cap <= 0 { throw Invalid("Informe o total a juntar.") }
            if kind == .by && by < model.now && !yearly { throw Invalid("Escolha o mês atual ou um mês futuro.") }
            c.target = kind.map { k in
                // A data da meta já passou: a contagem recomeça agora.
                let ended = k == .by && initial.target?.rep == nil && (initial.target?.by ?? model.now) < model.now
                let since = initial.target?.t == k && !ended ? initial.target?.since : nil
                return Goal(t: k, v: value, by: k == .by ? by : nil, rep: k == .by && yearly ? 12 : nil, since: since ?? model.now, cap: k == .month && capped ? cap : nil, bal: k == .by && refill)
            }
        }
        // No modo Envelopes preservamos `initial.target` e `initial.essential` caso a pessoa volte para Potes.
        c.words = c.words.split(separator: ",").map { Importer.plain(String($0)) }.filter { !$0.isEmpty }.joined(separator: ",")
        c.hidden = false
        if id == nil { c.id = Budget.newId(); c.ord = (model.budget.catList.last?.ord ?? 0) + 1 }
        let saveEnv = envelopesMode
        let limitToSave = envLimit
        let m = targetMonth
        let didChangeLimit = limitToSave != initialEnvLimit || (id == nil && limitToSave > 0)
        model.change("\(word.capitalizedFirst) salvo") { b in
            b.cats[c.id] = c
            if !b.groups.contains(c.group) { b.groups.append(c.group) }
            if saveEnv && didChangeLimit {
                b.updateEnvelope(m, c.id, limitToSave)
            }
        }
    }

    private func remove(_ id: String) {
        do {
            var hid = false
            let ignoreBalance = envelopesMode
            let from = envelopesMode ? model.now : nil
            try model.change("\(word.capitalizedFirst) removido") {
                hid = try $0.removeCategory(id, available: model.calc.envelope(model.now, id).avail, ignoreBalance: ignoreBalance, fromMonth: from)
            }
            if hid { model.toast?.text = "\(word.capitalizedFirst) escondido; o histórico continua" }
            dismiss()
        } catch { removeError = (error as? Invalid)?.message }
    }
}

// ---------- cobrir ----------
/// Escolher de onde sai o dinheiro de um pote no vermelho ou de uma fatura descoberta.
struct CoverSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var key: String

    var body: some View {
        let hole = cardId(key).map { model.card($0)?.missing ?? 0 } ?? max(0, -model.envelope(key).avail)
        let all = Engine.sources(model.budget, model.calc, model.month, for: key), easy = all.filter { !$0.locked }, locked = all.filter(\.locked)
        FormSheet(title: "Cobrir \(model.potName(key))", confirm: nil, action: {}) {
            Section { TotalPanel(title: hole > 0 ? "Falta cobrir" : "Já está coberto", value: hole, note: monthLong(model.month).capitalizedFirst) }
            if hole > 0 {
                Section {
                    if model.free > 0 { source(nil, "Livre para distribuir", model.free, hole) { Seal(symbol: "drop.fill", color: .brand) } }
                    ForEach(easy) { pot($0, hole) }
                    if model.free <= 0 && easy.isEmpty { Text("Nenhum pote livre tem dinheiro neste mês.").foregroundStyle(Color.soft) }
                } header: { Text("De onde tirar") } footer: { Text("Toque para usar. Se não bastar, escolha outro para o resto.") }
                if !locked.isEmpty { Section { ForEach(locked) { pot($0, hole) } } header: { Text("Já têm compromisso") } footer: { Text("Impostos, empréstimos, parcelamento de fatura, metas com data e reservas.") } }
            }
        }
        .overlay(alignment: .bottom) { ToastView(inset: 24) }
    }

    private func pot(_ s: Source, _ hole: Int) -> some View {
        source(s.key, model.potName(s.key), s.value, hole) { Seal(symbol: model.symbol(s.key), color: model.color(s.key)) }
    }
    private func source(_ from: String?, _ name: String, _ have: Int, _ hole: Int, @ViewBuilder icon: () -> Seal) -> some View {
        let v = min(hole, have), seal = icon()
        return Button {
            model.change(v < hole ? "Faltam \(reais(hole - v))" : "Coberto") { $0.add([Allocation(key, v)] + (from.map { [Allocation($0, -v)] } ?? []), in: model.month) }
            if v == hole { dismiss() }
        } label: {
            Row(title: name, detail: v < hole ? "Cobre só uma parte" : "Fica com \(num(have - v))", value: num(have)) { seal }
        }
        .buttonStyle(.plain)
    }
}

// ---------- distribuir ----------
/// Sugere quanto pôr em cada pote, ou de quais tirar quando passou do que existe. Todo valor pode mudar antes de confirmar.
struct DistributeSheet: View {
    @Environment(AppModel.self) private var model
    var fixing = false
    /// A sugestão escolhida no brilho da folha de distribuir.
    var start = AssignMode.need
    @State private var mode = AssignMode.need
    @State private var plan: [Step] = []
    @State private var missed: [LeftOut] = []
    @State private var missedTask: Task<Void, Never>?
    @State private var lastMissedPlan: [Step] = []

    private struct Step: Identifiable, Equatable { var key: String; var out: Bool; var value: Int; var id: String { (out ? "-" : "+") + key } }

    private let names: [AssignMode: String] = [.need: "O que falta", .last: "Como no mês passado", .spent: "Gasto do mês passado", .avg: "Média de gasto", .zero: "Zerar"]
    private let help: [AssignMode: String] = [
        .need: "Primeiro o que já saiu da conta a mais, depois os essenciais, o mínimo de cada dívida e as outras contas por vencimento. O resto das faturas e as outras metas vêm no fim. Nunca passa do dinheiro livre.", .last: "Repete o que você distribuiu no mês passado.",
        .spent: "Distribui o que cada pote gastou no mês passado.", .avg: "Usa a média de gasto dos últimos 3 meses.", .zero: "Tira tudo o que foi distribuído neste mês.",
    ]

    var body: some View {
        let changes = allocations(from: plan)
        let sum = changes.reduce(0) { $0 + $1.value }, left = model.free - sum
        FormSheet(title: fixing ? "Corrigir" : "Distribuir", confirm: fixing ? "Corrigir" : sum < 0 ? "Devolver" : "Distribuir", enabled: !changes.isEmpty) {
            if fixing, let bad = changes.first(where: { -$0.value > max(0, model.envelope($0.key).avail) }) { throw Invalid("\(model.potName(bad.key)) só tem \(reais(max(0, model.envelope(bad.key).avail))).") }
            model.change(fixing ? "Corrigido" : "Dinheiro distribuído") { $0.add(changes, in: model.month) }
        } content: {
            Section {
                TotalPanel(title: sum < 0 ? "Volta para o livre" : "Vai para os potes", value: abs(sum),
                           note: left < 0 ? "Ainda passa \(reais(-left)) do que você tem" : "Continuam livres \(reais(left))",
                           level: waterLevel(left, of: model.free))
            }
            if fixing {
                Section {} footer: { Text("Você distribuiu mais do que tem. Estes potes são os que fazem menos falta; mude o que quiser.") }
            } else {
                Section {} header: { Text(names[mode]!) } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(help[mode]!)
                        if model.usualIncome > 0 && model.goalTotal > model.usualIncome { Hint("Suas metas pedem \(reais(model.goalTotal)) por mês e costumam entrar \(reais(model.usualIncome)). Vale diminuir alguma.", alert: true) }
                    }
                }
            }
            if !fixing && mode == .need { EssentialsPicker(changed: rebuild) }
            if plan.isEmpty { Section { Text(fixing ? "Nenhum pote tem dinheiro para devolver. Quando entrar renda, ela cobre a diferença." : missed.isEmpty ? "Nada a mudar agora. Crie metas nos potes para o app saber quanto cada um precisa." : "Não há dinheiro livre para distribuir.").foregroundStyle(Color.soft) } }
            steps(out: false, "Entra nos potes")
            steps(out: true, "Sai dos potes")
            if !missed.isEmpty {
                Section {
                    ForEach(missed) { l in
                        HStack(spacing: 12) {
                            Seal(symbol: model.symbol(l.key), color: model.color(l.key))
                            VStack(alignment: .leading) {
                                Text(model.potName(l.key))
                                if l.minimum > 0 { Text("\(reais(l.minimum)) abaixo do mínimo").font(.footnote).foregroundStyle(Color.miss) }
                            }
                            Spacer()
                            Text(reais(l.value)).monospacedDigit().foregroundStyle(Color.soft)
                        }
                        .accessibilityElement(children: .combine)
                    }
                } header: { Text("Fica de fora") } footer: { Text("O que faltar de uma fatura no vencimento paga juros.") }
            }
        }
        .onAppear { mode = start; rebuild() }
        .onDisappear { missedTask?.cancel(); missedTask = nil }
        .onChange(of: plan) { scheduleMissed() }
        .onChange(of: model.budget) { if !fixing && mode == .need { scheduleMissed(force: true) } }
    }

    private func allocations(from steps: [Step]) -> [Allocation] {
        steps.filter { $0.value != 0 }.map { Allocation($0.key, $0.out ? -$0.value : $0.value) }
    }
    private func leftOut(_ changes: [Allocation]) -> [LeftOut] {
        var b = model.budget
        b.add(changes, in: model.month)
        return Engine.leftOut(b, Engine.compute(b, until: Dates.add(model.month, 12)), model.month, today: model.today)
    }

    private func refreshMissedNow() {
        missedTask?.cancel()
        missedTask = nil
        lastMissedPlan = plan
        missed = !fixing && mode == .need ? leftOut(allocations(from: plan)) : []
    }

    private func scheduleMissed(force: Bool = false) {
        if !force && plan == lastMissedPlan {
            missedTask?.cancel()
            missedTask = nil
            return
        }
        missedTask?.cancel()
        guard !fixing && mode == .need else {
            missedTask = nil
            lastMissedPlan = plan
            missed = []
            return
        }
        let currentPlan = plan
        missedTask = Task {
            try? await Task.sleep(for: .milliseconds(175))
            guard !Task.isCancelled else { return }
            missedTask = nil
            lastMissedPlan = currentPlan
            missed = leftOut(allocations(from: currentPlan))
        }
    }

    @ViewBuilder private func steps(out: Bool, _ title: String) -> some View {
        if plan.contains(where: { $0.out == out }) {
            Section(title) {
                ForEach($plan) { $s in
                    if s.out == out {
                        HStack(spacing: 12) {
                            Seal(symbol: model.symbol(s.key), color: model.color(s.key))
                            AmountField(title: model.potName(s.key), value: $s.value)
                        }
                    }
                }
            }
        }
    }

    private func rebuild() {
        let l = fixing ? Engine.takeBack(model.budget, model.calc, model.month, today: model.today)
            : mode == .need ? Engine.autoAssign(model.budget, model.month, today: model.today) : Engine.assignLike(model.budget, model.calc, model.month, mode)
        plan = l.map { Step(key: $0.key, out: $0.value < 0, value: abs($0.value)) }
        refreshMissedNow()
    }
}

/// Marca os potes que recebem antes das dívidas.
private struct EssentialsPicker: View {
    @Environment(AppModel.self) private var model
    var changed: () -> Void
    var body: some View {
        let marked = model.pots.filter(\.essential)
        Section {
            DisclosureGroup(marked.isEmpty ? "Marcar potes essenciais" : "Essenciais: \(marked.map(\.name).formatted(.list(type: .and).locale(br)))") {
                ForEach(model.pots) { p in
                    Toggle(p.name, isOn: Binding { p.essential } set: { on in
                        model.essential(p.id, on)
                        withAnimation { changed() }
                    })
                }
            }
        } footer: { Text("Essencial recebe a meta dele antes das dívidas. Sem meta, só o que está agendado ou no vermelho.") }
    }
}

// ---------- plano do próximo dinheiro ----------
/// O mesmo "Distribuir", antes de o dinheiro cair: guarda o destino sem mexer em saldo nem em pote. Depois que cai, a folha distribui de verdade.
struct IncomePlanSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private struct Step: Identifiable, Equatable { var key: String; var value: Int; var id: String { key } }
    /// O orçamento em que o plano é calculado: o do dia em que o dinheiro entra ou, se já entrou, o de agora.
    private struct Base { var budget = Budget(); var month = ""; var today = ""; var free = 0; var income: IncomeAhead? }
    @State private var base = Base()
    @State private var steps: [Step] = []
    @State private var before: [String: Int] = [:]       // o que estava no plano, para mostrar o que mudou
    @State private var loaded = false

    var body: some View {
        let changes = steps.filter { $0.value > 0 }.map { Allocation($0.key, $0.value) }
        let sum = changes.reduce(0) { $0 + $1.value }, left = base.free - sum, planning = base.income != nil
        FormSheet(title: planning ? "Planejar \(monthName(base.month))" : "Distribuir", confirm: planning ? "Salvar plano" : "Distribuir", enabled: loaded && !changes.isEmpty && left >= 0) {
            if let a = base.income { model.change("Plano salvo") { $0.savePlan(changes, for: a) } }
            else { model.change("Dinheiro distribuído", action: "assign", label: "Plano distribuído") { $0.applyPlan(changes, in: base.month, today: model.today) } }
        } content: {
            Section {
                TotalPanel(title: planning ? "Para planejar" : "Já entrou", value: base.free, note: balance(left),
                           level: waterLevel(max(0, left), of: base.free))
            } footer: { Text(intro) }
            if planning { EssentialsPicker { load(fresh: true) } }
            section("Essenciais") { model.budget.cats[$0]?.essential == true }
            section("Contas, dívidas e metas") { model.budget.cats[$0]?.essential != true }
            missing(changes, left)
            if planning && model.budget.settings.plan != nil {
                Section { Button("Apagar plano", role: .destructive) { model.change("Plano apagado") { $0.settings.plan = nil }; dismiss() } }
            }
        }
        .onAppear { if !loaded { load() } }
    }

    private func balance(_ left: Int) -> String {
        if left < 0 { return "O plano passa \(reais(-left))" }
        return left > 0 ? "Ainda sem destino: \(reais(left))" : "Tudo tem destino"
    }
    private var intro: String {
        guard let a = base.income else {
            let planned = before.values.reduce(0, +), short = planned - base.free
            return short > 0 ? "São \(reais(short)) a menos que o plano. O corte começou pelo que tem menos prioridade; mude o que quiser." : "Confira o plano. Só agora o dinheiro vai para os potes."
        }
        let when = a.inflows.count > 1 ? "\(reais(a.value)) previstos a partir de \(dayShort(a.day))" : "\(reais(a.value)) previstos para \(dayShort(a.day))"
        let gap = base.free - a.value
        var other = ""
        if gap > 0 { other = ", mais \(reais(gap)) que já estão livres" }
        if gap < 0 { other = ", menos \(reais(-gap)) que já têm destino ou estão no vermelho" }
        return when + other + ". Saldo e potes só mudam quando o dinheiro entrar."
    }

    @ViewBuilder private func section(_ title: String, _ belongs: @escaping (String) -> Bool) -> some View {
        if steps.contains(where: { belongs($0.key) }) {
            Section(title) {
                ForEach($steps) { $s in
                    if belongs(s.key) {
                        HStack(spacing: 12) {
                            Seal(symbol: model.symbol(s.key), color: model.color(s.key))
                            VStack(alignment: .leading, spacing: 0) {
                                AmountField(title: model.potName(s.key), value: $s.value)
                                if base.income == nil, let old = before[s.key], old != s.value { Text("No plano: \(num(old))").font(.footnote).foregroundStyle(Color.soft).monospacedDigit() }
                            }
                        }
                    }
                }
            }
        }
    }

    /// O que continua sem dinheiro. Tocar põe na lista, com o que ainda houver.
    @ViewBuilder private func missing(_ changes: [Allocation], _ left: Int) -> some View {
        let list = loaded ? leftOut(changes) : []
        if !list.isEmpty {
            Section {
                ForEach(list) { l in
                    let listed = steps.contains { $0.key == l.key }
                    Button { steps.append(Step(key: l.key, value: min(l.value, max(0, left)))) } label: {
                        Row(title: model.potName(l.key), detail: l.minimum > 0 ? "\(reais(l.minimum)) abaixo do mínimo" : listed ? "" : "Tocar para incluir", value: num(l.value),
                            valueColor: cardId(l.key) == nil ? .primary : .miss, detailColor: l.minimum > 0 ? .miss : .soft) { Seal(symbol: model.symbol(l.key), color: model.color(l.key)) }
                    }
                    .buttonStyle(.plain).allowsHitTesting(!listed)
                }
            } header: { Text("Ainda falta") } footer: { if list.contains(where: { cardId($0.key) != nil }) { Text("O que faltar de uma fatura no vencimento paga juros.") } }
        }
    }
    private func leftOut(_ changes: [Allocation]) -> [LeftOut] {
        var b = base.budget
        b.add(changes, in: base.month)
        return Engine.leftOut(b, Engine.compute(b, until: Dates.add(base.month, 12)), base.month, today: base.today)
    }

    /// `fresh` refaz a sugestão do app em vez de abrir o plano salvo.
    private func load(fresh: Bool = false) {
        let status = model.planStatus, plan = model.budget.settings.plan
        var items: [Allocation] = []
        if let status, status.ready {
            base = Base(budget: model.budget, month: status.month, today: model.today, free: Engine.free(model.calc, status.month))
            items = status.items; before = plan?.values ?? [:]
        } else if let a = model.incomeAhead {
            let b = Engine.arrival(model.budget, a)
            base = Base(budget: b, month: a.month, today: a.date, free: max(0, Engine.free(Engine.compute(b, until: Dates.add(a.month, 12)), a.month)), income: a)
            items = fresh || status == nil ? Engine.autoAssign(b, a.month, today: a.date) : status!.items
        }
        steps = items.map { Step(key: $0.key, value: $0.value) }
        loaded = true
    }
}
