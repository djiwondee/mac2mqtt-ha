import Foundation
import PackagePlugin

/// Macht aus der Datei VERSION beim Bauen die Swift-Konstante `appVersion`.
/// Ändert sich VERSION, erzeugt SwiftPM die Konstante beim nächsten Build neu.
@main
struct VersionPlugin: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        let input = context.package.directoryURL.appending(path: "VERSION")
        let output = context.pluginWorkDirectoryURL.appending(path: "Version.swift")
        let script = """
        version="$(tr -d '[:space:]' < "$1")"
        case "$version" in
          v[0-9]*|[0-9]*) ;;
          *) echo "error: VERSION must look like v2.2.0 or v2.2.0-beta.1" >&2; exit 1 ;;
        esac
        case "$version" in
          *[!0-9A-Za-z.-]*) echo "error: VERSION may only contain letters, digits, dots and hyphens" >&2; exit 1 ;;
        esac
        printf '/// Generated from the VERSION file.\\npublic let appVersion = "%s"\\n' "$version" > "$2"
        """
        return [.buildCommand(
            displayName: "Read VERSION",
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", script, "version", input.path(percentEncoded: false), output.path(percentEncoded: false)],
            inputFiles: [input],
            outputFiles: [output]
        )]
    }
}
