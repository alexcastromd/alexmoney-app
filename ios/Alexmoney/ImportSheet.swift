import AlexmoneyCore
import SwiftUI

/// O que a pessoa quer importar (para escolher antes de abrir o arquivo ou focar a conferência).
private enum ImportKind: String, CaseIterable, Identifiable, Hashable {
    case invoice
    case statement
    case expenses
    case accounts
    case pots
    case distribution
    case scheduledLoans
    case bundle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .invoice: "Fatura de cartão"
        case .statement: "Extrato de conta"
        case .expenses: "Gastos e lançamentos"
        case .accounts: "Contas e cartões"
        case .pots: "Potes e caixinhas"
        case .distribution: "Distribuição nos potes"
        case .scheduledLoans: "Agendados e empréstimos"
        case .bundle: "Vários arquivos juntos"
        }
    }

    var sheetTitle: String {
        switch self {
        case .invoice: "Importar fatura"
        case .statement: "Importar extrato"
        case .expenses: "Importar gastos"
        case .accounts: "Importar contas"
        case .pots: "Importar potes"
        case .distribution: "Importar distribuição"
        case .scheduledLoans: "Agendados e empréstimos"
        case .bundle: "Importar arquivos"
        }
    }

    var subtitle: String {
        switch self {
        case .invoice: "Compras, parcelas, estornos e conferência do total"
        case .statement: "Entradas, saídas, Pix e pagamento de fatura"
        case .expenses: "OFX, CSV ou lista rápida de gastos e rendas"
        case .accounts: "Cadastrar contas com saldo e cartões com datas"
        case .pots: "Criar grupos, metas e dinheiro guardado"
        case .distribution: "Quanto separar em cada pote e cartão por mês"
        case .scheduledLoans: "Contas fixas, parcelas futuras e empréstimos"
        case .bundle: "Traga faturas, extratos, potes e tudo de uma vez"
        }
    }

    var hint: String {
        switch self {
        case .invoice: "Aceita JSON de fatura (com cartão, vencimento e total) ou CSV/OFX do cartão."
        case .statement: "Aceita extrato em OFX, CSV ou JSON com saldo inicial e final."
        case .expenses: "Aceita OFX, CSV ou lista JSON. Você escolhe a conta, o sinal e os potes antes de gravar."
        case .accounts: "Aceita JSON com \"contas\" e \"cartoes\" (saldos, fechamento, vencimento, mínimo e juros)."
        case .pots: "Aceita JSON com \"grupos\" e \"potes\" (grupo, ícone, ordem, palavras-chave, metas e valor guardado)."
        case .distribution: "Aceita JSON com \"distribuicao\". Substitui o valor do mês sem criar lançamentos."
        case .scheduledLoans: "Aceita JSON com \"agendados\" e \"emprestimos\"."
        case .bundle: "Escolha vários arquivos de uma vez. O app separa cada coisa com suas próprias opções."
        }
    }

    var symbol: String {
        switch self {
        case .invoice: "creditcard.fill"
        case .statement: "building.columns.fill"
        case .expenses: "cart.fill"
        case .accounts: "wallet.bifold.fill"
        case .pots: "shippingbox.fill"
        case .distribution: "drop.fill"
        case .scheduledLoans: "calendar.badge.clock"
        case .bundle: "square.stack.3d.up.fill"
        }
    }

    var color: Color {
        switch self {
        case .invoice: .potIndigo
        case .statement: .potBlue
        case .expenses: .potOrange
        case .accounts: .potTeal
        case .pots: .potGreen
        case .distribution: .potCyan
        case .scheduledLoans: .potBrown
        case .bundle: .brand
        }
    }

    var pickButtonTitle: String {
        switch self {
        case .invoice: "Escolher fatura (JSON, CSV ou OFX)"
        case .statement: "Escolher extrato (OFX, CSV ou JSON)"
        case .expenses: "Escolher arquivo (OFX, CSV ou JSON)"
        case .accounts: "Escolher JSON de contas e cartões"
        case .pots: "Escolher JSON de potes"
        case .distribution: "Escolher JSON de distribuição"
        case .scheduledLoans: "Escolher JSON de agendados/empréstimos"
        case .bundle: "Escolher arquivos (OFX, CSV ou JSON)"
        }
    }

    var pasteTitle: String {
        switch self {
        case .invoice: "Colar JSON da fatura"
        case .statement: "Colar JSON do extrato"
        case .expenses: "Colar JSON de lançamentos"
        case .accounts: "Colar JSON de contas e cartões"
        case .pots: "Colar JSON de potes"
        case .distribution: "Colar JSON da distribuição"
        case .scheduledLoans: "Colar JSON de agendados/empréstimos"
        case .bundle: "Colar JSON"
        }
    }

    var acceptsAccountBeforeFile: Bool {
        switch self {
        case .invoice, .statement, .expenses: true
        case .accounts, .pots, .distribution, .scheduledLoans, .bundle: false
        }
    }
}

/// Seções realmente presentes depois que um ou mais arquivos são lidos.
private enum LoadedSection: String, Identifiable, Hashable {
    case accounts, cards, pots, statements, invoices, expenses, schedules, loans, distribution

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accounts: "Contas"
        case .cards: "Cartões"
        case .pots: "Potes"
        case .statements: "Extratos"
        case .invoices: "Faturas"
        case .expenses: "Gastos"
        case .schedules: "Agendados"
        case .loans: "Empréstimos"
        case .distribution: "Distribuição"
        }
    }

    var symbol: String {
        switch self {
        case .accounts: "building.columns.fill"
        case .cards: "creditcard.fill"
        case .pots: "shippingbox.fill"
        case .statements: "arrow.left.arrow.right"
        case .invoices: "doc.text.fill"
        case .expenses: "cart.fill"
        case .schedules: "calendar.badge.clock"
        case .loans: "banknote.fill"
        case .distribution: "drop.fill"
        }
    }

    var color: Color {
        switch self {
        case .accounts: .potTeal
        case .cards: .potIndigo
        case .pots: .potGreen
        case .statements: .potBlue
        case .invoices: .potIndigo
        case .expenses: .potOrange
        case .schedules: .potBrown
        case .loans: .potPink
        case .distribution: .potCyan
        }
    }
}

private struct SectionCount: Identifiable {
    var section: LoadedSection
    var count: Int
    var id: LoadedSection { section }
}

struct ImportSheet: View {
    private struct PlanKey: Equatable, Sendable {
        var budget: Budget
        var state: ImportBatchState
        var today: String
    }

    @Environment(AppModel.self) private var model
    var account = ""
    /// Arquivo que chegou pelo botão Compartilhar.
    var text = ""
    @State private var state = ImportBatchState()
    @State private var chosenKind: ImportKind?
    @State private var activeFilter: LoadedSection?
    @State private var picking = false
    @State private var problem: String?
    @State private var pasting = false
    @State private var pasted = ""
    @State private var cachedPlan: ImportBatchPlan?
    @State private var plannedKey: PlanKey?
    @State private var lineContext: ImportLineContext?
    @State private var planning = false
    @State private var readingTasks = 0
    @State private var loadGeneration = 0

    private var hasFiles: Bool { !state.files.isEmpty }
    private var reading: Bool { readingTasks > 0 }
    private var planKey: PlanKey { PlanKey(budget: model.budget, state: state, today: model.today) }
    private var isPlanStale: Bool { hasFiles && (planning || cachedPlan == nil || plannedKey != planKey) }

    var body: some View {
        let p = cachedPlan
        let cashItems = p?.items.filter { if case .account(let r) = $0.item.what { return r.type == .cash }; return false } ?? []
        let cardItems = p?.items.filter { if case .account(let r) = $0.item.what { return r.type == .card }; return false } ?? []
        let potItems = p?.items.filter { if case .pot = $0.item.what { return true }; return false } ?? []
        let schedItems = p?.items.filter { if case .schedule = $0.item.what { return true }; return false } ?? []
        let loanItems = p?.items.filter { if case .loan = $0.item.what { return true }; return false } ?? []
        let statementFiles = p?.files.filter { $0.source == .statement && (!$0.rows.isEmpty || $0.gap != nil) } ?? []
        let invoiceFiles = p?.files.filter { $0.source == .invoice && (!$0.rows.isEmpty || $0.gap != nil) } ?? []
        let looseFiles = p?.files.filter { $0.source == nil && !$0.rows.isEmpty } ?? []
        let present = presentSections(
            cash: cashItems, cards: cardItems, pots: potItems, groupOrderCount: p?.groupOrder.count ?? 0,
            statements: statementFiles, invoices: invoiceFiles, loose: looseFiles,
            schedules: schedItems, loans: loanItems, dist: p?.distributionMonths ?? []
        )
        let currentFilter = activeFilter.flatMap { f in present.contains(where: { $0.section == f }) ? f : nil }
        let openAccounts = p?.staged.accountList.filter { !$0.archived } ?? model.activeAccounts

        FormSheet(
            title: sheetTitle(present: present),
            confirm: hasFiles ? "Importar" : nil,
            enabled: (p?.canImport ?? false) && !isPlanStale && !reading,
            dirty: hasFiles,
            back: !hasFiles && chosenKind != nil && account.isEmpty ? { chosenKind = nil; problem = nil; pasting = false } : nil,
            confirmPrompt: p.flatMap { plan in
                plan.exceedsFree ? ConfirmPrompt(
                    title: "Passa do dinheiro livre",
                    message: overFreeMessage(plan),
                    button: "Importar mesmo assim"
                ) : nil
            }
        ) {
            guard let p = cachedPlan, !isPlanStale, !reading else { return }
            model.change(summary(p), action: "import", source: .importFile) { b in
                ImportBatch.commit(p, into: &b)
            }
        } content: {
            if !hasFiles {
                if let kind = chosenKind {
                    kindSetupContent(kind: kind, openAccounts: openAccounts)
                } else {
                    kindPickerContent
                }
            } else if let p {
                loadedContent(
                    p: p,
                    lineContext: lineContext ?? ImportLineContext(staged: p.staged, potGroups: PotGroups(budget: p.staged)),
                    present: present,
                    filter: currentFilter,
                    openAccounts: openAccounts,
                    cashItems: cashItems,
                    cardItems: cardItems,
                    potItems: potItems,
                    statementFiles: statementFiles,
                    invoiceFiles: invoiceFiles,
                    looseFiles: looseFiles,
                    schedItems: schedItems,
                    loanItems: loanItems
                )
            } else {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Preparando conferência...")
                            .foregroundStyle(Color.soft)
                    }
                }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            loadFiles(urls)
        }
        .task(id: planKey) {
            guard !state.files.isEmpty else {
                cachedPlan = nil
                plannedKey = nil
                lineContext = nil
                planning = false
                return
            }
            planning = true
            let key = planKey
            let worker = Task.detached(priority: .userInitiated) { () -> (ImportBatchPlan, ImportLineContext) in
                let computed = ImportBatch.plan(on: key.budget, state: key.state, today: key.today)
                let ctx = ImportLineContext(staged: computed.staged, potGroups: PotGroups(budget: computed.staged))
                return (computed, ctx)
            }
            let (computed, ctx) = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled else { return }
            cachedPlan = computed
            plannedKey = key
            lineContext = ctx
            planning = false
        }
        .onAppear {
            if state.usualAccount.isEmpty {
                if !account.isEmpty {
                    state.usualAccount = account
                    if chosenKind == nil {
                        chosenKind = model.budget.isCard(account) ? .invoice : .statement
                    }
                } else if model.activeAccounts.count == 1 {
                    state.usualAccount = model.activeAccounts[0].id
                }
            }
            if !text.isEmpty && state.files.isEmpty && !reading { appendTexts([(nil, text)]) }
        }
    }

    // ---------- estado inicial: escolher o que importar ----------

    @ViewBuilder
    private var kindPickerContent: some View {
        Section {
            Panel {
                VStack(spacing: 8) {
                    Image(systemName: "square.and.arrow.down.on.square.fill")
                        .font(.system(size: 36))
                        .accessibilityHidden(true)
                    Text("O que você quer importar?")
                        .font(.title3.weight(.bold))
                    Text("Escolha abaixo ou envie vários arquivos de uma vez. As opções se adaptam ao que vier no arquivo.")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                }
            }
        }

        Section("Movimentos do dia a dia") {
            kindRow(.invoice)
            kindRow(.statement)
            kindRow(.expenses)
        }

        Section("Orçamento e planejamento") {
            kindRow(.distribution)
            kindRow(.pots)
            kindRow(.accounts)
            kindRow(.scheduledLoans)
        }

        Section {
            kindRow(.bundle)
        } header: {
            Text("Pacote completo")
        } footer: {
            if let problem { Hint(problem, alert: true) }
            else { Text("Nada é gravado antes da sua conferência.") }
        }
    }

    private func kindRow(_ kind: ImportKind) -> some View {
        Button {
            problem = nil
            chosenKind = kind
            if kind == .invoice {
                let cards = model.activeAccounts.filter(\.isCard)
                if !cards.contains(where: { $0.id == state.usualAccount }) {
                    state.usualAccount = cards.count == 1 ? cards[0].id : ""
                }
            } else if kind == .statement {
                let cash = model.activeAccounts.filter { !$0.isCard }
                if !cash.contains(where: { $0.id == state.usualAccount }) {
                    state.usualAccount = cash.count == 1 ? cash[0].id : ""
                }
            }
        } label: {
            HStack(spacing: 12) {
                Seal(symbol: kind.symbol, color: kind.color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.title).fontWeight(.semibold).foregroundStyle(Color.primary)
                    Text(kind.subtitle).font(.footnote).foregroundStyle(Color.soft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.soft)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func kindSetupContent(kind: ImportKind, openAccounts: [Account]) -> some View {
        let filteredAccounts: [Account] = {
            switch kind {
            case .invoice: openAccounts.filter(\.isCard)
            case .statement: openAccounts.filter { !$0.isCard }
            default: openAccounts
            }
        }()

        Section {
            Panel(color: kind.color) {
                VStack(spacing: 8) {
                    Image(systemName: kind.symbol)
                        .font(.system(size: 36))
                        .accessibilityHidden(true)
                    Text(kind.title).font(.title3.weight(.bold))
                    Text(kind.hint).font(.subheadline).multilineTextAlignment(.center)
                }
            }
        }

        Section {
            if kind.acceptsAccountBeforeFile && !filteredAccounts.isEmpty {
                AccountPicker(
                    title: kind == .invoice ? "Cartão" : kind == .statement ? "Conta" : "Conta ou cartão",
                    symbol: kind == .invoice ? "creditcard" : "building.columns",
                    accounts: filteredAccounts,
                    selection: $state.usualAccount
                )
            }
            Button(kind.pickButtonTitle, systemImage: "doc.badge.plus") { picking = true }
                .disabled(reading)
            DisclosureGroup(kind.pasteTitle, isExpanded: $pasting) {
                TextField("Cole o JSON aqui", text: $pasted, axis: .vertical)
                    .lineLimit(3...8)
                    .font(.callout.monospaced())
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("Ler conteúdo") {
                    appendTexts([(nil, pasted)])
                    pasted = ""
                }
                .disabled(reading || pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if reading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Lendo arquivo...")
                        .font(.footnote)
                        .foregroundStyle(Color.soft)
                }
            }
        } footer: {
            if let problem { Hint(problem, alert: true) }
            else { Text("Se o arquivo tiver mais de um tipo (por exemplo, fatura e distribuição), o app reconhece tudo automaticamente.") }
        }
    }

    // ---------- estado carregado: seções e controles específicos por tipo ----------

    @ViewBuilder
    private func loadedContent(
        p: ImportBatchPlan,
        lineContext: ImportLineContext,
        present: [SectionCount],
        filter: LoadedSection?,
        openAccounts: [Account],
        cashItems: [BatchItem],
        cardItems: [BatchItem],
        potItems: [BatchItem],
        statementFiles: [BatchFilePlan],
        invoiceFiles: [BatchFilePlan],
        looseFiles: [BatchFilePlan],
        schedItems: [BatchItem],
        loanItems: [BatchItem]
    ) -> some View {
        // 1. Painel de topo adaptado ao tipo importado
        Section {
            heroPanel(
                p: p,
                present: present,
                cashItems: cashItems,
                cardItems: cardItems,
                potItems: potItems,
                statementFiles: statementFiles,
                invoiceFiles: invoiceFiles,
                looseFiles: looseFiles,
                schedItems: schedItems,
                loanItems: loanItems
            )
        }

        // 2. Filtro por tipo quando o lote traz mais de uma categoria
        if present.count > 1 {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        filterChip(title: "Tudo", symbol: "square.grid.2x2", color: .brand, selected: filter == nil) {
                            activeFilter = nil
                        }
                        ForEach(present) { entry in
                            filterChip(
                                title: "\(entry.section.title) (\(entry.count))",
                                symbol: entry.section.symbol,
                                color: entry.section.color,
                                selected: filter == entry.section
                            ) {
                                activeFilter = filter == entry.section ? nil : entry.section
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                .listRowBackground(Color.clear)
            }
        }

        // 3. Arquivos carregados + adicionar mais / colar
        Section {
            HStack {
                Label(
                    state.files.count == 1 ? (state.files[0].fileName ?? "1 arquivo carregado") : "\(state.files.count) arquivos carregados",
                    systemImage: "doc.on.doc"
                )
                .font(.footnote)
                .foregroundStyle(Color.soft)
                Spacer()
                Button("Trocar / Limpar", role: .destructive) { clear() }
                    .font(.footnote)
            }
            Button("Adicionar mais arquivos", systemImage: "doc.badge.plus") { picking = true }
                .disabled(reading)
            DisclosureGroup("Colar outro JSON", isExpanded: $pasting) {
                TextField("Cole aqui", text: $pasted, axis: .vertical)
                    .lineLimit(3...8)
                    .font(.callout.monospaced())
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("Ler") {
                    appendTexts([(nil, pasted)])
                    pasted = ""
                }
                .disabled(reading || pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if reading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Lendo arquivo...")
                        .font(.footnote)
                        .foregroundStyle(Color.soft)
                }
            }
            if !openAccounts.isEmpty && needsUsualAccount(p) {
                AccountPicker(title: "Conta ou cartão", symbol: "building.columns", accounts: openAccounts, selection: $state.usualAccount)
            }
            if canFlip(p) {
                Toggle("Gasto é valor positivo", isOn: Binding {
                    state.flipOverride ?? p.files.first?.flip ?? false
                } set: { state.flipOverride = $0 })
            }
        } footer: {
            if let problem { Hint(problem, alert: true) }
            else if p.unresolvedDistributionDuplicates > 0 {
                Hint("Há linhas repetidas na distribuição. Escolha abaixo qual valor usar (sem somar).", alert: true)
            } else if p.files.contains(where: \.needsAccountChoice) {
                Hint("Escolha acima a conta ou o cartão que recebe os lançamentos sem cabeçalho.", alert: true)
            } else if p.bad > 0 {
                Hint("\(p.bad) \(p.bad == 1 ? "item recusado" : "itens recusados"). Veja o motivo abaixo.", alert: true)
            } else if !p.warnings.isEmpty {
                Hint("\(p.warnings.count) \(p.warnings.count == 1 ? "aviso" : "avisos") para conferir abaixo.", alert: true)
            }
        }

        // 4. Erros estruturais e contas/cartões faltantes (sempre visíveis)
        if !p.fileErrors.isEmpty {
            Section("Arquivos com erro") {
                ForEach(p.fileErrors) { err in
                    VStack(alignment: .leading, spacing: 2) {
                        if let name = err.fileName { Text(name).font(.headline) }
                        Hint(err.message, alert: true).font(.footnote)
                    }
                }
            }
        }

        if !p.missing.isEmpty {
            Section("Contas e cartões que faltam") {
                ForEach(p.missing) { m in
                    MissingAccountRow(
                        missing: missingBinding(for: m),
                        existing: p.staged.accountList.filter { !$0.archived && $0.type == m.type }
                    )
                }
            }
        }

        // 5. Seções específicas por tipo (filtráveis quando há múltiplos tipos)
        Group {
            if !cashItems.isEmpty && (filter == nil || filter == .accounts) {
                Section {
                    ForEach(cashItems) { item in
                        TypedItemRow(
                            item: item,
                            existingSameType: existingAccounts(for: item, in: p.staged),
                            resolution: Binding { state.itemResolutions[item.id] } set: { state.itemResolutions[item.id] = $0 },
                            on: itemToggleBinding(item)
                        )
                    }
                } header: {
                    sectionHeader("Contas bancárias (\(cashItems.count))", items: cashItems)
                }
            }

            if !cardItems.isEmpty && (filter == nil || filter == .cards) {
                Section {
                    ForEach(cardItems) { item in
                        TypedItemRow(
                            item: item,
                            existingSameType: existingAccounts(for: item, in: p.staged),
                            resolution: Binding { state.itemResolutions[item.id] } set: { state.itemResolutions[item.id] = $0 },
                            on: itemToggleBinding(item)
                        )
                    }
                } header: {
                    sectionHeader("Cartões de crédito (\(cardItems.count))", items: cardItems)
                }
            }

            if !p.groupOrder.isEmpty && (filter == nil || filter == .pots) {
                Section {
                    Text(p.groupOrder.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: " · "))
                        .font(.subheadline)
                } header: {
                    Text("Ordem dos grupos")
                } footer: {
                    Text("Grupos fora da lista ficam no fim; grupos vazios somem do Plano.")
                }
            }

            if !potItems.isEmpty && (filter == nil || filter == .pots) {
                Section {
                    ForEach(potItems) { item in
                        TypedItemRow(
                            item: item,
                            existingSameType: [],
                            staged: p.staged,
                            resolution: .constant(nil),
                            on: itemToggleBinding(item)
                        )
                    }
                } header: {
                    sectionHeader("Potes e caixinhas (\(potItems.count))", items: potItems)
                }
            }
        }

        Group {
            if !statementFiles.isEmpty && (filter == nil || filter == .statements) {
                ForEach(statementFiles) { f in
                    Section {
                        statementSummaryRow(f)
                        ForEach(f.rows) { row in
                            ImportLine(
                                row: row,
                                context: lineContext,
                                isInvoice: false,
                                edit: editBinding(fileIndex: f.fileIndex, rowId: row.id)
                            )
                        }
                    } header: {
                        Text(fileHeader(f))
                    } footer: {
                        Text(fileTally(f))
                    }
                }
            }

            if !invoiceFiles.isEmpty && (filter == nil || filter == .invoices) {
                ForEach(invoiceFiles) { f in
                    Section {
                        invoiceSummaryRow(f)
                        ForEach(f.rows) { row in
                            ImportLine(
                                row: row,
                                context: lineContext,
                                isInvoice: true,
                                edit: editBinding(fileIndex: f.fileIndex, rowId: row.id)
                            )
                        }
                    } header: {
                        Text(fileHeader(f))
                    } footer: {
                        Text(fileTally(f))
                    }
                }
            }

            if !looseFiles.isEmpty && (filter == nil || filter == .expenses) {
                ForEach(looseFiles) { f in
                    Section {
                        ForEach(f.rows) { row in
                            ImportLine(
                                row: row,
                                context: lineContext,
                                isInvoice: f.resolvedAccountId.map { lineContext.isCard($0) } ?? false,
                                edit: editBinding(fileIndex: f.fileIndex, rowId: row.id)
                            )
                        }
                    } header: {
                        Text(f.fileName ?? "Gastos e lançamentos")
                    } footer: {
                        Text(fileTally(f))
                    }
                }
            }
        }

        Group {
            if !schedItems.isEmpty && (filter == nil || filter == .schedules) {
                Section {
                    ForEach(schedItems) { item in
                        TypedItemRow(
                            item: item,
                            existingSameType: [],
                            resolution: .constant(nil),
                            on: itemToggleBinding(item)
                        )
                    }
                } header: {
                    sectionHeader("Agendados e contas fixas (\(schedItems.count))", items: schedItems)
                }
            }

            if !loanItems.isEmpty && (filter == nil || filter == .loans) {
                Section {
                    ForEach(loanItems) { item in
                        TypedItemRow(
                            item: item,
                            existingSameType: [],
                            resolution: .constant(nil),
                            on: itemToggleBinding(item)
                        )
                    }
                } header: {
                    sectionHeader("Empréstimos (\(loanItems.count))", items: loanItems)
                }
            }

            if !p.distributionMonths.isEmpty && (filter == nil || filter == .distribution) {
                ForEach(p.distributionMonths) { m in
                    Section {
                        DistributionMonthSummaryRow(month: m)
                        ForEach(m.duplicates) { group in
                            DistributionDuplicateRow(
                                group: group,
                                rows: m.rows.filter { group.rowIds.contains($0.id) },
                                choice: Binding { state.distributionDuplicates[group.id] } set: { state.distributionDuplicates[group.id] = $0 }
                            )
                        }
                        ForEach(m.rows) { row in
                            DistributionImportLine(
                                row: row,
                                staged: p.staged,
                                resolution: Binding { state.distributionResolutions[row.id] } set: { state.distributionResolutions[row.id] = $0 },
                                on: Binding { row.on } set: { on in
                                    if on { state.disabledDistributions.remove(row.id) } else { state.disabledDistributions.insert(row.id) }
                                }
                            )
                        }
                    } header: {
                        Text("Distribuição · \(monthLong(m.month).capitalizedFirst)")
                    } footer: {
                        Text("O valor novo substitui o que estava distribuído no mês, sem criar lançamentos.")
                    }
                }
            }

            // 6. Itens recusados com motivo
            if !p.rejected.isEmpty {
                Section("Itens recusados (\(p.rejected.count))") {
                    ForEach(p.rejected) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(item.title).fontWeight(.medium)
                                if let fn = item.fileName, state.files.count > 1 {
                                    Spacer()
                                    Text(fn).font(.caption).foregroundStyle(Color.soft)
                                }
                            }
                            Text(item.reason).font(.footnote).foregroundStyle(Color.miss)
                        }
                    }
                }
            }
        }
    }

    // ---------- painel de topo adaptativo ----------

    @ViewBuilder
    private func heroPanel(
        p: ImportBatchPlan,
        present: [SectionCount],
        cashItems: [BatchItem],
        cardItems: [BatchItem],
        potItems: [BatchItem],
        statementFiles: [BatchFilePlan],
        invoiceFiles: [BatchFilePlan],
        looseFiles: [BatchFilePlan],
        schedItems: [BatchItem],
        loanItems: [BatchItem]
    ) -> some View {
        if present.count == 1, let only = present.first?.section {
            switch only {
            case .invoices:
                let active = invoiceFiles.flatMap(\.rows).filter { $0.on && !$0.blocked }
                let net = active.reduce(0) { sum, row in
                    let one = row.tx.n > 1 ? Engine.parcels(row.tx.v, row.tx.n)[row.tx.first - 1] : row.tx.v
                    return sum + (row.tx.kind == .refund ? -one : one)
                }
                let firstCard = invoiceFiles.first?.accountName ?? "Cartão"
                let cardColor = CardColor.of(firstCard)
                let gapOk = invoiceFiles.allSatisfy { ($0.gap ?? 0) == 0 }
                let title = invoiceFiles.count == 1 ? fileHeader(invoiceFiles[0]) : "\(invoiceFiles.count) faturas de cartão"
                TotalPanel(
                    title: title,
                    value: net,
                    note: "\(active.count) itens marcados · " + (gapOk ? "Soma bate com o total" : "Confira a diferença abaixo"),
                    color: cardColor.1,
                    water: cardColor.0
                )
            case .statements:
                let active = statementFiles.flatMap(\.rows).filter { $0.on && !$0.blocked }
                let inflows = active.filter { $0.tx.kind == .income }.reduce(0) { $0 + $1.tx.v }
                let outflows = active.filter { $0.tx.kind == .expense || $0.tx.kind == .transfer }.reduce(0) { $0 + $1.tx.v }
                let title = statementFiles.count == 1 ? fileHeader(statementFiles[0]) : "\(statementFiles.count) extratos de conta"
                Panel(color: .band) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(title, systemImage: "building.columns.fill").font(.subheadline.weight(.semibold))
                        HStack(spacing: 16) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Entradas").font(.caption).opacity(0.8)
                                Text("+\(reais(inflows))").font(.title3.weight(.bold)).monospacedDigit()
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Saídas").font(.caption).opacity(0.8)
                                Text("-\(reais(outflows))").font(.title3.weight(.bold)).monospacedDigit()
                            }
                            Spacer()
                        }
                        Text("\(active.count) de \(statementFiles.flatMap(\.rows).count) lançamentos marcados")
                            .font(.footnote).opacity(0.9)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            case .distribution:
                let first = p.distributionMonths.first
                let color: Color = p.exceedsFree ? .miss : .band
                Panel(color: color) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(
                            p.distributionMonths.count == 1
                                ? "Distribuição · \(monthLong(first?.month ?? "").capitalizedFirst)"
                                : "Distribuição em \(p.distributionMonths.count) meses",
                            systemImage: "drop.fill"
                        )
                        .font(.subheadline.weight(.semibold))
                        if let m = first, p.distributionMonths.count == 1 {
                            Text("Livre para distribuir").font(.caption).opacity(0.85)
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(reais(m.freeBefore)).font(.title3.weight(.semibold)).opacity(0.8).monospacedDigit()
                                Image(systemName: "arrow.right").font(.subheadline)
                                Text(reais(m.freeAfter)).font(.title2.weight(.bold)).monospacedDigit()
                            }
                            if m.exceedsFree {
                                Text("Faltam \(reais(m.shortfall)) — nada será cortado sem sua confirmação.")
                                    .font(.footnote.weight(.semibold))
                            } else {
                                Text("\(p.activeDistributionCount) de \(p.allDistributions.count) linhas marcadas")
                                    .font(.footnote).opacity(0.9)
                            }
                        } else {
                            Text("\(p.activeDistributionCount) de \(p.allDistributions.count) linhas marcadas")
                                .font(.title3.weight(.bold))
                            if p.exceedsFree {
                                Text("Passa do dinheiro livre em pelo menos um mês. Confira abaixo.")
                                    .font(.footnote.weight(.semibold))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            case .pots:
                let activePots = potItems.filter { $0.on && $0.problem == nil }
                let saved = activePots.reduce(0) { sum, it in
                    if case .pot(let r) = it.item.what, !it.known { return sum + r.saved }
                    return sum
                }
                let headline = potItems.isEmpty
                    ? (p.groupOrder.count == 1 ? "1 grupo na ordem" : "\(p.groupOrder.count) grupos na ordem")
                    : "\(activePots.count) de \(potItems.count) potes"
                Panel(color: .potGreen) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Potes e caixinhas", systemImage: "shippingbox.fill").font(.subheadline.weight(.semibold))
                        Text(headline).font(.title2.weight(.bold))
                        Text(saved > 0 ? "Total guardado nos potes novos: \(reais(saved))" : "Confira grupos e metas abaixo antes de importar.")
                            .font(.footnote).opacity(0.92)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            case .accounts, .cards:
                let activeAcc = (cashItems + cardItems).filter { $0.on && $0.problem == nil }
                let totalBal = activeAcc.reduce(0) { sum, it in
                    if case .account(let r) = it.item.what, r.type == .cash { return sum + r.balance }
                    return sum
                }
                Panel(color: only == .cards ? .potIndigo : .potTeal) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(only == .cards ? "Cartões de crédito" : "Contas bancárias", systemImage: only.symbol).font(.subheadline.weight(.semibold))
                        Text("\(activeAcc.count) de \(cashItems.count + cardItems.count) selecionados").font(.title2.weight(.bold))
                        if only == .accounts {
                            Text("Soma dos saldos iniciais: \(reais(totalBal))").font(.footnote).opacity(0.92).monospacedDigit()
                        } else {
                            Text("Confira fechamento, vencimento e faturas abaixo.").font(.footnote).opacity(0.92)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            case .expenses:
                let onRows = looseFiles.flatMap(\.rows).filter { $0.on && !$0.blocked }
                let totalExp = onRows.filter { $0.tx.kind == .expense }.reduce(0) { $0 + $1.tx.v }
                TotalPanel(
                    title: "\(onRows.count) de \(looseFiles.flatMap(\.rows).count) lançamentos",
                    value: totalExp,
                    note: "Total em gastos",
                    color: .band
                )
            case .schedules, .loans:
                let active = (schedItems + loanItems).filter { $0.on && $0.problem == nil }
                Panel(color: only.color) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(only.title, systemImage: only.symbol).font(.subheadline.weight(.semibold))
                        Text("\(active.count) de \(schedItems.count + loanItems.count) selecionados").font(.title2.weight(.bold))
                        Text("Confira valores e datas abaixo antes de importar.").font(.footnote).opacity(0.92)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else {
            let parts = present.map { "\($0.count) \($0.section.title.lowercased())" }
            Panel(color: p.exceedsFree ? .miss : .band) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Conferência por tipo", systemImage: "square.stack.3d.up.fill").font(.subheadline.weight(.semibold))
                    Text(parts.isEmpty ? "Confira os avisos abaixo" : parts.joined(separator: " · "))
                        .font(.headline.weight(.bold))
                    Text(p.exceedsFree
                         ? "A distribuição passa do dinheiro livre. Confira a aba Distribuição antes de importar."
                         : "Toque em um tipo abaixo para filtrar ou revise tudo na ordem de gravação.")
                        .font(.footnote).opacity(0.9)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // ---------- sub-blocos de resumo ----------

    private func filterChip(title: String, symbol: String, color: Color, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .foregroundStyle(selected ? .white : Color.primary)
                .background(selected ? color : Color.card, in: .capsule)
                .overlay {
                    Capsule().strokeBorder(selected ? color : Color.soft.opacity(0.25), lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    private func sectionHeader(_ title: String, items: [BatchItem]) -> some View {
        let toggleable = items.filter { $0.problem == nil }
        let allOn = !toggleable.isEmpty && toggleable.allSatisfy(\.on)
        return HStack {
            Text(title)
            Spacer()
            if toggleable.count > 1 {
                Button(allOn ? "Desmarcar" : "Marcar todos") {
                    for it in toggleable {
                        if allOn { state.disabledItems.insert(it.id) } else { state.disabledItems.remove(it.id) }
                    }
                }
                .font(.caption.weight(.semibold))
                .textCase(nil)
            }
        }
    }

    @ViewBuilder
    private func invoiceSummaryRow(_ f: BatchFilePlan) -> some View {
        let onRows = f.rows.filter { $0.on && !$0.blocked }
        let charges = onRows.filter { $0.tx.kind == .expense }.reduce(0) { $0 + ($1.tx.n > 1 ? Engine.parcels($1.tx.v, $1.tx.n)[$1.tx.first - 1] : $1.tx.v) }
        let refunds = onRows.filter { $0.tx.kind == .refund }.reduce(0) { $0 + ($1.tx.n > 1 ? Engine.parcels($1.tx.v, $1.tx.n)[$1.tx.first - 1] : $1.tx.v) }
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Compras: \(reais(charges))", systemImage: "creditcard")
                    .font(.footnote.weight(.semibold))
                if refunds > 0 {
                    Text("· Estornos: -\(reais(refunds))")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.good)
                }
            }
            .monospacedDigit()
            if let gap = f.gap {
                if gap == 0 {
                    Label("A soma bate com o total da fatura", systemImage: "checkmark.circle.fill")
                        .font(.footnote).foregroundStyle(Color.good)
                } else {
                    Label("Diferença de \(reais(abs(gap))) em relação ao total da fatura", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(Color.miss)
                }
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func statementSummaryRow(_ f: BatchFilePlan) -> some View {
        let onRows = f.rows.filter { $0.on && !$0.blocked }
        let inflows = onRows.filter { $0.tx.kind == .income }.reduce(0) { $0 + $1.tx.v }
        let outflows = onRows.filter { $0.tx.kind == .expense || $0.tx.kind == .transfer }.reduce(0) { $0 + $1.tx.v }
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Text("Entradas: +\(reais(inflows))").font(.footnote.weight(.semibold)).foregroundStyle(Color.good)
                Text("Saídas: -\(reais(outflows))").font(.footnote.weight(.semibold))
            }
            .monospacedDigit()
            if let gap = f.gap {
                if gap == 0 {
                    Label("A soma bate com o saldo final do extrato", systemImage: "checkmark.circle.fill")
                        .font(.footnote).foregroundStyle(Color.good)
                } else {
                    Label("Diferença de \(reais(abs(gap))) em relação ao saldo final", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(Color.miss)
                }
            }
        }
        .padding(.vertical, 2)
    }

    // ---------- helpers ----------

    private func presentSections(
        cash: [BatchItem],
        cards: [BatchItem],
        pots: [BatchItem],
        groupOrderCount: Int,
        statements: [BatchFilePlan],
        invoices: [BatchFilePlan],
        loose: [BatchFilePlan],
        schedules: [BatchItem],
        loans: [BatchItem],
        dist: [DistributionMonthPlan]
    ) -> [SectionCount] {
        var out: [SectionCount] = []
        if !cash.isEmpty { out.append(SectionCount(section: .accounts, count: cash.count)) }
        if !cards.isEmpty { out.append(SectionCount(section: .cards, count: cards.count)) }
        if !pots.isEmpty || groupOrderCount > 0 { out.append(SectionCount(section: .pots, count: pots.isEmpty ? groupOrderCount : pots.count)) }
        if !statements.isEmpty { out.append(SectionCount(section: .statements, count: statements.flatMap(\.rows).count)) }
        if !invoices.isEmpty { out.append(SectionCount(section: .invoices, count: invoices.flatMap(\.rows).count)) }
        if !loose.isEmpty { out.append(SectionCount(section: .expenses, count: loose.flatMap(\.rows).count)) }
        if !schedules.isEmpty { out.append(SectionCount(section: .schedules, count: schedules.count)) }
        if !loans.isEmpty { out.append(SectionCount(section: .loans, count: loans.count)) }
        if !dist.isEmpty { out.append(SectionCount(section: .distribution, count: dist.flatMap(\.rows).count)) }
        return out
    }

    private func sheetTitle(present: [SectionCount]) -> String {
        if !hasFiles { return chosenKind?.sheetTitle ?? "Importar" }
        if present.count == 1, let only = present.first?.section {
            return "Importar " + only.title.lowercased()
        }
        return "Conferir importação"
    }

    private func clear() {
        let usual = state.usualAccount
        loadGeneration += 1
        state = ImportBatchState(files: [], usualAccount: usual)
        cachedPlan = nil
        plannedKey = nil
        lineContext = nil
        planning = false
        activeFilter = nil
        problem = nil
    }

    private nonisolated static func parseInputs(_ inputs: [(String?, String)]) -> (files: [ImportFile], badOnly: Int) {
        var parsed: [ImportFile] = []
        var badOnly = 0
        for (name, raw) in inputs {
            var f = Importer.read(raw)
            f.fileName = name
            if f.error != nil || !f.rows.isEmpty || !f.items.isEmpty || !f.distributions.isEmpty || !f.groupOrder.isEmpty || !f.rejected.isEmpty {
                parsed.append(f)
            } else if f.bad > 0 {
                badOnly += f.bad
            }
        }
        return (parsed, badOnly)
    }

    private func loadFiles(_ urls: [URL]) {
        let gen = loadGeneration
        readingTasks += 1
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                let loaded: [(String?, String)] = urls.compactMap { url in
                    guard let data = try? readFile(url) else { return nil }
                    return (url.lastPathComponent, Importer.decode(data))
                }
                return Self.parseInputs(loaded)
            }.value
            readingTasks -= 1
            guard gen == loadGeneration else { return }
            applyParsed(result.files, badOnly: result.badOnly)
        }
    }

    private func appendTexts(_ inputs: [(String?, String)]) {
        let gen = loadGeneration
        readingTasks += 1
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Self.parseInputs(inputs)
            }.value
            readingTasks -= 1
            guard gen == loadGeneration else { return }
            applyParsed(result.files, badOnly: result.badOnly)
        }
    }

    private func applyParsed(_ parsed: [ImportFile], badOnly: Int) {
        if !parsed.isEmpty {
            state.files.append(contentsOf: parsed)
            problem = nil
            pasting = false
        } else if state.files.isEmpty {
            problem = badOnly > 0
                ? "Não consegui ler nenhum item. Se for uma cópia do Alexmoney, use Restaurar cópia."
                : "Não encontrei dados para importar. Use OFX, CSV ou um JSON válido; PDF ainda não funciona."
        }
    }

    private func needsUsualAccount(_ p: ImportBatchPlan) -> Bool {
        let unnamedFile = state.files.contains { !$0.rows.isEmpty && $0.source == nil }
        let unnamedSchedule = state.files.contains { f in f.items.contains { if case .schedule(let s) = $0.what { s.acc == nil } else { false } } }
        return unnamedFile || unnamedSchedule || p.files.contains(where: \.needsAccountChoice)
    }

    private func canFlip(_ p: ImportBatchPlan) -> Bool {
        guard state.files.count == 1, let f = state.files.first, f.source == nil else { return false }
        let loose = f.rows.filter { $0.kind == nil }
        return !loose.isEmpty && (p.staged.isCard(p.defaultAccount) || loose[0].json)
    }

    private func existingAccounts(for item: BatchItem, in staged: Budget) -> [Account] {
        guard case .account(let r) = item.item.what else { return [] }
        return staged.accountList.filter { !$0.archived && $0.type == r.type }
    }

    private func itemToggleBinding(_ item: BatchItem) -> Binding<Bool> {
        Binding {
            !state.disabledItems.contains(item.id) && item.problem == nil
        } set: { on in
            if on { state.disabledItems.remove(item.id) } else { state.disabledItems.insert(item.id) }
        }
    }

    private func missingBinding(for m: MissingAccount) -> Binding<MissingAccount> {
        Binding { state.missing[m.id] ?? m } set: { state.missing[m.id] = $0 }
    }

    private func editBinding(fileIndex: Int, rowId: Int) -> Binding<BatchRowEdit> {
        let key = BatchRowKey(fileIndex: fileIndex, rowId: rowId)
        return Binding { state.rowEdits[key] ?? BatchRowEdit() } set: { state.rowEdits[key] = $0 }
    }

    private func fileHeader(_ f: BatchFilePlan) -> String {
        if let acc = f.accountName {
            if f.source == .invoice, let inv = f.invoiceMonth { return "Fatura \(acc) · \(monthShort(inv))" }
            return f.source == .statement ? "Extrato \(acc)" : acc
        }
        return f.fileName ?? "Lançamentos"
    }

    private func fileTally(_ f: BatchFilePlan) -> String {
        let on = f.rows.filter { $0.on && !$0.blocked }.count
        let skipped = f.rows.filter { $0.skip != nil }.count
        return "\(f.rows.count) linhas, \(skipped) já lançadas ou ignoradas. Vou importar \(on)."
    }

    private func overFreeMessage(_ p: ImportBatchPlan) -> String {
        let parts = p.distributionMonths.filter(\.exceedsFree).map { m in
            "\(monthLong(m.month)): faltam \(reais(m.shortfall))"
        }
        return "O total distribuído passa do dinheiro livre (\(parts.joined(separator: "; "))). Os valores não serão cortados e o livre ficará negativo. Deseja importar mesmo assim?"
    }

    private func summary(_ p: ImportBatchPlan) -> String {
        var done: [String] = []
        let rows = p.activeRowCount
        let items = p.activeItemCount
        let dists = p.activeDistributionCount
        if rows > 0 { done.append(rows == 1 ? "1 lançamento" : "\(rows) lançamentos") }
        if items > 0 { done.append(items == 1 ? "1 item" : "\(items) itens") }
        if dists > 0 { done.append(dists == 1 ? "1 distribuição" : "\(dists) distribuições") }
        if done.isEmpty && !p.groupOrder.isEmpty { done.append("ordem dos grupos") }
        return "Importado: " + done.joined(separator: ", ")
    }
}

// ---------- linhas específicas por tipo ----------

/// Cria ou vincula uma conta ou cartão citado no arquivo que ainda não existe no app.
private struct MissingAccountRow: View {
    @Binding var missing: MissingAccount
    var existing: [Account]

    private enum Mode: Hashable { case create, existing, expense }

    private var mode: Binding<Mode> {
        Binding {
            switch missing.action {
            case .create: .create
            case .useExisting: .existing
            case .asExpense: .expense
            }
        } set: { next in
            switch next {
            case .create: missing.action = .create
            case .existing: missing.action = .useExisting(existing.first?.id ?? "")
            case .expense: missing.action = .asExpense; missing.confirmed = false
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Seal(symbol: missing.type == .card ? "creditcard.fill" : "building.columns.fill", color: missing.type == .card ? .potIndigo : .potTeal)
                Text("\"\(missing.rawName)\" não está no app").font(.headline)
            }
            Picker("O que fazer", selection: mode) {
                Text(missing.type == .card ? "Criar cartão" : "Criar conta").tag(Mode.create)
                if missing.fromTransfer { Text("Lançar como gasto").tag(Mode.expense) }
                if !existing.isEmpty { Text(missing.type == .card ? "Usar cartão existente" : "Usar conta existente").tag(Mode.existing) }
            }
            .pickerStyle(.menu)

            switch missing.action {
            case .create:
                TextRow(title: "Nome", symbol: "character.cursor.ibeam", text: $missing.name, prompt: missing.rawName)
                if missing.type == .cash {
                    AmountField(title: "Saldo inicial", symbol: "banknote", value: $missing.balance)
                    DateRow(title: "Data do saldo", symbol: "calendar", date: $missing.date)
                } else {
                    DayField(title: "Dia do fechamento", symbol: "calendar.badge.clock", value: $missing.close)
                    DayField(title: "Dia do vencimento", symbol: "calendar.badge.exclamationmark", value: $missing.due)
                }
                if let err = missing.validationError { Hint(err, alert: true).font(.footnote) }
                Toggle("Confirmar criação", isOn: $missing.confirmed)
                    .disabled(!missing.canConfirmCreate)
            case .useExisting(let id):
                AccountPicker(
                    title: missing.type == .card ? "Cartão" : "Conta",
                    symbol: missing.type == .card ? "creditcard" : "building.columns",
                    accounts: existing,
                    selection: Binding { id } set: { missing.action = .useExisting($0) }
                )
            case .asExpense:
                Text("O pagamento entra como gasto comum, sem criar cartão.").font(.footnote).foregroundStyle(Color.soft)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Linha visual diferenciada para conta, cartão, pote, empréstimo ou agendado.
private struct TypedItemRow: View {
    var item: BatchItem
    var existingSameType: [Account]
    var staged: Budget? = nil
    @Binding var resolution: ItemResolution?
    @Binding var on: Bool
    @State private var customName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $on) {
                HStack(spacing: 12) {
                    Seal(symbol: icon.symbol, color: icon.color)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(title).fontWeight(.medium)
                            if item.problem == nil {
                                Text(item.known ? "Atualiza" : "Novo")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .foregroundStyle(item.known ? Color.soft : icon.color)
                                    .background((item.known ? Color.soft : icon.color).opacity(0.14), in: .capsule)
                            }
                        }
                        Text(item.problem ?? detail)
                            .font(.footnote)
                            .foregroundStyle(item.problem == nil ? Color.soft : Color.miss)
                            .monospacedDigit()
                        if item.problem == nil, let w = item.warning {
                            Label(w, systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(Color.potOrange)
                        }
                    }
                }
            }
            .disabled(item.problem != nil)

            if item.collision, case .account(let r) = item.item.what {
                let suggestion = r.type == .card ? "\(r.name) cartão" : Importer.cashName(r.name)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Já existe \(r.type == .card ? "uma conta" : "um cartão") com este nome. Renomeie ou escolha existente:")
                        .font(.footnote).foregroundStyle(Color.miss)
                    HStack {
                        TextField("Novo nome", text: $customName)
                            .textFieldStyle(.roundedBorder)
                            .onAppear { if customName.isEmpty { customName = suggestion } }
                        Button("Renomear") { resolution = .rename(customName) }
                            .buttonStyle(.bordered)
                            .disabled(customName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if !existingSameType.isEmpty {
                        Menu("Usar \(r.type == .card ? "cartão" : "conta") existente") {
                            ForEach(existingSameType) { a in
                                Button(a.label) { resolution = .useExisting(a.id) }
                            }
                        }
                        .font(.subheadline)
                    }
                }
            }
        }
    }

    private var icon: (symbol: String, color: Color) {
        switch item.item.what {
        case .account(let r):
            return r.type == .card ? ("creditcard.fill", CardColor.of(r.name).0) : ("building.columns.fill", Color.potTeal)
        case .pot(let r):
            let resolvedPot = staged?.pot(named: r.name) ?? Pot(name: r.name, icon: r.icon)
            let found = PotIcon.find(PotIcon.key(resolvedPot.id, resolvedPot))
            return (found.symbol, found.color)
        case .loan:
            return ("banknote.fill", Color.potPink)
        case .schedule(let r):
            return r.kind == .income ? ("arrow.down.left", Color.good) : ("calendar.badge.clock", Color.potBrown)
        }
    }

    private var title: String {
        switch item.item.what {
        case .account(let r): r.name
        case .pot(let r): r.name
        case .loan(let r): r.name
        case .schedule(let r): r.desc.isEmpty ? TxRow.title(r.kind) : r.desc
        }
    }

    private var detail: String {
        switch item.item.what {
        case .account(let r): accountDetail(r)
        case .pot(let r): potDetail(r)
        case .loan(let r): loanDetail(r)
        case .schedule(let r): scheduleDetail(r)
        }
    }

    private func accountDetail(_ r: AlexmoneyCore.AccountRow) -> String {
        if r.type == .cash {
            return "Saldo inicial \(reais(r.balance))" + (r.date.map { " em \(dayNumeric($0))" } ?? "")
        }
        var out = ["Fecha dia \(r.close)", "vence dia \(r.due)"]
        if r.closed > 0 { out.append("fechada \(reais(r.closed))") }
        if r.open > 0 { out.append("aberta \(reais(r.open))") }
        if let m = r.minPct { out.append("mín. \(percentText(m))%") }
        if let j = r.rate { out.append("juros \(percentText(j))% a.m.") }
        return out.joined(separator: " · ")
    }

    private func potDetail(_ r: PotRow) -> String {
        var out: [String] = []
        if let g = r.group { out.append(g) }
        if let ord = r.order { out.append("posição \(ord)") }
        if let g = r.goal {
            switch g.t {
            case .month: out.append("meta \(reais(g.v))/mês")
            case .refill: out.append("completar até \(reais(g.v))")
            case .by: out.append("juntar \(reais(g.v)) até \(monthShort(g.by ?? ""))")
            }
        }
        if r.saved > 0 && !item.known { out.append("\(reais(r.saved)) guardados") }
        return out.isEmpty ? "Pote de orçamento" : out.joined(separator: " · ")
    }

    private func loanDetail(_ r: LoanRow) -> String {
        var out = [(r.left == 1 ? "1 parcela de " : "\(r.left) parcelas de ") + reais(r.parcel)]
        if let day = r.day { out.append("dia \(day)") }
        if let rate = r.rate { out.append("\(percentText(rate))% a.m.") }
        return out.joined(separator: " · ")
    }

    private func scheduleDetail(_ r: ScheduleRow) -> String {
        let how: String
        switch r.freq {
        case .once: how = "uma vez em \(dayNumeric(r.next))"
        case .week: how = "toda semana"
        case .month: how = "todo mês, dia \(Dates.day(r.next))"
        case .year: how = "todo ano em \(dayShort(r.next))"
        }
        return "\(reais(r.kind == .income ? r.v : -r.v)) · \(how)"
    }
}

/// Dados pré-computados do orçamento encenado para cada linha de lançamento, sem copiar `Budget` nem reordenar potes.
private struct ImportLineContext: Sendable {
    var potGroups: PotGroups
    var cats: [String: Pot]
    var accounts: [String: Account]
    var hasTaxCat: Bool

    init(staged: Budget, potGroups: PotGroups) {
        self.potGroups = potGroups
        self.cats = staged.cats
        self.accounts = staged.accounts
        self.hasTaxCat = staged.settings.taxCat != nil
    }

    func isCard(_ id: String?) -> Bool { id.flatMap { accounts[$0] }?.isCard ?? false }
    func accountName(_ id: String?) -> String { id.flatMap { accounts[$0]?.label } ?? "Conta removida" }
}

/// Linha de lançamento (fatura, extrato ou lista avulsa), com ícone e controles específicos do tipo.
private struct ImportLine: View {
    var row: ImportRow
    /// Potes agrupados e dicionários de consulta vindos do orçamento encenado.
    var context: ImportLineContext
    var isInvoice: Bool
    @Binding var edit: BatchRowEdit

    var body: some View {
        let t = row.tx
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding { row.on } set: { edit.on = $0 }) {
                HStack(spacing: 10) {
                    Seal(symbol: mark.symbol, color: mark.color)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(t.desc.isEmpty ? TxRow.title(t.kind) : t.desc).fontWeight(.medium)
                            if t.n > 1 {
                                Text("\(t.first)/\(t.n)")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .foregroundStyle(Color.potIndigo)
                                    .background(Color.potIndigo.opacity(0.14), in: .capsule)
                            } else if t.kind == .refund {
                                Text("Estorno")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .foregroundStyle(Color.good)
                                    .background(Color.good.opacity(0.14), in: .capsule)
                            }
                        }
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(row.skip != nil ? Color.soft : Color.secondary)
                            .monospacedDigit()
                    }
                }
            }
            .disabled(row.blocked || !row.choices.isEmpty)

            if !row.choices.isEmpty {
                Menu("Escolher cartão ou lançar como gasto") {
                    ForEach(row.choices, id: \.self) { id in
                        Button("Pagamento: \(name(id))") { edit.paymentChoice = .card(id); edit.on = true }
                    }
                    Button("Lançar como gasto") { edit.paymentChoice = .expense; edit.on = true }
                }
                .font(.subheadline)
            } else if row.on {
                switch t.kind {
                case .expense, .refund:
                    if let parts = t.split {
                        Text(parts.map { "\($0.cat.flatMap { context.cats[$0]?.name } ?? "Sem pote") \(reais($0.v))" }.joined(separator: " + "))
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        PotPicker(title: "Pote", selection: Binding { t.cat } set: { edit.catSet = true; edit.cat = $0 }, groups: context.potGroups)
                            .font(.subheadline)
                    }
                case .transfer:
                    Label(context.isCard(t.to) ? "Pagamento: \(name(t.to))" : "Para \(name(t.to))", systemImage: context.isCard(t.to) ? "creditcard" : "arrow.left.arrow.right")
                        .font(.footnote).foregroundStyle(.secondary)
                case .income:
                    if t.payback != nil {
                        Button("Não é devolução", systemImage: "person.2.slash") { edit.clearPayback = true }
                            .font(.subheadline).buttonStyle(.borderless)
                    } else if context.hasTaxCat {
                        Toggle("Veio da PJ", isOn: Binding { t.tax > 0 } set: { edit.pj = $0 }).font(.subheadline)
                    }
                case .start, .adjust: EmptyView()
                }
            }
        }
    }

    private var mark: (symbol: String, color: Color) {
        let t = row.tx
        switch t.kind {
        case .expense:
            if t.isSplit { return ("arrow.triangle.branch", .potOrange) }
            if let c = t.cat, let p = context.cats[c] {
                let found = PotIcon.find(PotIcon.key(c, p))
                return (found.symbol, found.color)
            }
            return (isInvoice ? "creditcard.fill" : "cart.fill", isInvoice ? .potIndigo : .potOrange)
        case .refund: return ("arrow.uturn.backward", .good)
        case .income: return ("arrow.down.left", .good)
        case .transfer: return (context.isCard(t.to) ? "creditcard.fill" : "arrow.left.arrow.right", .potIndigo)
        case .start: return ("flag.fill", .potGray)
        case .adjust: return ("slider.horizontal.3", .potGray)
        }
    }

    private func name(_ id: String?) -> String { context.accountName(id) }

    private var detail: String {
        let t = row.tx, v = t.n > 1 ? Engine.parcels(t.v, t.n)[t.first - 1] : t.v
        var out = [dayShort(t.date), reais(t.kind == .expense || t.kind == .transfer ? -v : v)]
        if t.n > 1 { out.append("parcela \(t.first) de \(t.n)") }
        if !isInvoice && !t.clr { out.append(context.isCard(t.acc) ? "Cartão \(name(t.acc))" : name(t.acc)) }
        if let note = row.skip ?? row.warn { out.append(note) }
        if !t.note.isEmpty { out.append(t.note) }
        return out.joined(separator: " · ")
    }
}

// ---------- distribuição nos potes ----------

/// Mostra "Livre para distribuir" antes e depois no mês, e alerta se passar do livre.
private struct DistributionMonthSummaryRow: View {
    var month: DistributionMonthPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Livre antes").font(.caption).foregroundStyle(Color.soft)
                    Text(reais(month.freeBefore))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(month.freeBefore < 0 ? Color.miss : Color.primary)
                        .monospacedDigit()
                }
                Spacer()
                Image(systemName: "arrow.right").foregroundStyle(Color.soft)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Livre depois").font(.caption).foregroundStyle(Color.soft)
                    Text(reais(month.freeAfter))
                        .font(.headline.weight(.bold))
                        .foregroundStyle(month.freeAfter < 0 ? Color.miss : Color.good)
                        .monospacedDigit()
                }
            }
            if month.exceedsFree {
                Label(
                    "Passa do dinheiro livre: faltam \(reais(month.shortfall)). Os valores não foram cortados.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.miss)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Aviso e escolha para linhas repetidas do mesmo pote ou cartão no mesmo mês (sem somar).
private struct DistributionDuplicateRow: View {
    var group: DistributionDuplicateGroup
    var rows: [DistributionRowPlan]
    @Binding var choice: DistributionDuplicateChoice?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(
                "Linha repetida para \(group.targetName) neste mês",
                systemImage: "exclamationmark.circle.fill"
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.miss)

            Text("Escolha qual valor usar (os valores não são somados):")
                .font(.footnote)
                .foregroundStyle(Color.soft)

            Menu(menuLabel) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { idx, r in
                    Button("Usar \(reais(r.value)) (linha \(idx + 1))") {
                        choice = .keep(r.id)
                    }
                }
                Button("Não alterar (pular)") {
                    choice = .skip
                }
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding(.vertical, 4)
    }

    private var menuLabel: String {
        switch choice {
        case nil: "Escolher valor"
        case .skip: "Não alterar (pulado)"
        case .keep(let id):
            if let r = rows.first(where: { $0.id == id }) {
                "Escolhido: \(reais(r.value))"
            } else {
                "Escolher valor"
            }
        }
    }
}

/// Uma linha de distribuição: mostra pote/cartão, valor de agora → valor novo e permite desmarcar ou resolver nome.
private struct DistributionImportLine: View {
    var row: DistributionRowPlan
    var staged: Budget
    @Binding var resolution: DistributionResolution?
    @Binding var on: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch row.status {
            case .ready:
                Toggle(isOn: $on) {
                    HStack(spacing: 10) {
                        Seal(symbol: icon.symbol, color: icon.color)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.targetName ?? row.rawName).fontWeight(.medium)
                            Text(comparisonText)
                                .font(.footnote)
                                .foregroundStyle(row.unchanged ? Color.soft : Color.secondary)
                                .monospacedDigit()
                        }
                    }
                }
                if resolution != nil {
                    Button("Trocar \(row.kind == .pot ? "pote" : "cartão") escolhido (\"\(row.rawName)\")") {
                        resolution = nil
                    }
                    .font(.caption)
                    .foregroundStyle(Color.soft)
                }
            case .notFound:
                unresolvedBlock(
                    message: row.skipped
                        ? "\"\(row.rawName)\" pulado."
                        : "\(row.kind == .pot ? "Pote" : "Cartão") \"\(row.rawName)\" não existe no app (\(reais(row.value))).",
                    candidates: []
                )
            case .ambiguous(let ids):
                unresolvedBlock(
                    message: row.skipped
                        ? "\"\(row.rawName)\" pulado."
                        : "\"\(row.rawName)\" serve para mais de um \(row.kind == .pot ? "pote" : "cartão") (\(reais(row.value))).",
                    candidates: ids
                )
            case .duplicate:
                HStack(spacing: 10) {
                    Seal(symbol: icon.symbol, color: .potGray)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.targetName ?? row.rawName).foregroundStyle(Color.soft)
                        Text(row.skipped ? "\(reais(row.value)) · ignorada por repetição" : "\(reais(row.value)) · escolha acima")
                            .font(.footnote).foregroundStyle(Color.soft).monospacedDigit()
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func unresolvedBlock(message: String, candidates: [String]) -> some View {
        let pots = staged.catList.filter { !$0.hidden }
        let cards = staged.accountList.filter { !$0.archived && $0.isCard }
        VStack(alignment: .leading, spacing: 6) {
            Text(message)
                .font(.footnote)
                .foregroundStyle(row.skipped ? Color.soft : Color.miss)
            HStack(spacing: 12) {
                if row.kind == .pot {
                    Menu("Escolher pote") {
                        if !candidates.isEmpty {
                            Section("Nomes parecidos") {
                                ForEach(candidates, id: \.self) { id in
                                    if let p = staged.cats[id] {
                                        Button("\(p.name) (\(p.group))") { resolution = .target(id) }
                                    }
                                }
                            }
                        }
                        ForEach(pots) { p in
                            Button("\(p.name) · \(p.group)") { resolution = .target(p.id) }
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                } else {
                    Menu("Escolher cartão") {
                        if !candidates.isEmpty {
                            Section("Nomes parecidos") {
                                ForEach(candidates, id: \.self) { key in
                                    if let cid = cardId(key), let c = staged.accounts[cid] {
                                        Button(c.label) { resolution = .target(key) }
                                    }
                                }
                            }
                        }
                        ForEach(cards) { c in
                            Button(c.label) { resolution = .target(cardKey(c.id)) }
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                }
                if !row.skipped {
                    Button("Pular") { resolution = .skip }
                        .font(.subheadline)
                        .foregroundStyle(Color.soft)
                }
            }
        }
    }

    private var icon: (symbol: String, color: Color) {
        if row.kind == .card {
            let cid = row.targetKey.flatMap(cardId)
            let name = cid.flatMap { staged.accounts[$0]?.name } ?? row.rawName
            return ("creditcard.fill", CardColor.of(name).0)
        }
        if let key = row.targetKey, let p = staged.cats[key] {
            let found = PotIcon.find(PotIcon.key(key, p))
            return (found.symbol, found.color)
        }
        return ("drop.fill", .potCyan)
    }

    private var comparisonText: String {
        if row.unchanged {
            return "Já está em \(reais(row.value)) · sem mudança"
        }
        if row.value == 0 {
            return "Agora: \(reais(row.currentValue)) → Zerar (R$ 0,00)"
        }
        return "Agora: \(reais(row.currentValue)) → Novo: \(reais(row.value))"
    }
}
