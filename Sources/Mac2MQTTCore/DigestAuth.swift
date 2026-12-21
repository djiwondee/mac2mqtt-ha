import CryptoKit
import Foundation
import Security

/// Digest access authentication (RFC 2617), which RTSP clients such as ffmpeg and go2rtc support.
/// The password never travels over the network. MD5 is what the standard prescribes for RTSP.
public struct DigestAuth: Sendable {
    public let realm: String
    public let nonce: String
    private let username: String
    private let password: String

    /// - Parameter nonce: a new random value for each connection.
    public init(username: String, password: String, realm: String = "Mac2MQTT-HA", nonce: String = DigestAuth.makeNonce()) {
        self.username = username
        self.password = password
        self.realm = realm
        self.nonce = nonce
    }

    public static func makeNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// The `WWW-Authenticate` header of a 401 response.
    public var challenge: String { #"Digest realm="\#(realm)", nonce="\#(nonce)", algorithm=MD5"# }

    /// Checks the `Authorization` header of a request.
    public func verify(header: String?, method: String) -> Bool {
        guard !password.isEmpty, let header, header.lowercased().hasPrefix("digest "),
              let fields = Self.fields(String(header.dropFirst(7))),
              let user = fields["username"], let realm = fields["realm"], let nonce = fields["nonce"],
              let uri = fields["uri"], let response = fields["response"]?.lowercased(),
              user == username, realm == self.realm, nonce == self.nonce
        else { return false }
        if let algorithm = fields["algorithm"], algorithm.uppercased() != "MD5" { return false }

        let ha1 = Self.md5("\(username):\(realm):\(password)")
        let ha2 = Self.md5("\(method):\(uri)")
        let expected: String
        switch fields["qop"] {
        case nil:
            expected = Self.md5("\(ha1):\(nonce):\(ha2)")
        case "auth":
            guard let nc = fields["nc"], let cnonce = fields["cnonce"] else { return false }
            expected = Self.md5("\(ha1):\(nonce):\(nc):\(cnonce):auth:\(ha2)")
        default:
            return false
        }
        return Self.constantTimeEqual(expected, response)
    }

    /// `name="value", name=value`, with quoted values that may contain commas.
    static func fields(_ text: String) -> [String: String]? {
        var result: [String: String] = [:]
        var rest = Substring(text)
        while true {
            rest = rest.drop { $0 == " " || $0 == "," }
            guard !rest.isEmpty else { return result }
            guard let equals = rest.firstIndex(of: "=") else { return nil }
            let name = rest[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            rest = rest[rest.index(after: equals)...].drop { $0 == " " }
            let value: Substring
            if rest.first == "\"" {
                rest = rest.dropFirst()
                guard let close = rest.firstIndex(of: "\"") else { return nil }
                value = rest[..<close]
                rest = rest[rest.index(after: close)...]
            } else {
                let end = rest.firstIndex(of: ",") ?? rest.endIndex
                value = rest[..<end]
                rest = rest[end...]
            }
            guard !name.isEmpty, result.count < 16 else { return nil }
            result[name] = value.trimmingCharacters(in: .whitespaces)
        }
    }

    static func md5(_ text: String) -> String {
        Insecure.MD5.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        return zip(x, y).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }
}
