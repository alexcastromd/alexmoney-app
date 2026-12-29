import Foundation
import Testing
@testable import AlexmoneyCore

private func formatBR(_ cents: Int) -> String {
    let whole = cents / 100
    let frac = abs(cents % 100)
    return "\(whole),\(frac < 10 ? "0" : "")\(frac)"
}

@Test("sugestões de lugares: ordem do mais recente, deduplicação e filtros")
func merchantIndexingAndMatching() {
    var b = Budget()
    b.put(Tx(id: "t1", kind: .expense, acc: "cc", cat: "mer", v: 1000, date: "2026-01-01", desc: "Padaria Central"))
    b.put(Tx(id: "t2", kind: .expense, acc: "cc", cat: "mer", v: 2000, date: "2026-01-02", desc: "Café da Esquina"))
    b.put(Tx(id: "t3", kind: .expense, acc: "cc", cat: "mer", v: 3000, date: "2026-01-03", desc: "  PADARIA   central "))
    b.put(Tx(id: "t4", kind: .income, acc: "cc", v: 50000, date: "2026-01-04", desc: "Salário"))
    b.put(Tx(id: "t5", kind: .expense, acc: "cc", v: 4000, date: "2026-01-05", desc: "Dividido", split: [SplitPart(cat: "mer", v: 2000), SplitPart(cat: "laz", v: 2000)]))
    b.put(Tx(id: "t6", kind: .expense, acc: "cc", cat: "mer", v: 1500, date: "2026-01-06", desc: ""))
    b.put(Tx(id: "t7", kind: .expense, acc: "cc", cat: "mer", v: 1500, date: "2026-01-07", desc: "   "))
    b.put(Tx(id: "t8", kind: .expense, acc: "cc", cat: "laz", v: 2500, date: "2026-01-08", desc: "Cafézinho"))

    let index = FormHelpers.indexRecentMerchants(b.txList)
    #expect(index.map(\.tx.id) == ["t8", "t3", "t2"])
    #expect(index.map(\.key) == ["cafezinho", "padaria central", "cafe da esquina"])

    // Consulta vazia devolve todos em ordem decrescente de data
    #expect(FormHelpers.matchingMerchants(in: index, query: "").map(\.id) == ["t8", "t3", "t2"])

    // Busca sem acento e sem diferenciar maiúsculas
    #expect(FormHelpers.matchingMerchants(in: index, query: "CAFE").map(\.id) == ["t8", "t2"])

    // Igualdade exata (normalizada) é excluída das sugestões
    #expect(FormHelpers.matchingMerchants(in: index, query: "Padaria Central").isEmpty)
    #expect(FormHelpers.matchingMerchants(in: index, query: "cafezinho").isEmpty)
}

@Test("sugestões de lugares: limita a 8 resultados mais recentes")
func merchantMatchingLimit() {
    var b = Budget()
    for i in 1...12 {
        let day = i < 10 ? "0\(i)" : "\(i)"
        b.put(Tx(id: "m\(day)", kind: .expense, acc: "cc", cat: "mer", v: 1000, date: "2026-01-\(day)", desc: "Loja \(i)"))
    }

    let index = FormHelpers.indexRecentMerchants(b.txList)
    #expect(index.count == 12)

    let top = FormHelpers.matchingMerchants(in: index, query: "")
    #expect(top.count == 8)
    #expect(top.map(\.id) == ["m12", "m11", "m10", "m09", "m08", "m07", "m06", "m05"])

    let filtered = FormHelpers.matchingMerchants(in: index, query: "loja 1")
    #expect(filtered.map(\.id) == ["m12", "m11", "m10", "m01"])
}

@Test("rótulos de parcelas: valor zero, divisão exata e centavos extras na primeira parcela")
func parcelLabelFormatting() {
    // Valor zero mostra apenas "\(n)x"
    let zeroLabels = FormHelpers.parcelLabels(amount: 0, format: formatBR)
    #expect(zeroLabels.count == 47)
    #expect(zeroLabels.first == "2x")
    #expect(zeroLabels.last == "48x")

    // 100,00 em 3x: parcelas [3334, 3333, 3333]; rótulo usa o valor base (índice 1)
    #expect(FormHelpers.parcelLabel(amount: 10_000, n: 3, format: formatBR) == "3x de 33,33")
    // 100,00 em 2x: parcelas [5000, 5000]
    #expect(FormHelpers.parcelLabel(amount: 10_000, n: 2, format: formatBR) == "2x de 50,00")

    let labels = FormHelpers.parcelLabels(amount: 10_000, format: formatBR)
    #expect(labels.count == 47)
    #expect(labels[0] == "2x de 50,00")
    #expect(labels[1] == "3x de 33,33")
    #expect(labels[46] == "48x de 2,08")
}

@Test("linhas do pote no mês: filtra por mês e pote, expande parcelas e ignora faturas")
func potLinesFiltering() {
    let accs = [
        "cc": Account(id: "cc", name: "Conta", type: .cash),
        "nu": Account(id: "nu", name: "Nubank", type: .card, close: 3, due: 10),
    ]
    var b = Budget()
    b.accounts = accs
    b.put(Tx(id: "a", kind: .expense, acc: "cc", cat: "mer", v: 5000, date: "2026-01-10", desc: "Mercado"))
    b.put(Tx(id: "b", kind: .expense, acc: "nu", cat: "mer", v: 10_000, date: "2026-01-15", desc: "Parcelado", n: 2))
    b.put(Tx(id: "c", kind: .expense, acc: "cc", cat: "laz", v: 3000, date: "2026-01-20", desc: "Cinema"))
    b.put(Tx(id: "d", kind: .income, acc: "cc", v: 90_000, date: "2026-01-05", desc: "Salário"))

    let jan = FormHelpers.potLines(txList: b.txList, accounts: accs, month: "2026-01", key: "mer")
    #expect(jan.map(\.tx.id) == ["a", "b"])
    #expect(jan.map(\.out) == [5000, 5000])

    let feb = FormHelpers.potLines(txList: b.txList, accounts: accs, month: "2026-02", key: "mer")
    #expect(feb.map(\.tx.id) == ["b"])
    #expect(feb.map(\.k) == [2])

    // Pote de fatura de cartão não lista gastos do mês
    let cardLines = FormHelpers.potLines(txList: b.txList, accounts: accs, month: "2026-01", key: cardKey("nu"))
    #expect(cardLines.isEmpty)
}
