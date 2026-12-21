import AppKit
import Mac2MQTTCore

/// The release notes as formatted text for the update dialog. Foundation parses the inline Markdown
/// (bold, italic, code, links); headings and list items come from ReleaseNotes.blocks.
enum ReleaseNotesView {
    @MainActor static func make(_ markdown: String, width: CGFloat = 420, maxHeight: CGFloat = 260) -> NSView? {
        let blocks = ReleaseNotes.blocks(markdown)
        guard !blocks.isEmpty else { return nil }
        let size = NSFont.smallSystemFontSize
        let text = NSMutableAttributedString()
        for (index, block) in blocks.enumerated() {
            let style = NSMutableParagraphStyle()
            let line: NSMutableAttributedString
            switch block {
            case .heading(let markdown):
                line = inline(markdown, size: size, bold: true)
                style.paragraphSpacingBefore = index == 0 ? 0 : 6
                style.paragraphSpacing = 2
            case .bullet(let markdown):
                line = inline(markdown, size: size, bold: false)
                line.insert(NSAttributedString(string: "•\t", attributes: [.font: NSFont.systemFont(ofSize: size)]), at: 0)
                style.tabStops = [NSTextTab(textAlignment: .left, location: 12)]
                style.defaultTabInterval = 12
                style.headIndent = 12
                style.paragraphSpacing = 2
            case .paragraph(let markdown):
                line = inline(markdown, size: size, bold: false)
                style.paragraphSpacing = 4
            }
            if index < blocks.count - 1 { line.append(NSAttributedString(string: "\n")) }
            line.addAttributes([.paragraphStyle: style, .foregroundColor: NSColor.labelColor],
                               range: NSRange(location: 0, length: line.length))
            text.append(line)
        }

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 0))
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.textStorage?.setAttributedString(text)
        textView.layoutManager?.ensureLayout(for: textView.textContainer!)
        let height = textView.layoutManager?.usedRect(for: textView.textContainer!).height ?? 0
        textView.frame.size.height = height

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: min(height, maxHeight)))
        scroll.documentView = textView
        scroll.hasVerticalScroller = height > maxHeight
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        return scroll
    }

    /// Bold, italic, code and links from Foundation's Markdown parser, turned into AppKit fonts.
    private static func inline(_ markdown: String, size: CGFloat, bold: Bool) -> NSMutableAttributedString {
        let parsed = (try? AttributedString(markdown: markdown,
                                            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(markdown)
        let result = NSMutableAttributedString()
        for run in parsed.runs {
            let intent = run.inlinePresentationIntent ?? []
            var font = intent.contains(.code)
                ? NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
                : NSFont.systemFont(ofSize: size, weight: bold || intent.contains(.stronglyEmphasized) ? .semibold : .regular)
            if intent.contains(.emphasized) {
                font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
            }
            var attributes: [NSAttributedString.Key: Any] = [.font: font]
            if let link = run.link { attributes[.link] = link }
            result.append(NSAttributedString(string: String(parsed[run.range].characters), attributes: attributes))
        }
        return result
    }
}
