import Foundation

/// Entities that depend on what the user put on a list. Their keys are not known in advance, so the
/// service remembers every one it ever announced. Otherwise it could not tell Home Assistant to
/// remove one that has left the list.
///
/// Removed ones stay in the file and are named again at every start of the service, like the fixed
/// optional entities: Home Assistant may have been off when the first removal was sent.
public struct VariableEntities: Codable, Equatable, Sendable {
    /// Key to platform, such as "binary_sensor".
    public private(set) var platforms: [String: String]

    public init(platforms: [String: String] = [:]) { self.platforms = platforms }

    /// - Returns: whether there was anything new to remember.
    public mutating func remember(_ current: [String: String]) -> Bool {
        let before = platforms
        platforms.merge(current) { _, new in new }
        return platforms != before
    }

    public static let fileName = "entities.json"

    public func write(toDirectory directory: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        try encoder.encode(self).write(to: URL(fileURLWithPath: "\(directory)/\(Self.fileName)"), options: .atomic)
    }

    /// Empty if the file is missing or cannot be read.
    public static func read(fromDirectory directory: String) -> VariableEntities {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: "\(directory)/\(fileName)")) else { return .init() }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? .init()
    }
}
