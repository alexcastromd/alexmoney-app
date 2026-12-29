// Teste de regressão: abre uma cópia fictícia no formato da versão anterior e confirma que todos os totais batem,
// mudando apenas o valor do topo da tela Contas ("Saldo depois das faturas"), conforme a regra 1.
import Foundation
import Testing
@testable import AlexmoneyCore

@Test("regressão: cópia da versão anterior mantém todos os totais; só o topo de Contas muda pela regra 1")
func regressionPreviousBackupTotals() throws {
    let legacyJSON = #"""
    {
      "app": "alexmoney",
      "date": "2026-12-20",
      "docs": {
        "base": {
          "v": 1,
          "settings": { "taxPct": 0 },
          "groups": ["Casa", "Dia a dia", "Dívidas"],
          "accounts": {
            "a1": { "name": "Banco Sol conta", "type": "cash", "ord": 0 },
            "a2": { "name": "Carteira", "type": "cash", "ord": 1 },
            "c1": { "name": "Cartão Lua", "type": "card", "close": 3, "due": 10, "ord": 2 },
            "c2": { "name": "Cartão Mar", "type": "card", "close": 25, "due": 5, "ord": 3 }
          },
          "cats": {
            "alu": { "name": "Aluguel", "group": "Casa", "ord": 0 },
            "mer": { "name": "Mercado", "group": "Dia a dia", "ord": 1 },
            "laz": { "name": "Lazer", "group": "Dia a dia", "ord": 2 },
            "par": { "name": "Parcelamento de fatura", "group": "Dívidas", "ord": 3 },
            "emp": { "name": "Empréstimo Estudo", "group": "Dívidas", "ord": 4 }
          },
          "loans": {
            "l1": { "name": "Empréstimo Estudo", "cat": "emp", "parcel": 40000, "left": 10, "rate": 0, "day": 15, "since": "2026-11-01" }
          },
          "recs": {
            "r1": { "kind": "expense", "acc": "a1", "cat": "alu", "v": 120000, "desc": "Aluguel", "freq": "month", "day": 25, "next": "2026-12-25" }
          }
        },
        "m-2026-11": {
          "assigned": { "alu": 120000, "emp": 40000, "mer": 50000 },
          "tx": {
            "s1": { "kind": "start", "acc": "a1", "v": 500000, "date": "2026-11-01", "desc": "Saldo inicial" },
            "s2": { "kind": "start", "acc": "a2", "v": 30000, "date": "2026-11-01", "desc": "Saldo inicial" },
            "t1": { "kind": "expense", "acc": "c1", "cat": "mer", "v": 50000, "date": "2026-11-15", "desc": "Supermercado" },
            "t2": { "kind": "expense", "acc": "a1", "cat": "emp", "v": 40000, "date": "2026-11-15", "desc": "Parcela estudo" },
            "t3": { "kind": "expense", "acc": "c1", "cat": "par", "v": 60000, "date": "2026-11-10", "desc": "Parcelamento de fatura", "n": 3, "inv": "2026-12" }
          }
        },
        "m-2026-12": {
          "assigned": { "mer": 10000, "laz": 5000 },
          "tx": {
            "p1": { "kind": "transfer", "acc": "a1", "to": "c1", "v": 20000, "date": "2026-12-08", "desc": "Pagamento parcial" },
            "t4": { "kind": "expense", "acc": "a1", "cat": "mer", "v": 25000, "date": "2026-12-12", "desc": "Feira" },
            "t5": { "kind": "expense", "acc": "c2", "cat": "laz", "v": 18000, "date": "2026-12-14", "desc": "Show" },
            "t6": { "kind": "refund", "acc": "c2", "cat": "laz", "v": 3000, "date": "2026-12-16", "desc": "Estorno taxa" }
          }
        }
      }
    }
    """#

    let today = "2026-12-20"
    let month = "2026-12"
    let backup = try Backup(Data(legacyJSON.utf8))
    let b = backup.budget()

    // Agendado da versão antiga abre como "Lançar sozinho" (ask == false).
    #expect(b.recs["r1"]?.ask == false)
    #expect(b.recs["r1"]?.postponed == nil)

    // Saldos das contas bancárias.
    let a1 = Engine.accountBalance(b, "a1") // 500.000 - 40.000 - 20.000 - 25.000 = 415.000
    let a2 = Engine.accountBalance(b, "a2") // 30.000
    #expect(a1 == 415_000)
    #expect(a2 == 30_000)
    let cashTotal = a1 + a2
    #expect(cashTotal == 445_000)

    let calc = Engine.compute(b, until: "2027-02")
    let dec = try #require(calc.months[month])

    // Empréstimo: 10 parcelas de 40.000 com 1 paga em novembro -> 9 restantes, saldo 360.000.
    let loan = try #require(b.loans["l1"])
    let loanSt = Engine.loanStatus(b, loan)
    #expect(loanSt.left == 9)
    #expect(loanSt.balance == 360_000)

    // Cartão Lua: fatura 2026-12 (venceu 10/12) teve 50.000 (mer) + 20.000 (par 1/3) = 70.000; pago 20.000 -> 50.000 vencido em aberto (`rolled`).
    // A fatura aberta atual (`next` = 2027-01) já tem a parcela 2/3 de 20.000 -> toPay = 50.000 + 20.000 = 70.000.
    // Faturas futuras (depois de 2027-01, só 2027-02): 20.000.
    let c1 = try #require(Engine.cardStatus(b, calc, "c1", today: today))
    #expect(c1.rolled == 50_000)
    #expect(c1.toPay == 70_000)
    #expect(c1.isOverdue)
    #expect(c1.displayDue == "2026-12-10")
    #expect(c1.upcoming == 20_000)
    #expect(c1.owed == 70_000)

    // Cartão Mar: 18.000 - 3.000 = 15.000 na fatura aberta.
    let c2 = try #require(Engine.cardStatus(b, calc, "c2", today: today))
    #expect(c2.rolled == 0)
    #expect(c2.toPay == 15_000)
    #expect(!c2.isOverdue)
    #expect(c2.upcoming == 0)
    #expect(c2.owed == 15_000)

    // Faturas parceladas: 3 parcelas (2026-12, 2027-01, 2027-02); depois da atual (2027-01) resta só 2027-02 (20.000).
    let refs = Engine.refinancings(b, calc, today: today)
    #expect(refs.count == 1)
    #expect(refs[0].started == "2026-12")
    #expect(refs[0].ends == "2027-02")
    #expect(refs[0].total == 3)
    #expect(refs[0].left == 1)
    #expect(refs[0].balance == 20_000)

    // Potes e estouros em dezembro:
    // - mer: atribuído 10.000, gasto na conta 25.000 -> avail -15.000, overCash 15.000, overCard 0
    // - laz: atribuído 5.000, gasto líquido no cartão 15.000 -> avail -10.000, overCash 0, overCard 10.000
    // - alu: veio 120.000
    // - par: veio 0, parcela 1/3 de 20.000 no cartão -> avail -20.000, overCash 0, overCard 20.000
    let mer = calc.envelope(month, "mer")
    let laz = calc.envelope(month, "laz")
    let par = calc.envelope(month, "par")
    #expect(mer.avail == -15_000 && mer.overCash == 15_000 && mer.overCard == 0)
    #expect(laz.avail == -10_000 && laz.overCash == 0 && laz.overCard == 10_000)
    #expect(par.avail == -20_000 && par.overCash == 0 && par.overCard == 20_000)
    #expect(dec.overCard == 30_000)

    // Livre para distribuir em dezembro: 530.000 (inicial) - 210.000 (atrib. nov) - 15.000 (atrib. dez) = 305.000.
    #expect(Engine.free(calc, month) == 305_000)

    // A conta fecha exatamente: dinheiro nas contas = livre + soma dos potes + estouro no cartão.
    let potsTotal = dec.cats.values.reduce(0) { $0 + $1.avail }
    #expect(dec.rta + potsTotal + dec.overCard == dec.cash)
    #expect(dec.cash == cashTotal)

    // Topo da tela Contas: única mudança prevista em relação à versão anterior (Regra 1).
    let w = Engine.wealth(b, calc, today: today)
    let oldWealthNet = w.cash - w.bills - w.loans // fórmula anterior: 445.000 - 85.000 - 360.000 = 0
    #expect(w.cash == 445_000)
    #expect(w.bills == 85_000)
    #expect(w.loans == 360_000)
    #expect(w.net == 360_000)
    #expect(w.net == w.cash - w.bills)
    #expect(w.net == oldWealthNet + w.loans)

    // Regravar em cópia v2 e reabrir mantém integridade e exatamente os mesmos totais.
    let v2Data = try Backup.encode(b, today: today)
    let reloaded = try Backup(v2Data)
    #expect(reloaded.hasVerifiedIntegrity)
    #expect(reloaded.budget() == b)
}
