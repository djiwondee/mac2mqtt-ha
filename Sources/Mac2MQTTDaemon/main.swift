import AppKit
import AudioToolbox
import CocoaMQTT
import CoreAudio
import CoreGraphics
import CryptoKit
import Darwin
import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import Mac2MQTTCore
import Mac2MQTTKeychain
import Network
import Yams

/// Ordner für Dienst, Now-Playing-Helfer, Config und Sperrdatei.
let supportDir = AppIdentity.current.supportDirectory()

enum ShellError: Error {
    case failed(String)
}

enum LogLevel: String {
    case notice = "Notice", warning = "Warning", error = "Error"
}

/// Kurzer Rechnername. gethostname statt ProcessInfo.hostName, weil das im DNS nachfragen kann.
let logHost: String = {
    var buffer = [CChar](repeating: 0, count: 256)
    guard gethostname(&buffer, buffer.count - 1) == 0 else { return "localhost" }
    let name = String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    return String(name.prefix { $0 != "." })
}()

/// Eine Zeile pro Ereignis im Stil von syslog:
/// 2026-01-31T12:00:00+01:00 rechner mac2mqtt-had[123] <Notice>: Text
func logMessage(_ message: String, _ level: LogLevel = .notice) {
    let time = Date().ISO8601Format(.init(timeZoneSeparator: .colon, timeZone: .current))
    let text = message.split(whereSeparator: \.isNewline).joined(separator: " ")
    logLock.lock()
    defer { logLock.unlock() }
    rotateLogIfNeeded()
    print("\(time) \(logHost) \(AppIdentity.serviceExecutable)[\(getpid())] <\(level.rawValue)>: \(text)")
    fflush(stdout)
}

private let logLock = NSLock()

/// Die Protokolldatei, auf die launchd die Ausgabe umleitet; nil im Terminal oder bei anderer Umleitung.
private let logRotation: LogRotation? = {
    var info = stat()
    var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    guard fstat(STDOUT_FILENO, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
          fcntl(STDOUT_FILENO, F_GETPATH, &buffer) == 0 else { return nil }
    let path = String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    guard path.hasSuffix("/\(AppIdentity.current.logName)") else { return nil }
    dup2(STDOUT_FILENO, STDERR_FILENO)   // Abstürze von Swift gehören ins selbe Protokoll
    return LogRotation(path: path)
}()

private func rotateLogIfNeeded() {
    var info = stat()
    guard let logRotation, fstat(STDOUT_FILENO, &info) == 0, info.st_size >= logRotation.maxBytes,
          (try? logRotation.rotate()) != nil else { return }
    // launchd hat die alte Datei geöffnet; die Ausgabe muss auf die neue zeigen.
    let fd = open(logRotation.path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0o644)
    guard fd >= 0 else { return }
    dup2(fd, STDOUT_FILENO)
    dup2(fd, STDERR_FILENO)
    close(fd)
    DispatchQueue.global(qos: .utility).async { logRotation.compressNewest() }
}

@discardableResult
func runProcess(_ launchPath: String, _ args: [String], input: String? = nil) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: launchPath)
    process.arguments = args

    let outPipe = Pipe()
    let errPipe = Pipe()
    process.standardOutput = outPipe
    process.standardError = errPipe
    let inPipe = input.map { _ in Pipe() }
    if let inPipe { process.standardInput = inPipe }

    try process.run()
    if let input, let inPipe {
        try? inPipe.fileHandleForWriting.write(contentsOf: Data(input.utf8))
        try? inPipe.fileHandleForWriting.close()
    }
    process.waitUntilExit()

    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
    let output = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let err = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

    guard process.terminationStatus == 0 else {
        throw ShellError.failed("\(launchPath) failed: \(err)")
    }
    return output
}

// Abfragen laufen oft und deshalb direkt über Systemaufrufe: Ein Programmstart
// (osascript, pmset) kostet dafür ein Vielfaches an CPU-Zeit.

private func audioProperty<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                              _ scope: AudioObjectPropertyScope, _ initial: T) -> T? {
    var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    var value = initial
    var size = UInt32(MemoryLayout<T>.size)
    return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
}

/// CoreAudio meldet Änderungen (z. B. Kopfhörer eingesteckt) dann über einen eigenen Thread (NULL)
/// statt über die Haupt-Run-Loop und hängt nicht davon ab, was dort gerade läuft.
func useOwnThreadForAudioNotifications() {
    var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyRunLoop,
                                             mScope: kAudioObjectPropertyScopeGlobal,
                                             mElement: kAudioObjectPropertyElementMain)
    var runLoop: UnsafeRawPointer?
    let status = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                            UInt32(MemoryLayout<UnsafeRawPointer?>.size), &runLoop)
    if status != noErr { logMessage("Audio notifications could not be set up (\(status))", .warning) }
}

func defaultOutputDevice() -> AudioObjectID? {
    audioProperty(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice,
                  kAudioObjectPropertyScopeGlobal, AudioObjectID(kAudioObjectUnknown))
}

/// 0, wenn sich die Lautstärke des Ausgabegeräts nicht regeln lässt (z. B. HDMI).
func currentVolume() -> Int {
    guard let device = defaultOutputDevice(),
          let volume = audioProperty(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                     kAudioObjectPropertyScopeOutput, Float32(0)) else { return 0 }
    return Int((volume * 100).rounded())
}

func isMuted() -> Bool {
    guard let device = defaultOutputDevice() else { return false }
    return audioProperty(device, kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, UInt32(0)) == 1
}

func setVolume(_ value: Int) throws {
    let clamped = max(0, min(100, value))
    _ = try runProcess("/usr/bin/osascript", ["-e", "set volume output volume \(clamped)"])
}

func setMuted(_ value: Bool) throws {
    let script = value ? "set volume with output muted" : "set volume without output muted"
    for attempt in 1...2 {
        _ = try runProcess("/usr/bin/osascript", ["-e", script])
        if isMuted() == value { return }
        logMessage("Mute: state is not \(value) after attempt \(attempt), retrying", .warning)
        Thread.sleep(forTimeInterval: 0.2)
    }
    throw NSError(domain: "mac2mqtt", code: 1, userInfo: [NSLocalizedDescriptionKey: "mute=\(value) was not applied"])
}

extension MediaPlaybackCommand {
    var mediaRemoteValue: Int32 {
        switch self {
        case .play: 0
        case .pause: 1
        case .toggle: 2
        }
    }
}

final class MediaRemote: @unchecked Sendable {
    typealias IsPlayingBlock = @convention(block) (Bool) -> Void
    typealias GetIsPlaying = @convention(c) (DispatchQueue, AnyObject) -> Void
    typealias InfoBlock = @convention(block) (CFDictionary?) -> Void
    typealias GetNowPlayingInfo = @convention(c) (DispatchQueue, AnyObject) -> Void
    typealias SendCommand = @convention(c) (Int32, CFDictionary?) -> Void

    static let shared = MediaRemote()

    private let getIsPlaying: GetIsPlaying?
    private let getNowPlayingInfo: GetNowPlayingInfo?
    private let sendCommand: SendCommand?

    private init() {
        let framework = dlopen(
            "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",
            RTLD_NOW
        )

        if let symbol = framework.flatMap({ dlsym($0, "MRMediaRemoteGetNowPlayingApplicationIsPlaying") }) {
            getIsPlaying = unsafeBitCast(symbol, to: GetIsPlaying.self)
        } else {
            getIsPlaying = nil
        }

        if let symbol = framework.flatMap({ dlsym($0, "MRMediaRemoteGetNowPlayingInfo") }) {
            getNowPlayingInfo = unsafeBitCast(symbol, to: GetNowPlayingInfo.self)
        } else {
            getNowPlayingInfo = nil
        }

        if let symbol = framework.flatMap({ dlsym($0, "MRMediaRemoteSendCommand") }) {
            sendCommand = unsafeBitCast(symbol, to: SendCommand.self)
        } else {
            sendCommand = nil
        }
    }

    func isPlaying(timeout: TimeInterval = 1.0) -> Bool? {
        let assertionPlaying = isMediaPlaybackActiveByAssertions()
        if assertionPlaying == true {
            return true
        }

        return isPlayingFromMediaRemote(timeout: timeout) ?? assertionPlaying
    }

    func isPlayingFromMediaRemote(timeout: TimeInterval = 1.0) -> Bool? {
        let playbackRatePlaying = nowPlayingPlaybackRate(timeout: timeout).map { $0 > 0.01 }
        let applicationPlaying = nowPlayingApplicationIsPlaying(timeout: timeout)

        if playbackRatePlaying == nil && applicationPlaying == nil {
            return nil
        }

        return (playbackRatePlaying == true) || (applicationPlaying == true)
    }

    private func nowPlayingApplicationIsPlaying(timeout: TimeInterval = 1.0) -> Bool? {
        guard let getIsPlaying else { return nil }

        let semaphore = DispatchSemaphore(value: 0)
        var result: Bool?

        let callback: IsPlayingBlock = { playing in
            result = playing
            semaphore.signal()
        }
        let callbackObject = unsafeBitCast(callback, to: AnyObject.self)
        getIsPlaying(DispatchQueue.global(qos: .utility), callbackObject)

        guard semaphore.wait(timeout: .now() + timeout) == .success else {
            return nil
        }
        return result
    }

    func nowPlayingPlaybackRate(timeout: TimeInterval = 1.0) -> Double? {
        guard let getNowPlayingInfo else { return nil }

        let semaphore = DispatchSemaphore(value: 0)
        var result: Double?

        let callback: InfoBlock = { info in
            guard let info else {
                semaphore.signal()
                return
            }

            let dict = info as NSDictionary
            if let rate = dict["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? NSNumber {
                result = rate.doubleValue
            } else if let rate = dict["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? Double {
                result = rate
            } else if let rate = dict["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? String {
                result = Double(rate)
            }
            semaphore.signal()
        }

        let callbackObject = unsafeBitCast(callback, to: AnyObject.self)
        getNowPlayingInfo(DispatchQueue.global(qos: .utility), callbackObject)

        guard semaphore.wait(timeout: .now() + timeout) == .success else {
            return nil
        }
        return result
    }

    func send(_ command: MediaPlaybackCommand) -> Bool {
        guard let sendCommand else { return false }
        sendCommand(command.mediaRemoteValue, nil)
        return true
    }

    func isMediaPlaybackActiveByAssertions() -> Bool? {
        var result: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&result) == kIOReturnSuccess,
              let byProcess = result?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return nil }

        // Nur echte „Playing audio“-Zusicherungen von Apps (Browser, Player).
        // "resources: audio-out" (coreaudiod) und "Video Wake Lock" bleiben oft stehen, obwohl nichts läuft.
        return byProcess.values.joined().contains { assertion in
            (assertion[kIOPMAssertionNameKey] as? String)?.lowercased() == "playing audio" &&
                (assertion[kIOPMAssertionLevelKey] as? Int) != Int(kIOPMAssertionLevelOff)
        }
    }
}

/// Startet /usr/bin/perl mit libMac2MQTTNowPlaying.dylib und liest den Now-Playing-Zustand als JSON-Zeilen.
final class NowPlayingMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var buffer = Data()
    private var state: Bool?
    private var pid: Int32?
    private var bundleID: String?
    private var title: String?
    private var artist: String?
    private var lastUpdate = Date.distantPast
    private var failures = 0
    var onChange: (() -> Void)?

    /// Der Helfer meldet sich spätestens alle 30 s.
    private static let maxAge: TimeInterval = 75

    static func libraryPath() -> String? {
        let fm = FileManager.default
        let name = "libMac2MQTTNowPlaying.dylib"
        var dirs: [String] = []
        if let exe = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent().path { dirs.append(exe) }
        dirs.append(supportDir)
        return dirs.map { "\($0)/\(name)" }.first { fm.fileExists(atPath: $0) }
    }

    /// PID der aktuellen Now-Playing-App (nil, wenn unbekannt).
    var nowPlayingPID: Int32? {
        lock.lock(); defer { lock.unlock() }
        return Date().timeIntervalSince(lastUpdate) < Self.maxAge ? pid : nil
    }

    /// true/false, wenn der Helfer läuft und frisch gemeldet hat; sonst nil.
    var playing: Bool? {
        lock.lock(); defer { lock.unlock() }
        return Date().timeIntervalSince(lastUpdate) < Self.maxAge ? state : nil
    }

    /// nil, solange der Helfer nichts Frisches gemeldet hat.
    var media: MediaInfo? {
        lock.lock()
        let fresh = Date().timeIntervalSince(lastUpdate) < Self.maxAge
        let (title, artist, bundleID, pid) = (title, artist, bundleID, pid)
        lock.unlock()
        guard fresh else { return nil }
        guard title != nil || artist != nil else { return MediaInfo() }
        return MediaInfo(title: title, artist: artist, app: Self.appName(bundleID: bundleID, pid: pid))
    }

    private static func appName(bundleID: String?, pid: Int32?) -> String? {
        if let bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let name = FileManager.default.displayName(atPath: url.path)
            return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
        }
        return pid.flatMap { NSRunningApplication(processIdentifier: $0)?.localizedName }
    }

    func start() {
        guard let lib = Self.libraryPath() else {
            logMessage("Now Playing: libMac2MQTTNowPlaying.dylib not found, using fallback", .warning)
            return
        }
        let script = "use DynaLoader; my $l = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error(); " +
            "my $s = DynaLoader::dl_find_symbol($l, 'mac2mqtt_np_stream') or die 'symbol'; " +
            "&{DynaLoader::dl_install_xsub('main::np', $s)}();"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = ["-e", script, lib]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil; return }
            self?.consume(data)
        }
        p.terminationHandler = { [weak self] _ in
            guard let self else { return }
            self.lock.lock(); self.failures += 1; let f = self.failures; self.lock.unlock()
            logMessage("Now Playing: helper exited, restarting in \(min(60, 2 * f)) s", .warning)
            DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(min(60, 2 * f))) { self.start() }
        }
        do {
            try p.run()
            lock.lock(); process = p; lock.unlock()
            logMessage("Now Playing: helper started (\(lib))")
        } catch {
            logMessage("Now Playing: start failed: \(error)", .error)
        }
    }

    private func consume(_ data: Data) {
        lock.lock()
        buffer.append(data)
        var changed = false
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let playing = obj["playing"] as? Bool else { continue }
            failures = 0
            lastUpdate = Date()
            if let p = obj["pid"] as? Int, p > 0 { pid = Int32(p) } else { pid = nil }
            let new = (obj["title"] as? String, obj["artist"] as? String, obj["bundle"] as? String)
            if state != playing || new != (title, artist, bundleID) { changed = true }
            state = playing
            (title, artist, bundleID) = new
        }
        lock.unlock()
        if changed { onChange?() }
    }
}

struct BatteryStatus: Equatable {
    let percent: Int
    /// Netzteil oder USV statt Akku.
    let pluggedIn: Bool
    /// Eingesteckt heißt nicht ladend: macOS hält den Akku oft bei 80 %, und voll lädt er nicht.
    let charging: Bool
}

/// Ladestand und Stromquelle; nil auf Macs ohne eingebauten Akku.
func batteryStatus() -> BatteryStatus? {
    let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
    let sources = (IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]).compactMap {
        IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any]
    }
    return batteryStatus(sources: sources, providing: IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?)
}

func batteryStatus(sources: [[String: Any]], providing: String?) -> BatteryStatus? {
    guard let battery = sources.first(where: {
        $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType && $0[kIOPSIsPresentKey] as? Bool == true
    }), let current = battery[kIOPSCurrentCapacityKey] as? Int,
          let maximum = battery[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { return nil }

    return BatteryStatus(percent: Int((Double(current) / Double(maximum) * 100).rounded()),
                         pluggedIn: providing != nil && providing != kIOPMBatteryPowerKey,
                         charging: battery[kIOPSIsChargingKey] as? Bool == true)
}

func sleepMac() throws {
    _ = try runProcess("/usr/bin/pmset", ["sleepnow"])
}

func shutdownMac() throws {
    // /sbin/shutdown verlangt Root-Rechte. So fährt macOS regulär herunter, Apps dürfen noch nachfragen.
    _ = try runProcess("/usr/bin/osascript", ["-e", "tell application \"System Events\" to shut down"])
}

func displaySleep() throws {
    _ = try runProcess("/usr/bin/pmset", ["displaysleepnow"])
}

/// "Wake Reason" and "Wake Type" of the last wake, from the power management root.
func currentWakeReason() -> (reason: String?, type: String?) {
    let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard root != 0 else { return (nil, nil) }
    defer { IOObjectRelease(root) }
    func property(_ key: String) -> String? {
        IORegistryEntryCreateCFProperty(root, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
    }
    return (property("Wake Reason"), property("Wake Type"))
}

func displayWake() throws {
    _ = try runProcess("/usr/bin/caffeinate", ["-u", "-t", "2"])
}

func setScreenSaver(_ saver: InstalledScreenSaver) throws {
    _ = try runProcess("/usr/bin/defaults", [
        "-currentHost", "write", "com.apple.screensaver", "moduleDict",
        "-dict", "moduleName", saver.moduleName, "path", saver.path, "type", "0"
    ])
    _ = try? runProcess("/usr/bin/killall", ["cfprefsd"])
    _ = try? runProcess("/usr/bin/killall", ["WallpaperAgent"])
}

func startScreenSaver() throws {
    _ = try runProcess("/usr/bin/open", ["-b", "com.apple.ScreenSaver.Engine"])
}

/// Sperrt wie „Bildschirm sperren“ im Apple-Menü, das dieselbe nicht öffentliche Funktion aufruft.
/// Fehlt sie in einer künftigen macOS-Version, drückt der Dienst ⌃⌘Q; das braucht Bedienungshilfen.
func lockScreen() throws {
    if let login = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
       let symbol = dlsym(login, "SACLockScreenImmediate") {
        typealias LockFunction = @convention(c) () -> Int32
        let result = unsafeBitCast(symbol, to: LockFunction.self)()
        guard result != 0 else { return }
        logMessage("Lock: SACLockScreenImmediate returned \(result), using the keyboard shortcut")
    }
    guard AXIsProcessTrusted() else {
        throw ShellError.failed("lock needs Accessibility for \(AppIdentity.current.name) on this macOS version")
    }
    let source = CGEventSource(stateID: .hidSystemState)
    let q: CGKeyCode = 12
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: source, virtualKey: q, keyDown: down)
        event?.flags = [.maskControl, .maskCommand]
        event?.post(tap: .cghidEventTap)
    }
}

func appleScriptQuoted(_ value: String) -> String {
    let escaped = value
        .replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
    return "\"\(escaped)\""
}

func speak(_ text: String) throws {
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    // Über stdin: Als Argument würde ein Text mit „-“ am Anfang als Option gelesen.
    _ = try runProcess("/usr/bin/say", ["-f", "-"], input: text)
}

/// Liefert den aktuellen Wiedergabe-Zustand (vom Daemon gesetzt: Now-Playing-Helfer, sonst Fallback).
nonisolated(unsafe) var currentMediaPlaying: () -> Bool? = { MediaRemote.shared.isPlaying() }
/// PID der Now-Playing-App (vom Daemon gesetzt).
nonisolated(unsafe) var currentNowPlayingPID: () -> Int32? = { nil }

/// Setzt die Wiedergabe der App fort, die vorher abgespielt hat – nie eine andere.
/// macOS vergibt „Now Playing“ nach einer Pause manchmal an eine andere App (z. B. einen Browser-Tab);
/// ein globales „Play“ würde dann die falsche App starten.
func resumePlayback(of pid: Int32?) {
    let now = currentNowPlayingPID()
    if pid == nil || now == nil || now == pid {
        _ = MediaRemote.shared.send(.play)
        return
    }
    guard let pid, let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else {
        logMessage("Playback not resumed: Now Playing has changed (\(pid ?? -1) -> \(now ?? -1))")
        return
    }
    let scripts: [String: String] = [
        "com.apple.Music": "tell application id \"com.apple.Music\" to play",
        "com.spotify.client": "tell application id \"com.spotify.client\" to play",
        "com.apple.TV": "tell application id \"com.apple.TV\" to play",
        "com.apple.QuickTimePlayerX": "tell application id \"com.apple.QuickTimePlayerX\" to play document 1",
    ]
    if let script = scripts[bundle] {
        if (try? runProcess("/usr/bin/osascript", ["-e", script])) == nil {
            logMessage("Playback of \(bundle) via AppleScript failed", .error)
        }
    } else {
        logMessage("Playback not resumed: Now Playing changed from \(bundle) to another app")
    }
}

func speakWithMediaPauseAndMuteRestore(_ text: String) throws {
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

    let wasPlaying = currentMediaPlaying() == true
    let playingPID = currentNowPlayingPID()
    let wasMuted = isMuted()

    if wasPlaying {
        _ = MediaRemote.shared.send(.pause)
        Thread.sleep(forTimeInterval: 0.25)
    }
    if wasMuted {
        try? setMuted(false)
        Thread.sleep(forTimeInterval: 0.1)
    }

    do {
        try speak(text)
    } catch {
        if wasMuted {
            try? setMuted(true)
        }
        if wasPlaying {
            resumePlayback(of: playingPID)
        }
        throw error
    }

    if wasMuted {
        try? setMuted(true)
    }
    if wasPlaying {
        Thread.sleep(forTimeInterval: 0.25)
        resumePlayback(of: playingPID)
    }
}

/// Zeigt die Mitteilung über die App in der Mitteilungszentrale, ersatzweise als Dialog.
func showNotification(title: String, message: String) throws {
    let app = AppLocation.read(fromDirectory: supportDir)
    if let app {
        let request = try JSONEncoder().encode(NotificationRequest(title: title, message: message))
        let answer = try? runProcess("\(app)/Contents/MacOS/\(AppIdentity.appExecutable)", ["--notify"], input: String(decoding: request, as: UTF8.self))
        switch answer.flatMap(NotificationResult.init) {
        case .posted: return
        case .denied: throw ShellError.failed("notifications from \(AppIdentity.current.name) are turned off in System Settings")
        case .unavailable, nil: logMessage("Notification Center not available, showing a dialog instead", .warning)
        }
    }
    // Kehrt sofort zurück, sonst hielte der Dialog bis zum Klick auf „OK“ alle weiteren Befehle auf.
    let icon = app.map { URL(fileURLWithPath: "\($0)/Contents/Resources/AppIcon.icns") as CFURL }
    let error = CFUserNotificationDisplayNotice(0, kCFUserNotificationPlainAlertLevel, icon, nil, nil,
                                                title as CFString, message as CFString, "OK" as CFString)
    guard error == 0 else { throw ShellError.failed("Dialog could not be shown (\(error))") }
}

/// IOConsoleLocked im IORegistry bleibt oft auf „nein“, wenn das ausgeschaltete Display sperrt.
func isSessionLocked() -> Bool {
    (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
}

/// Starts the app, or brings it to the front if it is running. That takes both steps: `open` shows a
/// minimised or closed window like a click in the Dock, but often leaves an app in the background there
/// when a background service calls it. Activating brings it to the front, but opens no window.
func launchOrActivateApp(_ entry: String) throws {
    let request = AppLaunchRequest(entry: entry)
    func runningApp() -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first {
            request.matches(bundleID: $0.bundleIdentifier, name: $0.localizedName, url: $0.bundleURL)
        }
    }

    if case .path(let path) = request, !path.hasSuffix(".app") {
        // `open` would run scripts and open documents too.
        throw ShellError.failed("\(path) is not an app")
    }
    if let url = runningApp()?.bundleURL {
        _ = try runProcess("/usr/bin/open", [url.path])
    } else {
        switch request {
        case .path(let path): _ = try runProcess("/usr/bin/open", [path])
        case .name(let name): _ = try runProcess("/usr/bin/open", ["-a", name])
        case .bundleID(let id):
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                _ = try runProcess("/usr/bin/open", [url.path])
            } else {
                _ = try runProcess("/usr/bin/open", ["-a", id])   // a name with a dot, such as "draw.io"
            }
        }
    }
    _ = runningApp()?.activate(options: [.activateAllWindows])
}

/// Feste Kennung dieses Macs, die einen neuen Rechnernamen übersteht. Als Hash, damit die
/// Hardware-ID selbst nicht auf dem Broker landet.
func deviceID(fallback: String) -> String {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
    defer { if service != 0 { IOObjectRelease(service) } }
    let uuid = service == 0 ? nil : IORegistryEntryCreateCFProperty(service, kIOPlatformUUIDKey as CFString,
                                                                    kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
    return SHA256.hash(data: Data((uuid ?? fallback).utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
}

func macOSVersion() -> String {
    let version = ProcessInfo.processInfo.operatingSystemVersion
    return "\(version.majorVersion).\(version.minorVersion)" + (version.patchVersion > 0 ? ".\(version.patchVersion)" : "")
}

func hardwareModel() -> String {
    var size = 0
    guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "Mac" }
    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return "Mac" }
    return String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
}

func isDisplayOn() -> Bool {
    var displayCount: UInt32 = 0
    let countResult = CGGetOnlineDisplayList(0, nil, &displayCount)
    guard countResult == .success, displayCount > 0 else {
        return CGDisplayIsActive(CGMainDisplayID()) != 0
    }

    var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
    let listResult = CGGetOnlineDisplayList(displayCount, &displays, &displayCount)
    guard listResult == .success else {
        return CGDisplayIsActive(CGMainDisplayID()) != 0
    }

    return displays.prefix(Int(displayCount)).contains { CGDisplayIsActive($0) != 0 }
}

func isoTimestamp(_ date: Date) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.string(from: date)
}

/// Netzwerkschnittstellen in der Reihenfolge, in der macOS sie benutzt, mit ihren IPv4-Adressen.
/// IPv6 bleibt außen vor, weil die temporären Adressen regelmäßig wechseln.
func networkSignature(_ path: NWPath) -> [String] {
    var addresses: [String: [String]] = [:]
    var list: UnsafeMutablePointer<ifaddrs>?
    if getifaddrs(&list) == 0 {
        defer { freeifaddrs(list) }
        for entry in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let interface = entry?.pointee, let address = interface.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET) else { continue }
            let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            addresses[String(cString: interface.ifa_name), default: []].append(String(ip))
        }
    }
    return path.availableInterfaces.map { "\($0.name) \((addresses[$0.name] ?? []).sorted())" }
}

final class Daemon: NSObject, CocoaMQTTDelegate, @unchecked Sendable {
    private let config: AppConfig
    private let mqtt: CocoaMQTT
    private let workQueue = DispatchQueue(label: "mac2mqtt-had.status", qos: .utility)
    private let commandQueue = DispatchQueue(label: "mac2mqtt-had.commands", qos: .userInitiated)
    /// Waits for the camera status helper, one after the other, so that the newest answer is the last one.
    private let cameraPermissionQueue = DispatchQueue(label: "mac2mqtt-had.camera-permission", qos: .utility)
    private let nowPlaying = NowPlayingMonitor()
    private var lockedState = isSessionLocked()
    private var systemEvents: SystemEvents?
    /// Nur solange die Verbindung steht; sonst sendet publishEverything beim nächsten Verbinden alles.
    private var reporting = false
    /// Nur auf der workQueue. Wechselt sie, verbindet sich der Dienst ohnehin neu (networkChanged).
    private var networkIdentity: NetworkIdentity?
    private var aliveTimer: DispatchSourceTimer?
    private var mediaTimer: DispatchSourceTimer?
    private var lastMediaPlayingState: Bool?
    private var mediaOverrideUntil: Date?
    private var mediaOverrideState: Bool?
    private var lastDisplayState: Bool?
    private var lastDisplayChangedAt = Date()
    /// nil bis zur ersten Meldung nach dem Start.
    private var clearedBatteryStatus: Bool?
    private static let aliveInterval: TimeInterval = 60
    private static let mediaInterval: TimeInterval = 5
    private var lastPublished: [String: String] = [:]
    private var removedAbsentEntities = false
    /// Only on the workQueue.
    private var variableEntities = VariableEntities.read(fromDirectory: supportDir)
    private let deviceIdentifier: String
    private let stream = StreamController()
    /// Only on the workQueue.
    private var permissions = PermissionStatus()
    /// Only on the workQueue: a check is waiting to start, another one would find the same.
    private var cameraCheckWaiting = false
    private var clearedStreamTopics = false
    private let networkWake = NetworkWakeListener()
    /// The names are read once, so that Home Assistant's list and the states always match.
    private let monitoredApps: [MonitoredApp]
    private var appMonitor: AppMonitor?
    /// Only on the workQueue: the last states of the monitored apps.
    private var appStatuses: [String: String] = [:]
    private var clearedAppTopics = false
    private var clearedWakePort = false
    private var clearedBrightness = false
    private var clearedMedia = false
    /// Only on the workQueue; nil while it is turned off in the settings.
    private var timeMachine: TimeMachine?
    private var clearedBackup = false
    private var softwareUpdates: SoftwareUpdates?
    /// Only on the workQueue: the last answer about updates. The outer nil means there was none yet.
    private var updateList: SoftwareUpdateList??
    private var clearedUpdates = false
    /// Only on the commandQueue.
    private var pendingApp = PendingApp()
    private var shortcutRunner: ShortcutRunner?
    /// With their present names. Only on the workQueue.
    private var shortcuts: [Shortcut] = []
    private var shortcutStatus = ShortcutStatus()
    private var clearedShortcut = false
    private var screenshotTaker: ScreenshotTaker?
    /// Only on the workQueue.
    private var screenshotResult = Screenshot.Result.ready
    private var clearedScreenshot = false

    /// Bei „Offline“ (Ruhezustand, Beenden) wartet der Dienst kurz auf die Bestätigung des Brokers.
    private static let offlineTimeout: TimeInterval = 2
    private var offlineMessageID: UInt16?
    private var offlineCompletion: (() -> Void)?
    private var asleep = false
    private var powerPort: io_connect_t = 0
    private var powerNotifier: io_object_t = 0
    private var signalSources: [DispatchSourceSignal] = []
    private var lastStatus: ConnectionStatus?
    private var loginRejected = false
    private var localNetworkHintLogged = false
    /// Only on the main queue, like the MQTT callbacks.
    private var localNetworkCheck = LocalNetworkCheck()

    // Verbindungsüberwachung. Alles hier läuft auf der Main-Queue, wie auch die MQTT-Rückrufe.
    private static let connectTimeout: TimeInterval = 15
    private static let pongTimeout: TimeInterval = 10
    private static let maxReconnectDelay: TimeInterval = 60
    private let pathMonitor = NWPathMonitor()
    private var lastNetwork: [String]?
    private var networkCheck: DispatchWorkItem?
    private var connectionActive = false
    private var reconnectDelay: TimeInterval = 1
    private var reconnectTimer: DispatchWorkItem?
    private var responseTimer: DispatchWorkItem?

    private var baseTopic: String { config.baseTopic }

    init(config: AppConfig, password: String?) {
        self.config = config
        self.deviceIdentifier = deviceID(fallback: config.computerName)
        self.monitoredApps = config.monitoredAppIDs.map { id in
            let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            return MonitoredApp(bundleID: id, name: app.map { AppName.localized(app: $0, language: config.language) } ?? id)
        }
        self.mqtt = CocoaMQTT(clientID: ClientID.make(device: deviceIdentifier, user: getuid(), service: AppIdentity.current.serviceLabel),
                              host: config.mqtt.host,
                              port: UInt16(config.mqtt.port))
        super.init()

        mqtt.username = config.mqtt.username
        mqtt.password = password
        mqtt.keepAlive = config.mqtt.keepAliveSeconds
        mqtt.enableSSL = config.mqtt.useTLS
        if config.mqtt.useTLS {
            // Ohne diesen Namen prüft die Bibliothek nicht, ob das Zertifikat zum Broker gehört,
            // und schickt ihn auch nicht mit (SNI), was manche Cloud-Broker verlangen.
            mqtt.sslSettings = [kCFStreamSSLPeerName as String: config.mqtt.host as NSString]
        }
        // Der Dienst verbindet selbst neu (siehe connect()): Die Bibliothek bemerkt tote Verbindungen
        // nicht und gibt nach einer Ablehnung durch den Broker ganz auf.
        mqtt.autoReconnect = false
        // The client ID stays the same: a clean session makes the library and the broker drop everything
        // left from the last connection, so no old message or command comes back.
        mqtt.cleanSession = true
        mqtt.delegate = self
        mqtt.willMessage = CocoaMQTTMessage(topic: "\(baseTopic)/status/alive",
                                            string: "false",
                                            qos: .qos1,
                                            retained: true)
    }

    func start() {
        setbuf(stdout, nil)
        registerLockNotifications()
        registerPermissionNotifications()
        useOwnThreadForAudioNotifications()
        registerSystemEvents()
        nowPlaying.onChange = { [weak self] in
            guard let self else { return }
            self.workQueue.async {
                self.publishMediaPlaybackStatus()
                self.publishMediaInfo()
            }
        }
        // Turned off: no helper, no timer, and Say does not pause playback either.
        if config.mediaEnabled { nowPlaying.start() }
        currentMediaPlaying = { [weak self] in self?.config.mediaEnabled == true ? self?.combinedMediaPlaying() : nil }
        currentNowPlayingPID = { [weak self] in self?.nowPlaying.nowPlayingPID }
        logMessage("Starting mac2mqtt-had \(appVersion) ...")
        logMessage(config.logSummary(hasPassword: !(mqtt.password ?? "").isEmpty))
        reportConnection(.connecting)
        registerPowerNotifications()
        registerSignals()
        startNetworkWake()
        startAppMonitor()
        startSystemStatus()
        startShortcuts()
        startScreenshots()
        requestCameraPermission()
        stream.onChange = { [weak self] on, clients in
            guard let self else { return }
            self.workQueue.async { self.publishStreamStatus(on: on, clients: clients) }
        }
        if config.streamEnabled {
            for problem in streamSettings.problems { logMessage("Camera stream: \(problem), using the default", .warning) }
        }
        connect()
        pathMonitor.pathUpdateHandler = { [weak self] path in self?.networkPathUpdated(path) }
        pathMonitor.start(queue: .main)
    }

    /// SIGTERM kommt von launchd, wenn der Dienst gestoppt wird oder der Mac herunterfährt.
    private func registerSignals() {
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { [weak self] in
                logMessage("Stopping mac2mqtt-had")
                guard let self else { exit(0) }
                self.stream.stop(reason: "service stopped")
                self.shortcutRunner?.cancelAll(reason: "service stopped")
                self.goOffline { exit(0) }
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private func registerPowerNotifications() {
        var port: IONotificationPortRef?
        let context = Unmanaged.passUnretained(self).toOpaque()   // der Dienst lebt bis zum Prozessende
        powerPort = IORegisterForSystemPower(context, &port, { context, _, type, argument in
            guard let context else { return }
            Unmanaged<Daemon>.fromOpaque(context).takeUnretainedValue().systemPowerChanged(type, Int(bitPattern: argument))
        }, &powerNotifier)
        guard powerPort != 0, let port else {
            logMessage("Sleep notifications could not be set up", .warning)
            return
        }
        IONotificationPortSetDispatchQueue(port, .main)
    }

    /// Werte aus IOKit/IOMessage.h; die Makros sind in Swift nicht verfügbar.
    private func systemPowerChanged(_ type: UInt32, _ argument: Int) {
        switch type {
        case 0xe000_0270:   // kIOMessageCanSystemSleep
            IOAllowPowerChange(powerPort, argument)
        case 0xe000_0280:   // kIOMessageSystemWillSleep: macOS wartet bis zur Freigabe (höchstens 30 s)
            logMessage("Going to sleep")
            asleep = true
            // Always off after sleep: the stream has to be switched on again on purpose.
            stream.stop(reason: "sleep")
            shortcutRunner?.cancelAll(reason: "sleep")
            workQueue.async { [weak self] in self?.timeMachine?.pause() }
            goOffline { [weak self] in
                guard let self else { return }
                IOAllowPowerChange(self.powerPort, argument)
            }
        case 0xe000_0320:   // kIOMessageSystemWillPowerOn: also at a background wake; the network needs a moment
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.checkBackgroundWake() }
        case 0xe000_0300:   // kIOMessageSystemHasPoweredOn: only when the wake is complete
            guard asleep else { return }
            logMessage("Woke up")
            asleep = false
            reconnectDelay = 1
            connect()
        default:
            break
        }
    }

    /// Meldet sich sauber ab. Nach einem regulären Trennen sendet der Broker keinen Last Will.
    private func goOffline(then completion: @escaping () -> Void) {
        reconnectTimer?.cancel()
        reconnectTimer = nil
        guard offlineCompletion == nil else { return }
        guard connectionActive, mqtt.connState == .connected else {
            if connectionActive { mqtt.disconnect() }
            completion()
            return
        }
        offlineCompletion = completion
        // Erst laufende Meldungen abschließen, damit danach kein „true“ mehr folgt.
        workQueue.async { [weak self] in
            self?.stopReporting()
            DispatchQueue.main.async { self?.sendOffline() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.offlineTimeout) { [weak self] in self?.finishOffline() }
    }

    private func sendOffline() {
        guard offlineCompletion != nil else { return }
        let id = mqtt.publish("\(baseTopic)/status/alive", withString: "false", qos: .qos1, retained: true)
        if id > 0 { offlineMessageID = UInt16(id) } else { finishOffline() }
    }

    private func finishOffline() {
        guard let completion = offlineCompletion else { return }
        offlineCompletion = nil
        offlineMessageID = nil
        mqtt.disconnect()
        completion()
    }

    /// Für die Anzeige in der Menüleisten-App; geschrieben wird nur bei Änderungen.
    private func reportConnection(_ state: ConnectionStatus.State) {
        let status = ConnectionStatus(state: state, broker: config.mqtt.host)
        guard status != lastStatus else { return }
        lastStatus = status
        do { try status.write(toDirectory: supportDir) } catch {
            logMessage("Connection status could not be saved: \(error.localizedDescription)", .warning)
        }
    }

    private func connect() {
        reconnectTimer?.cancel()
        reconnectTimer = nil
        guard !asleep, !connectionActive else { return }
        guard mqtt.connect(timeout: Self.connectTimeout) else {
            logMessage("MQTT connect could not be started", .error)
            scheduleReconnect()
            return
        }
        connectionActive = true
        // Gilt bis zur Antwort des Brokers; der Timeout oben deckt nur den TCP-Aufbau ab.
        expectResponse(within: Self.connectTimeout + 5, "Broker did not answer the connect request")
    }

    private func scheduleReconnect() {
        guard !asleep else { return }
        let timer = DispatchWorkItem { [weak self] in self?.connect() }
        reconnectTimer?.cancel()
        reconnectTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + reconnectDelay, execute: timer)
        reconnectDelay = min(reconnectDelay * 2, Self.maxReconnectDelay)
    }

    private func expectResponse(within seconds: TimeInterval, _ failure: String) {
        let timer = DispatchWorkItem { [weak self] in self?.dropConnection(failure) }
        responseTimer?.cancel()
        responseTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: timer)
    }

    private func stopResponseTimer() {
        responseTimer?.cancel()
        responseTimer = nil
    }

    /// Schließt die Verbindung; mqttDidDisconnect stößt danach den neuen Aufbau an.
    private func dropConnection(_ reason: String) {
        logMessage("\(reason), reconnecting", .warning)
        mqtt.disconnect()
    }

    /// Beim Wechsel zwischen LAN und WLAN bleibt die alte Verbindung an der alten Adresse hängen,
    /// ohne dass ein Fehler gemeldet wird. Deshalb wird nach jeder Änderung neu verbunden.
    /// A magic packet wakes the Mac only in the background. Connect then, so that Home Assistant
    /// sees it online and can turn the display on ("Display wake" declares user activity, which
    /// completes the wake). Timed maintenance wakes are left alone.
    private func checkBackgroundWake() {
        guard asleep, pathMonitor.currentPath.status == .satisfied else { return }
        let wake = currentWakeReason()
        guard WakeReason.cameFromOutside(reason: wake.reason, type: wake.type) else { return }
        logMessage("Woke up in the background (\([wake.reason, wake.type].compactMap { $0 }.joined(separator: ", ")))")
        asleep = false
        reconnectDelay = 1
        connect()
    }

    private func networkPathUpdated(_ path: NWPath) {
        if asleep, path.status == .satisfied {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.checkBackgroundWake() }
        }
        // Ein Wechsel löst mehrere Meldungen aus: kurz warten, bis Ruhe ist.
        let check = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let network = networkSignature(self.pathMonitor.currentPath)
            defer { self.lastNetwork = network }
            guard let lastNetwork = self.lastNetwork, lastNetwork != network else { return }
            self.networkChanged()
        }
        if lastNetwork == nil { lastNetwork = networkSignature(path) }
        networkCheck?.cancel()
        networkCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: check)
    }

    private func networkChanged() {
        reconnectDelay = 1
        if connectionActive {
            dropConnection("Network changed")
        } else {
            connect()
        }
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    private func publishDiscovery() {
        networkIdentity = primaryNetworkIdentity(pathMonitor.currentPath)
        guard config.discoveryEnabled else { return }
        let hasBattery = batteryStatus() != nil
        var features = Features(config: config, hasBattery: hasBattery,
                                hasBrightness: config.brightnessEnabled && DisplayBrightness.shared.isSupported(isLaptop: hasBattery),
                                hasBackupDisk: timeMachine?.hasDisk ?? false,
                                screenSavers: installedScreenSavers().map(\.name), monitoredApps: monitoredApps)
        features.shortcuts = shortcuts
        var discovery = Discovery(
            device: .init(id: deviceIdentifier, name: config.computerName, model: hardwareModel(),
                          osVersion: macOSVersion(),
                          suggestedArea: config.homeAssistant?.suggestedArea, mac: networkIdentity?.mac),
            baseTopic: baseTopic, prefix: config.discoveryPrefix, version: appVersion, features: features, language: config.language)
        if variableEntities.remember(discovery.variableComponents) {
            do { try variableEntities.write(toDirectory: supportDir) } catch {
                logMessage("The list of announced entities could not be saved: \(error.localizedDescription)", .warning)
            }
        }
        discovery.announcedBefore = variableEntities
        do {
            // Einmal pro Start: Entitäten entfernen lassen, die es nicht mehr gibt (z. B. App-Liste geleert).
            if !removedAbsentEntities, !discovery.absentComponents.isEmpty {
                mqtt.publish(discovery.topic, withString: try discovery.payload(removingAbsent: true), qos: .qos1, retained: true)
            }
            removedAbsentEntities = true
            mqtt.publish(discovery.topic, withString: try discovery.payload(), qos: .qos1, retained: true)
            logMessage("Discovery published to \(discovery.topic)")
        } catch {
            logMessage("Discovery could not be created: \(error)", .error)
        }
    }

    /// Nach dem Verbinden alles senden: Änderungen während einer toten Verbindung sind nie angekommen.
    private func publishEverything() {
        lastPublished.removeAll()
        timeMachine?.lookForDisk()
        publishDiscovery()
        publishAlive()
        publishStatus(forceMedia: true)
        publishNetworkIdentity()
        // Reste einer Auswahl, falls der Dienst vor dem Zurücksetzen beendet wurde.
        if !config.allowedApps.isEmpty { publishStatusTopic("app", "None") }
        if !installedScreenSavers().isEmpty { publishStatusTopic("screensaver", "None") }
        for field in ["say", "notification"] { publishStatusTopic(field, Discovery.textFieldState(busy: false)) }
        publishStreamStatus(on: stream.isOn, clients: stream.clients)
        publishAppStatuses()
        timeMachine?.refresh()
        publishBackupStatus()
        softwareUpdates?.checkIfDue()
        publishUpdates()
        publishShortcutStatus()
        publishScreenshotResult()
    }

    private var streamSettings: StreamSettings {
        StreamSettings(config.camera?.stream, defaultHost: StreamController.localHost(fallback: config.computerName))
    }

    /// Only on the workQueue.
    private func publishStreamStatus(on: Bool, clients: Int) {
        guard config.streamEnabled else {
            if !clearedStreamTopics {
                for topic in ["camera_stream", "camera_stream_clients", "camera_stream_url"] { clearRetainedStatusTopic(topic) }
                clearedStreamTopics = true
            }
            return
        }
        publishStatusTopic("camera_stream", String(on))
        publishStatusTopic("camera_stream_clients", String(clients))
        publishStatusTopic("camera_stream_url", streamSettings.url)
    }

    private func setCameraStream(_ on: Bool) throws {
        guard on else { return stream.stop(reason: "switched off") }
        guard let password = try StreamPassword.read(), !password.isEmpty else {
            throw ShellError.failed("no stream password, create one in the app under Camera")
        }
        // Answers at once if access was already decided; asks on the Mac otherwise.
        try CameraSnapshot.requestPermission()
        try stream.start(StreamLaunch(stream: config.camera?.stream, device: config.camera?.device, password: password,
                                      defaultHost: StreamController.localHost(fallback: config.computerName)))
        logMessage("Camera stream on: \(streamSettings.logText)")
    }

    /// Wird regelmäßig wiederholt: Nach einem Neustart des Dienstes kann der Broker die alte
    /// Verbindung erst später als tot erkennen und „alive“ dann auf false setzen.
    private func publishAlive() {
        mqtt.publish("\(baseTopic)/status/alive", withString: "true", qos: .qos0, retained: true)
    }

    /// Sendet, was sich geändert hat.
    private func publishStatus(forceMedia: Bool = false) {
        publishVolumeStatus()
        publishBatteryStatus()
        publishDisplayStatus()
        publishBrightnessStatus()
        publishLockStatus()
        if config.mediaEnabled {
            publishMediaPlaybackStatus(force: forceMedia)
            publishMediaInfo()
        } else if !clearedMedia {
            for topic in ["media", "media_playing"] { clearRetainedStatusTopic(topic) }
            clearedMedia = true
        }
    }

    private func publishMediaInfo() {
        publishStatusTopic("media", (nowPlaying.media ?? MediaInfo()).payload)
    }

    /// Stays retained while the Mac sleeps: that is when Home Assistant needs the addresses.
    private func publishNetworkIdentity() {
        if config.networkWakeEnabled {
            publishStatusTopic("wake_port", String(config.networkWakePort))
        } else if !clearedWakePort {
            clearRetainedStatusTopic("wake_port")
            clearedWakePort = true
        }
        guard let networkIdentity else { return }
        publishStatusTopic("mac_address", networkIdentity.mac)
        publishStatusTopic("ip_address", networkIdentity.ip)
    }

    private func startNetworkWake() {
        guard config.networkWakeEnabled else { return }
        networkWake.expectedMAC = { [weak self] in
            // Not tied to the sleep state: a background wake (DarkWake) already counts as awake
            // for the service, but the Mac only completes it with user activity.
            guard let self else { return nil }
            return self.workQueue.sync { self.networkIdentity?.mac }
        }
        networkWake.start(port: config.networkWakePort, name: config.computerName)
    }

    private func startAppMonitor() {
        guard !monitoredApps.isEmpty else { return }
        appMonitor = AppMonitor(apps: monitoredApps, language: config.language) { [weak self, workQueue] statuses in
            workQueue.async { [weak self] in
                guard let self else { return }
                self.appStatuses = statuses
                if self.reporting { self.publishAppStatuses() }
            }
        }
    }

    private func startSystemStatus() {
        if config.timeMachineEnabled {
            timeMachine = TimeMachine(queue: workQueue) { [weak self] in
                guard let self, self.reporting else { return }
                self.publishBackupStatus()
            }
        }
        if config.softwareUpdatesEnabled {
            softwareUpdates = SoftwareUpdates(simulated: config.simulatedUpdate(appVersion: appVersion)) { [weak self, workQueue] list in
                workQueue.async { [weak self] in
                    guard let self else { return }
                    self.updateList = .some(list)
                    if self.reporting { self.publishUpdates() }
                }
            }
        }
    }

    private func startShortcuts() {
        guard !config.allowedShortcuts.isEmpty else { return }
        shortcutRunner = ShortcutRunner { [weak self, workQueue] status in
            workQueue.async { [weak self] in
                guard let self else { return }
                self.shortcutStatus = status
                if self.reporting { self.publishShortcutStatus() }
            }
        }
        // Before the first connection, whose messages are created on the same queue.
        workQueue.async { [weak self] in
            guard let self else { return }
            let known = ShortcutRunner.list()
            self.shortcuts = self.config.allowedShortcuts.renamed(after: known ?? [])
            if let known {
                for gone in self.shortcuts where known.first(id: gone.id) == nil {
                    logMessage("Shortcut not found in the Shortcuts app: \(gone.title)", .warning)
                }
            } else {
                logMessage("The names of the shortcuts could not be read", .warning)
            }
        }
    }

    private func startScreenshots() {
        guard config.screenshotEnabled else { return }
        screenshotTaker = ScreenshotTaker(area: config.screenshotArea, apps: config.screenshotApps) { [weak self, workQueue] answer in
            workQueue.async { [weak self] in
                guard let self else { return }
                self.screenshotResult = answer.result
                // A picture nobody can receive now is dropped, not sent later.
                guard self.reporting else { return }
                if answer.result == .succeeded { self.publishPicture(answer.jpeg, "screenshot") }
                self.publishScreenshotResult()
            }
        }
    }

    /// Only on the workQueue.
    private func publishScreenshotResult() {
        guard config.screenshotEnabled else {
            if !clearedScreenshot { clearRetainedStatusTopic(Screenshot.lastResultKey) }
            clearedScreenshot = true
            return
        }
        publishStatusTopic(Screenshot.lastResultKey, config.language.name(of: screenshotResult))
    }

    /// Only on the workQueue.
    private func publishShortcutStatus() {
        guard shortcutRunner != nil else {
            if !clearedShortcut { clearRetainedStatusTopic(Shortcut.lastRunKey) }
            clearedShortcut = true
            return
        }
        publishStatusTopic(Shortcut.lastRunKey, shortcutStatus.payload(language: config.language))
    }

    /// Only on the workQueue.
    private func publishBackupStatus() {
        guard let timeMachine, timeMachine.hasDisk else {
            if !clearedBackup { for topic in BackupStatus.keys { clearRetainedStatusTopic(topic) } }
            clearedBackup = true
            return
        }
        clearedBackup = false
        guard let status = timeMachine.status else { return }
        for (topic, value) in status.statuses(finishedAt: timeMachine.finishedAt, language: config.language) { publishStatusTopic(topic, value) }
    }

    /// Only on the workQueue.
    private func publishUpdates() {
        guard config.softwareUpdatesEnabled else {
            if !clearedUpdates { for topic in ["macos_update", "pending_updates", "updates_known"] { clearRetainedStatusTopic(topic) } }
            clearedUpdates = true
            return
        }
        guard let updateList else { return }
        if let updateList { publishStatusTopic("macos_update", updateList.updatePayload(installed: macOSVersion())) }
        publishStatusTopic("pending_updates", SoftwareUpdateList.pendingPayload(updateList))
        publishStatusTopic("updates_known", String(updateList != nil))
    }

    /// Installs nothing: that needs somebody at the Mac, who sees what it is and enters the password.
    private func openSoftwareUpdate() throws {
        _ = try runProcess("/usr/bin/open", ["x-apple.systempreferences:com.apple.Software-Update-Settings.extension"])
        let text = config.language.updateNotification
        do { try showNotification(title: text.title, message: text.message) } catch {
            logMessage("The notification about the update could not be shown: \(error)", .warning)
        }
    }

    /// Only on the workQueue.
    private func publishAppStatuses() {
        for (topic, value) in appStatuses { publishStatusTopic(topic, value) }
        guard !clearedAppTopics else { return }
        clearedAppTopics = true
        // States of apps that are no longer monitored must not stay on the broker.
        var gone = Set(variableEntities.platforms.keys.filter { $0.hasPrefix(MonitoredApp.keyPrefix) }).subtracting(monitoredApps.map(\.key))
        if monitoredApps.isEmpty, !gone.isEmpty { gone.insert(AppMonitorState.activeAppKey) }
        for topic in gone { clearRetainedStatusTopic(topic) }
    }

    private func publishVolumeStatus() {
        publishStatusTopic("volume", String(currentVolume()))
        publishStatusTopic("mute", String(isMuted()))
    }

    private func publishBrightnessStatus() {
        guard config.brightnessEnabled else {
            if !clearedBrightness { clearRetainedStatusTopic("brightness") }
            clearedBrightness = true
            return
        }
        DisplayBrightness.shared.follow()
        if let brightness = DisplayBrightness.shared.current() { publishStatusTopic("brightness", String(brightness)) }
    }

    /// Sendet nur Änderungen; die Werte sind retained. Nur auf der workQueue aufrufen.
    private func publishStatusTopic(_ suffix: String, _ value: String) {
        guard lastPublished[suffix] != value else { return }
        lastPublished[suffix] = value
        mqtt.publish("\(baseTopic)/status/\(suffix)", withString: value, qos: .qos0, retained: true)
    }

    private func clearRetainedStatusTopic(_ suffix: String) {
        let message = CocoaMQTTMessage(topic: "\(baseTopic)/status/\(suffix)", payload: [], qos: .qos0, retained: true)
        mqtt.publish(message)
    }

    private func publishBatteryStatus() {
        guard let battery = batteryStatus() else {
            if clearedBatteryStatus != true {
                for topic in ["battery", "plugged_in", "charging", "power_source"] { clearRetainedStatusTopic(topic) }
                clearedBatteryStatus = true
            }
            return
        }
        if clearedBatteryStatus != false {
            clearRetainedStatusTopic("power_source")   // bis 1.0b, steht sonst ewig auf dem Broker
        }
        clearedBatteryStatus = false
        publishStatusTopic("battery", String(battery.percent))
        publishStatusTopic("plugged_in", String(battery.pluggedIn))
        publishStatusTopic("charging", String(battery.charging))
    }

    private func publishLockStatus() {
        publishStatusTopic("locked", String(lockedState))
    }

    private func publishMediaPlaybackStatus() {
        publishMediaPlaybackStatus(force: false)
    }

    private func publishMediaPlaybackStatus(force: Bool) {
        guard let isPlaying = currentMediaPlayingState() else { return }
        if !force && lastMediaPlayingState == isPlaying { return }
        lastMediaPlayingState = isPlaying
        lastPublished["media_playing"] = nil
        publishStatusTopic("media_playing", String(isPlaying))
    }

    private func currentMediaPlayingState() -> Bool? {
        if let mediaOverrideUntil, mediaOverrideUntil > Date(), let mediaOverrideState {
            return mediaOverrideState
        }

        mediaOverrideUntil = nil
        mediaOverrideState = nil

        return combinedMediaPlaying()
    }

    /// Now Playing (perl-Helfer) ist die Hauptquelle; „Playing audio“-Zusicherungen fangen
    /// Apps ab, die gerade nicht „Now Playing“ sind (z. B. ein Browser-Tab im Hintergrund).
    private func combinedMediaPlaying() -> Bool? {
        guard let np = nowPlaying.playing else { return MediaRemote.shared.isPlaying() }
        if np { return true }
        return MediaRemote.shared.isMediaPlaybackActiveByAssertions() ?? false
    }

    private func overrideMediaPlayingState(_ isPlaying: Bool, duration: TimeInterval = 2.5) {
        workQueue.async { [weak self] in
            guard let self else { return }
            self.mediaOverrideState = isPlaying
            self.mediaOverrideUntil = Date().addingTimeInterval(duration)
            self.publishMediaPlaybackStatus(force: true)
            // Danach zählt wieder der echte Zustand.
            self.workQueue.asyncAfter(deadline: .now() + duration + 0.1) { [weak self] in
                guard let self, self.reporting else { return }
                self.publishMediaPlaybackStatus()
            }
        }
    }

    private func expectedMediaState(after command: MediaPlaybackCommand) -> Bool? {
        switch command {
        case .play:
            return true
        case .pause:
            return false
        case .toggle:
            return lastMediaPlayingState.map { !$0 }
        }
    }

    private func publishDisplayStatus() {
        let displayOn = isDisplayOn()
        if let lastDisplayState, lastDisplayState != displayOn {
            lastDisplayChangedAt = Date()
        }
        lastDisplayState = displayOn

        publishStatusTopic("display", String(displayOn))
        publishStatusTopic("display_changed_at", isoTimestamp(lastDisplayChangedAt))
    }

    /// Änderungen meldet macOS. Nur Apps, die Ton abspielen, ohne „Now Playing“ zu sein, muss der Dienst
    /// selbst suchen. Der Minutentakt gleicht zur Sicherheit alles ab.
    private func startReporting() {
        stopReporting()
        reporting = true

        let aliveTimer = DispatchSource.makeTimerSource(queue: workQueue)
        aliveTimer.schedule(deadline: .now() + Self.aliveInterval, repeating: Self.aliveInterval, leeway: .seconds(5))
        aliveTimer.setEventHandler { [weak self] in
            guard let self else { return }
            self.publishAlive()
            self.lockedState = isSessionLocked()
            self.publishStatus()
            self.timeMachine?.minuteTick()
            self.softwareUpdates?.checkIfDue()
        }
        aliveTimer.resume()
        self.aliveTimer = aliveTimer

        guard config.mediaEnabled else { return }
        let mediaTimer = DispatchSource.makeTimerSource(queue: workQueue)
        mediaTimer.schedule(deadline: .now() + Self.mediaInterval, repeating: Self.mediaInterval, leeway: .seconds(1))
        mediaTimer.setEventHandler { [weak self] in self?.publishMediaPlaybackStatus() }
        mediaTimer.resume()
        self.mediaTimer = mediaTimer
    }

    private func stopReporting() {
        reporting = false
        aliveTimer?.cancel()
        aliveTimer = nil
        mediaTimer?.cancel()
        mediaTimer = nil
    }

    private func registerSystemEvents() {
        systemEvents = SystemEvents(queue: workQueue, onVolume: { [weak self] in
            guard let self, self.reporting else { return }
            self.publishVolumeStatus()
        }, onBattery: { [weak self] in
            guard let self, self.reporting else { return }
            self.publishBatteryStatus()
        })
        if config.brightnessEnabled { workQueue.async { [weak self, workQueue] in
            DisplayBrightness.shared.observe(on: workQueue) { [weak self] in
                guard let self, self.reporting else { return }
                self.publishBrightnessStatus()
            }
        } }
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(displayDidChange), name: name, object: nil)
        }
    }

    /// Beim Ausschalten kommt die Meldung einen Moment, bevor der Zustand stimmt; daher mehrmals nachsehen.
    @objc private func displayDidChange() {
        for delay in [0.0, 1, 3] {
            workQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.reporting else { return }
                self.publishDisplayStatus()
                self.publishBrightnessStatus()
            }
        }
    }

    private func subscribeCommands() {
        mqtt.subscribe("\(baseTopic)/command/#", qos: .qos0)
    }

    // MARK: Permissions for the app's settings

    private func registerPermissionNotifications() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(permissionRefreshRequested),
                           name: Notification.Name(PermissionStatus.refreshNotification), object: nil)
        // Posted by macOS when Accessibility access changes.
        center.addObserver(self, selector: #selector(accessibilityMayHaveChanged),
                           name: Notification.Name("com.apple.accessibility.api"), object: nil)
        workQueue.async { [weak self] in self?.checkPermissions() }
    }

    @objc private func permissionRefreshRequested() {
        workQueue.async { [weak self] in
            self?.checkPermissions()
            self?.checkCameraPermission(after: .refresh)
        }
    }

    @objc private func accessibilityMayHaveChanged() {
        // The accessibility notification comes before the change is in effect.
        workQueue.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.checkPermissions() }
    }

    /// Only on the workQueue. Writes the file only when something changed.
    private func checkPermissions(_ change: (inout PermissionStatus) -> Void = { _ in }) {
        var new = permissions
        change(&new)
        new.accessibility = Permissions.accessibility()
        if let automation = Permissions.automation() { new.automation = automation }
        guard new != permissions else { return }
        permissions = new
        do { try new.write(toDirectory: supportDir) } catch {
            logMessage("Permission status could not be saved: \(error.localizedDescription)", .warning)
        }
    }

    /// Only on the workQueue. The helper runs on a queue of its own, MQTT and the states never wait for it.
    private func checkCameraPermission(after event: CameraPermissionCheck.Event) {
        let check = CameraPermissionCheck(after: event, cameraEnabled: config.snapshotsEnabled || config.streamEnabled)
        guard check != .keep, !(check == .askHelper && cameraCheckWaiting) else { return }
        if check == .askHelper { cameraCheckWaiting = true }
        cameraPermissionQueue.async { [weak self] in
            var state: PermissionStatus.State?
            if case .known(let known) = check { state = known } else {
                self?.workQueue.sync { self?.cameraCheckWaiting = false }
                state = CameraSnapshot.permissionState()
            }
            guard let self, let state else { return }
            self.workQueue.async { self.checkPermissions { $0.camera = state } }
        }
    }

    /// Only on the main queue. Finds the state in the background, because it can wait for a name or the network,
    /// and drops it if the service has connected in the meantime.
    private func updateLocalNetworkPermission(_ find: @escaping @Sendable (String, UInt16) -> PermissionStatus.State?) {
        let host = config.mqtt.host, port = UInt16(config.mqtt.port), connections = localNetworkCheck.connections
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let state = find(host, port)
            DispatchQueue.main.async {
                guard let self, self.localNetworkCheck.connections == connections else { return }
                self.workQueue.async { self.checkPermissions { $0.localNetwork = state } }
            }
        }
    }

    private func registerLockNotifications() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(self,
                           selector: #selector(screenDidLock),
                           name: Notification.Name("com.apple.screenIsLocked"),
                           object: nil)
        center.addObserver(self,
                           selector: #selector(screenDidUnlock),
                           name: Notification.Name("com.apple.screenIsUnlocked"),
                           object: nil)
    }

    @objc private func screenDidLock() {
        workQueue.async { [weak self] in
            guard let self else { return }
            self.lockedState = true
            self.publishLockStatus()
            logMessage("Screen locked")
        }
    }

    @objc private func screenDidUnlock() {
        workQueue.async { [weak self] in
            guard let self else { return }
            self.lockedState = false
            self.publishLockStatus()
            logMessage("Screen unlocked")
        }
        // The lock screen needs a moment to go away.
        commandQueue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.openPendingApp() }
    }

    /// Only on the commandQueue.
    private func openPendingApp() {
        guard !isSessionLocked(), let name = pendingApp.take(at: Date()) else { return }
        do {
            try launchOrActivateApp(name)
            logMessage("Brought to the front after unlocking: \(name)")
        } catch {
            logMessage("App could not be brought to the front after unlocking: \(name): \(error)", .error)
        }
    }

    private func handleCommand(topic: String, payload: String) {
        let prefix = "\(baseTopic)/command/"
        guard topic.hasPrefix(prefix) else { return }
        let savers = installedScreenSavers()
        do {
            // Whether there is a battery does not matter for commands; without a built-in display, setting the brightness fails by itself.
            let features = Features(config: config, hasBattery: false, hasBrightness: true, screenSavers: savers.map(\.name))
            let command = try Command.parse(name: String(topic.dropFirst(prefix.count)), payload: payload, features: features)
            let succeeded: Bool
            do {
                try execute(command, savers: savers)
                succeeded = true
                logMessage("Command executed: \(command.logText)")
            } catch {
                succeeded = false
                logMessage("Command failed: \(command.logText): \(error)", .error)
            }
            switch command {
            case .shutdown, .lock, .media: workQueue.async { [weak self] in self?.checkPermissions() }
            case .snapshot, .cameraStream(true):
                workQueue.async { [weak self] in self?.checkCameraPermission(after: .used(succeeded: succeeded)) }
            default: break
            }
        } catch {
            logMessage("Command rejected: \(error)", .warning)
        }
        workQueue.async { [weak self] in self?.publishStatus() }
    }

    private func execute(_ command: Command, savers: [InstalledScreenSaver]) throws {
        switch command {
        case .volume(let value): try setVolume(value)
        case .mute(let value): try setMuted(value)
        case .brightness(let value): try workQueue.sync { try DisplayBrightness.shared.change(to: value) }
        case .sleep: try sleepMac()
        case .shutdown: try shutdownMac()
        case .display(let on):
            guard config.brightnessEnabled else { return try on ? displayWake() : displaySleep() }
            if on {
                let before = workQueue.sync { DisplayBrightness.shared.valueToRestore() }
                try displayWake()
                if let before { workQueue.async { DisplayBrightness.shared.restore(before) } }
            } else {
                _ = workQueue.sync { DisplayBrightness.shared.current() }   // remembers it
                try displaySleep()
            }
        case .say(let text):
            try withBusyTextField("say") { try speakWithMediaPauseAndMuteRestore(text) }
        case .notification(let title, let message):
            try withBusyTextField("notification") { try showNotification(title: title, message: message) }
        case .startScreenSaver: try startScreenSaver()
        case .lock: try lockScreen()
        case .screenSaver(let name):
            guard let saver = savers.first(where: { $0.name == name }) else { return }
            try setScreenSaver(saver)
            try startScreenSaver()
            confirmSelection("screensaver", name)
        case .app(let name):
            // It starts right away, so that it can work behind the lock screen, for example to play music.
            if isSessionLocked() { pendingApp.choose(name, at: Date()) }
            try launchOrActivateApp(name)
            confirmSelection("app", name)
        case .media(let media): try controlMedia(media)
        case .snapshot: publishSnapshot(try CameraSnapshot.capture(device: config.camera?.device))
        case .screenshot: try screenshotTaker?.take()
        case .cameraStream(let on): try setCameraStream(on)
        case .openSoftwareUpdate: try openSoftwareUpdate()
        case .checkUpdates:
            guard let softwareUpdates else { return }
            try softwareUpdates.search()
        case .shortcut(let request): try shortcutRunner?.run(request)
        }
    }

    /// Nicht retained: Das Bild soll nicht auf dem Broker liegen bleiben, und Home Assistant würde ein
    /// gespeichertes Bild nach jedem Neustart als neu ausgeben.
    private func publishSnapshot(_ jpeg: Data) {
        logMessage("Snapshot taken (\(jpeg.count / 1000) KB)")
        publishPicture(jpeg, "snapshot")
    }

    private func publishPicture(_ jpeg: Data, _ suffix: String) {
        mqtt.publish(CocoaMQTTMessage(topic: "\(baseTopic)/status/\(suffix)", payload: [UInt8](jpeg), qos: .qos1, retained: false))
    }

    /// Asks at start, while somebody is still at the Mac after turning the camera on in the settings.
    private func requestCameraPermission() {
        guard config.snapshotsEnabled || config.streamEnabled else { return }
        // The state until the user answers, which can take a while.
        workQueue.async { [weak self] in self?.checkCameraPermission(after: .started) }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let granted: Bool
            do {
                try CameraSnapshot.requestPermission()
                granted = true
            } catch {
                granted = false
                logMessage("The camera cannot be used: \(error)", .warning)
            }
            guard let self else { return }
            self.workQueue.async { self.checkCameraPermission(after: .used(succeeded: granted)) }
        }
    }

    /// Zeigt die Auswahl kurz an und setzt sie dann zurück („None“ = unbekannt in Home Assistant),
    /// damit sich derselbe Eintrag gleich noch einmal wählen lässt.
    private func confirmSelection(_ suffix: String, _ value: String) {
        workQueue.async { [weak self] in self?.publishStatusTopic(suffix, value) }
        workQueue.asyncAfter(deadline: .now() + 2) { [weak self] in self?.publishStatusTopic(suffix, "None") }
    }

    private func withBusyTextField(_ suffix: String, _ body: () throws -> Void) rethrows {
        workQueue.async { [weak self] in self?.publishStatusTopic(suffix, Discovery.textFieldState(busy: true)) }
        defer {
            // Kurz stehen lassen, sonst übergeht die Oberfläche den Wechsel und leert das Feld nicht.
            workQueue.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.publishStatusTopic(suffix, Discovery.textFieldState(busy: false))
            }
        }
        try body()
    }

    private func controlMedia(_ command: MediaPlaybackCommand) throws {
        let expectedState = expectedMediaState(after: command)
        guard MediaRemote.shared.send(command) else { throw ShellError.failed("MediaRemote is not available") }
        if let expectedState {
            overrideMediaPlayingState(expectedState)
        } else {
            workQueue.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.publishMediaPlaybackStatus(force: true)
            }
        }
    }

    func mqtt(_ mqtt: CocoaMQTT, didConnectAck ack: CocoaMQTTConnAck) {
        guard ack == .accept else {
            logMessage("MQTT connect failed: \(ack)", .error)
            loginRejected = ack == .badUsernameOrPassword || ack == .notAuthorized
            return
        }
        logMessage("Connected to MQTT")
        reportConnection(.connected)
        // A broker in the local network can only be reached with that permission.
        localNetworkCheck.connected()
        updateLocalNetworkPermission { host, _ in Permissions.isLocalNetwork(host: host) ? .allowed : nil }
        stopResponseTimer()
        reconnectDelay = 1
        // Beim Beenden oder Einschlafen nichts Neues mehr anstoßen.
        guard offlineCompletion == nil, !asleep else { return }
        subscribeCommands()
        workQueue.async { [weak self] in
            self?.publishEverything()
            self?.startReporting()
        }
    }

    func mqtt(_ mqtt: CocoaMQTT, didPublishMessage message: CocoaMQTTMessage, id: UInt16) {}
    func mqtt(_ mqtt: CocoaMQTT, didPublishAck id: UInt16) {
        if id == offlineMessageID { finishOffline() }
    }
    func mqtt(_ mqtt: CocoaMQTT, didSubscribeTopics success: NSDictionary, failed: [String]) {}
    func mqtt(_ mqtt: CocoaMQTT, didUnsubscribeTopics topics: [String]) {}
    func mqttDidPing(_ mqtt: CocoaMQTT) {
        // Läuft die Uhr schon, nicht neu starten: Sonst verschiebt jeder weitere Ping den Abbruch.
        guard connectionActive, responseTimer == nil else { return }
        expectResponse(within: Self.pongTimeout, "Broker does not respond")
    }
    func mqttDidReceivePong(_ mqtt: CocoaMQTT) {
        stopResponseTimer()
    }
    func mqttDidDisconnect(_ mqtt: CocoaMQTT, withError err: Error?) {
        let reason = err?.localizedDescription ?? "none"
        logMessage("Disconnected: \(reason)", .warning)
        if !localNetworkHintLogged, reason.localizedCaseInsensitiveContains("no route to host") {
            localNetworkHintLogged = true
            logMessage("If other programs reach the broker, allow \(AppIdentity.current.name) in System Settings > Privacy & Security > Local Network", .warning)
        }
        switch localNetworkCheck.lost(intended: asleep || offlineCompletion != nil,
                                      networkAvailable: pathMonitor.currentPath.status == .satisfied) {
        case .keep: break
        case .forget: updateLocalNetworkPermission { _, _ in nil }
        case .probe:
            updateLocalNetworkPermission { host, port in
                LocalNetworkCheck.state(denied: LocalNetworkProbe.isDenied(host: host, port: port))
            }
        }
        connectionActive = false
        reportConnection(loginRejected ? .rejected : .disconnected)
        loginRejected = false
        stopResponseTimer()
        workQueue.async { [weak self] in self?.stopReporting() }
        finishOffline()   // Verbindung weg, während auf die Bestätigung gewartet wurde
        scheduleReconnect()
    }
    func mqtt(_ mqtt: CocoaMQTT, didStateChangeTo state: CocoaMQTTConnState) {}
    func mqtt(_ mqtt: CocoaMQTT, didReceive trust: SecTrust, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(true)
    }
    func mqtt(_ mqtt: CocoaMQTT, didReceiveMessage message: CocoaMQTTMessage, id: UInt16) {
        let topic = message.topic
        // Ein gespeicherter Befehl käme nach jeder Verbindung erneut, z. B. „sleep“.
        guard !message.retained else {
            logMessage("Command ignored because it is retained: \(topic)", .warning)
            return
        }
        let payload = message.string ?? ""
        commandQueue.async { [weak self] in self?.handleCommand(topic: topic, payload: payload) }
    }
}

func loadConfig() throws -> AppConfig {
    let args = CommandLine.arguments
    let configPath: String
    if let index = args.firstIndex(of: "--config"), args.indices.contains(index + 1) {
        configPath = args[index + 1]
    } else {
        configPath = "\(supportDir)/mac2mqtt.yaml"
    }

    let content = try String(contentsOfFile: configPath, encoding: .utf8)
    return try YAMLDecoder().decode(AppConfig.self, from: content)
}

/// Sorgt dafür, dass der Dienst pro Benutzer nur einmal läuft (sonst würde jeder Befehl doppelt ausgeführt).
/// Die Sperre gehört dem Prozess: macOS gibt sie beim Beenden frei, auch nach einem Absturz.
/// Von launchd gestartet wird gewartet, bis die andere Instanz endet – ein Abbruch würde wegen
/// KeepAlive nur ständige Neustarts auslösen. Von Hand gestartet beendet sich der Dienst sofort.
func acquireSingleInstanceLock() {
    try? FileManager.default.createDirectory(atPath: supportDir, withIntermediateDirectories: true)
    let path = "\(supportDir)/mac2mqtt-had.lock"
    // O_CLOEXEC: Kindprozesse (perl-Helfer) dürfen die Sperre nicht erben.
    let fd = open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    guard fd >= 0 else {
        logMessage("Lock file \(path) not usable (\(String(cString: strerror(errno)))), starting without double-start protection", .warning)
        return
    }
    // fd bleibt absichtlich offen, solange der Prozess läuft.
    if flock(fd, LOCK_EX | LOCK_NB) == 0 { return }
    guard errno == EWOULDBLOCK else {
        logMessage("Locking failed (\(String(cString: strerror(errno)))), starting without double-start protection", .warning)
        return
    }
    guard getppid() == 1 else {
        logMessage("mac2mqtt-had is already running, exiting", .warning)
        exit(0)
    }
    logMessage("mac2mqtt-had is already running, waiting for the other instance to exit", .warning)
    while flock(fd, LOCK_EX) != 0 && errno == EINTR {}
}

/// YAML-Fehler zitieren die fehlerhafte Zeile – die könnte das Passwort enthalten und gehört nicht ins Log.
func startupErrorText(_ error: Error) -> String {
    if let error = error as? KeychainError { return error.errorDescription ?? "Keychain" }
    guard case DecodingError.dataCorrupted(let context) = error else { return "\(error)" }
    if case YamlError.parser(_, let problem, let mark, _)? = context.underlyingError as? YamlError {
        return "mac2mqtt.yaml is invalid (line \(mark.line)): \(problem)"
    }
    return "mac2mqtt.yaml is invalid"
}

CameraSnapshot.runIfRequested(CommandLine.arguments)
CameraStreamHelper.runIfRequested(CommandLine.arguments)

do {
    let config = try loadConfig()
    acquireSingleInstanceLock()
    DispatchQueue.global(qos: .utility).async { removeOldClientFiles() }
    // Ein Passwort in der Config hat Vorrang (Betrieb ohne App), sonst gilt der Schlüsselbund.
    // Ist er nicht lesbar, endet der Dienst mit Fehler; launchd startet ihn neu (KeepAlive).
    let configPassword = config.mqtt.password ?? ""
    let password = try configPassword.isEmpty ? MQTTPassword.read() : configPassword
    let daemon = Daemon(config: config, password: password)
    // Ob das Display schläft, meldet macOS nur Programmen mit NSApplication und laufender Haupt-Run-Loop.
    NSApplication.shared.setActivationPolicy(.prohibited)
    daemon.start()
    while true { RunLoop.main.run() }
} catch {
    logMessage("Startup error: \(startupErrorText(error))", .error)
    exit(1)
}
