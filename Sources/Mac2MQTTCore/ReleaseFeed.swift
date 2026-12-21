import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

extension ReleaseInfo {
    /// Ersatz, wenn GitHubs API das Limit von 60 Anfragen pro Stunde erreicht hat: der Atom-Feed
    /// `https://github.com/<repo>/releases.atom` kennt kein solches Limit. Er nennt keine Dateien und
    /// kein Pre-release-Kennzeichen; beides ergibt sich aus dem Tag (Dateinamen sind fest, ein
    /// Buchstabe in der Version heißt Vorabversion). Entwürfe stehen nicht im Feed.
    public static func newest(inAtomFeed data: Data, repo: String, for architecture: MacArchitecture,
                              includePrereleases: Bool) -> ReleaseInfo? {
        let parser = FeedParser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        guard xml.parse() else { return nil }
        return parser.entries
            .compactMap { entry -> (AppVersion, ReleaseInfo)? in
                guard let tag = entry.id.split(separator: "/").last.map(String.init),
                      let version = AppVersion(tag), includePrereleases || !version.isPrerelease,
                      let encoded = tag.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                      let zip = URL(string: "https://github.com/\(repo)/releases/download/\(encoded)/\(architecture.assetName)"),
                      let page = URL(string: "https://github.com/\(repo)/releases/tag/\(encoded)") else { return nil }
                return (version, ReleaseInfo(version: tag, zipURL: zip, pageURL: page, notes: markdown(fromHTML: entry.content)))
            }
            .max { $0.0 < $1.0 }?.1
    }

    /// Genug Markdown für ReleaseNotes.summary: Absätze, Listen, Fett.
    static func markdown(fromHTML html: String) -> String {
        var text = html
        for (pattern, replacement) in [(#"</?strong>"#, "**"), (#"<li>"#, "- "), (#"</li>|</p>|<br\s*/?>"#, "\n"), (#"<[^>]+>"#, "")] {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        for (entity, char) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: char)
        }
        return text
    }
}

private final class FeedParser: NSObject, XMLParserDelegate {
    struct Entry { var id = ""; var content = "" }
    var entries: [Entry] = []
    private var current: Entry?
    private var element = ""

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        element = name
        if name == "entry" { current = Entry() }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        switch element {
        case "id": current?.id += string
        case "content": current?.content += string
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "entry", let entry = current {
            entries.append(Entry(id: entry.id.trimmingCharacters(in: .whitespacesAndNewlines), content: entry.content))
            current = nil
        }
        element = ""
    }
}
