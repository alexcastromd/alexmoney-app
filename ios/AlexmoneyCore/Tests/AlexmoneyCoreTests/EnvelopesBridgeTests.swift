// Testes da evolução Budget Caps Brasil + Ponte Híbrida ao Caixa + Provisões Seletivas + Casos de Borda.
import Testing
import Foundation
@testable import AlexmoneyCore

@Test("regime híbrido: cartão entra no mês de vencimento da fatura e Pix no mês da compra")
func hybridInvoiceRegime() {
    // Itaú fecha dia 25 e vence dia 5 do mês seguinte.
    var b = mk([start(300_000)], [:])
    // Compra antes do fechamento (24/05) → fatura vence 05/06 → mês 2026-06.
    b.put(Tx(id: "c1", kind: .expense, acc: "it", cat: "mer", v: 40_000, date: "2026-05-24", desc: "Mercado"))
    // Compra no dia do fechamento (25/05) → fatura vence 05/07 → mês 2026-07.
    b.put(Tx(id: "c2", kind: .expense, acc: "it", cat: "laz", v: 25_000, date: "2026-05-25", desc: "Restaurante"))
    // Pix em 25/05 → mês 2026-05.
    b.put(Tx(id: "p1", kind: .expense, acc: "cc", cat: "mer", v: 15_000, date: "2026-05-25", desc: "Padaria"))

    #expect(Engine.envelopeSpent(b, "2026-05") == ["mer": 15_000])
    #expect(Engine.envelopeSpent(b, "2026-06") == ["mer": 40_000])
    #expect(Engine.envelopeSpent(b, "2026-07") == ["laz": 25_000])
}

@Test("regime híbrido: mês curto (dia 31) e fim de semana não mudam o mês lógico da fatura")
func hybridShortMonthAndHoliday() {
    var b = Budget()
    b.accounts["cc"] = Account(id: "cc", name: "Conta", type: .cash)
    // Fecha dia 31, vence dia 5 do mês seguinte.
    b.accounts["c31"] = Account(id: "c31", name: "Cartão 31", type: .card, close: 31, due: 5)
    b.cats["mer"] = Pot(id: "mer", name: "Mercado")
    // Em fevereiro/2026 (28 dias), fechamento cai em 28/02; compra em 27/02 vai para fatura de 2026-03.
    b.put(Tx(id: "f1", kind: .expense, acc: "c31", cat: "mer", v: 10_000, date: "2026-02-27"))
    // Compra em 28/02 (dia do fechamento ajustado) vai para fatura de 2026-04.
    b.put(Tx(id: "f2", kind: .expense, acc: "c31", cat: "mer", v: 20_000, date: "2026-02-28"))
    #expect(Engine.envelopeSpent(b, "2026-03") == ["mer": 10_000])
    #expect(Engine.envelopeSpent(b, "2026-04") == ["mer": 20_000])
    // Vencimento em sábado/domingo desloca a data efetiva mas mantém o mês lógico "2026-04".
    #expect(Dates.month(Engine.dueDate(b.accounts["c31"]!, "2026-04")) == "2026-04")
}

@Test("provisões seletivas: acumula só a partir do mês de início, só sobras positivas, sem herança de Potes")
func selectiveRolloverRules() {
    var b = mk([start(500_000)], ["2026-01": ["mer": 90_000]]) // saldo no Modo Potes NÃO pode vazar!
    b.cats["ipva"] = Pot(id: "ipva", name: "IPVA", group: "Anuais", ord: 3)
    b.setEnvelopes("2026-01", total: 100_000, values: ["mer": 60_000, "ipva": 20_000])
    // Ativa rollover em IPVA a partir de 2026-03 (sobras de jan e fev NÃO retroagem!).
    b.setEnvelopeRollover("ipva", enabled: true, since: "2026-03")

    let mar = Engine.envelopes(b, "2026-03", today: "2026-03-10")
    #expect(mar.carry["ipva"] == nil)
    #expect(mar.rolloverActive.contains("ipva"))
    #expect(!mar.rolloverActive.contains("mer"))

    // Em março não gastou nada em IPVA → abril recebe carry 20_000.
    let apr = Engine.envelopes(b, "2026-04", today: "2026-04-10")
    #expect(apr.carry["ipva"] == 20_000)
    #expect(apr.availableLimit("ipva") == 40_000)
    #expect(apr.carry["mer"] == nil) // "Zera todo mês"

    // Em abril gastou 35_000 em IPVA (usou 20k do carry + 15k do mês; sobram 5k para maio).
    b.put(Tx(id: "ip1", kind: .expense, acc: "cc", cat: "ipva", v: 35_000, date: "2026-04-15"))
    let aprAfter = Engine.envelopes(b, "2026-04", today: "2026-04-20")
    #expect(aprAfter.carryUsedTotal == 20_000)
    #expect(aprAfter.spentFromMonth == 15_000)
    #expect(aprAfter.left == 85_000) // o carry de 20k não comeu o teto recorrente de 100k!

    let may = Engine.envelopes(b, "2026-05", today: "2026-05-05")
    #expect(may.carry["ipva"] == 5_000)

    // Estouro em maio (gastou 40k com 25k disponíveis) zera o carry em junho (nunca fica negativo).
    b.put(Tx(id: "ip2", kind: .expense, acc: "cc", cat: "ipva", v: 40_000, date: "2026-05-10"))
    let jun = Engine.envelopes(b, "2026-06", today: "2026-06-05")
    #expect(jun.carry["ipva"] == nil)
}

@Test("provisões seletivas: desativar não ressuscita na sincronização e cópia v4 lê v1/v2/v3")
func rolloverSyncAndBackupV4() throws {
    var base = mk([start(200_000)], [:])
    base.setEnvelopes("2026-03", total: 100_000, values: ["mer": 50_000])
    base.setEnvelopeRollover("mer", enabled: true, since: "2026-03")

    // Aparelho local desativa rollover às 10:05; remoto edita o nome do pote às 10:10.
    var local = base
    local.setEnvelopeRollover("mer", enabled: false, since: "2026-03")
    var remote = base
    remote.cats["mer"]?.name = "Supermercado"

    let plan = try SyncMerge.plan(
        base: SyncState(budget: base),
        local: SyncState(budget: local, times: ["envelopeRollover|mer": "2026-03-28T10:05:00Z"]),
        remote: SyncState(budget: remote, times: ["pot|mer": "2026-03-28T10:10:00Z"]),
        version: "1"
    )
    #expect(plan.conflicts == 0)
    #expect(plan.merged.budget.cats["mer"]?.name == "Supermercado")
    #expect(plan.merged.budget.envelopeRollovers["mer"]?.enabled == false)

    // Cópia usa v4 quando há rollover / offBudget / incomeFloor e faz ida e volta intacta.
    var b4 = plan.merged.budget
    b4.accounts["res"] = Account(id: "res", name: "Reserva CDB", type: .cash, offBudget: true)
    b4.settings.incomeFloor = 400_000
    let data = try Backup.encode(b4, today: "2026-03-28")
    let decoded = try Backup(data)
    #expect(decoded.meta?.version == 4)
    #expect(decoded.budget().envelopeRollovers == b4.envelopeRollovers)
    #expect(decoded.budget().accounts["res"]?.offBudget == true)
    #expect(decoded.budget().settings.incomeFloor == 400_000)
}

@Test("ponte híbrida: compensação de Pix planejado (sem alvo móvel) e alerta em estouro")
func bridgePixMovingTargetInvariance() {
    var b = mk([start(300_000)], [:])
    b.put(income(400_000, "2026-02-05")) // renda comum = 400_000
    b.setEnvelopes("2026-03", total: 250_000, values: ["mer": 100_000, "laz": 50_000])

    let calc0 = Engine.compute(b, until: "2026-06")
    let br0 = Engine.envelopeBridge(b, calc0, "2026-03", today: "2026-03-05")
    // cashOnBudget = 700_000, incomeBase = 400_000 → maxSafeCap limitado pela renda (400_000); excedente = 300_000 (floatSurplus)
    #expect(br0.maxSafeCap == 400_000)
    #expect(br0.floatSurplus == 300_000)

    // Cenário apertado (caixa < renda): cash = 200_000, renda = 400_000, sem rendas restantes.
    var tight = mk([start(200_000)], [:])
    tight.settings.incomeFloor = 400_000
    tight.setEnvelopes("2026-03", total: 180_000, values: ["mer": 100_000, "laz": 80_000])
    let brBefore = Engine.envelopeBridge(tight, Engine.compute(tight, until: "2026-06"), "2026-03", today: "2026-03-10")
    #expect(brBefore.maxSafeCap == 200_000)

    // Gastou R$ 600 no Pix DENTRO do envelope de Mercado (limite 1000): teto seguro NÃO muda!
    tight.put(Tx(id: "pix1", kind: .expense, acc: "cc", cat: "mer", v: 60_000, date: "2026-03-11"))
    let brAfterPlanned = Engine.envelopeBridge(tight, Engine.compute(tight, until: "2026-06"), "2026-03", today: "2026-03-11")
    #expect(brAfterPlanned.cashOnBudget == 140_000)
    #expect(brAfterPlanned.maxSafeCap == 200_000)

    // Gastou mais R$ 700 no Pix em Mercado (estourou R$ 300 acima do limite): teto seguro ENCOLHE R$ 300 na hora!
    tight.put(Tx(id: "pix2", kind: .expense, acc: "cc", cat: "mer", v: 70_000, date: "2026-03-12"))
    let brAfterOver = Engine.envelopeBridge(tight, Engine.compute(tight, until: "2026-06"), "2026-03", today: "2026-03-12")
    #expect(brAfterOver.maxSafeCap == 170_000)
    #expect(brAfterOver.planOverMax == 10_000) // plano 180k passa 10k do novo máximo 170k
}

@Test("ponte híbrida: conta fora do orçamento e provisões descontadas do caixa das faturas")
func bridgeOffBudgetAndProvisionsSegregation() {
    var b = mk([start(100_000)], [:])
    b.accounts["res"] = Account(id: "res", name: "Reserva", type: .cash, offBudget: true)
    b.put(start(500_000, "res", "2026-01-01"))
    b.cats["ipva"] = Pot(id: "ipva", name: "IPVA")
    b.setEnvelopes("2026-02", total: 80_000, values: ["ipva": 60_000])
    b.setEnvelopeRollover("ipva", enabled: true, since: "2026-02")
    // Fatura de março no cartão: 70_000.
    b.put(buy("nu", "mer", 70_000, "2026-03-02"))

    let calc = Engine.compute(b, until: "2026-06")
    let br = Engine.envelopeBridge(b, calc, "2026-03", today: "2026-03-05")
    // A reserva de 500k fica fora! Caixa operacional = 100k - 60k (provisão IPVA) = 40k.
    #expect(br.cashOnBudget == 100_000)
    #expect(br.provisionsCarryRemaining == 60_000)
    #expect(br.provisionsShortfall == 0)
    #expect(br.cashAfterInvoicesToday == -30_000) // 40k - 70k fatura
    #expect(br.thermometer.covered == 40_000)
    #expect(br.thermometer.missing == 30_000)

    // Se o dinheiro em conta cair abaixo dos 60k da provisão, avisa shortfall.
    b.put(Tx(id: "saque", kind: .expense, acc: "cc", cat: "laz", v: 70_000, date: "2026-03-06"))
    let brShort = Engine.envelopeBridge(b, Engine.compute(b, until: "2026-06"), "2026-03", today: "2026-03-06")
    #expect(brShort.provisionsShortfall == 30_000) // 60k provisão - 30k em conta
}

@Test("casos de borda: antecipação de parcelas com desconto e parcelamento de fatura com entrada")
func anticipateAndRefinanceWithDownPayment() throws {
    // 1. Antecipação de parcelas com desconto (10x de 100 = 1000; antecipa parcelas 3..10 com desconto de 50)
    var b = mk([start(200_000)], [:])
    let id = b.put(Tx(kind: .expense, acc: "nu", cat: "mer", v: 100_000, date: "2026-01-02", desc: "Notebook", n: 10))
    try b.anticipateInstallments(txId: id, fromParcel: 3, discount: 5_000, targetInvoice: "2026-03", today: "2026-03-01")
    // Jan e Fev ficam com 10_000 cada; Março recebe 80_000 - 5_000 = 75_000; Abril em diante = 0!
    #expect(Engine.envelopeSpent(b, "2026-01")["mer"] == 10_000)
    #expect(Engine.envelopeSpent(b, "2026-02")["mer"] == 10_000)
    #expect(Engine.envelopeSpent(b, "2026-03")["mer"] == 75_000)
    #expect(Engine.envelopeSpent(b, "2026-04")["mer"] == nil)
    // Nenhuma renda artificial foi criada.
    #expect(b.tx.values.filter { $0.kind == .income }.isEmpty)

    // 2. Parcelamento de fatura com entrada à vista e abatimento de fatura vencida primeiro
    var b2 = mk([start(100_000), buy("nu", "mer", 120_000, "2026-01-02")], [:])
    let calc2 = Engine.compute(b2, until: "2026-12")
    let st = try #require(Engine.cardStatus(b2, calc2, "nu", today: "2026-02-15"))
    #expect(st.rolled == 120_000)
    try b2.refinance(card: "nu", value: 120_000, parcels: 5, parcel: 22_000, status: st, today: "2026-02-15", downPayment: 20_000, downPaymentAcc: "cc")
    let calcAfter = Engine.compute(b2, until: "2026-12")
    let stAfter = try #require(Engine.cardStatus(b2, calcAfter, "nu", today: "2026-02-15"))
    #expect(stAfter.rolled == 0)
    #expect(stAfter.list.first { $0.inv == "2026-01" }?.open == 0)
    #expect(stAfter.list.first { $0.inv == "2026-03" }?.open == 0)
    #expect(Engine.accountBalance(b2, "cc") == 80_000) // entrada de 20k saiu da conta
    // Em abril (próxima fatura após st.next = 2026-03), a parcela de 22k entra no Já comprometido fora dos envelopes.
    let floorApr = Engine.envelopeFloor(b2, calcAfter, "2026-04", today: "2026-04-01")
    #expect(floorApr.refinancingParcels == 22_000)
    #expect(Engine.envelopeSpent(b2, "2026-04")["par"] == nil)
}

@Test("preview duplo O(1) e diagnóstico inicial de 4 números")
func txImpactPreviewAndDiagnostic() {
    var b = mk([start(150_000), buy("nu", "mer", 50_000, "2026-03-02")], [:])
    b.setEnvelopes("2026-03", total: 120_000, values: ["mer": 80_000])
    let calc = Engine.compute(b, until: "2026-06")

    // Pix de R$ 400 em Mercado: envelope 300 -> -100 (estoura); contas 1500 -> 1100; sobra após faturas 1000 -> 600.
    let draftPix = Tx(kind: .expense, acc: "cc", cat: "mer", v: 40_000, date: "2026-03-05")
    let snap = Engine.txImpactSnapshot(b, calc, for: draftPix, original: nil, today: "2026-03-05")
    let prev = Engine.previewTxImpact(snapshot: snap, draft: draftPix, accounts: b.accounts)
    #expect(prev.envelopeRemaining == -10_000)
    #expect(prev.envelopeOver == true)
    #expect(prev.cashTodayAfter == 110_000)
    #expect(prev.sobraAposFaturasAfter == 60_000)
    #expect(prev.sobraNegative == false)
    #expect(prev.futureMonthsCount == 0)

    // Compra parcelada 4x de 100 no cartão: mostra +100/mês nos próximos 3 meses.
    let draftCard = Tx(kind: .expense, acc: "nu", cat: "mer", v: 40_000, date: "2026-03-02", n: 4)
    let snapCard = Engine.txImpactSnapshot(b, calc, for: draftCard, original: nil, today: "2026-03-02")
    let prevCard = Engine.previewTxImpact(snapshot: snapCard, draft: draftCard, accounts: b.accounts)
    #expect(prevCard.cashTodayAfter == nil)
    #expect(prevCard.futureMonthsCount == 3)
    #expect(prevCard.futureMonthlyCommitted == 10_000)

    // Diagnóstico de 4 números:
    let d1 = Engine.diagnoseMode(ModeDiagnosticInput(cashToday: 200_000, monthlyIncome: 500_000, fixedCashBills: 150_000, invoicesAndParcels: 200_000))
    #expect(d1.suggested == .potsOrEnvelopes) // sobra 350k > 50k (10%)

    let d2 = Engine.diagnoseMode(ModeDiagnosticInput(cashToday: 20_000, monthlyIncome: 500_000, fixedCashBills: 150_000, invoicesAndParcels: 340_000))
    #expect(d2.suggested == .envelopesConnected) // sobra 30k <= 50k (10%)

    let d3 = Engine.diagnoseMode(ModeDiagnosticInput(cashToday: 10_000, monthlyIncome: 500_000, fixedCashBills: 200_000, invoicesAndParcels: 380_000))
    #expect(d3.suggested == .envelopesContainment) // sobra -70k < 0
}

@Test("separação de modos: alterar envelopes e provisões não altera nenhum número do Modo Potes")
func modeSeparationInvariant() {
    let base = mk([start(250_000), buy("nu", "mer", 40_000, "2026-03-02"), buy("cc", "laz", 15_000, "2026-03-10")], ["2026-03": ["mer": 60_000, "laz": 30_000]])
    let calcBefore = Engine.compute(base, until: "2026-06")
    let freeBefore = Engine.free(calcBefore, "2026-03")
    let outBefore = Engine.outlook(base, calcBefore, today: "2026-03-12", pooled: false)

    var modified = base
    modified.setEnvelopes("2026-03", total: 150_000, values: ["mer": 70_000, "laz": 20_000])
    modified.setEnvelopeRollover("mer", enabled: true, since: "2026-03")
    modified.settings.incomeFloor = 300_000

    let calcAfter = Engine.compute(modified, until: "2026-06")
    let freeAfter = Engine.free(calcAfter, "2026-03")
    let outAfter = Engine.outlook(modified, calcAfter, today: "2026-03-12", pooled: false)

    #expect(freeBefore == freeAfter)
    #expect(calcBefore.months["2026-03"]?.cash == calcAfter.months["2026-03"]?.cash)
    #expect(calcBefore.envelope("2026-03", "mer").avail == calcAfter.envelope("2026-03", "mer").avail)
    #expect(calcBefore.envelope("2026-03", cardKey("nu")).avail == calcAfter.envelope("2026-03", cardKey("nu")).avail)
    #expect(outBefore == outAfter)
}
