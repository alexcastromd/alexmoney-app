// Sincronização por um repositório privado do GitHub: o arquivo sai do aparelho já embaralhado com a senha.
#if canImport(CryptoKit) && canImport(CommonCrypto) && canImport(Security)
import CommonCrypto
import CryptoKit
import Foundation
import Security

public struct SyncError: LocalizedError, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// O que a pessoa digita uma vez em cada aparelho.
public struct SyncConfig: Codable, Equatable, Sendable {
    /// "dono/nome"
    public var repo: String
    public var token: String
    public var password: String
    public init(repo: String, token: String, password: String) {
        self.repo = repo.trimmingCharacters(in: .whitespacesAndNewlines)
        self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        self.password = password
    }
}

/// Guarda a chave e a senha no Chaveiro do aparelho.
public enum SyncKeychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "br.alexmoney.sync", kSecAttrAccount as String: "github"]
    }
    public static func load() -> SyncConfig? {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(SyncConfig.self, from: data)
    }
    public static func save(_ c: SyncConfig) throws {
        SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = try JSONEncoder().encode(c)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        if SecItemAdd(q as CFDictionary, nil) != errSecSuccess { throw SyncError("Não consegui guardar a chave neste aparelho.") }
    }
    public static func delete() { SecItemDelete(query as CFDictionary) }
}

/// O formato do arquivo: a cópia e as datas, embaralhadas com AES-GCM por uma chave tirada da senha.
public enum SyncFile {
    private struct Envelope: Codable { var app = "alexmoney-sync"; var v = 1; var salt: Data; var rounds: Int; var data: Data }
    private struct Payload: Codable { var copy: Data; var times: [String: String] }
    static let rounds = 600_000

    private static func key(_ password: String, _ salt: Data, _ rounds: Int) throws -> SymmetricKey {
        var out = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { s in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count, s.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds), &out, out.count)
        }
        if status != kCCSuccess { throw SyncError("Não consegui preparar a senha.") }
        return SymmetricKey(data: out)
    }

    static func encodeLocalWithCopy(_ s: SyncState, today: String) throws -> (copy: Data, localData: Data) {
        let copy = try Backup.encode(s.budget, today: today)
        let localData = try JSONEncoder().encode(Payload(copy: copy, times: s.times))
        return (copy, localData)
    }

    /// O estado sem embaralhar, para guardar no próprio aparelho.
    public static func encodeLocal(_ s: SyncState, today: String) throws -> Data {
        try encodeLocalWithCopy(s, today: today).localData
    }
    public static func decodeLocal(_ data: Data) throws -> SyncState {
        let p = try JSONDecoder().decode(Payload.self, from: data)
        return SyncState(budget: try Backup.load(p.copy), times: p.times)
    }

    static func seal(localData: Data, password: String) throws -> Data {
        var salt = Data(count: 16)
        let ok = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        if ok != errSecSuccess { throw SyncError("Não consegui preparar a senha.") }
        let box = try AES.GCM.seal(localData, using: try key(password, salt, rounds))
        return try JSONEncoder().encode(Envelope(salt: salt, rounds: rounds, data: box.combined!))
    }

    public static func seal(_ s: SyncState, password: String, today: String) throws -> Data {
        try seal(localData: try encodeLocal(s, today: today), password: password)
    }

    public static func open(_ data: Data, password: String) throws -> SyncState {
        guard let e = try? JSONDecoder().decode(Envelope.self, from: data), e.app == "alexmoney-sync" else { throw SyncError("O arquivo da nuvem não é do Alexmoney.") }
        if e.v != 1 { throw SyncError("A nuvem foi gravada por uma versão mais nova do app. Atualize este aparelho.") }
        if e.rounds < 100_000 || e.rounds > 5_000_000 { throw SyncError("O arquivo da nuvem está estranho. Nada foi mudado.") }
        let plain: Data
        do { plain = try AES.GCM.open(try AES.GCM.SealedBox(combined: e.data), using: try key(password, e.salt, e.rounds)) }
        catch { throw SyncError("A senha não abre o arquivo da nuvem. Use a mesma nos dois aparelhos.") }
        return try decodeLocal(plain)
    }
}

/// O mínimo da API do GitHub: conferir o repositório, ler o arquivo e gravar sem passar por cima.
public struct SyncGitHub: Sendable {
    public struct Stale: Error {}
    static let path = "alexmoney.sync"
    public var config: SyncConfig
    public var api: URL
    public init(config: SyncConfig, api: URL = URL(string: "https://api.github.com")!) { self.config = config; self.api = api }

    private func call(_ method: String, _ tail: String, accept: String = "application/vnd.github+json", body: Data? = nil) async throws -> (Int, Data) {
        let parts = config.repo.split(separator: "/")
        let ok = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.")
        if parts.count != 2 || parts.contains(where: { $0 == "." || $0 == ".." || !$0.unicodeScalars.allSatisfy(ok.contains) }) {
            throw SyncError("Escreva o repositório como dono/nome.")
        }
        var url = api.appendingPathComponent("repos").appendingPathComponent(String(parts[0])).appendingPathComponent(String(parts[1]))
        if !tail.isEmpty { url.appendPathComponent(tail) }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        r.httpMethod = method
        r.httpBody = body
        r.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        r.setValue(accept, forHTTPHeaderField: "Accept")
        r.setValue("Alexmoney", forHTTPHeaderField: "User-Agent")
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: r) }
        catch is CancellationError { throw CancellationError() }
        catch let error as URLError where error.code == .cancelled { throw CancellationError() }
        catch { throw SyncError("Sem conexão com o GitHub.") }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw SyncError("O GitHub recusou a chave. Ela pode ter vencido.") }
        if status == 403 || status == 429 { throw SyncError("O GitHub não deixou: confira se a chave pode ler e gravar o conteúdo do repositório.") }
        if status >= 500 || status == 0 { throw SyncError("O GitHub está com problema. Tente mais tarde.") }
        return (status, data)
    }

    /// Só aceita repositório privado.
    public func check() async throws {
        struct Repo: Decodable { var `private`: Bool }
        let (status, data) = try await call("GET", "")
        if status != 200 { throw SyncError("Não achei o repositório com essa chave.") }
        if try JSONDecoder().decode(Repo.self, from: data).private != true { throw SyncError("Esse repositório é público. Use um privado.") }
    }

    public func fetch() async throws -> (data: Data, version: String)? {
        struct Info: Decodable { var sha: String }
        let (status, data) = try await call("GET", "contents/\(Self.path)", accept: "application/vnd.github.object+json")
        if status == 404 { return nil }
        if status != 200 { throw SyncError("Não consegui ler a nuvem (\(status)).") }
        let sha = try JSONDecoder().decode(Info.self, from: data).sha
        let blob = try await call("GET", "git/blobs/\(sha)", accept: "application/vnd.github.raw+json")
        if blob.0 != 200 { throw SyncError("Não consegui baixar a nuvem (\(blob.0)).") }
        return (blob.1, sha)
    }

    /// `version` é o que foi lido. Se a nuvem mudou depois disso, o GitHub recusa e nada é sobrescrito.
    public func put(_ data: Data, version: String?) async throws {
        struct Body: Encodable { var message: String; var content: Data; var sha: String? }
        let body = try JSONEncoder().encode(Body(message: "Sincronização do Alexmoney", content: data, sha: version))
        let (status, _) = try await call("PUT", "contents/\(Self.path)", body: body)
        if status == 409 || status == 422 { throw Stale() }
        if status != 200 && status != 201 { throw SyncError("Não consegui gravar na nuvem (\(status)).") }
    }
}

/// O caminho completo, igual no Mac e no iPhone: ler, juntar, a pessoa confirmar, gravar.
public struct SyncSession: Sendable {
    public var remote: SyncGitHub
    public init(remote: SyncGitHub) { self.remote = remote }

    public func prepare(base: SyncState?, local: SyncState) async throws -> SyncPlan {
        try await remote.check()
        guard let found = try await remote.fetch() else { return try SyncMerge.plan(base: base, local: local, remote: nil, version: nil) }
        let cloud = try SyncFile.open(found.data, password: remote.config.password)
        return try SyncMerge.plan(base: base, local: local, remote: cloud, version: found.version)
    }

    enum UploadResult: Sendable {
        case uploaded(Data)
        case skipped
        case stale
    }

    func uploadWithLocalData(_ plan: SyncPlan, today: String) async throws -> UploadResult {
        if !plan.needsUpload { return .skipped }
        let encoded = try SyncFile.encodeLocalWithCopy(plan.merged, today: today)
        // Confere que o resultado abre antes de ele ir para qualquer lugar.
        _ = try Backup.load(encoded.copy)
        let data = try SyncFile.seal(localData: encoded.localData, password: remote.config.password)
        do { try await remote.put(data, version: plan.version) } catch is SyncGitHub.Stale { return .stale }
        return .uploaded(encoded.localData)
    }

    /// Grava na nuvem. Devolve falso quando ela mudou no meio do caminho: é preciso preparar de novo.
    public func upload(_ plan: SyncPlan, today: String) async throws -> Bool {
        switch try await uploadWithLocalData(plan, today: today) {
        case .uploaded, .skipped: return true
        case .stale: return false
        }
    }
}
#endif
