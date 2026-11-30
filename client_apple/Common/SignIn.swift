import AuthenticationServices
import CryptoKit
import Foundation
import QotKit

/// Which server to sign in to: qot's own, or any URL (a local one, say).
enum ServerChoice: String, CaseIterable, Identifiable {
    case production, staging, custom
    var id: Self { self }

    var label: String {
        switch self {
        case .production: "Production"
        case .staging: "Staging"
        case .custom: "Other"
        }
    }

    func url(custom: String) -> URL? {
        switch self {
        case .production: ServerLabel.productionURL
        case .staging: URL(string: "https://staging-api.quantumofthought.com")
        case .custom: URL(string: custom)
        }
    }
}

/// Sign in with Apple, the parts that aren't a view: the nonce (Apple gets
/// its SHA-256, the server the raw one) and what the server needs from
/// Apple's answer.
enum AppleSignIn {
    struct Token {
        let identityToken: String
        /// Lets the server revoke Sign in with Apple if the account is deleted.
        let authorizationCode: String?
    }

    static func randomNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func token(from authorization: ASAuthorization) -> Token? {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
            let data = credential.identityToken,
            let token = String(data: data, encoding: .utf8)
        else { return nil }
        return Token(
            identityToken: token,
            authorizationCode: credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) })
    }
}
