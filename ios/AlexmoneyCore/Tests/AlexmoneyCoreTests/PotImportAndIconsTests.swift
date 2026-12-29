// Testes da Parte 4: potes e grupos no importador (regras 8–10) e novos ícones + sugestão pelo nome (regras 11–12).
import Foundation
import Testing
@testable import AlexmoneyCore

@Test("regras 8 e 10: grupos, ícone e ordem são opcionais; pote existente preserva gastos, distribuição, saldo, meta e palavras")
func potUpdatePreservesBudgetFieldsAndOrders() throws {
    var b = Budget()
    b.groups = ["Dia a dia", "Casa", "Vazio"]
    b.accounts = ["cc": Account(id: "cc", name: "Conta", type: .cash)]
    b.cats["agu"] = Pot(id: "agu", name: "Água", group: "Dia a dia", words: "sabesp,hidro", ord: 1, target: Goal(t: .month, v: 12_000, since: "2026-01"), icon: "bolt", note: "minha nota", pinned: true, essential: true)
    b.cats["luz"] = Pot(id: "luz", name: "Luz", group: "Casa", words: "enel", ord: 0, icon: "bolt")
    b.cats["mer"] = Pot(id: "mer", name: "Mercado", group: "Dia a dia", words: "feira", ord: 2)
    b.put(Tx(id: "s1", kind: .start, acc: "cc", v: 100_000, date: "2026-01-01"))
    b.put(Tx(id: "g1", kind: .expense, acc: "cc", cat: "agu", v: 5_000, date: "2026-01-10", desc: "Conta de água"))
    b.assign("2026-01", "agu", 20_000)
    let beforeCalc = Engine.compute(b, until: "2026-01")
    let beforeAvail = beforeCalc.envelope("2026-01", "agu").avail

    let json = #"""
    {
      "grupos": ["Casa"],
      "potes": [
        { "nome": "Água", "grupo": "Casa", "icone": "drop", "ordem": 1, "palavras": "outra", "guardado": 999, "meta": { "tipo": "mensal", "valor": 500 } },
        { "nome": "Gás", "grupo": "Casa", "icone": "flame", "ordem": 2 }
      ]
    }
    """#
    let file = Importer.read(json)
    #expect(file.error == nil)
    #expect(file.rows.isEmpty) // "grupos" nunca pode ser lido como lançamentos
    #expect(file.groupOrder == ["Casa"])
    #expect(file.items.count == 2)
    #expect(file.bad == 0)

    let plan = ImportBatch.plan(on: b, state: ImportBatchState(files: [file]), today: "2026-01-20")
    #expect(plan.canImport)
    #expect(plan.warnings.isEmpty)

    var after = b
    ImportBatch.commit(plan, into: &after)

    // Pote existente foi movido para Casa, ganhou ícone drop e ordem 1 — sem mudar gastos, distribuição, saldo, meta, palavras, nota, fixado ou essencial.
    let agu = try #require(after.cats["agu"])
    #expect(agu.group == "Casa")
    #expect(agu.icon == "drop")
    #expect(agu.words == "sabesp,hidro")
    #expect(agu.target == Goal(t: .month, v: 12_000, since: "2026-01"))
    #expect(agu.note == "minha nota")
    #expect(agu.pinned && agu.essential)
    #expect(after.assigned["2026-01"]?["agu"] == 20_000)
    #expect(after.tx.count == 2)
    #expect(after.cats.values.filter { $0.name == "Água" }.count == 1)
    #expect(Engine.compute(after, until: "2026-01").envelope("2026-01", "agu").avail == beforeAvail)

    // Ordem dos grupos: Casa veio primeiro, Dia a dia ficou no fim, e "Vazio" sumiu.
    #expect(after.groups == ["Casa", "Dia a dia"])
    #expect(!after.groupList.contains("Vazio"))

    // Ordem dentro de Casa: Água (ordem 1), Gás (ordem 2), Luz (sem ordem vai depois).
    let casaNames = after.catList.filter { $0.group == "Casa" }.map(\.name)
    #expect(casaNames == ["Água", "Gás", "Luz"])

    // Desfazer de uma vez restaura exatamente o snapshot original.
    after = plan.base
    #expect(after == b)

    // Cópia guarda tudo após importar.
    var reapplied = b
    ImportBatch.commit(plan, into: &reapplied)
    #expect(try Backup.load(Backup.encode(reapplied, today: "2026-01-20")) == reapplied)
}

@Test("regra 8: ordem parcial, 0-based e empates funcionam de forma estável")
func potOrdersPartialAndTies() {
    var b = Budget()
    b.groups = ["Casa"]
    b.cats["a"] = Pot(id: "a", name: "A", group: "Casa", ord: 0)
    b.cats["b"] = Pot(id: "b", name: "B", group: "Casa", ord: 1)
    b.cats["c"] = Pot(id: "c", name: "C", group: "Casa", ord: 2)
    b.cats["d"] = Pot(id: "d", name: "D", group: "Casa", ord: 3)

    // Ordem 0-based com empate: C=0, D=0, A=2; B sem ordem entra nos espaços livres.
    b.applyPotOrders([("c", 0), ("d", 0), ("a", 2)])
    #expect(b.catList.map(\.name) == ["C", "D", "A", "B"])
}

@Test("regra 9: pote de empréstimo muda grupo, ícone e ordem sem perder ligação; em app vazio com mesmo nome cria um pote só")
func loanPotMergeAndUpdate() throws {
    // 1. App vazio com pote e empréstimo de mesmo nome.
    let json = #"""
    {
      "grupos": ["Educação"],
      "potes": [
        { "nome": "Faculdade", "grupo": "Educação", "icone": "school", "ordem": 1 }
      ],
      "emprestimos": [
        { "nome": "Faculdade", "parcela": 450, "faltam": 24, "juros": 0.5, "dia": 15 }
      ]
    }
    """#
    let file = Importer.read(json)
    #expect(file.error == nil && file.bad == 0)
    let plan = ImportBatch.plan(on: Budget(), state: ImportBatchState(files: [file]), today: "2026-03-01")
    var b = Budget()
    ImportBatch.commit(plan, into: &b)

    #expect(b.cats.count == 1)
    #expect(b.loans.count == 1)
    let loan = try #require(b.loanList.first)
    let pot = try #require(b.cats[loan.cat])
    #expect(pot.name == "Faculdade")
    #expect(pot.group == "Educação")
    #expect(pot.icon == "school")
    #expect(pot.target == Goal(t: .month, v: 45_000, since: "2026-03"))

    // 2. Atualizar o pote do empréstimo existente preserva loan.cat e não cria outro pote.
    let updateJson = #"""
    {
      "grupos": ["Dívidas", "Educação"],
      "potes": [
        { "nome": "Faculdade", "grupo": "Dívidas", "icone": "bank", "ordem": 1 }
      ]
    }
    """#
    let updateFile = Importer.read(updateJson)
    let updatePlan = ImportBatch.plan(on: b, state: ImportBatchState(files: [updateFile]), today: "2026-03-02")
    var b2 = b
    ImportBatch.commit(updatePlan, into: &b2)

    #expect(b2.cats.count == 1)
    #expect(b2.loans[loan.id]?.cat == loan.cat)
    #expect(b2.cats[loan.cat]?.group == "Dívidas")
    #expect(b2.cats[loan.cat]?.icon == "bank")
    #expect(!b2.groups.contains("Educação")) // ficou vazio e sumiu
}

@Test("regra 10: grupos sozinho não vira lançamento e ícone desconhecido avisa mantendo o atual")
func groupsAloneAndUnknownIconWarning() throws {
    let alone = Importer.read(#"{ "grupos": ["Casa", "Dia a dia"] }"#)
    #expect(alone.error == nil)
    #expect(alone.rows.isEmpty)
    #expect(alone.groupOrder == ["Casa", "Dia a dia"])
    #expect(alone.bad == 0)

    var b = Budget()
    b.groups = ["Dia a dia", "Casa"]
    b.cats["cel"] = Pot(id: "cel", name: "Celular", group: "Casa", ord: 0, icon: "phone")
    b.cats["dia"] = Pot(id: "dia", name: "Mercado", group: "Dia a dia", ord: 1)

    let alonePlan = ImportBatch.plan(on: b, state: ImportBatchState(files: [alone]), today: "2026-03-01")
    #expect(alonePlan.canImport)
    #expect(alonePlan.staged.groups == ["Casa", "Dia a dia"])

    // Ícone desconhecido: avisa, não recusa o pote, e mantém "phone" no existente.
    let badIcon = Importer.read(#"""
    {
      "potes": [
        { "nome": "Celular", "grupo": "Casa", "icone": "foguete_invalido" },
        { "nome": "Água", "grupo": "Casa", "icone": "desconhecido" }
      ]
    }
    """#)
    #expect(badIcon.bad == 0 && badIcon.items.count == 2)
    let plan = ImportBatch.plan(on: b, state: ImportBatchState(files: [badIcon]), today: "2026-03-01")
    #expect(plan.warnings.count == 2)
    #expect(plan.items[0].warning?.contains("mantive o atual") == true)
    #expect(plan.items[1].warning?.contains("sugerido pelo nome") == true)
    #expect(plan.staged.cats["cel"]?.icon == "phone")
    let agua = try #require(plan.staged.pot(named: "Água"))
    #expect(agua.icon == nil)
    #expect(PotIcons.key(id: agua.id, pot: agua) == "drop")
}

@Test("regras 11 e 12: os 8 novos ícones existem com símbolo/cor certos e sugestão pelo nome só cai em tag quando nada combina")
func newIconsAndNameSuggestion() {
    let expected: [(key: String, symbol: String, color: PotColor)] = [
        ("drop", "drop.fill", .cyan),
        ("flame", "flame.fill", .orange),
        ("phone", "iphone", .blue),
        ("bag", "bag.fill", .red),
        ("cup", "cup.and.saucer.fill", .brown),
        ("pill", "pills.fill", .red),
        ("scissors", "scissors", .pink),
        ("people", "person.2.fill", .mint),
    ]
    for e in expected {
        let spec = PotIcons.find(e.key)
        #expect(PotIcons.isValid(e.key))
        #expect(spec.key == e.key)
        #expect(spec.symbol == e.symbol)
        #expect(spec.color == e.color)
    }
    #expect(PotIcons.all.count == 30)
    #expect(PotIcons.all.last?.key == "tag")

    // Sugestão pelo nome (sem falsos positivos em palavras curtas como "gas").
    #expect(PotIcons.suggest(for: "Água") == "drop")
    #expect(PotIcons.suggest(for: "Gás de cozinha") == "flame")
    #expect(PotIcons.suggest(for: "Gasolina") == "car")
    #expect(PotIcons.suggest(for: "Gastos diversos") == "tag")
    #expect(PotIcons.suggest(for: "Celular") == "phone")
    #expect(PotIcons.suggest(for: "Internet fibra") == "phone")
    #expect(PotIcons.suggest(for: "Compras online") == "bag")
    #expect(PotIcons.suggest(for: "Café da manhã") == "cup")
    #expect(PotIcons.suggest(for: "Farmácia") == "pill")
    #expect(PotIcons.suggest(for: "Corte de cabelo") == "scissors")
    #expect(PotIcons.suggest(for: "Família") == "people")
    #expect(PotIcons.suggest(for: "XYZ aleatório") == "tag")
}
