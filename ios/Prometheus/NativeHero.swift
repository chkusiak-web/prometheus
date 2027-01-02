import SwiftUI

/// Hero: a flame that grows with the week, the next thing to do, and the year's goal for Mind, Body and Soul.
/// Tap a pillar for what would move its goal; the plus puts one in your tasks.
struct NativeHeroView: View {
    let log: NativeLog

    private enum Screen: Equatable { case main, pillar, year }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var screen = Screen.main
    @State private var toast: JournalToast?
    @State private var settings = false
    /// The pillar on top.
    @State private var pillar = "mind"
    /// The month on top of the year's deck, and the one being changed.
    @State private var month = String(BodyDate.today.prefix(7))
    @State private var changing: String?
    @State private var workout: WorkoutIntent?
    @State private var completions = 0
    @State private var picks = 0

    private static let pillars = ["mind", "body", "soul"]

    private var today: String { BodyDate.today }
    private var dates: [String] { BodyDate.week(today) }

    var body: some View {
        VStack(spacing: 18) {
            JournalHeader(title, toast: $toast) {
                if screen == .main {
                    JournalRound(label: "Settings", icon: .symbol("slider.horizontal.3")) { settings = true }
                } else {
                    JournalRound(label: "Close", icon: .symbol("plus"), turned: true) { go(screen == .year ? .pillar : .main) }
                }
            }
            ZStack {
                switch screen {
                case .main: main.transition(.deckScreen)
                case .pillar: pillarPage.transition(.deckScreen).zIndex(1)
                case .year: yearPage.transition(.deckScreen).zIndex(2)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, Journal.margin).padding(.top, 5)
        .frame(maxWidth: 520).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Journal.ink.ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .deckCover(isPresented: $settings) { SettingsPage(log: log) }
        .deckCover(item: $changing) { WeightGoal(log: log, month: $0) }
        .deckCover(item: $workout) { intent in
            NativeWorkoutView(log: log, intent: intent, startsNow: true) { message in
                workout = nil
                toast = message
            }
        }
        .sensoryFeedback(.success, trigger: completions)
        .sensoryFeedback(.selection, trigger: picks)
        #if DEBUG
        // Simulator checks: launch with -hero and one of these to land there.
        .task {
            switch UserDefaults.standard.string(forKey: "hero") {
            case "mind": openPillar("mind")
            case "body": openPillar("body")
            case "soul": openPillar("soul")
            case "year": openYear()
            case "february": openYear(); show("2027-02")
            case "change": openYear(); changing = month
            default: break
            }
        }
        #endif
    }

    private var title: String {
        switch screen {
        case .main: "Hero"
        case .pillar: Journal.pillarName(pillar)
        case .year: String(today.prefix(4))
        }
    }

    private func go(_ next: Screen) {
        Deck.screen(forward: next != .main && !(screen == .year && next == .pillar))
        withAnimation(.deck) { screen = next }
    }

    private func openPillar(_ name: String) {
        toast = nil
        pillar = name
        go(.pillar)
    }

    private func say(_ text: String, undo: @escaping () -> Void) {
        withAnimation(.deck) { toast = JournalToast(text: text, undo: undo) }
    }

    // MARK: The flame

    private var main: some View {
        let shares = [mindScore, bodyScore, log.soulScore(dates)].map { min(1, max(0, $0)) }
        let done = GoalPlan.done(log.root)
        return VStack(spacing: 0) {
            flame(shares.reduce(0, +) / 3).padding(.bottom, 10).deckScene()
            JournalStack(strips: Self.pillars.map { name in strip(name, done) { openPillar(name) } }) {
                TimelineView(.everyMinute) { _ in ZStack { nextCard(next(done)) } }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var mindScore: Double {
        let blocks = dates.flatMap { log.blocks($0) }.filter(DayPlan.isDone)
        let areas = HabitCatalog.current?.cats.flatMap(\.areas) ?? []
        return areas.reduce(0.0) { sum, area in
            sum + min(1, Double(blocks.filter { $0["area"] as? String == area.n }.count) / Double(max(1, area.goal)))
        } / Double(max(1, areas.count))
    }

    private var bodyScore: Double {
        let lifts = min(1, Double(log.liftDays(in: dates)) / Double(max(1, log.liftingTarget)))
        let weights = log.root["weights"] as? [String: Double] ?? [:]
        let logged = dates.filter { weights[$0] != nil }.count + dates.filter { !(log.food[$0] ?? []).isEmpty }.count
        return 0.7 * lifts + 0.3 * min(1, Double(logged) / 12)
    }

    /// A fuller week, a taller flame.
    private func flame(_ overall: Double) -> some View {
        GeometryReader { space in
            let room = min(space.size.height, space.size.width * 528 / 432)
            let height = room * (0.75 + 0.25 * overall), width = height * 432 / 528
            TimelineView(.animation(minimumInterval: 0.1, paused: reduceMotion)) { tick in
                let index = reduceMotion ? 0 : Int(tick.date.timeIntervalSince1970 * 10) % 9
                Image("Flame").resizable().frame(width: width * 9, height: height)
                    .offset(x: -CGFloat(index) * width)
                    .frame(width: width, height: height, alignment: .leading).clipped()
            }
            .frame(width: space.size.width, height: space.size.height, alignment: .bottom)
        }
        .frame(minHeight: 120)
        .accessibilityHidden(true)
    }

    private func strip(_ name: String, _ done: [String: [String]], action: @escaping () -> Void) -> JournalStrip {
        JournalStrip(id: "pillar " + name, name: Journal.pillarName(name), value: standing(name, done), hint: "Shows what moves this goal",
                     fill: Journal.pillar(name), action: action)
    }

    /// Where a goal stands, in a few words.
    private func standing(_ name: String, _ done: [String: [String]]) -> String {
        switch name {
        case "mind":
            guard let plan = GoalPlan(log.root, pillar: name) else { return "" }
            let left = plan.left(in: String(today.prefix(7)), done: done)
            return left == 0 ? "All done" : "\(left) left"
        case "body":
            guard let next = log.yearGoals?.checkpoint(on: today) else { return "" }
            guard let now = log.weekWeight() else { return "\(Self.pounds(next.pounds)) lb by \(YearGoals.short(next.date))" }
            return now - next.pounds > 0.05 ? "\(Self.pounds(now - next.pounds)) lb to go" : "Reached"
        default: return "\(traitsLived) of \(NativeLog.soulTraits.count)"
        }
    }

    /// Traits that were in a triangle this month.
    private var traitsLived: Int {
        let month = today.prefix(7)
        return Set(log.dayMap.filter { $0.key.hasPrefix(month) }.flatMap { Triangle.read($0.value).keys }).count
    }

    // MARK: The next thing to do

    /// Today's next task. With nothing planned, the goal step that's due first.
    private struct Next { let id: String; let name: String; let when: String; let what: String; var block: [String: Any]?; var step: GoalPlan.Step? }

    private func next(_ done: [String: [String]]) -> Next? {
        if let block = DayPlan.order(log.blocks(today), now: NativeLog.appMinutes).first, let id = PlanMath.id(block) {
            return Next(id: id, name: block["name"] as? String ?? "Task", when: Journal.clock(PlanMath.start(block)),
                        what: Journal.pillarName(block["pillar"] as? String), block: block)
        }
        return GoalPlan(log.root, pillar: "mind")?.open(done).first.map {
            Next(id: $0.id, name: $0.name, when: "by " + YearGoals.short($0.by), what: $0.group, step: $0)
        }
    }

    private func nextCard(_ next: Next?) -> some View {
        JournalCard(fill: Journal.bone) {
            VStack(alignment: .leading, spacing: 14) {
                JournalTitle(text: next?.name ?? "Nothing left today", size: (next?.name.count ?? 0) > 27 ? 28 : 42, lines: 2)
                HStack(alignment: .bottom, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(next?.when ?? "").font(.journal15(700))
                        Text(next?.what ?? "").font(.journal15())
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    JournalCheck(label: next.map { "Mark done: " + $0.name } ?? "Nothing to do", enabled: next != nil) { if let next { finish(next) } }
                }
            }
        }
        .id(next?.id ?? "none").transition(.deckFront()).zIndex(Deck.level)
    }

    private func finish(_ next: Next) {
        // A workout isn't ticked by hand: it opens to log sets, and finishing it ticks the task.
        if let block = next.block, WorkoutBlocks.needsLogging(block, finished: log.workouts.compactMap { log.decode($0, as: NativeRun.self) }) {
            workout = WorkoutBlocks.intent(for: block)
            return
        }
        let before = DayPlan.Snapshot(log.root, days: [today])
        Deck.turn(.fling(.right))
        withAnimation(.deck) {
            if let step = next.step {
                log.update { root in
                    var block: [String: Any] = ["id": UUID().uuidString, "name": step.name, "pillar": "mind", "len": step.minutes,
                                                "done": true, "doneAt": NativeTraining.now, "goalId": step.id]
                    block["area"] = step.area
                    DayPlan.put(block, on: today, in: &root)
                    root[TaskStack.key] = TaskStack.items(root).filter { TaskStack.Source($0["source"]).value != step.id }
                }
            } else {
                log.updateBlocks(today) { entries in
                    guard let i = entries.firstIndex(where: { PlanMath.id($0) == next.id }) else { return }
                    entries[i]["done"] = true
                    entries[i]["doneAt"] = NativeTraining.now
                }
            }
        }
        completions += 1
        say("Done") {
            Deck.turn(entry: .from(.right))
            withAnimation(.deck) { _ = log.update { before.restore(&$0) } }
        }
    }

    // MARK: A pillar's goal

    private var pillarPage: some View {
        let done = GoalPlan.done(log.root)
        return JournalStack(strips: Self.pillars.filter { $0 != pillar }.map { name in
            strip(name, done) {
                toast = nil
                Deck.shuffle()
                withAnimation(.deckAround) { pillar = name }
            }
        }) {
            pillarCard(pillar, done).id(pillar)
                .transition(.deckFront(Deck.Face("pillar " + pillar, Journal.pillarName(pillar), standing(pillar, done), fill: Journal.pillar(pillar))))
                .zIndex(Deck.level)
        }
    }

    private func pillarCard(_ name: String, _ done: [String: [String]]) -> some View {
        let plan = GoalPlan(log.root, pillar: name), number = bigNumber(name, plan, done)
        let rows = options(name, plan, done)
        let top = VStack(alignment: .leading, spacing: 10) {
            JournalTitle(text: plan?.title ?? "No \(Journal.pillarName(name)) goal yet", lines: 2)
            if let number {
                HStack(alignment: .bottom, spacing: 8) {
                    Text(number.value).font(Font(Archivo.uiFont(128, weight: 900, width: 62))).monospacedDigit().lineLimit(1).fixedSize()
                        // Digits have no tails, so the line's empty top and bottom go.
                        .padding(.vertical, -22)
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(number.what).font(.journal15(700))
                        Text(number.when).font(.journal15())
                    }
                    .lineLimit(1).fixedSize()
                }
            }
        }
        return JournalCard(fill: Journal.pillar(name), bottom: 0) {
            VStack(spacing: 14) {
                if name == "body", log.yearGoals != nil {
                    Button(action: openYear) { top.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHint("Shows the year month by month")
                } else { top }
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) { ForEach(rows) { row($0) } }.padding(.bottom, 10)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private func bigNumber(_ name: String, _ plan: GoalPlan?, _ done: [String: [String]]) -> (value: String, what: String, when: String)? {
        let month = "in " + YearGoals.name(String(today.prefix(7)))
        switch name {
        case "mind":
            guard let plan else { return nil }
            let left = plan.left(in: String(today.prefix(7)), done: done)
            return ("\(left)", left == 1 ? "step left" : "steps left", month)
        case "body":
            guard let next = log.yearGoals?.checkpoint(on: today) else { return nil }
            return (log.weekWeight().map { "\(Int($0.rounded()))" } ?? "–", Self.pounds(next.pounds) + " lb", "by " + YearGoals.short(next.date))
        default: return ("\(traitsLived)/\(NativeLog.soulTraits.count)", "traits lived", month)
        }
    }

    /// Something to do for a goal.
    private struct Option: Identifiable {
        enum State { case open, added, done }
        let id: String
        /// What the row says, when that isn't the task itself.
        var title: String?
        let task: String
        let detail: String
        let minutes: Int
        let source: TaskStack.Source
        var area: String?
        var state = State.open
    }

    private func options(_ name: String, _ plan: GoalPlan?, _ done: [String: [String]]) -> [Option] {
        // In your tasks, or on today's or tomorrow's plan.
        let planned = [0, 1].flatMap { log.blocks(BodyDate.add(today, days: $0)) }.filter { !DayPlan.isDone($0) }
        func added(_ option: Option) -> Bool {
            let goal = option.source.kind == "goal" ? option.source.value : nil
            return log.stack.contains { goal == nil ? TaskStack.label($0) == option.task : TaskStack.Source($0["source"]).value == goal }
                || planned.contains { goal == nil ? $0["name"] as? String == option.task : $0["goalId"] as? String == goal }
        }
        func finished(_ option: Option) -> Bool {
            log.blocks(today).contains { DayPlan.isDone($0) && $0["name"] as? String == option.task }
        }
        let list: [Option]
        switch name {
        case "mind": list = plan.map { mindOptions($0, done) } ?? []
        case "body": list = bodyOptions
        default: list = soulOptions
        }
        return list.map { option in
            var option = option
            if option.state == .open { option.state = finished(option) ? .done : added(option) ? .added : .open }
            return option
        }
    }

    /// The next three steps, the habits, then the steps after that.
    private func mindOptions(_ plan: GoalPlan, _ done: [String: [String]]) -> [Option] {
        let steps = plan.open(done).map { step in
            Option(id: step.id, task: step.name, detail: YearGoals.short(step.by), minutes: step.minutes, source: .goal(id: step.id), area: step.area)
        }
        let habits = plan.habits(on: today, done: done) { BodyDate.add($0, days: $1) }.map { habit -> Option in
            let days = done[habit.id] ?? [], week = dates.filter(days.contains).count
            let detail = habit.every.map { $0 % 7 == 0 && $0 < 28 ? ($0 == 7 ? "Weekly" : "Every \($0 / 7) weeks") : "Monthly" }
                ?? (habit.times >= 7 ? (habit.note.isEmpty ? "Daily" : habit.note) : "\(week) of \(habit.times)")
            return Option(id: habit.id, task: habit.name, detail: detail, minutes: habit.minutes, source: .goal(id: habit.id), area: habit.area,
                          state: days.contains(today) || (habit.every == nil && week >= habit.times) ? .done : .open)
        }
        return steps.prefix(3) + habits + steps.dropFirst(3).prefix(12)
    }

    private var bodyOptions: [Option] {
        let steps = (log.root["steps"] as? [String: Double])?[today] ?? 0, weighed = (log.root["weights"] as? [String: Double])?[today] != nil
        let slept = BodyLogic.sleepMinutes(log.dayMap[today]?["sleep"] as? [String: Int]) ?? 0
        let lifts = log.liftDays(in: dates), custom = TaskStack.Source.custom
        return [
            Option(id: "weigh", task: "Weigh in", detail: "Daily", minutes: 5, source: custom, state: weighed ? .done : .open),
            Option(id: "lift", task: "Lift", detail: "\(lifts) of \(log.liftingTarget)", minutes: 60, source: .own(pillar: "body", sub: "Strength"),
                   state: lifts >= log.liftingTarget || log.liftDays(in: [today]) > 0 ? .done : .open),
            Option(id: "walk", task: "Walk", detail: Int(log.stepGoal).formatted() + " steps", minutes: 45, source: custom, state: steps >= log.stepGoal ? .done : .open),
            Option(id: "eat", task: "Log every meal", detail: log.foodTarget.formatted() + " cal", minutes: 15, source: custom, state: log.foodOnTarget(today) ? .done : .open),
            Option(id: "sleep", task: "Bed on time", detail: Journal.length(Int(log.sleepGoal)), minutes: 15, source: custom,
                   state: Double(slept) >= log.sleepGoal ? .done : .open)
        ]
    }

    /// The triangle, then a quest for each trait that needs work.
    private var soulOptions: [Option] {
        let triangle = Option(id: "triangle", title: "Triangle", task: "Draw your triangle", detail: "Daily", minutes: 5, source: .custom,
                              state: Triangle.read(log.dayMap[today]).isEmpty ? .open : .done)
        let taken = log.stack + log.blocks(today) + log.blocks(BodyDate.add(today, days: 1))
        return [triangle] + log.trainingTraits(today).prefix(4).compactMap { trait in
            let quests = log.questRotation(trait)
            // One that's already in your tasks keeps its row.
            let mine = quests.first { quest in taken.contains { ($0["label"] ?? $0["name"]) as? String == quest.text } }
            return (mine ?? quests.first).map { quest in
                Option(id: trait, title: TraitChart.short(trait), task: quest.text, detail: quest.text,
                       minutes: SoulLogic.minutes(quest.size), source: .soul(trait: trait))
            }
        }
    }

    private func row(_ option: Option) -> some View {
        HStack(spacing: 12) {
            Text(roomy: option.title ?? option.task).font(.journal28()).lineLimit(1).truncationMode(.tail)
                .layoutPriority(option.title == nil ? 0 : 1)
            Spacer(minLength: 0)
            Text(option.detail).font(.journal15()).lineLimit(1).truncationMode(.tail).layoutPriority(option.title == nil ? 1 : 0)
            Button { toggle(option) } label: {
                let open = option.state == .open
                Image(systemName: open ? "plus" : "checkmark").font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(open ? .white : Journal.ink).frame(width: 30, height: 30)
                    .background(Journal.ink.opacity(open ? 1 : 0), in: Circle())
                    .overlay(Circle().strokeBorder(Journal.ink, lineWidth: 2))
                    .frame(width: 46, height: 46).contentShape(Rectangle())
            }
            .buttonStyle(JournalPress()).disabled(option.state == .done).padding(.horizontal, -8)
            .accessibilityLabel((option.state == .open ? "Add to tasks: " : option.state == .added ? "In your tasks: " : "Done: ") + option.task)
        }
        .frame(height: 46).opacity(option.state == .done ? 0.45 : 1)
        .overlay(alignment: .top) { Rectangle().fill(Journal.ink.opacity(0.22)).frame(height: 1) }
    }

    /// Into your tasks, or back out while it's still waiting there.
    private func toggle(_ option: Option) {
        let before = log.root[TaskStack.key], name = pillar
        func same(_ item: [String: Any]) -> Bool {
            option.source.kind == "goal" ? TaskStack.Source(item["source"]).value == option.source.value : TaskStack.label(item) == option.task
        }
        if option.state == .added, !log.stack.contains(where: same) { return say("Already on your plan") {} }
        guard log.update({ root in
            var stack = TaskStack.items(root)
            if option.state == .added { stack.removeAll(where: same) } else {
                TaskStack.add(&stack, label: option.task, pillar: name, source: option.source, minutes: option.minutes)
                if let area = option.area, !stack.isEmpty { stack[stack.count - 1]["area"] = area }
            }
            root[TaskStack.key] = stack
        }) else { return }
        picks += 1
        say(option.state == .added ? "Taken off" : "Added to tasks") { log.update { $0[TaskStack.key] = before } }
    }

    // MARK: The year

    private static func pounds(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }

    private func openYear() {
        toast = nil
        pillar = "body"
        month = String(today.prefix(7))
        go(.year)
    }

    private func show(_ next: String) {
        Deck.shuffle()
        withAnimation(.deckAround) { month = next }
    }

    /// A deck of months: this one on top, the rest of the year under it, and the ones behind you last.
    @ViewBuilder private var yearPage: some View {
        if let goals = log.yearGoals {
            let current = String(today.prefix(7))
            let order = goals.months.filter { $0 >= current } + goals.months.filter { $0 < current }
            GeometryReader { space in
                ScrollViewReader { scroll in
                    ScrollView(showsIndicators: false) {
                        JournalStack(strips: order.filter { $0 != month }.map { item in
                            JournalStrip(id: "month " + item, name: YearGoals.name(item), value: monthPounds(item, goals), hint: "Brings it to the front") {
                                show(item)
                                withAnimation(.deck) { scroll.scrollTo("top", anchor: .top) }
                            }
                        }) {
                            monthCard(month, goals)
                                .frame(height: max(416, space.size.height - 3 * JournalStrip.height - 14))
                                .id(month)
                                .transition(.deckFront(Deck.Face("month " + month, YearGoals.name(month), monthPounds(month, goals))))
                                .zIndex(Deck.level)
                        }
                        .padding(.horizontal, Journal.margin).id("top")
                    }
                    .scrollBounceBehavior(.basedOnSize).padding(.horizontal, -Journal.margin)
                }
            }
        }
    }

    private func monthPounds(_ month: String, _ goals: YearGoals) -> String {
        goals.checkpoint(on: YearGoals.day(in: month, today: today)).map { Self.pounds($0.pounds) + " lb" } ?? ""
    }

    private func monthCard(_ month: String, _ goals: YearGoals) -> some View {
        let day = YearGoals.day(in: month, today: today), next = goals.checkpoint(on: day)
        let number = { (key: YearGoals.Key) in goals.value(key, on: day).map { Int($0).formatted() } ?? "–" }
        let gap = today.hasPrefix(month) ? log.weekWeight().flatMap { now in next.map { now - $0.pounds } } : nil
        let sleep = goals.value(.sleep, on: day).map { ($0 / 60).formatted(.number.precision(.fractionLength(0...2))) } ?? "–"
        return Button { changing = month } label: {
            JournalCard(fill: Journal.pillar("body"), bottom: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 8) {
                        JournalTitle(text: YearGoals.name(month), lines: 1)
                        Text(gap.map { $0 > 0.05 ? "\(Self.pounds($0)) lb to go" : "Reached" } ?? next.map { "by " + YearGoals.short($0.date) } ?? "")
                            .font(.journal15(700)).lineLimit(1).fixedSize().padding(.top, 2)
                    }
                    Spacer(minLength: 8)
                    Text(next.map { Self.pounds($0.pounds) } ?? "–")
                        .font(Font(Archivo.uiFont(128, weight: 900, width: 62))).monospacedDigit().lineLimit(1).fixedSize()
                        // Digits have no tails, so the line's empty top and bottom go.
                        .padding(.vertical, -22)
                    Spacer(minLength: 8)
                    line("Eat", "\(number(.kcal)) cal, \(number(.protein)) g protein")
                    line("Train", "\(number(.lifts)) days a week")
                    line("Move", "\(number(.steps)) steps")
                    line("Recover", "\(sleep) hr, \(number(.nights)) nights")
                    line("Track", "Scale and meals, daily")
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain).accessibilityHint("Changes these goals")
    }

    private func line(_ name: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Text(name).font(.journal28()).lineLimit(1)
            Spacer(minLength: 0)
            Text(value).font(.journal15()).lineLimit(1)
        }
        .frame(height: 45)
        .overlay(alignment: .top) { Rectangle().fill(Journal.ink.opacity(0.22)).frame(height: 1) }
    }
}
