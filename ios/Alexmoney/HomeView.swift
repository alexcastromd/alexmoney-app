// [Compartilhado: Potes e Envelopes] Tela inicial adaptada ao `AppMode` (faixa, virada do mês, alertas e fixados).
import AlexmoneyCore
import SwiftUI

/// A primeira tela, "o que faço agora?": o dinheiro nas contas, o que pede atenção, o que vem e os potes fixados. Sempre do mês atual.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    @State private var path: [Destination] = []
    @State private var sheet: Sheet?
    @AppStorage("virada") private var turned = ""        // mês cuja virada a pessoa já viu (Modo Potes)
    @AppStorage("virada-envelopes") private var turnedEnv = ""  // mês cuja virada a pessoa já viu (Modo Envelopes)
    @State private var turnedDemo = false
    @State private var turnedEnvDemo = false
    @State private var allDues = false

    enum Destination: Hashable { case invoice(String), analysis }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if model.activeAccounts.isEmpty { FirstAccounts(sheet: $sheet) } else { content }
                }
                .padding(.bottom, 24)
            }
            .background(Color.page)
            .navigationTitle("Início")
            .navigationBarTitleDisplayMode(.inline)
            .bandBar()
            .navigationDestination(for: Destination.self) { d in
                switch d {
                case .invoice(let id): InvoiceView(id: id)
                case .analysis: AnalysisView()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Estatísticas", systemImage: "chart.bar.fill") { path.append(.analysis) }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Configurações", systemImage: "gearshape") { model.showingSettings = true }
                }
            }
        }
        .sheets($sheet)
    }

    @ViewBuilder private var content: some View {
        if model.envelopesMode {
            envelopeTop
            envelopeTurnover
            needs
            upcoming
            receivables
            kept
            envelopePins
        } else {
            band
            turnover
            income
            needs
            upcoming
            receivables
            kept
            pins
        }
    }

    // ---------- modo Envelopes ----------
    /// 1 número principal (Ainda posso gastar no mês) + barra compacta de contexto bancário + saúde do plano.
    @ViewBuilder private var envelopeTop: some View {
        let s = model.envelopeSummary(model.now)
        let br = model.envelopeBridge(model.now)
        Button { model.month = model.now; model.section = .month } label: {
            EnvelopeBand(summary: s, month: model.now)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Abrir Envelopes")
        if s.total == 0 {
            Button { sheet = .planEnvelopes } label: { Text("Definir quanto quero gastar").frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent).controlSize(.large).padding(.horizontal, side).padding(.top, 20)
        }
        // Barra compacta de contexto bancário: Nas contas hoje · Sobra após faturas.
        Card {
            Button { model.section = .accounts } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nas contas hoje").font(.caption).foregroundStyle(Color.soft)
                        Text(reais(br.cashOnBudget)).font(.headline).monospacedDigit()
                            .foregroundStyle(br.cashOnBudget < 0 ? Color.miss : Color.primary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Divider().frame(height: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sobra após faturas").font(.caption).foregroundStyle(Color.soft)
                        Text(reais(br.sobraAposFaturas)).font(.headline).monospacedDigit()
                            .foregroundStyle(br.sobraAposFaturas < 0 ? Color.miss : Color.good)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .cardRow()
            }
            .buttonStyle(.plain)
            if s.total > 0 && s.left > br.cashOnBudget, let nextDate = br.nextIncomeDate {
                Text("O plano do mês conta com a próxima entrada prevista para \(dayShort(nextDate)).")
                    .font(.caption).foregroundStyle(Color.soft).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.bottom, 10)
            }
            ForEach(model.activeCards.filter { $0.toPay > 0 }) { c in
                Button { path.append(.invoice(c.id)) } label: {
                    Row(title: "Fatura \(c.card.name)", detail: invoiceNote(c), value: num(c.toPay)) { Seal(symbol: "creditcard.fill", color: CardColor.of(c.card.name).0) }.cardRow()
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 14)

        // Saúde do plano: Plano vs. Máximo do mês, Já comprometido e Sobra para sair do float.
        if s.total > 0 || br.floor.total > 0 || br.floatSurplus > 0 {
            Card {
                if s.total > 0 && (br.maxSafeCap > 0 || br.containmentMode) {
                    Button { sheet = .planEnvelopes } label: {
                        Row(
                            title: "Plano vs. Máximo do mês",
                            detail: br.planOverMax > 0
                                ? "Seu plano passa \(reais(br.planOverMax)) do máximo seguro"
                                : "Cabe no máximo seguro (\(reais(br.maxSafeCap)))",
                            value: num(s.total),
                            valueColor: br.planOverMax > 0 ? .miss : .primary,
                            detailColor: br.planOverMax > 0 ? .miss : .soft
                        ) { Seal(symbol: br.planOverMax > 0 ? "exclamationmark.triangle.fill" : "checkmark.shield.fill", color: br.planOverMax > 0 ? .miss : .potBlue) }
                        .cardRow()
                    }
                    .buttonStyle(.plain)
                }
                if br.floor.total > 0 {
                    Row(
                        title: "Já comprometido",
                        detail: "Parcelas, acordos e fixos do mês",
                        value: num(br.floor.total),
                        valueColor: .soft
                    ) { Seal(symbol: "calendar.badge.clock", color: .potOrange) }
                    .cardRow()
                }
                if br.floatSurplus > 0 {
                    Row(
                        title: "Sobra para sair do float",
                        detail: "Folga protegida em conta, sem inflar o teto",
                        value: num(br.floatSurplus),
                        valueColor: .good
                    ) { Seal(symbol: "leaf.fill", color: .potGreen) }
                    .cardRow()
                }
                if br.readyForPots {
                    Button { model.showingSettings = true } label: {
                        Row(
                            title: "Caixa cobre a fatura com folga",
                            detail: "Se quiser, conheça o Modo Potes mantendo seu histórico"
                        ) { Seal(symbol: "drop.fill", color: .potTeal) }
                        .cardRow()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 12)
        }
    }

    // ---------- virada do mês (Envelopes) ----------
    @ViewBuilder private var envelopeTurnover: some View {
        let early = Dates.day(model.today) <= 10 || PhotoTour.shared.screen == "virada"
        if early, model.month == model.now, model.isDemo ? !turnedEnvDemo : turnedEnv != model.now, let t = Engine.envelopeTurnover(model.budget, model.now) {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(monthName(t.month).capitalizedFirst) terminou").font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
                    if t.planned > 0 { fact("Valor planejado", t.planned) }
                    fact("Total gasto", t.spent)
                    if t.planned > 0 {
                        fact(t.saved >= 0 ? "Economizou no mês" : "Passou do plano", abs(t.saved), bad: t.saved < 0)
                    }
                    if t.withinCount > 0 || t.overCount > 0 {
                        Text("\(t.withinCount) \(t.withinCount == 1 ? "envelope" : "envelopes") dentro do limite" + (t.overCount > 0 ? " · \(t.overCount) \(t.overCount == 1 ? "passou" : "passaram")" : ""))
                            .font(.subheadline)
                            .foregroundStyle(t.overCount > 0 ? Color.miss : Color.good)
                    }
                    Button {
                        withAnimation { if model.isDemo { turnedEnvDemo = true } else { turnedEnv = model.now } }
                    } label: {
                        Text("Entendi").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain).foregroundStyle(Color.brand)
                }
                .padding(.horizontal, 16).padding(.top, 12)
            }
            .padding(.top, 12)
        }
    }

    // ---------- envelopes fixados ----------
    @ViewBuilder private var envelopePins: some View {
        let list = model.pots.filter(\.pinned)
        let s = model.envelopeSummary(model.now)
        header("Envelopes fixados")
        if list.isEmpty {
            Text("Para fixar um envelope aqui, abra-o em Envelopes e toque em Fixar no Início.")
                .font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: size.isAccessibilitySize ? 1 : 3), spacing: 10) {
                ForEach(list) { p in
                    let limit = s.values[p.id] ?? 0
                    let spent = s.spent[p.id] ?? 0
                    let left = s.remaining(p.id)
                    let over = limit > 0 && left < 0
                    Button { sheet = .envelope(p.id) } label: {
                        VStack(spacing: 6) {
                            MiniEnvelope(color: over ? .miss : model.color(p.id), width: 40)
                            Text(p.name).font(.footnote.weight(.medium))
                            if limit == 0 {
                                Text(spent > 0 ? "Gasto \(num(spent))" : "Sem limite")
                                    .font(.caption.weight(.medium)).monospacedDigit()
                                    .foregroundStyle(Color.soft)
                            } else {
                                Text(num(left))
                                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                                    .foregroundStyle(over ? Color.miss : Color.primary)
                            }
                        }
                        .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 6).padding(.vertical, 12).frame(maxWidth: .infinity)
                        .background(Color.card, in: .rect(cornerRadius: 20)).contentShape(.rect(cornerRadius: 20))
                    }
                    .buttonStyle(.plain)
                    .contextMenu { Button("Tirar do Início", systemImage: "pin.slash") { model.pin(p.id, false) } }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, side)
        }
    }
    private func invoiceNote(_ c: CardStatus) -> String {
        if c.isOverdue { return "Venceu \(dayShort(c.displayDue))" }
        let due = "Vence \(dayShort(c.next.due))"
        let before = c.list.first { $0.inv == Dates.add(c.next.inv, -1) }?.total ?? 0
        if before <= 0 || before == c.toPay { return due }
        return "\(due) · \(num(abs(c.toPay - before))) \(c.toPay < before ? "a menos" : "a mais") que a anterior"
    }

    private func header(_ title: String) -> some View { GroupTitle(title: title).padding(.horizontal, side).padding(.top, 18).padding(.bottom, 10) }

    // ---------- faixa ----------
    private var band: some View {
        Band {
            VStack(spacing: 2) {
                Text("Nas contas hoje").font(.subheadline)
                Money(value: model.cashToday)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }
    }

    // ---------- virada do mês ----------
    /// Nos primeiros dias do mês, conta como o anterior terminou. Some depois de vista.
    @ViewBuilder private var turnover: some View {
        let early = Dates.day(model.today) <= 10 || PhotoTour.shared.screen == "virada"
        if early, model.month == model.now, model.isDemo ? !turnedDemo : turned != model.now, let t = Engine.turnover(model.calc, model.now) {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(monthName(Dates.add(model.now, -1)).capitalizedFirst) terminou").font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
                    fact("Sobrou nos potes e continua neles", t.kept)
                    fact("Estouro que saiu do dinheiro livre", t.cash, bad: true)
                    fact("Estouro que ficou no cartão", t.card, bad: true)
                    fact("Livre para distribuir agora", max(0, model.free))
                    Button { withAnimation { if model.isDemo { turnedDemo = true } else { turned = model.now } } } label: { Text("Entendi").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect) }
                        .buttonStyle(.plain).foregroundStyle(Color.brand)
                }
                .padding(.horizontal, 16).padding(.top, 12)
            }
            .padding(.top, 12)
        }
    }
    @ViewBuilder private func fact(_ title: String, _ v: Int, bad: Bool = false) -> some View {
        if v > 0 {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title).foregroundStyle(Color.soft).frame(maxWidth: .infinity, alignment: .leading)
                Text(reais(v)).fontWeight(.semibold).monospacedDigit().foregroundStyle(bad ? Color.miss : Color.primary).fixedSize()
            }
            .font(.subheadline).accessibilityElement(children: .combine)
        }
    }

    // ---------- próximo dinheiro ----------
    /// Antes de cair, dá para planejar; depois que cai, o plano espera um toque para virar distribuição.
    @ViewBuilder private var income: some View {
        if let s = model.planStatus, s.ready {
            incomeCard("O dinheiro do seu plano entrou", "\(reais(s.total)) para distribuir", "Distribuir", strong: true)
        } else if let a = model.incomeAhead {
            let planned = model.planStatus != nil
            incomeCard("\(reais(a.value)) previstos", "\(incomeDays(a))\(planned ? " · planejado" : "")", planned ? "Ver plano" : "Planejar", strong: false)
        }
    }
    private func incomeDays(_ a: IncomeAhead) -> String {
        guard a.inflows.count > 1 else { return "\(a.inflows[0].name), \(dayShort(a.day))" }
        return "\(a.inflows.count) entradas em \(monthName(a.month)), a partir de \(dayShort(a.day))"
    }
    private func incomeCard(_ title: String, _ detail: String, _ button: String, strong: Bool) -> some View {
        Card {
            HStack(spacing: 8) {
                Row(title: title, detail: detail) { Seal(symbol: "calendar.badge.clock", color: .potGreen) }
                if strong { Button(button) { sheet = .planIncome }.buttonStyle(.borderedProminent) }
                else { Button(button) { sheet = .planIncome }.buttonStyle(.bordered) }
            }
            .cardRow()
        }
        .padding(.top, 12)
    }

    // ---------- precisa de você ----------
    private struct Warning: Identifiable { var id: String; var title: String; var detail: String; var button: String; var symbol: String; var color: Color; var alertDetail = false; var run: () -> Void }

    private var alerts: [Warning] {
        var out: [Warning] = []
        let free = model.free, pots = !model.envelopesMode      // o que é de distribuir some no modo Envelopes
        if pots && free > 0 && model.planStatus?.ready != true {
            out.append(.init(id: "livre", title: "\(reais(free)) sem pote", detail: "Dinheiro esperando destino", button: "Distribuir",
                             symbol: "drop.fill", color: .potBlue) { model.planFilter = .all; model.planEditing = true; model.section = .month })
        } else if pots && free < 0 && model.canFix {
            out.append(.init(id: "a-mais", title: "Potes passam do dinheiro", detail: "\(reais(-free)) a mais", button: "Corrigir",
                             symbol: "drop.fill", color: .potOrange) { sheet = .fix })
        }
        for a in model.cashAccounts {
            let balance = Engine.accountBalance(model.budget, a.id)
            if balance >= 0 { continue }
            let pay = model.budget.recList.first { $0.tx.kind == .income && $0.tx.acc == a.id }
            out.append(.init(id: "cheque-\(a.id)", title: "\(a.label) no vermelho", detail: num(balance) + (pay.map { ". Entra dinheiro \(dayShort($0.next))" } ?? ""), button: "Ver",
                             symbol: "building.columns.fill", color: .potOrange) { model.section = .accounts })
        }
        for g in model.accountGaps {
            let other = model.cashAccounts.contains { $0.id != g.id }
            out.append(.init(id: "saldo-\(g.id)", title: "Vai faltar em \(model.accountName(g.id))", detail: "Faltam \(num(g.lack)) para \(g.name), \(dayShort(g.date))", button: other ? "Transferir" : "Ver",
                             symbol: "building.columns.fill", color: .potOrange, alertDetail: true) { if other { sheet = .topUp(g.id) } else { model.section = .accounts } })
        }
        for c in model.activeCards where c.rolled > 0 && c.lateSince != nil {
            let tag = c.revolving > 0 && c.unpaid == 0 ? "no rotativo" : "atrasada"
            let owe = pots && c.missing > 0 ? "Falta separar \(num(c.missing))" : "Em aberto: \(num(c.rolled))"
            out.append(.init(id: "atraso-\(c.id)", title: "Fatura \(c.card.name) \(tag)", detail: "\(owe), venceu \(dayShort(c.lateSince!))", button: "Pagar",
                             symbol: "creditcard.fill", color: CardColor.of(c.card.name).0) { sheet = .pay(c.id) })
        }
        let neg = Engine.negativePots(model.budget, model.calc, model.month)
        if pots && !neg.cash.isEmpty {
            let hole = Engine.shortfall(model.calc, model.month)
            out.append(.init(id: "neg-conta",
                             title: neg.cash.count == 1 ? "\(model.potName(neg.cash[0].id)) negativo" : "\(neg.cash.count) potes negativos",
                             detail: hole > 0 ? "Faltam \(reais(neg.cashTotal)) · vai faltar \(num(hole)) em \(monthName(Dates.add(model.month, 1)))" : "Faltam \(reais(neg.cashTotal))",
                             button: "Cobrir", symbol: "exclamationmark.triangle.fill", color: .miss, alertDetail: true) {
                if neg.cash.count == 1 { sheet = .cover(neg.cash[0].id) } else { model.planFilter = .need; model.section = .month }
            })
        }
        let loose = model.budget.tx.values.filter(\.lacksPot).count
        if loose > 0 {
            out.append(.init(id: "sem-pote", title: loose == 1 ? "1 lançamento sem \(model.potWord)" : "\(loose) lançamentos sem \(model.potWord)", detail: "Escolha de onde saiu", button: "Ver",
                             symbol: "questionmark", color: .potOrange) { model.logFilter = .noPot; model.section = .log })
        }
        if pots && !model.pots.isEmpty && model.pots.allSatisfy({ $0.target == nil }) {
            out.append(.init(id: "metas", title: "Diga quanto gasta por mês", detail: "Sem isso nada é sugerido", button: "Definir",
                             symbol: "target", color: .potBlue) { model.planFilter = .all; model.section = .month })
        }
        if model.envelopesMode {
            let envSummary = model.envelopeSummary(model.now)
            let br = model.envelopeBridge(model.now)
            if br.planOverMax > 0 {
                out.append(.init(id: "env-over-max", title: "Plano acima do máximo do mês",
                                 detail: "Passa \(reais(br.planOverMax)) da capacidade real (\(reais(br.maxSafeCap)))",
                                 button: "Ajustar", symbol: "exclamationmark.triangle.fill", color: .miss, alertDetail: true) {
                    sheet = .planEnvelopes
                })
            }
            if let lateBill = model.outlook.bills.first(where: \.isLate), let readyOn = lateBill.completeOn {
                out.append(.init(id: "env-late-bill", title: "\(lateBill.name) vence antes da entrada",
                                 detail: "Vence \(dayShort(lateBill.date)), dinheiro completa em \(dayShort(readyOn))",
                                 button: "Ver", symbol: "calendar.badge.exclamationmark", color: .potOrange, alertDetail: true) {
                    model.section = .accounts
                })
            }
            if br.provisionsShortfall > 0 {
                out.append(.init(id: "env-prov-shortfall", title: "Provisões parcialmente sem lastro",
                                 detail: "Faltam \(reais(br.provisionsShortfall)) em conta para cobrir o acumulado",
                                 button: "Contas", symbol: "banknote", color: .potOrange, alertDetail: true) {
                    model.section = .accounts
                })
            }
            let over = envSummary.overEnvelopes
            if !over.isEmpty {
                let first = over[0]
                let title = over.count == 1 ? "\(model.potName(first.id)) passou do envelope" : "\(over.count) envelopes passaram do limite"
                let detail = over.count == 1 ? "Passou \(reais(first.over)) de \(reais(first.limit))" : "Total acima: \(reais(over.reduce(0) { $0 + $1.over }))"
                out.append(.init(id: "env-over", title: title, detail: detail, button: "Ver",
                                 symbol: "envelope.badge.fill", color: .miss, alertDetail: true) {
                    if over.count == 1 {
                        model.month = model.now
                        sheet = .envelope(first.id)
                    } else {
                        model.envelopeFilter = .over
                        model.month = model.now
                        model.section = .month
                    }
                })
            }
            if envSummary.total > 0 && envSummary.left < 0 {
                out.append(.init(id: "env-total-over", title: "Passou do valor de \(monthName(model.now))",
                                 detail: "Gastei \(reais(envSummary.spentFromMonth)) de \(reais(envSummary.total))",
                                 button: "Ver", symbol: "envelope.badge.fill", color: .miss, alertDetail: true) {
                    model.month = model.now
                    model.section = .month
                })
            }
            if !br.staleAccountIds.isEmpty {
                let n = br.staleAccountIds.count
                out.append(.init(id: "env-stale-check",
                                 title: n == 1 ? "1 conta ou fatura sem conferir" : "\(n) contas ou faturas sem conferir",
                                 detail: "Conferir com o extrato mantém o plano fiel",
                                 button: "Conferir", symbol: "checkmark.circle", color: .potBlue) {
                    model.section = .accounts
                })
            }
        }
        return out
    }

    @ViewBuilder private var needs: some View {
        let pending = Engine.pendingConfirmations(model.budget, today: model.today, includePostponed: false)
        let list = alerts
        header("O que fazer agora")
        Card {
            ForEach(pending) { r in
                pendingRow(r)
            }
            ForEach(list) { a in
                HStack(spacing: 8) {
                    HStack(spacing: 12) {
                        Seal(symbol: a.symbol, color: a.color)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(a.title).fontWeight(.medium)
                            Text(a.detail).font(.subheadline).foregroundStyle(a.alertDetail ? Color.miss : Color.soft)
                        }
                        .lineLimit(size.isAccessibilitySize ? nil : 1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(.rect)
                    .accessibilityElement(children: .combine)
                    Button(a.button, action: a.run).buttonStyle(.bordered).accessibilityLabel("\(a.button): \(a.title)")
                }
                .cardRow()
            }
            if list.isEmpty && pending.isEmpty { Text("Nada pendente.").foregroundStyle(Color.soft).cardRow() }
        }
    }

    private func pendingRow(_ r: Recurring) -> some View {
        let name = r.tx.desc.isEmpty ? (r.tx.cat.map(model.potName) ?? TxRow.title(r.tx.kind)) : r.tx.desc
        let isIncome = r.tx.kind == .income
        let question = isIncome ? "Já recebeu?" : "Já pagou?"
        let pot = r.tx.cat ?? noCategory
        return VStack(alignment: .leading, spacing: 10) {
            Button { sheet = .recurring(r.id) } label: {
                Row(
                    title: name,
                    detail: "\(question) · \(dayShort(r.next))",
                    value: (isIncome ? "+" : "") + num(r.tx.v),
                    valueColor: isIncome ? .good : .primary
                ) {
                    Seal(symbol: isIncome ? "arrow.down.left" : model.symbol(pot), color: isIncome ? .potGreen : model.color(pot))
                }
            }
            .buttonStyle(.plain)
            HStack(spacing: 8) {
                Button("Sim") {
                    try? model.change(isIncome ? "Recebimento lançado" : "Pagamento lançado") {
                        try $0.confirmScheduled(r.id, today: model.today)
                    }
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel("Sim: \(name)")
                Button("Ainda não") {
                    model.change("Pergunto de novo amanhã") { $0.postponeScheduled(r.id, today: model.today) }
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Ainda não: \(name)")
                Button("Mudar data") { sheet = .reschedule(r.id) }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Mudar data: \(name)")
            }
            .font(.subheadline)
        }
        .cardRow(minHeight: 84)
    }

    // ---------- vencimentos ----------
    private struct Due: Identifiable { var id: String; var date: String; var name: String; var detail: String; var alert = false; var value: Int; var symbol: String; var color: Color; var income = false; var loanId: String? = nil; var run: () -> Void }

    /// Tudo o que vence e entra em 31 dias, em ordem, com o dinheiro que paga cada conta.
    /// Fatura vencida e gasto à espera de confirmação já aparecem em "O que fazer agora".
    private var dues: [Due] {
        var out: [Due] = []
        for x in model.outlook.bills {
            let detail = note(x), alert = x.missing > 0 || x.isLate
            switch x.source {
            case .invoice(let c):
                if x.overdue != nil { continue }
                out.append(.init(id: x.id, date: x.date, name: x.name, detail: detail, alert: alert, value: x.amount, symbol: "creditcard.fill", color: CardColor.of(model.accountName(c)).0) { path.append(.invoice(c)) })
            case .scheduled(let id):
                if let rec = model.budget.recs[id], rec.ask && x.id.hasSuffix(rec.next) && rec.next <= model.today { continue }
                let pot = model.budget.recs[id]?.tx.cat ?? noCategory
                out.append(.init(id: x.id, date: x.date, name: x.name, detail: detail, alert: alert, value: x.amount, symbol: model.symbol(pot), color: model.color(pot)) { sheet = .recurring(id) })
            case .loan(let id):
                let pot = model.budget.loans[id]?.cat ?? noCategory, hide = model.hideDebts
                out.append(.init(id: x.id, date: x.date, name: x.name, detail: hide ? dayShort(x.date) : detail, alert: alert && !hide, value: x.amount, symbol: model.symbol(pot), color: model.color(pot), loanId: id) { sheet = .loan(id) })
            }
        }
        for i in model.outlook.inflows {
            out.append(.init(id: i.id, date: i.date, name: i.name, detail: "\(dayShort(i.date)), previsto", value: i.value, symbol: "arrow.down.left", color: .potGreen, income: true) { sheet = .recurring(i.rec) })
        }
        return out.sorted { ($0.date, $0.income ? 0 : 1, $0.id) < ($1.date, $1.income ? 0 : 1, $1.id) }       // no mesmo dia, o que entra vem antes
    }
    private func note(_ x: Bill) -> String {
        let day = x.overdue.map { "venceu \(dayShort($0))" } ?? dayShort(x.date)
        if x.missing > 0 { return "\(day), faltam \(num(x.missing))" }
        if x.isLate, let d = x.completeOn { return "\(day), completa em \(dayShort(d))" }
        return x.expected > 0 ? "\(day), com o que vai entrar" : "\(day), já tem dinheiro"
    }
    /// Uma frase com o resultado do período. Com as dívidas ocultas, não mostra o valor.
    private var forecast: String {
        let o = model.outlook, day = dayShort(o.until), planned = !model.envelopesMode && model.planStatus != nil
        if model.envelopesMode && o.missing == 0 {
            return "O dinheiro das contas cobre o que vence até \(day)" + (o.bills.contains(where: \.isLate) ? ", mas não todas no dia do vencimento." : ".")
        }
        if o.missing == 0 {
            let text = (planned ? "Com o seu plano, as contas cabem até \(day)" : "As contas cabem até \(day)") + (o.bills.contains(where: \.isLate) ? ", mas não todas no dia do vencimento." : ".")
            if planned { return text }
            return text + (o.left > 0 ? " Sobram \(reais(o.left)) para mercado e os outros gastos." : " Não sobra nada para os outros gastos.")
        }
        if planned && !model.hideDebts { return "Com o seu plano, faltam \(reais(o.missing)) para as contas até \(day)." }
        let secret = model.hideDebts && o.bills.contains { if case .loan = $0.source { return true } else { return false } }
        return (secret ? "Até \(day), falta dinheiro para pagar tudo." : "Até \(day), faltam \(reais(o.missing)) para pagar tudo.") + (o.inflows.isEmpty ? " Nenhuma renda agendada até lá." : "")
    }

    @ViewBuilder private var upcoming: some View {
        let list = dues, short = 6
        if !list.isEmpty {
            header("A seguir")
            if !model.outlook.bills.isEmpty {
                Text(forecast).font(.subheadline).foregroundStyle(Color.soft).monospacedDigit().padding(.horizontal, inner).padding(.bottom, 10)
            }
            Card {
                ForEach(allDues ? list : Array(list.prefix(short))) { d in
                    let hide = d.loanId != nil && model.hideDebts
                    let canPayLoan = d.loanId.flatMap { id in
                        model.budget.loans[id].map { $0.acc == nil && Dates.month(d.date) == model.now && !Engine.loanPaidThisMonth(model.budget, $0, month: model.now) && !model.cashAccounts.isEmpty }
                    } ?? false
                    HStack(spacing: 8) {
                        Button(action: d.run) {
                            Row(title: d.name, detail: d.detail, value: hide ? hiddenText : (d.income ? "+" : "") + num(d.value), valueColor: d.income ? .good : .primary,
                                detailColor: d.alert ? .miss : .soft, valueSpoken: hide ? hiddenSpoken : nil) { Seal(symbol: d.symbol, color: d.color) }
                        }
                        .buttonStyle(.plain)
                        if canPayLoan, let lid = d.loanId {
                            Button("Paguei") { sheet = .payLoan(lid) }
                                .buttonStyle(.bordered)
                                .accessibilityLabel("Paguei \(d.name)")
                        }
                    }
                    .cardRow()
                }
                if list.count > short {
                    Button(allDues ? "Mostrar menos" : "Ver mais \(list.count - short)") { withAnimation { allDues.toggle() } }
                        .buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(Color.brand).cardRow()
                }
            }
            Text(model.envelopesMode ? "Conta o dinheiro que está nas contas e o que está agendado para entrar." : model.planStatus == nil ? "Conta o dinheiro separado para cada uma, o que está livre e o que está agendado para entrar." : "Segue o seu plano: o que você destinou aos potes não paga contas.")
                .font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner).padding(.top, 8)
        }
    }

    // ---------- a receber ----------
    /// O que outras pessoas ainda devem das contas que você pagou. Some quando tudo volta.
    @ViewBuilder private var receivables: some View {
        let list = Engine.receivables(model.budget)
        if !list.isEmpty {
            header("A receber: \(reais(list.reduce(0) { $0 + $1.left }))")
            Card {
                ForEach(list) { r in
                    HStack(spacing: 8) {
                        Button { sheet = .tx(r.id) } label: {
                            Row(title: owedTitle(r), detail: "Pago \(dayShort(r.tx.date))", value: num(r.left)) { Seal(symbol: "person.2.fill", color: .potMint) }
                        }
                        .buttonStyle(.plain)
                        Button("Recebi") { sheet = .receive(r.id) }.buttonStyle(.bordered).accessibilityLabel("Recebi de \(owedTitle(r))")
                    }
                    .cardRow()
                }
            }
        }
    }

    /// O que outras pessoas mandaram adiantado. Está na conta, mas não é seu para distribuir.
    @ViewBuilder private var kept: some View {
        let list = model.advances
        if !list.isEmpty {
            header("Dinheiro de outras pessoas")
            Card {
                ForEach(list) { a in
                    Row(title: a.who, detail: "Guardado para as contas dessa pessoa", value: num(a.value)) { Seal(symbol: "person.fill", color: .potMint) }.cardRow()
                }
            }
        }
    }

    // ---------- potes fixados ----------
    @ViewBuilder private var pins: some View {
        let list = model.pots.filter(\.pinned)
        header("Potes fixados")
        if list.isEmpty {
            Text("Para fixar um pote aqui, abra-o no Plano e toque em Fixar no Início.").font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: size.isAccessibilitySize ? 1 : 3), spacing: 10) {
                ForEach(list) { p in
                    let env = model.envelope(p.id)
                    Button { sheet = .pot(p.id) } label: {
                        VStack(spacing: 4) {
                            Jar(level: potLevel(p, env), color: model.color(p.id), symbol: model.symbol(p.id), width: 40)
                            Text(p.name).font(.footnote.weight(.medium))
                            if env.overCard > 0 && env.overCash == 0 { Text("\(num(env.overCard)) na fatura").font(.subheadline).monospacedDigit().foregroundStyle(Color.soft) }
                            else { Available(value: env.avail, alert: env.overCash > 0) }
                        }
                        .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 6).padding(.vertical, 12).frame(maxWidth: .infinity)
                        .background(Color.card, in: .rect(cornerRadius: 20)).contentShape(.rect(cornerRadius: 20))
                    }
                    .buttonStyle(.plain)
                    .contextMenu { Button("Tirar do Início", systemImage: "pin.slash") { model.pin(p.id, false) } }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, side)
        }
    }
}

/// Antes da primeira conta, o Início e o Plano pedem por ela.
struct FirstAccounts: View {
    @Environment(AppModel.self) private var model
    @Binding var sheet: Sheet?
    var body: some View {
        Band { Text("Primeiro, suas contas").font(.title.weight(.bold)).padding(.vertical, 24) }
        Button { model.openGuide() } label: { Text(model.hasDraft ? "Continuar o guia" : "Montar com o guia").frame(maxWidth: .infinity) }
            .buttonStyle(.glassProminent).controlSize(.large).padding(.horizontal, side).padding(.top, 24)
        Card {
            Button { sheet = .newAccount(.cash) } label: { Row(title: "Adicionar conta", detail: "Com o saldo de hoje") { Seal(symbol: "building.columns.fill", color: .potMint) }.cardRow() }
            Button { sheet = .newAccount(.card) } label: { Row(title: "Adicionar cartão", detail: "Com o que já está na fatura") { Seal(symbol: "creditcard.fill", color: .potIndigo) }.cardRow() }
        }
        .buttonStyle(.plain).padding(.top, 24)
        Text(model.envelopesMode ? "Cadastre suas contas e cartões para acompanhar os gastos nos envelopes." : "Cadastre todas antes de distribuir o dinheiro.").font(.footnote).foregroundStyle(Color.soft).padding(.horizontal, inner).padding(.top, 8)
    }
}

/// Quanto do pote está cheio, em relação à meta ou ao que entrou.
func potLevel(_ pot: Pot, _ env: Envelope) -> Double {
    let full = max(pot.target?.cap ?? pot.target?.v ?? 0, env.carry + env.assigned + env.inflow)
    return full > 0 ? Double(env.avail) / Double(full) : 0
}
