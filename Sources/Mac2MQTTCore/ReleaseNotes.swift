import Foundation

/// Release notes for the update dialog: only the part from CHANGELOG.md, split into the few kinds of
/// lines it uses. Inline Markdown (bold, italic, code, links) stays in the text; the app formats it
/// with Foundation's own Markdown parser.
public enum ReleaseNotes {
    public enum Block: Equatable, Sendable {
        case heading(String)
        case bullet(String)
        case paragraph(String)
    }

    public static func blocks(_ markdown: String) -> [Block] {
        // From here on follows the workflow's fixed part (downloads, notes, license).
        let ownPart = markdown.components(separatedBy: "\n**Download**").first ?? markdown
        var blocks: [Block] = []
        var lastWasEmpty = true
        for raw in ownPart.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { lastWasEmpty = true; continue }
            defer { lastWasEmpty = false }
            if let heading = line.firstMatch(of: /^#+\s*(.+)$/) {
                blocks.append(.heading(String(heading.1)))
            } else if let heading = line.wholeMatch(of: /\*\*([^*]+)\*\*/) {
                blocks.append(.heading(String(heading.1)))
            } else if let item = line.firstMatch(of: /^[-*]\s+(.+)$/) {
                blocks.append(.bullet(String(item.1)))
            } else if !lastWasEmpty, let last = blocks.last {
                // A wrapped line continues the item or paragraph before it.
                switch last {
                case .bullet(let text): blocks[blocks.count - 1] = .bullet(text + " " + line)
                case .paragraph(let text): blocks[blocks.count - 1] = .paragraph(text + " " + line)
                case .heading: blocks.append(.paragraph(line))
                }
            } else {
                blocks.append(.paragraph(line))
            }
        }
        return blocks
    }
}
