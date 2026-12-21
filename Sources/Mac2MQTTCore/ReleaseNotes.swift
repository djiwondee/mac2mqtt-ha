import Foundation

/// Release Notes für das Update-Fenster: nur der Teil aus CHANGELOG.md, ohne Markdown-Zeichen,
/// die ein NSAlert als Text zeigen würde.
public enum ReleaseNotes {
    public static func summary(_ markdown: String, limit: Int = 700) -> String {
        // Ab hier folgt der feste Teil des Workflows (Downloads, Hinweise, Lizenz).
        let ownPart = markdown.components(separatedBy: "\n**Download**").first ?? markdown
        var lines: [String] = []
        for raw in ownPart.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            line = line.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
            line = line.replacingOccurrences(of: #"^#+\s*"#, with: "", options: .regularExpression)
            line = line.replacingOccurrences(of: #"^[-*]\s+"#, with: "• ", options: .regularExpression)
            for mark in ["**", "`", "*"] { line = line.replacingOccurrences(of: mark, with: "") }
            if line.isEmpty, lines.last?.isEmpty ?? true { continue }
            lines.append(line)
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        var result = ""
        for line in lines {
            if result.count + line.count + 1 > limit { return result + "\n…" }
            result += (result.isEmpty ? "" : "\n") + line
        }
        return result
    }
}
