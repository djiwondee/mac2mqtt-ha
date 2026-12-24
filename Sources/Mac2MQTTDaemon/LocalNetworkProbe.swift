import Foundation
import Mac2MQTTCore
import Network

/// One short TCP connection to the broker that finds out why it cannot be reached: only the Network framework
/// says whether macOS blocked it. It runs in the service itself, because macOS grants the permission per program,
/// and only after the service has tried the same address, so it never causes a new question.
enum LocalNetworkProbe {
    private static let timeout: TimeInterval = 5
    /// kDNSServiceErr_PolicyDenied, for names ending in .local.
    private static let policyDenied: Int32 = -65570

    /// Blocks for up to five seconds. True only if macOS says that the local network is not allowed.
    static func isDenied(host: String, port: UInt16) -> Bool {
        // The reason belongs to the connection to an address, not to one that still has to look up a name.
        let address = Permissions.addresses(of: host).first(where: IPAddress.isLocalNetwork)
        guard let target = address ?? (host.lowercased().hasSuffix(".local") ? host : nil),
              let port = NWEndpoint.Port(rawValue: port) else { return false }
        let connection = NWConnection(host: NWEndpoint.Host(target), port: port, using: .tcp)
        let answer = Answer()
        connection.stateUpdateHandler = { [weak connection] state in
            switch state {
            case .waiting(let error), .failed(let error):
                answer.finish(denied: connection?.currentPath?.unsatisfiedReason == .localNetworkDenied || error == .dns(policyDenied))
            case .ready, .cancelled: answer.finish(denied: false)
            default: break
            }
        }
        connection.start(queue: DispatchQueue(label: "mac2mqtt-had.local-network"))
        defer { connection.cancel() }
        return answer.wait(timeout)
    }

    private final class Answer: @unchecked Sendable {
        private let lock = NSLock()
        private let done = DispatchSemaphore(value: 0)
        private var denied: Bool?

        func finish(denied: Bool) {
            lock.withLock {
                guard self.denied == nil else { return }
                self.denied = denied
                done.signal()
            }
        }

        func wait(_ seconds: TimeInterval) -> Bool {
            _ = done.wait(timeout: .now() + seconds)
            return lock.withLock { denied ?? false }
        }
    }
}
