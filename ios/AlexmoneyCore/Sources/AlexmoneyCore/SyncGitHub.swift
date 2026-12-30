// Sincronização por um repositório privado do GitHub: o arquivo sai do aparelho já embaralhado com a senha.
#if canImport(CryptoKit) && canImport(CommonCrypto) && canImport(Security)
import CommonCrypto
import CryptoKit
#if canImport(Darwin)
import Darwin
#endif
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
    static let saltLength = 16
    static let minRounds = 600_000
    static let maxRounds = 1_000_000
    static let rounds = 600_000

    static func wipe(_ bytes: inout [UInt8]) {
        bytes.withUnsafeMutableBytes { buf in
            if let base = buf.baseAddress, buf.count > 0 {
                _ = memset_s(base, buf.count, 0, buf.count)
            }
        }
    }

    private static func key(_ password: String, _ salt: Data, _ rounds: Int) throws -> SymmetricKey {
        var out = [UInt8](repeating: 0, count: 32)
        defer { wipe(&out) }
        let status = salt.withUnsafeBytes { s in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count, s.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds), &out, out.count)
        }
        if status != kCCSuccess { throw SyncError("Não consegui preparar a senha.") }
        return SymmetricKey(data: out)
    }

    /// O estado sem embaralhar, para guardar no próprio aparelho.
    public static func encodeLocal(_ s: SyncState, today: String) throws -> Data {
        try JSONEncoder().encode(Payload(copy: Backup.encode(s.budget, today: today), times: s.times))
    }
    public static func decodeLocal(_ data: Data) throws -> SyncState {
        let p = try JSONDecoder().decode(Payload.self, from: data)
        return SyncState(budget: try Backup.load(p.copy), times: p.times)
    }

    public static func seal(_ s: SyncState, password: String, today: String) throws -> Data {
        var salt = Data(count: saltLength)
        let ok = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, saltLength, $0.baseAddress!) }
        if ok != errSecSuccess { throw SyncError("Não consegui preparar a senha.") }
        let box = try AES.GCM.seal(try encodeLocal(s, today: today), using: try key(password, salt, rounds))
        return try JSONEncoder().encode(Envelope(salt: salt, rounds: rounds, data: box.combined!))
    }

    public static func open(_ data: Data, password: String) throws -> SyncState {
        if data.count > Backup.maxBytes { throw SyncError("O arquivo da nuvem é grande demais. Nada foi mudado.") }
        guard let e = try? JSONDecoder().decode(Envelope.self, from: data), e.app == "alexmoney-sync" else { throw SyncError("O arquivo da nuvem não é do Alexmoney.") }
        if e.v != 1 { throw SyncError("A nuvem foi gravada por uma versão mais nova do app. Atualize este aparelho.") }
        if e.salt.count != saltLength || e.rounds < minRounds || e.rounds > maxRounds { throw SyncError("O arquivo da nuvem está estranho. Nada foi mudado.") }
        let plain: Data
        do { plain = try AES.GCM.open(try AES.GCM.SealedBox(combined: e.data), using: try key(password, e.salt, e.rounds)) }
        catch { throw SyncError("A senha não abre o arquivo da nuvem. Use a mesma nos dois aparelhos.") }
        return try decodeLocal(plain)
    }

    static func sealAsync(_ s: SyncState, password: String, today: String) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            try seal(s, password: password, today: today)
        }.value
    }

    static func openAsync(_ data: Data, password: String) async throws -> SyncState {
        try await Task.detached(priority: .userInitiated) {
            try open(data, password: password)
        }.value
    }
}

private final class RedirectGuardDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        let original = task.originalRequest?.url
        let target = request.url
        let sameHost = original?.host != nil && original?.host?.lowercased() == target?.host?.lowercased()
        let sameScheme = original?.scheme != nil && original?.scheme?.lowercased() == target?.scheme?.lowercased()
        if sameHost && sameScheme {
            completionHandler(request)
        } else {
            task.cancel()
            completionHandler(nil)
        }
    }
}

/// O mínimo da API do GitHub: conferir o repositório, ler o arquivo e gravar sem passar por cima.
public struct SyncGitHub: Sendable {
    public struct Stale: Error {}
    static let path = "alexmoney.sync"
    private static let redirectDelegate = RedirectGuardDelegate()
    static func makeSession(configuration: URLSessionConfiguration = .ephemeral) -> URLSession {
        URLSession(configuration: configuration, delegate: redirectDelegate, delegateQueue: nil)
    }
    static let defaultSession: URLSession = makeSession()

    public var config: SyncConfig
    public var api: URL
    var session: URLSession

    public init(config: SyncConfig, api: URL = URL(string: "https://api.github.com")!) {
        self.config = config
        self.api = api
        self.session = Self.defaultSession
    }

    init(config: SyncConfig, api: URL = URL(string: "https://api.github.com")!, session: URLSession) {
        self.config = config
        self.api = api
        self.session = session
    }

    static func isAllowedAPI(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(), !host.isEmpty else {
            return false
        }
        if scheme == "https" { return true }
        if scheme == "http" && (host == "localhost" || host == "127.0.0.1") { return true }
        return false
    }

    static func isValidSHA(_ sha: String) -> Bool {
        guard sha.utf8.count == 40 || sha.utf8.count == 64 else { return false }
        return sha.utf8.allSatisfy { b in
            (b >= 48 && b <= 57) || (b >= 65 && b <= 70) || (b >= 97 && b <= 102)
        }
    }

    private func call(_ method: String, _ tail: String, accept: String = "application/vnd.github+json", body: Data? = nil) async throws -> (Int, Data) {
        guard Self.isAllowedAPI(api) else {
            throw SyncError("Endereço do GitHub inválido. Use uma conexão segura (HTTPS).")
        }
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
        do { (data, response) = try await session.data(for: r) }
        catch is CancellationError { throw CancellationError() }
        catch let error as URLError where error.code == .cancelled && Task.isCancelled { throw CancellationError() }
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
        struct Info: Decodable { var sha: String; var size: Int? }
        let (status, data) = try await call("GET", "contents/\(Self.path)", accept: "application/vnd.github.object+json")
        if status == 404 { return nil }
        if status != 200 { throw SyncError("Não consegui ler a nuvem (\(status)).") }
        let info = try JSONDecoder().decode(Info.self, from: data)
        guard Self.isValidSHA(info.sha) else { throw SyncError("O arquivo da nuvem está estranho. Nada foi mudado.") }
        if let size = info.size, size > Backup.maxBytes { throw SyncError("O arquivo da nuvem é grande demais. Nada foi mudado.") }
        let blob = try await call("GET", "git/blobs/\(info.sha)", accept: "application/vnd.github.raw+json")
        if blob.0 != 200 { throw SyncError("Não consegui baixar a nuvem (\(blob.0)).") }
        if blob.1.count > Backup.maxBytes { throw SyncError("O arquivo da nuvem é grande demais. Nada foi mudado.") }
        return (blob.1, info.sha)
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
        let cloud = try await SyncFile.openAsync(found.data, password: remote.config.password)
        return try SyncMerge.plan(base: base, local: local, remote: cloud, version: found.version)
    }

    /// Grava na nuvem. Devolve falso quando ela mudou no meio do caminho: é preciso preparar de novo.
    public func upload(_ plan: SyncPlan, today: String) async throws -> Bool {
        // Confere que o resultado abre antes de ele ir para qualquer lugar.
        _ = try Backup.load(Backup.encode(plan.merged.budget, today: today))
        if !plan.needsUpload { return true }
        let data = try await SyncFile.sealAsync(plan.merged, password: remote.config.password, today: today)
        try await remote.check()
        do { try await remote.put(data, version: plan.version) } catch is SyncGitHub.Stale { return false }
        return true
    }
}
#endif
