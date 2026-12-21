import Foundation

/// Versionsnummer wie „1.0“, „v0.13.1“ oder „1.0-beta.2“. Eine Vorabversion ist älter als die fertige.
public struct AppVersion: Comparable, Sendable {
    let numbers: [Int]
    let prerelease: [String]

    public var isPrerelease: Bool { !prerelease.isEmpty }

    /// Whether update checks offer betas: the user's choice if made, otherwise only while a beta runs.
    public static func offersBetas(choice: Bool?, current: String) -> Bool {
        choice ?? AppVersion(current)?.isPrerelease ?? false
    }

    /// nil, wenn der Text nicht mit einer Zahl beginnt.
    public init?(_ text: String) {
        var text = Substring(text.trimmingCharacters(in: .whitespaces))
        if let first = text.first, "vV".contains(first) { text = text.dropFirst() }
        let main = text.prefix { $0.isASCII && ($0.isNumber || $0 == ".") }
        var numbers = main.split(separator: ".").compactMap { Int($0) }
        guard !numbers.isEmpty else { return nil }
        while numbers.count > 1, numbers.last == 0 { numbers.removeLast() }   // 1.0 == 1
        self.numbers = numbers
        prerelease = text.dropFirst(main.count).lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        if a.numbers != b.numbers { return a.numbers.lexicographicallyPrecedes(b.numbers) }
        guard a.isPrerelease, b.isPrerelease else { return a.isPrerelease && !b.isPrerelease }
        for (x, y) in zip(a.prerelease, b.prerelease) where x != y {
            switch (Int(x), Int(y)) {
            case let (x?, y?): return x < y
            case (nil, nil): return x < y
            case let (x, _): return x != nil   // Zahlen stehen vor Text
            }
        }
        return a.prerelease.count < b.prerelease.count
    }
}

/// Prozessor eines Macs. Zu jedem gehört im GitHub-Release eine eigene Datei.
public enum MacArchitecture: String, CaseIterable, Sendable {
    case arm = "arm64"
    case intel = "x86_64"

    /// So heißen die Dateien, die build-app.sh für ein Release erzeugt.
    public var assetName: String {
        switch self {
        case .arm: return "Mac2MQTT-HA-ARM.zip"
        case .intel: return "Mac2MQTT-HA-Intel_x64.zip"
        }
    }

    /// Eine Datei für beide Prozessoren, falls ein Release die getrennten nicht hat.
    public static let universalAssetName = "Mac2MQTT-HA.zip"

    /// Der Prozessor dieses Macs, auch wenn die App unter Rosetta läuft.
    public static var current: MacArchitecture {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 && value == 1 ? .arm : .intel
    }
}

/// Ein GitHub-Release mit der Datei, die zum Prozessor passt.
public struct ReleaseInfo: Equatable, Sendable {
    public let version: String
    public let zipURL: URL
    public let pageURL: URL
    public let notes: String

    /// Das neueste Release mit einer passenden Datei, aus der Antwort von `/repos/…/releases`.
    /// Fehlt in einem Release die Datei für diesen Prozessor, zählt für ihn das vorige.
    public static func newest(inReleases data: Data, for architecture: MacArchitecture,
                              includePrereleases: Bool) throws -> ReleaseInfo? {
        struct Release: Decodable {
            struct Asset: Decodable {
                let name: String
                let browser_download_url: URL
            }
            let tag_name: String
            let html_url: URL
            let body: String?
            let draft: Bool
            let prerelease: Bool
            let assets: [Asset]
        }
        return try JSONDecoder().decode([Release].self, from: data)
            .compactMap { release -> (AppVersion, ReleaseInfo)? in
                guard !release.draft, let version = AppVersion(release.tag_name),
                      includePrereleases || !(release.prerelease || version.isPrerelease) else { return nil }
                let asset = [architecture.assetName, MacArchitecture.universalAssetName].lazy
                    .compactMap { name in release.assets.first { $0.name == name } }.first
                guard let asset else { return nil }
                return (version, ReleaseInfo(version: release.tag_name, zipURL: asset.browser_download_url,
                                             pageURL: release.html_url, notes: release.body ?? ""))
            }
            .max { $0.0 < $1.0 }?.1
    }
}
