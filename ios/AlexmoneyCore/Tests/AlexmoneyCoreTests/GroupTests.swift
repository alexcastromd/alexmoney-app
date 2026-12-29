import Testing
@testable import AlexmoneyCore

struct GroupTests {
    private func budget() -> Budget {
        var b = Budget()
        b.cats["a"] = Pot(id: "a", name: "Mercado", group: "Casa", ord: 0)
        b.cats["b"] = Pot(id: "b", name: "Lazer", group: "Dia a dia", ord: 1)
        b.cats["c"] = Pot(id: "c", name: "Luz", group: "Contas", ord: 2)
        b.groups = ["Casa", "Dia a dia", "Contas"]
        return b
    }

    @Test func renomeiaSemMudarAOrdem() {
        var b = budget()
        b.renameGroup("Dia a dia", to: "  Rotina ")
        #expect(b.groupList == ["Casa", "Rotina", "Contas"])
        #expect(b.cats["b"]?.group == "Rotina")
    }

    @Test func nomeDeOutroGrupoJunta() {
        var b = budget()
        b.renameGroup("Contas", to: "Casa")
        #expect(b.groupList == ["Casa", "Dia a dia"])
        #expect(b.cats["c"]?.group == "Casa")
    }

    @Test func nomeVazioNaoFazNada() {
        var b = budget()
        b.renameGroup("Casa", to: " ")
        #expect(b == budget())
    }

    @Test func reordenaEGuardaOsQueFicaramDeFora() {
        var b = budget()
        b.reorderGroups(["Contas", "Casa"])
        #expect(b.groupList == ["Contas", "Casa", "Dia a dia"])
    }
}
