import Foundation

/// Shared opt-out of server certificate validation for the radio links.
///
/// MRRC Modern generates a self-signed certificate on first start, which the
/// iOS trust store cannot validate. The app only talks to the radio server
/// host the operator configured, so every server-trust challenge is accepted
/// here (self-signed, expired, or hostname-mismatched certificates included).
/// This removes TLS man-in-the-middle protection; restore system validation
/// by removing the `InsecureTLS` calls from `WebSocketConnection` and
/// `RadioViewModel`.
enum InsecureTLS {
    static func acceptAnyServerTrust(
        _ challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}

/// Delegate for `URLSession.insecureRadio` (HTTP login / reconnect).
final class InsecureTLSDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate {
    static let shared = InsecureTLSDelegate()

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        InsecureTLS.acceptAnyServerTrust(challenge, completionHandler: completionHandler)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        InsecureTLS.acceptAnyServerTrust(challenge, completionHandler: completionHandler)
    }
}

extension URLSession {
    /// Login / reconnect session that skips server certificate validation.
    static let insecureRadio: URLSession = {
        URLSession(configuration: .default,
                   delegate: InsecureTLSDelegate.shared,
                   delegateQueue: nil)
    }()
}
