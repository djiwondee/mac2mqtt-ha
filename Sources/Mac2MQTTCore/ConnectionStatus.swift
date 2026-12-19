import Foundation

/// Verbindungsstatus, den der Dienst für die Menüleisten-App in eine kleine Datei schreibt.
/// Er ändert sich selten und wird nur beim Öffnen des Menüs gelesen.
public struct ConnectionStatus: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable {
        case connecting, connected, disconnected, rejected
    }

    public var state: State
    public var broker: String

    public init(state: State, broker: String) {
        self.state = state
        self.broker = broker
    }

    public static let fileName = "status.json"

    public func write(toDirectory directory: String) throws {
        try JSONEncoder().encode(self).write(to: URL(fileURLWithPath: "\(directory)/\(Self.fileName)"), options: .atomic)
    }

    /// nil, wenn die Datei fehlt oder von einer anderen Version stammt.
    public static func read(fromDirectory directory: String) -> ConnectionStatus? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: "\(directory)/\(fileName)")) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}
