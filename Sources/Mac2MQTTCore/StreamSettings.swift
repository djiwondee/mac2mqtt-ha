import Foundation

/// The camera stream's settings, checked and completed with defaults. Invalid values never reach the
/// stream: they fall back to the default and are listed in `problems`.
public struct StreamSettings: Equatable, Sendable {
    public struct Resolution: Equatable, Sendable {
        public let width: Int
        public let height: Int

        public var text: String { "\(width)x\(height)" }
    }

    public static let defaultPort = 8554
    public static let defaultPath = "camera"
    public static let defaultUsername = "mac2mqtt"
    public static let resolutions = [Resolution(width: 1280, height: 720), Resolution(width: 1920, height: 1080)]
    public static let fpsRange = 1...30
    public static let defaultFPS = 15
    public static let bitrateRange = 250...8000
    public static let defaultBitrateKbps = 1500

    public let host: String
    public let port: Int
    public let path: String
    public let resolution: Resolution
    public let fps: Int
    public let bitrateKbps: Int
    /// Normalized IP addresses; empty means every client with the password.
    public let allowedClients: [String]
    public let username: String
    /// Settings that were ignored.
    public let problems: [Problem]

    /// The description is the English text for the log; the app has its own, translated texts.
    public enum Problem: Hashable, Sendable, CustomStringConvertible {
        case host(String), port(Int), path(String), resolution(String), fps(Int), bitrate(Int), client(String), username(String)

        public var description: String {
            switch self {
            case .host(let host): "stream host \"\(host)\" is not a host name or IP address"
            case .port(let port): "stream port \(port) is not between 1024 and 65535"
            case .path(let path): "stream path \"\(path)\" may only contain letters, digits, _ and -"
            case .resolution(let text): "stream resolution \"\(text)\" is not one of \(StreamSettings.resolutions.map(\.text).joined(separator: ", "))"
            case .fps(let fps): "stream fps \(fps) is not between \(fpsRange.lowerBound) and \(fpsRange.upperBound)"
            case .bitrate(let rate): "stream bitrate \(rate) kbit/s is not between \(bitrateRange.lowerBound) and \(bitrateRange.upperBound)"
            case .client(let client): "allowed client \"\(client)\" is not an IP address"
            case .username(let name): "stream user name \"\(name)\" may not contain : or \""
            }
        }
    }

    /// - Parameter defaultHost: this Mac's address for the URL, usually `<LocalHostName>.local`.
    public init(_ stream: AppConfig.Stream?, defaultHost: String) {
        var problems: [Problem] = []

        let host = stream?.host?.trimmingCharacters(in: .whitespaces) ?? ""
        if !host.isEmpty, !Self.isValidHost(host) { problems.append(.host(host)) }
        self.host = !host.isEmpty && Self.isValidHost(host) ? host : defaultHost

        // Ports below 1024 need root on macOS; the service runs as the user.
        let port = stream?.port ?? Self.defaultPort
        if !(1024...65535).contains(port) { problems.append(.port(port)) }
        self.port = (1024...65535).contains(port) ? port : Self.defaultPort

        let path = stream?.path ?? Self.defaultPath
        let pathIsValid = !path.isEmpty && path.count <= 64 && path.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
        if !pathIsValid { problems.append(.path(path)) }
        self.path = pathIsValid ? path : Self.defaultPath

        let resolution = stream?.resolution.map { text in Self.resolutions.first { $0.text == text.lowercased() } }
        if case .some(.none) = resolution { problems.append(.resolution(stream?.resolution ?? "")) }
        self.resolution = (resolution ?? nil) ?? Self.resolutions[0]

        let fps = stream?.fps ?? Self.defaultFPS
        if !Self.fpsRange.contains(fps) { problems.append(.fps(fps)) }
        self.fps = Self.fpsRange.contains(fps) ? fps : Self.defaultFPS

        let bitrate = stream?.bitrateKbps ?? Self.defaultBitrateKbps
        if !Self.bitrateRange.contains(bitrate) {
            problems.append(.bitrate(bitrate))
        }
        self.bitrateKbps = Self.bitrateRange.contains(bitrate) ? bitrate : Self.defaultBitrateKbps

        var clients: [String] = []
        for entry in stream?.allowedClients ?? [] {
            let trimmed = entry.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if let address = IPAddress.normalized(trimmed) {
                if !clients.contains(address) { clients.append(address) }
            } else {
                problems.append(.client(trimmed))
            }
        }
        // A list that only had invalid entries must not open the stream to everyone.
        if clients.isEmpty, !(stream?.allowedClients ?? []).allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            clients = [IPAddress.none]
        }
        self.allowedClients = clients

        let username = stream?.username?.trimmingCharacters(in: .whitespaces) ?? ""
        let usernameIsValid = !username.isEmpty && username.count <= 64 && !username.contains(where: { $0 == ":" || $0 == "\"" || $0.isNewline })
        if !username.isEmpty, !usernameIsValid { problems.append(.username(username)) }
        self.username = usernameIsValid ? username : Self.defaultUsername

        self.problems = problems
    }

    /// The URL for Home Assistant, without user name and password.
    public var url: String {
        let host = self.host.contains(":") ? "[\(self.host)]" : self.host   // IPv6
        return "rtsp://\(host):\(port)/\(path)"
    }

    /// Whether a client at this address may connect at all, before it logs in.
    public func allows(client address: String) -> Bool {
        guard !allowedClients.isEmpty else { return true }
        guard let address = IPAddress.normalized(address) else { return false }
        return allowedClients.contains(address)
    }

    public var logText: String {
        "\(url), \(resolution.text), \(fps) fps, \(bitrateKbps) kbit/s, user \(username), "
            + "clients \(allowedClients.isEmpty ? "any" : allowedClients.joined(separator: ", "))"
    }

    static func isValidHost(_ host: String) -> Bool {
        if IPAddress.normalized(host) != nil { return true }
        guard host.count <= 253 else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        return labels.allSatisfy { label in
            !label.isEmpty && label.count <= 63 && label.first != "-" && label.last != "-"
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }
}

/// IP addresses in one spelling, so that "::ffff:192.168.1.5" and "192.168.1.5" compare equal.
public enum IPAddress {
    /// Matches no client; stands in for a list of allowed clients that had only invalid entries.
    static let none = "none"

    public static func normalized(_ text: String) -> String? {
        var text = text
        if text.hasPrefix("[") && text.hasSuffix("]") { text = String(text.dropFirst().dropLast()) }
        if let zone = text.firstIndex(of: "%") { text = String(text[..<zone]) }   // fe80::1%en0
        var v4 = in_addr()
        if inet_pton(AF_INET, text, &v4) == 1 { return withUnsafeBytes(of: &v4) { format(AF_INET, $0.baseAddress!, Int(INET_ADDRSTRLEN)) } }
        var v6 = in6_addr()
        guard inet_pton(AF_INET6, text, &v6) == 1 else { return nil }
        // IPv4-mapped (::ffff:a.b.c.d): the same client as its IPv4 address
        let bytes = withUnsafeBytes(of: v6) { Array($0) }
        if bytes[0..<10].allSatisfy({ $0 == 0 }) && bytes[10] == 0xff && bytes[11] == 0xff {
            return bytes[12...].map(String.init).joined(separator: ".")
        }
        return withUnsafeBytes(of: &v6) { format(AF_INET6, $0.baseAddress!, Int(INET6_ADDRSTRLEN)) }
    }

    private static func format(_ family: Int32, _ address: UnsafeRawPointer, _ length: Int) -> String? {
        var buffer = [CChar](repeating: 0, count: length)
        guard inet_ntop(family, address, &buffer, socklen_t(length)) != nil else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }
}

/// What the service hands to the stream helper on its standard input, so that the password
/// never shows up in the process list.
public struct StreamLaunch: Codable, Equatable, Sendable {
    public var stream: AppConfig.Stream?
    /// Unique ID of the chosen camera, nil for the default one.
    public var device: String?
    public var password: String
    public var defaultHost: String

    public init(stream: AppConfig.Stream?, device: String?, password: String, defaultHost: String) {
        self.stream = stream
        self.device = device
        self.password = password
        self.defaultHost = defaultHost
    }

    public var settings: StreamSettings { StreamSettings(stream, defaultHost: defaultHost) }
}

/// Lines the stream helper writes to its standard output for the service.
public enum StreamHelperMessage: Equatable, Sendable {
    /// The server listens on its port.
    case ready
    /// Number of clients that receive the picture right now.
    case clients(Int)
    case log(String)
    case warning(String)

    public var line: String {
        switch self {
        case .ready: "ready"
        case .clients(let count): "clients \(count)"
        case .log(let text): "log \(Self.oneLine(text))"
        case .warning(let text): "warning \(Self.oneLine(text))"
        }
    }

    public init?(line: String) {
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
        switch (parts.first, parts.count) {
        case ("ready", 1): self = .ready
        case ("clients", 2): guard let count = Int(parts[1]), count >= 0 else { return nil }; self = .clients(count)
        case ("log", 2): self = .log(parts[1])
        case ("warning", 2): self = .warning(parts[1])
        default: return nil
        }
    }

    private static func oneLine(_ text: String) -> String {
        text.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
    }
}
