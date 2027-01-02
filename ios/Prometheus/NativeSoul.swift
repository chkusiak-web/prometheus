import SwiftUI

// Soul: the week as a star chart with the triangle button in its middle, and a quest on a cream card.
// The triangle and a trait's quests open in the same place.

struct NativeSoulView: View {
    let log: NativeLog

    private enum Screen: Equatable { case chart, triangle, weak, trait(String) }

    @State private var screen = Screen.chart
    @State private var toast: JournalToast?
    @State private var traits: [String: Int] = [:]
    /// Weak spots being picked.
    @State private var weak: Set<String> = []
    /// How many quests you've skipped past.
    @State private var skips = 0
    @State private var completions = 0

    private var today: String { BodyDate.today }
    private var saved: [String: Int] { Triangle.read(log.dayMap[today]) }

    var body: some View {
        VStack(spacing: 18) {
            JournalHeader(title, toast: $toast) {
                if screen == .chart { JournalRound(label: "Choose your weak spots", icon: .pencil, action: openWeak).transition(.scale(scale: 0.5).combined(with: .opacity)) } else { JournalRound(label: "Close", icon: .symbol("plus"), turned: true, action: close).transition(.scale(scale: 0.5).combined(with: .opacity)) }
            }
            ZStack {
                switch screen {
                case .chart: chart.transition(.deckScreen)
                case .triangle: triangle.transition(.deckScreen).zIndex(1)
                case .weak: weakPage.transition(.deckScreen).zIndex(1)
                case .trait(let name):
                    TaskPicks(log: log, name: name, pillar: "soul", items: quests(in: name), say: say).transition(.deckScreen).zIndex(1)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, Journal.margin).padding(.top, 5)
        .frame(maxWidth: 520).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Journal.ink.ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .sensoryFeedback(.success, trigger: completions)
        .sensoryFeedback(.selection, trigger: traits).sensoryFeedback(.selection, trigger: weak)
        #if DEBUG
        // Simulator checks: launch with -soul and one of these to land there.
        .task {
            switch UserDefaults.standard.string(forKey: "soul") {
            case "triangle": openTriangle(); traits = ["Courage": 1, "Learning": 2, "Creativity": 3]
            case "weak": openWeak()
            case "trait": go(.trait("Connection"))
            default: break
            }
        }
        #endif
    }

    private var title: String {
        switch screen {
        case .chart: "Soul"
        case .triangle: "Triangle"
        case .weak: "Weak spots"
        case .trait(let name): name
        }
    }

    private func go(_ next: Screen) {
        Deck.screen(forward: next != .chart)
        withAnimation(.deck) { screen = next }
    }

    private func close() {
        if screen == .triangle, traits != saved, !traits.isEmpty {
            let draft = traits
            say("Not saved") { traits = draft; go(.triangle) }
        } else if screen == .weak, weak != log.weakSpots {
            let draft = weak
            say("Not saved") { weak = draft; go(.weak) }
        }
        go(.chart)
    }

    private func say(_ text: String, undo: @escaping () -> Void) {
        withAnimation(.deck) { toast = JournalToast(text: text, undo: undo) }
    }

    // MARK: The chart

    private var chart: some View {
        let lived = log.lived(today), picked = log.weakSpots
        // Your own weak spots glow. Until you pick some, the trait least in your triangles does.
        let weak = picked.isEmpty ? Set(log.trainingTraits(today).prefix(1)) : picked
        return VStack(spacing: 0) {
            ZStack {
                TraitChart(selected: [], sky: TraitChart.Sky(reach: SoulLogic.reach(NativeLog.soulTraits.map { Double(lived.points[$0, default: 0]) }, days: lived.days),
                                                             weak: weak, closed: Set(saved.keys))) { name in
                    toast = nil
                    go(.trait(name))
                }
                JournalRound(label: saved.count == 3 ? "Change your triangle" : "Trace your triangle", icon: .triangle, size: 72,
                             fill: Journal.soul, action: openTriangle)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).deckScene()
            TimelineView(.everyMinute) { _ in ZStack(alignment: .bottom) { card(weak: weak) } }.deckItem(0)
        }
        .padding(.bottom, 14)
    }

    private func card(weak: Set<String>) -> some View {
        let planned = DayPlan.order(log.blocks(today).filter { $0["pillar"] as? String == "soul" }, now: NativeLog.appMinutes)
        let done = log.blocks(today).last { $0["pillar"] as? String == "soul" && DayPlan.isDone($0) }
        let waiting = log.stack.last { $0["pillar"] as? String == "soul" }
        let taken = Set(log.blocks(today).compactMap { $0["name"] as? String } + log.stack.map(TaskStack.label))
        let ideas = log.questIdeas(today).filter { !taken.contains($0.name) && weak.contains($0.trait ?? "") }
        let quest = SoulLogic.pick(planned: planned.map(SoulLogic.Quest.init(block:)), ideas: ideas, resting: done != nil || waiting != nil, skips: skips)
        let rest = done == nil ? waiting.map { TaskStack.label($0) + " is waiting in your tasks." } : "You did it. That's your quest for today."
        let restTrait = done == nil ? TaskStack.Source(waiting?["source"]).value : done?["trait"] as? String
        let trait = quest == nil ? restTrait : quest?.trait
        // Only a quest on today's plan can be done now. An idea goes into your tasks, to plan for tomorrow.
        let onPlan = quest?.id != nil
        return PillarCard(name: quest?.name ?? rest ?? "No quests left",
                          time: quest?.start.map { Journal.clock($0) } ?? "",
                          label: trait.map(TraitChart.short) ?? "Soul",
                          color: quest != nil && trait.map(weak.contains) == true ? Journal.pillar("body") : Journal.soul,
                          lines: 3) {
            JournalRound(label: quest.map { (onPlan ? "Mark done: " : "Add to tasks: ") + $0.name } ?? "Nothing to add",
                         icon: .symbol(onPlan ? "checkmark" : "plus"), size: 72, fill: Journal.soul) {
                if let quest { if onPlan { finish(quest) } else { keep(quest) } }
            }
                .opacity(quest == nil ? 0.3 : 1).disabled(quest == nil)
            JournalRound(label: "Another quest", icon: .symbol("chevron.right"), size: 72, fill: Color(hex: "#D8D2C6")) {
                Deck.turn(.fling(.left))
                withAnimation(.deck) { skips += 1 }
            }
        }
        .id(quest?.name).transition(.deckFront()).zIndex(Deck.level)
    }

    /// Into the row of waiting tasks under the planner.
    private func keep(_ quest: SoulLogic.Quest) {
        let before = log.root[TaskStack.key], skipped = skips
        Deck.turn(.fling(.right))
        withAnimation(.smooth(duration: 0.5)) {
            log.update { root in
                var stack = TaskStack.items(root)
                TaskStack.add(&stack, label: quest.name, pillar: "soul", source: .soul(trait: quest.trait ?? ""), minutes: quest.minutes)
                root[TaskStack.key] = stack
            }
            skips = 0
        }
        completions += 1
        say("Added to tasks") {
            Deck.turn(entry: .from(.right))
            withAnimation(.smooth(duration: 0.5)) {
                _ = log.update { $0[TaskStack.key] = before }
                skips = skipped
            }
        }
    }

    private func finish(_ quest: SoulLogic.Quest) {
        let before = DayPlan.Snapshot(log.root, days: [today]), skipped = skips
        Deck.turn(.fling(.right))
        withAnimation(.smooth(duration: 0.5)) {
            log.updateBlocks(today) { entries in
                guard let i = entries.firstIndex(where: { PlanMath.id($0) == quest.id }) else { return }
                entries[i]["done"] = true
                entries[i]["doneAt"] = NativeTraining.now
            }
            skips = 0
        }
        completions += 1
        say("Done") {
            Deck.turn(entry: .from(.right))
            withAnimation(.smooth(duration: 0.5)) {
                _ = log.update { before.restore(&$0) }
                skips = skipped
            }
        }
    }

    private func quests(in trait: String) -> [(name: String, minutes: Int)] {
        log.questRotation(trait).map { ($0.text, SoulLogic.minutes($0.size)) }
    }

    // MARK: The triangle

    private func openTriangle() {
        traits = saved
        toast = nil
        go(.triangle)
    }

    private var triangle: some View {
        VStack(spacing: 0) {
            TraitChart(selected: Set(traits.keys), levels: traits, sky: TraitChart.Sky()) { name in
                traits = Triangle.tap(name, in: traits)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).deckScene()
            PillarCard(name: traits.isEmpty ? "Which three were you today?"
                            : TraitChart.reading(traits),
                       time: "", label: TraitChart.scale, color: Journal.soul, lines: 2) {
                JournalRound(label: "Save triangle", icon: .symbol("checkmark"), size: 72, fill: Journal.soul, action: saveTriangle)
                    .opacity(traits.count == 3 ? 1 : 0.3).disabled(traits.count != 3)
            }
            .deckItem(0)
        }
        .padding(.bottom, 14)
    }

    // MARK: Weak spots

    private func openWeak() {
        weak = log.weakSpots
        toast = nil
        go(.weak)
    }

    private var weakPage: some View {
        VStack(spacing: 0) {
            TraitChart(selected: weak, sky: TraitChart.Sky(weak: weak), joined: false) { name in
                if weak.contains(name) { weak.remove(name) } else if weak.count < 4 { weak.insert(name) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).deckScene()
            PillarCard(name: weak.isEmpty ? "Which ones need work?"
                            : NativeLog.soulTraits.filter(weak.contains).map(TraitChart.short).joined(separator: ", "),
                       time: "", label: weak.isEmpty ? "Pick up to 4" : "\(weak.count) of 4", color: Journal.pillar("body"), lines: 2) {
                JournalRound(label: "Save weak spots", icon: .symbol("checkmark"), size: 72, fill: Journal.soul, action: saveWeak)
                    .opacity(weak == log.weakSpots ? 0.3 : 1).disabled(weak == log.weakSpots)
            }
            .deckItem(0)
        }
        .padding(.bottom, 14)
    }

    private func saveWeak() {
        let before = log.root["weakTraits"]
        guard log.update({ $0["weakTraits"] = weak.sorted() }) else { return }
        skips = 0
        completions += 1
        say("Weak spots saved") { log.update { $0["weakTraits"] = before } }
        go(.chart)
    }

    private func saveTriangle() {
        let before = saved, day = today
        guard log.updateDay(day, { Triangle.write(traits, to: &$0) }) else { return }
        completions += 1
        say("Triangle saved") { log.updateDay(day) { Triangle.write(before.isEmpty ? nil : before, to: &$0) } }
        go(.chart)
    }
}

extension Color {
    init(hex: String) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
}

// MARK: The star chart

/// Twelve traits on a ring. In Close the day it's black on the gold card; on Soul it's a night sky.
/// Chosen traits close a triangle.
struct TraitChart: View {
    /// What the sky shows besides the stars.
    struct Sky {
        /// How far out the month's shape goes toward each star, 0 to 1. Empty when there's nothing yet.
        var reach: [Double] = []
        /// Traits that need work, in orange.
        var weak: Set<String> = []
        /// Today's saved triangle, traced in white.
        var closed: Set<String> = []
    }

    let selected: Set<String>
    /// Each chosen trait's rating, shown in its star: 1 good, 2 better, 3 best.
    var levels: [String: Int] = [:]
    static let scale = "1 good, 2 better, 3 best"
    var sky: Sky?
    /// Lines between the chosen traits.
    var joined = true
    let choose: (String) -> Void

    static func word(_ level: Int) -> String { ["good", "better", "best"][min(2, max(0, level - 1))] }

    /// "Order best, Courage good"
    static func reading(_ levels: [String: Int]) -> String {
        NativeLog.soulTraits.compactMap { trait in levels[trait].map { short(trait) + " " + word($0) } }.joined(separator: ", ")
    }

    private static let corners = ["King", "Warrior", "Magician", "Lover"]
    static func short(_ name: String) -> String {
        ["Blessing others": "Blessing", "Decisive action": "Decisive", "Self-awareness": "Self-aware"][name] ?? name
    }

    static func spot(_ index: Int, _ radius: CGFloat, around center: CGPoint) -> CGPoint {
        let angle = Double(index * 30 - 75) * .pi / 180
        return CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
    }

    private var names: [String] { NativeLog.soulTraits }

    var body: some View {
        GeometryReader { space in
            // The sky has the whole screen's width, so its stars sit further out.
            let size = min(space.size.width, space.size.height * 338 / (sky == nil ? 312 : 346))
            let scale = size / 338
            let stars: CGFloat = (sky == nil ? 100 : 126) * scale, arc: CGFloat = (sky == nil ? 139 : 164) * scale
            let center = CGPoint(x: space.size.width / 2, y: space.size.height / 2)
            ForEach(Self.corners.indices, id: \.self) { i in
                let middle = Double(i * 90 - 45)
                Path { $0.addArc(center: center, radius: arc, startAngle: .degrees(middle - 37), endAngle: .degrees(middle + 37), clockwise: false) }
                    .stroke(sky == nil ? Journal.ink.opacity(0.35) : Color(hex: "#3A3A3A"), lineWidth: 1)
                ArcLabel(text: Self.corners[i].uppercased(), center: center, radius: arc + 11 * scale, degrees: middle)
                    .foregroundStyle(sky == nil ? Journal.ink : Journal.soul)
            }
            if let sky {
                if !sky.reach.isEmpty {
                    let shape = WeekShape(reach: Reach(sky.reach), radius: stars)
                    ZStack {
                        shape.fill(Journal.soul.opacity(0.16))
                        shape.stroke(Journal.soul.opacity(0.55), lineWidth: 7).blur(radius: 5)
                        shape.stroke(Journal.soul, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                    }
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
                triangle(sky.closed, stars, center, line: .white, width: 2, fill: 0)
            }
            triangle(joined ? selected : [], stars, center, line: sky == nil ? Journal.ink : Journal.soul, width: 2.5, fill: sky == nil ? 0.14 : 0.2)
            ForEach(names.indices, id: \.self) { i in star(i).position(Self.spot(i, stars, around: center)) }
        }
        .animation(.smooth(duration: 0.18), value: selected).animation(.smooth(duration: 0.18), value: levels)
    }

    @ViewBuilder
    private func triangle(_ traits: Set<String>, _ radius: CGFloat, _ center: CGPoint, line: Color, width: CGFloat, fill: Double) -> some View {
        let points = names.indices.filter { traits.contains(names[$0]) }.map { Self.spot($0, radius, around: center) }
        if points.count > 1 {
            let shape = Path { $0.addLines(points); if points.count == 3 { $0.closeSubpath() } }
            shape.fill(line.opacity(points.count == 3 ? fill : 0)).allowsHitTesting(false)
            shape.stroke(line, style: StrokeStyle(lineWidth: width, lineJoin: .round)).allowsHitTesting(false)
        }
    }

    private func star(_ i: Int) -> some View {
        let name = names[i], on = selected.contains(name), above = i < 3 || i > 8
        let weak = sky?.weak.contains(name) == true, strong = sky.map { $0.reach.indices.contains(i) && $0.reach[i] >= 0.8 } ?? false
        let orange = Journal.pillar("body")
        let dot = sky == nil ? Journal.ink : weak ? orange : on || strong ? Journal.soul : Journal.bone
        let word = sky == nil ? Journal.ink : weak ? orange : on ? Journal.soul : Journal.text
        let ground = sky == nil ? Journal.soul : Journal.ink
        let level = on ? levels[name] : nil, size: CGFloat = level.map { 14 + 5 * CGFloat($0) } ?? (on ? 18 : 10)
        return Button { choose(name) } label: {
            Circle().fill(dot).frame(width: size, height: size)
                .overlay {
                    if let level { Text("\(level)").font(Font(Archivo.uiFont(12, weight: 800))).foregroundStyle(ground) }
                }
                .background { if weak { Circle().fill(orange.opacity(0.35)).frame(width: 26, height: 26).blur(radius: 4) } }
                .frame(width: 52, height: 48)
                .overlay(alignment: above ? .top : .bottom) {
                    Text(Self.short(name)).font(.journal12(on ? 800 : weak ? 700 : 600)).foregroundStyle(word).fixedSize()
                        // Keeps a line behind the name from running through it.
                        .shadow(color: ground, radius: 1).shadow(color: ground, radius: 1)
                        .offset(x: [0: 4, 11: -4, 5: 6, 6: -6][i] ?? 0)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name + (weak ? ", needs work" : "") + (level.map { ", " + Self.word($0) } ?? "")).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The month's shape, pulled toward each star by how much you lived it.
private struct WeekShape: Shape {
    var reach: Reach
    let radius: CGFloat
    var animatableData: Reach { get { reach } set { reach = newValue } }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return Path { path in
            path.addLines(reach.values.enumerated().map { TraitChart.spot($0.offset, radius * (0.35 + 0.65 * $0.element), around: center) })
            path.closeSubpath()
        }
    }
}

/// A list of numbers SwiftUI can animate between.
private struct Reach: VectorArithmetic {
    var values: [Double]
    init(_ values: [Double]) { self.values = values }

    static var zero: Reach { Reach([]) }
    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
    mutating func scale(by factor: Double) { values = values.map { $0 * factor } }
    static func + (a: Reach, b: Reach) -> Reach { join(a, b, +) }
    static func - (a: Reach, b: Reach) -> Reach { join(a, b, -) }

    private static func join(_ a: Reach, _ b: Reach, _ with: (Double, Double) -> Double) -> Reach {
        Reach((0..<max(a.values.count, b.values.count)).map {
            with($0 < a.values.count ? a.values[$0] : 0, $0 < b.values.count ? b.values[$0] : 0)
        })
    }
}

/// A word set along a circle, reading left to right on the top and the bottom.
private struct ArcLabel: View {
    let text: String
    let center: CGPoint
    let radius: CGFloat
    let degrees: Double

    var body: some View {
        let letters = Array(text)
        let step = 11 / Double(radius) * 180 / .pi
        let bottom = sin(degrees * .pi / 180) > 0
        ForEach(letters.indices, id: \.self) { i in
            let away = (Double(i) - Double(letters.count - 1) / 2) * step * (bottom ? -1 : 1)
            let angle = (degrees + away) * .pi / 180
            Text(String(letters[i])).font(.journal12(800))
                .rotationEffect(.degrees(degrees + away + (bottom ? -90 : 90)))
                .position(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}
