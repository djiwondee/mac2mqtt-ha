import Foundation

/// Was gerade läuft oder pausiert ist. Geht als eine JSON-Nachricht auf „status/media“, aus der sich
/// Home Assistant die drei Sensoren holt; fehlende Angaben sind null und dort „unbekannt“.
public struct MediaInfo: Equatable, Sendable {
    public var title: String?
    public var artist: String?
    public var app: String?

    /// Längere Zustände verwirft Home Assistant.
    static let maxLength = 255

    public init(title: String? = nil, artist: String? = nil, app: String? = nil) {
        self.title = Self.clean(title)
        self.artist = Self.clean(artist)
        self.app = Self.clean(app)
    }

    public var payload: String {
        let values: [String: Any] = ["title": title ?? NSNull(), "artist": artist ?? NSNull(), "app": app ?? NSNull()]
        let data = try? JSONSerialization.data(withJSONObject: values, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data ?? Data("{}".utf8), as: UTF8.self)
    }

    private static func clean(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        // Home Assistant zählt Unicode-Zeichen einzeln, nicht zusammengesetzte wie Swift.
        guard value.unicodeScalars.count > maxLength else { return value }
        return String(String.UnicodeScalarView(value.unicodeScalars.prefix(maxLength - 1))) + "…"
    }
}
