import Foundation

/// Why the Mac woke up, as IOPMrootDomain reports it ("Wake Reason", "Wake Type").
/// A magic packet or another device wakes the Mac only in the background (DarkWake): the display
/// stays off and macOS tells programs about the wake only once it is complete. The service then
/// connects anyway, so that Home Assistant can see the Mac and turn on its display.
/// Timed wakes for maintenance happen every few hours; they must not connect, or the Mac would
/// show up in Home Assistant each time.
public enum WakeReason {
    private static let timed = ["rtc", "maintenance", "sleepservice", "sleeptimer", "sleep timer"]

    public static func cameFromOutside(reason: String?, type: String?) -> Bool {
        let text = [reason, type].compactMap { $0 }.joined(separator: " ").lowercased()
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        return !timed.contains { text.contains($0) }
    }
}
