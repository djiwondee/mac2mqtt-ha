import Foundation

/// Waking the Mac with a magic packet sent to the service itself, for Macs whose network card does
/// not wake on one. A Mac with Apple silicon on its power adapter keeps Wi-Fi connected while it
/// sleeps and the service keeps running, but nothing completes the wake. Off by default.
public enum NetworkWake {
    public static let defaultPort = 40009

    /// Only unprivileged ports; anything else falls back to the default.
    public static func port(_ value: Int?) -> Int {
        guard let value, (1024...65535).contains(value) else { return defaultPort }
        return value
    }

    /// A magic packet is exactly six bytes 0xFF followed by the MAC address sixteen times.
    /// Anything else, including a packet with a SecureOn password, is rejected.
    public static func isMagicPacket(_ data: Data, for mac: String) -> Bool {
        guard let address = macBytes(mac), data.count == 102 else { return false }
        let bytes = [UInt8](data)
        guard bytes.prefix(6).allSatisfy({ $0 == 0xFF }) else { return false }
        return (0..<16).allSatisfy { Array(bytes[(6 + $0 * 6)..<(12 + $0 * 6)]) == address }
    }

    static func macBytes(_ mac: String) -> [UInt8]? {
        let parts = mac.split(whereSeparator: { $0 == ":" || $0 == "-" })
        guard parts.count == 6 else { return nil }
        let bytes = parts.compactMap { $0.count == 2 ? UInt8($0, radix: 16) : nil }
        guard bytes.count == 6, bytes != [0, 0, 0, 0, 0, 0] else { return nil }
        return bytes
    }
}
