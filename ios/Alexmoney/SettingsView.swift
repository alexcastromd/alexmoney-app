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
    @Environment(AppModel.self) private var model
    @AppStorage(Theme.key) private var theme = Theme.auto
    @State private var sheet: Sheet?
    @State private var restoring = false
    @State private var failed = false
    @State private var copy: BackupDocument?
    @State private var exporting = false
    @State private var erasing = false

    var body: some View {
        List {
            Group { look; money; data; restart }.listRowBackground(Color.card)
        }
        .pageBackground()
        .navigationTitle("Configurações")
        .navigationBarTitleDisplayMode(.inline)
        .sheets($sheet)
        .restoring(isPresented: $restoring, failed: $failed)
        .fileExporter(isPresented: $exporting, document: copy, contentType: .json, defaultFilename: "alexmoney-\(model.today)") { result in
            switch result {
            case .success: model.toast = .init(text: "Cópia salva")
            case .failure: model.toast = .init(text: "A cópia não foi salva")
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

    private var data: some View {
        Section {
            Button("Salvar cópia", systemImage: "square.and.arrow.up", action: save)
            Button("Restaurar cópia", systemImage: "arrow.counterclockwise") { restoring = true }
        } header: { Text("Seus dados") } footer: {
            Text("A cópia serve também na versão web. Ao restaurar, os itens dela substituem os atuais; o que você criou depois continua.")
        }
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
                    } message: { Text("Contas, cartões, potes e lançamentos saem do app, e o guia do começo abre de novo. Sem uma cópia, só dá para desfazer logo depois de apagar.") }
            }
        } header: { Text("Começar de novo") } footer: {
            Text("Versão \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"). Seus dados ficam só neste iPhone.")
        }
    }

    private func save() {
        copy = (try? model.backup()).map { BackupDocument(data: $0) }
        exporting = copy != nil
    }
}
