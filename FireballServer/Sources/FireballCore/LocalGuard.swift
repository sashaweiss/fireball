import Foundation

/// Keeps other sites from driving the unauthenticated, loopback-only server.
/// The Host check defeats DNS rebinding; the Origin and Sec-Fetch-Site checks
/// defeat cross-site requests, including from other ports on this machine.
enum LocalGuard {
    private static let loopbackHosts: Set<String> = ["127.0.0.1", "localhost", "::1"]

    /// The error to answer `request` with, or nil if it's allowed.
    static func denial(request: Request) -> Response? {
        let host = request.headers["host"] ?? ""
        guard hostIsLoopback(host) else {
            return .error("forbidden: non-local Host header", status: 403)
        }
        if
            let origin = request.headers["origin"],
            origin.lowercased() != "http://\(host.lowercased())"
        {
            return .error("forbidden: cross-origin request", status: 403)
        }
        switch request.headers["sec-fetch-site"] {
        case "cross-site",
             "same-site":
            return .error("forbidden: cross-site request", status: 403)
        default:
            return nil
        }
    }

    /// Whether `host`, as `host[:port]`, names a loopback address.
    static func hostIsLoopback(_ host: String) -> Bool {
        guard !host.contains("@") else { return false }
        let name: Substring
        if host.hasPrefix("[") {
            guard let close = host.firstIndex(of: "]") else { return false }
            name = host[host.index(after: host.startIndex)..<close]
        } else {
            name = host.prefix { $0 != ":" }
        }
        return loopbackHosts.contains(name.lowercased())
    }
}
