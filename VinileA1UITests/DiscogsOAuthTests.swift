import AuthenticationServices
import XCTest

final class DiscogsOAuthTests: XCTestCase {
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
