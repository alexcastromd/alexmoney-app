import AlexmoneyCore
import AppIntents

// Ações do app Atalhos e da Siri.

/// Uma conta ou um cartão cadastrado, para escolher na lista.
struct AccountEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Conta ou cartão"
    static let defaultQuery = AccountQuery()
    var id: String
    var name: String
    var card: Bool
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: card ? "Cartão" : "Conta") }
}

/// Além da lista, aceita o nome em texto: a Carteira entrega o cartão assim.
struct AccountQuery: EntityStringQuery {
    @MainActor private var all: [AccountEntity] {
        AppModel.shared.activeAccounts.map { AccountEntity(id: $0.id, name: $0.label, card: $0.isCard) }
    }
    @MainActor func entities(for identifiers: [String]) async throws -> [AccountEntity] { all.filter { identifiers.contains($0.id) } }
    @MainActor func suggestedEntities() async throws -> [AccountEntity] { all }
    @MainActor func entities(matching string: String) async throws -> [AccountEntity] {
        let said = Importer.plain(string)
        return all.filter { said.contains(Importer.plain($0.name)) || Importer.plain($0.name).contains(said) }
    }
}

struct PotEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Pote"
    static let defaultQuery = PotQuery()
    var id: String
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct PotQuery: EntityStringQuery {
    @MainActor private var all: [PotEntity] { AppModel.shared.pots.map { PotEntity(id: $0.id, name: $0.name) } }
    @MainActor func entities(for identifiers: [String]) async throws -> [PotEntity] { all.filter { identifiers.contains($0.id) } }
    @MainActor func suggestedEntities() async throws -> [PotEntity] { all }
    @MainActor func entities(matching string: String) async throws -> [PotEntity] {
        all.filter { Importer.plain($0.name).contains(Importer.plain(string)) }
    }
}

/// Lançar por texto. O nome do tipo não muda, para as automações já criadas continuarem funcionando;
/// os campos antigos da Carteira ficam fora do resumo.
struct LogNoticeIntent: AppIntent {
    static let title: LocalizedStringResource = "Lançar por texto de notificação"
    static let description = IntentDescription("Lança uma compra ou um Pix pelo texto de uma notificação, e-mail ou SMS do banco.")

    @Parameter(title: "Texto da notificação") var text: String?
    @Parameter(title: "Valor") var value: String?
    @Parameter(title: "Estabelecimento") var place: String?
    @Parameter(title: "Cartão ou banco") var from: String?

    static var parameterSummary: some ParameterSummary { Summary("Lançar no Alexmoney \(\.$text)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = await AppModel.shared.logNotice(.init(text: text ?? "", value: value ?? "", place: place ?? "", from: from ?? ""))
        return .result(dialog: "\(message)")
    }
}

struct LogWalletIntent: AppIntent {
    static let title: LocalizedStringResource = "Lançar compra da Carteira"
    static let description = IntentDescription("Para a automação da Carteira: valor, estabelecimento e cartão.")

    @Parameter(title: "Valor") var value: String
    @Parameter(title: "Estabelecimento") var place: String?
    @Parameter(title: "Cartão") var account: AccountEntity?

    static var parameterSummary: some ParameterSummary { Summary("Lançar \(\.$value) em \(\.$place) no cartão \(\.$account)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = await AppModel.shared.logNotice(.init(value: value, place: place ?? "", from: account?.name ?? "", account: account?.id))
        return .result(dialog: "\(message)")
    }
}

struct QuickExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Lançar gasto rápido"
    static let description = IntentDescription("Pergunta o valor, onde foi, a conta e o pote.")

    @Parameter(title: "Valor", requestValueDialog: "Quanto foi?") var value: String
    @Parameter(title: "Estabelecimento", requestValueDialog: "Onde foi?") var place: String
    @Parameter(title: "Conta ou cartão", requestValueDialog: "Em qual conta ou cartão?") var account: AccountEntity
    @Parameter(title: "Pote", requestValueDialog: "Em qual pote?") var pot: PotEntity

    static var parameterSummary: some ParameterSummary { Summary("Gasto de \(\.$value) em \(\.$place), \(\.$account), pote \(\.$pot)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let v = Importer.money(value), v > 0 else { throw $value.needsValueError("Não entendi o valor. Quanto foi?") }
        let message = await AppModel.shared.logNotice(.init(value: value, place: place, account: account.id, pot: pot.id, manual: true))
        return .result(dialog: "\(message)")
    }
}

struct FreeBalanceIntent: AppIntent {
    static let title: LocalizedStringResource = "Ver saldo para distribuir"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let text = AppModel.shared.spokenFree()
        return .result(value: text, dialog: "\(text)")
    }
}

struct PotBalanceIntent: AppIntent {
    static let title: LocalizedStringResource = "Ver saldo de um pote"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Pote", requestValueDialog: "Qual pote?") var pot: PotEntity
    static var parameterSummary: some ParameterSummary { Summary("Ver saldo do pote \(\.$pot)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let text = AppModel.shared.spokenBalance(pot.id)
        return .result(value: text, dialog: "\(text)")
    }
}

struct OpenEntryIntent: AppIntent {
    static let title: LocalizedStringResource = "Abrir a tela de registrar"
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        AppModel.shared.quickEntry = true
        return .result()
    }
}

struct AlexmoneyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: QuickExpenseIntent(), phrases: ["Lançar gasto no \(.applicationName)"], shortTitle: "Gasto rápido", systemImageName: "plus.circle")
        AppShortcut(intent: FreeBalanceIntent(), phrases: ["Saldo do \(.applicationName)"], shortTitle: "Saldo", systemImageName: "banknote")
        AppShortcut(intent: PotBalanceIntent(), phrases: ["Saldo de um pote no \(.applicationName)"], shortTitle: "Saldo do pote", systemImageName: "drop")
        AppShortcut(intent: OpenEntryIntent(), phrases: ["Registrar no \(.applicationName)"], shortTitle: "Registrar", systemImageName: "square.and.pencil")
        AppShortcut(intent: LogNoticeIntent(), phrases: ["Lançar aviso no \(.applicationName)"], shortTitle: "Lançar aviso", systemImageName: "text.bubble")
    }
}
