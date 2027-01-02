import SwiftUI

// Body: four rings over the muscle figure, and the next workout on a cream card.
// The log, the food page and the workout itself open in the same place.

struct NativeBodyView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let log: NativeLog
    /// Keyboards, number pads and a workout take the bottom of the screen, so the tab bar steps aside.
    @Binding var hidesTabs: Bool

    private enum Screen: Equatable { case main, log, food(FoodLog.Start), workout(WorkoutIntent?, now: Bool) }

    @State private var screen = Screen.main
    @State private var toast: JournalToast?
    @State private var item = LogItem.food
    @State private var back = false
    @State private var padUp = false
    @State private var planOpen = false

    private var today: String { BodyDate.today }

    var body: some View {
        ZStack {
            switch screen {
            case .main, .log: page.transition(.deckPage(0))
            case .food(let start):
                FoodLog(log: log, start: start, hidesTabs: $hidesTabs) { go(.main) }
                    .background(Journal.ink.ignoresSafeArea()).transition(.deckPage(1)).zIndex(1)
            case .workout(let intent, let now):
                NativeWorkoutView(log: log, intent: intent, startsNow: now) { message in
                    hidesTabs = false
                    toast = message
                    go(.main)
                }
                .onAppear { hidesTabs = true }
                .transition(.deckPage(1)).zIndex(1)
            }
        }
        .background(Journal.ink.ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .onChange(of: padUp) { _, up in hidesTabs = up }
        .onDisappear { hidesTabs = false }
        .deckCover(isPresented: $planOpen) { WeightGoal(log: log) }
        #if DEBUG
        // Simulator checks: launch with -body and one of these to land there.
        .task {
            switch UserDefaults.standard.string(forKey: "body") {
            case "back": back = true
            case "log": open(.food)
            case "water": open(.water)
            case "sleep": open(.sleep)
            case "weight": open(.weight)
            case "food": go(.food(.typing))
            case "foodDay": go(.food(.resting))
            case "scan": go(.food(.scanning))
            case "workouts": go(.workout(nil, now: false))
            case "workout": startNext()
            default: break
            }
        }
        #endif
    }

    private var page: some View {
        VStack(spacing: 0) {
            JournalHeader(screen == .log ? "Log" : "Body", toast: $toast) {
                if screen == .log { JournalRound(label: "Close", icon: .symbol("plus"), turned: true) { go(.main) }.transition(.scale(scale: 0.5).combined(with: .opacity)) }
            }
            .padding(.horizontal, Journal.margin)
            ZStack {
                if screen == .log {
                    logDeck.padding(.top, 18).transition(.deckScreen).zIndex(1)
                } else {
                    main.padding(.top, 6).transition(.deckScreen)
                }
            }
        }
        .padding(.top, 5)
        .frame(maxWidth: 520).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func go(_ next: Screen) {
        padUp = false
        Deck.topLayer = 1
        Deck.screen(forward: false)
        withAnimation(.deck) { screen = next }
    }

    private func open(_ next: LogItem) {
        toast = nil
        if screen == .log { Deck.shuffle() } else { Deck.screen(forward: true) }
        withAnimation(screen == .log ? .deckAround : .deck) { item = next; screen = .log; padUp = next == .weight }
    }

    private func say(_ text: String, undo: @escaping () -> Void) {
        withAnimation(.deck) { toast = JournalToast(text: text, undo: undo) }
    }

    // MARK: The main screen

    private var water: Int { log.dayMap[today]?["water"] as? Int ?? 0 }
    private var sleepToday: Int? { BodyLogic.sleepMinutes(log.dayMap[today]?["sleep"] as? [String: Int]) }
    private var steps: Double? { (log.root["steps"] as? [String: Double])?[today] }

    private var main: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .top) {
                Button { withAnimation(reduceMotion ? nil : .timingCurve(0.3, 0.7, 0.2, 1, duration: 0.52)) { back.toggle() } } label: {
                    FlippingFigure(angle: back ? 180 : 0, tints: tints).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.top, 42)
                .accessibilityLabel(back ? "Muscle map, back" : "Muscle map, front")
                .accessibilityHint("Shows the other side")
                rings
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).deckScene()
            TimelineView(.everyMinute) { _ in card }.deckItem(0)
        }
        .padding(.horizontal, Journal.margin).padding(.bottom, 14)
    }

    private var rings: some View {
        HStack(alignment: .top, spacing: 10) {
            ring("Food", log.caloriesToday.formatted(), Double(log.caloriesToday) / Double(log.foodTarget)) { toast = nil; go(.food(.typing)) }
            ring("Water", "\(water)/\(BodyLogic.waterGoal)", Double(water) / Double(BodyLogic.waterGoal)) { open(.water) }
            Spacer(minLength: 0)
            ring("Sleep", sleepToday.map(Self.clock) ?? "–", Double(sleepToday ?? 0) / Double(BodyLogic.sleepGoal)) { open(.sleep) }
            ring("Steps", steps.map { Int($0).formatted() } ?? "–", (steps ?? 0) / BodyLogic.stepGoal, action: nil)
        }
    }

    @ViewBuilder private func ring(_ name: String, _ value: String, _ share: Double, action: (() -> Void)?) -> some View {
        let face = VStack(spacing: 5) {
            ZStack {
                Circle().strokeBorder(Journal.rule, lineWidth: 6)
                Circle().inset(by: 3).trim(from: 0, to: min(1, max(0, share)))
                    .stroke(Journal.bone, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                Text(value).font(Font(Journal.uiFont(15, weight: 700, width: 62))).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 10)
            }
            .frame(width: 62, height: 62)
            Text(name).font(.journal12(500)).lineLimit(1).fixedSize()
        }
        .foregroundStyle(Journal.text).frame(width: 62).contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue(value)
        if let action { Button(action: action) { face }.buttonStyle(JournalPress()) } else { face }
    }

    static func clock(_ minutes: Int) -> String { "\(minutes / 60):" + String(format: "%02d", minutes % 60) }

    /// Red where you trained today or yesterday, orange where today's session will.
    private var tints: [String: Color] {
        var out: [String: Color] = [:]
        let recent = [today, BodyDate.add(today, days: -1)], runs = finished
        for run in runs where recent.contains(run.day) {
            for exercise in run.ex where exercise.sets.contains(where: \.done) {
                if let muscle = NativeTraining.muscles[exercise.name]?.first { out[muscle] = BodyFigure.sore }
            }
        }
        if !runs.contains(where: { $0.day == today && $0.bodySession != nil }),
           let index = NativeTraining.dates(in: log.root, today: today).firstIndex(of: today),
           case .lift(_, let lifts) = NativeTraining.session(index) {
            for lift in lifts { if let muscle = NativeTraining.muscles[lift.name]?.first { out[muscle] = Journal.pillar("body") } }
        }
        return out
    }

    private var finished: [NativeRun] {
        log.workouts.compactMap { log.decode($0, as: NativeRun.self) }.filter { $0.endedAt != nil }
    }

    // MARK: The next workout

    private struct Next { let name: String; let time: String; let label: String; var intent: WorkoutIntent? }

    private var next: Next {
        if let run = log.decode(log.root["run"], as: NativeRun.self), !run.ex.isEmpty {
            let sets = run.ex.flatMap(\.sets)
            return Next(name: run.name, time: "Now", label: "\(sets.filter(\.done).count) of \(sets.count) sets done")
        }
        let runs = finished
        // A workout you put on today comes first.
        if let block = DayPlan.order(log.blocks(today).filter { WorkoutBlocks.needsLogging($0, finished: runs) }, now: NativeLog.appMinutes).first {
            return Next(name: block["name"] as? String ?? "Workout", time: Journal.clock(PlanMath.start(block)),
                        label: Journal.length(PlanMath.length(block)), intent: WorkoutBlocks.intent(for: block))
        }
        let dates = NativeTraining.dates(in: log.root, today: today)
        let done = Set(runs.compactMap(\.bodySession)), lifted = runs.contains { $0.day == today && $0.bodySession != nil }
        for ahead in (lifted ? 1 : 0) ..< 14 {
            let day = BodyDate.add(today, days: ahead)
            guard let index = dates.firstIndex(of: day), !done.contains(index), let session = NativeTraining.session(index) else { continue }
            var name = session.name
            if case .recovery = session { name = "Easy walk" }
            let when = ahead == 0 ? "Today" : ahead == 1 ? "Tomorrow"
                : (BodyDate.date(day) ?? Date()).formatted(.dateTime.weekday(.wide))
            return Next(name: name, time: when, label: Journal.length(session.minutes), intent: WorkoutIntent(blockId: "", session: index))
        }
        return Next(name: "Pick a workout", time: "", label: "Any time")
    }

    private func startNext() {
        toast = nil
        go(.workout(next.intent, now: true))
    }

    private var card: some View {
        let next = next
        return PillarCard(name: next.name, time: next.time, label: next.label, color: Journal.pillar("body")) {
            JournalRound(label: "Start " + next.name, icon: .symbol("play.fill"), size: 72, fill: Journal.pillar("body"), ink: .white, action: startNext)
            JournalRound(label: "Log food, water, sleep or weight", icon: .symbol("plus"), size: 72, fill: Journal.ink, ink: .white) { open(.food) }
        }
        // The name opens every other workout.
        .overlay(alignment: .topLeading) {
            Button { toast = nil; go(.workout(nil, now: false)) } label: { Color.clear.contentShape(Rectangle()) }
                .frame(height: 66).accessibilityLabel("Choose another workout")
        }
    }

    // MARK: The log

    private var logDeck: some View {
        VStack(spacing: 12) {
            JournalStack(strips: padUp ? [] : LogItem.allCases.filter { $0 != item }.map(strip)) {
                Group {
                    switch item {
                    case .food: foodCard
                    case .water: WaterCard(glasses: water, set: setWater)
                    case .sleep: SleepCard(night: log.dayMap[today]?["sleep"] as? [String: Int],
                                           last: NativeLog.lastSleep(before: today, in: log.dayMap), save: saveSleep)
                    case .weight: weightCard
                    }
                }
                .id(item).transition(.deckFront(Deck.Face(item.rawValue, item.rawValue))).zIndex(Deck.level)
            }
            .padding(.horizontal, Journal.margin).padding(.bottom, padUp ? -14 : 0)
            if padUp { NumberPad { key in lbs = BodyLogic.typed(key, into: lbs, fresh: fresh); fresh = false } }
        }
    }

    private func strip(_ item: LogItem) -> JournalStrip {
        let weight = weights[weights.keys.max() ?? ""]
        let value = switch item {
        case .food: log.caloriesToday.formatted() + " cal"
        case .water: "\(water) of \(BodyLogic.waterGoal)"
        case .sleep: sleepToday.map(Journal.length) ?? "Not logged"
        case .weight: weight.map { Self.pounds($0) + " lb" } ?? "Not logged"
        }
        return JournalStrip(id: item.rawValue, name: item.rawValue, value: value, hint: "Logs \(item.rawValue.lowercased())") {
            if item == .food { toast = nil; go(.food(.typing)) } else { open(item) }
        }
    }

    private var foodCard: some View {
        LogCard {
            ZStack(alignment: .bottom) {
                Button { toast = nil; go(.food(.typing)) } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        JournalTitle(text: "What did you eat?", color: Journal.muted)
                        Spacer(minLength: 8)
                        DayRing(share: Double(log.caloriesToday) / Double(log.foodTarget), value: log.caloriesToday.formatted(),
                                label: "of " + log.foodTarget.formatted()).frame(maxWidth: .infinity)
                        Spacer(minLength: 80)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Log what you ate")
                HStack {
                    Button { toast = nil; go(.food(.scanning)) } label: {
                        Image(systemName: "barcode.viewfinder").font(.system(size: 30, weight: .medium))
                            .frame(width: 60, height: 60).contentShape(Rectangle())
                    }
                    .buttonStyle(JournalPress()).padding(.leading, -8).accessibilityLabel("Scan a barcode")
                    Spacer()
                    JournalRound(label: "Log food", icon: .symbol("plus"), size: 72, fill: Journal.pillar("body"), ink: .white) { toast = nil; go(.food(.typing)) }
                }
            }
        }
    }

    private func setWater(_ glasses: Int) { log.updateDay(today) { $0["water"] = glasses } }

    private func saveSleep(_ bed: Int, _ wake: Int, _ quality: Int) {
        let before = log.dayMap[today]?["sleep"], day = today
        guard log.updateDay(day, { $0["sleep"] = ["bed": bed, "wake": wake, "quality": quality] }) else { return }
        say("Sleep saved") { _ = log.updateDay(day) { $0["sleep"] = before } }
        go(.main)
    }

    // MARK: Weight

    @State private var lbs = ""
    @State private var fresh = true

    private var weights: [String: Double] { log.root["weights"] as? [String: Double] ?? [:] }
    private static func pounds(_ value: Double) -> String { value.formatted(.number.grouping(.never).precision(.fractionLength(1))) }

    private var weightCard: some View {
        let value = Double(lbs) ?? 0, good = BodyLogic.weightRange.contains(value)
        let goal = (log.root["plan"] as? [String: Any])?["goal"] as? Double ?? 200
        // The last eight whole weeks, then what you're typing.
        let days = (1...56).reversed().map { BodyDate.add(today, days: -$0) }
        return LogCard {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("WEIGHT").font(.journal42).lineLimit(1).accessibilityLabel("Weight").accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Button { planOpen = true } label: {
                        Text(!good ? "Goal \(goal.formatted())" : value > goal ? Self.pounds(value - goal) + " lb to goal" : "Goal reached")
                            .font(.journal15(700)).lineLimit(1).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(JournalPress()).accessibilityHint("Changes your goal")
                }
                .frame(height: 42)
                WeightLine(weeks: BodyLogic.weeks(weights, days: days), now: good ? value : nil, goal: goal)
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation(.deck) { padUp = false } }
                    .padding(.vertical, 12)
                HStack(alignment: .center, spacing: 8) {
                    Button { fresh = true; withAnimation(.deck) { padUp = true } } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            TypedNumber(text: lbs, fresh: fresh && padUp, caret: padUp)
                            Text("pounds").font(.journal15(700))
                        }
                        .frame(minHeight: 60).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Weight").accessibilityValue(lbs + " pounds")
                    Spacer(minLength: 0)
                    JournalRound(label: "Log weight", icon: .symbol("checkmark"), size: 72, fill: Journal.pillar("body"), ink: .white) { saveWeight(value) }
                        .opacity(good ? 1 : 0.3).disabled(!good)
                }
            }
        }
        .onAppear {
            lbs = (weights[today] ?? weights[weights.keys.max() ?? ""]).map(Self.pounds) ?? ""
            fresh = true
        }
    }

    private func saveWeight(_ value: Double) {
        let before = weights[today], day = today
        guard log.setNumber(value, field: "weights", on: day) else { return }
        Health.saveWeight(value, log: log)
        say("Saved \(Self.pounds(value)) lb") { _ = log.setNumber(before, field: "weights", on: day) }
        go(.main)
    }
}

enum LogItem: String, CaseIterable { case food = "Food", water = "Water", sleep = "Sleep", weight = "Weight" }

// MARK: The figure

/// The muscle figure on black: a light outline, grey muscles and whatever is lit.
struct BodyFigure: View {
    let back: Bool
    var base = Color(hex: "#A39A8E")
    var muscle = Color(hex: "#7D766C")
    var tints: [String: Color] = [:]

    static let sore = Color(hex: "#B3261E")
    static let ratio: CGFloat = 495 / 1050

    var body: some View {
        let side = back ? "Back" : "Front"
        Image("Figure" + side).resizable().foregroundStyle(base)
            .overlay { Image("Figure\(side)Muscles").resizable().foregroundStyle(muscle) }
            .overlay {
                ForEach(tints.keys.sorted(), id: \.self) { name in
                    Image("Muscle\(side)-\(name)").renderingMode(.template).resizable().foregroundStyle(tints[name] ?? .clear)
                }
            }
            .aspectRatio(Self.ratio, contentMode: .fit)
    }
}

/// Front and back on the two sides of one card that turns.
struct Turning<Front: View, Back: View>: View, Animatable {
    var angle: Double
    @ViewBuilder var front: Front
    @ViewBuilder var back: Back

    var animatableData: Double { get { angle } set { angle = newValue } }

    var body: some View {
        let showsBack = cos(angle * .pi / 180) < 0
        ZStack {
            front.opacity(showsBack ? 0 : 1)
            back.opacity(showsBack ? 1 : 0).rotation3DEffect(.degrees(180), axis: (0, 1, 0))
        }
        .rotation3DEffect(.degrees(angle), axis: (0, 1, 0), perspective: 0.35)
    }
}

private struct FlippingFigure: View {
    let angle: Double
    let tints: [String: Color]
    var body: some View {
        Turning(angle: angle) { BodyFigure(back: false, tints: tints) } back: { BodyFigure(back: true, tints: tints) }
    }
}

// MARK: Log cards

/// The dark card at the front of the log.
struct LogCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .foregroundStyle(Journal.bone).padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(JournalCardShape(fill: Journal.card))
    }
}

private let ringTrack = Color(hex: "#47423C")

/// The day's calories around a thick ring.
private struct DayRing: View {
    let share: Double
    let value: String
    let label: String

    var body: some View {
        ZStack {
            Circle().strokeBorder(ringTrack, lineWidth: 24)
            Circle().inset(by: 12).trim(from: 0, to: min(1, max(0, share)))
                .stroke(Journal.pillar("body"), style: StrokeStyle(lineWidth: 24, lineCap: .round)).rotationEffect(.degrees(-90))
                .opacity(share > 0 ? 1 : 0)
            VStack(spacing: 2) {
                Text(value).font(.journal42).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                Text(label).font(.journal15()).foregroundStyle(Journal.muted)
            }
            .padding(.horizontal, 30)
        }
        .aspectRatio(1, contentMode: .fit).frame(maxWidth: 180, maxHeight: 180)
    }
}

/// A glass that fills the whole card. Each tap adds one; the eighth splashes.
private struct WaterCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let glasses: Int
    let set: (Int) -> Void

    @State private var sips = 0
    @State private var splash: Date?

    private static let most = 16
    private static let blue = Journal.pillar("mind")

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("WATER").font(.journal42).accessibilityLabel("Water").accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Text("\(glasses)/\(BodyLogic.waterGoal)")
                .font(Font(Archivo.uiFont(176, weight: 900, width: 62))).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: .infinity).frame(height: 170)
                .keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? 0 : sips) { view, scale in view.scaleEffect(scale) } keyframes: { _ in
                    CubicKeyframe(1.09, duration: 0.15)
                    CubicKeyframe(1, duration: 0.27)
                }
                .accessibilityLabel("\(glasses) of \(BodyLogic.waterGoal) glasses today")
            Spacer(minLength: 0)
            HStack {
                Button { set(max(0, glasses - 1)) } label: {
                    Text("Undo glass").font(.journal15(700)).foregroundStyle(Journal.ink)
                        .padding(.horizontal, 20).frame(height: 52).background(.white, in: Capsule())
                }
                .buttonStyle(JournalPress()).opacity(glasses > 0 ? 1 : 0.28).disabled(glasses == 0)
                Spacer()
                JournalRound(label: "Log a glass", icon: .symbol("plus"), size: 72) {
                    guard glasses < Self.most else { return }
                    set(glasses + 1)
                    sips += 1
                    if glasses + 1 == BodyLogic.waterGoal, !reduceMotion { splash = Date() }
                }
            }
        }
        .foregroundStyle(.white).padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { sea }
        .background(JournalCardShape(fill: Journal.card))
        .sensoryFeedback(.increase, trigger: sips)
    }

    private var sea: some View {
        GeometryReader { space in
            let height = space.size.height
            let level = glasses >= BodyLogic.waterGoal ? -26 : glasses <= 0 ? height + 20
                : height * (1 - CGFloat(glasses) / CGFloat(BodyLogic.waterGoal))
            TimelineView(.animation(paused: reduceMotion)) { context in
                Wave(phase: reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate / 3.2)
                    .fill(Self.blue)
                    .frame(height: height * 2)
                    .keyframeAnimator(initialValue: 0.0, trigger: reduceMotion ? 0 : sips) { view, tilt in
                        view.rotationEffect(.degrees(tilt), anchor: .top)
                    } keyframes: { _ in
                        CubicKeyframe(-4, duration: 0.44)
                        CubicKeyframe(3, duration: 0.44)
                        CubicKeyframe(-1.8, duration: 0.4)
                        CubicKeyframe(0.8, duration: 0.36)
                        CubicKeyframe(0, duration: 0.36)
                    }
                    .overlay { if let splash { Splash(time: context.date.timeIntervalSince(splash) - 0.5) } }
            }
            // The water runs past the card's sides, so a tilt never shows an edge.
            .frame(width: space.size.width + 120, height: height * 2)
            .offset(x: -60, y: level)
            .animation(reduceMotion ? nil : .timingCurve(0.3, 0.1, 0.2, 1, duration: 1), value: glasses)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    /// A slow swell, 169 points from crest to crest.
    private struct Wave: Shape {
        var phase: Double
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                for x in stride(from: rect.minX, through: rect.maxX, by: 4) {
                    path.addLine(to: CGPoint(x: x, y: rect.minY + 10 * sin((x / 169 + phase) * 2 * .pi)))
                }
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }

    /// Eleven drops thrown up from the surface when the goal is reached.
    private struct Splash: View {
        let time: Double
        private static let drops: [(x: Double, dx: Double, up: Double, r: Double)] = [
            (60, -70, 150, 9), (92, -40, 230, 13), (128, -24, 120, 7), (150, -10, 270, 10), (176, 16, 190, 15), (204, 30, 250, 8),
            (232, 44, 140, 12), (262, 60, 210, 9), (290, 74, 110, 6), (112, 52, 170, 6), (222, -58, 160, 7)]
        var body: some View {
            Canvas { context, _ in
                for (index, drop) in Self.drops.enumerated() {
                    let t = (time - Double(index) * 0.022) / 1.3
                    guard t > 0, t < 1 else { continue }
                    // Up for the first 45%, then falling past where it started.
                    let rise = t < 0.45 ? sin(t / 0.45 * .pi / 2) : 1 - pow((t - 0.45) / 0.55, 2) * (1 + 300 / drop.up)
                    let spot = CGRect(x: 60 + drop.x + drop.dx * t - drop.r, y: 240 - drop.up * rise - drop.r, width: drop.r * 2, height: drop.r * 2)
                    context.opacity = min(1, t / 0.08, (1 - t) / 0.1)
                    context.fill(Path(ellipseIn: spot), with: .color(.white))
                }
            }
        }
    }
}

/// A 12-hour dial: drag the moon to when you fell asleep and the sun to when you woke.
private struct SleepCard: View {
    let save: (Int, Int, Int) -> Void
    @State private var bed: Int
    @State private var wake: Int
    /// Empty until picked; the check waits for it.
    @State private var quality: Int?
    @State private var grabbed: Bool?

    private static let words = ["Rough", "Poor", "Okay", "Good", "Great"]

    init(night: [String: Int]?, last: [String: Int]?, save: @escaping (Int, Int, Int) -> Void) {
        self.save = save
        let times = night ?? last
        _bed = State(initialValue: (times?["bed"] ?? 1380) % 1440)
        _wake = State(initialValue: (times?["wake"] ?? 420) % 1440)
        _quality = State(initialValue: night?["quality"].map { min(5, max(1, $0)) })
    }

    private var length: Int { BodyLogic.sleepLength(bed: bed, wake: wake) }

    var body: some View {
        LogCard {
            VStack(alignment: .leading, spacing: 0) {
                Text("SLEEP").font(.journal42).frame(height: 42).accessibilityLabel("Sleep").accessibilityAddTraits(.isHeader)
                dial.frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack {
                    time("Asleep", bed, .leading)
                    Spacer()
                    time("Awake", wake, .trailing)
                }
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 0) { ForEach(1...5, id: \.self, content: dot) }.padding(.leading, -8)
                        Text(quality.map { Self.words[$0 - 1] } ?? "How was it?").font(.journal12())
                    }
                    Spacer(minLength: 0)
                    JournalRound(label: "Log sleep", icon: .symbol("checkmark"), size: 72, fill: Journal.pillar("body"), ink: .white) {
                        if let quality { save(bed, wake, quality) }
                    }
                    .opacity(quality == nil ? 0.3 : 1).disabled(quality == nil)
                }
                .padding(.top, 6)
            }
            .padding(.top, -2).padding(.bottom, -8)
        }
        .sensoryFeedback(.selection, trigger: bed).sensoryFeedback(.selection, trigger: wake)
        .sensoryFeedback(.selection, trigger: quality)
    }

    private func time(_ label: String, _ minutes: Int, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 2) {
            Text(roomy: Journal.clock(minutes)).font(.journal28()).monospacedDigit()
            Text(label).font(.journal15()).foregroundStyle(Journal.muted)
        }
        .accessibilityHidden(true)
    }

    private func dot(_ step: Int) -> some View {
        Button { withAnimation(.easeOut(duration: 0.16)) { quality = step } } label: {
            Circle().fill(Journal.bone.opacity(step <= quality ?? 0 ? 1 : 0))
                .overlay(Circle().strokeBorder(Journal.bone, lineWidth: 2))
                .frame(width: 22, height: 22).frame(width: 36, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sleep quality \(step) of 5, \(Self.words[step - 1])")
        .accessibilityAddTraits(step == quality ? .isSelected : [])
    }

    private var dial: some View {
        GeometryReader { space in
            let size = min(space.size.width, space.size.height, 204), unit = size / 222
            ZStack {
                Circle().strokeBorder(ringTrack, lineWidth: 34 * unit)
                Circle().inset(by: 17 * unit).trim(from: 0, to: Double(length) / 720)
                    .stroke(Journal.pillar("body"), style: StrokeStyle(lineWidth: 34 * unit, lineCap: .round))
                    .rotationEffect(.degrees(Double(bed) / 2 - 90))
                ForEach(Array([("12", 0, -62), ("3", 64, 0), ("6", 0, 62), ("9", -64, 0)].enumerated()), id: \.offset) { _, mark in
                    Text(mark.0).font(.journal12()).foregroundStyle(Journal.muted)
                        .offset(x: CGFloat(mark.1) * unit, y: CGFloat(mark.2) * unit)
                }
                Text(NativeBodyView.clock(length)).font(.journal42).monospacedDigit()
                knob("moon.fill", at: bed, unit: unit)
                knob("sun.max.fill", at: wake, unit: unit)
            }
            .frame(width: size, height: size).contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let dx = value.location.x - size / 2, dy = value.location.y - size / 2
                    let spot = (atan2(dx, -dy) * 360 / .pi + 720).truncatingRemainder(dividingBy: 720)
                    let isBed = grabbed ?? (abs(BodyLogic.turn(from: bed, to: spot)) < abs(BodyLogic.turn(from: wake, to: spot)))
                    grabbed = isBed
                    guard let next = BodyLogic.dragged(isBed ? bed : wake, to: spot, other: isBed ? wake : bed, isBed: isBed) else { return }
                    if isBed { if bed != next { bed = next } } else if wake != next { wake = next }
                }
                .onEnded { _ in grabbed = nil })
            .position(x: space.size.width / 2, y: space.size.height / 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Asleep \(Journal.clock(bed)), awake \(Journal.clock(wake)), \(Journal.length(length))")
        .accessibilityActions {
            Button("Asleep 15 minutes earlier") { nudge(-15, isBed: true) }
            Button("Asleep 15 minutes later") { nudge(15, isBed: true) }
            Button("Awake 15 minutes earlier") { nudge(-15, isBed: false) }
            Button("Awake 15 minutes later") { nudge(15, isBed: false) }
        }
    }

    private func nudge(_ by: Int, isBed: Bool) {
        let from = isBed ? bed : wake
        guard let next = BodyLogic.dragged(from, to: Double((from + by + 1440) % 720), other: isBed ? wake : bed, isBed: isBed) else { return }
        if isBed { bed = next } else { wake = next }
    }

    private func knob(_ icon: String, at minutes: Int, unit: CGFloat) -> some View {
        let angle = Double(minutes) / 2 * .pi / 180
        return Image(systemName: icon).font(.system(size: 13 * unit, weight: .bold)).foregroundStyle(Journal.ink)
            .frame(width: 28 * unit, height: 28 * unit).background(.white, in: Circle())
            .offset(x: 94 * unit * sin(angle), y: -94 * unit * cos(angle))
    }
}

/// The last eight weeks as one line, ending at the number you're typing, over the dashed goal.
struct WeightLine: View {
    let weeks: [(week: Int, pounds: Double)]
    let now: Double?
    let goal: Double

    var body: some View {
        GeometryReader { space in
            let all = weeks.map(\.pounds) + [now, goal].compactMap { $0 }
            let low = all.min() ?? goal, span = max(6, (all.max() ?? goal) - low)
            let top: CGFloat = 12, room = max(1, space.size.height - 46)
            let y = { (value: Double) in top + room * CGFloat(1 - (min(low + span, value) - low) / span) }
            let x = { (week: Int) in 4 + (space.size.width - 18) * CGFloat(week) / 8 }
            let points = weeks.map { CGPoint(x: x($0.week), y: y($0.pounds)) } + (now.map { [CGPoint(x: x(8), y: y($0))] } ?? [])
            ZStack(alignment: .topLeading) {
                Path { path in
                    path.move(to: CGPoint(x: 1, y: y(goal)))
                    path.addLine(to: CGPoint(x: space.size.width - 1, y: y(goal)))
                }
                .stroke(Journal.muted, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 7]))
                Text("Goal \(goal.formatted())").font(.journal12()).foregroundStyle(Journal.muted)
                    .offset(y: y(goal) + (y(goal) > 40 ? -22 : 8))
                Path { $0.addLines(points) }
                    .stroke(Journal.pillar("body"), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                if now != nil, let last = points.last {
                    Circle().fill(.white).frame(width: 24, height: 24).position(last)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Weight over eight weeks, heading for \(goal.formatted()) pounds")
    }
}

// MARK: Typing numbers

/// The iPhone's number keys, always with a point and a delete.
struct NumberPad: View {
    let press: (String) -> Void
    @State private var presses = 0

    var body: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], [".", "0", "⌫"]], id: \.self) { row in
                GridRow { ForEach(row, id: \.self, content: key) }
            }
        }
        .padding(.horizontal, 6).padding(.top, 8).padding(.bottom, 4)
        .background(Color(hex: "#1C1C1E").ignoresSafeArea(edges: .bottom))
        .sensoryFeedback(.impact(weight: .light, intensity: 0.5), trigger: presses)
        .dynamicTypeSize(.large)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func key(_ name: String) -> some View {
        Button { presses += 1; press(name) } label: {
            Group {
                if name == "⌫" { Image(systemName: "delete.left").font(.system(size: 24)) } else { Text(name).font(Font(Archivo.uiFont(28, weight: 500))) }
            }
            .foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 55)
            .background(name == "." || name == "⌫" ? .clear : Color(hex: "#4A4A4C"), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(JournalPress())
        .accessibilityLabel(name == "." ? "Point" : name == "⌫" ? "Delete" : name)
    }
}

/// A number being typed: lit while the next key would replace it, then with a blinking caret.
struct TypedNumber: View {
    let text: String
    let fresh: Bool
    var caret = false

    var body: some View {
        HStack(spacing: 3) {
            Text(text.isEmpty ? "0" : text).font(.journal42).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(Journal.bone.opacity(text.isEmpty ? 0.4 : 1))
                .padding(.horizontal, 3).padding(.vertical, 2)
                .background(fresh ? Self.lit : .clear, in: RoundedRectangle(cornerRadius: 6))
                .padding(.leading, -3)
            if caret, !fresh { Capsule().fill(Journal.pillar("body")).frame(width: 3, height: 36) }
        }
    }

    static let lit = Color(hex: "#7A3218")
}
