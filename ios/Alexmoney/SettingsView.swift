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
    @State private var sheet: Sheet?
    @State private var restoring = false
    @State private var failed = false
    @State private var copy: BackupDocument?
    @State private var exporting = false
    @State private var erasing = false
    @State private var recovering = false
    @State private var discarding = false
    @AppStorage(DueNotices.key) private var due = false

    var body: some View {
        NavigationStack { list }
            .overlay(alignment: .bottom) { ToastView(inset: 24) }
            .presentationDragIndicator(.visible)
            .preferredColorScheme(theme.scheme ?? behind)
    }

    private var list: some View {
        List {
            Group { look; money; if !model.isDemo { notices; automatic; SyncSection(sync: model.sync); data }; if model.hasPrevious && !model.isDemo { previous }; restart }.listRowBackground(Color.card)
        }
        .pageBackground()
        .navigationTitle("Configurações")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
        .sheets($sheet)
        .modifier(SyncPresenter(sync: model.sync, active: sheet == nil))
        .restoring(isPresented: $restoring, failed: $failed)
        .fileExporter(isPresented: $exporting, document: copy, contentType: .json, defaultFilename: model.exportFilename) { result in
            switch result {
            case .success: model.toast = .init(text: "Cópia salva")
            case .failure: model.toast = .init(text: "A cópia não foi salva", failed: true)
            }
        }
    }

    private var look: some View {
        Section("Aparência") {
            Picker("Aparência", selection: $theme) { ForEach(Theme.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden()
        }
    }

    private var money: some View {
        Section("Orçamento") {
            Button { sheet = .taxes } label: {
                HStack {
                    FieldLabel(title: "Imposto da PJ", symbol: "building.columns").frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(percentText(model.budget.settings.taxPct))%").foregroundStyle(Color.soft)
                    Chevron()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private var notices: some View {
        Section {
            Toggle("Avisar vencimentos", isOn: $due)
                .onChange(of: due) { _, on in
                    Task {
                        if on, await DueNotices.ask() == false {
                            due = false
                            model.toast = .init(text: "Libere as notificações do Alexmoney em Ajustes", failed: true)
                        }
                        model.rescheduleNotices()
                    }
                }
        } header: { Text("Avisos") } footer: {
            Text("Na véspera e no dia, às 9h: faturas, contas agendadas e empréstimos.")
        }
    }

    private var automatic: some View {
        Section {
            Text("No app Atalhos, crie uma automação de Notificação para o app do banco, para rodar imediatamente, com a ação Lançar por texto de notificação. No texto, coloque o título e a mensagem da notificação.")
            Text("Para o Apple Pay, use a automação da Carteira com a ação Lançar compra da Carteira: preencha Valor, Estabelecimento e escolha o Cartão.")
            Text("Também há ações para lançar um gasto pela Siri, ver saldos e abrir a tela de registrar.")
        } header: { Text("Lançar sozinho") } footer: {
            Text("Confira os primeiros lançamentos em Movimentos. Cada banco escreve o aviso de um jeito.")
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
                    } message: { Text("Contas, cartões, potes e lançamentos saem do app, e o guia do começo abre de novo. O orçamento atual fica guardado, e dá para recuperar aqui em Configurações.") }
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
