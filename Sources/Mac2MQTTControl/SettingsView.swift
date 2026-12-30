import AppKit
import IOKit.ps
import Mac2MQTTCore
import SwiftUI
@preconcurrency import UserNotifications

/// Einstellungen im Stil der Systemeinstellungen: Seitenleiste links, gruppierte Formulare rechts.
/// Alles kommt aus SwiftUI und AppKit, also aus macOS selbst; der Dienst lädt nichts davon.
@MainActor @Observable
final class SettingsModel {
    var config: AppConfig
    /// Zustand des Dienstes, wie im Menü.
    var status: String
    var health: ServiceHealth
    /// Ohne „– siehe Log“: Im Fenster steht dafür ein Knopf.
    var shortStatus: String { status.components(separatedBy: " – ").first ?? status }
    let onSave: (AppConfig) -> Void
    let onCheckForUpdates: () -> Void
    var onStartService: () -> Void = {}
    var onOpenLog: () -> Void = {}
    var onShowInMenuBarChanged: (Bool) -> Void = { _ in }
    /// Version, die die App gefunden hat; dann bietet „Info“ die Installation an.
    var availableUpdate: String?
    /// Zuletzt gespeicherter Stand. Änderungen gelten ohne „Sichern“, wie in den Systemeinstellungen.
    private var applied: AppConfig
    private var pendingApply: Task<Void, Never>?
    var showInMenuBar: Bool {
        didSet { onShowInMenuBarChanged(showInMenuBar) }
    }
    var onIncludeBetasChanged: () -> Void = {}
    var includeBetas = Updater.includeBetas {
        didSet { Updater.includeBetas = includeBetas; onIncludeBetasChanged() }
    }
    /// Hardware dieses Macs: ändert sich nicht, solange das Fenster offen ist.
    let hasBattery = batteryIsPresent()
    let hasBrightness = batteryIsPresent() || hasBuiltInDisplay()
    let screenSavers = installedScreenSavers().map(\.name)
    /// The rows under Apps & Shortcuts. A row without a tick stays here until the settings are opened again, but is not saved.
    var appEntries: [AppEntry] {
        didSet {
            guard appEntries != oldValue else { return }
            config.apps = appEntries.startable
            config.appMonitor = appEntries.monitored.isEmpty ? nil : appEntries.monitored
            changeScreenshot { $0.apps = appEntries.pictured.isEmpty ? nil : appEntries.pictured }
        }
    }
    /// The rows under Shortcuts; nil until macOS has named the shortcuts.
    var shortcutRows: [ShortcutChoice]?
    var shortcutsUnreadable = false
    var notificationsAllowed: Bool?
    /// Whether Time Machine has a backup disk; nil while unknown.
    var hasBackupDisk: Bool?
    /// What the service reports about its own permissions; macOS grants them per program.
    var servicePermissions: PermissionStatus?
    /// Whether the app itself may record the screen.
    var screenPermission: PermissionStatus.State?

    init(config: AppConfig, status: String, health: ServiceHealth, onSave: @escaping (AppConfig) -> Void,
         onCheckForUpdates: @escaping () -> Void, showInMenuBar: Bool) {
        self.config = config
        self.applied = config
        self.appEntries = AppEntry.merge(apps: config.apps ?? [], monitored: config.monitoredAppIDs, screenshot: config.screenshotApps,
                                         bundleID: InstalledApps.bundleID, name: InstalledApps.name(bundleID:))
        self.showInMenuBar = showInMenuBar
        self.status = status
        self.health = health
        self.onSave = onSave
        self.onCheckForUpdates = onCheckForUpdates
    }

    /// Dieselbe Beschreibung, die der Dienst an Home Assistant schickt, aus den Eingaben im Fenster.
    var discovery: Discovery {
        Discovery(device: .init(id: "settings", name: config.computerName, model: macModel(), osVersion: "", suggestedArea: nil),
                  baseTopic: config.baseTopic, prefix: config.discoveryPrefix, version: appVersion,
                  features: Features(config: config, hasBattery: hasBattery, hasBrightness: hasBrightness,
                                     hasBackupDisk: hasBackupDisk ?? false, screenSavers: screenSavers,
                                     monitoredApps: monitoredApps),
                  language: config.language)
    }

    private var monitoredApps: [MonitoredApp] {
        appEntries.compactMap { entry in
            entry.monitor ? entry.bundleID.map { MonitoredApp(bundleID: $0, name: InstalledApps.entityName(bundleID: $0, language: config.language)) } : nil
        }
    }

    /// Reads the service's last report and asks it to check again, then reads twice more: the camera takes longer.
    func refreshServicePermissions() async {
        servicePermissions = PermissionStatus.read(fromDirectory: Paths.appDir)
        DistributedNotificationCenter.default().postNotificationName(.init(PermissionStatus.refreshNotification), object: nil,
                                                                     userInfo: nil, deliverImmediately: true)
        for _ in 1...2 {
            try? await Task.sleep(for: .seconds(1.5))
            servicePermissions = PermissionStatus.read(fromDirectory: Paths.appDir)
        }
    }

    func refreshNotificationPermission() async {
        guard Bundle.main.bundleIdentifier != nil else { return }   // without a bundle UNUserNotificationCenter throws
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationsAllowed = [.authorized, .provisional].contains(settings.authorizationStatus)
    }

    // Bindungen an die optionalen Teile der Konfiguration

    var username: String {
        get { config.mqtt.username ?? "" }
        set { config.mqtt.username = newValue.isEmpty ? nil : newValue }
    }
    var password: String {
        get { config.mqtt.password ?? "" }
        set { config.mqtt.password = newValue.isEmpty ? nil : newValue }
    }
    var discoveryEnabled: Bool {
        get { config.discoveryEnabled }
        set { config.homeAssistant = with(config.homeAssistant ?? .init()) { $0.discovery = newValue } }
    }
    var area: String {
        get { config.homeAssistant?.suggestedArea ?? "" }
        set { config.homeAssistant = with(config.homeAssistant ?? .init()) { $0.suggestedArea = newValue.isEmpty ? nil : newValue } }
    }
    var language: Language {
        get { config.language }
        set { config.homeAssistant = with(config.homeAssistant ?? .init()) { $0.language = newValue.rawValue } }
    }
    var snapshots: Bool {
        get { config.snapshotsEnabled }
        set { config.camera = with(config.camera ?? .init()) { $0.snapshots = newValue } }
    }

    /// Kurz warten: Mehrere Änderungen hintereinander starten den Dienst nur einmal neu.
    func scheduleApply() {
        pendingApply?.cancel()
        pendingApply = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.applyNow()
        }
    }

    func applyNow() {
        pendingApply?.cancel()
        let cleaned = cleanedConfig()
        guard cleaned != applied else { return }
        applied = cleaned
        onSave(cleaned)
    }

    private func cleanedConfig() -> AppConfig {
        var cleaned = config
        cleaned.computerName = cleaned.computerName.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.mqtt.host = cleaned.mqtt.host.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.topics.base = cleaned.topics.base.trimmingCharacters(in: .whitespacesAndNewlines)
        var homeAssistant = cleaned.homeAssistant ?? .init()
        let area = homeAssistant.suggestedArea?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        homeAssistant.suggestedArea = area.isEmpty ? nil : area
        // Immer festhalten: Die Namen sollen sich nicht ändern, nur weil der Mac später eine andere Sprache hat.
        homeAssistant.language = config.language.rawValue
        cleaned.homeAssistant = homeAssistant
        return cleaned
    }
}

func with<T>(_ value: T, _ change: (inout T) -> Void) -> T {
    var copy = value
    change(&copy)
    return copy
}

private func batteryIsPresent() -> Bool {
    let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
    return (IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]).contains {
        let source = IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any]
        return source?[kIOPSTypeKey] as? String == kIOPSInternalBatteryType && source?[kIOPSIsPresentKey] as? Bool == true
    }
}

/// iMacs and MacBooks; their brightness can be set.
private func hasBuiltInDisplay() -> Bool {
    var displays = [CGDirectDisplayID](repeating: 0, count: 16)
    var count: UInt32 = 0
    guard CGGetOnlineDisplayList(UInt32(displays.count), &displays, &count) == .success else { return false }
    return displays.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) != 0 }
}

/// Für die Farbe des Punkts neben dem Status.
enum ServiceHealth { case good, warning, off }

private func macOSVersion() -> String {
    let v = ProcessInfo.processInfo.operatingSystemVersion
    return "\(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "")
}

/// Modellkennung wie „iMac19,1“.
func macModel() -> String {
    var size = 0
    guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "Mac" }
    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return "Mac" }
    return String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
}

enum SettingsPane: String, CaseIterable, Identifiable, Hashable {
    case overview, connection, homeAssistant, apps, system, camera, security, about
    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .overview: "Overview"
        case .connection: "Connection"
        case .homeAssistant: "Home Assistant"
        case .apps: "Apps & Shortcuts"
        case .system: "System"
        case .camera: "Camera"
        case .security: "Security"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2.fill"
        case .connection: "network"
        case .homeAssistant: "house.fill"
        case .apps: "macwindow.on.rectangle"
        case .system: "gearshape.fill"
        case .camera: "camera.fill"
        case .security: "lock.shield.fill"
        case .about: "info.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .overview: .blue
        case .connection: .indigo
        case .homeAssistant: .cyan
        case .apps: .purple
        case .system: .green
        case .camera: .teal
        case .security: .orange
        case .about: .gray
        }
    }
}

/// Symbol in einem farbigen Quadrat, wie in der Seitenleiste der Systemeinstellungen.
struct SettingsIcon: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 20

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.55, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
    }
}

struct SettingsView: View {
    @Bindable var model: SettingsModel
    /// Öffnet wieder mit dem zuletzt benutzten Bereich.
    @AppStorage("settingsPane") private var pane: SettingsPane = .overview

    init(model: SettingsModel, initialPane: SettingsPane? = nil) {
        self.model = model
        if let initialPane { _pane = AppStorage(wrappedValue: initialPane, "settingsPane") }
    }

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: Binding<SettingsPane?>(get: { pane }, set: { if let new = $0 { pane = new } })) { pane in
                Label { Text(pane.title) } icon: { SettingsIcon(symbol: pane.symbol, color: pane.color) }
                    .tag(pane)
            }
            .navigationSplitViewColumnWidth(190)
        } detail: {
            Group {
                switch pane {
                case .overview: OverviewPane(model: model)
                case .connection: ConnectionPane(model: model)
                case .homeAssistant: HomeAssistantPane(model: model)
                case .apps: AppsPane(model: model)
                case .system: SystemPane(model: model)
                case .camera: CameraPane(model: model)
                case .security: SecurityPane(model: model)
                case .about: AboutPane(model: model)
                }
            }
            .navigationTitle(Text(pane.title))
        }
        .frame(minWidth: 760, minHeight: 540)
        .onChange(of: model.config) { model.scheduleApply() }
        .task {
            await model.refreshNotificationPermission()
            await model.lookForBackupDisk()
        }
    }
}

/// Textfeld, das erst beim Zeilenschalter oder beim Verlassen übernimmt. Sonst würde jeder
/// Tastendruck im Hostnamen den Dienst neu starten.
struct CommitField: View {
    let title: LocalizedStringKey
    @Binding var text: String
    var prompt: Text?
    var secure = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    init(_ title: LocalizedStringKey, text: Binding<String>, prompt: Text? = nil, secure: Bool = false) {
        self.title = title
        _text = text
        self.prompt = prompt
        self.secure = secure
        _draft = State(initialValue: text.wrappedValue)
    }

    var body: some View {
        Group {
            if secure { SecureField(title, text: $draft, prompt: prompt) } else { TextField(title, text: $draft, prompt: prompt) }
        }
        .focused($focused)
        .onSubmit(commit)
        .onChange(of: focused) { if !focused { commit() } }
        .onChange(of: text) { draft = text }
        .onDisappear(perform: commit)
    }

    private func commit() {
        if draft != text { text = draft }
    }
}

/// Erklärung unter einem Abschnitt, linksbündig und klein wie in den Systemeinstellungen.
struct Footnote: View {
    let text: Text
    init(_ key: LocalizedStringKey) { text = Text(key) }

    var body: some View {
        text.font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Übersicht

/// Wie Home Assistant die Typen nennt, mit einem passenden Symbol.
private enum Platform {
    static func name(_ platform: String) -> LocalizedStringKey {
        switch platform {
        case "sensor": "Sensor"
        case "binary_sensor": "Binary sensor"
        case "switch": "Switch"
        case "button": "Button"
        case "number": "Number"
        case "select": "Select"
        case "text": "Text"
        case "notify": "Notify"
        case "image": "Image"
        case "update": "Update"
        default: LocalizedStringKey(platform)
        }
    }

    static func symbol(_ platform: String) -> String {
        switch platform {
        case "sensor": "gauge.with.dots.needle.33percent"
        case "binary_sensor": "circle.lefthalf.filled"
        case "switch": "switch.2"
        case "button": "button.programmable"
        case "number": "slider.horizontal.3"
        case "select": "list.bullet"
        case "text": "character.cursor.ibeam"
        case "notify": "bell"
        case "image": "photo"
        case "update": "arrow.down.circle"
        default: "questionmark.circle"
        }
    }
}

private struct EntityGroup: Identifiable {
    let title: LocalizedStringKey
    let symbol: String
    let color: Color
    let keys: [String]
    var id: String { keys.joined() }

    @MainActor static let all: [EntityGroup] = [
        .init(title: "Status", symbol: "checkmark.circle.fill", color: .green,
              keys: ["alive", "locked", "display", "display_changed_at"]),
        .init(title: "Sound and speech", symbol: "speaker.wave.2.fill", color: .pink,
              keys: ["volume", "mute", "say", "say_text"]),
        .init(title: "Display and screen", symbol: "display", color: .blue,
              keys: ["brightness", "display_power", "display_sleep", "display_wake", "lock_screen", "start_screensaver", "screensaver"]),
        .init(title: "Media", symbol: "play.circle.fill", color: .purple,
              keys: ["media_playing", "media_title", "media_artist", "media_app", "media_playback", "play_pause"]),
        .init(title: "Power", symbol: "bolt.fill", color: .yellow,
              keys: ["sleep", "shutdown", "battery", "plugged_in", "charging"]),
        .init(title: "Notifications and apps", symbol: "bell.badge.fill", color: .red,
              keys: ["notification", "notification_text", "app"]),
        .init(title: "macOS updates", symbol: "arrow.down.circle.fill", color: .gray, keys: SoftwareUpdateList.keys),
        .init(title: "Time Machine", symbol: "clock.arrow.circlepath", color: .green, keys: BackupStatus.keys),
        .init(title: "Camera", symbol: "camera.fill", color: .teal, keys: ["snapshot", "take_snapshot", "camera_stream", "camera_stream_clients", "camera_stream_url"]),
        .init(title: "Screenshot", symbol: "camera.viewfinder", color: .orange, keys: Screenshot.keys),
        .init(title: "Network", symbol: "network", color: .indigo, keys: ["mac_address", "ip_address", "wake_port"])
    ]
}

struct OverviewPane: View {
    let model: SettingsModel

    var body: some View {
        let entities = model.discovery.entities
        let byKey = Dictionary(entities.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        // The keys of the monitored apps depend on the list, so this group is put together here.
        let known = EntityGroup.all + [EntityGroup(title: "App monitor", symbol: "macwindow.on.rectangle", color: .orange,
                                                   keys: [AppMonitorState.activeAppKey] + model.discovery.features.monitoredApps.map(\.key)),
                                       EntityGroup(title: "Shortcuts", symbol: "square.2.layers.3d.fill", color: .pink,
                                                   keys: [Shortcut.lastRunKey] + model.discovery.features.shortcuts.map(\.key))]
        let grouped = Set(known.flatMap(\.keys))
        let others = entities.filter { !grouped.contains($0.key) }
        let groups = known.map { ($0, $0.keys.compactMap { byKey[$0] }) }.filter { !$0.1.isEmpty }
            + (others.isEmpty ? [] : [(EntityGroup(title: "Other", symbol: "ellipsis.circle.fill", color: .gray,
                                                   keys: others.map(\.key)), others)])

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DeviceCard(model: model, entityCount: entities.count)
                if model.config.discoveryEnabled {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12, alignment: .top)], spacing: 12) {
                        ForEach(groups, id: \.0.id) { group, members in
                            GroupCard(group: group, entities: members)
                        }
                    }
                    Text("This is what Home Assistant creates for this Mac with the settings shown here. Battery, screen savers, camera and Time Machine appear only where this Mac has them or you allow them.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
        }
        .defaultScrollAnchor(.top)
    }
}

private struct DeviceCard: View {
    let model: SettingsModel
    let entityCount: Int

    var body: some View {
        HStack(spacing: 16) {
            Image(nsImage: NSImage(named: NSImage.computerName) ?? NSImage())
                .resizable()
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.config.computerName.isEmpty ? Host.current().localizedName ?? "Mac" : model.config.computerName)
                    .font(.title2.weight(.semibold))
                Text(verbatim: "\(macModel()) · macOS \(macOSVersion())")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Label {
                        Text(model.shortStatus)
                    } icon: {
                        Image(systemName: "circle.fill").foregroundStyle(statusColor).font(.system(size: 8))
                    }
                    // Nur wenn etwas nicht stimmt: Dort steht der Grund.
                    if model.health == .warning {
                        Button("Open Log", action: model.onOpenLog).controlSize(.small)
                    }
                }
                .font(.callout)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if model.config.discoveryEnabled {
                    Text(verbatim: "\(entityCount)").font(.system(size: 34, weight: .semibold, design: .rounded))
                    Text("entities in Home Assistant").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Not announced to Home Assistant").font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var statusColor: Color {
        switch model.health {
        case .good: .green
        case .warning: .orange
        case .off: .gray
        }
    }
}

private struct GroupCard: View {
    let group: EntityGroup
    let entities: [Discovery.Entity]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                SettingsIcon(symbol: group.symbol, color: group.color, size: 22)
                Text(group.title).font(.headline)
                Spacer()
                Text(verbatim: "\(entities.count)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }
            ForEach(entities, id: \.key) { entity in
                HStack(spacing: 8) {
                    Image(systemName: Platform.symbol(entity.platform))
                        .foregroundStyle(group.color)
                        .frame(width: 18)
                    Text(verbatim: entity.name).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(Platform.name(entity.platform))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .font(.callout)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Verbindung

struct ConnectionPane: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Form {
            Section {
                LabeledContent("Status") {
                    HStack {
                        Text(model.shortStatus)
                        if model.health == .off { Button("Start Service", action: model.onStartService) }
                        if model.health == .warning { Button("Open Log", action: model.onOpenLog) }
                    }
                }
            } footer: {
                Footnote("Changes apply right away. The service restarts by itself to use them.")
            }
            Section {
                CommitField("Host", text: $model.config.mqtt.host, prompt: Text(verbatim: "homeassistant.local"))
                CommitField("Port", text: Binding(get: { String(model.config.mqtt.port) },
                                                  set: { model.config.mqtt.port = Int($0.trimmingCharacters(in: .whitespaces)) ?? 1883 }))
                Toggle("Use TLS", isOn: $model.config.mqtt.useTLS)
            } header: {
                Text("MQTT broker")
            } footer: {
                Footnote("Usually port 1883, or 8883 with TLS.")
            }
            Section {
                CommitField("User", text: $model.username)
                CommitField("Password", text: $model.password, secure: true)
            } header: {
                Text("Sign-in")
            } footer: {
                Footnote("The password is stored in the keychain, not in the settings file.")
            }
            Section {
                CommitField("Topic base", text: $model.config.topics.base)
            } header: {
                Text("Topics")
            } footer: {
                Footnote("Status and commands use topics under \(model.config.baseTopic)/.")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Home Assistant

struct HomeAssistantPane: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Toggle("Announce this Mac to Home Assistant", isOn: $model.discoveryEnabled)
            } footer: {
                Footnote("Home Assistant then creates the device and all its entities through MQTT discovery. No integration needs to be installed.")
            }
            Section {
                CommitField("Computer name", text: $model.config.computerName)
                CommitField("Home Assistant area", text: $model.area, prompt: Text("optional"))
                Picker("Names in Home Assistant", selection: $model.language) {
                    ForEach(Language.allCases, id: \.self) { Text(verbatim: $0.displayName).tag($0) }
                }
            } header: {
                Text("Device")
            } footer: {
                Footnote("The area is only used when Home Assistant creates the device. Entity IDs follow the computer name and the language of the names.")
            }
            Section {
                Toggle("Wake over the network", isOn: $model.networkWake)
                if model.networkWake {
                    CommitField("Port", text: $model.networkWakePort)
                }
            } header: {
                Text("Waking")
            } footer: {
                Footnote("For a Mac whose network card does not wake on a magic packet, such as a MacBook with Wi-Fi only. The service then accepts a magic packet for this Mac on this UDP port while the Mac sleeps, and wakes it. Use it with the “Wake a Mac” blueprint. Whether this also works on battery is decided by “Wake for network access” in System Settings.")
            }
        }
        .formStyle(.grouped)
    }
}

extension SettingsModel {
    var brightness: Bool {
        get { config.brightnessEnabled }
        set { config.display = newValue ? AppConfig.Display(brightness: true) : nil }
    }
    // On is the default and stays out of the file.
    var lockScreen: Bool {
        get { config.lockEnabled }
        set { config.lock = newValue ? nil : AppConfig.Feature(enabled: false) }
    }
    var media: Bool {
        get { config.mediaEnabled }
        set { config.media = newValue ? nil : AppConfig.Feature(enabled: false) }
    }
    // Off is the default and stays out of the file.
    var screenshot: Bool {
        get { config.screenshotEnabled }
        set {
            changeScreenshot { $0.enabled = newValue ? true : nil }
            guard newValue else { return }
            ScreenshotHelper.requestPermission()   // while somebody is at the Mac
            Task { await refreshScreenPermission() }
        }
    }
    /// nil if the file holds something else; then there is no picture until one is chosen.
    var screenshotArea: Screenshot.Area? {
        get { config.screenshotArea }
        set { changeScreenshot { $0.area = newValue == .screen ? nil : newValue?.rawValue } }
    }
    private func changeScreenshot(_ change: (inout AppConfig.ScreenshotSettings) -> Void) {
        var settings = config.screenshot ?? .init()
        change(&settings)
        config.screenshot = settings == .init() ? nil : settings
    }
    func refreshScreenPermission() async {
        guard screenshot else { return }
        screenPermission = await ScreenshotHelper.permission()
    }
    var networkWake: Bool {
        get { config.networkWakeEnabled }
        set { config.wake = newValue ? AppConfig.Wake(enabled: true, port: config.wake?.port) : nil }
    }
    var networkWakePort: String {
        get { String(config.networkWakePort) }
        set {
            let port = NetworkWake.port(Int(newValue.trimmingCharacters(in: .whitespaces)))
            config.wake = AppConfig.Wake(enabled: true, port: port == NetworkWake.defaultPort ? nil : port)
        }
    }
}

// MARK: - Sicherheit

struct SecurityPane: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Label("Home Assistant can only trigger a fixed set of commands, with strictly checked values. There is no command that runs a shell script.",
                      systemImage: "checkmark.shield")
            } header: {
                Text("Commands")
            }
            Section {
                Toggle(isOn: $model.screenshot) {
                    Text("Allow screenshots from Home Assistant")
                    Text("Takes a picture when Home Assistant asks for one, not while the Mac is locked.")
                }
                Picker("Capture area", selection: $model.screenshotArea) {
                    Text("Entire screen").tag(Screenshot.Area?.some(.screen))
                    Text("App in front").tag(Screenshot.Area?.some(.frontApp))
                    Text("Allowed apps only").tag(Screenshot.Area?.some(.allowedApps))
                }
                .disabled(!model.screenshot)
                if model.screenshot, model.screenshotArea == nil {
                    Label("The capture area in the settings file is unknown, so there are no screenshots. Choose one here.", systemImage: "exclamationmark.triangle")
                } else if model.screenshot, model.screenshotArea == .allowedApps, model.config.screenshotApps.isEmpty {
                    Label("No app is allowed yet, so there are no screenshots. Tick Screenshot for your apps under Apps & Shortcuts.", systemImage: "exclamationmark.triangle")
                }
            } header: {
                Text("Screenshot")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Footnote("Entire screen shows the main display. App in front shows only the front window of the active app. Allowed apps only shows their windows on the main display and leaves the rest black, even if another window covers them.")
                    Footnote("Anyone with access to your MQTT broker can request the picture and see everything in it. It is not stored on the Mac or the broker.")
                }
            }
            Section {
                Label("These features use ways that Apple does not officially support. After a macOS update they may stop working or behave differently. Use at your own risk.",
                      systemImage: "exclamationmark.triangle")
            } header: {
                Text("Unsupported features")
            }
            Section {
                if model.hasBrightness {
                    Toggle(isOn: $model.brightness) {
                        Text("Display brightness")
                        Text("Lets Home Assistant read and set the brightness of the built-in display, and restores it after Display wake.")
                    }
                }
                Toggle(isOn: $model.lockScreen) {
                    Text("Lock screen")
                    Text("If macOS no longer offers the function, the service presses ⌃⌘Q instead. That needs Accessibility.")
                }
                Toggle(isOn: $model.media) {
                    Text("Media")
                    Text("Reads what is playing, controls playback, and pauses it for Say.")
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Footnote("What you turn off here disappears from Home Assistant, and the service rejects its commands.")
                    Footnote("Time Machine is one of these features too. Its switch is under System.")
                }
            }
            Section {
                PermissionRow(title: "Notifications", reason: "Shows notifications and asks once.",
                              state: model.notificationsAllowed.map { $0 ? .allowed : .denied },
                              url: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
                PermissionRow(title: "Local network", reason: "Needed to reach a broker in your network.",
                              state: model.servicePermissions?.localNetwork,
                              url: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")
                PermissionRow(title: "Automation", reason: "Shutting down, and resuming some players after Say.",
                              state: model.servicePermissions?.automation,
                              url: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
                if model.snapshots || model.config.streamEnabled {
                    PermissionRow(title: "Camera", reason: "macOS asks when the camera is used for the first time.",
                                  state: model.servicePermissions?.camera,
                                  url: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")
                }
                if model.screenshot {
                    PermissionRow(title: "Screen recording", reason: "Needed for screenshots. macOS asks again from time to time.",
                                  state: model.screenPermission, action: ScreenshotHelper.openPermission)
                }
                if model.lockScreen {
                    PermissionRow(title: "Accessibility", reason: "Only if locking the screen has to fall back to the keyboard shortcut.",
                                  state: model.servicePermissions?.accessibility,
                                  url: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
                }
            } header: {
                Text("macOS permissions")
            } footer: {
                Footnote("The service checks its permissions itself. No mark means it has not needed that permission yet, or macOS gives no answer.")
            }
        }
        .formStyle(.grouped)
        .task { await model.refreshServicePermissions() }
        .task { await model.refreshScreenPermission() }
        // Coming back from System Settings: show what was just allowed or turned off there.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                await model.refreshNotificationPermission()
                await model.refreshScreenPermission()
                await model.refreshServicePermissions()
            }
        }
    }
}

private struct PermissionRow: View {
    let title: LocalizedStringKey
    let reason: LocalizedStringKey
    var state: PermissionStatus.State? = nil
    var url = ""
    /// Instead of opening the address.
    var action: (() -> Void)? = nil

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(reason).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            switch state {
            case .allowed?:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).help(Text("Allowed"))
            case .denied?:
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange).help(Text("Not allowed"))
            case .notAsked?:
                Image(systemName: "circle.dashed").foregroundStyle(.secondary).help(Text("Not allowed yet"))
            case nil:
                EmptyView()
            }
            Button("Open") {
                if let action { action() } else if let target = URL(string: url) { NSWorkspace.shared.open(target) }
            }
        }
    }
}

// MARK: - Info

struct AboutPane: View {
    @Bindable var model: SettingsModel

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            Text("Mac2MQTT for Home Assistant").font(.title.weight(.semibold))
            Text("The lightweight service that brings your Mac into Home Assistant")
                .multilineTextAlignment(.center)
            Text("Version \(appVersion)").foregroundStyle(.secondary)
            Group {
                if let update = model.availableUpdate {
                    Button("Install Update \(update)…", action: model.onCheckForUpdates).buttonStyle(.borderedProminent)
                } else {
                    Button("Check for Updates…", action: model.onCheckForUpdates)
                }
            }
            .padding(.top, 6)
            Toggle("Include beta versions", isOn: $model.includeBetas)
            Text("Betas bring new features earlier and may still have bugs.")
                .font(.footnote).foregroundStyle(.secondary)
            Link("Instructions and troubleshooting", destination: URL(string: "https://github.com/djiwondee/mac2mqtt-ha#readme")!)
                .padding(.top, 2)
            Link("Release notes", destination: URL(string: "https://github.com/djiwondee/mac2mqtt-ha/releases")!)
            Link("Report a problem or suggest an idea", destination: URL(string: "https://github.com/djiwondee/mac2mqtt-ha/issues/new/choose")!)
            Link("License and credits", destination: URL(string: "https://github.com/djiwondee/mac2mqtt-ha#license-and-credits")!)
            Spacer()
            Toggle("Show in menu bar", isOn: $model.showInMenuBar)
            Text(model.showInMenuBar
                 ? "The service runs without the app. Without the symbol, open the app from Applications to reach these settings."
                 : "Open the app from Applications to reach these settings. It quits when you close this window.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .padding(.top, 60)
        .padding(.bottom, 20)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
    }
}
