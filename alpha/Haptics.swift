import UIKit

/// Central haptic feedback for a premium, tactile feel. Generators are
/// pre-created and reused; `prepare()` is called opportunistically to keep
/// the Taptic Engine warm so taps fire with minimal latency.
enum Haptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let selection = UISelectionFeedbackGenerator()
    private static let notification = UINotificationFeedbackGenerator()

    /// Light tap — value nudges on rulers/steppers, minor state changes.
    static func tick() { light.impactOccurred() }

    /// Crisp tap — discrete picks: segment toggles, tab/pill selection,
    /// choosing an item from a list.
    static func select() { selection.selectionChanged() }

    /// Firmer tap — a set checked off, a rest timer started, a sheet action.
    static func impact() { medium.impactOccurred() }

    /// Sharp snap — the muscle diagram settling onto a face, a picker locking.
    static func snap() { rigid.impactOccurred() }

    /// Gentle bump — opening a picker/sheet, entering an editable field.
    static func open() { soft.impactOccurred() }

    /// Success — workout finished, measurement saved, routine created.
    static func success() { notification.notificationOccurred(.success) }

    /// Warning — a destructive confirmation (discard/delete) is offered.
    static func warning() { notification.notificationOccurred(.warning) }

    /// A personal record was hit — the strongest, most rewarding pattern:
    /// a firm impact immediately followed by a success ring.
    static func personalRecord() {
        rigid.impactOccurred(intensity: 1.0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            notification.notificationOccurred(.success)
        }
    }

    /// Keep the engine warm ahead of an imminent interaction.
    static func prepare() {
        light.prepare()
        medium.prepare()
        rigid.prepare()
        selection.prepare()
    }
}
