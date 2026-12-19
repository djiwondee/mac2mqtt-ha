import Foundation

/// Übergabe einer Mitteilung vom Dienst an die App.
public struct NotificationRequest: Codable, Equatable, Sendable {
    public let title: String
    public let message: String

    public init(title: String, message: String) {
        self.title = title
        self.message = message
    }
}

public enum NotificationResult: String, Sendable {
    case posted
    /// In den Systemeinstellungen abgeschaltet.
    case denied
    /// Noch nicht erlaubt oder technisch nicht möglich.
    case unavailable
}

/// Merkt sich, wo die App liegt; sie trägt sich bei jedem Start ein.
public enum AppLocation {
    public static let fileName = "app-path"

    public static func write(_ bundlePath: String, toDirectory directory: String) throws {
        try Data(bundlePath.utf8).write(to: URL(fileURLWithPath: "\(directory)/\(fileName)"), options: .atomic)
    }

    public static func read(fromDirectory directory: String) -> String? {
        let path = try? String(contentsOfFile: "\(directory)/\(fileName)", encoding: .utf8)
        return path.flatMap { $0.isEmpty ? nil : $0 }
    }
}
