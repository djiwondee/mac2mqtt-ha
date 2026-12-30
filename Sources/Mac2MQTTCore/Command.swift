import Foundation

public enum MediaPlaybackCommand: String, Equatable, Sendable {
    case play, pause, toggle
}

/// Alles, was per MQTT ausgelöst werden kann. Andere Topics und Werte werden abgewiesen.
public enum Command: Equatable, Sendable {
    case volume(Int)
    case brightness(Int)
    case mute(Bool)
    case sleep
    case lock
    case shutdown
    case display(on: Bool)
    case say(String)
    case notification(title: String, message: String)
    case startScreenSaver
    case screenSaver(String)
    case app(String)
    case media(MediaPlaybackCommand)
    case snapshot
    case screenshot
    case cameraStream(Bool)
    /// Opens Software Update on the Mac. Installing stays with the person in front of it.
    case openSoftwareUpdate
    case checkUpdates
    case shortcut(ShortcutRequest)

    public static let maxTextLength = 2000

    public struct Rejected: Error, Equatable, CustomStringConvertible {
        public let description: String
    }

    /// - Parameters:
    ///   - name: the part of the topic after "command/".
    ///   - features: what is turned on on this Mac; everything else is rejected.
    public static func parse(name: String, payload: String, features: Features) throws -> Command {
        let value = payload.trimmingCharacters(in: .whitespacesAndNewlines)

        func expect(_ allowed: String..., as command: Command) throws -> Command {
            guard allowed.contains(value) else { throw invalid(allowed.joined(separator: " or ")) }
            return command
        }
        // Der Wert selbst bleibt aus dem Protokoll, er kann private Texte enthalten.
        func invalid(_ expected: String) -> Rejected { Rejected(description: "\(name): invalid payload, expected \(expected)") }

        switch name {
        case "volume":
            guard let volume = Int(value), (0...100).contains(volume) else { throw invalid("an integer from 0 to 100") }
            return .volume(volume)
        case "brightness":
            guard features.brightness else { throw Rejected(description: "\(name): brightness control is turned off in the settings") }
            guard let brightness = Int(value), (0...100).contains(brightness) else { throw invalid("an integer from 0 to 100") }
            return .brightness(brightness)
        case "mute":
            switch value {
            case "true": return .mute(true)
            case "false": return .mute(false)
            default: throw invalid("true or false")
            }
        case "sleep": return try expect("sleep", as: .sleep)
        case "shutdown": return try expect("shutdown", as: .shutdown)
        case "lock":
            guard features.lock else { throw Rejected(description: "\(name): locking the screen is turned off in the settings") }
            return try expect("lock", as: .lock)
        case "displaysleep": return try expect("displaysleep", as: .display(on: false))
        case "displaywake": return try expect("displaywake", "wake", as: .display(on: true))
        case "display":
            switch value {
            case "wake": return .display(on: true)
            case "sleep": return .display(on: false)
            default: throw invalid("wake or sleep")
            }
        case "media_playback", "play_pause":
            guard features.media else { throw Rejected(description: "\(name): media is turned off in the settings") }
            if name == "play_pause" { return .media(.toggle) }
            guard let media = MediaPlaybackCommand(rawValue: value) else { throw invalid("play, pause or toggle") }
            return .media(media)
        case "snapshot":
            guard features.snapshots else { throw Rejected(description: "\(name): camera snapshots are turned off in the settings") }
            return try expect("snapshot", as: .snapshot)
        case "screenshot":
            guard features.screenshot else { throw Rejected(description: "\(name): screenshots are turned off in the settings") }
            return try expect("screenshot", as: .screenshot)
        case "camera_stream":
            // Home Assistant can only switch the stream within what was allowed on the Mac itself.
            guard features.cameraStream else { throw Rejected(description: "\(name): the camera stream is turned off in the settings") }
            switch value {
            case "on": return .cameraStream(true)
            case "off": return .cameraStream(false)
            default: throw invalid("on or off")
            }
        case "macos_update", "check_updates":
            guard features.softwareUpdates else { throw Rejected(description: "\(name): macOS updates are turned off in the settings") }
            return try name == "check_updates" ? expect("check", as: .checkUpdates) : expect("install", as: .openSoftwareUpdate)
        case "say":
            return .say(try text(value, name))
        case "notification":
            return try notification(value, name)
        case "screensaver":
            if let saver = features.screenSavers.first(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) { return .screenSaver(saver) }
            guard value == "start" else { throw invalid("start or the name of an installed screen saver") }
            return .startScreenSaver
        case "app":
            guard let app = features.apps.first(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) else {
                throw invalid("an app from the list in mac2mqtt.yaml")
            }
            return .app(app)
        case _ where name.hasPrefix(Shortcut.commandPrefix):
            // Only the identifier counts, and only if it is on the list in the settings.
            guard let shortcut = features.shortcuts.first(id: String(name.dropFirst(Shortcut.commandPrefix.count))) else {
                throw Rejected(description: "shortcut: not on the list in the settings")
            }
            guard shortcut.takesText || value == "run" else { throw Rejected(description: "shortcut: invalid payload, expected run") }
            return .shortcut(.init(shortcut: shortcut, text: shortcut.takesText ? try text(value, "shortcut") : nil))
        default:
            throw Rejected(description: "unknown command")
        }
    }

    private static func text(_ value: String, _ name: String) throws -> String {
        guard !value.isEmpty else { throw Rejected(description: "\(name): empty text") }
        guard value.count <= maxTextLength else { throw Rejected(description: "\(name): text is longer than \(maxTextLength) characters") }
        return value
    }

    /// Reiner Text oder {"title": "...", "message": "..."}. Die Entitäten schicken „default_title“ statt
    /// „title“; ihre „message“ darf selbst wieder beides sein, ein Titel darin hat Vorrang.
    private static func notification(_ value: String, _ name: String, defaultTitle: String = AppIdentity.current.name) throws -> Command {
        guard let object = try? JSONSerialization.jsonObject(with: Data(value.utf8)) as? [String: Any] else {
            return .notification(title: defaultTitle, message: try text(value, name))
        }
        guard let message = object["message"] as? String else { throw Rejected(description: "\(name): JSON without \"message\"") }
        if object.keys.contains("default_title") {
            let title = (object["default_title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return try notification(message.trimmingCharacters(in: .whitespacesAndNewlines), name,
                                    defaultTitle: title.isEmpty ? defaultTitle : try text(title, name))
        }
        return .notification(title: try text(object["title"] as? String ?? defaultTitle, name), message: try text(message, name))
    }
}

extension Command {
    /// Für das Protokoll; Texte erscheinen nur mit ihrer Länge.
    public var logText: String {
        switch self {
        case .volume(let value): "volume \(value)"
        case .brightness(let value): "brightness \(value)"
        case .mute(let value): "mute \(value)"
        case .sleep: "sleep"
        case .shutdown: "shutdown"
        case .lock: "lock"
        case .display(let on): "display \(on ? "wake" : "sleep")"
        case .say(let text): "say (\(text.count) characters)"
        case .notification(_, let message): "notification (\(message.count) characters)"
        case .startScreenSaver: "screensaver start"
        case .screenSaver(let name): "screensaver \(name)"
        case .app(let name): "app \(name)"
        case .media(let command): "media_playback \(command.rawValue)"
        case .snapshot: "snapshot"
        case .screenshot: "screenshot"
        case .cameraStream(let on): "camera_stream \(on ? "on" : "off")"
        case .openSoftwareUpdate: "open Software Update"
        case .checkUpdates: "check for macOS updates"
        case .shortcut(let request): "shortcut \(request.shortcut.title)" + (request.text.map { " (\($0.count) characters)" } ?? "")
        }
    }
}
