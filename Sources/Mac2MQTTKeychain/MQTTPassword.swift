import Foundation
import Security
import Mac2MQTTCore

/// Fehler enthalten bewusst nie das Passwort oder die Rohausgabe von `security`.
/// Übersetzt wird nur in der App; der Dienst hat keine Sprachdateien und protokolliert daher Englisch.
public enum KeychainError: LocalizedError {
    case toolFailed(String, Int32)
    case unreadable
    case verifyFailed

    public var errorDescription: String? {
        switch self {
        case .toolFailed(let action, let code): return String(localized: "Keychain: “\(action)” failed (code \(code)).")
        case .unreadable: return String(localized: "Keychain: the response could not be read.")
        case .verifyFailed: return String(localized: "Keychain: the password was not stored correctly.")
        }
    }
}

/// MQTT-Passwort im Login-Schlüsselbund.
/// Zugriff über /usr/bin/security: App und Dienst sind unsigniert, bei direktem Zugriff würde macOS
/// nach jedem neuen Build erneut um Erlaubnis fragen.
public enum MQTTPassword {
    public static let service = AppIdentity.current.keychainService
    public static let account = "mqtt"
    /// So heißt der Eintrag beim Original ab 0.14.
    public static let originalAccount = "mqtt-password"
    private static let notFound: Int32 = 44

    /// nil, wenn kein Passwort gespeichert ist.
    public static func read(service: String = service, account: String = account) throws -> String? {
        // -g statt -w: -w gibt Nicht-ASCII-Passwörter als Hex aus, ohne das kenntlich zu machen.
        let (code, output) = try security(["find-generic-password", "-s", service, "-a", account, "-g"])
        if code == notFound { return nil }
        guard code == 0 else { throw KeychainError.toolFailed(String(localized: "read"), code) }
        return try parse(output)
    }

    public static func save(_ password: String, service: String = service, account: String = account) throws {
        // Über stdin, damit das Passwort nicht in der Prozessliste steht; Hex erspart das Quoting.
        let hex = password.utf8.map { String(format: "%02x", $0) }.joined()
        let (code, _) = try security(["-i"], input: "add-generic-password -U -s \(service) -a \(account) -X \(hex)\n")
        guard code == 0 else { throw KeychainError.toolFailed(String(localized: "save"), code) }
        // `security -i` meldet Fehler einzelner Befehle nicht zuverlässig, daher zurücklesen.
        guard try read(service: service, account: account) == password else { throw KeychainError.verifyFailed }
    }

    public static func delete(service: String = service, account: String = account) throws {
        let (code, _) = try security(["delete-generic-password", "-s", service, "-a", account])
        guard code == 0 || code == notFound else { throw KeychainError.toolFailed(String(localized: "delete"), code) }
    }

    /// Zeile `password: "abc"` oder, bei Sonderzeichen, `password: 0xC3A4  "\303\244"`.
    static func parse(_ output: String) throws -> String {
        let prefix = "password: "
        guard let line = output.split(separator: "\n").first(where: { $0.hasPrefix(prefix) }) else {
            throw KeychainError.unreadable
        }
        let value = line.dropFirst(prefix.count)
        if value.hasPrefix("0x") {
            let digits = Array(value.dropFirst(2).prefix(while: \.isHexDigit))
            let bytes = stride(from: 0, to: digits.count - 1, by: 2).compactMap { UInt8(String(digits[$0...$0 + 1]), radix: 16) }
            guard let text = String(bytes: bytes, encoding: .utf8) else { throw KeychainError.unreadable }
            return text
        }
        guard value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") else { throw KeychainError.unreadable }
        return String(value.dropFirst().dropLast())
    }

    /// Liefert Exit-Code und stderr (dorthin schreibt `-g` das Passwort).
    private static func security(_ args: [String], input: String? = nil) throws -> (Int32, String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = args
        let stdin = Pipe(), stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = FileHandle.nullDevice
        process.standardError = stderr
        try process.run()
        if let input { try stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8)) }
        try stdin.fileHandleForWriting.close()
        let data = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

/// Password of the camera stream, separate from the MQTT password: a leaked MQTT password must not
/// open the camera. The app creates it; the service only reads it.
public enum StreamPassword {
    public static let account = "camera-stream"

    public static func read() throws -> String? { try MQTTPassword.read(account: account) }

    public static func save(_ password: String) throws { try MQTTPassword.save(password, account: account) }

    public static func delete() throws { try MQTTPassword.delete(account: account) }

    /// 24 characters from letters and digits without look-alikes (about 137 bits).
    public static func generate() -> String {
        let alphabet = Array("abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        // 256 is not a multiple of the alphabet's size; the tiny bias does not matter at this length.
        return String(bytes.map { alphabet[Int($0) % alphabet.count] })
    }
}
