import AlexmoneyCore
import SwiftUI

/// O pote grande: arrastar o nível muda o valor distribuído.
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
        let need = card != nil ? status?.missing ?? 0 : pot.map { model.need($0).need } ?? 0
        let lack = max(0, -env.avail), avail = base + assigned - env.spent, free = model.free - (assigned - saved)
        let source = lack > 0 && card == nil ? Engine.coverSource(model.budget, model.calc, m, key) : nil

        FormSheet(title: model.potName(key), dirty: assigned != saved) {
            model.change("Pote atualizado") { $0.assign(m, key, assigned) }
        } content: {
            Section {
                AmountField(title: "Distribuído em \(monthLong(m))", value: $assigned, large: true)
                HStack(alignment: .top, spacing: 18) {
                    Vessel(assigned: $assigned, base: base, spent: spent, goal: goal, top: Int(Double(max(goal, base + saved, spent, base + 10_000)) * 1.2), color: model.color(key))
                    VStack(spacing: 12) {
                        LabeledContent("Veio de antes", value: num(base))
                        LabeledContent(card != nil ? "Pago" : "Gasto", value: num(env.spent))
                        LabeledContent("Disponível") { Text(num(avail)).fontWeight(.bold).foregroundStyle(avail < 0 ? AnyShapeStyle(Color.miss) : AnyShapeStyle(.primary)) }
                        LabeledContent("Livre no mês") { Text(num(free)).foregroundStyle(free < 0 ? AnyShapeStyle(Color.miss) : AnyShapeStyle(.secondary)) }
                    }
                    .monospacedDigit().font(.subheadline)
                }
                .padding(.vertical, 6)
                if need > 0 { Button("Completar com \(reais(need))") { withAnimation { assigned += need } } }
                if let source, model.free < lack {
                    let v = min(lack, model.envelope(source.id).avail)
                    Button("Cobrir com \(source.name) (\(reais(v)))") {
                        model.change("Coberto") { $0.add([Allocation(key, v), Allocation(source.id, -v)], in: m) }
                        dismiss()
                    }
                }
            } footer: {
                Text("Arraste o nível ou digite." + (spent > 0 ? " A parte listrada já saiu." : "") + (goal > 0 ? " O traço é a \(card != nil ? "fatura" : "meta"): \(reais(goal))." : ""))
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
}

private struct Vessel: View {
    @Binding var assigned: Int
    var base: Int, spent: Int, goal: Int, top: Int
    var color: Color
    private var pot: Int { base + assigned }
    private var step: Int { top > 200_000 ? 5_000 : top > 50_000 ? 1_000 : 500 }
    private let shape = UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 34, bottomTrailingRadius: 34, topTrailingRadius: 18)

    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            ZStack(alignment: .bottom) {
                Water(level: Double(pot) / Double(top), color: color)
                Stripes().stroke(.white.opacity(0.5), lineWidth: 3).frame(height: h * min(1, Double(spent) / Double(top))).clipped()
                if goal > 0 { Rectangle().fill(.primary).frame(height: 2).offset(y: -h * min(1, Double(goal) / Double(top))) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .background(color.opacity(0.13)).clipShape(shape).contentShape(shape)
            .highPriorityGesture(DragGesture(minimumDistance: 4).onChanged { d in
                let level = max(0, min(1, 1 - d.location.y / h)) * Double(top)
                assigned = Int(((level - Double(base)) / Double(step)).rounded()) * step
            })
        }
        .frame(width: 112, height: 190)
        .sensoryFeedback(.selection, trigger: assigned)
        .accessibilityElement()
        .accessibilityLabel("Nível do pote").accessibilityValue(reais(pot))
        .accessibilityAdjustableAction { assigned += $0 == .increment ? step : -step }
    }
}

private struct Stripes: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        for x in stride(from: -r.height, to: r.width, by: 11) { p.move(to: CGPoint(x: x, y: r.maxY)); p.addLine(to: CGPoint(x: x + r.height, y: r.minY)) }
        return p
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
        case .by: "Divide o que falta pelos meses até a data."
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
            return Goal(t: k, v: value, by: k == .by ? by : nil, rep: k == .by && yearly ? 12 : nil, since: since ?? model.now)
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
        .need: "Primeiro os potes no vermelho, depois faturas, empréstimos e metas. Nunca passa do dinheiro livre.", .last: "Repete o que você distribuiu no mês passado.",
        .spent: "Distribui o que cada pote gastou no mês passado.", .avg: "Usa a média de gasto dos últimos 3 meses.", .zero: "Tira tudo o que foi distribuído neste mês.",
    ]

    var body: some View {
        let sum = plan.reduce(0) { $0 + $1.value }, over = sum - max(0, model.free)
        FormSheet(title: "Distribuir", confirm: sum < 0 ? "Devolver" : "Distribuir", enabled: !plan.isEmpty) {
            model.change("Dinheiro distribuído") { $0.add(plan, in: model.month) }
        } content: {
            Section {
                Picker("Como", selection: $mode) { ForEach(AssignMode.allCases, id: \.self) { Text(names[$0]!) } }
                LabeledContent("Livre no mês", value: reais(model.free))
                if !plan.isEmpty { LabeledContent(sum < 0 ? "Volta para o livre" : "Vai para os potes") { Text(reais(abs(sum))).fontWeight(.bold) } }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(help[mode]!)
                    if sum > 0 && over > 0 { Hint("Passa do dinheiro livre em \(reais(over)). Você vai precisar tirar de algum pote.", alert: true) }
                }
            }
            Section {
                ForEach(plan) { a in Row(title: model.potName(a.key), value: (a.value > 0 ? "+" : "") + num(a.value)) { PotSeal(key: a.key) } }
                if plan.isEmpty { Text("Nada a mudar agora. Crie metas nos potes para o app saber quanto cada um precisa.").foregroundStyle(.secondary) }
            }
        }
        .onAppear(perform: rebuild)
        .onChange(of: mode) { withAnimation { rebuild() } }
    }

    private func rebuild() {
        plan = mode == .need ? Engine.autoAssign(model.budget, model.month, today: model.today) : Engine.assignLike(model.budget, model.calc, model.month, mode)
    }
}
