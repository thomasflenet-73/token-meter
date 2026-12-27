import Foundation
import Network
import Synchronization

/// A one-request HTTP server on 127.0.0.1 for the price download test: it
/// keeps the request it receives and answers `{}`. Never on the Internet.
final class LocalServer: Sendable {
    private let listener: NWListener
    private let received = Mutex<String?>(nil)
    private let ready = Mutex<UInt16?>(nil)
    private let queue = DispatchQueue(label: "LocalServer")

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.stateUpdateHandler = { [self] state in
            if case .ready = state { ready.withLock { $0 = listener.port?.rawValue } }
        }
        listener.newConnectionHandler = { [self] connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                self.received.withLock { $0 = data.map { String(decoding: $0, as: UTF8.self) } }
                let answer = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}"
                connection.send(content: Data(answer.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        listener.start(queue: queue)
    }

    func port() async throws -> UInt16 {
        for _ in 0..<200 {
            if let port = ready.withLock({ $0 }) { return port }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw URLError(.cannotConnectToHost)
    }

    func request() async -> String? {
        for _ in 0..<200 {
            if let text = received.withLock({ $0 }) { return text }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }

    func stop() { listener.cancel() }
}
