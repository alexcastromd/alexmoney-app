import AlexmoneyCore
import SwiftUI

/// A seção em Configurações.
struct SyncSection: View {
    @ObservedObject var sync: SyncController
    @State private var repo = ""
    @State private var token = ""
    @State private var password = ""

    var body: some View {
        Section {
            if let c = sync.config {
                LabeledContent("Ligado a", value: c.repo)
                Button(sync.working ? "Conferindo..." : "Sincronizar agora", systemImage: "arrow.triangle.2.circlepath") { Task { await sync.check(quiet: false) } }
                    .disabled(sync.working)
                Button("Desligar neste iPhone", role: .destructive) { sync.disconnect() }.disabled(sync.working)
            } else {
                TextField("seu-usuario/alexmoney-dados", text: $repo).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Chave de acesso do GitHub", text: $token)
                SecureField("Senha para embaralhar", text: $password)
                Button(sync.working ? "Conectando..." : "Conectar") {
                    Task { await sync.connect(SyncConfig(repo: repo, token: token, password: password)) }
                }
                .disabled(sync.working || repo.isEmpty || token.isEmpty || password.isEmpty)
            }
        } header: { Text("Sincronizar com o Mac") } footer: {
            Text(sync.message.isEmpty ? "Seus dados vão para um repositório privado seu no GitHub, embaralhados com a senha." : sync.message)
                .foregroundStyle(sync.failed ? Color.red : Color.secondary)
        }
        .task { await sync.loadConfigIfNeeded() }
    }
}

struct SyncReview: View {
    var plan: SyncPlan
    @ObservedObject var sync: SyncController

    var body: some View {
        NavigationStack {
            List {
                if plan.conflicts > 0 {
                    Text("\(plan.conflicts) \(plan.conflicts == 1 ? "item mudou" : "itens mudaram") nos dois aparelhos. Ficou a mudança mais recente.")
                }
                part("Chega neste iPhone", plan.incoming)
                part("Vai para a nuvem", plan.outgoing)
            }
            .navigationTitle("Sincronizar?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Agora não") { sync.later() } }
                ToolbarItem(placement: .confirmationAction) { Button("Confirmar") { Task { await sync.confirm() } } }
            }
        }
    }

    @ViewBuilder private func part(_ title: String, _ items: [SyncItem]) -> some View {
        if !items.isEmpty {
            Section("\(title) (\(items.count))") {
                ForEach(items) { i in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(i.title)
                            Text(i.change).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let v = i.value { Text(reais(v)).monospacedDigit() }
                    }
                }
            }
        }
    }
}

/// A conferência, por cima da tela que estiver aberta.
struct SyncPresenter: ViewModifier {
    @ObservedObject var sync: SyncController
    var active: Bool

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { active && sync.review != nil }, set: { if !$0 { sync.later() } })) {
            if let plan = sync.review { SyncReview(plan: plan, sync: sync) }
        }
    }
}
