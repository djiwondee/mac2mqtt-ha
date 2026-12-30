import Foundation

/// What this Mac offers: from the settings, and where a setting needs it, from the hardware.
/// Decides which entities Home Assistant gets and which commands the service accepts.
public struct Features: Equatable, Sendable {
    public var battery = false
    /// Turned on in the settings, and there is a built-in display whose brightness can be set.
    public var brightness = false
    public var lock = true
    public var media = true
    public var snapshots = false
    /// Whether Home Assistant may take a picture of the screen.
    public var screenshot = false
    /// Whether the camera stream is allowed in the settings; adds its switch and sensors.
    public var cameraStream = false
    /// Whether waking over the network is on; adds the "Wake port" sensor.
    public var networkWake = false
    /// Turned on in the settings, and Time Machine has a backup disk.
    public var backup = false
    /// Whether Home Assistant sees the updates that macOS offers.
    public var softwareUpdates = false
    /// Apps that may be started, as listed in the settings.
    public var apps: [String] = []
    /// Names of the installed screen savers.
    public var screenSavers: [String] = []

    /// Shortcuts that may be run, as listed in the settings.
    public var shortcuts: [Shortcut] = []

    /// Apps whose state Home Assistant may see.
    public var monitoredApps: [MonitoredApp] = []

    public init() {}

    public init(config: AppConfig, hasBattery: Bool, hasBrightness: Bool, hasBackupDisk: Bool = false, screenSavers: [String],
                monitoredApps: [MonitoredApp] = []) {
        battery = hasBattery
        brightness = hasBrightness && config.brightnessEnabled
        lock = config.lockEnabled
        media = config.mediaEnabled
        snapshots = config.snapshotsEnabled
        screenshot = config.screenshotEnabled
        cameraStream = config.streamEnabled
        networkWake = config.networkWakeEnabled
        backup = hasBackupDisk && config.timeMachineEnabled
        softwareUpdates = config.softwareUpdatesEnabled
        apps = config.allowedApps
        shortcuts = config.allowedShortcuts
        self.screenSavers = screenSavers
        self.monitoredApps = monitoredApps
    }
}
