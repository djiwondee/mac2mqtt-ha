import Foundation
import Testing

/// Wo Menschen den Namen lesen, steht der ausgeschriebene Name, nicht der Dateiname „Mac2MQTT-HA“.
@Suite struct LocalizationTests {
    private func strings(_ language: String) throws -> [String: String] {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../../Localization/\(language).lproj/Localizable.strings").standardized
        let data = try Data(contentsOf: file)
        return try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
    }

    @Test func updateMessagesUseTheReadableName() throws {
        let german = try strings("de")
        for key in ["Mac2MQTT for Home Assistant %@ is up to date.",
                    "Mac2MQTT for Home Assistant %@ is available",
                    "Mac2MQTT for Home Assistant %@ is available. Click to see what is new."] {
            let value = try #require(german[key], "missing German text for \(key)")
            #expect(value.hasPrefix("Mac2MQTT für Home Assistant %@"))
        }
    }

    @Test func noGermanTextUsesTheShortName() throws {
        for (key, value) in try strings("de") {
            #expect(!key.contains("Mac2MQTT-HA") && !value.contains("Mac2MQTT-HA"), "\(key)")
        }
    }

    // MARK: Every text of the app has a German translation

    /// Texts that stay as they are: technical values, names of languages, entries for the log.
    private static let notTranslated: Set = ["Mac", "Accept", "Notice", "Warning", "English", "Deutsch", "Failed to run %: %", "launchctl submit: %"]

    /// %@, %lld and %1$@ all become %, as interpolations do.
    private func normalized(_ key: String) -> String {
        key.replacingOccurrences(of: #"%(?:\d+\$)?(?:@|l*[du])"#, with: "%", options: .regularExpression)
    }

    /// The string literals of a line of Swift with everything interpolated replaced by %. Comments are left out.
    private func literals(in line: Substring) -> [String] {
        var found: [String] = [], rest = line[...]
        func literal() -> String {
            var text = ""
            while let next = rest.popFirst(), next != "\"" {
                guard next == "\\", let escaped = rest.popFirst() else { text.append(next); continue }
                guard escaped == "(" else { text.append(escaped == "n" ? "\n" : escaped); continue }
                var depth = 1
                while depth > 0, let inner = rest.popFirst() {
                    if inner == "\"" { found.append(literal()) } else if inner == "(" { depth += 1 } else if inner == ")" { depth -= 1 }
                }
                text += "%"
            }
            return text
        }
        while let next = rest.popFirst() {
            if next == "/", rest.first == "/" { break }
            if next == "\"" { found.append(literal()) }
        }
        return found
    }

    /// All literals of the app and the keychain errors, and whether each has to be translated.
    private func textsInTheCode() throws -> [(text: String, place: String, needed: Bool)] {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Sources").standardized
        var result: [(text: String, place: String, needed: Bool)] = []
        for folder in ["Mac2MQTTControl", "Mac2MQTTKeychain"] {
            for file in try FileManager.default.contentsOfDirectory(at: sources.appending(path: folder), includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
                var multiline = false
                for (number, line) in try String(contentsOf: file, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                    if line.contains("\"\"\"") { multiline.toggle(); continue }   // scripts and the LaunchAgent
                    if multiline || line.contains("AppLog.write(") || line.contains("fatalError(") { continue }
                    for text in literals(in: line) where !text.isEmpty {
                        let looksLikeText = text.range(of: #"\p{L}{2,} \p{L}{2,}|^\p{Lu}\p{Ll}{2,}$"#, options: .regularExpression) != nil
                        result.append((text, "\(file.lastPathComponent):\(number + 1)", looksLikeText || line.contains("String(localized: \"\(text.prefix { $0 != "%" })")))
                    }
                }
            }
        }
        return result
    }

    @Test func everyTextIsTranslated() throws {
        let german = Set(try strings("de").keys.map(normalized)), code = try textsInTheCode()
        #expect(code.count > 200)
        let missing = code.filter { $0.needed && !Self.notTranslated.contains($0.text) && !german.contains($0.text) }
        #expect(missing.map { "\($0.place): \($0.text)" } == [])
    }

    @Test func noTranslationIsLeftOver() throws {
        let code = Set(try textsInTheCode().map(\.text))
        for key in try strings("de").keys { #expect(code.contains(normalized(key)), "\"\(key)\" is not used any more") }
    }

    @Test func placeholdersMatch() throws {
        func kinds(_ text: String) -> [String] {
            text.matches(of: /%(?:\d+\$)?(@|l*[du])/).map { String($0.output.1) }.sorted()
        }
        for (key, value) in try strings("de") { #expect(kinds(key) == kinds(value) && !value.isEmpty, "\(key)") }
    }
}
