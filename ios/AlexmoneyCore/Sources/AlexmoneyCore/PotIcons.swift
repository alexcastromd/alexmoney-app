// Catálogo único de ícones dos potes e sugestão pelo nome. As chaves batem com app/icons.js.
import Foundation

public enum PotColor: String, Equatable, Sendable {
    case red, orange, yellow, green, mint, cyan, blue, indigo, pink, brown, gray, teal
}

public struct PotIconSpec: Equatable, Identifiable, Sendable {
    public var key: String
    public var symbol: String
    public var color: PotColor
    public var label: String
    public var id: String { key }
    public init(key: String, symbol: String, color: PotColor, label: String) {
        self.key = key; self.symbol = symbol; self.color = color; self.label = label
    }
}

public enum PotIcons {
    public static let all: [PotIconSpec] = [
        .init(key: "house", symbol: "house.fill", color: .indigo, label: "casa"),
        .init(key: "bolt", symbol: "bolt.fill", color: .yellow, label: "raio"),
        .init(key: "drop", symbol: "drop.fill", color: .cyan, label: "gota"),
        .init(key: "flame", symbol: "flame.fill", color: .orange, label: "chama"),
        .init(key: "phone", symbol: "iphone", color: .blue, label: "celular"),
        .init(key: "box", symbol: "shippingbox.fill", color: .brown, label: "caixa"),
        .init(key: "cart", symbol: "cart.fill", color: .green, label: "carrinho"),
        .init(key: "fork", symbol: "fork.knife", color: .orange, label: "talheres"),
        .init(key: "cup", symbol: "cup.and.saucer.fill", color: .brown, label: "xícara"),
        .init(key: "car", symbol: "car.fill", color: .blue, label: "carro"),
        .init(key: "heart", symbol: "heart.fill", color: .red, label: "coração"),
        .init(key: "pill", symbol: "pills.fill", color: .red, label: "remédios"),
        .init(key: "ticket", symbol: "ticket.fill", color: .pink, label: "ingresso"),
        .init(key: "shirt", symbol: "tshirt.fill", color: .cyan, label: "camiseta"),
        .init(key: "bag", symbol: "bag.fill", color: .red, label: "sacola"),
        .init(key: "scissors", symbol: "scissors", color: .pink, label: "tesoura"),
        .init(key: "play", symbol: "play.rectangle.fill", color: .indigo, label: "vídeo"),
        .init(key: "gift", symbol: "gift.fill", color: .pink, label: "presente"),
        .init(key: "people", symbol: "person.2.fill", color: .mint, label: "pessoas"),
        .init(key: "badge", symbol: "person.text.rectangle.fill", color: .mint, label: "crachá"),
        .init(key: "book", symbol: "book.fill", color: .brown, label: "livro"),
        .init(key: "doc", symbol: "doc.text.fill", color: .gray, label: "documento"),
        .init(key: "plane", symbol: "airplane", color: .cyan, label: "avião"),
        .init(key: "percent", symbol: "percent", color: .red, label: "porcentagem"),
        .init(key: "split", symbol: "square.split.2x1.fill", color: .orange, label: "divisão"),
        .init(key: "shield", symbol: "shield.fill", color: .green, label: "escudo"),
        .init(key: "school", symbol: "graduationcap.fill", color: .blue, label: "formatura"),
        .init(key: "paw", symbol: "pawprint.fill", color: .brown, label: "pata"),
        .init(key: "bank", symbol: "building.columns.fill", color: .teal, label: "banco"),
        .init(key: "tag", symbol: "tag.fill", color: .gray, label: "etiqueta"),
    ]

    public static let validKeys: Set<String> = Set(all.map(\.key))
    public static let tag = all[all.count - 1]

    public static let byId: [String: String] = [
        "alu": "house", "con": "bolt", "cas": "box", "mer": "cart", "com": "fork",
        "tra": "car", "sau": "heart", "laz": "ticket", "rou": "shirt", "ass": "play",
        "pre": "gift", "anu": "badge", "est": "book", "imp": "bank", "car": "car",
        "irp": "doc", "via": "plane", "jur": "percent", "par": "split", "res": "shield",
    ]

    public static func isValid(_ key: String) -> Bool {
        validKeys.contains(Importer.plain(key))
    }

    public static func find(_ key: String) -> PotIconSpec {
        let norm = Importer.plain(key)
        return all.first { $0.key == norm } ?? tag
    }

    /// Escolhe o ícone válido do pote; sem ícone gravado, usa o do id inicial ou sugere pelo nome.
    public static func key(id: String, pot: Pot?) -> String {
        if let k = pot?.icon, isValid(k) { return Importer.plain(k) }
        if let k = byId[id] { return k }
        return suggest(for: pot?.name ?? "")
    }

    private struct Rule {
        let key: String
        let phrases: [String]
        let words: [String]
    }

    // Regras em ordem de especificidade; termos curtos exigem palavra inteira para evitar falsos positivos (ex.: "gasolina" != "gas").
    private static let rules: [Rule] = [
        .init(key: "drop", phrases: ["agua", "saneamento", "sabesp", "copasa", "cedae", "cagece", "sanepar", "caesb", "embasa"], words: []),
        .init(key: "flame", phrases: ["botijao", "comgas", "ultragaz", "supergasbras", "naturgy", "encanado"], words: ["gas"]),
        .init(key: "bolt", phrases: ["energia", "eletric", "enel", "cemig", "copel", "celesc", "equatorial", "neoenergia", "cpfl", "light"], words: ["luz"]),
        .init(key: "phone", phrases: ["celular", "telefone", "telefonia", "internet", "banda larga", "fibra", "wi-fi", "wifi", "vivo", "claro"], words: ["oi", "tim", "chip"]),
        .init(key: "split", phrases: ["parcelamento", "fatura parcelada", "renegociacao", "acordo"], words: []),
        .init(key: "percent", phrases: ["juros", "tarifa", "multa", "iof", "encargo", "rotativo", "cheque especial", "anuidade cartao"], words: []),
        .init(key: "school", phrases: ["fies", "escola", "faculd", "universidade", "mensalidade", "colegio", "formatura", "creche", "mestrado", "doutorado"], words: ["pos"]),
        .init(key: "paw", phrases: ["cachorro", "gato", "veterinari", "racao", "petshop", "pet shop", "animais", "animal"], words: ["pet", "cao"]),
        .init(key: "pill", phrases: ["farmacia", "drogaria", "remedio", "medicament", "suplemento", "vitamina", "manipulacao"], words: []),
        .init(key: "heart", phrases: ["saude", "medico", "consulta", "exame", "dentista", "odonto", "psicolog", "terapia", "fisioter", "plano de saude", "unimed", "academia", "pilates", "hospital"], words: []),
        .init(key: "scissors", phrases: ["cabelo", "cabeleireir", "barbeiro", "barbearia", "salao", "beleza", "estetica", "manicure", "pedicure", "unha", "depilac", "sobrancelha", "skincare", "cosmetic", "perfume"], words: []),
        .init(key: "cup", phrases: ["cafe", "cafeteria", "padaria", "lanche", "sorvete", "acai", "sobremesa", "doceria", "confeitaria"], words: ["cha", "bar"]),
        .init(key: "fork", phrases: ["comer", "restaurante", "ifood", "delivery", "almoco", "jantar", "refeic", "comida", "marmita", "pizza", "hamburg", "sushi", "churrasco", "bebida"], words: []),
        .init(key: "cart", phrases: ["mercado", "supermercado", "hipermercado", "feira", "hortifruti", "atacad", "sacolao", "acougue", "compras do mes"], words: []),
        .init(key: "plane", phrases: ["viagem", "viagens", "passagem", "hotel", "airbnb", "hospedag", "aeroport", "turismo", "ferias", "mala", "cruzeiro"], words: ["voo"]),
        .init(key: "car", phrases: ["carro", "veiculo", "moto", "transporte", "gasolina", "combustiv", "etanol", "alcool", "diesel", "uber", "estacionament", "pedagio", "ipva", "licenciament", "oficina", "mecanico", "revisao", "pneu", "onibus", "metro", "bilhete unico", "lavagem"], words: ["99"]),
        .init(key: "shirt", phrases: ["roupa", "vestuari", "tenis", "sapato", "calcado", "camisa", "calca", "vestido", "casaco", "moda", "lavanderia"], words: []),
        .init(key: "bag", phrases: ["compra", "shopping", "loja", "amazon", "mercado livre", "shopee", "magalu", "presente de loja", "consumo", "eletronic", "celular novo"], words: []),
        .init(key: "play", phrases: ["assinatura", "streaming", "netflix", "spotify", "youtube", "disney", "prime", "apple", "icloud", "google", "claude", "chatgpt", "software", "nubank+"], words: ["tv", "ia", "app", "max"]),
        .init(key: "ticket", phrases: ["lazer", "cinema", "show", "ingresso", "teatro", "museu", "festa", "diversao", "entreteniment", "jogo", "game", "futebol", "parque"], words: []),
        .init(key: "gift", phrases: ["presente", "aniversario", "casamento", "natal", "lembrancinha", "mimo"], words: []),
        .init(key: "people", phrases: ["familia", "filho", "filha", "crianca", "esposa", "marido", "namorad", "pais", "irmao", "irma", "ajuda", "mesada", "pensao", "doacao", "dizimo", "caridade", "babas", "baba", "cuidador", "amigo"], words: ["mae", "pai"]),
        .init(key: "badge", phrases: ["conselho", "anuidade", "sociedade", "associac", "sindicato", "registro profissional", "profissao", "trabalho", "consultorio", "escritorio", "plantao", "carreira"], words: ["crm", "oab", "crea", "cro", "crp"]),
        .init(key: "book", phrases: ["livro", "curso", "estudo", "congresso", "aula", "workshop", "apostila", "material escolar", "biblioteca", "idioma", "ingles"], words: []),
        .init(key: "shield", phrases: ["reserva", "emergencia", "seguro", "previdencia", "protecao", "poupanca", "investiment", "guardar", "objetivo", "aposentadoria", "tesouro"], words: []),
        .init(key: "bank", phrases: ["imposto", "contador", "contabil", "tributo", "receita federal", "darf", "simples", "emprestimo", "financiamento", "banco", "credito"], words: ["das", "iss", "mei", "pj"]),
        .init(key: "doc", phrases: ["irpf", "imposto de renda", "declaracao", "documento", "cartorio", "certidao", "contrato", "papelada", "taxa", "licenca", "passaporte", "visto"], words: []),
        .init(key: "house", phrases: ["aluguel", "condomini", "casa", "apartamento", "moradia", "imovel", "iptu", "financiamento casa", "reforma", "construcao"], words: ["lar"]),
        .init(key: "box", phrases: ["coisas da casa", "moveis", "movel", "geladeira", "eletro", "utilidade", "limpeza", "manutencao", "mudanca", "encomenda", "frete", "decoracao"], words: []),
    ]

    /// Sugere a chave de ícone a partir do nome do pote; só retorna `"tag"` quando nada combinar.
    public static func suggest(for name: String) -> String {
        let plain = Importer.plain(name)
        guard !plain.isEmpty else { return "tag" }
        let tokens = Set(plain.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        for rule in rules {
            if rule.words.contains(where: { tokens.contains($0) }) { return rule.key }
            if rule.phrases.contains(where: { plain.contains($0) }) { return rule.key }
        }
        return "tag"
    }
}
