// [Compartilhado: Potes e Envelopes] Guia inicial de configuração.
// No Modo Envelopes termina na etapa `.pots` (6 etapas) e salva os limites em `Budget.envelopes`.
// No Modo Potes segue até `.give` (7 etapas) e distribui o dinheiro em `Budget.assigned`.
import AlexmoneyCore
import SwiftUI

/// Guia do começo: uma pergunta por etapa. Só vira orçamento ao concluir.
struct GuideView: View {
    @Environment(AppModel.self) private var model
    @State private var error: String?
    @State private var renaming = false
    @State private var target = ""                   // id da conta ou do cartão que muda de nome
    @State private var newName = ""
    @State private var adding = false                // mostra os nomes prontos de novo
    @State private var opened = ""                   // cartão aberto para preencher
    @State private var fresh = ""                    // linha recém-criada: o cursor vai para ela
    @FocusState private var focus: String?

    private var guide: Guide { model.guide ?? Guide(today: model.today) }
    private var step: Guide.Step { guide.step }
    private var totalSteps: Int { model.envelopesMode ? Guide.Step.allCases.count - 1 : Guide.Step.allCases.count }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            ProgressView(value: Double(step.rawValue + 1), total: Double(totalSteps)).tint(.brand)
                            Text("\(step.rawValue + 1) de \(totalSteps)").font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(Color.soft)
                        }
                        .accessibilityElement(children: .ignore).accessibilityLabel("Etapa \(step.rawValue + 1) de \(totalSteps)")
                        Text(question).font(.title.weight(.bold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        Text(help).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                    }
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 16, leading: 4, bottom: 16, trailing: 4))
                }
                Group { fields }.listRowBackground(Color.card)
            }
            .id(step)
            .pageBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(step == .start ? "Sair do guia" : "Etapa anterior", systemImage: "chevron.left") { error = nil; model.guideBack() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if let error { Label(error, systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(Color.miss).frame(maxWidth: .infinity, alignment: .leading) }
                    summary
                    Button(action: next) { Text(nextTitle).frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).controlSize(.large)
                }
                .bottomBar()
            }
        }
        .alert("Renomear", isPresented: $renaming) {
            TextField("Nome", text: $newName)
            Button("Cancelar", role: .cancel) {}
            Button("Salvar", action: rename)
        }
        .onChange(of: guide) { error = nil }
        .onChange(of: step) { adding = false; opened = ""; fresh = "" }
        .sensoryFeedback(.error, trigger: error) { $1 != nil }
    }

    private func next() {
        hideKeyboard()
        error = guide.problem(envelopes: model.envelopesMode)
        if error != nil {
            if step == .cards, let c = guide.filledCards.first(where: { $0.close == nil || $0.due == nil || $0.close == $0.due }) { withAnimation { opened = c.id } }
            return
        }
        // No modo Envelopes não se distribui: o guia acaba nos gastos do mês.
        if model.envelopesMode && step == .pots { model.finishGuide(); return }
        if step != .give { model.guideNext(); return }
        if guide.give.values.contains(where: { $0 < 0 }) { error = "Há um valor negativo."; return }
        if guide.given > 0 && guide.given > (model.guidePlan?.money ?? 0) { error = "Você distribuiu mais do que tem. Diminua algum valor."; return }
        model.finishGuide()
    }

    // ---------- barra de baixo ----------
    private var nextTitle: String {
        switch step {
        case .give: "Concluir"
        case .pots where model.envelopesMode: "Concluir"
        case .cards where guide.filledCards.isEmpty: "Não uso cartão"
        case .income where guide.filledIncome.isEmpty: "Pular por enquanto"
        case .loans where guide.filledLoans.isEmpty: "Não tenho empréstimo"
        default: "Continuar"
        }
    }
    /// A conta que importa na etapa fica sempre à vista, acima do botão.
    @ViewBuilder private var summary: some View {
        if step == .pots {
            let m = guide.monthly(on: model.guideBase), left = m.income - m.plan
            if m.plan > 0 {
                if m.income > 0 { line("Planejado \(reais(m.plan)) de \(reais(m.income)) por mês", left < 0 ? "\(reais(-left)) acima do que entra" : "Sobram \(reais(left))", alert: left < 0) }
                else { line("Planejado por mês", reais(m.plan)) }
            }
        } else if step == .give, let p = model.guidePlan, p.money != 0 || guide.given > 0 {
            let left = p.money - guide.given
            line(left >= 0 ? "Ainda sem destino" : guide.given > 0 ? "Passou do que você tem" : "Suas contas estão no vermelho", reais(left), alert: left < 0)
        }
    }
    private func line(_ title: String, _ value: String, alert: Bool = false) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { Text(title); Spacer(minLength: 12); Text(value).fontWeight(.semibold) }.lineLimit(1)
            VStack(alignment: .leading, spacing: 2) { Text(title); Text(value).fontWeight(.semibold) }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline).monospacedDigit().foregroundStyle(alert ? Color.miss : Color.primary).accessibilityElement(children: .combine)
    }

    // ---------- textos ----------
    private var name: String {
        switch step {
        case .start: "Quando começar"
        case .cash: "Suas contas"
        case .cards: "Seus cartões"
        case .income: "O que entra"
        case .loans: "Empréstimos"
        case .pots: model.envelopesMode ? "Seus envelopes" : "Seus potes"
        case .give: "Distribuir"
        }
    }
    private var question: String {
        switch step {
        case .start: "A partir de quando?"
        case .cash: "Quanto você tem em cada conta?"
        case .cards: "Quais cartões você usa?"
        case .income: "O que entra todo mês?"
        case .loans: "Tem empréstimo ou financiamento?"
        case .pots: "Quanto você gasta por mês?"
        case .give: "Dê um destino a cada real"
        }
    }
    private var help: String {
        switch step {
        case .start: "Estamos em \(monthLong(model.now)). Escolha de quando você quer acompanhar o seu dinheiro."
        case .cash: guide.fromFirst ? "Use o saldo do começo do dia 1." : "Use o saldo que aparece no banco agora. Dinheiro na carteira também conta."
        case .cards: "Toque no banco e diga os dias da fatura. " + (guide.fromFirst ? "Deixe os valores em branco se for importar as faturas." : "Pegue os valores no app do banco.")
        case .income: "Salário, bolsa, aluguel recebido. O app lança sozinho quando o dia chegar; até lá, não conta como dinheiro seu."
        case .loans: "Toque no que você paga todo mês. Compras parceladas no cartão não entram aqui."
        case .pots:
            model.envelopesMode
                ? "Defina o limite que quer gastar por mês em cada envelope. Deixe em branco o que não usa; dá para mudar depois."
                : "Uma ideia já serve, e dá para mudar depois. Deixe em branco o que não usa. Marque o que já pagou em \(monthName(model.now))."
        case .give where (model.guidePlan?.money ?? 0) <= 0: "Ainda não há dinheiro para distribuir. Conclua agora e distribua quando a renda cair."
        case .give: "Você tem \(reais(model.guidePlan?.money ?? 0)). Já sugeri uma divisão: primeiro o que vence antes, depois os outros potes. Mude o que quiser."
        }
    }

    // ---------- etapas ----------
    @ViewBuilder private var fields: some View {
        switch step {
        case .start: start
        case .cash: cash
        case .cards: cards
        case .income: income
        case .loans: loans
        case .pots: pots
        case .give: give
        }
    }

    private var start: some View {
        Section {
            choice("De hoje, \(dayShort(model.today))", "Você informa o que tem agora e segue daqui para frente. É o mais simples.", first: false)
            choice("Do dia 1 de \(monthName(model.now))", "Você informa o saldo do começo do dia 1 e depois importa o extrato e as faturas do mês.", first: true)
        }
    }
    private func choice(_ title: String, _ text: String, first: Bool) -> some View {
        Button { model.guide?.fromFirst = first } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(Color.primary)
                    Text(text).font(.subheadline).foregroundStyle(Color.soft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: guide.fromFirst == first ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(Color.brand).accessibilityHidden(true)
            }
            .padding(.vertical, 6).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(guide.fromFirst == first ? .isSelected : [])
    }

    /// Nomes prontos para tocar. Com algo na lista, eles se recolhem em uma linha e os valores ficam no alto.
    @ViewBuilder private func names(_ empty: Bool, _ title: String, more: String, @ViewBuilder _ picker: () -> some View) -> some View {
        if empty || adding { Section { picker() } header: { Text(title) } }
        else { Section { Button(more, systemImage: "plus") { hideKeyboard(); withAnimation { adding = true } } } }
    }
    private func add<T: Identifiable & Sendable>(_ list: WritableKeyPath<Guide, [T]> & Sendable, _ row: T) where T.ID == String {
        fresh = row.id; opened = row.id
        withAnimation { adding = false; model.guide?[keyPath: list].append(row) }
    }
    private var taken: Set<String> { Set(guide.filledCash.map(\.name) + guide.filledCards.map(\.name)) }
    private func here(_ id: String) -> FieldFocus { FieldFocus(state: $focus, id: id) }
    /// Abre o teclado no valor da linha que acabou de entrar.
    private func arrive(_ id: String) { if fresh == id { fresh = ""; focus = id } }

    /// Uma linha por conta: banco, nome e saldo. O resto fica no menu.
    @ViewBuilder private var cash: some View {
        let list = guide.filledCash
        if !list.isEmpty {
            Section {
                ForEach(list) { row in
                    let r = bind(\.cash, row), name = row.name.isEmpty ? "Sem nome" : BankPicker.short(row.name)
                    HStack(spacing: 14) {
                        AccountIcon(account: Account(id: row.id, name: row.name, type: .cash))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name).font(.headline).lineLimit(2)
                            if row.negative { Text("No cheque especial").font(.footnote).foregroundStyle(Color.miss) }
                        }
                        .layoutPriority(1)
                        MoneyInput(title: "Saldo em \(name)", value: r.v, focus: here(row.id)).font(.title3.weight(.semibold)).multilineTextAlignment(.trailing)
                            .foregroundStyle(row.negative ? Color.miss : Color.primary).frame(minWidth: 96, maxWidth: .infinity, minHeight: 44)
                        options(name, \.cash, row.id, row.name) {
                            if row.name != BankPicker.wallet { Toggle("Está no cheque especial", systemImage: "exclamationmark.triangle", isOn: r.negative) }
                        }
                    }
                    .padding(.vertical, 4)
                    .task { arrive(row.id) }
                }
            } header: { Text(guide.fromFirst ? "Saldo no dia 1" : "Saldo de hoje") }
        }
        names(list.isEmpty, "Toque nos que você usa", more: "Adicionar outra conta") {
            BankPicker(card: false, taken: taken) { add(\.cash, .init(name: $0)) }
        }
    }

    /// Cada cartão é uma linha que abre para preencher.
    @ViewBuilder private var cards: some View {
        let list = guide.filledCards
        ForEach(list) { row in
            let r = bind(\.cards, row), name = row.name.isEmpty ? "Sem nome" : row.name, open = opened == row.id
            Section {
                HStack(spacing: 14) {
                    Button { hideKeyboard(); withAnimation { opened = open ? "" : row.id } } label: {
                        HStack(spacing: 14) {
                            AccountIcon(account: Account(id: row.id, name: row.name, type: .card))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(name).font(.headline).lineLimit(2)
                                Text(days(row)).font(.footnote).foregroundStyle(Color.soft)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.soft).rotationEffect(.degrees(open ? 180 : 0)).accessibilityHidden(true)
                        }
                        .frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityHint(open ? "Toque para fechar" : "Toque para preencher")
                    options(name, \.cards, row.id, row.name) { EmptyView() }
                }
                .padding(.vertical, 4)
                if open {
                    DayField(title: "Dia do fechamento", symbol: "calendar", value: r.close, missing: error != nil)
                    DayField(title: "Dia do vencimento", symbol: "calendar", value: r.due, missing: error != nil)
                    AmountField(title: "Fatura fechada a pagar", symbol: "doc.text.fill", value: r.closed)
                    AmountField(title: "Fatura aberta até agora", symbol: "doc.text", value: r.open)
                }
            }
        }
        names(list.isEmpty, "Toque nos que você usa", more: "Adicionar outro cartão") {
            BankPicker(card: true, taken: taken, first: Set(guide.filledCash.map { BankPicker.short($0.name) })) { add(\.cards, .init(name: $0)) }
        }
    }
    private func days(_ c: Guide.Card) -> String {
        guard let close = c.close, let due = c.due else { return "Faltam os dias da fatura" }
        return "Fecha dia \(close), vence dia \(due)"
    }

    /// Menu de uma linha do guia.
    private func options<T: Identifiable & Sendable>(_ title: String, _ list: WritableKeyPath<Guide, [T]> & Sendable, _ id: String, _ name: String, @ViewBuilder extra: () -> some View) -> some View where T.ID == String {
        Menu {
            Button("Renomear", systemImage: "pencil") { newName = BankPicker.short(name); target = id; renaming = true }
            extra()
            Button("Tirar", systemImage: "trash", role: .destructive) { withAnimation { model.guide?[keyPath: list].removeAll { $0.id == id } } }
        } label: { Image(systemName: "ellipsis").font(.headline).foregroundStyle(Color.soft).frame(width: 32, height: 44).contentShape(.rect) }
        .buttonStyle(.plain).textCase(nil).accessibilityLabel("Opções de \(title)")
    }
    private func rename() {
        var name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, var g = model.guide else { return }
        if g.cash.contains(where: { $0.id == target }) { name = BankPicker.title(name, card: false) }
        let others = g.filledCash.filter { $0.id != target }.map(\.name) + g.filledCards.filter { $0.id != target }.map(\.name)
        if let i = g.income.firstIndex(where: { $0.id == target }) { g.income[i].desc = name }
        else if let i = g.loans.firstIndex(where: { $0.id == target }) { g.loans[i].name = name }
        else if others.contains(where: { BankPicker.same($0, name) }) { error = "Você já tem \(BankPicker.short(name)). Escolha outro nome."; return }
        else if let i = g.cash.firstIndex(where: { $0.id == target }) { g.cash[i].name = name }
        else if let i = g.cards.firstIndex(where: { $0.id == target }) { g.cards[i].name = name }
        model.guide = g
    }

    @ViewBuilder private var income: some View {
        let accounts = guide.filledCash, list = guide.filledIncome
        ForEach(list) { row in
            let r = bind(\.income, row), name = row.desc.isEmpty ? "Renda" : row.desc
            Section {
                AmountField(title: "Valor", symbol: "banknote", value: r.v, focus: here(row.id)).task { arrive(row.id) }
                DayField(title: "Dia em que cai", symbol: "calendar", value: r.day, missing: error != nil)
                if accounts.count > 1 {
                    Picker(selection: Binding { accounts.contains { $0.id == r.wrappedValue.acc } ? r.wrappedValue.acc : accounts[0].id } set: { r.wrappedValue.acc = $0 }) {
                        ForEach(accounts) { Text(BankPicker.short($0.name)).tag($0.id) }
                    } label: { FieldLabel(title: "Cai em", symbol: "building.columns") }
                }
                Toggle(isOn: r.company) {
                    Text("Recebo como PJ")
                    Text("Separa \(percentText(model.guideBase.settings.taxPct))% para imposto")
                }
            } header: { titled(name, \.income, row.id) }
        }
        names(list.isEmpty, "Toque no que você recebe", more: "Adicionar outra renda") {
            NamePicker(items: ["Salário", "Bolsa", "Aluguel recebido", "Aposentadoria"].map { .init(id: $0, title: $0) }, other: "Outra", prompt: "De onde vem") { add(\.income, .init(desc: $0)) }
        }
    }

    @ViewBuilder private var loans: some View {
        let list = guide.filledLoans
        ForEach(list) { row in
            let r = bind(\.loans, row), name = row.name.isEmpty ? "Sem nome" : row.name
            Section {
                AmountField(title: "Valor da parcela", symbol: "banknote", value: r.parcel, focus: here(row.id)).task { arrive(row.id) }
                IntField(title: "Parcelas que faltam", symbol: "square.stack", value: r.left)
                DayField(title: "Dia do vencimento", symbol: "calendar", value: r.day)
            } header: { titled(name, \.loans, row.id) }
        }
        names(list.isEmpty, "Toque no que você paga", more: "Adicionar outro empréstimo") {
            NamePicker(items: ["Faculdade", "Carro", "Casa", "Consignado"].map { .init(id: $0, title: $0) }, prompt: "Nome do empréstimo") { add(\.loans, .init(name: $0)) }
        }
    }
    private func titled<T: Identifiable & Sendable>(_ name: String, _ list: WritableKeyPath<Guide, [T]> & Sendable, _ id: String) -> some View where T.ID == String {
        HStack { GroupTitle(title: name); options(name, list, id, name) { EmptyView() } }
    }

    @ViewBuilder private var pots: some View {
        let base = model.guideBase, all = Guide.askable(base)
        ForEach(base.groupList.filter { g in all.contains { $0.group == g } }, id: \.self) { g in
            Section {
                ForEach(all.filter { $0.group == g }) { p in
                    let icon = PotIcon.find(PotIcon.key(p.id, p)), id = p.id
                    HStack(alignment: .top, spacing: 12) {
                        Seal(symbol: icon.symbol, color: icon.color)
                        answer(p.name, Binding { model.guide?.pots[id] ?? .init() } set: { model.guide?.pots[id] = $0 })
                    }
                }
            } header: { GroupTitle(title: g) }
        }
        ForEach(guide.extra) { row in
            let r = bind(\.extra, row)
            Section {
                TextRow(title: "Nome", symbol: "character.cursor.ibeam", text: r.name, prompt: "Cachorro")
                answer("Por mês", r.answer)
            } header: { header(model.envelopesMode ? "Envelope novo" : "Pote novo", \.extra, row, always: true) }
        }
        more(model.envelopesMode ? "Criar outro envelope" : "Criar outro pote") { $0.extra.append(.init()) }
        if model.envelopesMode && guide.fromFirst {
            Section {} footer: {
                Text("Depois de concluir, vá em Contas e use \"Importar extrato\" para trazer o que aconteceu desde o dia 1.")
            }
        }
    }
    private func answer(_ title: String, _ a: Binding<Guide.Answer>) -> some View {
        VStack(spacing: 8) {
            AmountField(title: title, value: a.v)
            if !model.envelopesMode && a.wrappedValue.v > 0 { Toggle("Já paguei este mês", isOn: a.done).font(.subheadline).foregroundStyle(Color.soft) }
        }
    }

    @ViewBuilder private var give: some View {
        if let p = model.guidePlan {
            Section {
                ForEach(p.rows) { row in
                    let id = row.id, missing = row.need - (guide.give[id] ?? 0), pot = p.budget.cats[id], icon = PotIcon.find(PotIcon.key(id, pot))
                    HStack(alignment: .top, spacing: 12) {
                        if pot != nil { Seal(symbol: icon.symbol, color: icon.color) } else { Seal(symbol: "creditcard.fill", color: CardColor.of(row.name.replacing("Fatura ", with: "", maxReplacements: 1)).0) }
                        VStack(alignment: .leading, spacing: 2) {
                            AmountField(title: row.name, value: Binding { model.guide?.give[id] ?? 0 } set: { model.guide?.give[id] = $0 })
                            Group {
                                if row.done { Text("Já pago este mês") }
                                else if row.need <= 0 { Text("Nada a pagar") }
                                else if missing > 0 { Text("Faltam \(num(missing)) de \(num(row.need))") }
                                else { Label("Completo", systemImage: "checkmark").foregroundStyle(Color.good) }
                            }
                            .font(.footnote).foregroundStyle(Color.soft).monospacedDigit()
                        }
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    let missing = p.rows.filter { !$0.done }.reduce(0) { $0 + max(0, $1.need - (guide.give[$1.id] ?? 0)) }
                    if missing > 0 && p.money > 0 { Text("O dinheiro de hoje não cobre tudo: faltam \(reais(missing)). É normal no começo.") }
                    if p.coming > 0 { Text("Ainda entram \(reais(p.coming)) este mês. Distribua esse dinheiro quando ele cair.") }
                    if p.rows.isEmpty { Text("Você ainda não disse quanto cada pote precisa. Volte uma etapa ou conclua e distribua depois.") }
                    else if guide.fromFirst { Text("Depois de concluir, vá em Contas e use \"Importar extrato\" para trazer o que aconteceu desde o dia 1.") }
                }
            }
        }
    }

    // ---------- peças ----------
    /// Liga o campo à linha pelo id: tirar uma linha nunca deixa um campo apontando para fora da lista.
    private func bind<T: Identifiable & Sendable>(_ list: WritableKeyPath<Guide, [T]> & Sendable, _ row: T) -> Binding<T> where T.ID == String {
        Binding { model.guide?[keyPath: list].first { $0.id == row.id } ?? row } set: { new in
            if let i = model.guide?[keyPath: list].firstIndex(where: { $0.id == row.id }) { model.guide?[keyPath: list][i] = new }
        }
    }
    private func header<T: Identifiable & Sendable>(_ title: String, _ list: WritableKeyPath<Guide, [T]> & Sendable, _ row: T, always: Bool = false) -> some View where T.ID == String {
        let all = guide[keyPath: list], n = (all.firstIndex { $0.id == row.id } ?? 0) + 1, full = all.count > 1 ? "\(title) \(n)" : title
        return HStack {
            GroupTitle(title: full)
            if all.count > 1 || always {
                Button("Tirar") { withAnimation { model.guide?[keyPath: list].removeAll { $0.id == row.id } } }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.miss).textCase(nil).frame(minHeight: 44).accessibilityLabel("Tirar \(full)")
            }
        }
    }
    private func more(_ title: String, _ add: @escaping (inout Guide) -> Void) -> some View {
        Section { Button(title, systemImage: "plus") { if var g = model.guide { add(&g); withAnimation { model.guide = g } } } }
    }
}

#if DEBUG
extension Guide {
    /// Respostas fictícias para as fotos das telas.
    static func sample(today: String, step: Step) -> Guide {
        var g = Guide(today: today)
        g.step = step
        g.cash = [.init(name: "Nubank conta", v: 300_000), .init(name: "Carteira", v: 10_000)]
        g.cards = [.init(name: "Nubank", close: 3, due: 10, open: 50_000)]
        g.income = [.init(desc: "Salário", v: 400_000, day: 5)]
        g.pots = ["alu": .init(v: 180_000, done: true), "mer": .init(v: 90_000), "tra": .init(v: 30_000)]
        return g
    }
}
#endif
