import Foundation
import NIOCore
import NIOPosix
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

    /// Closing right after a long reply used to cut it off.
    @Test
    func sendsAllOfAReplyBeforeClosing() async throws {
        let router = Router(version: "9.9.9", directory: try TemporaryDirectory().url)
        let server = try await Server(handler: router, port: 0)
        let request = "GET /api/packs/srd/file HTTP/1.1\r\nHost: 127.0.0.1:\(server.port)\r\n"
            + "Connection: close\r\n\r\n"
        for _ in 0..<20 {
            let client = try await ClientBootstrap(group: .singletonMultiThreadedEventLoopGroup)
                .connect(host: "127.0.0.1", port: server.port) { channel in
                    channel.eventLoop.makeCompletedFuture {
                        try NIOAsyncChannel<ByteBuffer, ByteBuffer>(
                            wrappingChannelSynchronously: channel,
                        )
                    }
                }
            let reply = try await client.executeThenClose { inbound, outbound in
                try await outbound.write(ByteBuffer(string: request))
                var reply = Data()
                for try await part in inbound { reply.append(contentsOf: part.readableBytesView) }
                return reply
            }
            let end = try #require(reply.range(of: Data("\r\n\r\n".utf8))).upperBound
            let head = String(decoding: reply[..<end], as: UTF8.self)
            #expect(head.contains("Content-Length: \(reply.count - end)\r\n"))
        }
        await server.shutdown()
    }
}
