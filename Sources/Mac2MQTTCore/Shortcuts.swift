import Foundation

/// A shortcut from Apple's Shortcuts app that Home Assistant may run. Only the identifier decides
/// what runs; the name is for people and follows the Shortcuts app.
public struct Shortcut: Codable, Equatable, Sendable {
    /// UUID as shown by `shortcuts list --show-identifiers`.
    public var id: String
    public var name: String?
    /// Whether Home Assistant can send a text along.
    public var input: Bool?

    public init(id: String, name: String? = nil, input: Bool? = nil) {
        self.id = id
        self.name = name
        self.input = input
    }

    public var takesText: Bool { input ?? false }
    public var title: String { name.flatMap { $0.isEmpty ? nil : $0 } ?? id }

    /// Key of the entity. Another one with text, because Home Assistant cannot turn a button into a notify entity.
    public var key: String { (takesText ? "shortcut_text_" : "shortcut_") + id.lowercased() }
    public var platform: String { takesText ? "notify" : "button" }
    /// Part of the command topic after "command/".
    public var commandName: String { Self.commandPrefix + id.lowercased() }

    public static let commandPrefix = "shortcut/"
    public static let lastRunKey = "last_shortcut"

    /// Without entries that are no UUID and without duplicates, in the same order.
    static func cleaned(_ list: [Shortcut]?) -> [Shortcut] {
        var seen = Set<UUID>()
        return (list ?? []).filter { shortcut in UUID(uuidString: shortcut.id).map { seen.insert($0).inserted } ?? false }
    }
}

extension [Shortcut] {
    /// Reads `shortcuts list --show-identifiers`: one `NAME (UUID)` per line. The name can contain brackets itself.
    public init(listing: String) {
        self = listing.split(whereSeparator: \.isNewline).compactMap { line in
            guard line.hasSuffix(")"), let bracket = line.lastIndex(of: "("), UUID(uuidString: String(line[line.index(after: bracket)...].dropLast())) != nil
            else { return nil }
            return Shortcut(id: String(line[line.index(after: bracket)...].dropLast()),
                            name: line[..<bracket].trimmingCharacters(in: .whitespaces))
        }
    }

    public func first(id: String) -> Shortcut? {
        first { $0.id.caseInsensitiveCompare(id) == .orderedSame }
    }

    /// The same shortcuts with the names they have in the Shortcuts app now.
    public func renamed(after current: [Shortcut]) -> [Shortcut] {
        map { Shortcut(id: $0.id, name: current.first(id: $0.id)?.name ?? $0.name, input: $0.input) }
    }
}

/// A row of the list in the settings.
public struct ShortcutChoice: Equatable, Sendable {
    public var shortcut: Shortcut
    public var allowed: Bool
    /// Allowed, but no longer in the Shortcuts app.
    public let missing: Bool

    /// The allowed ones by name, then all others of this Mac by name. Made once when the list is
    /// opened, so that a row does not jump when it is ticked.
    /// - Parameter available: nil if the list could not be read; then only the allowed ones are known.
    public static func all(allowed: [Shortcut], available: [Shortcut]?) -> [ShortcutChoice] {
        func sorted(_ list: [Shortcut]) -> [Shortcut] { list.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } }
        return sorted(allowed.renamed(after: available ?? [])).map {
            ShortcutChoice(shortcut: $0, allowed: true, missing: available != nil && available?.first(id: $0.id) == nil)
        } + sorted((available ?? []).filter { allowed.first(id: $0.id) == nil }).map {
            ShortcutChoice(shortcut: $0, allowed: false, missing: false)
        }
    }

    /// For the search field: any part of the name, without regard to case and accents.
    public func matches(_ search: String) -> Bool {
        let search = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return search.isEmpty || shortcut.title.range(of: search, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}

extension [ShortcutChoice] {
    public var allowed: [Shortcut] { filter(\.allowed).map(\.shortcut) }
}

public struct ShortcutRequest: Equatable, Sendable {
    public let shortcut: Shortcut
    public let text: String?

    public init(shortcut: Shortcut, text: String? = nil) {
        self.shortcut = shortcut
        self.text = text
    }

    /// Arguments for /usr/bin/shortcuts; "-" stands for the standard input.
    public var arguments: [String] { ["run", shortcut.id] + (text == nil ? [] : ["--input-path", "-"]) }
}

/// Which shortcut runs and which ones wait. One runs at a time.
public struct ShortcutQueue: Equatable, Sendable {
    public static let limit = 5

    public enum Refusal: Error, Equatable, CustomStringConvertible {
        case duplicate, full

        public var description: String {
            switch self {
            case .duplicate: "it is already running or waiting"
            case .full: "\(ShortcutQueue.limit) shortcuts are already waiting"
            }
        }
    }

    public private(set) var running: ShortcutRequest?
    public private(set) var waiting: [ShortcutRequest] = []

    public init() {}

    /// The same shortcut with another text is another request.
    /// - Returns: the request to start now, nil if it has to wait.
    public mutating func add(_ request: ShortcutRequest) throws -> ShortcutRequest? {
        guard running != request, !waiting.contains(request) else { throw Refusal.duplicate }
        guard running != nil else {
            running = request
            return request
        }
        guard waiting.count < Self.limit else { throw Refusal.full }
        waiting.append(request)
        return nil
    }

    /// - Returns: the request to start next.
    public mutating func finish() -> ShortcutRequest? {
        running = waiting.isEmpty ? nil : waiting.removeFirst()
        return running
    }

    public mutating func removeAll() { self = .init() }
}

/// What Home Assistant sees of the last run. Neither the text sent along nor the output is part of it.
public struct ShortcutStatus: Equatable, Sendable {
    public enum State: String, CaseIterable, Sendable {
        case ready, running, succeeded, failed, cancelled
    }

    public var state: State
    public var name: String?
    public var startedAt: Date?
    public var duration: TimeInterval?

    public init(state: State = .ready, name: String? = nil, startedAt: Date? = nil, duration: TimeInterval? = nil) {
        self.state = state
        self.name = name
        self.startedAt = startedAt
        self.duration = duration
    }

    public func payload(language: Language) -> String {
        let object: [String: Any] = [
            "state": language.name(of: state), "shortcut": name ?? NSNull(), "started_at": startedAt?.ISO8601Format() ?? NSNull(),
            "duration": duration.map { NSDecimalNumber(string: String(format: "%.1f", $0)) } ?? NSNull()
        ]
        let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}

extension Language {
    public func name(of state: ShortcutStatus.State) -> String {
        switch state {
        case .ready: self == .german ? "Bereit" : "Ready"
        case .running: self == .german ? "Läuft" : "Running"
        case .succeeded: self == .german ? "Erfolgreich" : "Succeeded"
        case .failed: self == .german ? "Fehlgeschlagen" : "Failed"
        case .cancelled: self == .german ? "Abgebrochen" : "Cancelled"
        }
    }
}
