import Foundation
import NIOCore
import NIOHTTP1
import NIOPosix

/// Loopback-only HTTP/1.1 server in front of a `Router`. Each connection is
/// a task that answers its requests in order; connections run concurrently.
final class Server: Sendable {
    typealias Connection =
        NIOAsyncChannel<HTTPServerRequestPart, HTTPServerResponsePart>

    private static let maximumBodySize = 20 * 1024 * 1024

    let handler: Router
    let port: Int
    private let channel: any Channel
    /// Accepts connections until `shutdown`.
    private let serving: Task<Void, Never>

    struct BindError: Error, CustomStringConvertible {
        let description: String
    }

    /// Binds 127.0.0.1:`port` and starts serving; throws if that port is
    /// taken.
    init(handler: Router, port: Int) async throws {
        let listener: NIOAsyncChannel<Connection, Never>
        do {
            listener = try await ServerBootstrap(
                group: .singletonMultiThreadedEventLoopGroup,
            )
#if !os(Windows)
            // On Windows, this would let a second server bind the same port.
            .serverChannelOption(.socketOption(.so_reuseaddr), value: 1)
#endif
            .bind(host: "127.0.0.1", port: port) { channel in
                channel.eventLoop.makeCompletedFuture {
                    try channel.pipeline.syncOperations
                        .configureHTTPServerPipeline(withErrorHandling: true)
                    return try Connection(
                        wrappingChannelSynchronously: channel,
                    )
                }
            }
        } catch {
            throw BindError(description: "\(error)")
        }
        self.handler = handler
        self.port = listener.channel.localAddress?.port ?? port
        channel = listener.channel
        serving = Task {
            do {
                try await listener.executeThenClose { inbound in
                    try await withThrowingDiscardingTaskGroup { group in
                        for try await connection in inbound {
                            group.addTask {
                                await Self.serve(connection, handler: handler)
                            }
                        }
                    }
                }
            } catch is CancellationError {
                // shutdown()
            } catch {
                Logger.error("stopped accepting connections: \(error)")
            }
        }
    }

    /// Returns once the server stops.
    func serve() async {
        await serving.value
    }

    func shutdown() async {
        serving.cancel()
        try? await channel.close()
    }

    private static func serve(_ connection: Connection, handler: Router) async {
        do {
            try await connection.executeThenClose { inbound, _ in
                var head: HTTPRequestHead?
                var body = Data()
                for try await part in inbound {
                    switch part {
                    case .head(let next):
                        head = next
                        body = Data()
                    case .body(var buffer):
                        if
                            let bytes = buffer.readBytes(
                                length: buffer.readableBytes,
                            )
                        {
                            body.append(contentsOf: bytes)
                            guard body.count <= maximumBodySize else {
                                Logger.warn("closed connection: request too large")
                                return
                            }
                        }
                    case .end:
                        guard let request = head else { continue }
                        head = nil
                        let keepAlive = try await answer(
                            request,
                            body: body,
                            handler: handler,
                            channel: connection.channel,
                        )
                        body = Data()
                        if !keepAlive {
                            return
                        }
                    }
                }
            }
        } catch is CancellationError {
            // shutdown() closing an idle keep-alive connection.
        } catch {
            // Closing without a reply is what a browser reports as an empty
            // response, so say why.
            Logger.warn("closed connection after error: \(error)")
        }
    }

    /// Handles one request and writes its response; returns whether the
    /// connection stays open.
    private static func answer(
        _ head: HTTPRequestHead,
        body: Data,
        handler: Router,
        channel: any Channel,
    ) async throws -> Bool {
        var headers: [String: String] = [:]
        for (name, value) in head.headers {
            headers[name.lowercased()] = value
        }
        let request = Request(
            method: head.method.rawValue,
            uri: head.uri,
            headers: headers,
            body: body,
        )
        let summary = "\(request.method) \(request.uri)"
        let started = DispatchTime.now()
        let response = await handler.handle(request)
        RequestLog.log(summary, response: response, started: started)

        var responseHeaders = HTTPHeaders()
        responseHeaders.add(name: "Content-Type", value: response.contentType)
        responseHeaders.add(
            name: "Content-Length",
            value: String(response.body.count),
        )
        responseHeaders.add(name: "Cache-Control", value: "no-store")
        responseHeaders.add(name: "Content-Security-Policy", value: contentSecurityPolicy)
        responseHeaders.add(name: "X-Content-Type-Options", value: "nosniff")
        responseHeaders.add(name: "Cross-Origin-Resource-Policy", value: "same-origin")
        for (name, value) in response.headers {
            responseHeaders.add(name: name, value: value)
        }
        if !head.isKeepAlive {
            responseHeaders.add(name: "Connection", value: "close")
        }
        let responseHead = HTTPResponseHead(
            version: head.version,
            status: HTTPResponseStatus(statusCode: response.status),
            headers: responseHeaders,
        )
        do {
            // One flush, so the client can't see a complete response (and
            // close) before the last part is written. Closing drops what isn't
            // sent, so this waits for all of it.
            let body = ByteBuffer(bytes: response.body)
            channel.write(HTTPServerResponsePart.head(responseHead), promise: nil)
            channel.write(HTTPServerResponsePart.body(.byteBuffer(body)), promise: nil)
            try await channel.writeAndFlush(HTTPServerResponsePart.end(nil))
        } catch {
            Logger.warn("\(summary): reply not sent: \(error)")
            return false
        }
        return head.isKeepAlive
    }
}

/// Only same-origin (this server) is allowed, and images not yet saved. No
/// other site may frame us.
private let contentSecurityPolicy = [
    "default-src 'none'",
    "style-src 'self'",
    "script-src 'self'",
    "connect-src 'self'",
    "img-src 'self' data:",
    "base-uri 'none'",
    "form-action 'none'",
    "frame-ancestors 'none'",
].joined(separator: "; ")

/// One line per request: routine ones only when verbose, failures always.
private enum RequestLog {
    static func log(
        _ summary: String,
        response: Response,
        started: DispatchTime,
    ) {
        let elapsed =
            (DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds)
                / 1_000_000
        let line = "\(summary) → \(response.status), "
            + "\(response.body.count) bytes, \(elapsed) ms"
        switch response.status {
        case 500...:
            let body = String(decoding: response.body.prefix(500), as: UTF8.self)
            Logger.warn("\(line): \(body)")
        default:
            Logger.debug(line)
        }
    }
}
