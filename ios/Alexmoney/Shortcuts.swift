import AppIntents

/// A ação "Lançar no Alexmoney" do app Atalhos, para as automações de notificação e da Carteira.
struct LogNoticeIntent: AppIntent {
    static let title: LocalizedStringResource = "Lançar no Alexmoney"
    static let description = IntentDescription("Lança uma compra ou um Pix pelo texto da notificação do banco, ou pelos dados da Carteira.")

    @Parameter(title: "Texto da notificação") var text: String?
    @Parameter(title: "Valor") var value: String?
    @Parameter(title: "Estabelecimento") var place: String?
    @Parameter(title: "Cartão ou banco") var from: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Lançar no Alexmoney \(\.$text)") {
            \.$value
            \.$place
            \.$from
        }
    }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = AppModel.shared.logNotice(.init(text: text ?? "", value: value ?? "", place: place ?? "", from: from ?? ""))
        return .result(dialog: "\(message)")
    }
}

struct AlexmoneyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogNoticeIntent(), phrases: ["Lançar no \(.applicationName)"], shortTitle: "Lançar", systemImageName: "plus.circle")
    }
}
