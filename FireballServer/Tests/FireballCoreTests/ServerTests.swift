import Foundation
import Testing
@testable import FireballCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct ServerTests {
    @Test
    func servesOverLoopback() async throws {
        let router = Router(version: "9.9.9", directory: try TemporaryDirectory().url)
        let server = try await Server(handler: router, port: 0)
        await #expect(throws: Server.BindError.self) {
            try await Server(handler: router, port: server.port)
        }
        // CI can be slow with every test running at once.
        #expect(await App.probe(port: server.port, timeout: 60) == "9.9.9")

        let url = try #require(URL(string: "http://127.0.0.1:\(server.port)/"))
        let (body, response) = try await URLSession.shared.data(from: url)
        let http = try #require(response as? HTTPURLResponse)
        #expect(http.statusCode == 200)
        #expect(http.value(forHTTPHeaderField: "Cache-Control") == "no-store")
        let csp = http.value(forHTTPHeaderField: "Content-Security-Policy") ?? ""
        #expect(csp.contains("default-src 'none'"))
        #expect(csp.contains("frame-ancestors 'none'"))
        #expect(http.value(forHTTPHeaderField: "X-Content-Type-Options") == "nosniff")
        #expect(http.value(forHTTPHeaderField: "Cross-Origin-Resource-Policy") == "same-origin")
        #expect(body == uiFiles["index.html"])

        await server.shutdown()
        #expect(await App.probe(port: server.port) == nil)
    }
}
