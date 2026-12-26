import Foundation

/// A request as the router sees it, independent of the HTTP library.
struct Request: Sendable {
    var method: String
    /// The raw request target, including any query.
    var uri: String
    /// Header names lowercased.
    var headers: [String: String]
    var body = Data()

    var path: String { URLComponents(string: uri)?.path ?? uri }
}

struct Response: Sendable {
    var status = 200
    var contentType: String
    var body: Data
    var headers: [String: String] = [:]

    static func json(_ value: some Encodable, status: Int = 200) -> Response {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            return Response(
                status: status,
                contentType: "application/json; charset=utf-8",
                body: try encoder.encode(value),
            )
        } catch {
            return Response(
                status: 500,
                contentType: "text/plain; charset=utf-8",
                body: Data("cannot encode response: \(error)".utf8),
            )
        }
    }

    static func error(_ message: String, status: Int) -> Response {
        json(["error": message], status: status)
    }
}
