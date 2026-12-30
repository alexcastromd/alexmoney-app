// [Compartilhado: Potes e Envelopes] Organização de categorias (`Budget.cats`) e grupos (`Budget.groups`).
import AlexmoneyCore
import SwiftUI

/// Potes/envelopes e grupos num lugar só: ordem, nome dos grupos e itens escondidos.
struct PotsOrganizer: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: Sheet?
    @State private var renaming: String?
    @State private var name = ""

    private typealias PotGroup = (name: String, pots: [Pot])

    private var potGroups: [PotGroup] {
        model.budget.groupList.map { g in (name: g, pots: model.pots.filter { $0.group == g }) }.filter { !$0.pots.isEmpty }
    }

    var body: some View {
        let groups = potGroups, hidden = model.budget.catList.filter(\.hidden)
        let singular = model.mode.itemSingular, plural = model.mode.itemPlural
        List {
            Section {
                ForEach(groups, id: \.name) { g in
                    Button { name = g.name; renaming = g.name } label: {
                        HStack(spacing: 12) {
                            Row(title: g.name, detail: "\(g.pots.count) \(g.pots.count == 1 ? singular : plural)") { Seal(symbol: "folder.fill", color: .brand) }
                            Text("Renomear").font(.subheadline.weight(.semibold)).foregroundStyle(Color.brand)
                            handle
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                .onMove { from, to in move(groups.map(\.name), from, to) }
            } header: { Text("Grupos") } footer: { Text("Toque para renomear. Segure e arraste para mudar a ordem.") }
            .listRowBackground(Color.card)
            ForEach(groups, id: \.name) { g in
                Section(g.name) {
                    ForEach(g.pots) { p in
                        Button { sheet = .editPot(p.id) } label: {
                            HStack(spacing: 12) {
                                if model.envelopesMode {
                                    MiniEnvelope(color: model.color(p.id))
                                } else {
                                    Jar(level: potLevel(p, model.envelope(p.id)), color: model.color(p.id), symbol: model.symbol(p.id), width: 30)
                                }
                                Text(p.name).fontWeight(.medium).frame(maxWidth: .infinity, alignment: .leading)
                                handle
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                    .onMove { from, to in move(g, from, to) }
                }
                .listRowBackground(Color.card)
            }
            if !hidden.isEmpty {
                Section {
                    ForEach(hidden) { p in
                        HStack(spacing: 12) {
                            Seal(symbol: model.symbol(p.id), color: model.color(p.id))
                            Text(p.name).frame(maxWidth: .infinity, alignment: .leading)
                            Button("Mostrar") { model.change("\(singular.capitalizedFirst) de volta") { $0.cats[p.id]?.hidden = false } }
                                .buttonStyle(.bordered).accessibilityLabel("Mostrar \(p.name)")
                        }
                    }
                } header: { Text("\(plural.capitalizedFirst) escondidos") } footer: { Text(model.envelopesMode ? "São os removidos que já tinham histórico." : "São os removidos que já tinham histórico. Voltam sem meta.") }
                .listRowBackground(Color.card)
            }
        }
        .pageBackground()
        .navigationTitle("\(plural.capitalizedFirst) e grupos")
        .navigationBarTitleDisplayMode(.inline)
        .bandBar()
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Novo \(singular)", systemImage: "plus") { sheet = .editPot(nil) } } }
        .alert("Renomear grupo", isPresented: Binding { renaming != nil } set: { if !$0 { renaming = nil } }, presenting: renaming) { old in
            TextField("Nome do grupo", text: $name)
            Button("Salvar") {
                let new = name.trimmingCharacters(in: .whitespaces)
                if !new.isEmpty && new != old { model.change("Grupo renomeado") { $0.renameGroup(old, to: new) } }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in Text("Se usar o nome de outro grupo, os dois se juntam.") }
        .sheets($sheet)
    }

    private var handle: some View { Image(systemName: "line.3.horizontal").foregroundStyle(Color.soft).accessibilityHidden(true) }

    private func move(_ names: [String], _ from: IndexSet, _ to: Int) {
        var order = names
        order.move(fromOffsets: from, toOffset: to)
        model.change("Grupos reordenados") { $0.reorderGroups(order) }
    }

    private func move(_ g: PotGroup, _ from: IndexSet, _ to: Int) {
        var ids = g.pots.map(\.id)
        let moved = from.map { ids[$0] }
        ids.move(fromOffsets: from, toOffset: to)
        guard let last = ids.lastIndex(where: { moved.contains($0) }) else { return }
        let before = last + 1 < ids.count ? ids[last + 1] : nil
        model.change("\(model.potWord.capitalizedFirst) movido") {
            $0.reorderGroups($0.groupList)          // a ordem dos grupos não muda junto
            $0.moveCategories(moved, to: g.name, before: before)
        }
    }
}

/// A mesma tela numa janela, aberta pelo Plano.
struct PotsOrganizerSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            PotsOrganizer().toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
        }
        .overlay(alignment: .bottom) { ToastView(inset: 24) }
        .presentationDragIndicator(.visible)
    }
}
