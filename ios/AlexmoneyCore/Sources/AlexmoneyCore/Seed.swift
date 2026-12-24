// Potes iniciais e dados fictícios da demonstração.
import Foundation

public enum Seed {
    private static let starterCats: [(group: String, cats: [(id: String, name: String, words: String)])] = [
        ("Casa", [("alu", "Aluguel e condomínio", "aluguel,condominio"), ("con", "Luz, água e internet", "luz,agua,internet,energia,vivo,claro,tim"), ("cas", "Coisas da casa", "geladeira,movel,amazon")]),
        ("Dia a dia", [("mer", "Mercado", "mercado,supermercado,padaria,feira,hortifruti,atacad"), ("com", "Comer fora", "ifood,restaurante,almoco,jantar,lanche,cafe,bar,pizza"),
                       ("tra", "Transporte", "uber,99,gasolina,posto,combustivel,estacionamento,onibus,metro"), ("sau", "Saúde", "farmacia,drogaria,remedio,consulta,academia")]),
        ("Pessoal", [("laz", "Lazer", "cinema,show,ingresso,jogo"), ("rou", "Roupas", "tenis,roupa,camisa,calca,sapato"), ("ass", "Assinaturas", "netflix,spotify,icloud,apple,google,claude"), ("pre", "Presentes", "presente")]),
        ("Profissão", [("crm", "Conselho e anuidades", "crm,anuidade,sociedade"), ("est", "Cursos e livros", "curso,livro,congresso"), ("imp", "Impostos e contador (PJ)", "das,contador,contabilidade,iss,darf")]),
        ("Gastos anuais", [("car", "IPVA e seguro", "ipva,seguro,licenciamento"), ("irp", "Imposto de renda", "irpf"), ("via", "Viagens", "viagem,passagem,hotel,airbnb")]),
        ("Dívidas", [("jur", "Juros e tarifas", "juros,iof,tarifa,multa,encargos"), ("par", "Parcelamento de fatura", "parcelamento")]),
        ("Guardar", [("res", "Reserva de emergência", "")]),
    ]

    public static func starter() -> Budget {
        var b = Budget()
        b.settings = Settings(taxCat: "imp", taxPct: 15)
        for g in starterCats {
            b.groups.append(g.group)
            for c in g.cats { b.cats[c.id] = Pot(id: c.id, name: c.name, group: g.group, words: c.words, ord: Double(b.cats.count)) }
        }
        return b
    }

    public static func demo(today: String) -> Budget {
        var b = starter()
        let m = Dates.month(today), p = Dates.add(m, -1), day = Dates.day(today)
        for a in [Account(id: "a1", name: "Nubank conta", type: .cash), Account(id: "a2", name: "Banco do Brasil", type: .cash, ord: 1),
                  Account(id: "c1", name: "Nubank", type: .card, close: 3, due: 10, ord: 2), Account(id: "c2", name: "Itaú", type: .card, close: 25, due: 5, ord: 3)] { b.accounts[a.id] = a }
        b.cats["fie"] = Pot(id: "fie", name: "FIES", group: "Dívidas", words: "fies", ord: 40)
        func goal(_ id: String, _ t: GoalKind, _ v: Int, _ by: String? = nil) { b.cats[id]?.target = Goal(t: t, v: v, by: by, rep: by == nil ? nil : 12, since: p) }
        for (id, v) in [("alu", 180_000), ("con", 32_000), ("ass", 9_000), ("res", 30_000), ("fie", 42_000)] { goal(id, .month, v) }
        for (id, v) in [("mer", 90_000), ("com", 45_000), ("tra", 30_000), ("sau", 15_000), ("laz", 25_000)] { goal(id, .refill, v) }
        goal("crm", .by, 90_000, Dates.add(m, 3)); goal("car", .by, 240_000, Dates.add(m, 5))
        b.loans["l1"] = Loan(id: "l1", name: "FIES", cat: "fie", parcel: 42_000, left: 96, rate: 0.3, day: 15, since: Dates.dayIn(p, 1))

        var i = 0
        func put(_ mm: String, _ d: Int, _ t: Tx) {
            var t = t
            t.id = "d\(i)"; t.date = Dates.dayIn(mm, d); t.clr = mm != m
            i += 1
            b.put(t)
        }
        put(p, 1, Tx(kind: .start, acc: "a1", v: 210_000, desc: "Saldo inicial"))
        put(p, 1, Tx(kind: .start, acc: "a2", v: 90_000, desc: "Saldo inicial"))
        put(p, 1, Tx(kind: .start, acc: "c1", v: 138_000, desc: "Fatura que já existia"))
        for (mm, last) in [(p, 31), (m, day)] {
            func go(_ d: Int, _ t: Tx) { if d <= last { put(mm, d, t) } }
            func buy(_ d: Int, _ acc: String, _ cat: String, _ v: Int, _ desc: String) { go(d, Tx(acc: acc, cat: cat, v: v, desc: desc)) }
            go(5, Tx(kind: .income, acc: "a2", v: 410_000, desc: "Bolsa de mestrado"))
            go(8, Tx(kind: .income, acc: "a1", v: 520_000, desc: "Trabalhos (PJ)", tax: 78_000, taxCat: "imp"))
            buy(6, "a2", "alu", 180_000, "Aluguel"); buy(9, "a1", "con", 28_740, "Luz e internet")
            buy(4, "c1", "mer", 31_280, "Supermercado"); buy(12, "c1", "com", 18_650, "iFood")
            buy(14, "c2", "tra", 16_500, "Posto"); buy(15, "a2", "fie", 42_000, "FIES")
            buy(16, "c1", "mer", 42_390, "Atacado"); buy(18, "c1", "ass", 8_970, "Assinaturas")
            buy(20, "a1", "imp", 62_000, "DAS e contador")
        }
        put(p, 10, Tx(kind: .transfer, acc: "a1", to: "c1", v: 260_000, desc: "Pagamento da fatura"))
        put(m, min(day, 4), Tx(kind: .transfer, acc: "a2", to: "c2", v: 26_500, desc: "Pagamento da fatura"))
        put(p, 11, Tx(acc: "c1", cat: "cas", v: 319_900, desc: "Geladeira", n: 10))
        put(p, 22, Tx(acc: "c2", cat: "rou", v: 60_000, desc: "Tênis", n: 6))
        put(m, min(day, 2), Tx(acc: "c1", cat: "com", v: 36_420, desc: "Jantar"))
        b.assigned[p] = ["alu": 180_000, "con": 32_000, "mer": 90_000, "com": 20_000, "tra": 30_000, "ass": 9_000, "fie": 42_000, "cas": 31_990, "rou": 10_000, "crm": 15_000, "car": 34_000, "card:c1": 200_000]
        b.assigned[m] = ["alu": 180_000, "con": 32_000, "fie": 42_000]
        b.recs["r1"] = Recurring(id: "r1", tx: Tx(acc: "a2", cat: "alu", v: 180_000, desc: "Aluguel"), freq: .month, next: Dates.dayIn(day < 6 ? m : Dates.add(m, 1), 6))
        b.recs["r2"] = Recurring(id: "r2", tx: Tx(kind: .income, acc: "a2", v: 410_000, desc: "Bolsa de mestrado"), freq: .month, next: Dates.dayIn(day < 5 ? m : Dates.add(m, 1), 5))
        return b
    }
}
