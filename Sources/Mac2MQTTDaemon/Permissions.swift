import AVFoundation
import ApplicationServices
import CoreServices
import Foundation
import Mac2MQTTCore

/// Checks the service's own macOS permissions without ever making macOS ask.
enum Permissions {
    /// Only in a new helper process: a running process does not notice when the user decides (CameraPermissionCheck).
    static func camera() -> PermissionStatus.State {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    /// macOS only says whether it is allowed; "not allowed" is shown like "not asked", because the
    /// service needs it only as a fallback.
    static func accessibility() -> PermissionStatus.State {
        AXIsProcessTrusted() ? .allowed : .notAsked
    }

    /// Apple events to System Events (shutting down). nil while System Events is not running:
    /// macOS can only answer for a running app, and starting it just to ask would cost more than it tells.
    static func automation() -> PermissionStatus.State? {
        let bundleID = "com.apple.systemevents"
        var target = AEAddressDesc()
        let created = bundleID.withCString { pointer in
            AECreateDesc(DescType(typeApplicationBundleID), pointer, bundleID.utf8.count, &target)
        }
        guard created == noErr else { return nil }
        defer { AEDisposeDesc(&target) }
        let status = AEDeterminePermissionToAutomateTarget(&target, AEEventClass(typeWildCard), AEEventID(typeWildCard), false)
        return PermissionStatus.automation(osStatus: status)
    }

    /// True if one of the broker's addresses is in the local network. Resolves the name, so not on a busy queue.
    static func isLocalNetwork(host: String) -> Bool {
        addresses(of: host).contains(where: IPAddress.isLocalNetwork)
    }

    /// The numeric addresses of a host, in the order macOS prefers. Resolves names, so not on a busy queue.
    static func addresses(of host: String) -> [String] {
        if IPAddress.normalized(host) != nil { return [host] }
        var hints = addrinfo(ai_flags: 0, ai_family: AF_UNSPEC, ai_socktype: SOCK_STREAM, ai_protocol: 0, ai_addrlen: 0,
                             ai_canonname: nil, ai_addr: nil, ai_next: nil)
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0 else { return [] }
        defer { freeaddrinfo(result) }
        var found: [String] = []
        var entry = result
        while let current = entry {
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if let address = current.pointee.ai_addr,
               getnameinfo(address, current.pointee.ai_addrlen, &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                found.append(String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self))
            }
            entry = current.pointee.ai_next
        }
        return found
    }
}
