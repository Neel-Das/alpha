import Foundation
import CoreLocation

/// Thin CoreLocation wrapper for a one-shot "where am I now" fix plus a
/// reverse-geocoded label. Everything degrades gracefully: if permission is
/// denied or unavailable (e.g. anything the free tier can't do), the async
/// calls just return nil and the caller falls back to a typed label — mirroring
/// how `HealthKitManager` no-ops rather than crashing.
@MainActor
final class LocationManager: NSObject, ObservableObject {
    private let manager = CLLocationManager()
    private var fixContinuation: CheckedContinuation<CLLocation?, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    /// Whether the user has outright denied/restricted location.
    var isDenied: Bool {
        let s = manager.authorizationStatus
        return s == .denied || s == .restricted
    }

    /// Request a single location fix, prompting for permission if needed.
    /// Returns nil if denied or no fix arrives.
    func currentLocation() async -> CLLocation? {
        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
            // Give the prompt a beat to resolve; requestLocation below will
            // still fire and either deliver or fail into the delegate.
        }
        if isDenied { return nil }

        return await withCheckedContinuation { continuation in
            fixContinuation = continuation
            manager.requestLocation()
        }
    }

    /// Reverse-geocode a coordinate into a short human label (place name or
    /// locality). Returns nil on failure.
    func label(for location: CLLocation) async -> String? {
        let geocoder = CLGeocoder()
        guard let placemark = try? await geocoder.reverseGeocodeLocation(location).first else {
            return nil
        }
        // Prefer a named POI, then a street, then the city.
        return placemark.name
            ?? placemark.thoroughfare
            ?? placemark.locality
            ?? placemark.administrativeArea
    }

    private func resume(with location: CLLocation?) {
        fixContinuation?.resume(returning: location)
        fixContinuation = nil
    }
}

extension LocationManager: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager,
                                     didUpdateLocations locations: [CLLocation]) {
        let fix = locations.last
        Task { @MainActor in self.resume(with: fix) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager,
                                     didFailWithError error: Error) {
        Task { @MainActor in self.resume(with: nil) }
    }
}
