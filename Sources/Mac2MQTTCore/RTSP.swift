import Foundation

/// A request from an RTSP client (RFC 2326). Only what a camera with one fixed stream needs.
public struct RTSPRequest: Equatable, Sendable {
    public let method: String
    public let uri: String
    /// Header names in lower case.
    public let headers: [String: String]

    public var cseq: String? { headers["cseq"] }

    public init(method: String, uri: String, headers: [String: String]) {
        self.method = method
        self.uri = uri
        self.headers = headers
    }
}

/// Splits what a client sends into requests. Clients also send RTCP reports on the same connection
/// (`$`, channel, length, data); those are skipped.
public struct RTSPParser: Sendable {
    public enum Item: Equatable, Sendable {
        case request(RTSPRequest)
        case interleaved(channel: UInt8, length: Int)
    }

    public struct Invalid: Error, Equatable, CustomStringConvertible {
        public let description: String
    }

    /// Limits against clients that send endless or huge requests.
    public static let maxHeaderBytes = 8192
    public static let maxHeaderLines = 32
    public static let maxBodyBytes = 4096

    private var buffer = Data()

    public init() {}

    public mutating func append(_ data: Data) { buffer.append(data) }

    /// The next complete item, nil if more data is needed. A thrown error means the connection must be closed.
    public mutating func next() throws -> Item? {
        guard let first = buffer.first else { return nil }
        if first == 0x24 {   // "$"
            guard buffer.count >= 4 else { return nil }
            let start = buffer.startIndex
            let channel = buffer[start + 1]
            let length = Int(buffer[start + 2]) << 8 | Int(buffer[start + 3])
            guard buffer.count >= 4 + length else { return nil }
            buffer.removeFirst(4 + length)
            return .interleaved(channel: channel, length: length)
        }
        guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else {
            if buffer.count > Self.maxHeaderBytes { throw Invalid(description: "request header is too long") }
            return nil
        }
        let headerLength = end.upperBound - buffer.startIndex
        guard headerLength <= Self.maxHeaderBytes else { throw Invalid(description: "request header is too long") }
        guard let text = String(data: buffer[buffer.startIndex..<end.lowerBound], encoding: .utf8) else {
            throw Invalid(description: "request is not UTF-8")
        }
        let lines = text.components(separatedBy: "\r\n")
        guard lines.count <= Self.maxHeaderLines + 1 else { throw Invalid(description: "too many header lines") }
        let parts = lines[0].split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[2] == "RTSP/1.0", !parts[0].isEmpty, parts[0].allSatisfy({ $0.isASCII && $0.isUppercase || $0 == "_" }),
              !parts[1].isEmpty, parts[1].count <= 1024
        else { throw Invalid(description: "not an RTSP/1.0 request") }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { throw Invalid(description: "header line without colon") }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else {
                throw Invalid(description: "invalid header name")
            }
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let bodyLength = Int(headers["content-length"] ?? "0") ?? -1
        guard (0...Self.maxBodyBytes).contains(bodyLength) else { throw Invalid(description: "invalid content length") }
        guard buffer.count >= headerLength + bodyLength else { return nil }
        buffer.removeFirst(headerLength + bodyLength)   // a body (GET_PARAMETER) is not needed
        return .request(RTSPRequest(method: String(parts[0]), uri: String(parts[1]), headers: headers))
    }
}

public struct RTSPResponse: Equatable, Sendable {
    public let status: Int
    public let headers: [(String, String)]
    public let body: String

    public init(_ status: Int, headers: [(String, String)] = [], body: String = "") {
        self.status = status
        self.headers = headers
        self.body = body
    }

    public static func == (a: RTSPResponse, b: RTSPResponse) -> Bool {
        a.status == b.status && a.body == b.body && a.headers.map { "\($0.0): \($0.1)" } == b.headers.map { "\($0.0): \($0.1)" }
    }

    public func header(_ name: String) -> String? { headers.first { $0.0.lowercased() == name.lowercased() }?.1 }

    public func text(cseq: String?) -> String {
        var lines = ["RTSP/1.0 \(status) \(Self.reason(status))"]
        if let cseq { lines.append("CSeq: \(cseq)") }
        lines.append("Server: Mac2MQTT-HA")
        lines += headers.map { "\($0.0): \($0.1)" }
        if !body.isEmpty { lines.append("Content-Length: \(body.utf8.count)") }
        return lines.joined(separator: "\r\n") + "\r\n\r\n" + body
    }

    static func reason(_ status: Int) -> String {
        switch status {
        case 200: "OK"
        case 400: "Bad Request"
        case 401: "Unauthorized"
        case 403: "Forbidden"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 453: "Not Enough Bandwidth"
        case 454: "Session Not Found"
        case 455: "Method Not Valid in This State"
        case 461: "Unsupported Transport"
        case 503: "Service Unavailable"
        default: "Error"
        }
    }
}
