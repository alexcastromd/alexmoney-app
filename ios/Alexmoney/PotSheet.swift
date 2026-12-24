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

    init(key: String, assigned: Int) {
        self.key = key
        self.saved = assigned
        self.assigned = assigned
    }

    var body: some View {
        let m = model.month, env = model.envelope(key), card = cardId(key), pot = model.budget.cats[key], status = card.flatMap { m == model.now ? model.card($0) : nil }
        let base = env.carry + (card != nil ? env.funded : env.inflow), spent = max(0, env.spent)
        let goal = card != nil ? status.map { $0.toPay + spent } ?? 0 : pot?.target?.v ?? 0
        let owing = status.map { $0.missing > 0 ? $0.missing : $0.bare } ?? 0, rest = status?.missing == 0
        let wanted = pot.map { model.need($0) }, need = card != nil ? owing : wanted?.need ?? 0
        let used = pot?.target?.t == .by && pot?.snooze != m ? wanted?.used ?? 0 : 0
        let lack = max(0, -env.avail), avail = base + assigned - env.spent, free = model.free - (assigned - saved), left = need - (assigned - saved)
        let source = lack > 0 && card == nil ? Engine.coverSource(model.budget, model.calc, m, key) : nil

        FormSheet(title: model.potName(key), enabled: assigned != saved, dirty: assigned != saved) {
            model.change("\(model.potName(key)): \(reais(assigned))") { $0.assign(m, key, assigned) }
        } content: {
            Section {
                HStack(alignment: .bottom, spacing: 24) {
                    Jar(level: Double(avail) / Double(max(goal, base + assigned, 1)), color: model.color(key), over: avail < 0, width: 112, moving: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Label(avail < 0 ? "Gastou a mais" : card != nil ? "Separado" : "Disponível", systemImage: model.symbol(key)).foregroundStyle(Color.soft)
                        Text(reais(abs(avail))).font(.title.weight(.bold)).lineLimit(1).minimumScaleFactor(0.5)
                            .foregroundStyle(avail < 0 ? Color.miss : Color.primary).contentTransition(.numericText(value: Double(avail)))
                        Group {
                            Text(goal > 0 ? "\(card != nil ? "Fatura" : "Meta"): \(reais(goal))" : "Sem meta")
                            Text("\(card != nil ? "Pago" : "Gasto no mês"): \(num(env.spent))")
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
                level(top: max(goal, saved + need, saved) + 50_000)
                if left > 0 { Button("\(card == nil ? "Completar a meta" : rest ? "Cobrir o resto da dívida" : "Completar a fatura") com \(num(left))") { withAnimation { assigned = saved + need } } }
                if let source, model.free < lack {
                    let v = min(lack, model.envelope(source.id).avail)
                    Button("Cobrir com \(source.name) (\(reais(v)))") {
                        model.change("Coberto") { $0.add([Allocation(key, v), Allocation(source.id, -v)], in: m) }
                        dismiss()
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if free < 0 { Hint("Passa do dinheiro livre em \(reais(-free)).", alert: true) } else { Hint("Continuam livres \(reais(free)) em \(monthName(m)).") }
                    if avail < 0 && card == nil { Hint(env.overCash > 0 ? "Se não cobrir, sai do dinheiro do mês que vem." : "Se não cobrir, vai faltar para pagar a fatura.", alert: true) }
                }
            }

            if used > 0 {
                Section {
                    Button("Juntar de novo o que saiu") {
                        model.change("A meta voltou a pedir o que saiu") { $0.cats[key]?.target?.bal = true }
                        dismiss()
                    }
                } footer: { Hint("Já saíram \(reais(used)) do que você juntou para esta meta. Se não foi para ela, o app precisa pedir esse valor de novo.", alert: true) }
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
                    .disabled(moving <= 0 || moving > env.avail || target.isEmpty)
                    if moving > env.avail { Hint("Este pote só tem \(reais(env.avail)).", alert: true) }
                }
            }
            if let note = pot?.note, !note.isEmpty { Section("Anotação") { Text(note) } }

            let lines = card == nil ? model.budget.txList.filter(\.isPurchase).flatMap { Engine.expand($0, model.budget.accounts) }.filter { $0.month == m && $0.cat == key } : []
            if !lines.isEmpty {
                Section("Gastos do mês") {
                    ForEach(lines) { l in
                        Button { nested = .tx(l.tx.id) } label: {
                            TxRow(tx: l.tx, line: l, detail: "\(dayShort(l.date)), \(model.accountName(l.tx.acc))" + (l.n > 1 ? ", parcela \(l.k) de \(l.n)" : ""), value: -l.out)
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
                    }
                    Button("Editar pote", systemImage: "pencil") { nested = .editPot(key) }
                }
            }
        }
        .sheets($nested)
        .onChange(of: model.budget.cats[key] == nil && card == nil) { _, gone in if gone { dismiss() } }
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

// ---------- mover ----------
/// Passa dinheiro de um pote para outro. Se o pote está no vermelho, já vem pronto para cobrir.
struct MoveSheet: View {
    @Environment(AppModel.self) private var model
    var key: String
    var body: some View {
        let avail = model.envelope(key).avail
        if avail < 0 { MoveForm(value: -avail, from: Engine.coverSource(model.budget, model.calc, model.month, key)?.id ?? "", to: key) }
        else { MoveForm(value: 0, from: key, to: "") }
    }
}

private struct MoveForm: View {
    @Environment(AppModel.self) private var model
    @State private var value: Int
    @State private var from: String
    @State private var to: String

    init(value: Int, from: String, to: String) {
        self.value = value
        self.from = from
        self.to = to
    }

    var body: some View {
        FormSheet(title: "Mover dinheiro", confirm: "Mover", enabled: value > 0 && !from.isEmpty && !to.isEmpty, action: move) {
            Section { AmountField(title: "Valor", value: $value, large: true) }
            Section {
                picker("De", $from)
                picker("Para", $to)
            }
        }
    }

    private func picker(_ title: String, _ selection: Binding<String>) -> some View {
        Picker(title, selection: selection) {
            Text("Escolha").tag("")
            ForEach(model.pots) { p in Text("\(p.name) (\(num(model.envelope(p.id).avail)))").tag(p.id) }
            ForEach(model.activeCards) { c in Text("Fatura \(c.card.name) (\(num(model.envelope(cardKey(c.id)).avail)))").tag(cardKey(c.id)) }
        }
    }

    private func move() throws {
        let avail = max(0, model.envelope(from).avail)
        if from == to { throw Invalid("Escolha dois potes diferentes.") }
        if value > avail { throw Invalid("\(model.potName(from)) só tem \(reais(avail)).") }
        model.change("Movido") { $0.add([Allocation(from, -value), Allocation(to, value)], in: model.month) }
    }
}

// ---------- criar e editar ----------
struct PotForm: View {
    @Environment(AppModel.self) private var model
    var id: String?
    var body: some View {
        let new = Pot(name: "", group: model.budget.groupList.first ?? "Geral")
        PotFormFields(id: id, initial: id.flatMap { model.budget.cats[$0] } ?? new, now: model.now)
    }
}

private struct PotFormFields: View {
    @Environment(AppModel.self) private var model
    let id: String?
    let initial: Pot
    @State private var p: Pot
    @State private var kind: GoalKind?
    @State private var value: Int
    @State private var by: String
    @State private var yearly: Bool
    @State private var refill: Bool
    @State private var newGroup = ""
    @State private var addingGroup = false
    @State private var removeError: String?
    @Environment(\.dismiss) private var dismiss

    init(id: String?, initial: Pot, now: String) {
        self.id = id
        self.initial = initial
        self.p = initial
        self.kind = initial.target?.t
        self.value = initial.target?.v ?? 0
        self.by = initial.target?.by ?? Dates.add(now, 6)
        self.yearly = initial.target?.rep != nil
        self.refill = initial.target?.bal ?? false
    }

    var body: some View {
        FormSheet(title: id == nil ? "Novo pote" : "Editar pote", dirty: p != initial || kind != initial.target?.t || value != (initial.target?.v ?? 0), action: save) {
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
                TextRow(title: "Nome", text: $p.name, prompt: "Mercado")
                if addingGroup { TextRow(title: "Novo grupo", text: $newGroup, prompt: "Nome do grupo") } else {
                    Picker("Grupo", selection: $p.group) { ForEach(model.budget.groupList.contains(p.group) ? model.budget.groupList : model.budget.groupList + [p.group], id: \.self) { Text($0) } }
                    Button("Criar outro grupo") { addingGroup = true }
                }
            }
            Section {
                Picker("Meta", selection: $kind) {
                    Text("Sem meta").tag(GoalKind?.none)
                    Text("Guardar todo mês").tag(GoalKind?.some(.month))
                    Text("Completar até").tag(GoalKind?.some(.refill))
                    Text("Juntar até uma data").tag(GoalKind?.some(.by))
                }
                if kind != nil { AmountField(title: "Valor", value: $value) }
                if kind == .by {
                    let from = min(by, model.now)
                    Picker("Até", selection: $by) { ForEach(0..<max(121, Dates.diff(from, by) + 1), id: \.self) { let m = Dates.add(from, $0); Text(monthLong(m)).tag(m) } }
                    Toggle("Repete todo ano", isOn: $yearly)
                    Toggle("Repor o que sair antes da data", isOn: $refill)
                }
            } footer: { if let kind { Text(help(kind)) } }
            Section {
                TextRow(title: "Palavras", text: $p.words, prompt: "padaria, feira")
                TextRow(title: "Anotação", text: $p.note)
            } footer: { Text("Lançamentos com estas palavras caem neste pote. Separe por vírgula.") }
            if let id, id != model.budget.settings.taxCat, !model.budget.loans.values.contains(where: { $0.cat == id }) {
                Section {
                    Button("Remover pote", role: .destructive) { remove(id) }
                } footer: { if let removeError { Hint(removeError, alert: true) } }
            }
        }
    }

    private func help(_ k: GoalKind) -> String {
        switch k {
        case .month: "Pede o valor cheio todo mês. O dinheiro vai acumulando."
        case .refill: "Pede só o que falta para voltar ao valor."
        case .by: "Divide o que falta pelos meses até a data. Se você paga em partes antes do prazo, deixe “Repor” desligado."
        }
    }

    private func save() throws {
        var c = p
        c.name = c.name.trimmingCharacters(in: .whitespaces)
        if addingGroup { c.group = newGroup.trimmingCharacters(in: .whitespaces) }
        if c.name.isEmpty || c.group.isEmpty { throw Invalid("Dê um nome para o pote e para o grupo.") }
        if kind != nil && value <= 0 { throw Invalid("Informe o valor da meta.") }
        if kind == .by && by < model.now && !yearly { throw Invalid("Escolha o mês atual ou um mês futuro.") }
        c.words = c.words.split(separator: ",").map { Importer.plain(String($0)) }.filter { !$0.isEmpty }.joined(separator: ",")
        c.target = kind.map { k in
            let since = initial.target?.t == k ? initial.target?.since : nil
            return Goal(t: k, v: value, by: k == .by ? by : nil, rep: k == .by && yearly ? 12 : nil, since: since ?? model.now, bal: k == .by && refill)
        }
        c.hidden = false
        if id == nil { c.id = Budget.newId(); c.ord = (model.budget.catList.last?.ord ?? 0) + 1 }
        model.change("Pote salvo") { b in
            b.cats[c.id] = c
            if !b.groups.contains(c.group) { b.groups.append(c.group) }
        }
    }

    private func remove(_ id: String) {
        do {
            var hid = false
            try model.change("Pote removido") { hid = try $0.removeCategory(id, available: model.calc.envelope(model.now, id).avail) }
            if hid { model.toast?.text = "Pote escondido; o histórico continua" }
            dismiss()
        } catch { removeError = (error as? Invalid)?.message }
    }
}

// ---------- distribuir ----------
struct DistributeSheet: View {
    @Environment(AppModel.self) private var model
    @State private var mode = AssignMode.need
    @State private var plan: [Allocation] = []

    private let names: [AssignMode: String] = [.need: "O que falta", .last: "Como no mês passado", .spent: "Gasto do mês passado", .avg: "Média de gasto", .zero: "Zerar"]
    private let help: [AssignMode: String] = [
        .need: "Primeiro os potes no vermelho, depois faturas, empréstimos e metas. Por último, o resto da dívida dos cartões. Nunca passa do dinheiro livre.", .last: "Repete o que você distribuiu no mês passado.",
        .spent: "Distribui o que cada pote gastou no mês passado.", .avg: "Usa a média de gasto dos últimos 3 meses.", .zero: "Tira tudo o que foi distribuído neste mês.",
    ]

    var body: some View {
        let sum = plan.reduce(0) { $0 + $1.value }, over = sum - max(0, model.free)
        FormSheet(title: "Distribuir", confirm: sum < 0 ? "Devolver" : "Distribuir", enabled: !plan.isEmpty) {
            model.change("Dinheiro distribuído") { $0.add(plan, in: model.month) }
        } content: {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sum < 0 ? "Volta para o livre" : "Vai para os potes").foregroundStyle(Color.soft)
                    Money(value: abs(sum))
                    Text(model.free - sum < 0 ? "Passa do livre em \(reais(sum - model.free))" : "Continuam livres \(reais(model.free - sum))").monospacedDigit().foregroundStyle(model.free - sum < 0 ? Color.miss : Color.soft)
                }
                .accessibilityElement(children: .combine)
            }
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
            Section {
                Picker("Como", selection: $mode) { ForEach(AssignMode.allCases, id: \.self) { Text(names[$0]!) } }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(help[mode]!)
                    if sum > 0 && over > 0 { Hint("Você vai precisar tirar \(reais(over)) de algum pote.", alert: true) }
                }
            }
            Section {
                ForEach(plan) { a in Row(title: model.potName(a.key), value: (a.value > 0 ? "+" : "") + num(a.value)) { Dot(color: model.color(a.key)) } }
                if plan.isEmpty { Text("Nada a mudar agora. Crie metas nos potes para o app saber quanto cada um precisa.").foregroundStyle(Color.soft) }
            }
        }
        .onAppear(perform: rebuild)
        .onChange(of: mode) { withAnimation { rebuild() } }
    }

    private func rebuild() {
        plan = mode == .need ? Engine.autoAssign(model.budget, model.month, today: model.today) : Engine.assignLike(model.budget, model.calc, model.month, mode)
    }
}
