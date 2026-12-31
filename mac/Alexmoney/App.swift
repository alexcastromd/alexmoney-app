import AlexmoneyCore
import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main struct AlexmoneyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = Model()
    var body: some Scene {
        Window("Alexmoney", id: "main") {
            RootView(sync: model.sync).environmentObject(model)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .undoRedo) {
                Button("Desfazer") { if !NSApp.sendAction(Selector(("undo:")), to: nil, from: nil) { model.undo() } }.keyboardShortcut("z")
            }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: Model
    @ObservedObject var sync: SyncController
    @State private var entry = false
    @State private var arriving: Arriving?
    @State private var exported: String?

    struct Arriving: Identifiable { let id = UUID(); var copy: Backup; var name: String }

    var body: some View {
        HStack(spacing: 0) {
            side
            Color.line.frame(width: 1)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.page)
        .frame(minWidth: 900, minHeight: 560)
        .font(.system(size: 13))
        .sheet(isPresented: $entry) { EntryView().environmentObject(model) }
        .sheet(isPresented: Binding(get: { sync.review != nil && !entry }, set: { if !$0 { sync.later() } })) {
            if let plan = sync.review { SyncReview(plan: plan, sync: sync) }
        }
        .task { await sync.automatic() }
        .alert("Trocar tudo pela cópia?", isPresented: Binding(get: { arriving != nil }, set: { if !$0 { arriving = nil } }), presenting: arriving) { a in
            Button("Trocar", role: .destructive) { if model.restore(a.copy) { model.section = .plan } }
            Button("Cancelar", role: .cancel) {}
        } message: { a in
            Text(summary(a))
        }
        .alert("Alexmoney", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("Entendi", role: .cancel) {}
        } message: { Text(model.problem ?? "") }
        .alert("Cópia exportada", isPresented: Binding(get: { exported != nil }, set: { if !$0 { exported = nil } })) {
            Button("Entendi", role: .cancel) {}
        } message: { Text("\(exported ?? "")\n\nNo iPhone, use \"Restaurar cópia\" para trazer o que mudou aqui. Restaurar troca o orçamento de lá pelo da cópia.") }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshDay()
            Task { await sync.automatic() }
        }
    }

    private var side: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Alexmoney").font(.system(size: 16, weight: .heavy)).foregroundStyle(Color.brand).padding(.horizontal, 10).padding(.top, 36).padding(.bottom, 8)
            Picker("Modo", selection: $model.envelopesMode) {
                Text("Potes").tag(false)
                Text("Envelopes").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            ForEach(Model.Section.allCases, id: \.self) { s in
                let label = s == .plan && model.envelopesMode ? "Envelopes" : s.rawValue
                nav(label, on: model.section == s) { model.section = s }
            }
            nav("Importar cópia") { open() }
            nav("Exportar cópia") { export() }.disabled(model.budget.isEmpty)
            Spacer()
            if model.canUndo { nav("Desfazer") { model.undo() } }
        }
        .padding(8).frame(width: 180).background(Color.sidebar)
    }

    private func nav(_ title: String, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).fontWeight(on ? .semibold : .medium).foregroundStyle(on ? Color.onAct : Color.primary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 7)
                .background(on ? Color.act : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var content: some View {
        if model.section == .sync {
            SyncView(sync: sync)
        } else if model.budget.isEmpty {
            VStack(spacing: 14) {
                message("Traga seu orçamento do iPhone", "No iPhone, exporte uma cópia em Configurações e mande para este Mac.").fixedSize(horizontal: false, vertical: true)
                Button("Importar cópia") { open() }.controlSize(.large).keyboardShortcut(.defaultAction)
            }
        } else if model.section == .plan {
            PlanView(entry: $entry)
        } else {
            AccountsView(entry: $entry)
        }
    }

    private func message(_ title: String, _ text: String) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.title2.weight(.bold))
            Text(text).foregroundStyle(Color.soft).multilineTextAlignment(.center)
        }
        .padding(30)
    }

    private func summary(_ a: Arriving) -> String {
        let b = a.copy.budget()
        let day = a.copy.date.isEmpty ? "" : " de \(dayShort(a.copy.date))"
        return "A cópia\(day) tem \(b.accounts.count) contas e cartões, \(b.cats.count) potes e \(b.tx.count) lançamentos." + (model.budget.isEmpty ? "" : " O que está no Mac agora fica guardado.")
    }

    private func open() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "Escolha a cópia exportada pelo Alexmoney"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { arriving = Arriving(copy: try Backup(Data(contentsOf: url)), name: url.lastPathComponent) }
        catch BackupError.newer { model.problem = "Esta cópia é de uma versão mais nova do app." }
        catch BackupError.tooLarge { model.problem = "Este arquivo é grande demais para ser uma cópia do Alexmoney." }
        catch BackupError.corrupted(let detail) { model.problem = "Cópia inválida: \(detail)" }
        catch { model.problem = "Este arquivo não é uma cópia do Alexmoney." }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "alexmoney-\(Dates.exportStamp())"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try model.exportCopy().write(to: url, options: .atomic); exported = url.lastPathComponent }
        catch { model.problem = "Não consegui exportar: \(error.localizedDescription)" }
    }
}
