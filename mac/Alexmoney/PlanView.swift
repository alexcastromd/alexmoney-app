import AlexmoneyCore
import SwiftUI

private let column = 110.0

struct PlanView: View {
    @EnvironmentObject private var model: Model
    @Binding var entry: Bool
    @State private var distributing = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if model.envelopesMode {
                    envelopeBand
                    envelopeTable
                } else {
                    band
                    Card {
                        header
                        ForEach(groups, id: \.name) { g in
                            Text(g.name.isEmpty ? "Sem grupo" : g.name).fontWeight(.bold).foregroundStyle(Color.brand)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 6).background(Color.page.opacity(0.6))
                            ForEach(g.pots) { row($0) }
                        }
                    }
                }
                ForEach(model.activeCards) { invoice($0) }
            }
            .padding(14)
        }
    }

    private var envelopeBand: some View {
        let s = model.envSummary
        let br = model.envBridge
        let mainStat = Stat(
            title: s.total == 0 ? "Gastei no mês" : s.left < 0 ? "Passou do plano" : "Ainda posso gastar",
            value: s.total == 0 ? s.spentTotal : s.left
        )
        return Band(
            main: mainStat,
            others: [
                Stat(title: "Nas contas hoje", value: br.cashOnBudget),
                Stat(title: "Sobra após faturas", value: br.sobraAposFaturas),
                Stat(title: "Máximo do mês", value: br.maxSafeCap),
                Stat(title: "Já comprometido", value: br.floor.total),
            ]
        ) {
            HStack(spacing: 6) {
                Button { model.month = Dates.add(model.month, -1) } label: { Image(systemName: "chevron.left") }
                    .disabled(model.month <= model.calc.start).accessibilityLabel("Mês anterior")
                Text(monthLong(model.month)).font(.system(size: 16, weight: .bold)).frame(minWidth: 140)
                Button { model.month = Dates.add(model.month, 1) } label: { Image(systemName: "chevron.right") }
                    .disabled(model.month >= Dates.add(model.now, 12)).accessibilityLabel("Próximo mês")
                if model.month != model.now { Button("Hoje") { model.month = model.now }.buttonStyle(BandButton()).padding(.leading, 6) }
            }
            .buttonStyle(.plain)
        } actions: {
            Button("Lançar") { entry = true }.buttonStyle(BandButton())
            Button(distributing ? "Concluir" : "Editar limites") {
                NSApp.keyWindow?.makeFirstResponder(nil)
                distributing.toggle()
            }
            .buttonStyle(BandButton())
        }
    }

    private var envelopeTable: some View {
        let s = model.envSummary
        let envGroups: [(name: String, pots: [Pot])] = model.budget.groupList.compactMap { g in
            let pots = model.pots.filter { $0.group == g && Engine.countsInEnvelopes(model.budget, $0.id) }
            return pots.isEmpty ? nil : (g, pots)
        }
        return Card {
            HStack {
                Text("Envelope").frame(maxWidth: .infinity, alignment: .leading)
                ForEach(["Limite", "Gasto", "Resta"], id: \.self) { Text($0).frame(width: column, alignment: .trailing) }
            }
            .font(.system(size: 11)).foregroundStyle(Color.soft).padding(.horizontal, 14).padding(.vertical, 8)
            ForEach(envGroups, id: \.name) { g in
                Text(g.name.isEmpty ? "Sem grupo" : g.name).fontWeight(.bold).foregroundStyle(Color.brand)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 6).background(Color.page.opacity(0.6))
                ForEach(g.pots) { pot in envelopeRow(pot, s) }
            }
        }
    }

    private func envelopeRow(_ pot: Pot, _ s: EnvelopeSummary) -> some View {
        let limit = s.values[pot.id] ?? 0
        let carry = s.carry[pot.id] ?? 0
        let avail = s.availableLimit(pot.id)
        let spent = s.spent[pot.id] ?? 0
        let left = s.remaining(pot.id)
        let over = avail > 0 && left < 0
        let rollover = s.rolloverActive.contains(pot.id)
        let spec = PotIcons.find(PotIcons.key(id: pot.id, pot: pot))
        let color = over ? Color.miss : spec.color.color
        let ratio = avail > 0 ? min(1, max(0, Double(spent) / Double(avail))) : 0
        return HStack {
            HStack(spacing: 10) {
                Seal(symbol: spec.symbol, color: color)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(pot.name).fontWeight(.medium).lineLimit(1)
                        if distributing {
                            Button(rollover ? "Acumula" : "Zera") { model.toggleRollover(pot.id) }
                                .buttonStyle(.bordered).controlSize(.mini)
                        } else if rollover {
                            Text(carry > 0 ? "Acumula (+\(num(carry)))" : "Acumula")
                                .font(.system(size: 10)).foregroundStyle(Color.soft)
                        }
                    }
                    if avail > 0 {
                        ZStack(alignment: .leading) {
                            Capsule().fill(color.opacity(0.15)).frame(width: 120, height: 3)
                            Capsule().fill(color).frame(width: 120 * ratio, height: 3)
                        }
                        .accessibilityHidden(true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if distributing && model.month >= model.now {
                    MoneyField(value: limit) { model.setEnvelopeLimit(pot.id, $0) }.id("env-\(pot.id)-\(model.month)")
                } else {
                    Text(limit > 0 ? num(limit) : "—")
                }
            }
            .frame(width: column, alignment: .trailing)
            Text(num(spent)).frame(width: column, alignment: .trailing)
            Text(avail > 0 ? num(left) : "—").fontWeight(.semibold).foregroundStyle(over ? Color.miss : Color.primary).frame(width: column, alignment: .trailing)
        }
        .monospacedDigit().padding(.horizontal, 14).padding(.vertical, 6)
        .overlay(alignment: .top) { Color.line.frame(height: 1) }
    }

    private var groups: [(name: String, pots: [Pot])] {
        model.budget.groupList.compactMap { g in
            let pots = model.pots.filter { $0.group == g }
            return pots.isEmpty ? nil : (g, pots)
        }
    }

    private var band: some View {
        Band(main: Stat(title: model.free < 0 ? "Falta" : "Para distribuir", value: model.free),
             others: [Stat(title: "Nos potes", value: model.inPots), Stat(title: "Para faturas", value: model.forBills), Stat(title: "Nas contas hoje", value: model.cashToday)]) {
            HStack(spacing: 6) {
                Button { model.month = Dates.add(model.month, -1) } label: { Image(systemName: "chevron.left") }
                    .disabled(model.month <= model.calc.start).accessibilityLabel("Mês anterior")
                Text(monthLong(model.month)).font(.system(size: 16, weight: .bold)).frame(minWidth: 140)
                Button { model.month = Dates.add(model.month, 1) } label: { Image(systemName: "chevron.right") }
                    .disabled(model.month >= Dates.add(model.now, 12)).accessibilityLabel("Próximo mês")
                if model.month != model.now { Button("Hoje") { model.month = model.now }.buttonStyle(BandButton()).padding(.leading, 6) }
            }
            .buttonStyle(.plain)
        } actions: {
            Button("Lançar") { entry = true }.buttonStyle(BandButton())
            Button(distributing ? "Concluir" : "Distribuir") {
                NSApp.keyWindow?.makeFirstResponder(nil)        // grava o campo aberto antes de fechar
                distributing.toggle()
            }
            .buttonStyle(BandButton())
        }
    }

    private var header: some View {
        HStack {
            Text("Pote").frame(maxWidth: .infinity, alignment: .leading)
            ForEach(["Distribuído", "Gasto", "Disponível"], id: \.self) { Text($0).frame(width: column, alignment: .trailing) }
        }
        .font(.system(size: 11)).foregroundStyle(Color.soft).padding(.horizontal, 14).padding(.vertical, 8)
    }

    private func row(_ pot: Pot) -> some View {
        let env = model.envelope(pot.id)
        let spec = PotIcons.find(PotIcons.key(id: pot.id, pot: pot))
        let color = env.overCash > 0 ? Color.miss : spec.color.color
        let full = max(pot.target?.cap ?? pot.target?.v ?? 0, env.carry + env.assigned + env.inflow)
        let level = full > 0 ? min(1, max(0, Double(env.avail) / Double(full))) : 0
        return HStack {
            HStack(spacing: 10) {
                Seal(symbol: spec.symbol, color: color)
                VStack(alignment: .leading, spacing: 3) {
                    Text(pot.name).fontWeight(.medium).lineLimit(1)
                    ZStack(alignment: .leading) {
                        Capsule().fill(color.opacity(0.15)).frame(width: 120, height: 3)
                        Capsule().fill(color).frame(width: 120 * level, height: 3)
                    }
                    .accessibilityHidden(true)
                    if env.overCard > 0 { Text("\(reais(env.overCard)) no cartão, já está na fatura").font(.system(size: 11)).foregroundStyle(Color.soft) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if distributing { MoneyField(value: env.assigned) { model.assign(pot.id, $0) }.id("\(pot.id)-\(model.month)") }
                else { Text(num(env.assigned)) }
            }
            .frame(width: column, alignment: .trailing)
            Text(num(env.spent)).frame(width: column, alignment: .trailing)
            Text(num(env.avail)).fontWeight(.semibold).foregroundStyle(env.overCash > 0 ? Color.miss : Color.primary).frame(width: column, alignment: .trailing)
        }
        .monospacedDigit().padding(.horizontal, 14).padding(.vertical, 6)
        .overlay(alignment: .top) { Color.line.frame(height: 1) }
    }

    /// A fatura do mês escolhido, com quanto já está separado para ela.
    @ViewBuilder private func invoice(_ c: CardStatus) -> some View {
        let m = model.month, current = m == model.now, inv = c.list.first { $0.inv == m }
        let owe = current ? c.toPay : max(0, inv?.total ?? 0)
        if m >= model.now && owe > 0 {
            let set = model.envelope(cardKey(c.id)).avail
            let missing = current ? c.missing : max(0, owe - c.covered(m, reserve: set))
            let late = current && c.rolled > 0 ? c.lateSince : nil
            let due = dayShort(late ?? (current ? c.next.due : inv?.due ?? Engine.dueDate(c.card, m)))
            Card {
                HStack(spacing: 10) {
                    BankMark(name: c.card.name)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Fatura \(c.card.name)").fontWeight(.bold)
                        Text(late == nil ? "vence \(due)" : "venceu \(due)").font(.system(size: 11)).foregroundStyle(late == nil ? Color.soft : Color.miss)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(num(owe)).fontWeight(.bold).monospacedDigit()
                        Text(missing > 0 ? "Falta \(num(missing))" : "Coberta").font(.system(size: 11)).foregroundStyle(missing > 0 ? Color.miss : Color.soft)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
            }
        }
    }
}
