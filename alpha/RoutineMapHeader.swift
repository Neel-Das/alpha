import SwiftUI
import MapKit

/// A glanceable map card showing where a routine/session's gym is, styled to
/// match the app: rounded map with a pin, and the label underneath. When there
/// are no coordinates (a label-only gym), it shows a compact placeholder chip
/// instead of a map. Decorative and non-interactive — it's data you glance at,
/// so per the animation/craft guidance it doesn't scroll or zoom.
struct RoutineMapHeader: View {
    let label: String?
    let coordinate: CLLocationCoordinate2D?

    private var region: MKCoordinateRegion? {
        coordinate.map {
            MKCoordinateRegion(center: $0,
                               span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008))
        }
    }

    var body: some View {
        if let coordinate, let region {
            VStack(alignment: .leading, spacing: 0) {
                Map(initialPosition: .region(region), interactionModes: []) {
                    Marker(label ?? "Gym", coordinate: coordinate)
                        .tint(Theme.accent)
                }
                .frame(height: 150)
                .allowsHitTesting(false)
                .overlay(alignment: .bottomLeading) {
                    // Subtle gradient so the label below reads over the map edge.
                    LinearGradient(colors: [.clear, .black.opacity(0.35)],
                                   startPoint: .center, endPoint: .bottom)
                        .allowsHitTesting(false)
                }
                locationRow
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.panel)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
        } else if let label, !label.isEmpty {
            // Label-only gym: no pin to show.
            locationRow
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16))
        }
        // No location at all → render nothing.
    }

    private var locationRow: some View {
        HStack(spacing: 8) {
            Image(systemName: coordinate == nil ? "mappin.slash" : "mappin.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(coordinate == nil ? Theme.dim : Theme.accent)
            Text(label ?? "No gym set")
                .mono(13, .semibold)
                .foregroundStyle(Theme.text)
                .lineLimit(1)
        }
    }
}
