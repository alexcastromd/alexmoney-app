import AlexmoneyCore
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: Sheet?

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            NoticeBar()
            if model.unreadable { UnreadableView() }
            else if model.budget.isEmpty { WelcomeView() }
            else {
                TabView(selection: $model.section) {
                    Tab("Mês", systemImage: "drop.fill", value: .month) { MonthView() }
                    Tab("Movimentos", systemImage: "list.bullet", value: .log) { LogView() }
                    Tab("Contas", systemImage: "creditcard.fill", value: .accounts) { AccountsView() }
                    Tab("Análise", systemImage: "chart.bar.fill", value: .analysis) { AnalysisView() }
                }
                .tabBarMinimizeBehavior(.onScrollDown)
                .tabViewBottomAccessory(isEnabled: !model.activeAccounts.isEmpty) { QuickBar(sheet: $sheet) }
            }
        }
        .overlay(alignment: .bottom) { ToastView() }
        .sheets($sheet)
        #if DEBUG
        .task { showForPhoto() }
        #endif
    }

    #if DEBUG
    /// Fotos das telas no GitHub Actions: o app abre com `-tela <nome>`, sempre na demonstração.
    private func showForPhoto() {
        guard let name = UserDefaults.standard.string(forKey: "tela") else { return }
        model.startDemo()
        switch name {
        case "movimentos": model.section = .log
        case "contas": model.section = .accounts
        case "analise": model.section = .analysis
        case "pote": sheet = .pot("mer")
        case "distribuir": sheet = .distribute
        case "lancar": sheet = .newTx(nil)
        default: break
        }
    }
    #endif
}

/// Fica acima da barra de abas: uma frase vira lançamento.
private struct QuickBar: View {
    @Binding var sheet: Sheet?
    var body: some View {
        HStack(spacing: 0) {
            Button { sheet = .say } label: {
                Label("O que aconteceu?", systemImage: "text.bubble").frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).padding(.leading, 18).contentShape(.rect)
            }
            Button { sheet = .newTx(nil) } label: {
                Image(systemName: "plus").font(.title3.weight(.semibold)).foregroundStyle(.tint).frame(minWidth: 52, maxHeight: .infinity).contentShape(.rect)
            }
            .accessibilityLabel("Novo lançamento")
        }
        .buttonStyle(.plain)
    }
}

private struct NoticeBar: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let e = model.saveError { bar(e, "Tentar de novo") { model.retry() } }
        else if model.isDemo { bar("Dados fictícios, nada é salvo", "Usar os meus") { model.leaveDemo() } }
    }
    private func bar(_ text: String, _ button: String, _ action: @escaping () -> Void) -> some View {
        HStack {
            Text(text).frame(maxWidth: .infinity, alignment: .leading)
            Button(action: action) { Text(button).fontWeight(.bold).frame(minHeight: 44).contentShape(.rect) }
        }
        .font(.footnote).padding(.horizontal, 20).foregroundStyle(.white).tint(.white)
        .background(Color.band, ignoresSafeAreaEdges: .top)
    }
}

private struct ToastView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ZStack {
            if let t = model.toast {
                HStack(spacing: 14) {
                    Text(t.text)
                    if t.canUndo { Button { model.undo() } label: { Text("Desfazer").fontWeight(.bold).frame(minHeight: 44).contentShape(.rect) } }
                }
                .font(.subheadline).padding(.horizontal, 18).frame(minHeight: 48)
                .glassEffect(.regular.interactive(), in: .capsule)
                .padding(.bottom, 130)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: t.id) {
                    AccessibilityNotification.Announcement(t.text).post()
                    try? await Task.sleep(for: .seconds(6))
                    if !Task.isCancelled && model.toast?.id == t.id { model.toast = nil }
                }
            }
        }
        .animation(.snappy, value: model.toast)
        .sensoryFeedback(.success, trigger: model.toast) { $1 != nil }
    }
}

private struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @State private var picking = false
    @State private var failed = false
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack(alignment: .bottom, spacing: 14) {
                    ForEach([(0.62, Color.orange), (0.88, Color.mint), (0.35, Color.pink)], id: \.0) { level, color in
                        Water(level: level, color: color).background(color.opacity(0.15)).frame(width: 74, height: 104)
                            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 28, bottomTrailingRadius: 28, topTrailingRadius: 16))
                    }
                }
                .padding(.top, 60)
                Text("Cada real no seu pote").font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("Distribua o dinheiro que já tem, veja o que falta para cada fatura e quanto dos próximos meses as parcelas já ocuparam.").foregroundStyle(.secondary)
                Button { model.begin() } label: { Text("Começar").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).controlSize(.large)
                Button { picking = true } label: { Text("Trazer minha cópia da versão web").frame(maxWidth: .infinity) }.buttonStyle(.glass).controlSize(.large)
                Button("Ver com dados fictícios") { model.startDemo() }.frame(minHeight: 44)
                Text("Seus dados ficam só neste iPhone. Não guarde senhas nem números de cartão aqui.").font(.footnote).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center).padding(24).frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
        .restoring(isPresented: $picking, failed: $failed)
    }
}

/// O arquivo existe mas não abriu: nunca começar do zero por cima dele.
private struct UnreadableView: View {
    @Environment(AppModel.self) private var model
    @State private var picking = false
    @State private var failed = false
    @State private var exporting = false
    var body: some View {
        ContentUnavailableView {
            Label("Não consegui abrir seus dados", systemImage: "exclamationmark.triangle")
        } description: {
            Text("O arquivo continua no aparelho e nada foi apagado. Guarde uma cópia dele antes de restaurar outra.")
        } actions: {
            Button("Tentar de novo") { model.retry() }.buttonStyle(.glassProminent)
            Button("Exportar o arquivo") { exporting = true }
            Button("Restaurar uma cópia") { picking = true }
        }
        .restoring(isPresented: $picking, failed: $failed)
        .fileExporter(isPresented: $exporting, document: BackupDocument(data: model.unreadableFile() ?? Data()), contentType: .json, defaultFilename: "alexmoney-original") { _ in }
    }
}

nonisolated struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

func readFile(_ url: URL) throws -> Data {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    return try Data(contentsOf: url)
}

private struct Restoring: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var isPresented: Bool
    @Binding var failed: Bool
    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isPresented, allowedContentTypes: [.json]) { result in
                guard case .success(let url) = result else { return }
                do { try model.restore(readFile(url)) } catch { failed = true }
            }
            .alert("Este arquivo não é uma cópia do Alexmoney", isPresented: $failed) { Button("OK") {} }
    }
}
extension View {
    func restoring(isPresented: Binding<Bool>, failed: Binding<Bool>) -> some View { modifier(Restoring(isPresented: isPresented, failed: failed)) }
}

// ---------- janelas do app ----------
enum Sheet: Identifiable, Hashable {
    case say, distribute, importFile, taxes
    case newTx(Draft?)
    case tx(String), recurring(String)
    case pay(String), interest(String)
    case pot(String), editPot(String?)
    case account(String), newAccount(AccountType)
    case loan(String?)
    case reconcile(String), checkInvoice(String), refinance(String)

    /// Rascunho que vem da frase.
    struct Draft: Hashable {
        var tx: Tx
        static func == (a: Draft, b: Draft) -> Bool { a.tx == b.tx }
        func hash(into h: inout Hasher) { h.combine(tx.desc); h.combine(tx.v) }
    }
    var id: Self { self }
}

struct SheetContent: View {
    var sheet: Sheet
    var open: (Sheet) -> Void
    var body: some View {
        switch sheet {
        case .say: SaySheet(open: open)
        case .distribute: DistributeSheet()
        case .importFile: ImportSheet()
        case .taxes: TaxSheet()
        case .newTx(let d): TxForm(mode: .new(d?.tx))
        case .tx(let id): TxForm(mode: .edit(id))
        case .recurring(let id): TxForm(mode: .recurring(id))
        case .pay(let c): TxForm(mode: .pay(c))
        case .interest(let c): TxForm(mode: .interest(c))
        case .pot(let k): PotSheet(key: k)
        case .editPot(let id): PotForm(id: id)
        case .account(let id): AccountForm(id: id, type: .cash)
        case .newAccount(let t): AccountForm(id: nil, type: t)
        case .loan(let id): LoanForm(id: id)
        case .reconcile(let id): ReconcileSheet(id: id)
        case .checkInvoice(let c): CheckInvoiceSheet(card: c)
        case .refinance(let c): RefinanceSheet(card: c)
        }
    }
}

extension View {
    func sheets(_ item: Binding<Sheet?>) -> some View {
        sheet(item: item) { s in SheetContent(sheet: s) { item.wrappedValue = $0 } }
    }
}
