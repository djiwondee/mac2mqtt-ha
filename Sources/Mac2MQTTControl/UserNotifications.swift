import Foundation
import Mac2MQTTCore
import UserNotifications

/// macOS zeigt Mitteilungen nur für Apps mit Bundle an. Der Dienst hat keines und startet deshalb
/// die App kurz mit „--notify“; sie gibt die Mitteilung weiter und beendet sich wieder.
enum UserNotifications {
    /// Fragt beim ersten Start der App um Erlaubnis; danach antwortet macOS ohne Rückfrage.
    static func requestPermission() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        Task.detached { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    /// Liest die Mitteilung von stdin und antwortet auf stdout.
    static func postFromStandardInput() -> Never {
        @Sendable func finish(_ result: NotificationResult) -> Never {
            print(result.rawValue)
            exit(0)
        }
        guard Bundle.main.bundleIdentifier != nil,
              let input = try? FileHandle.standardInput.readToEnd(),
              let request = try? JSONDecoder().decode(NotificationRequest.self, from: input) else { finish(.unavailable) }

        // Der Dienst wartet auf die Antwort und darf nicht hängen bleiben.
        DispatchQueue.global().asyncAfter(deadline: .now() + 10) { finish(.unavailable) }
        Task.detached {
            let center = UNUserNotificationCenter.current()
            switch await center.notificationSettings().authorizationStatus {
            case .denied: finish(.denied)
            case .notDetermined: finish(.unavailable)
            default: break
            }
            let content = UNMutableNotificationContent()
            content.title = request.title
            content.body = request.message
            content.sound = .default
            do {
                try await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
                finish(.posted)
            } catch {
                finish(.unavailable)
            }
        }
        dispatchMain()
    }
}
