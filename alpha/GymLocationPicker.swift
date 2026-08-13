import SwiftUI
import SwiftData
import CoreLocation

/// Sheet for choosing which gym a routine belongs to: pick an existing gym,
/// clear it, or add a new one — either from the current GPS location
/// (reverse-geocoded to a label) or as a label only. New gyms are reusable
/// across routines.
struct GymLocationPicker: View {
    var current: GymLocation?
    var onSelect: (GymLocation?) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \GymLocation.order) private var gyms: [GymLocation]
    @StateObject private var locator = LocationManager()

    @State private var newLabel = ""
    @State private var pendingCoord: CLLocationCoordinate2D?
    @State private var locating = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    selectRow(label: "No gym", systemImage: "mappin.slash",
                              selected: current == nil) { choose(nil) }
                    ForEach(gyms) { gym in
                        selectRow(label: gym.label,
                                  systemImage: gym.coordinate == nil ? "mappin" : "mappin.circle.fill",
                                  selected: gym.persistentModelID == current?.persistentModelID) {
                            choose(gym)
                        }
                        .swipeActions {
                            Button(role: .destructive) { context.delete(gym) } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    Text("GYM")
                }

                Section {
                    TextField("New gym name", text: $newLabel)
                        .mono(14)
                    Button {
                        Task { await useCurrentLocation() }
                    } label: {
                        HStack(spacing: 8) {
                            if locating {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "location.fill")
                            }
                            Text(pendingCoord == nil ? "Use current location" : "Location captured ✓")
                                .foregroundStyle(pendingCoord == nil ? Theme.accent : Theme.progress)
                        }
                        .mono(13, .semibold)
                    }
                    .disabled(locating)
                    if locator.isDenied {
                        Text("Location access is off — you can still add a name-only gym.")
                            .mono(11)
                            .foregroundStyle(Theme.dim)
                    }
                    Button {
                        addGym()
                    } label: {
                        Text("Add gym").mono(14, .semibold).foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(canAdd ? Theme.blue : Theme.panel2, in: Capsule())
                    }
                    .disabled(!canAdd)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                } header: {
                    Text("ADD A GYM")
                }
            }
            .terminalList()
            .navigationTitle("Location")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var canAdd: Bool {
        !newLabel.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func selectRow(label: String, systemImage: String, selected: Bool,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .foregroundStyle(selected ? Theme.accent : Theme.dim)
                    .frame(width: 20)
                Text(label).mono(14).foregroundStyle(Theme.text)
                Spacer()
                if selected {
                    Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private func choose(_ gym: GymLocation?) {
        Haptics.select()
        onSelect(gym)
        dismiss()
    }

    private func useCurrentLocation() async {
        locating = true
        defer { locating = false }
        guard let fix = await locator.currentLocation() else { return }
        pendingCoord = fix.coordinate
        if newLabel.trimmingCharacters(in: .whitespaces).isEmpty,
           let label = await locator.label(for: fix) {
            newLabel = label
        }
        Haptics.tick()
    }

    private func addGym() {
        let trimmed = newLabel.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let gym = GymLocation(label: trimmed,
                              latitude: pendingCoord?.latitude,
                              longitude: pendingCoord?.longitude,
                              order: gyms.count)
        context.insert(gym)
        choose(gym)
    }
}
