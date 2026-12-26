import Foundation

/// The web UI, by file name, compiled in from `public/`. A file added there
/// needs an entry here.
let uiFiles: [String: Data] = [
    "index.html": Data(PackageResources.index_html),
    "style.css": Data(PackageResources.style_css),
    "app.js": Data(PackageResources.app_js),
    "favicon.svg": Data(PackageResources.favicon_svg),
]

private let contentTypes = [
    "html": "text/html; charset=utf-8",
    "css": "text/css; charset=utf-8",
    "js": "text/javascript; charset=utf-8",
    "svg": "image/svg+xml",
]

struct Hello: Codable {
    /// The running server's version.
    let fireball: String
}

public struct Router: Sendable {
    private let version: String

    public init(version: String) {
        self.version = version
    }

    func handle(_ request: Request) async -> Response {
        if let denial = LocalGuard.denial(request: request) { return denial }
        switch (request.method, request.path) {
        case ("GET", "/api/hello"):
            return .json(Hello(fireball: version))
        case ("GET", "/"):
            return file(name: "index.html")
        case ("GET", let path):
            return file(name: String(path.dropFirst()))
        default:
            return .error("unsupported method", status: 405)
        }
    }

    private func file(name: String) -> Response {
        guard let body = uiFiles[name] else {
            return .error("not found", status: 404)
        }
        let fileExtension = (name as NSString).pathExtension
        return Response(
            contentType: contentTypes[fileExtension] ?? "application/octet-stream",
            body: body,
        )
    }
}
