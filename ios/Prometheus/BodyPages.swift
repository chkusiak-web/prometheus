import SwiftUI

// Body's two small pages: the weight goal behind Log, and the Sunday review behind Today.

/// Where your weight is heading, and the numbers that steer it. Every tap saves.
struct WeightGoal: View {
    @Environment(\.closePage) private var dismiss
    let log: NativeLog
    /// The month to change, when the year has goals: "2030-02".
    var month = String(BodyDate.today.prefix(7))
    @State private var toast: JournalToast?
    @State private var small = ""
    @State private var big = ""

    private var today: String { BodyDate.today }
    private var plan: [String: Any] { log.root["plan"] as? [String: Any] ?? [:] }
    private var day: String { YearGoals.day(in: month, today: today) }
    private var checkpoint: (date: String, pounds: Double)? { log.yearGoals?.checkpoint(on: day) }
    private var goal: Double { checkpoint?.pounds ?? plan["goal"] as? Double ?? 200 }
    private var pace: Double { log.yearGoals?.pace(on: today) ?? plan["pace"] as? Double ?? 1.5 }
    private var maintenance: Int { plan["maint"] as? Int ?? 3150 }
    private var floor: Int { plan["floor"] as? Int ?? 1800 }

    var body: some View {
        let weights = log.root["weights"] as? [String: Double] ?? [:]
        let now = log.weekWeight(), before = log.weekWeight(back: 7)
        let lost = now.flatMap { now in before.map { $0 - now } }
        JournalPage(checkpoint == nil ? "Weight goal" : YearGoals.name(month) + " goals", toast: $toast, close: { dismiss() }) {
            JournalFill {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        number(now.map(Self.one) ?? "–", "7-day average", Journal.bone, .leading)
                        Spacer()
                        number(lost.map { Self.one(abs($0)) } ?? "–", lost.map { $0 >= 0 ? "lb lost this week" : "lb gained this week" } ?? "lb this week",
                               Journal.pillar("body"), .trailing)
                    }
                    WeightLine(weeks: BodyLogic.weeks(weights, days: (1...56).reversed().map { BodyDate.add(today, days: -$0) }),
                               now: now, goal: goal)
                        .frame(minHeight: 150, maxHeight: .infinity).padding(.vertical, 12)
                    if let checkpoint { targets(checkpoint) } else {
                        JournalStep(name: "Goal", value: goal.formatted(), unit: "lb") { set("goal", min(1500, max(50, goal + ($0 ? 1 : -1)))) }
                        JournalStep(name: "Lose", value: pace.formatted(), unit: "lb a week") { set("pace", min(5, max(0, pace + ($0 ? 0.25 : -0.25)))) }
                        JournalStep(name: "Lift", value: "\(log.liftingTarget)", unit: "days a week") { set("workouts", min(7, max(1, log.liftingTarget + ($0 ? 1 : -1)))) }
                        JournalStep(name: "Maintenance", value: maintenance.formatted(), unit: "cal") { set("maint", min(10_000, max(floor, maintenance + ($0 ? 50 : -50)))) }
                        JournalStep(name: "Never under", value: floor.formatted(), unit: "cal") { set("floor", min(maintenance, max(800, floor + ($0 ? 50 : -50)))) }
                    }
                    rewards(weights, lost: lost)
                }
            }
        }
        .onAppear {
            small = plan["small"] as? String ?? "Coffee treat"
            big = plan["big"] as? String ?? "$25 to the gear fund"
        }
        .onDisappear(perform: saveRewards)
    }

    private static func one(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }

    /// This month's own numbers. A change holds until a later month's target takes over.
    @ViewBuilder private func targets(_ checkpoint: (date: String, pounds: Double)) -> some View {
        JournalStep(name: "Weigh", value: Self.one(checkpoint.pounds), unit: "lb by \(YearGoals.short(checkpoint.date))") { up in
            log.changeGoals { $0.set(pounds: min(700, max(50, checkpoint.pounds + (up ? 0.5 : -0.5))), by: checkpoint.date) }
        }
        target("Eat", .kcal, "cal", 50, Double(floor)...10_000) { Int($0).formatted() }
        target("Protein", .protein, "g a day", 5, 40...400) { Int($0).formatted() }
        target("Lift", .lifts, "days a week", 1, 1...7) { Int($0).formatted() }
        target("Steps", .steps, "a day", 500, 500...50_000) { Int($0).formatted() }
        target("Sleep", .sleep, "hours", 15, 240...660) { NativeBodyView.clock(Int($0)) }
        target("Nights", .nights, "a week", 1, 1...7) { Int($0).formatted() }
    }

    @ViewBuilder private func target(_ name: String, _ key: YearGoals.Key, _ unit: String, _ step: Double, _ range: ClosedRange<Double>,
                                     _ text: (Double) -> String) -> some View {
        if let value = log.goal(key, on: day) {
            JournalStep(name: name, value: text(value), unit: unit) { up in
                log.changeGoals { $0.set(key, min(range.upperBound, max(range.lowerBound, value + (up ? step : -step))), from: day) }
            }
        }
    }

    private func number(_ value: String, _ label: String, _ color: Color, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 0) {
            Text(value).font(.journal42).monospacedDigit().foregroundStyle(color)
            Text(label).font(.journal12()).foregroundStyle(Journal.text)
        }
        .accessibilityElement(children: .combine)
    }

    private func set(_ key: String, _ value: Any) {
        log.update { root in
            // A plan saved for the first time keeps every number it was already using.
            var next = root["plan"] as? [String: Any] ?? ["goal": 200.0, "pace": 1.5, "maint": 3150, "floor": 1800, "workouts": 5]
            next[key] = value
            root["plan"] = next
        }
    }

    // MARK: Rewards

    /// Two treats you name yourself: one for a week of logging and lifting, one for keeping the pace.
    @ViewBuilder private func rewards(_ weights: [String: Double], lost: Double?) -> some View {
        let week = BodyDate.week(today)
        let weighed = week.filter { weights[$0] != nil }.count, ate = week.filter { !(log.food[$0] ?? []).isEmpty }.count
        let lifted = log.liftDays(in: week), lifts = log.liftingTarget
        reward($small, "Weighed \(weighed) of 6 days, food \(ate) of 6, lifted \(lifted) of \(lifts)",
               earned: weighed >= 6 && ate >= 6 && lifted >= lifts)
        reward($big, lost.map { "\(Self.one(max(0, $0))) of \(Self.one(pace)) lb this week" } ?? "For keeping your pace",
               earned: lost.map { pace > 0 && $0 >= pace - 0.25 } ?? false)
    }

    private func reward(_ name: Binding<String>, _ detail: String, earned: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                TextField("", text: name, prompt: Text("Name a reward").foregroundStyle(Journal.text))
                    .font(.journal28()).tint(Journal.pillar("body")).submitLabel(.done).onSubmit(saveRewards)
                    .accessibilityLabel("Reward")
                Text(detail).font(.journal12(500)).foregroundStyle(Journal.text).lineLimit(1)
            }
            Image(systemName: earned ? "checkmark.circle.fill" : "circle").font(.system(size: 24, weight: .semibold))
                .foregroundStyle(earned ? Journal.pillar("body") : Journal.text)
                .accessibilityLabel(earned ? "Earned" : "Not yet")
        }
        .frame(minHeight: 62)
        .overlay(alignment: .top) { Rectangle().fill(Journal.rule).frame(height: 1) }
    }

    private func saveRewards() {
        let names = ["small": small, "big": big].mapValues { $0.trimmingCharacters(in: .whitespaces) }
        for (key, name) in names where !name.isEmpty && name != (plan[key] as? String ?? (key == "small" ? "Coffee treat" : "$25 to the gear fund")) {
            set(key, name)
        }
    }
}

/// Last week's averages, how the knee held up, and a note. Sundays only, from Today.
struct SundayReview: View {
    @Environment(\.closePage) private var dismiss
    let log: NativeLog
    /// Saved: the message Today shows.
    let saved: (JournalToast) -> Void
    @State private var toast: JournalToast?
    @State private var knee = ""
    @State private var notes = ""
    @FocusState private var writing: Bool

    private var sunday: String { BodyDate.reviewSunday(BodyDate.today) }
    private var reviews: [String: [String: Any]] { log.root["bodyReviews"] as? [String: [String: Any]] ?? [:] }

    private static let rows = [("Weight", "averageWeight", "weighInDays", "lb"), ("Steps", "averageSteps", "stepDays", "a day"),
                               ("Calories", "averageCalories", "foodDays", "a day"), ("Protein", "averageProtein", "proteinDays", "g a day")]

    var body: some View {
        let metrics = log.report(sunday: sunday)
        JournalPage("Sunday review", toast: $toast, close: { dismiss() }) {
            // The keyboard covers the save button, so this brings it back.
            if writing { JournalRound(label: "Done writing", icon: .symbol("checkmark")) { writing = false } }
        } content: {
            JournalFill {
                VStack(alignment: .leading, spacing: 0) {
                    row("Lifting", "\(metrics["liftingDays"] as? Int ?? 0)", "days", "")
                    ForEach(Self.rows, id: \.1) { name, average, coverage, unit in
                        let value = metrics[average] as? Double, days = metrics[coverage] as? Int ?? 0
                        row(name, value.map { $0.formatted(.number.precision(.fractionLength(average == "averageWeight" ? 1 : 0))) } ?? "–", unit,
                            "Logged \(days) of 7 days")
                    }
                    Text(roomy: "How was your knee?").font(.journal28()).padding(.top, 22).padding(.bottom, 12)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 8) {
                        choice("Fine", "fine")
                        choice("Sore", "some")
                        choice("Limited", "limited")
                    }
                    TextField("Notes", text: $notes, prompt: Text("Anything to remember?").foregroundStyle(Journal.text), axis: .vertical)
                        .font(.journal15()).lineSpacing(4).tint(Journal.pillar("body")).focused($writing)
                        .frame(maxWidth: .infinity, minHeight: 60, maxHeight: .infinity, alignment: .topLeading)
                        .padding(.top, 22).contentShape(Rectangle()).onTapGesture { writing = true }
                    HStack {
                        Spacer(minLength: 0)
                        JournalRound(label: "Save review", icon: .symbol("checkmark"), size: 72) { save(metrics) }
                            .opacity(knee.isEmpty ? 0.3 : 1).disabled(knee.isEmpty)
                    }
                    .padding(.bottom, 14)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: knee)
        .onAppear {
            knee = reviews[sunday]?["knee"] as? String ?? ""
            notes = reviews[sunday]?["notes"] as? String ?? ""
        }
    }

    private func row(_ name: String, _ value: String, _ unit: String, _ detail: String) -> some View {
        JournalLine(name: name, detail: detail) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value).font(.journal28()).monospacedDigit()
                Text(unit).font(.journal12()).foregroundStyle(Journal.text)
            }
            .lineLimit(1)
        }
    }

    /// Outlined until you pick one.
    private func choice(_ text: String, _ value: String) -> some View {
        let on = knee == value
        return Button { knee = value } label: {
            Text(text).font(.journal15(700)).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(on ? Journal.ink : Journal.bone)
                .frame(maxWidth: .infinity).frame(height: 52)
                .background(Capsule().fill(on ? Journal.bone : .clear))
                .overlay(Capsule().strokeBorder(on ? Journal.bone : Journal.text, lineWidth: 2))
                .contentShape(Capsule())
        }
        .buttonStyle(JournalPress()).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func save(_ metrics: [String: Any]) {
        let before = log.root["bodyReviews"]
        guard log.update({ root in
            var all = reviews, review = all[sunday] ?? [:]
            review["metrics"] = metrics
            review["knee"] = knee
            review["notes"] = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            all[sunday] = review
            root["bodyReviews"] = all
        }) else { return }
        saved(JournalToast(text: "Review saved") { log.update { $0["bodyReviews"] = before } })
        dismiss()
    }
}

extension NativeLog {
    /// The most recent night logged before `key` (bed and wake minutes), within the last 60 days.
    static func lastSleep(before key: String, in days: [String: [String: Any]]) -> [String: Int]? {
        (1...60).lazy.compactMap { days[BodyDate.add(key, days: -$0)]?["sleep"] as? [String: Int] }
            .first { $0["bed"] != nil && $0["wake"] != nil }
    }
}
