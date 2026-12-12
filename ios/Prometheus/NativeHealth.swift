import SwiftUI
import HealthKit

// Apple Health, opt-in from Hero › Settings. Reads sleep, steps, weight and workouts to prefill
// the Body tiles (never overwriting what you typed), and writes weigh-ins and finished workouts.

enum Health {
    static let store = HKHealthStore()
    static var available: Bool { HKHealthStore.isHealthDataAvailable() }

    private static let steps = HKQuantityType(.stepCount)
    private static let mass = HKQuantityType(.bodyMass)
    private static let sleep = HKCategoryType(.sleepAnalysis)
    private static let workout = HKObjectType.workoutType()

    static func enabled(_ log: NativeLog) -> Bool { (log.root["health"] as? [String: Any])?["on"] as? Bool ?? false }

    static func setEnabled(_ on: Bool, log: NativeLog) {
        log.update { root in
            var value = root["health"] as? [String: Any] ?? [:]
            value["on"] = on
            root["health"] = value
        }
    }

    static func requestAccess() async -> Bool {
        guard available else { return false }
        do {
            try await store.requestAuthorization(toShare: [mass, workout], read: [steps, mass, sleep, workout])
            return true
        } catch { return false }
    }

    // MARK: Read

    /// Prefills today and yesterday. Values you entered yourself are kept.
    @MainActor
    static func sync(_ log: NativeLog) async {
        guard available, enabled(log) else { return }
        let today = BodyDate.today
        for key in [BodyDate.add(today, days: -1), today] {
            guard let range = dayRange(key) else { continue }
            if (log.root["steps"] as? [String: Double])?[key] == nil, let count = await stepCount(range), count > 0 {
                _ = log.setNumber(count.rounded(), field: "steps", on: key)
            }
            if (log.root["weights"] as? [String: Double])?[key] == nil, let pounds = await latestWeight(range) {
                _ = log.setNumber((pounds * 10).rounded() / 10, field: "weights", on: key)
            }
            if log.dayMap[key]?["sleep"] == nil, let night = await sleepWindow(endingOn: key) {
                _ = log.updateDay(key) { $0["sleep"] = ["bed": BodyDate.minutes(night.start), "wake": BodyDate.minutes(night.end),
                                                         "quality": 3, "source": "health"] }
            }
            for item in await workouts(range) { addOutsideWorkout(item, day: key, log: log) }
        }
    }

    /// The app day runs 4 AM to 4 AM.
    private static func dayRange(_ key: String) -> (Date, Date)? {
        guard let day = BodyDate.date(key) else { return nil }
        let start = Calendar.current.startOfDay(for: day).addingTimeInterval(4 * 3600)
        return (start, start.addingTimeInterval(24 * 3600))
    }

    private static func stepCount(_ range: (Date, Date)) async -> Double? {
        await withCheckedContinuation { done in
            let predicate = HKQuery.predicateForSamples(withStart: range.0, end: range.1)
            let query = HKStatisticsQuery(quantityType: steps, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, stats, _ in
                done.resume(returning: stats?.sumQuantity()?.doubleValue(for: .count()))
            }
            store.execute(query)
        }
    }

    private static func samples(_ type: HKSampleType, _ start: Date, _ end: Date) async -> [HKSample] {
        await withCheckedContinuation { done in
            let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, results, _ in
                done.resume(returning: results ?? [])
            }
            store.execute(query)
        }
    }

    private static func latestWeight(_ range: (Date, Date)) async -> Double? {
        let found = await samples(mass, range.0, range.1).compactMap { $0 as? HKQuantitySample }
        // Skip weigh-ins this app wrote: they are already in the log.
        return found.last { $0.sourceRevision.source.bundleIdentifier != Bundle.main.bundleIdentifier }?
            .quantity.doubleValue(for: .pound())
    }

    /// Asleep time in the night before the given day (6 PM the evening before until noon).
    private static func sleepWindow(endingOn key: String) async -> (start: Date, end: Date)? {
        guard let day = BodyDate.date(key) else { return nil }
        let midnight = Calendar.current.startOfDay(for: day)
        let asleep = await samples(sleep, midnight.addingTimeInterval(-6 * 3600), midnight.addingTimeInterval(12 * 3600))
            .compactMap { $0 as? HKCategorySample }
            .filter { HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue).contains($0.value) }
        guard let first = asleep.first, let last = asleep.max(by: { $0.endDate < $1.endDate }) else { return nil }
        return (first.startDate, last.endDate)
    }

    private static func workouts(_ range: (Date, Date)) async -> [HKWorkout] {
        await samples(workout, range.0, range.1).compactMap { $0 as? HKWorkout }
            .filter { $0.sourceRevision.source.bundleIdentifier != Bundle.main.bundleIdentifier }
    }

    /// A workout from another app (Watch, Strava) becomes a done Body block, once.
    private static func addOutsideWorkout(_ item: HKWorkout, day: String, log: NativeLog) {
        let id = "hk-" + item.uuid.uuidString
        guard !log.blocks(day).contains(where: { $0["id"] as? String == id }) else { return }
        let start = BodyDate.minutes(item.startDate)
        let length = max(15, Int((item.duration / 900).rounded()) * 15)
        let name = item.workoutActivityType == .running ? "Run"
            : item.workoutActivityType == .walking ? "Walk"
            : item.workoutActivityType == .cycling ? "Ride"
            : item.workoutActivityType == .traditionalStrengthTraining ? "Strength" : "Workout"
        _ = log.updateDay(day) { record in
            var blocks = record["blocks"] as? [[String: Any]] ?? []
            blocks.append(["id": id, "name": name, "pillar": "body", "start": start, "len": length, "done": true,
                           "doneAt": item.endDate.timeIntervalSince1970 * 1000, "source": "health"])
            record["blocks"] = blocks.sorted { ($0["start"] as? Int ?? 0) < ($1["start"] as? Int ?? 0) }
        }
    }

    // MARK: Write

    static func saveWeight(_ pounds: Double, log: NativeLog) {
        guard available, enabled(log) else { return }
        let sample = HKQuantitySample(type: mass, quantity: HKQuantity(unit: .pound(), doubleValue: pounds), start: Date(), end: Date())
        store.save(sample) { _, _ in }
    }

    /// `activity` is `Cardio.healthActivity`: the matching type for an all-cardio session, else strength.
    static func saveWorkout(start: Date, end: Date, activity: String = "strength", log: NativeLog) {
        guard available, enabled(log), end > start else { return }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = activityType(activity)
        if activity == "swimming" { configuration.swimmingLocationType = .pool; configuration.lapLength = HKQuantity(unit: .yard(), doubleValue: 25) }
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        builder.beginCollection(withStart: start) { began, _ in
            guard began else { return }
            builder.endCollection(withEnd: end) { ended, _ in
                guard ended else { return }
                builder.finishWorkout { _, _ in }
            }
        }
    }
}

extension Health {
    static func activityType(_ name: String) -> HKWorkoutActivityType {
        switch name {
        case "running": .running
        case "walking": .walking
        case "elliptical": .elliptical
        case "cycling": .cycling
        case "rowing": .rowing
        case "stairClimbing": .stairClimbing
        case "jumpRope": .jumpRope
        case "swimming": .swimming
        case "intervals": .highIntensityIntervalTraining
        default: .traditionalStrengthTraining
        }
    }
}

/// Hero › Settings › Apple Health.
struct HealthSettings: View {
    let log: NativeLog
    @State private var on = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PSectionLabel(text: "Apple Health")
            Toggle(isOn: Binding(get: { on }, set: { value in
                on = value
                Task { @MainActor in
                    if value, !(await Health.requestAccess()) { on = false; failed = true; return }
                    failed = false
                    Health.setEnabled(value, log: log)
                    if value { await Health.sync(log) }
                }
            })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Use Apple Health").font(.prometheusSmallSemibold)
                    Text("Fills in sleep, steps, weight and workouts. Saves weigh-ins and workouts.")
                        .font(.prometheusCaption).foregroundStyle(Palette.muted)
                }
            }
            .tint(Palette.ember)
            .disabled(!Health.available)
            if failed || !Health.available {
                Text(Health.available ? "Couldn’t reach Apple Health. Check iPhone Settings › Health › Data Access."
                                      : "Apple Health isn’t available on this device.")
                    .font(.prometheusCaption).foregroundStyle(Palette.ember)
            }
        }
        .padding(.vertical, 6)
        .onAppear { on = Health.enabled(log) }
    }
}
