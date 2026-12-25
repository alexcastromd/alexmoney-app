import AlexmoneyCore
import SwiftUI

/// Guia do começo: uma pergunta por etapa. Só vira orçamento ao concluir.
struct GuideView: View {
    @Environment(AppModel.self) private var model
    @State private var error: String?
    @State private var renaming = false
    @State private var target = ""                   // id da conta ou do cartão que muda de nome
    @State private var newName = ""

    private var guide: Guide { model.guide ?? Guide(today: model.today) }
    private var step: Guide.Step { guide.step }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        ProgressView(value: Double(step.rawValue + 1), total: Double(Guide.Step.allCases.count)).tint(.brand)
                            .accessibilityLabel("Etapa \(step.rawValue + 1) de \(Guide.Step.allCases.count)")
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
                    Button(action: next) { Text(step == .give ? "Concluir" : "Continuar").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).controlSize(.large)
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
        .sensoryFeedback(.error, trigger: error) { $1 != nil }
    }

    private func next() {
        error = guide.problem()
        if error != nil { return }
        if step != .give { model.guideNext(); return }
        if guide.give.values.contains(where: { $0 < 0 }) { error = "Há um valor negativo."; return }
        if guide.given > 0 && guide.given > (model.guidePlan?.money ?? 0) { error = "Você distribuiu mais do que tem. Diminua algum valor."; return }
        model.finishGuide()
    }

    // ---------- textos ----------
    private var name: String {
        switch step {
        case .start: "Quando começar"
        case .cash: "Suas contas"
        case .cards: "Seus cartões"
        case .income: "O que entra"
        case .loans: "Empréstimos"
        case .pots: "Seus potes"
        case .give: "Distribuir"
        }
    }
    private var question: String {
        switch step {
        case .start: "Estamos em \(monthLong(model.now))"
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
        case .start: "Escolha de quando você quer acompanhar o seu dinheiro."
        case .cash: guide.fromFirst ? "Use o saldo do começo do dia 1." : "Use o saldo que aparece no banco agora. Dinheiro na carteira também conta."
        case .cards: "Se não usa cartão, siga em frente. " + (guide.fromFirst ? "Deixe os valores em branco se for importar as faturas." : "Pegue os valores no app do banco.")
        case .income: "Salário, bolsa, aluguel recebido. O app lança sozinho quando o dia chegar; até lá, não conta como dinheiro seu."
        case .loans: "FIES, carro, casa. Se não tem, siga em frente. Compras parceladas no cartão não entram aqui."
        case .pots: "Uma ideia já serve, e dá para mudar depois. Deixe em branco o que não usa. Marque o que já pagou em \(monthName(model.now))."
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

    /// Marcar um banco preenche a linha vazia ou cria outra. Desmarcar só tira a linha que ainda não tem valores.
    private func banks(card: Bool) -> some View {
        let used = Set(card ? guide.cards.map(\.name) : guide.cash.map(\.name))
        return Section {
            BankPicker(card: card, chosen: used) { name in
                guard var g = model.guide else { return }
                if card {
                    if let i = g.cards.firstIndex(where: { $0.name == name }) {
                        let c = g.cards[i]
                        if c == .init(id: c.id, name: name) { g.cards.remove(at: i); if g.cards.isEmpty { g.cards = [.init()] } }
                    } else if let i = g.cards.firstIndex(where: { $0 == .init(id: $0.id) }) { g.cards[i].name = name } else { g.cards.append(.init(name: name)) }
                } else {
                    if let i = g.cash.firstIndex(where: { $0.name == name }) {
                        let c = g.cash[i]
                        if c == .init(id: c.id, name: name) { g.cash.remove(at: i); if g.cash.isEmpty { g.cash = [.init()] } }
                    } else if let i = g.cash.firstIndex(where: { $0 == .init(id: $0.id) }) { g.cash[i].name = name } else { g.cash.append(.init(name: name)) }
                }
                withAnimation { model.guide = g }
            }
        } header: { Text("Toque nos que você usa") }
    }

    /// Uma linha por conta: banco, nome e saldo. O resto fica no menu.
    @ViewBuilder private var cash: some View {
        banks(card: false)
        if !guide.filledCash.isEmpty {
            Section {
                ForEach(guide.filledCash) { row in
                    let r = bind(\.cash, row), name = row.name.isEmpty ? "Sem nome" : BankPicker.short(row.name)
                    HStack(spacing: 14) {
                        AccountIcon(account: Account(id: row.id, name: row.name, type: .cash))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name).font(.headline).lineLimit(2)
                            if row.negative { Text("No cheque especial").font(.footnote).foregroundStyle(Color.miss) }
                        }
                        .layoutPriority(1)
                        MoneyInput(title: "Saldo em \(name)", value: r.v).font(.title3.weight(.semibold)).multilineTextAlignment(.trailing)
                            .foregroundStyle(row.negative ? Color.miss : Color.primary).frame(minWidth: 96, maxWidth: .infinity, minHeight: 44)
                        options(name, \.cash, row.id, row.name) { Toggle("Está no cheque especial", systemImage: "exclamationmark.triangle", isOn: r.negative) }
                    }
                    .padding(.vertical, 4)
                }
            } header: { Text(guide.fromFirst ? "Saldo no dia 1" : "Saldo de hoje") }
        }
    }

    @ViewBuilder private var cards: some View {
        banks(card: true)
        ForEach(guide.filledCards) { row in
            let r = bind(\.cards, row), name = row.name.isEmpty ? "Sem nome" : row.name
            Section {
                PlasticCard(name: row.name, close: row.close, due: row.due, caption: "Fatura aberta", value: row.open > 0 ? row.open : nil).heroRow()
                DayField(title: "Dia do fechamento", symbol: "calendar", value: r.close)
                DayField(title: "Dia do vencimento", symbol: "calendar", value: r.due)
                AmountField(title: "Fatura fechada a pagar", symbol: "doc.text.fill", value: r.closed)
                AmountField(title: "Fatura aberta até agora", symbol: "doc.text", value: r.open)
            } header: { HStack { GroupTitle(title: name); options(name, \.cards, row.id, row.name) { EmptyView() } } }
        }
    }

    /// Menu de uma conta ou cartão do guia.
    private func options<T: Identifiable & Sendable>(_ title: String, _ list: WritableKeyPath<Guide, [T]> & Sendable, _ id: String, _ name: String, @ViewBuilder extra: () -> some View) -> some View where T.ID == String {
        Menu {
            Button("Renomear", systemImage: "pencil") { newName = name; target = id; renaming = true }
            extra()
            Button("Tirar", systemImage: "trash", role: .destructive) { withAnimation { model.guide?[keyPath: list].removeAll { $0.id == id } } }
        } label: { Image(systemName: "ellipsis").font(.headline).foregroundStyle(Color.soft).frame(width: 32, height: 44).contentShape(.rect) }
        .buttonStyle(.plain).textCase(nil).accessibilityLabel("Opções de \(title)")
    }
    private func rename() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { return }
        if let i = model.guide?.cash.firstIndex(where: { $0.id == target }) { model.guide?.cash[i].name = name }
        if let i = model.guide?.cards.firstIndex(where: { $0.id == target }) { model.guide?.cards[i].name = name }
    }

    @ViewBuilder private var income: some View {
        let accounts = guide.filledCash
        ForEach(guide.income) { row in
            let r = bind(\.income, row)
            Section {
                TextRow(title: "De onde vem", symbol: "briefcase", text: r.desc, prompt: "Salário")
                AmountField(title: "Valor", symbol: "banknote", value: r.v)
                DayField(title: "Dia em que cai", symbol: "calendar", value: r.day)
                if accounts.count > 1 {
                    Picker("Cai em", selection: Binding { accounts.contains { $0.id == r.wrappedValue.acc } ? r.wrappedValue.acc : accounts[0].id } set: { r.wrappedValue.acc = $0 }) {
                        ForEach(accounts) { Text($0.name).tag($0.id) }
                    }
                }
                Toggle("É da PJ (separa \(percentText(model.guideBase.settings.taxPct))% de imposto)", isOn: r.company)
            } header: { header("Renda", \.income, row) }
        }
        more("Mais uma renda") { $0.income.append(.init()) }
    }

    @ViewBuilder private var loans: some View {
        ForEach(guide.loans) { row in
            let r = bind(\.loans, row)
            Section {
                TextRow(title: "Nome", symbol: "character.cursor.ibeam", text: r.name, prompt: "FIES")
                AmountField(title: "Valor da parcela", symbol: "banknote", value: r.parcel)
                IntField(title: "Parcelas que faltam", symbol: "square.stack", value: r.left)
                DayField(title: "Dia do vencimento", symbol: "calendar", value: r.day)
            } header: { header("Empréstimo", \.loans, row) }
        }
        more("Mais um empréstimo") { $0.loans.append(.init()) }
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
            } header: { header("Pote novo", \.extra, row, always: true) }
        }
        more("Criar outro pote") { $0.extra.append(.init()) }
    }
    private func answer(_ title: String, _ a: Binding<Guide.Answer>) -> some View {
        VStack(spacing: 8) {
            AmountField(title: title, value: a.v)
            if a.wrappedValue.v > 0 { Toggle("Já paguei este mês", isOn: a.done).font(.subheadline).foregroundStyle(Color.soft) }
        }
    }

    @ViewBuilder private var give: some View {
        if let p = model.guidePlan {
            let left = p.money - guide.given
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(left >= 0 ? "Ainda sem destino" : guide.given > 0 ? "Passou do que você tem" : "Suas contas estão no vermelho").font(.subheadline)
                    Money(value: left)
                }
                .foregroundStyle(left < 0 ? Color.miss : Color.primary)
                .accessibilityElement(children: .combine)
            } footer: { if p.coming > 0 { Text("Ainda entram \(reais(p.coming)) este mês. Distribua esse dinheiro quando ele cair.") } }
            Section {
                ForEach(p.rows) { row in
                    let id = row.id
                    VStack(alignment: .leading, spacing: 2) {
                        AmountField(title: row.name, value: Binding { model.guide?.give[id] ?? 0 } set: { model.guide?.give[id] = $0 })
                        Text(row.done ? "Já pago este mês" : row.need > 0 ? "Precisa de \(num(row.need))" : "Nada a pagar").font(.footnote).foregroundStyle(Color.soft)
                    }
                }
            } footer: {
                if p.rows.isEmpty { Text("Você ainda não disse quanto cada pote precisa. Volte uma etapa ou conclua e distribua depois.") }
                else if guide.fromFirst { Text("Depois de concluir, vá em Contas e use \"Importar extrato\" para trazer o que aconteceu desde o dia 1.") }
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
