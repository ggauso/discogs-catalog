import AuthenticationServices
import Security
import XCTest

final class DiscogsOAuthTests: XCTestCase {
    func testKeychainReadDistinguishesMissingFromFailure() throws {
        let missing = DiscogsKeychain(copyItem: { _ in (errSecItemNotFound, nil) })
        XCTAssertNil(try missing.load())
        let failure = DiscogsKeychain(copyItem: { _ in (errSecInteractionNotAllowed, nil) })
        XCTAssertThrowsError(try failure.load()) { error in
            XCTAssertEqual((error as NSError).domain, NSOSStatusErrorDomain)
            XCTAssertEqual((error as NSError).code, Int(errSecInteractionNotAllowed))
        }
        let corrupt = DiscogsKeychain(copyItem: { _ in (errSecSuccess, Data("invalid".utf8) as CFData) })
        XCTAssertThrowsError(try corrupt.load())
    }
    func testKeychainRemovalReportsFailuresAndAcceptsMissingItem() throws {
        let failure = DiscogsKeychain(deleteItem: { _ in errSecInteractionNotAllowed })
        XCTAssertThrowsError(try failure.remove()) { error in
            XCTAssertEqual((error as NSError).domain, NSOSStatusErrorDomain)
            XCTAssertEqual((error as NSError).code, Int(errSecInteractionNotAllowed))
        }
        let missing = DiscogsKeychain(deleteItem: { _ in errSecItemNotFound })
        XCTAssertNoThrow(try missing.remove())
    }
    func testAuthenticationCancellationIsNotANetworkFailure() {
        let cancelled = NSError(domain: ASWebAuthenticationSessionErrorDomain,
                                code: ASWebAuthenticationSessionError.canceledLogin.rawValue)
        XCTAssertTrue(DiscogsOAuth.isCancelled(cancelled))
        XCTAssertFalse(DiscogsOAuth.isCancelled(URLError(.notConnectedToInternet)))
        let presentationError = NSError(domain: ASWebAuthenticationSessionErrorDomain,
                                        code: ASWebAuthenticationSessionError.presentationContextInvalid.rawValue)
        XCTAssertFalse(DiscogsOAuth.isCancelled(presentationError))
    }

    func testOAuthSignatureMatchesReferenceExample() {
        let oauth = DiscogsOAuth(consumerKey: "dpf43f3p2l4k3l03",
                                 consumerSecret: "kd94hf93k423kf44")
        let token = DiscogsCredentials(token: "nnch734d00sl2jdk", secret: "pfkkdhi9sl3r4s00")
        let url = URL(string: "http://photos.example.net/photos?file=vacation.jpg&size=original")!
        let authorization = oauth.authorization(method: "GET", url: url, token: token,
                                                nonce: "kllo9940pd9333jh", timestamp: "1191242096")
        XCTAssertTrue(authorization.contains("oauth_signature=\"tR3%2BTy81lMeYAr%2FFid0kMTYa%2FWM%3D\""))
    }

    func testCallbackMustMatchTheRequestToken() throws {
        let oauth = DiscogsOAuth(consumerKey: "key", consumerSecret: "secret")
        let token = DiscogsCredentials(token: "expected", secret: "secret")
        let callback = URL(string: "vinilea1://discogs-callback?oauth_token=expected&oauth_verifier=verified")!
        XCTAssertEqual(try oauth.verifier(from: callback, requestToken: token), "verified")

        let wrongToken = URL(string: "vinilea1://discogs-callback?oauth_token=other&oauth_verifier=verified")!
        let wrongHost = URL(string: "vinilea1://other?oauth_token=expected&oauth_verifier=verified")!
        let duplicate = URL(string: "vinilea1://discogs-callback?oauth_token=expected&oauth_verifier=one&oauth_verifier=two")!
        XCTAssertThrowsError(try oauth.verifier(from: wrongToken, requestToken: token))
        XCTAssertThrowsError(try oauth.verifier(from: wrongHost, requestToken: token))
        XCTAssertThrowsError(try oauth.verifier(from: duplicate, requestToken: token))
    }
}

private final class DiscogsStubProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (Int, Data))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (status, data) = try Self.handler!(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

final class DiscogsSearchClientTests: XCTestCase {
    private func client() -> DiscogsClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DiscogsStubProtocol.self]
        return DiscogsClient(authorization: "test", session: URLSession(configuration: configuration))
    }

    func testProfileUsesAccountEndpointAndAcceptsMissingAvatar() async throws {
        DiscogsStubProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.path, "/users/collector")
            return (200, Data(#"{"id":42,"username":"collector"}"#.utf8))
        }
        let profile = try await client().profile(username: "collector")
        XCTAssertEqual(profile.id, 42)
        XCTAssertEqual(profile.username, "collector")
        XCTAssertNil(profile.avatar_url)
    }

    func testRemovalTargetsOneCopyAndAcceptsEmptyDiscogsResponse() async throws {
        var paths: [String] = []
        DiscogsStubProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "DELETE")
            paths.append(request.url!.path)
            return (204, Data())
        }
        let client = client()
        try await client.removeCopy(username: "collector", folderID: 7, releaseID: 42, instanceID: 102)
        try await client.removeWant(username: "collector", releaseID: 42)
        XCTAssertEqual(paths, ["/users/collector/collection/folders/7/releases/42/instances/102", "/users/collector/wants/42"])
    }

    func testRemovalFailureIsReported() async throws {
        DiscogsStubProtocol.handler = { _ in (503, Data()) }
        do {
            try await client().removeWant(username: "collector", releaseID: 42)
            XCTFail("A failed removal must not be treated as successful")
        } catch DiscogsClient.Failure.http(let status, _) {
            XCTAssertEqual(status, 503)
        }
    }

    func testSearchAndVersionsPreserveEditionDifferencesAndPage() async throws {
        DiscogsStubProtocol.handler = { request in
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
            XCTAssertEqual(components.queryItems?.first(where: { $0.name == "page" })?.value, "2")
            if request.url!.path == "/database/search" {
                return (200, Data(#"{"pagination":{"page":2,"pages":3,"items":101},"results":[{"id":42,"type":"release","title":"Kenny Burrell - Midnight Blue","master_id":7,"year":"1963","country":"US","format":["Vinyl","LP","Mono"],"label":["Blue Note"],"catno":"BLP 4123"}]}"#.utf8))
            }
            XCTAssertEqual(request.url!.path, "/masters/7/versions")
            return (200, Data(#"{"pagination":{"page":2,"pages":3,"items":101},"versions":[{"id":43,"title":"Midnight Blue","format":"LP, Stereo","major_formats":["Vinyl"],"label":"Blue Note","catno":"BST 84123","country":"US","released":"1963"},{"id":44,"title":"Midnight Blue","format":"Album","major_formats":["CD"],"catno":"CD 169"},{"id":45,"format":"CD, Album","major_formats":["CD"]}]}"#.utf8))
        }
        let search = try await client().search("Midnight Blue", page: 2)
        XCTAssertEqual(search.pagination?.pages, 3)
        XCTAssertEqual(search.results.first?.catno, "BLP 4123")
        XCTAssertEqual(search.results.first?.country, "US")
        let versions = try await client().versions(masterID: 7, page: 2)
        XCTAssertEqual(versions.versions.first?.catno, "BST 84123")
        XCTAssertEqual(versions.versions.first?.format, "LP, Stereo")
        XCTAssertEqual(versions.versions.first?.displayFormat, "Vinyl, LP, Stereo")
        XCTAssertEqual(versions.versions[1].displayFormat, "CD, Album")
        XCTAssertEqual(versions.versions[2].displayFormat, "CD, Album")
    }

    func testCollectionAndWishlistWritesUseCorrectDestinations() async throws {
        DiscogsStubProtocol.handler = { request in
            if request.httpMethod == "POST" {
                XCTAssertEqual(request.url?.path, "/users/listener/collection/folders/1/releases/42")
                return (201, Data(#"{"instance_id":12345}"#.utf8))
            }
            XCTAssertEqual(request.httpMethod, "PUT")
            XCTAssertEqual(request.url?.path, "/users/listener/wants/42")
            return (201, Data(#"{}"#.utf8))
        }
        let added = try await client().addCopy(username: "listener", folderID: 1, releaseID: 42)
        XCTAssertEqual(added.instance_id, 12345)
        _ = try await client().addWant(username: "listener", releaseID: 42)
    }

    func testReleaseProvidesEditionSpecificMetadata() async throws {
        DiscogsStubProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/releases/43")
            return (200, Data(#"{"id":43,"master_id":7,"title":"Midnight Blue","artists":[{"name":"Kenny Burrell"}],"year":1966,"country":"US","formats":[{"name":"Vinyl","descriptions":["LP","Stereo"]}],"labels":[{"name":"Blue Note","catno":"BST 84123"}],"images":[{"type":"primary","uri":"https://example.test/stereo.jpg"}],"tracklist":[{"position":"A1","title":"Chitlins Con Carne"}]}"#.utf8))
        }
        let release = try await client().release(id: 43)
        XCTAssertEqual(release.title, "Midnight Blue")
        XCTAssertEqual(release.artists?.first?.name, "Kenny Burrell")
        XCTAssertEqual(release.formats?.first?.descriptions, ["LP", "Stereo"])
        XCTAssertEqual(release.labels?.first?.catno, "BST 84123")
        XCTAssertEqual(release.images?.first?.uri, "https://example.test/stereo.jpg")
        XCTAssertEqual(release.tracklist?.first?.title, "Chitlins Con Carne")
    }
}

@MainActor
final class DiscogsCopyRecoveryTests: XCTestCase {
    func testRevocationPreservesAnUncertainWriteDuringReconciliation() async throws {
        let suite = "it.vinilea1.copy-recovery.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DiscogsStubProtocol.self]
        let client = DiscogsClient(authorization: "test", session: URLSession(configuration: configuration))
        let recovery = DiscogsCopyRecovery(defaults: defaults)
        DiscogsStubProtocol.handler = { _ in (401, Data("{}".utf8)) }
        let initial = await recovery.add(client: client, username: "listener", account: 1, releaseID: 42, folderID: 1, maySubmit: { true })
        guard case .revoked = initial else { return XCTFail("A revoked session must be reported") }
        XCTAssertFalse(recovery.hasPending(account: 1, releaseID: 42))
        DiscogsStubProtocol.handler = { request in
            if request.httpMethod == "POST" { return (401, Data("{}".utf8)) }
            return (200, Data(#"{"pagination":{"page":1,"pages":1,"items":0},"releases":[]}"#.utf8))
        }
        let rejected = await recovery.add(client: client, username: "listener", account: 1, releaseID: 42, folderID: 1, maySubmit: { true })
        guard case .revoked = rejected else { return XCTFail("A rejected write must report revocation") }
        XCTAssertFalse(recovery.hasPending(account: 1, releaseID: 42))
        defaults.set([11], forKey: "collection.pending.1.42")
        DiscogsStubProtocol.handler = { _ in (401, Data("{}".utf8)) }
        let checked = await recovery.reconcile(client: client, username: "listener", account: 1, releaseID: 42)
        guard case .revoked = checked else { return XCTFail("A revoked session must be reported") }
        XCTAssertTrue(recovery.hasPending(account: 1, releaseID: 42))
    }

    func testTimeoutRetainsSnapshotAcrossRestartAndNeverResendsAutomatically() async throws {
        let suite = "it.vinilea1.copy-recovery.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DiscogsStubProtocol.self]
        let client = DiscogsClient(authorization: "test", session: URLSession(configuration: configuration))
        var postCount = 0
        var serverHasNewCopy = false
        DiscogsStubProtocol.handler = { request in
            if request.httpMethod == "POST" {
                postCount += 1
                serverHasNewCopy = true
                throw URLError(.timedOut)
            }
            let page = Int(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!.first(where: { $0.name == "page" })!.value!)!
            let ids = page == 1 ? [11] : (serverHasNewCopy ? [12, 13] : [12])
            let items = ids.map { ["id": 42, "instance_id": $0, "basic_information": ["title": "Midnight Blue"]] as [String: Any] }
            let data = try JSONSerialization.data(withJSONObject: ["pagination": ["page": page, "pages": 2, "items": serverHasNewCopy ? 3 : 2], "releases": items])
            return (200, data)
        }
        let first = DiscogsCopyRecovery(defaults: defaults)
        let outcome = await first.add(client: client, username: "listener", account: 1, releaseID: 42, folderID: 1, maySubmit: { true })
        guard case .uncertain = outcome else { return XCTFail("A timeout must remain uncertain") }
        XCTAssertTrue(first.hasPending(account: 1, releaseID: 42))
        XCTAssertFalse(first.hasPending(account: 2, releaseID: 42))
        let reopened = DiscogsCopyRecovery(defaults: defaults)
        let retry = await reopened.add(client: client, username: "listener", account: 1, releaseID: 42, folderID: 1, maySubmit: { true })
        guard case .uncertain = retry else { return XCTFail("Pending write must prevent a second POST") }
        XCTAssertEqual(postCount, 1)
        let checked = await reopened.reconcile(client: client, username: "listener", account: 1, releaseID: 42)
        guard case .found(let id) = checked else { return XCTFail("Expected exactly one new instance") }
        XCTAssertEqual(id, 13)
        XCTAssertTrue(reopened.hasPending(account: 1, releaseID: 42), "The user must confirm the identified copy")
        reopened.confirm(account: 1, releaseID: 42, instanceID: id)
        XCTAssertFalse(reopened.hasPending(account: 1, releaseID: 42))
        XCTAssertEqual(defaults.integer(forKey: "collection.added.1.42"), 13)
        XCTAssertEqual(postCount, 1)
    }

    func testAmbiguousRecoveryDoesNotClearPendingOrResend() async throws {
        let suite = "it.vinilea1.copy-recovery.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set([11], forKey: "collection.pending.1.42")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DiscogsStubProtocol.self]
        let client = DiscogsClient(authorization: "test", session: URLSession(configuration: configuration))
        DiscogsStubProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "GET")
            return (200, Data(#"{"pagination":{"page":1,"pages":1,"items":3},"releases":[{"id":42,"instance_id":11,"basic_information":{"title":"Midnight Blue"}},{"id":42,"instance_id":12,"basic_information":{"title":"Midnight Blue"}},{"id":42,"instance_id":13,"basic_information":{"title":"Midnight Blue"}}]}"#.utf8))
        }
        let recovery = DiscogsCopyRecovery(defaults: defaults)
        let result = await recovery.reconcile(client: client, username: "listener", account: 1, releaseID: 42)
        guard case .uncertain = result else { return XCTFail("Two new instances are ambiguous") }
        XCTAssertTrue(recovery.hasPending(account: 1, releaseID: 42))
    }
}
