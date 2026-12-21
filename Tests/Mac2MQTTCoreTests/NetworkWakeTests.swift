import Foundation
import Testing
@testable import Mac2MQTTCore

@Suite struct NetworkWakeTests {
    private let mac = "2e:ca:f0:e2:0c:c5"
    private func packet(_ mac: [UInt8], prefix: [UInt8] = Array(repeating: 0xFF, count: 6), extra: [UInt8] = []) -> Data {
        Data(prefix + Array((0..<16).map { _ in mac }.joined()) + extra)
    }

    @Test func acceptsOnlyAPacketForThisMac() {
        let own: [UInt8] = [0x2e, 0xca, 0xf0, 0xe2, 0x0c, 0xc5]
        #expect(NetworkWake.isMagicPacket(packet(own), for: mac))
        #expect(NetworkWake.isMagicPacket(packet(own), for: "2E-CA-F0-E2-0C-C5"))
        #expect(!NetworkWake.isMagicPacket(packet([0x2e, 0xca, 0xf0, 0xe2, 0x0c, 0xc6]), for: mac))
        #expect(!NetworkWake.isMagicPacket(packet(own, prefix: [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFE]), for: mac))
        #expect(!NetworkWake.isMagicPacket(packet(own, extra: [1, 2, 3, 4]), for: mac))      // SecureOn
        #expect(!NetworkWake.isMagicPacket(packet(own).dropLast(), for: mac))
        #expect(!NetworkWake.isMagicPacket(Data(), for: mac))
        var mixed = [UInt8](packet(own)); mixed[60] ^= 1
        #expect(!NetworkWake.isMagicPacket(Data(mixed), for: mac))
    }

    @Test func rejectsUnusableAddresses() {
        let zero = packet([0, 0, 0, 0, 0, 0])
        #expect(!NetworkWake.isMagicPacket(zero, for: "00:00:00:00:00:00"))
        #expect(!NetworkWake.isMagicPacket(zero, for: "nonsense"))
    }

    @Test func portFallsBackToTheDefault() {
        #expect(NetworkWake.port(nil) == 40009)
        #expect(NetworkWake.port(9) == 40009)
        #expect(NetworkWake.port(70000) == 40009)
        #expect(NetworkWake.port(50000) == 50000)
    }
}
