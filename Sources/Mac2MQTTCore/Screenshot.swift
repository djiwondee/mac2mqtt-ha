import CoreGraphics
import Foundation

/// A picture of the main display for Home Assistant. macOS lets only the app record the screen, so the service
/// starts the app for a moment and gets the picture through a local socket; it never touches the disk.
public enum Screenshot {
    /// Argument of the app: takes one picture for the service that listens on the socket named after it.
    public static let argument = "--screenshot"
    /// Argument of the app: prints whether it may record the screen. A running process does not always notice a change.
    public static let permissionArgument = "--screenshot-permission"

    public static let imageKey = "screenshot"
    public static let buttonKey = "take_screenshot"
    public static let lastResultKey = "last_screenshot"
    public static let keys = [buttonKey, imageKey, lastResultKey]

    /// Mosquitto 2.1 and later disconnects clients that send a packet of more than 2,000,000 bytes.
    public static let maxBytes = 1_500_000
    /// Seconds between two pictures, so that nobody can keep the Mac busy with them.
    public static let minInterval: TimeInterval = 5
    /// The service waits this long for the app.
    public static let timeLimit: TimeInterval = 15

    /// What Home Assistant sees of the last attempt.
    public enum Result: String, CaseIterable, Sendable {
        case ready, succeeded, locked, displayOff, noWindow, notAllowed, failed
    }

    /// What is in the picture. Chosen on the Mac only, never over MQTT.
    public enum Area: String, CaseIterable, Codable, Sendable {
        case screen, frontApp, allowedApps
    }

    /// A window as macOS lists it, from the front to the back.
    public struct Window: Equatable, Sendable {
        public let id: UInt32, pid: Int32, layer: Int, alpha: Double
        public let width: Double, height: Double

        public init(id: UInt32, pid: Int32, layer: Int, alpha: Double, width: Double, height: Double) {
            (self.id, self.pid, self.layer, self.alpha, self.width, self.height) = (id, pid, layer, alpha, width, height)
        }
    }

    /// The front normal window of the app: no menu, no symbol in the menu bar, no invisible helper window.
    public static func frontWindow(of pid: Int32, in windows: [Window]) -> UInt32? {
        windows.first { $0.pid == pid && $0.layer == 0 && $0.alpha > 0 && $0.width >= 50 && $0.height >= 50 }?.id
    }

    /// Exactly these apps: a helper with a longer bundle ID is another app.
    public static func isAllowed(_ bundleID: String, in apps: [String]) -> Bool {
        apps.contains { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    public struct Encoding: Equatable, Sendable {
        public let width: Int
        public let quality: Double
    }

    /// From the best to the smallest; the first one that is small enough is sent.
    public static let encodings = [Encoding(width: 1920, quality: 0.8), Encoding(width: 1920, quality: 0.6), Encoding(width: 1280, quality: 0.6)]

    /// The size of the picture for a display, never larger than the display itself.
    public static func size(ofDisplay display: (width: Int, height: Int), maxWidth: Int) -> (width: Int, height: Int) {
        guard display.width > maxWidth else { return display }
        return (maxWidth, max(1, Int((Double(display.height) * Double(maxWidth) / Double(display.width)).rounded())))
    }

    /// nil if even the smallest one is too large.
    public static func firstFitting(maxBytes: Int = maxBytes, _ encode: (Encoding) -> Data?) -> Data? {
        for encoding in encodings {
            if let data = encode(encoding), !data.isEmpty, data.count <= maxBytes { return data }
        }
        return nil
    }

    /// Why there must be no picture now, nil if nothing speaks against it.
    public static func obstacle(locked: Bool, onConsole: Bool, displayAsleep: Bool) -> Result? {
        if displayAsleep { return .displayOff }
        // Another user is at the Mac: this one's session is behind the login window, as good as locked.
        return locked || !onConsole ? .locked : nil
    }

    public static func currentObstacle() -> Result? {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return obstacle(locked: session?["CGSSessionScreenIsLocked"] as? Bool ?? false,
                        // Without a session there is no display to record either.
                        onConsole: session?[kCGSessionOnConsoleKey as String] as? Bool ?? false,
                        displayAsleep: CGDisplayIsAsleep(CGMainDisplayID()) != 0)
    }
}

/// What the service asks for. It goes through the socket: arguments can be read, and set, by any program.
public struct ScreenshotRequest: Codable, Equatable, Sendable {
    public let area: Screenshot.Area
    /// Bundle IDs, for .allowedApps.
    public let apps: [String]
    /// The app in front before this one was started, for .frontApp.
    public let frontApp: Int32?

    public init(area: Screenshot.Area, apps: [String] = [], frontApp: Int32? = nil) {
        self.area = area
        self.apps = apps
        self.frontApp = frontApp
    }
}

/// What the app sends back: a line with the result and the size, then the picture.
public struct ScreenshotAnswer: Equatable, Sendable {
    public let result: Screenshot.Result
    /// Only with .succeeded.
    public let jpeg: Data

    public init(_ result: Screenshot.Result, jpeg: Data = Data()) {
        self.result = result
        self.jpeg = jpeg
    }

    public var data: Data { Data("\(result.rawValue) \(jpeg.count)\n".utf8) + jpeg }
    public static let maxLength = Screenshot.maxBytes + 100

    /// nil if something is missing, too large or not a JPEG file.
    public init?(data: Data) {
        guard let end = data.prefix(60).firstIndex(of: 0x0A) else { return nil }
        let header = String(decoding: data[data.startIndex..<end], as: UTF8.self).split(separator: " ")
        let body = Data(data[data.index(after: end)...])
        guard header.count == 2, let result = Screenshot.Result(rawValue: String(header[0])), Int(header[1]) == body.count else { return nil }
        if result == .succeeded {
            guard body.count <= Screenshot.maxBytes, body.starts(with: [0xFF, 0xD8, 0xFF]) else { return nil }
        } else if !body.isEmpty { return nil }
        self.init(result, jpeg: body)
    }
}

/// Lets one picture through at a time, and not too many.
public struct ScreenshotGate: Sendable {
    public enum Refusal: Error, Equatable, CustomStringConvertible {
        case running, tooSoon

        public var description: String {
            switch self {
            case .running: "another screenshot is being taken"
            case .tooSoon: "the last screenshot was less than \(Int(Screenshot.minInterval)) seconds ago"
            }
        }
    }

    private var running = false
    private var last: Date?

    public init() {}

    public mutating func begin(at now: Date) throws {
        guard !running else { throw Refusal.running }
        // A clock that was set back must not block it for long.
        if let last, (0..<Screenshot.minInterval).contains(now.timeIntervalSince(last)) { throw Refusal.tooSoon }
        running = true
        last = now
    }

    public mutating func end() { running = false }
}

extension Language {
    public func name(of result: Screenshot.Result) -> String {
        switch result {
        case .ready: self == .german ? "Bereit" : "Ready"
        case .succeeded: self == .german ? "Erfolgreich" : "Succeeded"
        case .locked: self == .german ? "Gesperrt" : "Locked"
        case .displayOff: self == .german ? "Display aus" : "Display off"
        case .noWindow: self == .german ? "Kein Fenster" : "No window"
        case .notAllowed: self == .german ? "Keine Berechtigung" : "Not allowed"
        case .failed: self == .german ? "Fehlgeschlagen" : "Failed"
        }
    }
}
