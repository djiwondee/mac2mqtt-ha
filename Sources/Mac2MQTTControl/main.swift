import AppKit
import SwiftUI
import Foundation
import Mac2MQTTCore
import Mac2MQTTKeychain
import UserNotifications
import Yams

enum Paths {
    static let home = NSHomeDirectory()
    static let appDir = AppIdentity.current.supportDirectory()
    /// macOS shows this file name in Login Items, see AppIdentity.serviceFileName.
    static let daemonPath = "\(appDir)/\(AppIdentity.current.serviceFileName)"
    /// Earlier names of the installed service and its lock file.
    static let oldServiceFiles = AppIdentity.previousServiceFileNames.map { "\(appDir)/\($0)" } + ["\(appDir)/mac2mqttd.lock"]
    static let nowPlayingLibName = "libMac2MQTTNowPlaying.dylib"
    static let configPath = "\(appDir)/mac2mqtt.yaml"
    static let plistPath = AppIdentity.current.launchAgentPath()
    static let logsPath = AppIdentity.current.logPath()
}

@discardableResult
func run(_ command: String, _ args: [String]) -> (Int32, String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: command)
    process.arguments = args
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    do {
        try process.run()
    } catch {
        return (-1, "Failed to run \(command): \(error.localizedDescription)")
    }
    process.waitUntilExit()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    let output = String(data: data, encoding: .utf8) ?? ""
    return (process.terminationStatus, output)
}

func ensureBaseFiles() {
    _ = run("/bin/mkdir", ["-p", Paths.appDir])
    _ = run("/bin/mkdir", ["-p", "\(Paths.home)/Library/LaunchAgents"])
    _ = run("/bin/mkdir", ["-p", "\(Paths.home)/Library/Logs"])
}

func bundledResourcePath(_ name: String) -> String? {
    Bundle.main.resourceURL?.appendingPathComponent(name).path
}

func filesDiffer(_ firstPath: String, _ secondPath: String) -> Bool {
    guard let first = try? Data(contentsOf: URL(fileURLWithPath: firstPath)),
          let second = try? Data(contentsOf: URL(fileURLWithPath: secondPath)) else {
        return true
    }
    return first != second
}

/// Gibt der Programmdatei des Dienstes das App-Symbol, damit es in den Anmeldeobjekten erscheint.
/// Der Schlüssel AssociatedBundleIdentifiers wirkt nur mit einer Team-ID, also nicht bei Ad-hoc-Signatur.
/// Das Symbol liegt neben dem eigentlichen Inhalt der Datei; filesDiffer sieht es nicht.
func setDaemonIconIfNeeded() {
    guard getxattr(Paths.daemonPath, XATTR_RESOURCEFORK_NAME, nil, 0, 0, 0) <= 0,
          let path = bundledResourcePath("AppIcon.icns"), let icon = NSImage(contentsOfFile: path) else { return }
    NSWorkspace.shared.setIcon(icon, forFile: Paths.daemonPath, options: [])
}

func installBundledRuntimeIfNeeded() -> String? {
    let fm = FileManager.default

    guard let bundledDaemon = bundledResourcePath(AppIdentity.serviceExecutable) else {
        return String(localized: "Bundled daemon not found. Please rebuild the app.")
    }

    do {
        if !fm.fileExists(atPath: Paths.daemonPath) {
            try fm.copyItem(atPath: bundledDaemon, toPath: Paths.daemonPath)
            _ = run("/bin/chmod", ["755", Paths.daemonPath])
        } else if filesDiffer(bundledDaemon, Paths.daemonPath) {
            try fm.removeItem(atPath: Paths.daemonPath)
            try fm.copyItem(atPath: bundledDaemon, toPath: Paths.daemonPath)
            _ = run("/bin/chmod", ["755", Paths.daemonPath])
        }
        setDaemonIconIfNeeded()

        // Now Playing helper (the service loads it through /usr/bin/perl)
        if let bundledLib = bundledResourcePath(Paths.nowPlayingLibName), fm.fileExists(atPath: bundledLib) {
            let target = "\(Paths.appDir)/\(Paths.nowPlayingLibName)"
            if !fm.fileExists(atPath: target) || filesDiffer(bundledLib, target) {
                try? fm.removeItem(atPath: target)
                try fm.copyItem(atPath: bundledLib, toPath: target)
            }
        }

        if !fm.fileExists(atPath: Paths.configPath) {
            if let bundledConfig = bundledResourcePath("mac2mqtt.yaml.example"), fm.fileExists(atPath: bundledConfig) {
                try fm.copyItem(atPath: bundledConfig, toPath: Paths.configPath)
            } else {
                let yaml = try YAMLEncoder().encode(defaultConfig())
                try yaml.write(toFile: Paths.configPath, atomically: true, encoding: .utf8)
            }
            restrictConfigPermissions()
        }
    } catch {
        return String(localized: "Runtime installation failed: \(error.localizedDescription)")
    }

    return nil
}

func defaultConfig() -> AppConfig {
    AppConfig(
        computerName: Host.current().localizedName?.replacingOccurrences(of: " ", with: "-").lowercased() ?? "my-macbook",
        mqtt: .init(host: "127.0.0.1", port: 1883, username: nil, password: nil, useTLS: false, keepAliveSeconds: 30),
        topics: .init(base: "mac2mqtt")
    )
}

func loadConfig() -> AppConfig {
    let path = Paths.configPath
    guard FileManager.default.fileExists(atPath: path),
          let content = try? String(contentsOfFile: path, encoding: .utf8),
          let cfg = try? YAMLDecoder().decode(AppConfig.self, from: content) else {
        return defaultConfig()
    }
    return cfg
}

func saveConfig(_ config: AppConfig) -> String? {
    do {
        let yaml = try YAMLEncoder().encode(config)
        try yaml.write(toFile: Paths.configPath, atomically: true, encoding: .utf8)
        restrictConfigPermissions()
        return nil
    } catch {
        return String(localized: "The configuration could not be saved: \(error.localizedDescription)")
    }
}

/// Config nur für den eigenen Benutzer lesbar machen.
func restrictConfigPermissions() {
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Paths.configPath)
}

/// Passwort in den Schlüsselbund, der Rest in die YAML. Scheitert der Schlüsselbund, bleibt die YAML unverändert.
func saveSettings(_ config: AppConfig) -> String? {
    do {
        if let password = config.mqtt.password, !password.isEmpty {
            try MQTTPassword.save(password)
        } else {
            try MQTTPassword.delete()
        }
    } catch {
        return String(localized: "The password could not be saved: \(error.localizedDescription)")
    }
    var stored = config
    stored.mqtt.password = nil
    return saveConfig(stored)
}

/// Übernimmt einmalig ein Klartext-Passwort aus der YAML in den Schlüsselbund – erst wenn der
/// installierte Dienst aktuell ist, denn ältere Versionen lesen nur die YAML.
func movePasswordToKeychainIfNeeded() -> String? {
    let config = loadConfig()
    guard let password = config.mqtt.password, !password.isEmpty,
          let bundledDaemon = bundledResourcePath(AppIdentity.serviceExecutable),
          !filesDiffer(bundledDaemon, Paths.daemonPath) else { return nil }
    return saveSettings(config)
}

func launchAgentPlist() -> String {
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
        <key>Label</key>
        <string>\(AppIdentity.current.serviceLabel)</string>
        <key>ProgramArguments</key>
        <array>
            <string>\(Paths.daemonPath)</string>
            <string>--config</string>
            <string>\(Paths.configPath)</string>
        </array>
        <key>WorkingDirectory</key>
        <string>\(Paths.appDir)</string>
        <key>RunAtLoad</key>
        <true/>
        <key>KeepAlive</key>
        <true/>
        <key>StandardOutPath</key>
        <string>\(Paths.logsPath)</string>
        <key>StandardErrorPath</key>
        <string>\(Paths.logsPath)</string>
    </dict>
    </plist>
    """
}

func writeLaunchAgentPlist() -> String? {
    do {
        try launchAgentPlist().write(toFile: Paths.plistPath, atomically: true, encoding: .utf8)
        for old in Paths.oldServiceFiles { try? FileManager.default.removeItem(atPath: old) }   // nothing refers to them any more
        return nil
    } catch {
        return String(localized: "The LaunchAgent plist could not be written: \(error.localizedDescription)")
    }
}

enum ServiceState {
    case stopped      // nicht in launchd geladen
    case notRunning   // geladen, aber der Prozess läuft nicht (z. B. Absturz beim Start)
    case running
}

func serviceState(_ label: String = AppIdentity.current.serviceLabel) -> ServiceState {
    let (code, out) = run("/bin/launchctl", ["print", "gui/\(getuid())/\(label)"])
    guard code == 0 else { return .stopped }
    return out.contains("\n\tstate = running") ? .running : .notRunning
}

/// Beendet den Dienst und wartet darauf: bootout kehrt evtl. vorher zurück, ein bootstrap würde dann scheitern.
func unloadService(_ label: String = AppIdentity.current.serviceLabel) {
    _ = run("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"])
    for _ in 0..<50 where serviceState(label) != .stopped { usleep(100_000) }
}

/// Lädt den Dienst (neu) in launchd; RunAtLoad startet ihn dabei. Gibt bei Misserfolg den Fehlertext zurück.
func loadService(_ label: String = AppIdentity.current.serviceLabel, plist: String = Paths.plistPath) -> String? {
    let domain = "gui/\(getuid())"
    unloadService(label)
    _ = run("/bin/launchctl", ["enable", "\(domain)/\(label)"])
    var (code, out) = run("/bin/launchctl", ["bootstrap", domain, plist])
    // launchd baut den alten Dienst manchmal noch ab, obwohl er schon als entladen gilt.
    for _ in 0..<3 where code != 0 {
        usleep(700_000)
        (code, out) = run("/bin/launchctl", ["bootstrap", domain, plist])
    }
    return code == 0 ? nil : out.trimmingCharacters(in: .whitespacesAndNewlines)
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
    private var statusItem: NSStatusItem?
    private var statusTimer: Timer?
    /// Symbol in der Menüleiste. Ohne Symbol öffnet die App beim Start die Einstellungen und
    /// beendet sich mit dem Fenster; der Dienst läuft so oder so weiter.
    private var showInMenuBar: Bool {
        get { UserDefaults.standard.object(forKey: "showInMenuBar") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "showInMenuBar") }
    }
    private var settingsWindow: NSWindow?
    private var settingsModel: SettingsModel?
    private var updateTimer: Timer?
    private var updateMenuItem: NSMenuItem?
    private var progressWindow: UpdateProgressWindow?
    private var availableRelease: ReleaseInfo?
    private var updateBusy = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Read before logUpdateResult clears it: the update script reopens the app by itself.
        let reopenedAfterUpdate = UserDefaults.standard.string(forKey: "updateInstallingVersion") != nil
        ensureBaseFiles()
        let migrationError = Migration(installRuntime: installBundledRuntimeIfNeeded, writeLaunchAgent: writeLaunchAgentPlist).runIfNeeded()
        if migrationError == nil { syncRuntimeIfBundleChanged() }
        logUpdateResult()
        if showInMenuBar { buildMenu() }
        refreshStateTitle()
        if Bundle.main.bundleIdentifier != nil {
            try? AppLocation.write(Bundle.main.bundlePath, toDirectory: Paths.appDir)
            UNUserNotificationCenter.current().delegate = self
            UserNotifications.requestPermission()
        }
        if let migrationError {
            showAlert(String(localized: "Moving the settings from Mac2MQTT failed"), migrationError)
        } else if let error = movePasswordToKeychainIfNeeded() {
            showAlert(String(localized: "The password was not moved to the keychain"), error)
        }
        // Someone who opens the app wants to do something in it, so the window opens right away.
        // Not at login and not after an update, which start the app without anyone asking for it.
        if !FileManager.default.fileExists(atPath: Paths.plistPath) {
            // First start: begin with the connection to the broker.
            UserDefaults.standard.set(SettingsPane.connection.rawValue, forKey: "settingsPane")
            openSettings()
        } else if !showInMenuBar || !(launchedAsLoginItem || reopenedAfterUpdate) {
            // A running service starts with the overview; otherwise Connection shows why and can start it.
            let pane: SettingsPane = serviceState() == .running ? .overview : .connection
            UserDefaults.standard.set(pane.rawValue, forKey: "settingsPane")
            openSettings()
        }
        // Automatisch nach Updates suchen: kurz nach dem Start, danach alle 24 Stunden
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.checkForUpdates(interactive: false) }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkForUpdates(interactive: false) }
        }
    }

    /// Whether macOS started the app as a login item (System Settings → General → Login Items).
    /// The open event that says so is only current while the app finishes launching.
    private var launchedAsLoginItem = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return }
        launchedAsLoginItem = event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    /// Nach einem Update: festhalten, ob die neue Version läuft oder das Skript die alte zurückgelegt hat.
    private func logUpdateResult() {
        let defaults = UserDefaults.standard
        guard let expected = defaults.string(forKey: "updateInstallingVersion") else { return }
        defaults.removeObject(forKey: "updateInstallingVersion")
        if expected == Updater.currentVersion {
            AppLog.write("Update: now running \(expected)")
        } else {
            AppLog.write("Update to \(expected) failed, \(Updater.currentVersion) was kept", .error)
        }
    }

    /// Erneutes Öffnen aus „Programme“ oder Spotlight, während die App schon läuft.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    /// Klick auf die Mitteilung über ein Update.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.notification.request.identifier == "update" else { return }
        await MainActor.run {
            if let release = availableRelease { offer(release) } else { checkForUpdates(interactive: true) }
        }
    }

    /// Auch anzeigen, wenn gerade ein Fenster dieser App vorne ist.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    private func buildMenu() {
        guard statusItem == nil else { return }
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.statusItem = statusItem
        statusItem.button?.image = IconMotif.menuBarImage()
        statusItem.button?.imagePosition = .imageOnly
        statusItem.button?.title = ""

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: String(localized: "Status: \("…")"), action: nil, keyEquivalent: ""))
        menu.addItem(.separator())
        // Nur die Standard-Tastenkürzel ⌘, und ⌘Q; ⌘S und ⌘X gehören bei Apple zu Sichern und Ausschneiden.
        menu.addItem(NSMenuItem(title: String(localized: "Start Service"), action: #selector(startService), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: String(localized: "Stop Service"), action: #selector(stopService), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: String(localized: "Restart Service"), action: #selector(restartService), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: String(localized: "Settings…"), action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: String(localized: "Open Log"), action: #selector(openLog), keyEquivalent: ""))
        menu.addItem(.separator())
        let update = NSMenuItem(title: availableRelease.map { String(localized: "Install Update \($0.version)…") }
                                    ?? String(localized: "Check for Updates…"), action: #selector(updateMenuClicked), keyEquivalent: "")
        menu.addItem(update)
        updateMenuItem = update
        let version = NSMenuItem(title: String(localized: "Version \(Updater.currentVersion)"), action: nil, keyEquivalent: "")
        version.isEnabled = false
        menu.addItem(version)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: String(localized: "Quit \(AppIdentity.current.name)"), action: #selector(quitApp), keyEquivalent: "q"))

        menu.items.forEach { $0.target = self }
        menu.delegate = self
        statusItem.menu = menu
    }

    /// Der Status ist nur im offenen Menü zu sehen, also reicht eine Abfrage beim Öffnen.
    func menuWillOpen(_ menu: NSMenu) {
        refreshStateTitle()
    }

    private func removeMenu() {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
        updateMenuItem = nil
    }

    private func setStatus(_ text: String) {
        statusItem?.menu?.items.first?.title = String(localized: "Status: \(text)")
    }

    private func refreshStateTitle() {
        let (text, health) = statusText()
        setStatus(text)
        settingsModel?.status = text
        settingsModel?.health = health
    }

    private func statusText() -> (String, ServiceHealth) {
        switch serviceState() {
        case .running:
            let connected = ConnectionStatus.read(fromDirectory: Paths.appDir)?.state == .connected
            return (runningStatus(), connected ? .good : .warning)
        case .notRunning: return (String(localized: "not running – see Log"), .warning)
        case .stopped: return (String(localized: "stopped"), .off)
        }
    }

    private func runningStatus() -> String {
        guard let status = ConnectionStatus.read(fromDirectory: Paths.appDir) else { return String(localized: "running") }
        switch status.state {
        case .connecting: return String(localized: "connecting to \(status.broker) …")
        case .connected: return String(localized: "connected to \(status.broker)")
        case .disconnected: return String(localized: "no connection to \(status.broker) – see Log")
        case .rejected: return String(localized: "\(status.broker) rejects user or password")
        }
    }

    @objc private func startService() {
        launchService()
    }

    /// false, wenn der Start scheiterte; der Fehler wurde dann schon angezeigt.
    @discardableResult
    private func launchService() -> Bool {
        if let installError = installBundledRuntimeIfNeeded() {
            showAlert(String(localized: "Installation error"), installError)
            return false
        }
        if let err = writeLaunchAgentPlist() {
            showAlert(String(localized: "Error"), err)
            return false
        }
        if let error = loadService() {
            refreshStateTitle()
            showAlert(String(localized: "The service could not be started"), error)
            return false
        }
        // Ein Absturz direkt nach dem Start (z. B. ungültige Config) zeigt sich erst kurz danach.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            refreshStateTitle()
            if serviceState() == .notRunning {
                showAlert(String(localized: "The service is not running"), String(localized: "The service was started but quit again immediately. The cause is shown under “Open Log” in the menu."))
            }
        }
        return true
    }

    @objc private func stopService() {
        unloadService()
        refreshStateTitle()
    }

    @objc private func restartService() {
        stopService()
        startService()
    }

    @objc private func openSettings() {
        // Auch im Dock abgelegt gilt als offen, sonst gingen die Eingaben verloren.
        if let settingsWindow, settingsWindow.isVisible || settingsWindow.isMiniaturized {
            bringToFront(settingsWindow)
            return
        }
        var cfg = loadConfig()
        if (cfg.mqtt.password ?? "").isEmpty {
            do { cfg.mqtt.password = try MQTTPassword.read() } catch {
                // Nicht mit leerem Feld öffnen: Speichern würde das Passwort sonst löschen.
                showAlert(String(localized: "The password could not be read"), error.localizedDescription)
                return
            }
        }
        let (status, health) = statusText()
        let model = SettingsModel(config: cfg, status: status, health: health,
                                  onSave: { [weak self] in self?.save($0) },
                                  onCheckForUpdates: { [weak self] in self?.updateMenuClicked() },
                                  showInMenuBar: showInMenuBar)
        model.availableUpdate = availableRelease?.version
        model.onStartService = { [weak self] in self?.startService() }
        model.onOpenLog = { [weak self] in self?.openLog() }
        model.onIncludeBetasChanged = { [weak self] in
            AppLog.write("Update check: betas \(Updater.includeBetas ? "included" : "not included")")
            self?.checkForUpdates(interactive: false)
        }
        model.onShowInMenuBarChanged = { [weak self] show in
            self?.showInMenuBar = show
            if show { self?.buildMenu(); self?.refreshStateTitle() } else { self?.removeMenu() }
        }
        // Nach Apples Richtlinien: kein Minimieren und kein Zoomen für ein Einstellungsfenster.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 600),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.contentViewController = NSHostingController(rootView: SettingsView(model: model))
        window.isReleasedWhenClosed = false   // gehört ARC, sonst doppelt freigegeben
        window.toolbar = NSToolbar()          // damit die Seitenleiste bis oben reicht, wie in den Systemeinstellungen
        window.toolbarStyle = .unified
        window.setContentSize(NSSize(width: 820, height: 600))
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        window.delegate = self
        window.center()
        settingsModel = model
        // Nur solange das Fenster offen ist: Der Status ändert sich nach dem Speichern von selbst.
        statusTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshStateTitle() }
        }
        bringToFront(window)
        settingsWindow = window
    }

    /// Reine Menüleisten-Apps werden beim Klick ins Menü nicht aktiv: Ohne activate
    /// öffnet sich das Fenster hinter der App, die gerade vorne ist.
    private func bringToFront(_ window: NSWindow) {
        window.collectionBehavior.insert(.moveToActiveSpace)
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        // Greift auch, wenn macOS die Aktivierung verzögert oder ablehnt.
        window.orderFrontRegardless()
    }

    /// Wird bei jeder Änderung im Fenster aufgerufen (gesammelt), nicht über einen Knopf.
    private func save(_ config: AppConfig) {
        if let error = saveSettings(config) {
            showAlert(String(localized: "Error"), error)
            return
        }
        // Der Dienst liest die Konfiguration nur beim Start.
        if serviceState() != .stopped {
            stopService()
            launchService()
        }
        refreshStateTitle()
    }

    /// Offenes Textfeld übernehmen, gesammelte Änderungen sofort speichern.
    func windowWillClose(_ notification: Notification) {
        guard (notification.object as? NSWindow) === settingsWindow else { return }
        settingsWindow?.makeFirstResponder(nil)
        statusTimer?.invalidate()
        statusTimer = nil
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            settingsModel?.applyNow()
            // Noch nie eingerichtet: einmal fragen, statt den Dienst ungefragt zu starten.
            if !FileManager.default.fileExists(atPath: Paths.plistPath), !loadConfig().mqtt.host.isEmpty, askToStartService() {
                startService()
            }
            settingsModel = nil
            if !showInMenuBar { NSApp.terminate(nil) }
        }
    }

    private func askToStartService() -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Start the service now?")
        alert.informativeText = String(localized: "The configuration has been saved. This Mac is only connected to the MQTT broker while the service is running; from then on it starts automatically at every login.")
        alert.addButton(withTitle: String(localized: "Start Service"))
        alert.addButton(withTitle: String(localized: "Later"))
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Öffnet das Protokoll im Standardprogramm für .log-Dateien, normalerweise „Konsole“.
    @objc private func openLog() {
        let log = URL(fileURLWithPath: Paths.logsPath)
        if !FileManager.default.fileExists(atPath: log.path) {
            showAlert(String(localized: "Open Log"), String(localized: "There are no log entries yet."))
        } else if !NSWorkspace.shared.open(log) {
            NSWorkspace.shared.activateFileViewerSelecting([log])
        }
    }

    @objc private func updateMenuClicked() {
        if let progressWindow { progressWindow.show(); return }   // an update is already running
        if let release = availableRelease {
            offer(release)
        } else {
            checkForUpdates(interactive: true)
        }
    }

    /// interactive = vom Menü ausgelöst (dann auch „aktuell“/Fehler melden).
    private func checkForUpdates(interactive: Bool) {
        guard !updateBusy else { return }
        updateBusy = true
        Task { @MainActor in
            defer { updateBusy = false }
            do {
                guard let release = try await Updater.fetchLatest(), Updater.isNewer(release.version, than: Updater.currentVersion) else {
                    if interactive { AppLog.write("Update check: \(Updater.currentVersion) is up to date") }
                    availableRelease = nil
                    settingsModel?.availableUpdate = nil
                    updateMenuItem?.title = String(localized: "Check for Updates…")
                    if interactive { showAlert(String(localized: "No update"), String(localized: "Mac2MQTT for Home Assistant \(Updater.currentVersion) is up to date.")) }
                    return
                }
                if availableRelease?.version != release.version || interactive {
                    AppLog.write("Update check: \(release.version) is available (installed: \(Updater.currentVersion))")
                }
                availableRelease = release
                settingsModel?.availableUpdate = release.version
                updateMenuItem?.title = String(localized: "Install Update \(release.version)…")
                if interactive {
                    offer(release)
                } else if UserDefaults.standard.string(forKey: "updateAskedVersion") != release.version {
                    // Von selbst kein Fenster, das die Arbeit unterbricht: einmal pro Version eine Mitteilung.
                    UserDefaults.standard.set(release.version, forKey: "updateAskedVersion")
                    announce(release)
                }
            } catch {
                AppLog.write("Update check failed: \(error.localizedDescription)", .warning)
                if interactive { showAlert(String(localized: "Update check failed"), error.localizedDescription) }
            }
        }
    }

    private func announce(_ release: ReleaseInfo) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Update available")
        content.body = String(localized: "Mac2MQTT for Home Assistant \(release.version) is available. Click to see what is new.")
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "update", content: content, trigger: nil))
    }

    private func offer(_ release: ReleaseInfo) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Mac2MQTT for Home Assistant \(release.version) is available")
        alert.informativeText = String(localized: "You have version \(Updater.currentVersion).")
            + " " + String(localized: "The app restarts after the update, and the service is updated with it.")
        alert.accessoryView = ReleaseNotesView.make(release.notes)
        alert.addButton(withTitle: String(localized: "Install Update"))
        alert.addButton(withTitle: String(localized: "Later"))
        alert.addButton(withTitle: String(localized: "Release Notes"))
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            install(release)
        case .alertThirdButtonReturn:
            NSWorkspace.shared.open(release.pageURL)
        default:
            break
        }
    }

    /// Installs with a progress window: a bar while downloading, then a spinner; errors stay in the window.
    private func install(_ release: ReleaseInfo) {
        let window = progressWindow ?? UpdateProgressWindow(version: release.version)
        progressWindow = window
        var task: Task<Void, Never>?
        let finish = { [weak self] in
            window.close()
            self?.progressWindow = nil
            self?.updateMenuItem?.title = String(localized: "Install Update \(release.version)…")
        }
        window.model.onCancel = {
            task?.cancel()
            AppLog.write("Update to \(release.version) cancelled")
            finish()
        }
        window.model.onClose = finish
        window.model.onRetry = { [weak self] in self?.install(release) }
        updateMenuItem?.title = String(localized: "Installing Update…")
        window.show()
        task = Task { @MainActor in
            do {
                try await Updater.install(release) { window.model.stage = $0 }
            } catch is CancellationError {
            } catch let error as URLError where error.code == .cancelled {
            } catch {
                AppLog.write("Update to \(release.version) failed: \(error.localizedDescription)", .error)
                window.model.stage = .failed(error.localizedDescription)
            }
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func showAlert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

extension Language {
    /// Jede Sprache in sich selbst benannt, wie in den Systemeinstellungen.
    var displayName: String {
        switch self {
        case .english: "English"
        case .german: "Deutsch"
        }
    }
}

ScreenshotHelper.runIfRequested(CommandLine.arguments)
if CommandLine.arguments.contains("--notify") { UserNotifications.postFromStandardInput() }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
