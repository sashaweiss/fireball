import Foundation
import Testing
@testable import FireballCore

struct RouterTests {
    private let directory: TemporaryDirectory
    private let router: Router

    init() throws {
        directory = try TemporaryDirectory()
        router = Router(version: "9.9.9", directory: directory.url)
    }

    private func handle(
        method: String = "GET",
        uri: String,
        host: String = "127.0.0.1:4634",
        origin: String? = nil,
        fetchSite: String? = nil,
    ) async -> Response {
        var headers = ["host": host]
        headers["origin"] = origin
        headers["sec-fetch-site"] = fetchSite
        return await router.handle(Request(method: method, uri: uri, headers: headers))
    }

    @Test
    func servesUI() async {
        let page = await handle(uri: "/?x=1")
        #expect(page.status == 200)
        #expect(page.contentType == "text/html; charset=utf-8")
        #expect(page.body == uiFiles["index.html"])
        #expect(await handle(uri: "/style.css").contentType == "text/css; charset=utf-8")
        #expect(await handle(uri: "/missing").status == 404)
        #expect(await handle(method: "PUT", uri: "/").status == 405)
    }

    @Test
    func servesEveryPublicFile() throws {
        let directory = URL(fileURLWithPath: #filePath)
            .appendingPathComponent("../../../Sources/FireballCore/public")
            .standardizedFileURL
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { !$0.hasPrefix(".") }
        #expect(Set(names) == Set(uiFiles.keys))
    }

    @Test
    func rejectsNonLocalRequests() async {
        #expect(await handle(uri: "/", host: "evil.example").status == 403)
        #expect(await handle(uri: "/", host: "").status == 403)
        #expect(await handle(uri: "/", origin: "http://evil.example").status == 403)
        #expect(await handle(uri: "/", origin: "null").status == 403)
        #expect(await handle(uri: "/", origin: "http://127.0.0.1:3000").status == 403)
        #expect(await handle(uri: "/", origin: "https://127.0.0.1:4634").status == 403)
        #expect(await handle(uri: "/", origin: "http://localhost:4634").status == 403)
        #expect(await handle(uri: "/", fetchSite: "cross-site").status == 403)
        #expect(await handle(uri: "/", fetchSite: "same-site").status == 403)
    }

    @Test
    func allowsLocalRequests() async {
        #expect(await handle(uri: "/", origin: "http://127.0.0.1:4634").status == 200)
        #expect(await handle(uri: "/", fetchSite: "same-origin").status == 200)
        #expect(await handle(uri: "/", fetchSite: "none").status == 200)
        let localhost = await handle(
            uri: "/",
            host: "LOCALHOST:4634",
            origin: "http://localhost:4634",
        )
        #expect(localhost.status == 200)
        let ipv6 = await handle(uri: "/", host: "[::1]:4634", origin: "http://[::1]:4634")
        #expect(ipv6.status == 200)
    }

    @Test
    func parsesHosts() {
        #expect(LocalGuard.hostIsLoopback("localhost"))
        #expect(LocalGuard.hostIsLoopback("[::1]:4634"))
        #expect(!LocalGuard.hostIsLoopback("[::1"))
        #expect(!LocalGuard.hostIsLoopback("localhost.evil.example"))
        #expect(!LocalGuard.hostIsLoopback("localhost:x@evil.example"))
        #expect(!LocalGuard.hostIsLoopback(""))
    }
}
