import Foundation

/// Why the Mac woke up, as IOPMrootDomain reports it ("Wake Reason", "Wake Type").
/// A magic packet or another device wakes the Mac only in the background (DarkWake): the display
/// stays off and macOS tells programs about the wake only once it is complete. The service then
/// connects anyway, so that Home Assistant can see the Mac and turn on its display.
/// Timed wakes for maintenance happen every few hours; they must not connect, or the Mac would
/// show up in Home Assistant each time. Neither may Wi-Fi wakes ("wifibt"): a MacBook gets them
/// for any network traffic, often several a minute, and Home Assistant would then take the Mac for
/// online. A magic packet over Wi-Fi is handled by the wake port instead (NetworkWake).
public enum WakeReason {
    private static let ignored = ["rtc", "maintenance", "sleepservice", "sleeptimer", "sleep timer", "wifibt", "wlan"]

    public static func cameFromOutside(reason: String?, type: String?) -> Bool {
        // Without a reason nothing woke the Mac: the type is then left over from the wake before.
        guard let reason, !reason.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        let text = [reason, type].compactMap { $0 }.joined(separator: " ").lowercased()
        return !ignored.contains { text.contains($0) }
    }
}
