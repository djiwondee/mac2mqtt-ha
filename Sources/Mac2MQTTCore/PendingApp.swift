import Foundation

/// The app that was chosen in Home Assistant while the Mac was locked. macOS shows no app in front of
/// the lock screen, so it comes to the front once the Mac is unlocked. Only the last one counts, and
/// only for a short time: after a night nobody expects it any more.
public struct PendingApp: Equatable, Sendable {
    public static let lifetime: TimeInterval = 600

    private var name: String?
    private var chosenAt = Date.distantPast

    public init() {}

    public mutating func choose(_ name: String, at now: Date) {
        self.name = name
        chosenAt = now
    }

    /// The app to bring to the front now, if any. Forgets it either way.
    public mutating func take(at now: Date) -> String? {
        defer { name = nil }
        return (0...Self.lifetime).contains(now.timeIntervalSince(chosenAt)) ? name : nil
    }
}
