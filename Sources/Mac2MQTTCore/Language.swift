import Foundation

/// Sprache der Namen in Home Assistant. MQTT-Discovery kennt keine Übersetzungen, der Dienst
/// schickt die Namen deshalb fertig übersetzt mit.
public enum Language: String, CaseIterable, Sendable {
    case english = "en"
    case german = "de"

    /// Nimmt auch Angaben wie „de-DE“; nil bei nicht unterstützten Sprachen.
    public init?(identifier: String) {
        self.init(rawValue: String(identifier.lowercased().prefix { $0.isLetter }))
    }

    /// Erste Sprache des Macs, sonst Englisch.
    public static func preferred(from identifiers: [String] = Locale.preferredLanguages) -> Language {
        identifiers.first.flatMap(Language.init(identifier:)) ?? .english
    }
}

extension Language {
    /// Shown on the Mac when somebody presses Install in Home Assistant.
    public var updateNotification: (title: String, message: String) {
        self == .german
            ? ("macOS-Update", "Home Assistant bittet um die Installation eines Updates. Bitte in „Softwareupdate“ bestätigen.")
            : ("macOS update", "Home Assistant asks for an update to be installed. Please confirm it in Software Update.")
    }

    /// Deutsche Namen der Entitäten; die englischen stehen in `Discovery`.
    static let germanNames = [
        "alive": "Erreichbar",
        "display": "Display",
        "locked": "Gesperrt",
        "media_playing": "Medien spielen",
        "media_title": "Medientitel",
        "media_artist": "Interpret",
        "media_app": "Medien-App",
        "display_changed_at": "Letzte Display-Änderung",
        "mac_address": "MAC-Adresse",
        "ip_address": "IP-Adresse",
        "wake_port": "Weck-Port",
        "battery": "Batterie",
        "plugged_in": "Netzteil",
        "charging": "Laden",
        "volume": "Lautstärke",
        "mute": "Stumm",
        "brightness": "Display-Helligkeit",
        "display_power": "Display-Schalter",
        "media_playback": "Medienwiedergabe",
        "play_pause": "Wiedergabe/Pause",
        "sleep": "Ruhezustand",
        "display_sleep": "Display ausschalten",
        "display_wake": "Display einschalten",
        "start_screensaver": "Bildschirmschoner starten",
        "lock_screen": "Bildschirm sperren",
        "shutdown": "Herunterfahren",
        "app": "App",
        "active_app": "Aktive App",
        "last_screenshot": "Letzter Screenshot",
        "last_shortcut": "Letzter Kurzbefehl",
        "screensaver": "Bildschirmschoner",
        "macos_update": "macOS-Update",
        "pending_updates": "Ausstehende Updates",
        "check_updates": "Nach Updates suchen",
        "backup_running": "Backup läuft",
        "backup_phase": "Backup-Phase",
        "backup_progress": "Backup-Fortschritt",
        "backup_remaining": "Backup-Restzeit",
        "backup_finished_at": "Letzter Backup-Lauf beendet",
        "screenshot": "Screenshot",
        "snapshot": "Kamerabild",
        "take_screenshot": "Screenshot aufnehmen",
        "take_snapshot": "Schnappschuss aufnehmen",
        "camera_stream": "Kamerastream",
        "camera_stream_clients": "Kamerastream-Zuschauer",
        "camera_stream_url": "Kamerastream-URL",
        "notification_text": "Mitteilung eingeben",
        "say_text": "Sprachtext eingeben",
        "notification": "Mitteilung",
        "say": "Sprachausgabe"
    ]
}
