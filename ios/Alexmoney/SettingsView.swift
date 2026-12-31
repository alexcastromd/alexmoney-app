import AlexmoneyCore
import SwiftUI

enum Theme: String, CaseIterable {
    case auto, light, dark
    static let key = "aparencia"
    var title: String {
        switch self {
        case .auto: "Automática"
        case .light: "Clara"
        case .dark: "Escura"
        }
    }
    var scheme: ColorScheme? {
        switch self {
        case .auto: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

struct SettingsView: View {
    /// Aparência da tela de trás. Uma janela não volta sozinha do escuro quando recebe "nenhuma".
    var behind: ColorScheme
    @Environment(AppModel.self) private var model
    @AppStorage(Theme.key) private var theme = Theme.auto
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var sheet: Sheet?
    @State private var dueTask: Task<Void, Never>?
    @AppStorage(DueNotices.key) private var due = false

    @State private var leaving = false
    private enum Page: Hashable { case pots, automatic, sync, data }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    budget; look
                    if !model.isDemo { automation } else { demo }
                }
                .padding(.bottom, 24)
            }
            .background(Color.page)
            .navigationTitle("Configurações")
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .pots: PotsOrganizer()
                case .automatic: AutomaticPage()
                case .sync: SyncPage()
                case .data: DataPage()
                }
            }
            .sheets($sheet)
        }
        .modifier(SyncPresenter(sync: model.sync, active: sheet == nil))
        .overlay(alignment: .bottom) { ToastView(inset: 24) }
        .presentationDragIndicator(.visible)
        .preferredColorScheme(theme.scheme ?? behind)
        .onDisappear {
            dueTask?.cancel()
            dueTask = nil
        }
    }

    private func header(_ title: String) -> some View { GroupTitle(title: title).padding(.horizontal, side).padding(.top, 22).padding(.bottom, 10) }
    private func note(_ text: String) -> some View { Text(text).font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner).padding(.top, 8) }

    // ---------- orçamento ----------
    @ViewBuilder private var budget: some View {
        let cards = model.activeCards.count, accounts = model.cashAccounts.count, pots = model.pots
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: size.isAccessibilitySize ? 1 : 2), spacing: 12) {
            Button { dismiss(); model.section = .accounts } label: {
                tile("Contas e cartões", "\(cards) \(cards == 1 ? "cartão" : "cartões"), \(accounts) \(accounts == 1 ? "conta" : "contas")") {
                    if cards == 0 { Seal(symbol: "creditcard.fill", color: .potIndigo) }
                    HStack(spacing: -16) {
                        ForEach(model.activeCards.prefix(3)) { c in
                            let colors = CardColor.of(c.card.name)
                            RoundedRectangle(cornerRadius: 6).fill(LinearGradient(colors: [colors.0, colors.1], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 42, height: 28).overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.card, lineWidth: 1.5) }
                        }
                    }
                }
            }
            NavigationLink(value: Page.pots) {
                tile("\(model.potWord.capitalizedFirst)s e grupos", "\(pots.count) \(model.potWord)\(pots.count == 1 ? "" : "s")") {
                    ForEach(pots.prefix(3)) { p in
                        if model.envelopesMode { MiniEnvelope(color: model.color(p.id)) }
                        else { Jar(level: potLevel(p, model.envelope(p.id)), color: model.color(p.id), symbol: model.symbol(p.id), width: 26) }
                    }
                }
            }
        }
        .buttonStyle(.plain).padding(.horizontal, side).padding(.top, 16)
        note("Para mudar um cartão, na aba Contas toque nele e depois em ⋯, Editar cartão.")
        Fields {
            line("Modo", model.envelopesMode ? "envelope.fill" : "drop.fill", .potBlue) {
                Picker("Modo", selection: Binding { model.envelopesMode } set: { on in
                    if on { model.envelopesMode = true; model.toast = .init(text: "Modo Envelopes ativado"); dismiss() } else if model.envelopesMode { leaving = true }
                }) { Text("Potes").tag(false); Text("Envelopes").tag(true) }
                .pickerStyle(.menu).labelsHidden()
            }
            .confirmationDialog("Voltar para os potes?", isPresented: $leaving, titleVisibility: .visible) {
                Button("Voltar para Potes") { model.envelopesMode = false; dismiss() }
            } message: {
                Text("Nada é apagado. O que você gastou sem distribuir aparece como pote no negativo ou fatura sem dinheiro separado.")
            }
            Button { sheet = .diagnostic } label: {
                line("Qual modo escolher?", "questionmark.circle.fill", .potTeal) {
                    Text("Diagnóstico").foregroundStyle(Color.soft)
                    Chevron()
                }
            }
            .buttonStyle(.plain)
            Button { sheet = .taxes } label: {
                line("Imposto da PJ", "building.columns.fill", .potMint) {
                    Text("\(percentText(model.budget.settings.taxPct))%").foregroundStyle(Color.soft)
                    Chevron()
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 16)
        note(model.mode.summary)
    }

    private func tile(_ title: String, _ detail: String, @ViewBuilder art: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .bottom, spacing: 5) { art() }.frame(height: 42, alignment: .bottom).accessibilityHidden(true).padding(.bottom, 8)
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
            Text(detail).font(.caption).foregroundStyle(Color.soft)
        }
        .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 24)
        .frame(maxWidth: .infinity, minHeight: 126, alignment: .leading)
        .background(alignment: .bottom) { Wave(phase: 2.4, height: 3, length: 30).fill(Color.brand.opacity(0.18)).frame(height: 14) }
        .background(Color.card)
        .clipShape(.rect(cornerRadius: 20)).contentShape(.rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }

    private func line(_ title: String, _ symbol: String, _ color: Color, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 12) {
            Seal(symbol: symbol, color: color)
            Text(title).fontWeight(.medium).frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .cardRow()
    }

    private func link(_ title: String, _ symbol: String, _ color: Color, _ page: Page) -> some View {
        NavigationLink(value: page) { line(title, symbol, color) { Chevron() } }.buttonStyle(.plain)
    }

    // ---------- app ----------
    @ViewBuilder private var look: some View {
        header("App")
        Fields {
            line("Aparência", "circle.lefthalf.filled", .potYellow) {
                Picker("Aparência", selection: $theme) { ForEach(Theme.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.menu).labelsHidden()
            }
            if !model.isDemo {
                line("Avisar vencimentos", "bell.fill", .potRed) {
                    Toggle("Avisar vencimentos", isOn: $due).labelsHidden()
                        .onChange(of: due) { _, on in
                            dueTask?.cancel()
                            dueTask = Task {
                                if on {
                                    let granted = await DueNotices.ask()
                                    guard !Task.isCancelled else { return }
                                    if !granted {
                                        due = false
                                        model.toast = .init(text: "Libere as notificações do Alexmoney em Ajustes", failed: true)
                                        return
                                    }
                                }
                                guard !Task.isCancelled else { return }
                                model.rescheduleNotices()
                            }
                        }
                }
            }
        }
        if !model.isDemo { note("Os avisos chegam na véspera e no dia, às 9h.") }
    }

    // ---------- automação e dados ----------
    @ViewBuilder private var automation: some View {
        header("Automação e dados")
        Fields {
            link("Lançar sozinho", "bolt.fill", .potIndigo, .automatic)
            link("Sincronizar com o Mac", "arrow.triangle.2.circlepath", .potCyan, .sync)
            link("Cópia e recomeçar", "externaldrive.fill", .potBrown, .data)
        }
    }

    @ViewBuilder private var demo: some View {
        header("Dados fictícios")
        Fields { link("Sair dos dados fictícios", "rectangle.portrait.and.arrow.right", .potBrown, .data) }
    }
}

private struct AutomaticPage: View {
    var body: some View {
        List {
            Section {
                Text("No app Atalhos, crie uma automação de Notificação para o app do banco, para rodar imediatamente, com a ação Lançar por texto de notificação. No texto, coloque o título e a mensagem da notificação.")
                Text("Para o Apple Pay, use a automação da Carteira com a ação Lançar compra da Carteira: preencha Valor, Estabelecimento e escolha o Cartão.")
                Text("Também há ações para lançar um gasto pela Siri, ver saldos e abrir a tela de registrar.")
            } footer: {
                Text("Confira os primeiros lançamentos em Movimentos. Cada banco escreve o aviso de um jeito.")
            }
            .listRowBackground(Color.card)
        }
        .pageBackground()
        .navigationTitle("Lançar sozinho")
        .navigationBarTitleDisplayMode(.inline)
        .bandBar()
    }
}

private struct SyncPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        List { SyncSection(sync: model.sync).listRowBackground(Color.card) }
            .pageBackground()
            .navigationTitle("Sincronizar")
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
    }
}

/// Cópia, orçamento guardado e começar de novo, longe do toque sem querer.
private struct DataPage: View {
    @Environment(AppModel.self) private var model
    @State private var restoring = false
    @State private var failed = false
    @State private var copy: BackupDocument?
    @State private var exporting = false
    @State private var erasing = false
    @State private var recovering = false
    @State private var discarding = false

    var body: some View {
        List {
            Group { if !model.isDemo { data }; if model.hasPrevious && !model.isDemo { previous }; restart }.listRowBackground(Color.card)
        }
        .pageBackground()
        .navigationTitle(model.isDemo ? "Dados fictícios" : "Cópia e recomeçar")
        .navigationBarTitleDisplayMode(.inline)
        .bandBar()
        .restoring(isPresented: $restoring, failed: $failed)
        .fileExporter(isPresented: $exporting, document: copy, contentType: .json, defaultFilename: model.exportFilename) { result in
            switch result {
            case .success: model.toast = .init(text: "Cópia salva")
            case .failure: model.toast = .init(text: "A cópia não foi salva", failed: true)
            }
        }
    }

    private var data: some View {
        Section {
            Button("Salvar cópia", systemImage: "square.and.arrow.up", action: save)
            Button("Restaurar cópia", systemImage: "arrow.counterclockwise") { restoring = true }
        } header: { Text("Seus dados") } footer: {
            Text("A cópia leva o orçamento, seus ajustes do iPhone e o histórico de ações. O orçamento anterior guardado não vai junto. Ao restaurar, o app fica igual à cópia, e o orçamento de agora fica guardado para recuperar.")
        }
    }

    private var previous: some View {
        Section {
            Button("Recuperar o orçamento anterior", systemImage: "arrow.uturn.backward") { recovering = true }
                .confirmationDialog("Voltar ao orçamento anterior?", isPresented: $recovering, titleVisibility: .visible) {
                    Button("Recuperar") { model.recover() }
                } message: { Text("O orçamento de agora fica guardado no lugar dele.") }
            Button("Apagar o orçamento anterior", systemImage: "trash", role: .destructive) { discarding = true }
                .foregroundStyle(Color.miss)
                .confirmationDialog("Apagar de vez o orçamento anterior?", isPresented: $discarding, titleVisibility: .visible) {
                    Button("Apagar de vez", role: .destructive) { model.discardPrevious() }
                }
        } header: { Text("Orçamento guardado") } footer: { Text("É o orçamento que você tinha antes de usar Apagar tudo ou de restaurar uma cópia.") }
    }

    private var restart: some View {
        Section {
            if model.isDemo {
                Button("Sair dos dados fictícios", systemImage: "rectangle.portrait.and.arrow.right") { model.leaveDemo() }
            } else {
                Button("Ver com dados fictícios", systemImage: "eyes") { model.startDemo() }
                Button("Apagar tudo e refazer o guia", systemImage: "trash", role: .destructive) { erasing = true }
                    .foregroundStyle(Color.miss)
                    .confirmationDialog("Apagar tudo deste iPhone?", isPresented: $erasing, titleVisibility: .visible) {
                        Button("Apagar tudo", role: .destructive) { model.reset() }
                        Button("Salvar uma cópia antes", action: save)
                    } message: { Text("Contas, cartões, \(model.mode.itemPlural) e lançamentos saem do app, e o guia do começo abre de novo. O orçamento atual fica guardado, e dá para recuperar aqui em Configurações.") }
            }
        } header: { Text("Começar de novo") } footer: {
            Text("Versão \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"). Seus dados ficam só neste iPhone.")
        }
    }

    private func save() {
        copy = (try? model.exportCopy()).map { BackupDocument(data: $0) }
        if copy == nil { model.toast = .init(text: "Não consegui montar a cópia", failed: true) }
        exporting = copy != nil
    }
}
