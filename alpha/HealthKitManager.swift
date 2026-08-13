import Foundation
import HealthKit
import SwiftData

/// Apple Health integration: requests broad read/write access on first
/// launch, imports weigh-in history from Health, and writes workouts and
/// body measurements back. All calls no-op gracefully if the user denies
/// access or Health is unavailable.
final class HealthKitManager {
    static let shared = HealthKitManager()
    private let store = HKHealthStore()

    private var available: Bool {
        HKHealthStore.isHealthDataAvailable() && !CommandLine.arguments.contains("--skip-health")
    }

    private var bodyMassType: HKQuantityType { HKQuantityType(.bodyMass) }
    private var bodyFatType: HKQuantityType { HKQuantityType(.bodyFatPercentage) }
    private var waistType: HKQuantityType { HKQuantityType(.waistCircumference) }

    private var readTypes: Set<HKObjectType> {
        [bodyMassType, bodyFatType, waistType,
         HKQuantityType(.stepCount), HKQuantityType(.activeEnergyBurned),
         HKQuantityType(.heartRate), HKObjectType.workoutType()]
    }

    private var shareTypes: Set<HKSampleType> {
        [bodyMassType, bodyFatType, waistType, HKObjectType.workoutType()]
    }

    /// Shows the Health permission sheet once; later launches skip it.
    func requestAuthorizationIfNeeded() async {
        guard available else { return }
        guard !UserDefaults.standard.bool(forKey: "healthAuthRequested") else { return }
        UserDefaults.standard.set(true, forKey: "healthAuthRequested")
        try? await store.requestAuthorization(toShare: shareTypes, read: readTypes)
    }

    // MARK: - Writes

    func saveMeasurement(kind: MeasureKind, value: Double, date: Date) {
        guard available else { return }
        let sample: HKQuantitySample
        switch kind {
        case .weight:
            sample = HKQuantitySample(type: bodyMassType,
                                      quantity: HKQuantity(unit: .pound(), doubleValue: value),
                                      start: date, end: date)
        case .bodyFat:
            sample = HKQuantitySample(type: bodyFatType,
                                      quantity: HKQuantity(unit: .percent(), doubleValue: value / 100),
                                      start: date, end: date)
        case .waist:
            sample = HKQuantitySample(type: waistType,
                                      quantity: HKQuantity(unit: .inch(), doubleValue: value),
                                      start: date, end: date)
        }
        store.save(sample) { _, _ in }
    }

    func saveWorkout(start: Date, end: Date) {
        guard available, end > start else { return }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: nil)
        builder.beginCollection(withStart: start) { [weak builder] success, _ in
            guard success, let builder else { return }
            builder.endCollection(withEnd: end) { success, _ in
                guard success else { return }
                builder.finishWorkout { _, _ in }
            }
        }
    }

    // MARK: - Import weigh-ins from Health

    /// Pulls all bodyMass samples from Health and inserts any weigh-ins the
    /// app doesn't already have (matched to the minute).
    @MainActor
    func importBodyMass(context: ModelContext) async {
        guard available else { return }
        let samples: [HKQuantitySample] = await withCheckedContinuation { continuation in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
            let query = HKSampleQuery(sampleType: bodyMassType, predicate: nil,
                                      limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, results, _ in
                continuation.resume(returning: (results as? [HKQuantitySample]) ?? [])
            }
            store.execute(query)
        }
        guard !samples.isEmpty else { return }
        let existing = (try? context.fetch(FetchDescriptor<BodyWeightEntry>())) ?? []
        let existingMinutes = Set(existing.map { Int($0.date.timeIntervalSince1970 / 60) })
        for sample in samples {
            let minute = Int(sample.startDate.timeIntervalSince1970 / 60)
            guard !existingMinutes.contains(minute) else { continue }
            let pounds = sample.quantity.doubleValue(for: .pound())
            guard pounds > 0 else { continue }
            context.insert(BodyWeightEntry(date: sample.startDate, weight: pounds))
        }
    }
}
