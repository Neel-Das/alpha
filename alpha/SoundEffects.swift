import AVFoundation
import UserNotifications

/// Rest-timer completion chime. Delivered as a **local notification** scheduled
/// for the moment rest ends, so it fires even when the phone is locked and the
/// app is backgrounded (a foreground timer can't — iOS suspends the app).
///
/// Headphone gating happens when rest *starts*: a notification is scheduled
/// only if headphones/AirPods are connected right then. (The route can't be
/// re-checked at fire time, since the OS delivers it while the app is asleep.)
enum SoundEffects {
    private static let restDoneID = "rest-timer-done"

    /// True when the active audio route is worn (wired headphones, AirPods, or
    /// another Bluetooth audio device) rather than the built-in/external speaker.
    static var isHeadphonesConnected: Bool {
        let headphonePorts: Set<AVAudioSession.Port> = [
            .headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP
        ]
        return AVAudioSession.sharedInstance().currentRoute.outputs
            .contains { headphonePorts.contains($0.portType) }
    }

    /// Ask once for permission to post the rest-done alert. Call at launch.
    static func requestAuthorization() async {
        _ = try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound])
    }

    /// Schedule the chime for `fireDate`. No-op (and clears any prior schedule)
    /// unless headphones are connected right now.
    static func scheduleRestDone(at fireDate: Date) {
        cancelRestDone()
        guard isHeadphonesConnected else { return }
        let interval = fireDate.timeIntervalSinceNow
        guard interval > 0 else { return }

        let content = UNMutableNotificationContent()
        content.title = "Rest complete"
        content.body = "Back to it."
        content.sound = customSound ?? .default
        content.interruptionLevel = .timeSensitive // pierce silent/Focus

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(identifier: restDoneID, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }

    /// Cancel a pending rest-done alert (rest skipped, workout ended, etc.).
    static func cancelRestDone() {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [restDoneID])
    }

    /// A bundled custom recording named `RestComplete`, if present. Notification
    /// sounds must be uncompressed (caf/wav/aiff) and ≤30s — not mp3/m4a.
    private static var customSound: UNNotificationSound? {
        for ext in ["caf", "wav", "aiff"] {
            if Bundle.main.url(forResource: "RestComplete", withExtension: ext) != nil {
                return UNNotificationSound(named: UNNotificationSoundName("RestComplete.\(ext)"))
            }
        }
        return nil
    }
}

/// Lets the rest-done alert play its sound even when the app is in the
/// foreground (otherwise iOS suppresses foreground notifications).
final class RestNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = RestNotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.sound, .banner]
    }
}
