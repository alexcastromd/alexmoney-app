// Testes de SHA-256, JSONValue canônico, integridade/organização da cópia v2 e histórico de ações.
import Foundation
import Testing
@testable import AlexmoneyCore

@Test("SHA-256 bate com os vetores oficiais (NIST)")
func sha256Vectors() {
    #expect(SHA256.hex("") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    #expect(SHA256.hex("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    #expect(SHA256.hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq") == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    #expect(SHA256.hex(String(repeating: "a", count: 1_000_000)) == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
}

@Test("SHA-256: paridade byte a byte entre CryptoKit e implementação em Swift puro")
func sha256ParityWithPureSwift() throws {
    let samples: [Data] = [
        Data(),
        Data("abc".utf8),
        Data(repeating: 0x61, count: 55),
        Data(repeating: 0x61, count: 56),
        Data(repeating: 0x61, count: 63),
        Data(repeating: 0x61, count: 64),
        Data(repeating: 0x61, count: 65),
        Data("orçamento-2026-café-R$1.234,56".utf8),
        Data((0..<256).map { UInt8($0) }),
        try Backup.encode(mk([start(100_000), buy("cc", "mer", 5_000, "2026-01-10")]), today: "2026-01-20"),
    ]
    for sample in samples {
        #expect(SHA256.digest(sample) == SHA256.pureSwiftDigest(sample))
    }
}

@Test("Dates: isoTimestamp, exportStamp e validação de faixa")
func datesHelpers() {
    let sp = TimeZone(secondsFromGMT: -3 * 3600)!
    let utc = TimeZone(secondsFromGMT: 0)!
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = utc
    let sample = cal.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 14, minute: 5, second: 9))!
    #expect(Dates.isoTimestamp(sample, timeZone: utc) == "2026-12-27T14:05:09Z")
    #expect(Dates.isoTimestamp(sample, timeZone: sp) == "2026-12-27T11:05:09-03:00")
    #expect(Dates.exportStamp(sample, timeZone: sp) == "2026-12-27-11h05")
    #expect(Dates.isReasonableDate("2026-12-27"))
    #expect(!Dates.isReasonableDate("2199-01-01"))
    #expect(!Dates.isReasonableDate("1969-12-31"))
    #expect(Dates.isReasonableMonth("2026-12"))
    #expect(!Dates.isReasonableMonth("2151-01"))
    #expect(Dates.makeMonth(year: 2026, month: 12) == "2026-12")
    #expect(Dates.makeMonth(year: 2026, month: 1) == "2026-01")
    #expect(Dates.makeMonth(year: 0, month: 12) == "1990-12")
    #expect(Dates.makeMonth(year: -1, month: 12) == "1990-12")
    #expect(Dates.makeMonth(year: 950, month: 3) == "1990-03")
    #expect(Dates.makeMonth(year: 2500, month: 15) == "2150-12")
    #expect(Dates.makeMonth(year: 2026, month: 0) == "2026-01")
}

@Test("JSONValue canônico: ordem de chaves, tipos, barra sem escape e controle")
func jsonValueCanonical() throws {
    let v: JSONValue = .object([
        "z": .array([.null, .bool(true), .bool(false), .int(42), .double(12.5), .double(15.0)]),
        "a": .string("linha1\n\"aspas\"/barra\\\t\u{07}"),
    ])
    #expect(v.canonicalString() == #"{"a":"linha1\n\"aspas\"/barra\\\t\u0007","z":[null,true,false,42,12.5,15]}"#)

    let decoded = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"b":1,"a":true,"c":0,"d":"x/y"}"#.utf8))
    #expect(decoded.canonicalString() == #"{"a":true,"b":1,"c":0,"d":"x/y"}"#)
}

@Test("Cópia v2: organização limpa, sem nulos supérfluos, sem meses vazios e com meta/SHA-256")
func backupV2Organization() throws {
    var b = mk([
        start(100_000),
        buy("cc", "mer", 5_000, "2026-01-10"),
    ])
    b.assign("2026-02", "mer", 1_000)
    b.assign("2026-02", "mer", 0)    // mês vazio fantasma deve ser omitido
    b.cats["vazio"] = Pot(id: "vazio", name: "Sem grupo", group: "")   // group "" deve sobreviver

    let data = try Backup.encode(
        b,
        today: "2026-01-20",
        phone: Phone(theme: "dark", turned: "2026-01", hideDebts: true, dueNotices: false, previous: "nao-deve-sair"),
        exportedAt: "2026-12-27T11:05:09-03:00",
        appVersion: "1.2",
        source: "ios",
        pretty: true
    )
    let text = String(decoding: data, as: UTF8.self)
    #expect(text.contains("\n"))
    #expect(!text.contains(": null"))
    #expect(!text.contains("\"m-2026-02\""))
    #expect(!text.contains("\"previous\""))
    #expect(!text.contains("nao-deve-sair"))
    #expect(!text.contains("\"clr\""))
    #expect(!text.contains("\"note\""))
    #expect(!text.contains("\"tax\""))
    #expect(!text.contains("\"first\""))

    let copy = try Backup(data)
    #expect(copy.hasVerifiedIntegrity)
    #expect(copy.meta?.version == 2)
    #expect(copy.meta?.exportedAt == "2026-12-27T11:05:09-03:00")
    #expect(copy.meta?.appVersion == "1.2")
    #expect(copy.meta?.source == "ios")
    #expect(copy.meta?.counts == BackupCounts(accounts: b.accounts.count, pots: b.cats.count, loans: 0, recs: 0, tx: 2, months: 1, events: 0))
    #expect(copy.phone == Phone(theme: "dark", turned: "2026-01", hideDebts: true, dueNotices: false, previous: nil))
    #expect(copy.warnings.isEmpty)

    let loaded = copy.budget()
    #expect(loaded.cats["vazio"]?.group == "")
    #expect(loaded.tx == b.tx)
    #expect(loaded.accounts == b.accounts)
    #expect(loaded.cats == b.cats)
}

@Test("Cópia v2: reformatar espaços não quebra o lacre, mas alterar qualquer bloco quebra")
func backupTamperDetection() throws {
    var b = mk([start(50_000), buy("cc", "mer", 1_000, "2026-01-05")])
    let before = Budget()
    let e1 = try #require(try History.makeEvent(seq: 1, at: "2026-01-05T10:00:00-03:00", before: before, after: b))
    let data = try Backup.encode(
        b,
        today: "2026-01-05",
        phone: Phone(theme: "dark", hideDebts: true),
        history: [e1],
        pretty: false
    )

    // Reformatar JSON (espaços e quebras) preserva integridade canônica.
    let obj = try JSONSerialization.jsonObject(with: data)
    let reformatted = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted])
    #expect(try Backup(reformatted).hasVerifiedIntegrity)

    // Alterar valor em docs.
    var docsTampered = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    var docs = try #require(docsTampered["docs"] as? [String: Any])
    var jan = try #require(docs["m-2026-01"] as? [String: Any])
    var txs = try #require(jan["tx"] as? [String: Any])
    var tx0 = try #require(txs["t1000"] as? [String: Any])
    tx0["v"] = 50_001
    txs["t1000"] = tx0
    jan["tx"] = txs
    docs["m-2026-01"] = jan
    docsTampered["docs"] = docs
    let tamperedDocsData = try JSONSerialization.data(withJSONObject: docsTampered)
    var gotCorrupted = false
    do { _ = try Backup(tamperedDocsData) } catch BackupError.corrupted { gotCorrupted = true }
    #expect(gotCorrupted)

    // Alterar iphone.
    var phoneTampered = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    var phoneObj = try #require(phoneTampered["iphone"] as? [String: Any])
    phoneObj["theme"] = "light"
    phoneTampered["iphone"] = phoneObj
    let tamperedPhoneData = try JSONSerialization.data(withJSONObject: phoneTampered)
    gotCorrupted = false
    do { _ = try Backup(tamperedPhoneData) } catch BackupError.corrupted { gotCorrupted = true }
    #expect(gotCorrupted)

    // Alterar history.
    var histTampered = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    var histArr = try #require(histTampered["history"] as? [[String: Any]])
    histArr[0]["label"] = "Mexido"
    histTampered["history"] = histArr
    let tamperedHistData = try JSONSerialization.data(withJSONObject: histTampered)
    gotCorrupted = false
    do { _ = try Backup(tamperedHistData) } catch BackupError.corrupted { gotCorrupted = true }
    #expect(gotCorrupted)

    // Divergência em counts (mesmo se recalcular o SHA-256 ou apagar integrity).
    var countsTampered = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    var meta = try #require(countsTampered["meta"] as? [String: Any])
    var counts = try #require(meta["counts"] as? [String: Any])
    counts["tx"] = 99
    meta["counts"] = counts
    countsTampered["meta"] = meta
    let tamperedCountsData = try JSONSerialization.data(withJSONObject: countsTampered)
    gotCorrupted = false
    do { _ = try Backup(tamperedCountsData) } catch BackupError.corrupted { gotCorrupted = true }
    #expect(gotCorrupted)

    // Versão mais nova.
    let newer = #"{"app":"alexmoney","meta":{"version":4},"docs":{"base":{"v":4,"cats":{}}}}"#
    #expect(throws: BackupError.newer) { try Backup(Data(newer.utf8)) }

    // Arquivo maior que o limite.
    let huge = Data(repeating: 0x20, count: Backup.maxBytes + 1)
    #expect(throws: BackupError.tooLarge) { try Backup(huge) }

    // Evita warning sobre variável mutável não usada.
    b = try Backup.load(data)
    #expect(b.tx.count == 2)
}

@Test("Validações de domínio e fechamento contábil na leitura da cópia")
func backupDomainValidations() throws {
    let invalidSamples: [String] = [
        // split não soma o total
        #"{"app":"alexmoney","docs":{"base":{"v":1,"accounts":{"cc":{"name":"C","type":"cash"}},"cats":{"a":{"name":"A","group":"G"},"b":{"name":"B","group":"G"}}},"m-2026-01":{"tx":{"t":{"kind":"expense","acc":"cc","v":1000,"date":"2026-01-05","split":[{"cat":"a","v":400},{"cat":"b","v":400}]}}}}}"#,
        // split negativo
        #"{"app":"alexmoney","docs":{"base":{"v":1,"accounts":{"cc":{"name":"C","type":"cash"}},"cats":{"a":{"name":"A","group":"G"},"b":{"name":"B","group":"G"}}},"m-2026-01":{"tx":{"t":{"kind":"expense","acc":"cc","v":1000,"date":"2026-01-05","split":[{"cat":"a","v":1200},{"cat":"b","v":-200}]}}}}}"#,
        // first > n
        #"{"app":"alexmoney","docs":{"base":{"v":1,"accounts":{"nu":{"name":"N","type":"card","close":5,"due":12}},"cats":{"a":{"name":"A","group":"G"}}},"m-2026-01":{"tx":{"t":{"kind":"expense","acc":"nu","cat":"a","v":1000,"date":"2026-01-05","n":2,"first":3}}}}}"#,
        // share > v
        #"{"app":"alexmoney","docs":{"base":{"v":1,"accounts":{"cc":{"name":"C","type":"cash"}},"cats":{"a":{"name":"A","group":"G"}}},"m-2026-01":{"tx":{"t":{"kind":"expense","acc":"cc","cat":"a","v":1000,"date":"2026-01-05","share":1500,"who":"Ana"}}}}}"#,
        // tax > v em renda
        #"{"app":"alexmoney","docs":{"base":{"v":1,"accounts":{"cc":{"name":"C","type":"cash"}},"cats":{"imp":{"name":"Imp","group":"G"}}},"m-2026-01":{"tx":{"t":{"kind":"income","acc":"cc","v":1000,"date":"2026-01-05","tax":1500,"taxCat":"imp"}}}}}"#,
        // transferência para a própria conta
        #"{"app":"alexmoney","docs":{"base":{"v":1,"accounts":{"cc":{"name":"C","type":"cash"}},"cats":{}},"m-2026-01":{"tx":{"t":{"kind":"transfer","acc":"cc","to":"cc","v":1000,"date":"2026-01-05"}}}}}"#,
        // transferência saindo de cartão
        #"{"app":"alexmoney","docs":{"base":{"v":1,"accounts":{"nu":{"name":"N","type":"card","close":5,"due":12},"cc":{"name":"C","type":"cash"}},"cats":{}},"m-2026-01":{"tx":{"t":{"kind":"transfer","acc":"nu","to":"cc","v":1000,"date":"2026-01-05"}}}}}"#,
        // data fora da faixa
        #"{"app":"alexmoney","docs":{"base":{"v":1,"accounts":{"cc":{"name":"C","type":"cash"}},"cats":{}},"m-2026-01":{"tx":{"t":{"kind":"start","acc":"cc","v":1000,"date":"2199-01-05"}}}}}"#,
        // card:inexistente em assigned quebra a equação do orçamento
        #"{"app":"alexmoney","docs":{"base":{"v":1,"accounts":{"cc":{"name":"C","type":"cash"}},"cats":{"a":{"name":"A","group":"G"}}},"m-2026-01":{"assigned":{"card:fantasma":500},"tx":{"s":{"kind":"start","acc":"cc","v":1000,"date":"2026-01-01"}}}}}"#,
    ]
    for sample in invalidSamples {
        var threwCorrupted = false
        do { _ = try Backup(Data(sample.utf8)) } catch BackupError.corrupted { threwCorrupted = true }
        #expect(threwCorrupted, "Esperava BackupError.corrupted para: \(sample)")
    }

    // Referência órfã de payback gera aviso sem bloquear a abertura.
    let orphanPayback = #"{"app":"alexmoney","docs":{"base":{"v":1,"accounts":{"cc":{"name":"C","type":"cash"}},"cats":{"a":{"name":"A","group":"G"}}},"m-2026-01":{"tx":{"p":{"kind":"income","acc":"cc","v":500,"date":"2026-01-10","payback":"gasto-sumido"}}}}}"#
    let copy = try Backup(Data(orphanPayback.utf8))
    #expect(!copy.warnings.isEmpty)
    #expect(copy.warnings.contains { $0.contains("devolução") })
}

@Test("Histórico: diff das 8 entidades, fieldDiff enxuto, cadeia SHA-256 e JSONL")
func historyDiffChainAndJSONL() throws {
    let b0 = Budget()
    var b1 = b0
    b1.settings = Settings(taxCat: "imp", taxPct: 12.5)
    b1.groups = ["Casa", "Dia a dia"]
    b1.accounts["cc"] = Account(id: "cc", name: "Conta", type: .cash)
    b1.cats["mer"] = Pot(id: "mer", name: "Mercado", group: "Dia a dia")
    b1.loans["l1"] = Loan(id: "l1", name: "Carro", cat: "mer", parcel: 50_000, left: 10, rate: 1.5, day: 10, since: "2026-01-01")
    b1.recs["r1"] = Recurring(id: "r1", tx: Tx(acc: "cc", cat: "mer", v: 10_000, desc: "Internet"), freq: .month, day: 15, next: "2026-02-15")
    b1.put(Tx(id: "t1", kind: .expense, acc: "cc", cat: "mer", v: 5_000, date: "2026-01-10", desc: "Padaria"))
    b1.assign("2026-01", "mer", 20_000)

    let e1 = try #require(try History.makeEvent(seq: 1, at: "2026-01-10T09:00:00-03:00", source: .guide, label: "Início", before: b0, after: b1))
    let entities = Set(e1.changes.map(\.entity))
    #expect(entities == [.settings, .groups, .account, .pot, .loan, .rec, .tx, .assigned])
    #expect(e1.prevHash == nil)
    #expect(e1.hash?.count == 64)

    // Sem mudança real, não gera evento.
    #expect(try History.makeEvent(seq: 2, at: "2026-01-10T09:01:00-03:00", before: b1, after: b1) == nil)

    // Editar apenas a descrição do lançamento deve guardar só o campo `desc`.
    var b2 = b1
    b2.tx["t1"]?.desc = "Supermercado"
    let e2 = try #require(try History.makeEvent(seq: 2, at: "2026-01-10T09:05:00-03:00", before: b1, after: b2, prevHash: e1.hash))
    #expect(e2.changes.count == 1)
    #expect(e2.changes[0].op == .edit)
    #expect(e2.changes[0].before == .object(["desc": .string("Padaria")]))
    #expect(e2.changes[0].after == .object(["desc": .string("Supermercado")]))

    // Remover um lançamento e zerar uma distribuição.
    var b3 = b2
    b3.tx["t1"] = nil
    b3.assign("2026-01", "mer", 0)
    let e3 = try #require(try History.makeEvent(seq: 3, at: "2026-01-10T09:10:00-03:00", before: b2, after: b3, prevHash: e2.hash))
    #expect(e3.changes.allSatisfy { $0.op == .remove })

    let chain = [e1, e2, e3]
    try History.verify(chain)

    // JSONL ida e volta.
    let jsonl = try History.encodeJSONL(chain)
    #expect(try History.decodeJSONL(jsonl) == chain)

    // Adulterar label ou remover evento do meio invalida a cadeia.
    var broken = chain
    broken[1].label = "Outro"
    #expect(throws: HistoryError.invalidHash) { try History.verify(broken) }
    #expect(throws: HistoryError.invalidHash) { try History.verify([e1, e3]) }

    // Sequência fora de ordem.
    var badSeq = chain
    badSeq[1].seq = 1
    #expect(throws: HistoryError.invalidSequence) { try History.verify(badSeq) }

    // Ida e volta completa em Backup com history.
    let encoded = try Backup.encode(b3, today: "2026-01-10", history: chain, pretty: true)
    let restored = try Backup(encoded)
    #expect(restored.hasVerifiedIntegrity)
    #expect(restored.history == chain)
    #expect(restored.meta?.counts?.events == 3)
    var expected = b3
    expected.assigned = [:]
    #expect(restored.budget() == expected)
    #expect(restored.meta?.counts?.months == 0)
}

@Test("Histórico: orçamentos idênticos retornam diff vazio e nenhum evento")
func historyIdenticalBudgetsReturnEmptyAndNil() throws {
    let empty = Budget()
    #expect(try History.diff(from: empty, to: empty).isEmpty)
    #expect(try History.makeEvent(seq: 1, at: "2026-01-10T09:00:00-03:00", before: empty, after: empty) == nil)

    var populated = Budget()
    populated.settings = Settings(taxCat: "imp", taxPct: 12.5)
    populated.groups = ["Casa", "Dia a dia"]
    populated.accounts["cc"] = Account(id: "cc", name: "Conta", type: .cash)
    populated.cats["mer"] = Pot(id: "mer", name: "Mercado", group: "Dia a dia")
    populated.loans["l1"] = Loan(id: "l1", name: "Carro", cat: "mer", parcel: 50_000, left: 10, rate: 1.5, day: 10, since: "2026-01-01")
    populated.recs["r1"] = Recurring(id: "r1", tx: Tx(acc: "cc", cat: "mer", v: 10_000, desc: "Internet"), freq: .month, day: 15, next: "2026-02-15")
    populated.put(Tx(id: "t1", kind: .expense, acc: "cc", cat: "mer", v: 5_000, date: "2026-01-10", desc: "Padaria"))
    populated.assign("2026-01", "mer", 20_000)

    let copy = populated
    #expect(try History.diff(from: populated, to: copy).isEmpty)
    #expect(try History.makeEvent(seq: 1, at: "2026-01-10T09:00:00-03:00", action: "scheduled_post", source: .scheduled, label: "Lançamento agendado lançado", before: populated, after: copy) == nil)
}
