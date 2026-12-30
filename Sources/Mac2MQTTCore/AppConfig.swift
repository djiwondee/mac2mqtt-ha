import Foundation

/// Inhalt von mac2mqtt.yaml. Dienst und App teilen sich diese Definition, damit die App beim
/// Speichern keine Einträge verliert, die sie selbst nicht anzeigt.
public struct AppConfig: Codable, Equatable, Sendable {
    public struct MQTT: Codable, Equatable, Sendable {
        public var host: String
        public var port: Int
        public var username: String?
        public var password: String?
        public var useTLS: Bool
        public var keepAliveSeconds: UInt16

        public init(host: String, port: Int, username: String?, password: String?, useTLS: Bool, keepAliveSeconds: UInt16) {
            self.host = host
            self.port = port
            self.username = username
            self.password = password
            self.useTLS = useTLS
            self.keepAliveSeconds = keepAliveSeconds
        }
    }

    public struct Topics: Codable, Equatable, Sendable {
        public var base: String

        public init(base: String) { self.base = base }
    }

    public struct HomeAssistant: Codable, Equatable, Sendable {
        public var discovery: Bool?
        public var discoveryPrefix: String?
        public var suggestedArea: String?
        /// „de“ oder „en“; ohne Angabe gilt die Sprache des Macs.
        public var language: String?

        public init(discovery: Bool? = nil, discoveryPrefix: String? = nil, suggestedArea: String? = nil, language: String? = nil) {
            self.discovery = discovery
            self.discoveryPrefix = discoveryPrefix
            self.suggestedArea = suggestedArea
            self.language = language
        }
    }

    public struct Camera: Codable, Equatable, Sendable {
        /// Einzelbilder per MQTT erlauben. Ohne Angabe nein: Die Kamera soll niemand unbemerkt freigeben.
        public var snapshots: Bool?
        /// Unique ID of the camera to use for snapshots and the stream. Without it, the built-in camera
        /// is used, otherwise the first connected one. iPhone (Continuity) cameras are never used.
        public var device: String?
        public var stream: Stream?

        public init(snapshots: Bool? = nil, device: String? = nil, stream: Stream? = nil) {
            self.snapshots = snapshots
            self.device = device
            self.stream = stream
        }
    }

    /// RTSP stream of the camera. Off unless allowed here on the Mac; Home Assistant can then switch it
    /// on and off. See `StreamSettings` for the defaults and limits.
    public struct Stream: Codable, Equatable, Sendable {
        public var enabled: Bool?
        /// Host name or IP address in the stream URL. Default: this Mac's local host name (`name.local`).
        public var host: String?
        public var port: Int?
        public var path: String?
        /// "1280x720" or "1920x1080".
        public var resolution: String?
        public var fps: Int?
        public var bitrateKbps: Int?
        /// IP addresses that may connect. Empty: every client with the password.
        public var allowedClients: [String]?
        /// User name for the stream; the password is in the keychain.
        public var username: String?

        public init(enabled: Bool? = nil, host: String? = nil, port: Int? = nil, path: String? = nil,
                    resolution: String? = nil, fps: Int? = nil, bitrateKbps: Int? = nil,
                    allowedClients: [String]? = nil, username: String? = nil) {
            self.enabled = enabled
            self.host = host
            self.port = port
            self.path = path
            self.resolution = resolution
            self.fps = fps
            self.bitrateKbps = bitrateKbps
            self.allowedClients = allowedClients
            self.username = username
        }
    }

    /// Waking the Mac with a magic packet sent to the service, see NetworkWake.
    public struct Wake: Codable, Equatable, Sendable {
        public var enabled: Bool?
        public var port: Int?

        public init(enabled: Bool? = nil, port: Int? = nil) {
            self.enabled = enabled
            self.port = port
        }
    }

    public struct Display: Codable, Equatable, Sendable {
        /// Off unless allowed: brightness uses a macOS function that Apple does not document.
        public var brightness: Bool?

        public init(brightness: Bool? = nil) { self.brightness = brightness }
    }

    public struct ScreenshotSettings: Codable, Equatable, Sendable {
        public var enabled: Bool?
        /// A Screenshot.Area. Kept as text, so that a typing error is noticed instead of showing the whole screen.
        public var area: String?
        /// Bundle IDs of the apps that may be in the picture with the area allowedApps.
        public var apps: [String]?

        public init(enabled: Bool? = nil, area: String? = nil, apps: [String]? = nil) {
            self.enabled = enabled
            self.area = area
            self.apps = apps
        }
    }

    /// A feature that is on unless it is turned off here on the Mac.
    public struct Feature: Codable, Equatable, Sendable {
        public var enabled: Bool?

        public init(enabled: Bool? = nil) { self.enabled = enabled }
    }

    public struct SoftwareUpdates: Codable, Equatable, Sendable {
        public var enabled: Bool?
        /// Pretends that this macOS version is available, to test how Home Assistant shows it. Betas only.
        public var simulate: String?

        public init(enabled: Bool? = nil, simulate: String? = nil) {
            self.enabled = enabled
            self.simulate = simulate
        }
    }

    public var computerName: String
    public var mqtt: MQTT
    public var topics: Topics
    public var homeAssistant: HomeAssistant?
    /// Apps, die per MQTT gestartet werden dürfen (Name, Bundle-ID oder Pfad). Leer = keine.
    public var apps: [String]?
    /// Bundle IDs of the apps whose state Home Assistant may see. Empty = none, the default.
    public var appMonitor: [String]?
    /// Shortcuts that may be run via MQTT. Empty = none, the default.
    public var shortcuts: [Shortcut]?
    public var camera: Camera?
    public var wake: Wake?
    public var display: Display?
    public var lock: Feature?
    public var media: Feature?
    /// State of Time Machine. Off unless allowed: it uses a command that Apple does not document.
    public var timeMachine: Feature?
    public var softwareUpdates: SoftwareUpdates?
    /// Pictures of the screen for Home Assistant. Off unless allowed.
    public var screenshot: ScreenshotSettings?

    public init(computerName: String, mqtt: MQTT, topics: Topics,
                homeAssistant: HomeAssistant? = nil, apps: [String]? = nil, appMonitor: [String]? = nil, shortcuts: [Shortcut]? = nil, camera: Camera? = nil, wake: Wake? = nil,
                display: Display? = nil, lock: Feature? = nil, media: Feature? = nil, timeMachine: Feature? = nil, softwareUpdates: SoftwareUpdates? = nil,
                screenshot: ScreenshotSettings? = nil) {
        self.computerName = computerName
        self.mqtt = mqtt
        self.topics = topics
        self.homeAssistant = homeAssistant
        self.apps = apps
        self.appMonitor = appMonitor
        self.shortcuts = shortcuts
        self.camera = camera
        self.wake = wake
        self.display = display
        self.lock = lock
        self.media = media
        self.timeMachine = timeMachine
        self.softwareUpdates = softwareUpdates
        self.screenshot = screenshot
    }

    public var baseTopic: String { "\(topics.base)/\(computerName)" }

    /// Eine Zeile für das Protokoll beim Start des Dienstes, damit sich Änderungen nachvollziehen
    /// lassen. Ohne Passwort; nur ob eines vorhanden ist.
    public func logSummary(hasPassword: Bool) -> String {
        let user = (mqtt.username ?? "").isEmpty ? "none" : mqtt.username!
        let area = homeAssistant?.suggestedArea.flatMap { $0.isEmpty ? nil : $0 } ?? "none"
        let appList = apps ?? []
        return "Settings: broker \(mqtt.host):\(mqtt.port), TLS \(mqtt.useTLS ? "on" : "off"), "
            + "user \(user), password \(hasPassword ? "set" : "none"), topics \(baseTopic), "
            + "discovery \(discoveryEnabled ? "on (\(discoveryPrefix))" : "off"), language \(language.rawValue), "
            + "area \(area), camera \(snapshotsEnabled ? "on" : "off"), stream \(streamEnabled ? "allowed" : "off"), "
            + "screenshot \(screenshotEnabled ? "on (\(screenshotArea?.rawValue ?? "unknown area"))" : "off"), "
            + "network wake \(networkWakeEnabled ? "on (UDP \(networkWakePort))" : "off"), "
            + "brightness \(brightnessEnabled ? "on" : "off"), lock \(lockEnabled ? "on" : "off"), media \(mediaEnabled ? "on" : "off"), "
            + "time machine \(timeMachineEnabled ? "on" : "off"), macOS updates \(softwareUpdatesEnabled ? "on" : "off"), "
            + "apps \(appList.isEmpty ? "none" : appList.joined(separator: ", ")), "
            + "monitored apps \(monitoredAppIDs.isEmpty ? "none" : monitoredAppIDs.joined(separator: ", ")), "
            + "shortcuts \(allowedShortcuts.isEmpty ? "none" : String(allowedShortcuts.count))"
    }
    public var discoveryEnabled: Bool { homeAssistant?.discovery ?? true }
    public var snapshotsEnabled: Bool { camera?.snapshots ?? false }
    /// Whether the camera stream may be switched on from Home Assistant.
    public var streamEnabled: Bool { camera?.stream?.enabled ?? false }
    /// Whether Home Assistant may read and set the brightness of the built-in display.
    public var brightnessEnabled: Bool { display?.brightness ?? false }
    /// Whether Home Assistant may lock the screen.
    public var lockEnabled: Bool { lock?.enabled ?? true }
    /// Whether the service reads what is playing and may control playback.
    public var mediaEnabled: Bool { media?.enabled ?? true }
    /// Whether Home Assistant may take a picture of the screen.
    public var screenshotEnabled: Bool { screenshot?.enabled ?? false }
    /// The whole screen if nothing is set; nil if the value is unknown, then there must be no picture.
    public var screenshotArea: Screenshot.Area? {
        guard let area = screenshot?.area else { return .screen }
        return Screenshot.Area(rawValue: area.trimmingCharacters(in: .whitespaces))
    }
    public var screenshotApps: [String] { (screenshot?.apps ?? []).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    /// Whether Home Assistant sees what Time Machine is doing.
    public var timeMachineEnabled: Bool { timeMachine?.enabled ?? false }
    /// Whether Home Assistant sees the updates macOS offers, and may open Software Update.
    public var softwareUpdatesEnabled: Bool { softwareUpdates?.enabled ?? false }
    /// The version to simulate, only in betas of this app.
    public func simulatedUpdate(appVersion: String) -> String? {
        guard softwareUpdatesEnabled, AppVersion(appVersion)?.isPrerelease == true,
              let version = softwareUpdates?.simulate?.trimmingCharacters(in: .whitespaces), AppVersion(version) != nil else { return nil }
        return version
    }
    public var networkWakeEnabled: Bool { wake?.enabled ?? false }
    public var networkWakePort: Int { NetworkWake.port(wake?.port) }
    public var discoveryPrefix: String {
        let prefix = homeAssistant?.discoveryPrefix ?? ""
        return prefix.isEmpty ? "homeassistant" : prefix
    }

    public var language: Language {
        homeAssistant?.language.flatMap(Language.init(identifier:)) ?? .preferred()
    }

    /// Without empty entries and duplicates, in the same order.
    public var allowedApps: [String] { Self.cleaned(apps) }
    public var allowedShortcuts: [Shortcut] { Shortcut.cleaned(shortcuts) }
    public var monitoredAppIDs: [String] { Self.cleaned(appMonitor) }

    private static func cleaned(_ list: [String]?) -> [String] {
        var seen = Set<String>()
        return (list ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}
