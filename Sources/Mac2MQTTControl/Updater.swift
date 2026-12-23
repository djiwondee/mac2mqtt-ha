import AppKit
import Foundation
import Mac2MQTTCore

enum UpdateError: LocalizedError {
    case badResponse(Int)
    case rateLimited(Date?)
    case invalidBundle(String)
    case installFailed(String)

    var errorDescription: String? {
        switch self {
        case .badResponse(let code): return String(localized: "GitHub responded with status \(code).")
        case .rateLimited(let reset):
            guard let reset, reset > Date() else { return String(localized: "GitHub allows only a limited number of update checks per hour from your network. Please try again later.") }
            let time = reset.formatted(date: .omitted, time: .shortened)
            return String(localized: "GitHub allows only a limited number of update checks per hour from your network. Please try again after \(time).")
        case .invalidBundle(let why): return String(localized: "The downloaded app is invalid: \(why)")
        case .installFailed(let why): return String(localized: "Installation failed: \(why)")
        }
    }
}

/// Looks for new versions on GitHub and replaces the app.
/// Steps: download the release zip -> unpack -> check signature and bundle -> a small script waits until
/// this app has quit, replaces the bundle and starts it again. The new app then brings the runtime
/// (service and Now Playing helper) up to date itself (see syncRuntimeIfBundleChanged).
enum Updater {
    static let repo = "djiwondee/mac2mqtt-ha"

    static let currentVersion = appVersion

    /// "Include betas" in About. Until the user chooses, betas are offered only while a beta runs.
    static var includeBetas: Bool {
        get { AppVersion.offersBetas(choice: UserDefaults.standard.object(forKey: "updateIncludeBetas") as? Bool, current: currentVersion) }
        set { UserDefaults.standard.set(newValue, forKey: "updateIncludeBetas") }
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let candidate = AppVersion(candidate), let current = AppVersion(current) else { return false }
        return candidate > current
    }

    /// Das neueste Release mit einer Datei für den Prozessor dieses Macs; nil, wenn es keines gibt.
    /// Betas count only with includeBetas.
    static func fetchLatest() async throws -> ReleaseInfo? {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases?per_page=30")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Mac2MQTT-HA-Updater", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        // Ohne Anmeldung erlaubt GitHub 60 Anfragen pro Stunde und Netzwerk. Eine Antwort „nicht
        // geändert“ (304) zählt nicht mit; dafür merkt sich die App die letzte Liste und ihr ETag.
        let cache = cacheDirectory()
        let cachedData = try? Data(contentsOf: cache.appendingPathComponent("releases.json"))
        if cachedData != nil, let etag = try? String(contentsOf: cache.appendingPathComponent("releases.etag"), encoding: .utf8) {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        let (body, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        let data: Data
        switch http?.statusCode ?? 0 {
        case 200:
            data = body
            try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
            try? body.write(to: cache.appendingPathComponent("releases.json"))
            if let etag = http?.value(forHTTPHeaderField: "ETag") {
                try? etag.write(to: cache.appendingPathComponent("releases.etag"), atomically: true, encoding: .utf8)
            }
        case 304 where cachedData != nil:
            data = cachedData!
        case 403, 429:
            // Limit erreicht, etwa weil viele Geräte im Netz (oder hinter iCloud Privat-Relay) dieselbe
            // Adresse teilen: Der Atom-Feed derselben Releases hat kein solches Limit.
            AppLog.write("Update check: GitHub API limit reached, reading the release feed instead", .warning)
            if let feed = try? await fetchFeed() { return feed }
            let reset = http?.value(forHTTPHeaderField: "x-ratelimit-reset").flatMap(TimeInterval.init).map(Date.init(timeIntervalSince1970:))
            throw UpdateError.rateLimited(reset)
        case let status:
            throw UpdateError.badResponse(status)
        }
        return try ReleaseInfo.newest(inReleases: data, for: .current, includePrereleases: includeBetas)
    }

    private static func fetchFeed() async throws -> ReleaseInfo? {
        var request = URLRequest(url: URL(string: "https://github.com/\(repo)/releases.atom")!)
        request.setValue("Mac2MQTT-HA-Updater", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.badResponse(0) }
        return ReleaseInfo.newest(inAtomFeed: data, repo: repo, for: .current, includePrereleases: includeBetas)
    }

    private static func cacheDirectory() -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "Mac2MQTT-HA")
    }

    /// Downloads, checks and installs the version. On success it quits this app (the script starts the new one).
    /// `progress` reports each step for the progress window; cancelling the task stops the download.
    @MainActor
    static func install(_ release: ReleaseInfo, progress: @escaping @MainActor (UpdateStage) -> Void) async throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("mac2mqtt-update-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)

        var handedOver = false   // after that the update script owns the folder
        defer { if !handedOver { try? fm.removeItem(at: work) } }

        progress(.downloading(received: 0, total: 0))
        let reporter = DownloadProgressDelegate { received, total in
            Task { @MainActor in progress(.downloading(received: received, total: total)) }
        }
        let (downloaded, response) = try await URLSession.shared.download(from: release.zipURL, delegate: reporter)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw UpdateError.badResponse(status) }
        let zip = work.appendingPathComponent(release.zipURL.lastPathComponent)
        try fm.moveItem(at: downloaded, to: zip)
        try Task.checkCancellation()

        progress(.checking)
        let unpacked = work.appendingPathComponent("neu")
        // Off the main thread, so the window keeps drawing while ditto unpacks.
        let (code, out) = await Task.detached { run("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path]) }.value
        guard code == 0 else { throw UpdateError.installFailed(String(localized: "Unpacking: \(out)")) }
        let newApp = unpacked.appendingPathComponent("\(AppIdentity.current.name).app")

        // First the signature, before anything else reads the download or the quarantine is removed.
        // It is required even if this app is a local build without a certificate.
        do {
            try await Task.detached { try UpdateSignature.check(app: newApp) }.value
        } catch UpdateSignature.Failure.notFromThisProject {
            throw UpdateError.invalidBundle(String(localized: "it is not signed with the certificate of this project"))
        } catch UpdateSignature.Failure.damaged(let status) {
            throw UpdateError.invalidBundle(String(localized: "its signature is damaged or it was changed after signing (code \(Int(status)))"))
        }

        // Check: same app, newer version, service included, matching processor
        guard let info = NSDictionary(contentsOf: newApp.appendingPathComponent("Contents/Info.plist")) else {
            throw UpdateError.invalidBundle(String(localized: "\("Info.plist") is missing"))
        }
        guard info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else {
            throw UpdateError.invalidBundle(String(localized: "different bundle ID"))
        }
        let newVersion = info["CFBundleShortVersionString"] as? String ?? "0"
        guard isNewer(newVersion, than: currentVersion) else {
            throw UpdateError.invalidBundle(String(localized: "version \(newVersion) is not newer than \(currentVersion)"))
        }
        for file in ["Contents/MacOS/\(AppIdentity.appExecutable)", "Contents/Resources/\(AppIdentity.serviceExecutable)"] {
            guard fm.fileExists(atPath: newApp.appendingPathComponent(file).path) else {
                throw UpdateError.invalidBundle(String(localized: "\(file) is missing"))
            }
        }
        let needed = MacArchitecture.current == .arm ? NSBundleExecutableArchitectureARM64 : NSBundleExecutableArchitectureX86_64
        guard Bundle(url: newApp)?.executableArchitectures?.contains(NSNumber(value: needed)) == true else {
            throw UpdateError.invalidBundle(String(localized: "built for a different processor"))
        }
        _ = run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", newApp.path])

        let target = Bundle.main.bundleURL.resolvingSymlinksInPath()
        guard fm.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
            throw UpdateError.installFailed(String(localized: "No write permission for \(target.deletingLastPathComponent().path)"))
        }

        // Swap only once this app has quit; on failure put the old app back.
        // Runs as its own launchd job, because macOS ends the app's child processes when it quits.
        // The job runs only once (WORK is the marker) and then removes itself.
        try Task.checkCancellation()
        progress(.installing)
        let label = "\(AppIdentity.current.bundleID).update.\(UUID().uuidString.prefix(8))"
        let script = """
        APP="$1"; NEW="$2"; PID="$3"; WORK="$4"; LABEL="$5"
        if [ -d "$WORK" ]; then
          while kill -0 "$PID" 2>/dev/null; do sleep 0.2; done
          rm -rf "$APP.alt"
          if mv "$APP" "$APP.alt" && mv "$NEW" "$APP"; then
            rm -rf "$APP.alt"
          else
            [ -d "$APP" ] || mv "$APP.alt" "$APP"
          fi
          rm -rf "$WORK"
          sleep 0.5
          open "$APP"
        fi
        /bin/launchctl remove "$LABEL"
        """
        let (submitCode, submitOut) = run("/bin/launchctl", ["submit", "-l", label, "--", "/bin/sh", "-c", script, "mac2mqtt-update",
                                                              target.path, newApp.path, String(ProcessInfo.processInfo.processIdentifier),
                                                              work.path, label])
        guard submitCode == 0 else { throw UpdateError.installFailed("launchctl submit: \(submitOut)") }
        handedOver = true
        AppLog.write("Update: \(release.version) downloaded and checked, replacing the app")
        UserDefaults.standard.set(release.version, forKey: "updateInstallingVersion")
        NSApp.terminate(nil)
    }
}

/// Nach einem Update (oder wenn die App von Hand ersetzt wurde): Dienst und Helfer aus dem Bundle
/// installieren und den Dienst neu starten – aber nur, wenn er schon eingerichtet ist.
@MainActor
func syncRuntimeIfBundleChanged() {
    let fm = FileManager.default
    guard fm.fileExists(atPath: Paths.plistPath),
          let bundledDaemon = bundledResourcePath(AppIdentity.serviceExecutable), fm.fileExists(atPath: bundledDaemon) else { return }
    var changed = filesDiffer(bundledDaemon, Paths.daemonPath)
    if let lib = bundledResourcePath(Paths.nowPlayingLibName), fm.fileExists(atPath: lib) {
        changed = changed || filesDiffer(lib, "\(Paths.appDir)/\(Paths.nowPlayingLibName)")
    }
    guard changed else { return setDaemonIconIfNeeded() }
    if installBundledRuntimeIfNeeded() == nil {
        let state = serviceState()
        // Änderungen am LaunchAgent wirken erst, wenn launchd ihn neu lädt.
        if (try? String(contentsOfFile: Paths.plistPath, encoding: .utf8)) != launchAgentPlist(), writeLaunchAgentPlist() == nil {
            if state != .stopped { _ = loadService() }
        } else if state != .stopped {
            _ = run("/bin/launchctl", ["kickstart", "-k", "gui/\(getuid())/\(AppIdentity.current.serviceLabel)"])
        }
    }
}
