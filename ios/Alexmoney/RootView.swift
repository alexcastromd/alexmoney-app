import AlexmoneyCore
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(Theme.key) private var theme = Theme.auto
    @Environment(\.colorScheme) private var scheme
    @State private var sheet: Sheet?
    @State private var tab = AppModel.Section.home
    @State private var arrived: AppModel.Arrival?      // arquivo aberto na janela de importar
    @State private var copy: Backup?

    var body: some View {
        @Bindable var model = model
        let _ = model.mode          // garante que .tint(Color.brand) reavalie ao trocar o modo na WelcomeView
        VStack(spacing: 0) {
            NoticeBar(open: openArrival)
            if model.unreadable { UnreadableView() }
            else if model.guide != nil { GuideView() }
            else if model.budget.isEmpty { WelcomeView() }
            else {
                TabView(selection: $tab) {
                    Tab("Início", systemImage: "house.fill", value: AppModel.Section.home) { HomeView() }
                    Tab(model.mode.tabTitle, systemImage: model.mode.tabSymbol, value: AppModel.Section.month) {
                        if model.envelopesMode { EnvelopesView() } else { MonthView() }
                    }
                    Tab("Movimentos", systemImage: "list.bullet", value: AppModel.Section.log) { LogView() }
                    Tab("Contas", systemImage: "creditcard.fill", value: AppModel.Section.accounts) { AccountsView() }
                    if !model.activeAccounts.isEmpty { Tab("Registrar", systemImage: "plus", value: AppModel.Section.add, role: .apart) {} }
                }
                .id(model.envelopesMode)                 // as cores mudam com o modo
                .tabBarMinimizeBehavior(.onScrollDown)
                .onChange(of: tab) { old, new in
                    if new == .add {
                        var t = Transaction()
                        t.disablesAnimations = true
                        withTransaction(t) { tab = old }
                        sheet = .say
                    } else if model.section != new {
                        model.section = new
                    }
                }
                .onChange(of: model.section) { _, new in
                    if new == .home { model.month = model.now }         // o Início é sempre do mês atual
                    if new != .add && tab != new { tab = new }
                }
                .onAppear { tab = model.section }
            }
        }
        .overlay(alignment: .bottom) { ToastView(inset: 72) }   // embaixo, acima das abas: no alto era tocado sem querer
        .sheets($sheet)
        .tint(Color.brand)
        .sheet(isPresented: $model.showingSettings) { SettingsView(behind: scheme) }
        .sheet(isPresented: $model.planEditing) { AssignSheet() }
        .preferredColorScheme(theme.scheme)
        .onChange(of: model.quickEntry, initial: true) { _, on in
            if !on { return }
            model.quickEntry = false
            if !model.unreadable && model.guide == nil && !model.activeAccounts.isEmpty { sheet = .say }
        }
        .modifier(SyncPresenter(sync: model.sync, active: sheet == nil && arrived == nil && !model.showingSettings && !model.planEditing))
        .sheet(item: $arrived) { ImportSheet(text: $0.text) }
        .modifier(ConfirmRestore(copy: $copy))
        .onOpenURL { url in
            guard let data = try? readFile(url) else { model.toast = .init(text: "Não consegui ler o arquivo", failed: true); return }
            if url.path().contains("/Inbox/") { try? FileManager.default.removeItem(at: url) }      // o iOS deixa uma cópia aqui
            model.receive(data)
        }
        .task(id: model.arrival?.id) {
            if model.arrival == nil { return }
            try? await Task.sleep(for: .milliseconds(600))         // a janela de escolher arquivo termina de fechar
            if !Task.isCancelled { openArrival() }
        }
        #if DEBUG
        .task { await tour() }
        #endif
    }

    /// Com outra janela aberta, o arquivo espera no aviso do alto: abrir por cima perderia o que a pessoa digitou.
    private func openArrival() {
        guard let a = model.arrival else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if scenes.contains(where: { $0.keyWindow?.rootViewController?.presentedViewController != nil }) {
            model.toast = .init(text: "Feche esta janela para abrir o arquivo")
            return
        }
        model.arrival = nil
        if a.copy != nil { copy = a.copy } else { model.pause(); model.guide = nil; arrived = a }
    }

    #if DEBUG
    /// Fotos das telas no GitHub Actions: com `-fotos mes,contas`, o app passa por cada tela, avisa em Documents/pronto e espera o arquivo sumir.
    private func tour() async {
        guard PhotoTour.on, let names = UserDefaults.standard.string(forKey: "fotos") else { return }
        let ready = URL.documentsDirectory.appending(path: "pronto")
        UIView.setAnimationsEnabled(false)
        for name in names.split(separator: ",").map(String.init) + ["fim"] {
            if name != "fim" {
                sheet = nil; model.showingSettings = false; model.planEditing = false; PhotoTour.shared.screen = ""
                try? await Task.sleep(for: .milliseconds(400))       // a janela anterior fecha antes de abrir outra
                theme = name.hasSuffix("-escuro") ? .dark : .light
                show(name.replacing("-escuro", with: ""))
                try? await Task.sleep(for: .milliseconds(name == "lancar" ? 2500 : 1000))   // o teclado demora mais
            }
            try? Data(name.utf8).write(to: ready, options: .atomic)
            while FileManager.default.fileExists(atPath: ready.path) && name != "fim" { try? await Task.sleep(for: .milliseconds(50)) }
        }
    }
    private func show(_ name: String) {
        if name == "inicio" { model.envelopesMode = false; model.leaveDemo(); return }
        let isEnv = name == "envelopes" || name == "envelope" || name.hasPrefix("envelopes-")
        model.envelopesMode = isEnv
        model.startDemo()
        PhotoTour.shared.screen = name
        switch name {
        case "movimentos": model.section = .log
        case "contas": model.section = .accounts
        case "mes", "fatura", "envelopes": model.section = .month
        case "envelopes-inicio": model.section = .home
        case "envelope": model.section = .month; sheet = .envelope("mer")
        case "envelopes-definir": model.section = .month; sheet = .planEnvelopes
        case "analise": model.section = .log
        case "pote": sheet = .pot("mer")
        case "distribuir": model.section = .month; model.planEditing = true
        case "cobrir": sheet = .cover("mer")
        case "corrigir": model.change { $0.assign(model.now, "via", 1_400_000) }; sheet = .fix
        case "reserva": model.change { $0.cats["res"]?.target?.cap = 1_500_000 }; sheet = .editPot("res")
        case "lancar": sheet = .say
        case "configuracoes": model.showingSettings = true
        case "cartao": sheet = .newAccount(.card)
        case "conta": sheet = .newAccount(.cash)
        case "guia-cartoes": model.photoGuide(.cards)
        case "pagar": sheet = .pay("c1")
        case "editar-pote": sheet = .editPot("mer")
        case "guia-contas": model.photoGuide(.cash)
        case "guia-potes": model.photoGuide(.pots)
        case "guia-distribuir": model.photoGuide(.give)
        default: break
        }
    }
    #endif
}

/// Fotos das telas: `on` também para a água, que em movimento sobrecarrega o simulador.
@MainActor @Observable
final class PhotoTour {
    static let shared = PhotoTour()
    var screen = ""
    #if DEBUG
    static let on = UserDefaults.standard.string(forKey: "fotos") != nil
    #else
    static let on = false
    #endif
}

private struct NoticeBar: View {
    @Environment(AppModel.self) private var model
    var open: () -> Void
    var body: some View {
        if model.arrival != nil { bar("Arquivo pronto para abrir", "Abrir", open) }
        if let e = model.saveError { bar(e, "Tentar de novo") { model.retry() } }
        else if model.isDemo && (!PhotoTour.on || PhotoTour.shared.screen == "analise") { bar("Dados fictícios, nada é salvo", "Usar os meus") { model.leaveDemo() } }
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

struct ToastView: View {
    @Environment(AppModel.self) private var model
    var inset = 0.0
    var top = false
    var body: some View {
        ZStack {
            if let t = model.toast {
                HStack(spacing: 14) {
                    if t.failed { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.miss).accessibilityHidden(true) }
                    Text(t.text)
                    if t.canUndo { Button { model.undo() } label: { Text("Desfazer").fontWeight(.bold).frame(minHeight: 44).contentShape(.rect) } }
                }
                .font(.subheadline).padding(.horizontal, 18).frame(minHeight: 48)
                .background(Color.card, in: .capsule).overlay { Capsule().strokeBorder(Color.soft.opacity(0.25), lineWidth: 1) }.shadow(color: .black.opacity(0.18), radius: 12, y: 4)
                .padding(.bottom, inset)
                .transition(.move(edge: top ? .top : .bottom).combined(with: .opacity))
                .task(id: t.id) {
                    AccessibilityNotification.Announcement(t.text).post()
                    try? await Task.sleep(for: .seconds(6))
                    if !Task.isCancelled && model.toast?.id == t.id { model.toast = nil }
                }
            }
        }
        .animation(.snappy, value: model.toast)
        .sensoryFeedback(trigger: model.toast) { _, new in new.map { $0.failed ? .error : .success } }
    }
}

private struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @State private var picking = false
    @State private var importing = false
    @State private var failed = false
    @State private var diagnosing = false
    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(spacing: 18) {
                if model.envelopesMode {
                    HStack(spacing: 16) {
                        ForEach([Color.potOrange, Color.potMint, Color.potPink], id: \.self) { color in
                            MiniEnvelope(color: color, width: 68)
                        }
                    }
                    .padding(.top, 60)
                } else {
                    HStack(alignment: .bottom, spacing: 14) {
                        ForEach([(0.62, Color.potOrange), (0.88, Color.potMint), (0.35, Color.potPink)], id: \.0) { level, color in
                            Jar(level: level, color: color, width: 74, moving: true)
                        }
                    }
                    .padding(.top, 60)
                }
                Text(model.envelopesMode ? "Um plano claro para o mês" : "Cada real no seu pote").font(.largeTitle.weight(.bold))
                Text(model.envelopesMode
                     ? "Defina quanto quer gastar em cada envelope e acompanhe o ritmo do mês, na conta ou no cartão, sem complicação."
                     : "Distribua o dinheiro que já tem, veja o que falta para cada fatura e quanto dos próximos meses as parcelas já ocuparam.")
                    .foregroundStyle(.secondary)
                Picker("Modo", selection: $model.mode) {
                    ForEach(AppMode.allCases, id: \.self) { m in Text(m.title).tag(m) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 12)
                Button("Me ajude a escolher o modo") { diagnosing = true }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 36)
                Button { model.openGuide() } label: { Text(model.hasDraft ? "Continuar de onde parei" : "Montar meu orçamento").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).controlSize(.large)
                Button { importing = true } label: { Text("Importar arquivos").frame(maxWidth: .infinity) }.buttonStyle(.glass).controlSize(.large)
                Button { picking = true } label: { Text("Importar uma cópia").frame(maxWidth: .infinity) }.buttonStyle(.glass).controlSize(.large)
                if model.hasPrevious { Button("Recuperar o orçamento anterior") { model.recover() }.frame(minHeight: 44) }
                Button("Ver com dados fictícios") { model.startDemo() }.frame(minHeight: 44)
                Button("Começar sem o guia") { model.begin() }.frame(minHeight: 44)
                Text("Seus dados ficam só neste iPhone. Não guarde senhas nem números de cartão aqui.").font(.footnote).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center).padding(24).frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
        .background(Color.page)
        .bandStrip()
        .restoring(isPresented: $picking, failed: $failed)
        .sheet(isPresented: $importing) { ImportSheet() }
        .sheet(isPresented: $diagnosing) { DiagnosticSheet() }
        .id(model.mode)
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
        .bandStrip()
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
    @State private var reason = ""
    @State private var copy: Backup?
    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isPresented, allowedContentTypes: [.json]) { result in
                guard case .success(let url) = result else { return }
                guard let data = try? readFile(url) else { reason = "Não consegui ler o arquivo. Tente de novo."; failed = true; return }
                do { copy = try Backup(data) }
                catch BackupError.newer {
                    reason = "Esta cópia é de uma versão mais nova do app. Atualize antes de restaurar."; failed = true
                } catch BackupError.tooLarge {
                    reason = "Este arquivo é grande demais para ser uma cópia do Alexmoney."; failed = true
                } catch BackupError.corrupted(let detail) {
                    reason = "Esta cópia está danificada: \(detail)"; failed = true
                } catch {
                    let file = Importer.read(Importer.decode(data))       // não é cópia, mas pode ser um arquivo de importar
                    if file.rows.isEmpty && file.items.isEmpty && file.distributions.isEmpty && file.groupOrder.isEmpty { reason = "Este arquivo não é uma cópia do Alexmoney"; failed = true } else { model.receive(data) }
                }
            }
            .modifier(ConfirmRestore(copy: $copy))
            .alert(reason, isPresented: $failed) { Button("OK") {} }
    }
}

/// Mostra o que há na cópia e só troca o orçamento depois do sim.
private struct ConfirmRestore: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var copy: Backup?
    func body(content: Content) -> some View {
        content.alert("Substituir tudo pela cópia?", isPresented: Binding { copy != nil } set: { if !$0 { copy = nil } }, presenting: copy) { copy in
            Button("Substituir tudo", role: .destructive) {
                do { try model.restore(copy) } catch { model.toast = .init(text: "Não consegui restaurar. Tente de novo.", failed: true) }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { copy in Text(summary(copy)) }
    }

    /// O que há na cópia e o que acontece com o orçamento de agora.
    private func summary(_ copy: Backup) -> String {
        let b = copy.budget()
        func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
        let day: String
        if let exportedAt = copy.meta?.exportedAt, exportedAt.count >= 16 {
            let datePart = String(exportedAt.prefix(10))
            let timePart = exportedAt.dropFirst(11).prefix(5).replacingOccurrences(of: ":", with: "h")
            day = Dates.isDate(datePart) ? " de " + dayNumeric(datePart) + " às " + timePart : ""
        } else {
            day = Dates.isDate(copy.date) ? " de " + dayNumeric(copy.date) : ""
        }
        let targetEnv = copy.phone.envelopesMode ?? (b.envelopes.isEmpty ? false : model.envelopesMode)
        var text = "Cópia\(day): \(count(b.accounts.count, "conta ou cartão", "contas e cartões")), \(count(b.catList.filter { !$0.hidden }.count, targetEnv ? "envelope" : "pote", targetEnv ? "envelopes" : "potes")) e \(count(b.tx.count, "lançamento", "lançamentos"))."
        if !copy.history.isEmpty {
            text += " Traz \(count(copy.history.count, "ação no histórico", "ações no histórico"))."
        }
        if targetEnv != model.envelopesMode {
            text += " O modo do app também muda para \(targetEnv ? "Envelopes" : "Potes")."
        }
        if !copy.warnings.isEmpty {
            text += "\n\nAviso: \(copy.warnings.joined(separator: " "))"
        }
        if !model.budget.isEmpty {
            text += "\n\nO app fica igual à cópia. O orçamento de agora fica guardado em Configurações, para recuperar se precisar."
            if model.hasPrevious { text += " Ele toma o lugar do que já estava guardado." }
        }
        return text
    }
}
extension View {
    func restoring(isPresented: Binding<Bool>, failed: Binding<Bool>) -> some View { modifier(Restoring(isPresented: isPresented, failed: failed)) }
}

extension TabRole {
    /// Botão redondo separado, ao lado da barra. As fotos usam o Xcode 26, onde só a busca fica ali.
    #if FOTOS26
    static var apart: TabRole { .search }
    #else
    static var apart: TabRole { .prominent }
    #endif
}

// ---------- janelas do app ----------
enum Sheet: Identifiable, Hashable {
    case say, distribute, fix, planIncome, importFile, taxes, organizePots, planEnvelopes, diagnostic
    case envelope(String)
    case importInto(String), transfer(String), topUp(String)
    case cover(String)
    case tx(String), recurring(String), reschedule(String), refund(String), anticipate(String)
    case pay(String), interest(String), receive(String)
    case pot(String), editPot(String?)
    case account(String), newAccount(AccountType)
    case loan(String?), payLoan(String)
    case reconcile(String), checkInvoice(String), refinance(String)

    var id: Self { self }
}

struct SheetContent: View {
    var sheet: Sheet
    var body: some View {
        switch sheet {
        case .say: TxForm(mode: .new)
        case .distribute: DistributeSheet()
        case .fix: DistributeSheet(fixing: true)
        case .planIncome: IncomePlanSheet()
        case .planEnvelopes: EnvelopePlanSheet()
        case .diagnostic: DiagnosticSheet()
        case .envelope(let k): EnvelopeSheet(key: k)
        case .cover(let k): CoverSheet(key: k)
        case .importFile: ImportSheet()
        case .importInto(let id): ImportSheet(account: id)
        case .transfer(let id): TxForm(mode: .transfer(id))
        case .topUp(let id): TxForm(mode: .topUp(id))
        case .taxes: TaxSheet()
        case .organizePots: PotsOrganizerSheet()
        case .tx(let id): TxForm(mode: .edit(id))
        case .recurring(let id): TxForm(mode: .recurring(id))
        case .reschedule(let id): RescheduleSheet(id: id)
        case .refund(let id): TxForm(mode: .refund(id))
        case .anticipate(let id): AnticipateSheet(txId: id)
        case .pay(let c): TxForm(mode: .pay(c))
        case .receive(let id): TxForm(mode: .receive(id))
        case .interest(let c): TxForm(mode: .interest(c))
        case .pot(let k): PotSheet(key: k)
        case .editPot(let id): PotForm(id: id)
        case .account(let id): AccountForm(id: id, type: .cash)
        case .newAccount(let t): AccountForm(id: nil, type: t)
        case .loan(let id): LoanForm(id: id)
        case .payLoan(let id): PayLoanSheet(id: id)
        case .reconcile(let id): ReconcileSheet(id: id)
        case .checkInvoice(let c): CheckInvoiceSheet(card: c)
        case .refinance(let c): RefinanceSheet(card: c)
        }
    }
}

extension View {
    func sheets(_ item: Binding<Sheet?>) -> some View {
        sheet(item: item) { SheetContent(sheet: $0) }
    }
}
