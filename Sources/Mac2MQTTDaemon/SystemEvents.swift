import CoreAudio
import AudioToolbox
import Foundation
import IOKit.ps
import Network
import notify

/// Ruft zurück, wenn macOS eine Änderung meldet; gelesen wird der Wert erst dann.
/// Alle Rückrufe und alle Methoden laufen auf `queue`.
final class SystemEvents: @unchecked Sendable {
    private let queue: DispatchQueue
    private let onVolume: @Sendable () -> Void
    private var outputDevice: AudioObjectID?
    private lazy var volumeListener: AudioObjectPropertyListenerBlock = { [onVolume] _, _ in onVolume() }

    private static let volumeProperties = [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute]
        .map { AudioObjectPropertyAddress(mSelector: $0, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain) }

    /// `useOwnThreadForAudioNotifications()` muss vorher gelaufen sein.
    init(queue: DispatchQueue, onVolume: @escaping @Sendable () -> Void, onBattery: @escaping @Sendable () -> Void) {
        self.queue = queue
        self.onVolume = onVolume
        watchOutputDevice()
        // Meldet auch jeden Prozentpunkt, nicht nur den Wechsel zwischen Netzteil und Batterie.
        var token: Int32 = 0
        let status = notify_register_dispatch(kIOPSNotifyAnyPowerSource, &token, queue) { _ in onBattery() }
        if status != NOTIFY_STATUS_OK { logMessage("Battery notifications could not be set up (\(status))", .warning) }
    }

    private func watchOutputDevice() {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue) { [weak self] _, _ in
            self?.followOutputDevice()
            self?.onVolume()
        }
        if status != noErr { logMessage("Output device changes could not be observed (\(status))", .warning) }
        queue.async { [weak self] in self?.followOutputDevice() }
    }

    /// Lautstärke und Stummschaltung gehören zum Gerät. Wechselt es, ziehen die Beobachter mit um.
    private func followOutputDevice() {
        let device = defaultOutputDevice()
        guard device != outputDevice else { return }
        for var address in Self.volumeProperties {
            if let outputDevice { AudioObjectRemovePropertyListenerBlock(outputDevice, &address, queue, volumeListener) }
            // Nicht jedes Gerät hat beides (z. B. HDMI ohne Lautstärke).
            if let device, AudioObjectHasProperty(device, &address) {
                let status = AudioObjectAddPropertyListenerBlock(device, &address, queue, volumeListener)
                if status != noErr { logMessage("Volume changes could not be observed (\(status))", .warning) }
            }
        }
        outputDevice = device
    }
}

/// Die Schnittstelle, über die der Mac im Netz hängt, für Wake-on-LAN: MAC- und IPv4-Adresse.
struct NetworkIdentity: Equatable {
    let interface: String
    let mac: String
    let ip: String
}

/// Ethernet vor WLAN, weil Wake-on-LAN über Kabel zuverlässiger ist; sonst in der Reihenfolge, in der
/// macOS die Schnittstellen benutzt. Nur mit IPv4-Adresse. VPN-Tunnel haben keine MAC-Adresse.
func primaryNetworkIdentity(_ path: NWPath) -> NetworkIdentity? {
    var macs: [String: String] = [:]
    var ips: [String: String] = [:]
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0 else { return nil }
    defer { freeifaddrs(list) }
    for entry in sequence(first: list, next: { $0?.pointee.ifa_next }) {
        guard let interface = entry?.pointee, let address = interface.ifa_addr else { continue }
        let name = String(cString: interface.ifa_name)
        switch Int32(address.pointee.sa_family) {
        case AF_LINK:
            address.withMemoryRebound(to: sockaddr_dl.self, capacity: 1) { link in
                guard link.pointee.sdl_alen == 6 else { return }
                let bytes = UnsafeRawPointer(link).advanced(by: MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data)! + Int(link.pointee.sdl_nlen))
                    .assumingMemoryBound(to: UInt8.self)
                macs[name] = (0..<6).map { String(format: "%02x", bytes[$0]) }.joined(separator: ":")
            }
        case AF_INET where ips[name] == nil:
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                ips[name] = String(decoding: host.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            }
        default:
            break
        }
    }
    for type in [NWInterface.InterfaceType.wiredEthernet, .wifi] {
        for interface in path.availableInterfaces where interface.type == type {
            if let mac = macs[interface.name], let ip = ips[interface.name], mac != "00:00:00:00:00:00" {
                return NetworkIdentity(interface: interface.name, mac: mac, ip: ip)
            }
        }
    }
    return nil
}
