import AppKit
import Mac2MQTTCore

/// Follows the start, the end and the switching of apps through the notifications of macOS. Nothing
/// runs in between, and without monitored apps the service does not create this at all.
/// Use only on the main thread, where macOS reports the changes.
final class AppMonitor: NSObject, @unchecked Sendable {
    private var state: AppMonitorState
    private let onChange: ([String: String]) -> Void
    private var runningObservation: NSKeyValueObservation?

    /// - Parameter onChange: gets all states, at once and then after every change.
    init(apps: [MonitoredApp], language: Language, onChange: @escaping ([String: String]) -> Void) {
        state = AppMonitorState(apps: apps, language: language)
        self.onChange = onChange
        super.init()
        let workspace = NSWorkspace.shared
        // The launch and quit notifications leave out apps without a Dock icon; this list has them.
        runningObservation = workspace.observe(\.runningApplications) { [weak self] _, _ in self?.update() }
        workspace.notificationCenter.addObserver(self, selector: #selector(appActivated),
                                                 name: NSWorkspace.didActivateApplicationNotification, object: nil)
        read(front: workspace.frontmostApplication)
        onChange(state.statuses)
    }

    @objc private func appActivated(_ notification: Notification) {
        update(front: notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
    }

    private func update(front: NSRunningApplication? = nil) {
        let before = state
        read(front: front ?? NSWorkspace.shared.frontmostApplication)
        if state != before { onChange(state.statuses) }
    }

    private func read(front: NSRunningApplication?) {
        state.setRunning(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        state.setActive(front?.bundleIdentifier)
    }
}

/// Name of an installed app as the Finder shows it, without ".app".
func installedAppName(bundleID: String) -> String? {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
    let name = FileManager.default.displayName(atPath: url.path)
    return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
}
