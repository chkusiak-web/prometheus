import SwiftUI
import Charts

enum BodyTool: String, Identifiable {
    case weight = "Weight plan"
    case sleep = "Log sleep"
    case steps = "Log steps"
    case review = "Sunday review"
    var id: Self { self }
}

struct BodyToolView: View {
    @Environment(\.dismiss) private var dismiss
    let log: NativeLog
    let tool: BodyTool
    @State private var day = Date()
    @State private var number = ""
    @State private var goal = ""
    @State private var pace = ""
    @State private var maintenance = ""
    @State private var calorieFloor = ""
    @State private var workouts = 5
    @State private var smallReward = ""
    @State private var bigReward = ""
    @State private var tasks = ""
    @State private var bedtime = Date()
    @State private var wake = Date()
    /// Empty until picked; Save sleep waits for it.
    @State private var quality: Int?
    @State private var knee = ""
    @State private var notes = ""

    private var today: String { BodyDate.today }
    private var key: String { BodyDate.key(day) }
    private var days: [String] { BodyDate.week(today) }
    private var sunday: String { BodyDate.reviewSunday(today) }

    var body: some View {
        Group {
            switch tool {
            case .steps: stepsForm
            case .weight: weightSheet
            case .sleep: sleepSheet
            case .review: standardForm
            }
        }
        .presentationDragIndicator(.visible)
        .onAppear {
            day = BodyDate.date(today) ?? Date()
            loadFields()
        }
    }

    private var standardForm: some View {
        NavigationStack {
            Form {
                reviewForm
            }
            .scrollContentBackground(.hidden)
            .background(Palette.bone)
            .tint(Palette.ink)
            .navigationTitle(tool.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
    }

    /// Last 42 days, as on the web: weigh-in dots, a 7-day average line, and a dashed plan line
    /// from the first average point at the plan's weekly pace.
    private func weightTrend(_ weights: [String: Double], pace: Double)
        -> (dots: [(Date, Double)], average: [(Date, Double)], plan: [(Date, Double)]) {
        let days = (0..<42).map { BodyDate.add(today, days: $0 - 41) }
        let values = days.map { weights[$0] }
        var dots: [(Date, Double)] = [], average: [(Date, Double)] = []
        guard let first = values.firstIndex(where: { $0 != nil }) else { return ([], [], []) }
        for (i, day) in days.enumerated() {
            guard let date = BodyDate.date(day) else { continue }
            if let value = values[i] { dots.append((date, value)) }
            guard i >= first else { continue }
            let window = values[max(0, i - 6)...i].compactMap { $0 }
            if !window.isEmpty { average.append((date, window.reduce(0, +) / Double(window.count))) }
        }
        guard let start = average.first, let end = BodyDate.date(days[41]) else { return (dots, average, []) }
        let weeks = end.timeIntervalSince(start.0) / (7 * 86_400)
        return (dots, average, [start, (end, start.1 - pace * weeks)])
    }

    private var weightSheet: some View {
        let weights = log.root["weights"] as? [String: Double] ?? [:]
        let points = weights.keys.sorted().suffix(42).compactMap { key in
            BodyDate.date(key).flatMap { date in weights[key].map { (date, $0) } }
        }
        let recent = (0..<7).compactMap { weights[BodyDate.add(today, days: -$0)] }
        let previous = (7..<14).compactMap { weights[BodyDate.add(today, days: -$0)] }
        let plan = log.root["plan"] as? [String: Any] ?? [:]
        let target = plan["goal"] as? Double ?? 200
        let weeklyPace = plan["pace"] as? Double ?? 1.5
        let average = recent.isEmpty ? nil : recent.reduce(0, +) / Double(recent.count)
        let change = previous.isEmpty ? nil : average.map { previous.reduce(0, +) / Double(previous.count) - $0 }
        let loggingDays = days.filter { day in weights[day] != nil }.count
        let foodDays = days.filter { day in (log.food[day] ?? []).contains { ($0["kcal"] as? Double ?? Double($0["kcal"] as? Int ?? 0)) > 0 } }.count
        let targetLifts = log.liftingTarget
        let valid = decimal(number).map { $0 > 0 && $0 <= 1500 } ?? false
        let one = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
        return PSheet(kicker: "Body", title: "Weight") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TextField("0.0", text: $number).keyboardType(.decimalPad)
                    .font(.prometheusStat(64)).monospacedDigit()
                    .accessibilityLabel("Weight in pounds")
                Text("LB").font(.prometheusLabel).tracking(0.9).foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Palette.bone, in: RoundedRectangle(cornerRadius: 16))
            datePicker.font(.prometheusSmall)
            if !points.isEmpty {
                HStack(alignment: .top) {
                    PStat(value: average.map { $0.formatted(one) } ?? "–", label: "7-day avg",
                          delta: change.map { ($0 >= 0 ? "↓" : "↑") + abs($0).formatted(one) + " lb/wk" },
                          deltaColor: Color(hex: "#C98A00"), size: 30)
                    Spacer()
                    PStat(value: average.map { max(0, $0 - target).formatted(one) } ?? "–", label: "To goal",
                          delta: change.map { $0 >= weeklyPace - 0.25 ? "On pace" : $0 >= weeklyPace * 0.6 ? "Close" : "Behind" },
                          deltaColor: change.map { $0 >= weeklyPace - 0.25 } == true ? Color(hex: "#13A06F") : Palette.ember, size: 30)
                    Spacer()
                }
                let trend = weightTrend(weights, pace: weeklyPace)
                Chart {
                    ForEach(trend.plan.indices, id: \.self) { i in
                        LineMark(x: .value("Date", trend.plan[i].0), y: .value("Weight", trend.plan[i].1), series: .value("Line", "Plan"))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            .foregroundStyle(Palette.muted)
                    }
                    ForEach(trend.dots.indices, id: \.self) { i in
                        PointMark(x: .value("Date", trend.dots[i].0), y: .value("Weight", trend.dots[i].1))
                            .symbolSize(18).foregroundStyle(Palette.ember.opacity(0.45))
                    }
                    ForEach(trend.average.indices, id: \.self) { i in
                        LineMark(x: .value("Date", trend.average[i].0), y: .value("Weight", trend.average[i].1), series: .value("Line", "7-day average"))
                            .interpolationMethod(.monotone)
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                            .foregroundStyle(Palette.ember)
                    }
                }
                .accessibilityLabel("Weight, last 6 weeks: weigh-ins, 7-day average and dashed plan line")
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 150)
                .padding(12).background(Palette.bone, in: RoundedRectangle(cornerRadius: 14))
            }
            PSectionLabel(text: "This week")
            VStack(spacing: 2) {
                PValueRow(label: "Weigh-ins", value: "\(loggingDays)/6")
                PValueRow(label: "Food logged", value: "\(foodDays)/6")
                PValueRow(label: "Lifting days", value: "\(log.liftDays(in: days))/\(targetLifts)")
                PValueRow(label: plan["small"] as? String ?? "Coffee treat",
                          value: loggingDays >= 6 && foodDays >= 6 && log.liftDays(in: days) >= targetLifts ? "Earned" : "In progress")
                PValueRow(label: plan["big"] as? String ?? "$25 to the gear fund",
                          value: change.map { $0 >= weeklyPace - 0.25 } == true ? "On pace" : "In progress")
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Palette.bone, in: RoundedRectangle(cornerRadius: 14))
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 10) {
                    PField(label: "Goal weight (lb)", text: $goal, keyboard: .decimalPad)
                    PField(label: "Weekly pace (lb)", text: $pace, keyboard: .decimalPad)
                    PStepper(label: "Weekly lifting goal", value: $workouts, range: 1...7, unit: "days")
                    PField(label: "Maintenance calories", text: $maintenance, keyboard: .numberPad)
                    PField(label: "Minimum daily calories", text: $calorieFloor, keyboard: .numberPad)
                    PField(label: "Weekly habit reward", text: $smallReward)
                    PField(label: "Pace reward", text: $bigReward)
                    PField(label: "Missed-log tasks · one per line", text: $tasks, axis: .vertical)
                    PPrimaryButton(title: "Save plan", fill: Palette.charcoal,
                                   enabled: (decimal(goal).map { $0 > 0 && $0 <= 1500 } ?? false) && (decimal(pace).map { $0 >= 0 && $0 <= 10 } ?? false),
                                   action: savePlan)
                }.padding(.top, 8)
            } label: {
                Text("PLAN & TARGETS").font(.prometheusLabel).tracking(0.9).foregroundStyle(Palette.muted)
            }
            .padding(.top, 6)
        } footer: {
            PPrimaryButton(title: "Save weigh-in", enabled: valid) {
                if let value = decimal(number), log.setNumber(value, field: "weights", on: key) {
                    if key == BodyDate.today { Health.saveWeight(value, log: log) }
                    dismiss()
                }
            }
        }
    }

    private func savePlan() {
        guard let target = decimal(goal), let speed = decimal(pace),
              let maint = Int(maintenance), let floor = Int(calorieFloor),
              (1...100_000).contains(maint), (1...maint).contains(floor) else { return }
        if log.update({ root in
            var plan = root["plan"] as? [String: Any] ?? [
                "maint": 3150, "floor": 1800, "workouts": 5, "small": "Coffee treat",
                "big": "$25 to the gear fund", "wh": ["Take a walk", "Tidy your desk", "Do the dishes"]]
            plan["goal"] = target
            plan["pace"] = speed
            plan["workouts"] = workouts
            plan["maint"] = maint
            plan["floor"] = floor
            plan["small"] = smallReward
            plan["big"] = bigReward
            plan["wh"] = tasks.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            root["plan"] = plan
        }) { dismiss() }
    }

    private var sleepSheet: some View {
        let bed = BodyDate.minutes(bedtime), up = BodyDate.minutes(wake)
        let length = (up - bed + 1440) % 1440
        return PSheet(kicker: "Body", title: "Sleep") {
            PStat(value: "\(length / 60)H \(length % 60)M", label: "Time asleep", size: 56)
            datePicker.font(.prometheusSmall)
            VStack(spacing: 0) {
                DatePicker("Bedtime", selection: $bedtime, displayedComponents: .hourAndMinute)
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .padding(.vertical, 4)
                Divider().overlay(Palette.stone)
                DatePicker("Woke up", selection: $wake, displayedComponents: .hourAndMinute)
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .padding(.vertical, 4)
            }
            .font(.prometheusBody)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(Palette.bone, in: RoundedRectangle(cornerRadius: 14))
            PChips(label: "Quality", value: $quality, low: "Rough", high: "Great",
                   selectedFill: Color(hex: "#1B2A78"))
        } footer: {
            PPrimaryButton(title: "Save sleep", enabled: quality != nil) {
                guard let quality else { return }
                if log.updateDay(key, { $0["sleep"] = ["bed": BodyDate.minutes(bedtime), "wake": BodyDate.minutes(wake), "quality": quality] }) { dismiss() }
            }
        }
    }

    private var stepsForm: some View {
        let target = log.currentTarget(key)
        let value = Int(number)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("STEPS").font(.prometheusTitle).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Close", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly).frame(width: 44, height: 44).buttonStyle(.plain)
            }
            datePicker.font(.prometheusBody)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                TextField("0", text: $number).keyboardType(.numberPad)
                    .font(Archivo.display(64))
                    .accessibilityLabel("Steps")
                Text("STEPS").font(.prometheusLabel).foregroundStyle(Palette.muted)
            }.prometheusCard(fill: Palette.bone)
            if let target, target > 0 {
                ProgressView(value: min(1, max(0, Double(value ?? 0) / target)))
                    .tint(Palette.ember)
                Text("\(target.formatted()) step target").font(.prometheusBody).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 8)
            Button {
                if let value, log.setNumber(Double(value), field: "steps", on: key) { dismiss() }
            } label: {
                Text("Save steps").frame(maxWidth: .infinity)
            }.buttonStyle(PrometheusPill()).disabled(!(value.map { (0...100_000).contains($0) } ?? false))
            if (log.root["steps"] as? [String: Double])?[key] != nil {
                Button("Clear entry", role: .destructive) {
                    if log.setNumber(nil, field: "steps", on: key) { dismiss() }
                }.buttonStyle(.plain).foregroundStyle(Palette.ember)
            }
        }
        .padding(16).padding(.top, 10).foregroundStyle(Palette.ink)
        .presentationBackground(Palette.paper)
        
    }

    private var reviewForm: some View {
        let metrics = log.report(sunday: sunday)
        let names = [
            ("Average weight", "averageWeight", "weighInDays"), ("Average steps", "averageSteps", "stepDays"),
            ("Average calories", "averageCalories", "foodDays"), ("Average protein", "averageProtein", "proteinDays"),
        ]
        return Group {
            Section("\(BodyDate.add(sunday, days: -7)) through \(BodyDate.add(sunday, days: -1))") {
                LabeledContent("Lifting days", value: "\(metrics["liftingDays"] as? Int ?? 0)")
                ForEach(names, id: \.1) { name, average, coverage in
                    let value = (metrics[average] as? Double)?.formatted(.number.precision(.fractionLength(0...1))) ?? "–"
                    LabeledContent(name, value: "\(value) · \(metrics[coverage] as? Int ?? 0)/7")
                }
            }
            Section("Next week") {
                Picker("Knee response", selection: $knee) {
                    Text("Choose").tag("")
                    Text("Felt fine").tag("fine")
                    Text("Some discomfort").tag("some")
                    Text("Limited activity").tag("limited")
                }
                TextField("Notes", text: $notes, axis: .vertical)
                TextField("Daily step target (optional)", text: $number).keyboardType(.numberPad)
                Button("Save review") {
                    let target = Int(number)
                    let from = max(BodyDate.add(sunday, days: 1), BodyDate.add(today, days: 1))
                    if log.update({ root in
                        var reviews = root["bodyReviews"] as? [String: [String: Any]] ?? [:]
                        var review = reviews[sunday] ?? [:]
                        review["metrics"] = metrics
                        review["knee"] = knee
                        review["notes"] = notes
                        if let target, target != review["stepTarget"] as? Int {
                            var targets = root["stepTargets"] as? [String: Int] ?? [:]
                            targets[from] = target
                            review["stepTarget"] = target
                            review["targetStarts"] = from
                            root["stepTargets"] = targets
                        }
                        reviews[sunday] = review
                        root["bodyReviews"] = reviews
                    }) { dismiss() }
                }.disabled(!number.isEmpty && !(Int(number).map { (1...100_000).contains($0) } ?? false))
            }
        }
    }

    private var datePicker: some View {
        DatePicker("Date", selection: $day, in: ...Date(), displayedComponents: .date)
            .onChange(of: day) { _, _ in loadFields() }
    }

    private func decimal(_ value: String) -> Double? {
        guard let parsed = Double(value.replacingOccurrences(of: ",", with: ".")), parsed.isFinite else { return nil }
        return parsed
    }

    private func loadFields() {
        switch tool {
        case .weight:
            number = ((log.root["weights"] as? [String: Double])?[key]).map { String($0) } ?? ""
            let plan = log.root["plan"] as? [String: Any]
            goal = (plan?["goal"] as? Double).map { String($0) } ?? "200"
            pace = (plan?["pace"] as? Double).map { String($0) } ?? "1.5"
            workouts = log.liftingTarget
            maintenance = String(plan?["maint"] as? Int ?? 3150)
            calorieFloor = String(plan?["floor"] as? Int ?? 1800)
            smallReward = plan?["small"] as? String ?? "Coffee treat"
            bigReward = plan?["big"] as? String ?? "$25 to the gear fund"
            tasks = (plan?["wh"] as? [String] ?? ["Take a walk", "Tidy your desk", "Do the dishes"]).joined(separator: "\n")
        case .sleep:
            // This day's sleep if logged; else the times of the last night you logged, with quality left to pick.
            let saved = log.dayMap[key]?["sleep"] as? [String: Int]
            let times = saved ?? NativeLog.lastSleep(before: key, in: log.dayMap)
            bedtime = Calendar.current.startOfDay(for: day).addingTimeInterval(Double(times?["bed"] ?? 1320) * 60)
            wake = Calendar.current.startOfDay(for: day).addingTimeInterval(Double(times?["wake"] ?? 420) * 60)
            quality = saved?["quality"].map { min(5, max(1, $0)) }
        case .steps: number = ((log.root["steps"] as? [String: Int])?[key]).map { String($0) } ?? ""
        case .review:
            let saved = (log.root["bodyReviews"] as? [String: [String: Any]])?[sunday]
            number = (saved?["stepTarget"] as? Int).map { String($0) } ?? ""
            knee = saved?["knee"] as? String ?? ""
            notes = saved?["notes"] as? String ?? ""
        }
    }
}

extension NativeLog {
    /// The most recent night logged before `key` (bed and wake minutes), within the last 60 days.
    static func lastSleep(before key: String, in days: [String: [String: Any]]) -> [String: Int]? {
        (1...60).lazy.compactMap { days[BodyDate.add(key, days: -$0)]?["sleep"] as? [String: Int] }
            .first { $0["bed"] != nil && $0["wake"] != nil }
    }
}
