import Foundation

/// What the server answers one client, without any network or camera: the stream server feeds it
/// requests and acts on the events. Read-only by design: there is no ANNOUNCE or RECORD.
public struct RTSPConnection: Sendable {
    public enum State: Equatable, Sendable { case initial, ready, playing }

    public enum Event: Equatable, Sendable {
        case none
        /// Wrong user name or password. The server slows the client down.
        case authFailed
        /// Start sending RTP on this interleaved channel.
        case play(channel: UInt8)
        case pause
        /// TEARDOWN: stop sending and close the connection.
        case close
    }

    public static let methods = ["OPTIONS", "DESCRIBE", "SETUP", "PLAY", "PAUSE", "TEARDOWN", "GET_PARAMETER"]
    /// Seconds without a request after which a client counts as gone; announced in the Session header.
    public static let sessionTimeout = 60

    public let sessionID: String
    public private(set) var state = State.initial
    public private(set) var channel: UInt8 = 0

    private let path: String
    private let fps: Int
    private let auth: DigestAuth
    private let sdpSessionID: UInt32

    public init(settings: StreamSettings, auth: DigestAuth, sessionID: String = String(format: "%016llX", UInt64.random(in: 1...UInt64.max))) {
        self.path = settings.path
        self.fps = settings.fps
        self.auth = auth
        self.sessionID = sessionID
        self.sdpSessionID = .random(in: 1...UInt32.max)
    }

    /// True for a DESCRIBE that will be answered with the stream description once the encoder runs:
    /// right path and valid credentials. Only then may the camera start.
    public func needsParameters(_ request: RTSPRequest) -> Bool {
        request.method == "DESCRIBE" && auth.verify(header: request.headers["authorization"], method: request.method)
            && Self.resource(of: request.uri)?.path == path
    }

    /// - Parameter parameters: the encoder's SPS and PPS; DESCRIBE fails without them.
    public mutating func handle(_ request: RTSPRequest, parameters: (sps: Data, pps: Data)?) -> (RTSPResponse, Event) {
        let method = request.method
        guard Self.methods.contains(method) else {
            return (RTSPResponse(405, headers: [("Public", Self.methods.joined(separator: ", "))]), .none)
        }
        if method == "OPTIONS" {
            return (RTSPResponse(200, headers: [("Public", Self.methods.joined(separator: ", "))]), .none)
        }
        let credentials = request.headers["authorization"]
        guard auth.verify(header: credentials, method: method) else {
            // The first request without credentials is the normal start of the exchange.
            return (RTSPResponse(401, headers: [("WWW-Authenticate", auth.challenge)]), credentials == nil ? .none : .authFailed)
        }
        guard let resource = Self.resource(of: request.uri), resource.path == path else {
            return (RTSPResponse(404), .none)
        }
        if let session = request.headers["session"], session.split(separator: ";").first.map(String.init) != sessionID, method != "DESCRIBE" {
            return (RTSPResponse(454), .none)
        }

        switch method {
        case "DESCRIBE":
            guard resource.track == nil else { return (RTSPResponse(404), .none) }
            guard let parameters else { return (RTSPResponse(503), .none) }
            let base = request.uri.hasSuffix("/") ? request.uri : request.uri + "/"
            return (RTSPResponse(200, headers: [("Content-Type", "application/sdp"), ("Content-Base", base)],
                                 body: SDP.describe(sps: parameters.sps, pps: parameters.pps, fps: fps, sessionID: sdpSessionID)), .none)
        case "SETUP":
            guard resource.track == nil || resource.track == SDP.trackID else { return (RTSPResponse(404), .none) }
            guard state != .playing else { return (RTSPResponse(455), .none) }
            guard let transport = request.headers["transport"], let channels = Self.interleavedChannels(transport) else {
                return (RTSPResponse(461), .none)   // only RTP over the RTSP connection (TCP)
            }
            channel = channels.0
            state = .ready
            return (RTSPResponse(200, headers: [
                ("Transport", "RTP/AVP/TCP;unicast;interleaved=\(channels.0)-\(channels.1)"),
                ("Session", "\(sessionID);timeout=\(Self.sessionTimeout)")
            ]), .none)
        case "PLAY":
            guard state != .initial else { return (RTSPResponse(455), .none) }
            state = .playing
            return (RTSPResponse(200, headers: [("Session", sessionID), ("Range", "npt=0.000-")]), .play(channel: channel))
        case "PAUSE":
            guard state != .initial else { return (RTSPResponse(455), .none) }
            state = .ready
            return (RTSPResponse(200, headers: [("Session", sessionID)]), .pause)
        case "TEARDOWN":
            state = .initial
            return (RTSPResponse(200, headers: [("Session", sessionID)]), .close)
        default:   // GET_PARAMETER: keep-alive
            return (RTSPResponse(200, headers: [("Session", sessionID)]), .none)
        }
    }

    /// `rtsp://host:port/camera/trackID=0?x` → ("camera", "trackID=0").
    static func resource(of uri: String) -> (path: String, track: String?)? {
        guard let components = URLComponents(string: uri), components.scheme?.lowercased() == "rtsp" else { return nil }
        let parts = components.path.split(separator: "/").map(String.init)
        switch parts.count {
        case 1: return (parts[0], nil)
        case 2: return (parts[0], parts[1])
        default: return nil
        }
    }

    /// `RTP/AVP/TCP;unicast;interleaved=0-1` → (0, 1). nil for UDP.
    static func interleavedChannels(_ transport: String) -> (UInt8, UInt8)? {
        // A client may offer several transports separated by commas; take the first one over TCP.
        for option in transport.split(separator: ",") {
            let fields = option.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            guard fields.first?.uppercased() == "RTP/AVP/TCP" else { continue }
            guard let field = fields.first(where: { $0.lowercased().hasPrefix("interleaved=") }) else { return (0, 1) }
            let numbers = field.dropFirst("interleaved=".count).split(separator: "-").compactMap { UInt8($0) }
            guard let first = numbers.first, first < 255 else { return nil }
            return (first, numbers.count > 1 ? numbers[1] : first + 1)
        }
        return nil
    }
}
