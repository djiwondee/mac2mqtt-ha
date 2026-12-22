import Foundation
import IOKit.pwr_mgt
import Mac2MQTTCore
import Network

/// Receives a magic packet sent to the service itself (UDP) and wakes the Mac fully.
/// A Mac with Apple silicon on its power adapter keeps Wi-Fi connected while it sleeps and the
/// service keeps running, but a magic packet to its Wi-Fi card does nothing. The port is also
/// announced with Bonjour, so that a sleep proxy (Apple TV, HomePod) can take it over while a Mac
/// sleeps deeply and wake it when a packet arrives. Off by default.
final class NetworkWakeListener: @unchecked Sendable {
    private let queue = DispatchQueue(label: "mac2mqtt-had.wake")
    private var listener: NWListener?
    private var lastWake = Date.distantPast
    /// The MAC address a packet must carry. Called on the listener's queue.
    var expectedMAC: (@Sendable () -> String?)?

    func start(port: Int, name: String) {
        queue.async { [self] in
            guard listener == nil, let number = NWEndpoint.Port(rawValue: UInt16(port)) else { return }
            do {
                let listener = try NWListener(using: .udp, on: number)
                listener.service = NWListener.Service(name: name, type: "_mac2mqtt-wake._udp")
                listener.newConnectionHandler = { [weak self] connection in self?.receive(connection) }
                listener.stateUpdateHandler = { state in
                    if case .failed(let error) = state { logMessage("Network wake: port \(port) not usable: \(error)", .warning) }
                }
                listener.start(queue: queue)
                self.listener = listener
                logMessage("Network wake: listening on UDP port \(port)")
            } catch {
                logMessage("Network wake: port \(port) not usable: \(error)", .warning)
            }
        }
    }

    func stop() {
        queue.async { [self] in
            listener?.cancel()
            listener = nil
        }
    }

    private func receive(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receiveMessage { [weak self] data, _, _, _ in
            connection.cancel()
            guard let self, let data else { return }
            let sender = StreamServer.address(of: connection.endpoint)
            // Only from the local network and only a packet for this Mac. On an awake Mac it just
            // turns the display on, like the "Display wake" command.
            guard IPAddress.isLocalNetwork(sender), let mac = self.expectedMAC?(),
                  NetworkWake.isMagicPacket(data, for: mac) else { return }
            // Home Assistant repeats the packet; one wake is enough.
            guard Date().timeIntervalSince(self.lastWake) > 10 else { return }
            self.lastWake = Date()
            logMessage("Network wake: magic packet from \(sender), waking up")
            // The same as user activity: completes the wake and turns the display on.
            var assertion: IOPMAssertionID = 0
            guard IOPMAssertionDeclareUserActivity("Mac2MQTT-HA network wake" as CFString, kIOPMUserActiveLocal, &assertion) == kIOReturnSuccess else {
                logMessage("Network wake: macOS refused to wake up", .warning)
                return
            }
            let declared = assertion
            self.queue.asyncAfter(deadline: .now() + 10) { IOPMAssertionRelease(declared) }
        }
    }
}
