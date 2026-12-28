import Foundation

/// Name of an app in the language of the entity names. `FileManager.displayName` depends on the
/// languages of the program that asks: the service has none and would always get the English name.
public enum AppName {
    public static func localized(app: URL, language: Language) -> String {
        let fileName = app.deletingPathExtension().lastPathComponent
        let contents = app.appending(path: "Contents")
        // Like the Finder: only apps that ask for it get a translated name.
        guard plist(contents.appending(path: "Info.plist"))?["LSHasLocalizedDisplayName"].map(isTrue) == true else { return fileName }
        let resources = contents.appending(path: "Resources")
        let texts = plist(resources.appending(path: "InfoPlist.loctable"))?[language.rawValue] as? [String: Any]
            ?? plist(resources.appending(path: "\(language.rawValue).lproj/InfoPlist.strings"))
        let name = (texts?["CFBundleDisplayName"] ?? texts?["CFBundleName"]) as? String
        return name.flatMap { $0.isEmpty ? nil : $0 } ?? fileName
    }

    private static func plist(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    /// The key is a boolean in most apps and a string or a number in some.
    private static func isTrue(_ value: Any) -> Bool {
        (value as? Bool) ?? ["1", "true", "yes"].contains((value as? String)?.lowercased() ?? "")
    }
}
