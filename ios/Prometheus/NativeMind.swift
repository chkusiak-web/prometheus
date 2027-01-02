import SwiftUI

// Mind: the week as a wheel with Journal in its middle, and the next Mind task on a cream card.
// The check-in, the journal page and an area's tasks open in the same place.

struct NativeMindView: View {
    let log: NativeLog
    /// The keyboard takes the bottom of the screen, so the tab bar steps aside.
    @Binding var hidesTabs: Bool

    private enum Screen: Equatable { case wheel, feeling, word, levels, journal, area(String) }

    @State private var screen = Screen.wheel
    @State private var toast: JournalToast?
    @State private var feeling = Feeling()
    @State private var page = ""
    @State private var pageDay = BodyDate.today
    @FocusState private var writing: Bool
    /// The short task a check-in just added: it goes first until it's done.
    @State private var lead: String?
    @State private var completions = 0

    private var today: String { BodyDate.today }

    var body: some View {
        VStack(spacing: 18) {
            JournalHeader(title, toast: $toast) {
                if screen != .wheel { JournalRound(label: "Close", icon: .symbol("plus"), turned: true, action: close).transition(.scale(scale: 0.5).combined(with: .opacity)) }
            }
            ZStack {
                switch screen {
                case .wheel: wheel.transition(.deckScreen)
                case .feeling: FeelingPicker(feeling: $feeling) { go(.word) }.deckItem(0).transition(.deckScreen).zIndex(1)
                case .word: WordPicker(feeling: $feeling, counts: wordCounts) { go(.levels) }.deckScene().transition(.deckScreen).zIndex(2)
                case .levels: LevelPicker(feeling: $feeling, save: saveFeeling).deckItem(0).transition(.deckScreen).zIndex(3)
                case .journal: journal.deckItem(0).transition(.deckScreen).zIndex(1)
                case .area(let name):
                    TaskPicks(log: log, name: name, pillar: "mind", items: tasks(in: name), say: say).transition(.deckScreen).zIndex(1)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, Journal.margin).padding(.top, 5)
        .frame(maxWidth: 520).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Journal.ink.ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .onChange(of: writing) { _, now in hidesTabs = now }
        .onDisappear {
            // Switching tabs mid-page keeps what you wrote.
            if screen == .journal { savePage() }
            hidesTabs = false
        }
        .sensoryFeedback(.success, trigger: completions)
        #if DEBUG
        // Simulator checks: launch with -mind and one of these to land there.
        .task {
            switch UserDefaults.standard.string(forKey: "mind") {
            case "feeling": go(.feeling)
            case "word": feeling = Feeling(corner: "Bright", word: "Inspired"); go(.word)
            case "levels": feeling = Feeling(corner: "Bright", word: "Inspired", stress: 2); go(.levels)
            case "journal": openJournal()
            case "area": go(.area("Reading"))
            case "stress": go(.area("Stress"))
            default: break
            }
        }
        #endif
    }

    private var title: String {
        switch screen {
        case .wheel: "Mind"
        case .feeling, .word, .levels: "Check in"
        case .journal: "Journal"
        case .area(let name): name
        }
    }

    private func go(_ next: Screen) {
        writing = false
        Deck.screen(forward: next != .wheel && !(screen == .word && next == .feeling) && !(screen == .levels && next == .word))
        withAnimation(.deck) { screen = next }
    }

    private func close() {
        switch screen {
        case .word:
            feeling.word = nil
            go(.feeling)
        case .levels: go(.word)
        case .journal:
            let draft = page, day = pageDay
            if MindLogic.page(draft) != saved(day) {
                say("Not saved") { page = draft; pageDay = day; go(.journal) }
            }
            go(.wheel)
        default: go(.wheel)
        }
    }

    private func say(_ text: String, undo: @escaping () -> Void) {
        withAnimation(.deck) { toast = JournalToast(text: text, undo: undo) }
    }

    // MARK: The wheel

    private var areas: [MindWheel.Area] {
        let blocks = BodyDate.week(today).flatMap { log.blocks($0) }
        return (HabitCatalog.current?.cats ?? []).enumerated().flatMap { index, category in
            category.areas.map { area in
                MindWheel.Area(name: area.n, color: MindWheel.colors[index % MindWheel.colors.count],
                               count: MindLogic.count(area.n, in: blocks), goal: area.goal)
            }
        }
    }

    private var wheel: some View {
        VStack(spacing: 0) {
            ZStack {
                MindWheel(areas: areas) { name in toast = nil; go(.area(name)) }
                JournalRound(label: "Write in journal", icon: .pencil, size: 72, fill: Journal.bone, action: openJournal)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).deckScene()
            TimelineView(.everyMinute) { _ in ZStack(alignment: .bottom) { card } }.deckItem(0)
        }
        .padding(.bottom, 14)
    }

    private var card: some View {
        let blocks = log.blocks(today).filter { $0["pillar"] as? String == "mind" }
        let next = blocks.first { PlanMath.id($0) == lead && !DayPlan.isDone($0) } ?? DayPlan.order(blocks, now: NativeLog.appMinutes).first
        let id = next.flatMap(PlanMath.id), name = next?["name"] as? String
        return PillarCard(name: name ?? "Nothing left for Mind today",
                          time: next.map { id == lead ? "Now" : Journal.clock(PlanMath.start($0)) } ?? "",
                          label: next == nil ? "Tap a slice for ideas" : next?["area"] as? String ?? "Mind",
                          color: Journal.pillar("mind")) {
            JournalRound(label: name.map { "Mark done: " + $0 } ?? "Nothing left to do", icon: .symbol("checkmark"), size: 72,
                         fill: Journal.pillar("mind")) { if let id { finish(id) } }
                .opacity(next == nil ? 0.3 : 1).disabled(next == nil)
            FeelingButton(corner: (log.root["checkins"] as? [[String: Any]])?.last?["corner"] as? String) {
                feeling = Feeling()
                toast = nil
                go(.feeling)
            }
        }
        .id(id).transition(.deckFront()).zIndex(Deck.level)
    }

    private func finish(_ id: String) {
        func set(_ done: Bool) {
            if done { Deck.turn(.fling(.right)) } else { Deck.turn(entry: .from(.right)) }
            withAnimation(.smooth(duration: 0.5)) {
                _ = log.updateBlocks(today) { entries in
                    guard let i = entries.firstIndex(where: { PlanMath.id($0) == id }) else { return }
                    entries[i]["done"] = done
                    entries[i]["doneAt"] = done ? NativeTraining.now : nil
                }
            }
        }
        set(true)
        completions += 1
        say("Done") { set(false) }
    }

    private func tasks(in area: String) -> [(name: String, minutes: Int)] {
        let own = (log.root["myTasks"] as? [String: [String]])?[area] ?? []
        return (HabitCatalog.current?.tasks[area] ?? []).map { ($0.name, $0.minutes) } + own.map { ($0, 15) }
    }

    // MARK: Checking in

    private var wordCounts: [String: Int] {
        (log.root["checkins"] as? [[String: Any]] ?? []).reduce(into: [:]) { counts, entry in
            if let word = entry["word"] as? String { counts[word, default: 0] += 1 }
        }
    }

    private func saveFeeling() {
        guard let corner = feeling.corner, let word = feeling.word, let stress = feeling.stress, let drive = feeling.drive else { return }
        let before = DayPlan.Snapshot(log.root, days: [today]), stamp = NativeTraining.now
        guard log.update({ root in
            var checkins = root["checkins"] as? [[String: Any]] ?? []
            checkins.append(["ts": stamp, "day": BodyDate.today, "corner": corner, "word": word, "stress": stress, "drive": drive])
            root["checkins"] = checkins
        }) else { return }
        addHelp(stress: stress, drive: drive)
        say("Feeling " + word.lowercased()) {
            lead = nil
            log.update { root in
                before.restore(&root)
                root["checkins"] = (root["checkins"] as? [[String: Any]] ?? []).filter { $0["ts"] as? Double != stamp }
            }
        }
        go(.wheel)
    }

    /// High stress, or drive at either end, puts a short task for it on today.
    private func addHelp(stress: Int, drive: Int) {
        guard let area = MindLogic.help(stress: stress, drive: drive), let all = HabitCatalog.current?.tasks[area] else { return }
        let onToday = Set(log.blocks(today).compactMap { $0["name"] as? String })
        let short = all.filter { $0.minutes <= 15 && !onToday.contains($0.name) }
        guard let task = (short.isEmpty ? all : short).randomElement() else { return }
        let known = Set(log.blocks(today).compactMap(PlanMath.id))
        log.addHabit(name: task.name, pillar: "mind", minutes: task.minutes, tag: "area", value: area, done: false)
        lead = log.blocks(today).compactMap(PlanMath.id).first { !known.contains($0) }
    }

    // MARK: The journal

    private func saved(_ day: String) -> String { log.dayMap[day]?["journal"] as? String ?? "" }

    private func openJournal() {
        pageDay = today
        page = saved(pageDay)
        toast = nil
        go(.journal)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { writing = true }
    }

    @discardableResult
    private func savePage() -> Bool {
        let entry = MindLogic.page(page)
        guard entry != saved(pageDay) else { return true }
        return log.updateDay(pageDay) { $0["journal"] = entry.isEmpty ? nil : entry }
    }

    private var journal: some View {
        JournalCard(fill: Journal.bone) {
            VStack(alignment: .leading, spacing: 14) {
                Text(roomy: (BodyDate.date(pageDay) ?? Date()).formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.journal28()).lineLimit(1)
                TextEditor(text: $page)
                    .font(.journal15()).lineSpacing(4).scrollContentBackground(.hidden).focused($writing)
                    .tint(Journal.ink)
                    // The editor's own insets, so its text lines up with the date.
                    .padding(.horizontal, -5).padding(.vertical, -8)
                    .overlay(alignment: .topLeading) {
                        if page.isEmpty {
                            Text("What’s on your mind?").font(.journal15()).foregroundStyle(Journal.ink.opacity(0.45))
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .accessibilityLabel("Journal entry")
                HStack {
                    Spacer(minLength: 0)
                    JournalCheck(label: "Save entry", enabled: MindLogic.page(page) != saved(pageDay)) {
                        let before = saved(pageDay), day = pageDay
                        guard savePage() else { return }
                        say(MindLogic.page(page).isEmpty ? "Entry deleted" : "Entry saved") {
                            log.updateDay(day) { $0["journal"] = before.isEmpty ? nil : before }
                        }
                        completions += 1
                        go(.wheel)
                    }
                }
            }
        }
        .padding(.bottom, 14)
    }
}

// MARK: The cream card

/// The next thing on a pillar's tab: its name and time, what it counts toward, and two round buttons.
struct PillarCard<Buttons: View>: View {
    let name: String
    let time: String
    let label: String
    let color: Color
    /// Holds the card at that many lines, so it doesn't jump between quests. A long name gets one more.
    var lines: Int?
    @ViewBuilder var buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 12) {
                Text(roomy: name).font(.journal28()).lineLimit((lines ?? 1)...((lines ?? 1) + 1))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if !time.isEmpty, lines == nil { Text(time).font(.journal15(700)).lineLimit(1).layoutPriority(1).padding(.top, 7) }
            }
            .accessibilityElement(children: .combine)
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    // Quests are sentences: the time moves down here so they get the full width.
                    if !time.isEmpty, lines != nil { Text(time).font(.journal15(700)).lineLimit(1) }
                    HStack(spacing: 8) {
                        Circle().fill(color).frame(width: 10, height: 10)
                        Text(label).font(.journal15()).lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                buttons
            }
        }
        .foregroundStyle(Journal.ink).padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Journal.bone, in: RoundedRectangle(cornerRadius: 24))
    }
}

// MARK: The wheel

/// Twelve areas, each slice filled by how much of its weekly goal is done. Tap one for its tasks.
private struct MindWheel: View {
    struct Area { let name: String; let color: Color; let count: Int; let goal: Int }

    /// Four shades of Mind's blue: Learning, Creating, Mindfulness, Emotions.
    static let colors = ["#5B82FF", "#4FA3E8", "#9A9AE0", "#7467E6"].map { Color(hex: $0) }
    /// Room for the 72-point button and a little black around it.
    static let hub: CGFloat = 44

    let areas: [Area]
    let choose: (String) -> Void

    var body: some View {
        GeometryReader { space in
            let size = min(space.size.width, space.size.height)
            // The names sit in the last 18 points.
            let outer = size / 2 - 18
            ZStack {
                ForEach(Array(areas.enumerated()), id: \.offset) { index, area in
                    let slice = Slice(index: index, inner: Self.hub, outer: outer, fraction: 1)
                    Button { choose(area.name) } label: {
                        ZStack {
                            slice.fill(Journal.fill)
                            Slice(index: index, inner: Self.hub, outer: outer, fraction: MindLogic.fill(area.count, of: area.goal))
                                .fill(area.color)
                        }
                        .contentShape(slice)
                    }
                    .buttonStyle(JournalPress())
                    .accessibilityLabel("\(area.name), \(area.count) of \(area.goal) this week")
                    .accessibilityHint("Shows its tasks")
                }
                RimLabels(names: areas.map(\.name), radius: outer)
            }
            .frame(width: size, height: size)
            .position(x: space.size.width / 2, y: space.size.height / 2)
        }
    }
}

private struct Slice: Shape {
    let index: Int
    let inner: CGFloat
    let outer: CGFloat
    var fraction: Double
    var animatableData: Double { get { fraction } set { fraction = newValue } }

    func path(in rect: CGRect) -> Path {
        let reach = inner + (outer - inner) * fraction
        guard reach > inner + 0.5 else { return Path() }
        let middle = CGPoint(x: rect.midX, y: rect.midY)
        let from = Angle.degrees(Double(index) * 30 - 90 + 0.7), to = from + .degrees(30 - 1.4)
        return Path { path in
            path.addArc(center: middle, radius: reach, startAngle: from, endAngle: to, clockwise: false)
            path.addArc(center: middle, radius: inner, startAngle: to, endAngle: from, clockwise: true)
            path.closeSubpath()
        }
    }
}

/// The areas' names bent around the rim, upright on both halves.
private struct RimLabels: View {
    let names: [String]
    let radius: CGFloat

    var body: some View {
        Canvas { context, size in
            let font = Font(Archivo.uiFont(12, weight: 500))
            for (index, name) in names.enumerated() {
                let middle = Double(index) * 30 - 75
                let below = sin(middle * .pi / 180) > 0
                let line = radius + (below ? 15.5 : 6.5)
                let letters = name.map { context.resolve(Text(String($0)).font(font).foregroundStyle(Journal.text)) }
                let sizes = letters.map { $0.measure(in: CGSize(width: 100, height: 100)) }
                var x = -sizes.reduce(0) { $0 + $1.width } / 2
                for (letter, box) in zip(letters, sizes) {
                    let turn = Double((x + box.width / 2) / line) * 180 / .pi
                    let angle = middle + (below ? -turn : turn)
                    var spot = context
                    spot.translateBy(x: size.width / 2 + line * cos(angle * .pi / 180), y: size.height / 2 + line * sin(angle * .pi / 180))
                    spot.rotate(by: .degrees(below ? angle - 90 : angle + 90))
                    spot.draw(letter, at: CGPoint(x: -box.width / 2, y: -letter.firstBaseline(in: box)), anchor: .topLeading)
                    x += box.width
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

// MARK: An area's tasks

/// A Mind area's or Soul trait's tasks as a stack of cream cards. Tap one to save it for later: it
/// waits in the planner. Tap again to take it back.
struct TaskPicks: View {
    let log: NativeLog
    let name: String
    let pillar: String
    let items: [(name: String, minutes: Int)]
    let say: (String, @escaping () -> Void) -> Void

    private var source: TaskStack.Source { pillar == "mind" ? .mind(area: name) : .soul(trait: name) }

    private var unique: [(name: String, minutes: Int)] {
        var seen = Set<String>()
        return items.filter { seen.insert($0.name).inserted }
    }

    var body: some View {
        let items = unique
        // A list with long names is set small throughout, so it still scans.
        let small = items.contains { $0.name.count > 40 }
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.name) { index, item in
                    row(item, first: index == 0, small: small).deckItem(index).zIndex(Double(items.count - index))
                }
            }
            .padding(.bottom, 14).padding(.horizontal, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .padding(.horizontal, -16)
        .sensoryFeedback(.selection, trigger: log.stack.count)
    }

    private func row(_ item: (name: String, minutes: Int), first: Bool, small: Bool) -> some View {
        let waiting = log.stack.first { TaskStack.Source($0["source"]) == source && TaskStack.label($0) == item.name }
        return Button { toggle(item) } label: {
            HStack(spacing: 12) {
                Text(roomy: item.name, gap: small ? 0 : 3).font(small ? .journal15(700) : .journal28()).multilineTextAlignment(.leading)
                    .lineLimit(small ? 3 : 2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Group {
                    if waiting == nil {
                        Text(Journal.length(item.minutes)).font(.journal15()).foregroundStyle(Journal.dark)
                    } else {
                        Image(systemName: "checkmark").font(.system(size: 19, weight: .bold))
                    }
                }
                .lineLimit(1).layoutPriority(1)
            }
            .foregroundStyle(Journal.ink)
            .padding(.horizontal, 20).padding(.vertical, 12).frame(minHeight: JournalStrip.height)
            .padding(.top, first ? 0 : JournalStrip.tuck)
            .background(JournalCardShape(fill: Journal.bone))
            .contentShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.name), \(Journal.length(item.minutes))")
        .accessibilityAddTraits(waiting == nil ? .isButton : [.isButton, .isSelected])
        .accessibilityHint(waiting == nil ? "Saves it for later" : "Takes it off your saved tasks")
        .padding(.top, first ? 0 : -JournalStrip.tuck)
    }

    private func toggle(_ item: (name: String, minutes: Int)) {
        if let message = log.toggleSaved(item.name, pillar: pillar, source: source, minutes: item.minutes) { say(message.text, message.undo) }
    }
}
