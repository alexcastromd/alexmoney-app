// Testes de segurança de transporte, criptografia e validação para SyncGitHub, SyncFile e SyncController.
#if canImport(CryptoKit) && canImport(CommonCrypto) && canImport(Security)
import Foundation
import XCTest
@testable import AlexmoneyCore

private func makeSampleState() -> SyncState {
    var budget = Budget()
    budget.accounts["cc"] = Account(id: "cc", name: "Conta", type: .cash)
    budget.cats["mer"] = Pot(id: "mer", name: "Mercado")
    budget.put(Tx(id: "t1", kind: .start, acc: "cc", v: 100_000, date: "2026-01-01"))
    budget.put(Tx(id: "t2", kind: .expense, acc: "cc", cat: "mer", v: 12_500, date: "2026-01-05", desc: "Feira"))
    return SyncState(budget: budget, times: ["tx|t2": "2026-01-05T10:00:00Z"])
}

private enum MockHTTPResult {
    case response(statusCode: Int, data: Data, headers: [String: String] = [:])
    case redirect(statusCode: Int, location: URL)
}

private final class MockTransportStore: @unchecked Sendable {
    private let lock = NSLock()
    private var _handler: ((URLRequest) throws -> MockHTTPResult)?
    private var _requests: [URLRequest] = []

    func reset(handler: ((URLRequest) throws -> MockHTTPResult)? = nil) {
        lock.lock()
        _handler = handler
        _requests = []
        lock.unlock()
    }

    func recordAndHandle(_ request: URLRequest) throws -> MockHTTPResult {
        lock.lock()
        _requests.append(request)
        let h = _handler
        lock.unlock()
        guard let h else { throw URLError(.badServerResponse) }
        return try h(request)
    }

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return _requests
    }
}

private final class MockSyncURLProtocol: URLProtocol {
    static let store = MockTransportStore()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            let result = try Self.store.recordAndHandle(request)
            switch result {
            case let .response(statusCode, data, headers):
                guard let url = request.url,
                      let response = HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: "HTTP/1.1", headerFields: headers) else {
                    client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                    return
                }
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            case let .redirect(statusCode, location):
                guard let url = request.url,
                      let response = HTTPURLResponse(
                        url: url,
                        statusCode: statusCode,
                        httpVersion: "HTTP/1.1",
                        headerFields: ["Location": location.absoluteString]
                      ) else {
                    client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                    return
                }
                var redirected = URLRequest(url: location)
                redirected.httpMethod = request.httpMethod
                if let auth = request.value(forHTTPHeaderField: "Authorization") {
                    redirected.setValue(auth, forHTTPHeaderField: "Authorization")
                }
                client?.urlProtocol(self, wasRedirectedTo: redirected, redirectResponse: response)
            }
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private func makeMockSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [MockSyncURLProtocol.self]
    return SyncGitHub.makeSession(configuration: config)
}

final class SyncFileTests: XCTestCase {
    private struct TestEnvelope: Codable {
        var app: String
        var v: Int
        var salt: Data
        var rounds: Int
        var data: Data
    }

    func testSealAndOpenRoundTripPreservesV1Schema() throws {
        let state = makeSampleState()
        let sealed = try SyncFile.seal(state, password: "senha-segura-123", today: "2026-01-10")

        let env = try JSONDecoder().decode(TestEnvelope.self, from: sealed)
        XCTAssertEqual(env.app, "alexmoney-sync")
        XCTAssertEqual(env.v, 1)
        XCTAssertEqual(env.salt.count, 16)
        XCTAssertEqual(env.rounds, 600_000)
        XCTAssertFalse(env.data.isEmpty)

        let opened = try SyncFile.open(sealed, password: "senha-segura-123")
        XCTAssertEqual(opened.budget.tx, state.budget.tx)
        XCTAssertEqual(opened.times, state.times)
    }

    func testOpenRejectsOversizedPayload() {
        let oversized = Data(count: Backup.maxBytes + 1)
        XCTAssertThrowsError(try SyncFile.open(oversized, password: "senha-segura-123")) { error in
            XCTAssertTrue(error is SyncError)
        }
    }

    func testOpenRejectsInvalidSaltLengths() throws {
        let state = makeSampleState()
        let sealed = try SyncFile.seal(state, password: "senha-segura-123", today: "2026-01-10")
        let valid = try JSONDecoder().decode(TestEnvelope.self, from: sealed)

        for badLength in [0, 8, 15, 17, 32] {
            var bad = valid
            bad.salt = Data(repeating: 0xAA, count: badLength)
            let encoded = try JSONEncoder().encode(bad)
            XCTAssertThrowsError(try SyncFile.open(encoded, password: "senha-segura-123"), "Expected rejection for salt length \(badLength)") { error in
                XCTAssertTrue(error is SyncError)
            }
        }
    }

    func testOpenRejectsRoundsOutOfBounds() throws {
        let state = makeSampleState()
        let sealed = try SyncFile.seal(state, password: "senha-segura-123", today: "2026-01-10")
        let valid = try JSONDecoder().decode(TestEnvelope.self, from: sealed)

        for badRounds in [0, 100_000, 599_999, 1_000_001, 5_000_000] {
            var bad = valid
            bad.rounds = badRounds
            let encoded = try JSONEncoder().encode(bad)
            XCTAssertThrowsError(try SyncFile.open(encoded, password: "senha-segura-123"), "Expected rejection for rounds \(badRounds)") { error in
                XCTAssertTrue(error is SyncError)
            }
        }
    }

    func testOpenRejectsWrongPasswordAndFutureVersion() throws {
        let state = makeSampleState()
        let sealed = try SyncFile.seal(state, password: "senha-segura-123", today: "2026-01-10")

        XCTAssertThrowsError(try SyncFile.open(sealed, password: "outra-senha-999")) { error in
            XCTAssertTrue(error is SyncError)
        }

        var future = try JSONDecoder().decode(TestEnvelope.self, from: sealed)
        future.v = 2
        let encoded = try JSONEncoder().encode(future)
        XCTAssertThrowsError(try SyncFile.open(encoded, password: "senha-segura-123")) { error in
            XCTAssertTrue(error is SyncError)
        }
    }

    func testWipeZeroesDerivedKeyBuffer() {
        var keyBytes = [UInt8](repeating: 0xAB, count: 32)
        SyncFile.wipe(&keyBytes)
        XCTAssertEqual(keyBytes, [UInt8](repeating: 0, count: 32))
    }

    @MainActor
    func testSealAsyncAndOpenAsyncExecuteOffMainActor() async throws {
        let state = makeSampleState()
        let sealed = try await SyncFile.sealAsync(state, password: "senha-segura-123", today: "2026-01-10")
        let opened = try await SyncFile.openAsync(sealed, password: "senha-segura-123")
        XCTAssertEqual(opened.budget.tx, state.budget.tx)
    }
}

final class SyncGitHubTests: XCTestCase {
    private var session: URLSession!

    override func setUp() {
        super.setUp()
        MockSyncURLProtocol.store.reset()
        session = makeMockSession()
    }

    override func tearDown() {
        session.invalidateAndCancel()
        session = nil
        MockSyncURLProtocol.store.reset()
        super.tearDown()
    }

    func testDefaultSessionIsEphemeral() {
        XCTAssertNil(SyncGitHub.defaultSession.configuration.urlCache)
    }

    func testAPIURLSchemeValidation() async {
        XCTAssertTrue(SyncGitHub.isAllowedAPI(URL(string: "https://api.github.com")!))
        XCTAssertTrue(SyncGitHub.isAllowedAPI(URL(string: "http://localhost:8080")!))
        XCTAssertTrue(SyncGitHub.isAllowedAPI(URL(string: "http://127.0.0.1:8080")!))
        XCTAssertFalse(SyncGitHub.isAllowedAPI(URL(string: "http://api.github.com")!))
        XCTAssertFalse(SyncGitHub.isAllowedAPI(URL(string: "http://example.com")!))
        XCTAssertFalse(SyncGitHub.isAllowedAPI(URL(string: "http://localhost.evil.com")!))
        XCTAssertFalse(SyncGitHub.isAllowedAPI(URL(string: "ftp://api.github.com")!))
        XCTAssertFalse(SyncGitHub.isAllowedAPI(URL(string: "file:///tmp/repo")!))

        let config = SyncConfig(repo: "owner/repo", token: "secret-token", password: "senha-segura-123")
        let remote = SyncGitHub(config: config, api: URL(string: "http://api.github.com")!, session: session)
        do {
            try await remote.check()
            XCTFail("Expected non-HTTPS remote API to throw SyncError")
        } catch {
            XCTAssertTrue(error is SyncError)
            XCTAssertTrue(MockSyncURLProtocol.store.requests.isEmpty)
        }
    }

    func testLocalhostHTTPAllowedInTests() async throws {
        MockSyncURLProtocol.store.reset { _ in
            .response(statusCode: 200, data: Data(#"{"private":true}"#.utf8))
        }
        let config = SyncConfig(repo: "owner/repo", token: "secret-token", password: "senha-segura-123")
        let remote = SyncGitHub(config: config, api: URL(string: "http://127.0.0.1:8080")!, session: session)
        try await remote.check()
        XCTAssertEqual(MockSyncURLProtocol.store.requests.count, 1)
    }

    func testFetchRejectsInvalidSHAsBeforeBlobRequest() async {
        let invalidSHAs = [
            "",
            "../other/path/0123456789abcdef0123456789",
            "0123456789abcdef0123456789abcdef0123456.",
            "0123456789abcdef0123456789abcdef0123456 ",
            String(repeating: "g", count: 40),
            String(repeating: "a", count: 39),
            String(repeating: "a", count: 41),
            String(repeating: "a", count: 63),
            String(repeating: "a", count: 65),
            "0123456789abcdef0123/56789abcdef01234567",
        ]

        let config = SyncConfig(repo: "owner/repo", token: "secret-token", password: "senha-segura-123")
        let remote = SyncGitHub(config: config, api: URL(string: "https://api.github.com")!, session: session)

        for badSHA in invalidSHAs {
            XCTAssertFalse(SyncGitHub.isValidSHA(badSHA), "Expected SHA to be invalid: \(badSHA)")
            MockSyncURLProtocol.store.reset { request in
                if request.url?.path.contains("/contents/") == true {
                    let json = try JSONEncoder().encode(["sha": badSHA])
                    return .response(statusCode: 200, data: json)
                }
                XCTFail("Blob endpoint must not be requested for invalid SHA: \(badSHA)")
                return .response(statusCode: 500, data: Data())
            }

            do {
                _ = try await remote.fetch()
                XCTFail("Expected fetch() to throw SyncError for invalid SHA: \(badSHA)")
            } catch {
                XCTAssertTrue(error is SyncError)
                XCTAssertEqual(MockSyncURLProtocol.store.requests.count, 1)
            }
        }
    }

    func testFetchAccepts40And64HexSHAs() async throws {
        let validSHAs = [
            String(repeating: "a", count: 40),
            "0123456789abcdefABCDEF0123456789abcdef0123456789abcdef0123456789",
        ]
        let config = SyncConfig(repo: "owner/repo", token: "secret-token", password: "senha-segura-123")
        let remote = SyncGitHub(config: config, api: URL(string: "https://api.github.com")!, session: session)

        for sha in validSHAs {
            XCTAssertTrue(SyncGitHub.isValidSHA(sha))
            MockSyncURLProtocol.store.reset { request in
                if request.url?.path.contains("/contents/") == true {
                    let json = try JSONEncoder().encode(["sha": sha])
                    return .response(statusCode: 200, data: json)
                }
                return .response(statusCode: 200, data: Data("blob-payload".utf8))
            }
            let found = try await remote.fetch()
            XCTAssertEqual(found?.version, sha)
            XCTAssertEqual(found?.data, Data("blob-payload".utf8))
        }
    }

    func testFetchRejectsOversizedBlob() async {
        let validSHA = String(repeating: "b", count: 40)
        MockSyncURLProtocol.store.reset { request in
            if request.url?.path.contains("/contents/") == true {
                let json = Data(#"{"sha":"\#(validSHA)"}"#.utf8)
                return .response(statusCode: 200, data: json)
            }
            return .response(statusCode: 200, data: Data(count: Backup.maxBytes + 1))
        }

        let config = SyncConfig(repo: "owner/repo", token: "secret-token", password: "senha-segura-123")
        let remote = SyncGitHub(config: config, api: URL(string: "https://api.github.com")!, session: session)

        do {
            _ = try await remote.fetch()
            XCTFail("Expected fetch() to reject oversized blob")
        } catch {
            XCTAssertTrue(error is SyncError)
        }
    }

    func testCrossHostRedirectIsCancelledWithoutForwardingToken() async {
        MockSyncURLProtocol.store.reset { request in
            if request.url?.host == "api.github.com" {
                return .redirect(statusCode: 302, location: URL(string: "https://evil.example/steal")!)
            }
            XCTFail("Cross-host redirect target must never be requested: \(request.url?.absoluteString ?? "")")
            return .response(statusCode: 200, data: Data(#"{"private":true}"#.utf8))
        }

        let config = SyncConfig(repo: "owner/repo", token: "secret-token", password: "senha-segura-123")
        let remote = SyncGitHub(config: config, api: URL(string: "https://api.github.com")!, session: session)

        do {
            try await remote.check()
            XCTFail("Expected cross-host redirect to fail")
        } catch {
            XCTAssertTrue(error is SyncError)
            XCTAssertEqual(MockSyncURLProtocol.store.requests.count, 1)
            XCTAssertEqual(MockSyncURLProtocol.store.requests.first?.url?.host, "api.github.com")
        }
    }

    func testSchemeDowngradeRedirectIsCancelled() async {
        MockSyncURLProtocol.store.reset { request in
            if request.url?.scheme == "https" {
                return .redirect(statusCode: 301, location: URL(string: "http://api.github.com/repos/owner/repo")!)
            }
            XCTFail("Scheme-downgraded redirect target must never be requested")
            return .response(statusCode: 200, data: Data(#"{"private":true}"#.utf8))
        }

        let config = SyncConfig(repo: "owner/repo", token: "secret-token", password: "senha-segura-123")
        let remote = SyncGitHub(config: config, api: URL(string: "https://api.github.com")!, session: session)

        do {
            try await remote.check()
            XCTFail("Expected scheme downgrade redirect to fail")
        } catch {
            XCTAssertTrue(error is SyncError)
            XCTAssertEqual(MockSyncURLProtocol.store.requests.count, 1)
        }
    }

    func testSameHostAndSchemeRedirectIsAllowed() async throws {
        MockSyncURLProtocol.store.reset { request in
            if request.url?.path == "/repos/owner/repo" {
                return .redirect(statusCode: 307, location: URL(string: "https://api.github.com/repositories/123")!)
            }
            return .response(statusCode: 200, data: Data(#"{"private":true}"#.utf8))
        }

        let config = SyncConfig(repo: "owner/repo", token: "secret-token", password: "senha-segura-123")
        let remote = SyncGitHub(config: config, api: URL(string: "https://api.github.com")!, session: session)
        try await remote.check()
        XCTAssertEqual(MockSyncURLProtocol.store.requests.count, 2)
    }

    func testSessionUploadAbortsIfRepositoryBecamePublic() async throws {
        MockSyncURLProtocol.store.reset { request in
            if request.httpMethod == "GET" && request.url?.path == "/repos/owner/repo" {
                return .response(statusCode: 200, data: Data(#"{"private":false}"#.utf8))
            }
            if request.httpMethod == "PUT" {
                XCTFail("PUT must not be called when repository is public")
            }
            return .response(statusCode: 500, data: Data())
        }

        let state = makeSampleState()
        let plan = try SyncMerge.plan(base: nil, local: state, remote: nil, version: nil)
        let config = SyncConfig(repo: "owner/repo", token: "secret-token", password: "senha-segura-123")
        let syncSession = SyncSession(remote: SyncGitHub(config: config, api: URL(string: "https://api.github.com")!, session: session))

        do {
            _ = try await syncSession.upload(plan, today: "2026-01-10")
            XCTFail("Expected upload() to throw when repository is public")
        } catch {
            XCTAssertTrue(error is SyncError)
            XCTAssertEqual(MockSyncURLProtocol.store.requests.map { $0.httpMethod }, ["GET"])
        }
    }

    func testSessionUploadChecksPrivacyRightBeforePut() async throws {
        MockSyncURLProtocol.store.reset { request in
            if request.httpMethod == "GET" && request.url?.path == "/repos/owner/repo" {
                return .response(statusCode: 200, data: Data(#"{"private":true}"#.utf8))
            }
            if request.httpMethod == "PUT" && request.url?.path.contains("/contents/") == true {
                return .response(statusCode: 201, data: Data("{}".utf8))
            }
            return .response(statusCode: 500, data: Data())
        }

        let state = makeSampleState()
        let plan = try SyncMerge.plan(base: nil, local: state, remote: nil, version: nil)
        let config = SyncConfig(repo: "owner/repo", token: "secret-token", password: "senha-segura-123")
        let syncSession = SyncSession(remote: SyncGitHub(config: config, api: URL(string: "https://api.github.com")!, session: session))

        let uploaded = try await syncSession.upload(plan, today: "2026-01-10")
        XCTAssertTrue(uploaded)
        XCTAssertEqual(MockSyncURLProtocol.store.requests.map { $0.httpMethod }, ["GET", "PUT"])
    }
}

#if canImport(Combine)
final class SyncControllerTests: XCTestCase {
    private var session: URLSession!

    override func setUp() {
        super.setUp()
        MockSyncURLProtocol.store.reset()
        session = makeMockSession()
    }

    override func tearDown() {
        session.invalidateAndCancel()
        session = nil
        MockSyncURLProtocol.store.reset()
        super.tearDown()
    }

    @MainActor
    func testConnectRejectsWhitespaceOnlyAndShortPasswords() async {
        let controller = SyncController(api: URL(string: "http://127.0.0.1:8080")!, session: session, store: false)
        let badPasswords = [
            "",
            "1234567",
            "        ",
            "\t\t\t\t\t\t\t\t",
            " \t\n \r\n \t ",
        ]

        for password in badPasswords {
            await controller.connect(SyncConfig(repo: "owner/repo", token: "secret-token", password: password))
            XCTAssertTrue(controller.failed, "Expected failure for password: \(password.debugDescription)")
            XCTAssertNil(controller.config)
            XCTAssertTrue(MockSyncURLProtocol.store.requests.isEmpty)
        }
    }

    @MainActor
    func testConnectDecryptsRemoteFileOffMainActor() async throws {
        let password = "senha-segura-123"
        let sealed = try SyncFile.seal(makeSampleState(), password: password, today: "2026-01-10")
        let validSHA = String(repeating: "c", count: 40)

        MockSyncURLProtocol.store.reset { request in
            let path = request.url?.path ?? ""
            if path == "/repos/owner/repo" {
                return .response(statusCode: 200, data: Data(#"{"private":true}"#.utf8))
            }
            if path.contains("/contents/") {
                return .response(statusCode: 200, data: Data(#"{"sha":"\#(validSHA)"}"#.utf8))
            }
            if path.contains("/git/blobs/") {
                return .response(statusCode: 200, data: sealed)
            }
            return .response(statusCode: 404, data: Data())
        }

        let controller = SyncController(api: URL(string: "http://127.0.0.1:8080")!, session: session, store: false)
        let config = SyncConfig(repo: "owner/repo", token: "secret-token", password: password)
        await controller.connect(config)

        XCTAssertFalse(controller.failed)
        XCTAssertEqual(controller.config, config)
    }
}
#endif
#endif
