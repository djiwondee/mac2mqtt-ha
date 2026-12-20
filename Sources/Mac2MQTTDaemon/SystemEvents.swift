import CoreAudio
import AudioToolbox
import Foundation
import IOKit.ps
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
