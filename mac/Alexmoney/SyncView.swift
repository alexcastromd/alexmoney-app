import AlexmoneyCore
import SwiftUI

struct SyncView: View {
    @ObservedObject var sync: SyncController
    @State private var repo = ""
    @State private var token = ""
    @State private var password = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Sincronizar").font(.title2.weight(.bold))
                if let c = sync.config { connected(c) } else { setup }
                if !sync.message.isEmpty { Text(sync.message).foregroundStyle(sync.failed ? Color.red : Color.soft) }
            }
            .frame(maxWidth: 440, alignment: .leading).padding(30).frame(maxWidth: .infinity)
        }
        .task { await sync.loadConfigIfNeeded() }
    }

    private func connected(_ c: SyncConfig) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ligado a \(c.repo).").foregroundStyle(Color.soft)
            HStack {
                Button(sync.working ? "Conferindo..." : "Sincronizar agora") { Task { await sync.check(quiet: false) } }
                    .controlSize(.large).keyboardShortcut(.defaultAction).disabled(sync.working)
                Button("Desligar") { sync.disconnect() }.controlSize(.large).disabled(sync.working)
            }
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Seus dados vão para um repositório privado seu no GitHub, embaralhados com a senha. Use a mesma senha no iPhone.")
                .foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
            TextField("Repositório (seu-usuario/alexmoney-dados)", text: $repo)
            SecureField("Chave de acesso do GitHub", text: $token)
            SecureField("Senha para embaralhar", text: $password)
            Button(sync.working ? "Conectando..." : "Conectar") {
                Task { await sync.connect(SyncConfig(repo: repo, token: token, password: password)) }
            }
            .controlSize(.large).keyboardShortcut(.defaultAction)
            .disabled(sync.working || repo.isEmpty || token.isEmpty || password.isEmpty)
        }
        .textFieldStyle(.roundedBorder)
    }
}

struct SyncReview: View {
    var plan: SyncPlan
    @ObservedObject var sync: SyncController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sincronizar?").font(.title3.weight(.bold))
            if plan.conflicts > 0 {
                Text("\(plan.conflicts) \(plan.conflicts == 1 ? "item mudou" : "itens mudaram") nos dois aparelhos. Ficou a mudança mais recente.")
                    .foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
            }
            List {
                part("Chega neste Mac", plan.incoming)
                part("Vai para a nuvem", plan.outgoing)
            }
            .frame(height: 280)
            HStack {
                Spacer()
                Button("Agora não") { sync.later() }.keyboardShortcut(.cancelAction)
                Button("Confirmar") { Task { await sync.confirm() } }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 440)
    }

    @ViewBuilder private func part(_ title: String, _ items: [SyncItem]) -> some View {
        if !items.isEmpty {
            Section("\(title) (\(items.count))") {
                ForEach(items) { i in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(i.title)
                            Text(i.change).font(.caption).foregroundStyle(Color.soft)
                        }
                        Spacer()
                        if let v = i.value { Text(reais(v)).monospacedDigit() }
                    }
                }
            }
        }
    }
}
