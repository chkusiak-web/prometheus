import SwiftUI

/// Hero: a flame that grows with the week, the week's one hard quest, and your goals.
struct NativeHeroView: View {
    let log: NativeLog
    /// The keyboard takes the whole screen, so the tab bar steps aside.
    @Binding var hidesTabs: Bool
    /// Slides along to a pillar's own tab.
    let open: (String) -> Void

    private enum Screen: Equatable { case main, quest, year, goals, goal }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var screen = Screen.main
    @State private var toast: JournalToast?
    @State private var typing = false
    @State private var settings = false
    /// Writing your own quest.
    @State private var own = false
    @State private var ownText = ""
    @State private var goal = GoalDraft()
    @State private var opened = GoalDraft()
    @State private var confirmDelete = false
    @State private var completions = 0
    /// The year page: whose goals, which month is on top, and the month being changed.
    @State private var yearPillar = "body"
    @State private var month = String(BodyDate.today.prefix(7))
    @State private var changing: String?

    private var today: String { BodyDate.today }
    private var dates: [String] { BodyDate.week(today) }
    private var monday: String { dates[0] }

    var body: some View {
        VStack(spacing: 18) {
            JournalHeader(title, toast: $toast) {
                if screen == .main {
                    JournalRound(label: "Settings", icon: .symbol("slider.horizontal.3")) { settings = true }
                } else {
                    if screen == .year { HStack(spacing: 0) { ForEach(["mind", "body", "soul"], id: \.self, content: yearKind) } }
                    JournalRound(label: "Close", icon: .symbol("plus"), turned: true, action: close)
                }
            }
            ZStack {
                switch screen {
                case .main: main.transition(.deckScreen)
                case .quest: questPage.transition(.deckScreen).zIndex(1)
                case .year: yearPage.transition(.deckScreen).zIndex(1)
                case .goals: goalsPage.transition(.deckScreen).zIndex(1)
                case .goal: goalPage.transition(.deckScreen).zIndex(2)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, Journal.margin).padding(.top, 5)
        .frame(maxWidth: 520).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Journal.ink.ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .onChange(of: typing) { _, now in hidesTabs = now }
        .onDisappear { hidesTabs = false }
        .deckCover(isPresented: $settings) { SettingsPage(log: log) }
        .deckCover(item: $changing) { WeightGoal(log: log, month: $0) }
        .sensoryFeedback(.success, trigger: completions)
        #if DEBUG
        // Simulator checks: launch with -hero and one of these to land there.
        .task {
            switch UserDefaults.standard.string(forKey: "hero") {
            case "quest": go(.quest)
            case "own": go(.quest); own = true
            case "year": openYear()
            case "february": openYear(); show("2027-02")
            case "change": openYear(); changing = month
            case "goals": go(.goals)
            case "goal": edit(goals.isEmpty ? nil : 0)
            default: break
            }
        }
        #endif
    }

    private var title: String {
        switch screen {
        case .main: "Hero"
        case .quest: "Quest"
        case .year: year
        case .goals: "Weekly goals"
        case .goal: goal.index == nil ? "New goal" : "Edit goal"
        }
    }

    private func go(_ next: Screen) {
        typing = false
        Deck.screen(forward: next != .main && !(screen == .goal && next == .goals))
        withAnimation(.deck) { screen = next }
    }

    private func close() {
        switch screen {
        case .quest where own:
            typing = false
            Deck.shuffle()
            withAnimation(.deckAround) { own = false }
        case .goal:
            if goal != opened, !goal.trimmed.isEmpty {
                let draft = goal, before = opened
                say(goal.index == nil ? "Not added" : "Changes dropped") { goal = draft; opened = before; go(.goal) }
            }
            go(.goals)
        default: go(.main)
        }
    }

    private func say(_ text: String, undo: @escaping () -> Void) {
        withAnimation(.deck) { toast = JournalToast(text: text, undo: undo) }
    }

    /// Saves a change and says what happened, with Undo.
    private func change(_ key: String, _ text: String, _ edit: (inout [String: Any]) -> Void) {
        let before = log.root[key]
        guard log.update({ edit(&$0) }) else { return }
        say(text) { log.update { $0[key] = before } }
    }

    // MARK: The flame

    private var main: some View {
        let scores = [("Mind", mindScore), ("Body", bodyScore), ("Soul", log.soulScore(dates))].map { ($0.0, min(1, max(0, $0.1))) }
        let overall = (scores.reduce(0) { $0 + $1.1 } + Double(doneDays.filter { $0 }.count) / 7) / 4
        return VStack(spacing: 0) {
            VStack(spacing: 12) {
                flame(overall)
                HStack(spacing: 16) { ForEach(scores, id: \.0) { bar($0.0, $0.1) } }
            }
            .padding(.bottom, 12).deckScene()
            JournalStack(strips: yearStrip + [JournalStrip(id: "goals", name: "Weekly goals", value: goals.isEmpty ? "None yet" : "\(goals.count)") {
                toast = nil
                go(.goals)
            }]) { questCard }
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

    private func bar(_ name: String, _ share: Double) -> some View {
        Button { open(name.lowercased()) } label: {
            VStack(spacing: 8) {
                Capsule().fill(Journal.rule).frame(height: 8)
                    .overlay(alignment: .leading) {
                        GeometryReader { space in
                            Capsule().fill(Journal.pillar(name.lowercased())).frame(width: share == 0 ? 0 : max(8, space.size.width * share))
                        }
                    }
                HStack(spacing: 4) {
                    Text(name)
                    Spacer(minLength: 0)
                    Text(share.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
                }
                .font(.journal15()).foregroundStyle(Journal.text).lineLimit(1)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(JournalPress())
        .accessibilityLabel("\(name), \(Int((share * 100).rounded())) percent this week").accessibilityHint("Opens \(name)")
    }

    // MARK: The week's quest

    private var quests: [String: [String: Any]] { log.root["hero"] as? [String: [String: Any]] ?? [:] }
    /// This week's quest. A new week gets a fresh one, rotating through the list.
    private var quest: [String: Any] {
        if let saved = quests[monday] { return saved }
        let n = quests.count
        return ["name": TodayFormat.heroQuests[n % TodayFormat.heroQuests.count],
                "spoil": TodayFormat.heroSpoils[n % TodayFormat.heroSpoils.count],
                "done": Array(repeating: false, count: 7), "swaps": 0]
    }
    private var questName: String { quest["name"] as? String ?? "" }
    private var spoil: String { quest["spoil"] as? String ?? "" }
    private var doneDays: [Bool] {
        let saved = Array((quest["done"] as? [Bool] ?? []).prefix(7))
        return saved + Array(repeating: false, count: 7 - saved.count)
    }
    /// The week counts as started once its quest is saved. After that there's one free swap.
    private var canSwap: Bool { quests[monday] == nil || (quest["swaps"] as? Int ?? 0) < 1 }

    private func changeQuest(_ text: String, _ edit: (inout [String: Any]) -> Void) {
        var entries = quests, next = quest
        edit(&next)
        entries[monday] = next
        change("hero", text) { $0["hero"] = entries }
    }

    private func toggle(_ day: Int) {
        var days = doneDays
        days[day].toggle()
        if days[day] { completions += 1 }
        changeQuest(days[day] ? "Done" : "Not done") { $0["done"] = days }
    }

    private func pick(_ name: String) {
        guard name != questName else { return }
        let started = quests[monday] != nil
        changeQuest("New quest") { entry in
            if started { entry["swaps"] = (entry["swaps"] as? Int ?? 0) + 1 }
            entry["name"] = name
        }
    }

    private var questCard: some View {
        let index = dates.firstIndex(of: today) ?? 0, done = doneDays[index]
        return JournalCard(fill: Journal.bone) {
            VStack(alignment: .leading, spacing: 14) {
                Button { toast = nil; own = false; go(.quest) } label: {
                    Text(roomy: questName).font(.journal28()).lineLimit(2).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Opens this week's quest")
                HStack(alignment: .bottom, spacing: 8) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 7) {
                            ForEach(0..<7, id: \.self) { day in
                                Circle().fill(Journal.ink.opacity(doneDays[day] ? 1 : 0))
                                    .overlay(Circle().strokeBorder(Journal.ink.opacity(doneDays[day] || day == index ? 1 : 0.3), lineWidth: 2))
                                    .frame(width: 20, height: 20)
                            }
                        }
                        .accessibilityElement(children: .ignore).accessibilityLabel("\(doneDays.filter { $0 }.count) of 7 days done")
                        Text("Spoil: " + spoil.prefix(1).lowercased() + spoil.dropFirst()).font(.journal15()).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    JournalCheck(label: done ? "Done today" : "Mark today done", enabled: !done) { toggle(index) }
                }
            }
        }
    }

    private var questPage: some View {
        let others = TodayFormat.heroQuests.filter { $0 != questName }
        let strips: [JournalStrip] = !canSwap || own ? [] : others.map { name in
            JournalStrip(id: "quest " + name, name: name, hint: "Makes it this week's quest") {
                Deck.shuffle()
                withAnimation(.deckAround) { pick(name) }
            }
        } + [JournalStrip(id: "quest own", name: "Write your own") {
            ownText = ""
            Deck.shuffle()
            withAnimation(.deckAround) { own = true; typing = true }
        }]
        return GeometryReader { space in
            ScrollView(showsIndicators: false) {
                JournalStack(strips: strips) {
                    Group { if own { ownCard } else { weekCard } }
                        .id(own ? "own" : questName)
                        .transition(.deckFront(own ? Deck.Face("quest own", "Write your own") : Deck.Face("quest " + questName, questName)))
                        .zIndex(Deck.level)
                }
                .frame(height: max(space.size.height, 300 + CGFloat(strips.count) * JournalStrip.height + 14))
            }
            .scrollBounceBehavior(.basedOnSize).scrollClipDisabled()
        }
    }

    private var weekCard: some View {
        JournalCard(fill: Journal.bone) {
            VStack(alignment: .leading, spacing: 0) {
                JournalTitle(text: questName, lines: 3)
                Spacer(minLength: 12)
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { day in
                        let done = doneDays[day], ahead = dates[day] > today
                        if day > 0 { Spacer(minLength: 0) }
                        Button { toggle(day) } label: {
                            VStack(spacing: 6) {
                                Circle().fill(Journal.ink.opacity(done ? 1 : 0))
                                    .overlay(Circle().strokeBorder(Journal.ink, lineWidth: 2)).frame(width: 34, height: 34)
                                Text(["M", "T", "W", "T", "F", "S", "S"][day]).font(.journal15(dates[day] == today ? 800 : 500))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).opacity(ahead ? 0.3 : 1).disabled(ahead)
                        .accessibilityLabel(BodyDate.date(dates[day])?.formatted(.dateTime.weekday(.wide)) ?? "Day \(day + 1)")
                        .accessibilityAddTraits(done ? .isSelected : [])
                    }
                }
                HStack(spacing: 8) {
                    Menu {
                        ForEach(TodayFormat.heroSpoils, id: \.self) { option in
                            Button(option) { if option != spoil { changeQuest("New spoil") { $0["spoil"] = option } } }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(spoil).font(.journal15(700)).lineLimit(1)
                            Image(systemName: "chevron.down").font(.system(size: 11, weight: .heavy))
                        }
                        .foregroundStyle(Journal.ink).frame(height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Spoil").accessibilityValue(spoil)
                    Spacer(minLength: 0)
                    Text(quests[monday] == nil ? "" : canSwap ? "1 swap left" : "No swaps left").font(.journal15()).lineLimit(1)
                }
                .padding(.top, 12)
            }
        }
    }

    private var ownCard: some View {
        let name = ownText.trimmingCharacters(in: .whitespacesAndNewlines)
        return JournalCard(fill: Journal.bone) {
            VStack(alignment: .leading, spacing: 0) {
                JournalField(text: $ownText, prompt: "Your own quest", typing: $typing)
                HStack {
                    Spacer(minLength: 0)
                    JournalCheck(label: "Make it this week's quest", enabled: !name.isEmpty) {
                        pick(name)
                        go(.main)
                    }
                }
            }
        }
    }

    // MARK: The year

    private var year: String { String(today.prefix(4)) }

    private var yearStrip: [JournalStrip] {
        guard let next = log.yearGoals?.checkpoint(on: today) else { return [] }
        return [JournalStrip(id: "year", name: year, value: "\(Self.pounds(next.pounds)) lb by \(YearGoals.short(next.date))", hint: "Opens your goals for the year", action: openYear)]
    }

    private static func pounds(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }

    private func openYear() {
        toast = nil
        yearPillar = "body"
        month = String(today.prefix(7))
        go(.year)
    }

    private func show(_ next: String) {
        Deck.shuffle()
        withAnimation(.deckAround) { month = next }
    }

    private func yearKind(_ name: String) -> some View {
        let on = yearPillar == name, color = on ? Journal.pillar(name) : Journal.text
        return Button {
            guard !on else { return }
            Deck.turn(.fling(.left), entry: .from(.right))
            withAnimation(.deck) { yearPillar = name }
        } label: {
            PillarShape(name).fill(on ? color : .clear)
                .overlay(PillarShape(name).stroke(color, style: StrokeStyle(lineWidth: 2.4, lineJoin: .round)))
                .frame(width: 32, height: 32).frame(width: 44, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Journal.pillarName(name) + " goals").accessibilityAddTraits(on ? .isSelected : [])
    }

    /// A deck of months: this one on top, the rest of the year under it, and the ones behind you last.
    private var yearPage: some View {
        let goals = yearPillar == "body" ? log.yearGoals : nil
        let all = goals?.months ?? [], current = String(today.prefix(7))
        let order = all.filter { $0 >= current } + all.filter { $0 < current }
        return GeometryReader { space in
            let front = max(416, space.size.height - 3 * JournalStrip.height - 14)
            ScrollViewReader { scroll in
                ScrollView(showsIndicators: false) {
                    JournalStack(strips: order.filter { $0 != month }.map { item in
                        JournalStrip(id: "month " + item, name: YearGoals.name(item), value: monthPounds(item, goals), hint: "Brings it to the front") {
                            show(item)
                            withAnimation(.deck) { scroll.scrollTo("top", anchor: .top) }
                        }
                    }) {
                        Group {
                            if let goals { monthCard(month, goals) } else { emptyYear }
                        }
                        .frame(height: goals == nil ? space.size.height - 14 : front)
                        .id(goals == nil ? yearPillar : month)
                        .transition(.deckFront(goals == nil ? nil : Deck.Face("month " + month, YearGoals.name(month), monthPounds(month, goals))))
                        .zIndex(Deck.level)
                    }
                    .padding(.horizontal, Journal.margin).id("top")
                }
                .scrollBounceBehavior(.basedOnSize).padding(.horizontal, -Journal.margin)
            }
        }
    }

    private func monthPounds(_ month: String, _ goals: YearGoals?) -> String {
        goals?.checkpoint(on: YearGoals.day(in: month, today: today)).map { Self.pounds($0.pounds) + " lb" } ?? ""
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

    private var emptyYear: some View {
        JournalCard(fill: Journal.pillar(yearPillar)) { JournalTitle(text: "No \(Journal.pillarName(yearPillar)) goals yet") }
    }

    // MARK: Goals

    private var goals: [[String: Any]] { log.root["goals"] as? [[String: Any]] ?? [] }

    private var goalsPage: some View {
        let count = goals.count + 1
        return ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                ForEach(Array(goals.enumerated()), id: \.offset) { index, item in
                    row(item["name"] as? String ?? "Goal", GoalDraft.often(item["freq"] as? Int ?? 1),
                        dot: Journal.pillar(item["pillar"] as? String), index: index) { edit(index) }
                        .deckItem(index).zIndex(Double(count - index))
                }
                row("New goal", "", dot: nil, index: goals.count) { edit(nil) }.deckItem(goals.count)
            }
            .padding(.bottom, 14).padding(.horizontal, 16)
        }
        .scrollBounceBehavior(.basedOnSize).padding(.horizontal, -16)
    }

    private func row(_ name: String, _ value: String, dot: Color?, index: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let dot { Circle().fill(dot).frame(width: 10, height: 10) }
                Text(roomy: name).font(.journal28()).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                if value.isEmpty { Image(systemName: "plus").font(.system(size: 19, weight: .bold)).accessibilityHidden(true) }
                Text(value).font(.journal15()).foregroundStyle(Journal.dark).lineLimit(1).layoutPriority(1)
            }
            .foregroundStyle(Journal.ink)
            .padding(.horizontal, 20).frame(height: JournalStrip.height)
            .padding(.top, index == 0 ? 0 : JournalStrip.tuck)
            .background(JournalCardShape(fill: Journal.bone))
            .contentShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
        .padding(.top, index == 0 ? 0 : -JournalStrip.tuck)
    }

    private func edit(_ index: Int?) {
        goal = index.flatMap { goals.indices.contains($0) ? GoalDraft(goals[$0], index: $0) : nil } ?? GoalDraft()
        opened = goal
        confirmDelete = false
        toast = nil
        go(.goal)
        typing = index == nil
    }

    private var goalPage: some View {
        let strips: [JournalStrip] = typing || goal.index == nil ? [] : [
            JournalStrip(id: "goal later", name: "Save for later", value: waiting ? "Saved" : "") {
                toast = log.toggleSaved(opened.trimmed, pillar: opened.pillar, source: .goal(id: opened.id), minutes: opened.minutes)
            },
            JournalStrip(id: "goal delete", name: confirmDelete ? "Tap again to delete" : "Delete") {
                if confirmDelete, let index = goal.index {
                    change("goals", "Deleted") { root in
                        var entries = goals
                        if entries.indices.contains(index) { entries.remove(at: index) }
                        root["goals"] = entries
                    }
                    go(.goals)
                } else { confirmDelete = true }
            }
        ]
        return JournalStack(strips: strips) {
            JournalCard(fill: Journal.pillar(goal.pillar)) {
                VStack(alignment: .leading, spacing: 0) {
                    JournalField(text: $goal.name, prompt: "New goal", typing: $typing)
                    step(goal.freq == 7 ? "Every day" : goal.freq == 1 ? "Once a week" : "\(goal.freq) times a week", "times a week") {
                        goal.freq = min(7, max(1, goal.freq + ($0 ? 1 : -1)))
                    }
                    step(Journal.length(goal.minutes), "time") { goal.minutes = min(180, max(5, goal.minutes + ($0 ? 5 : -5))) }
                    HStack {
                        HStack(spacing: 0) { ForEach(["mind", "body", "soul"], id: \.self, content: kind) }.padding(.leading, -8)
                        Spacer(minLength: 0)
                        JournalCheck(label: goal.index == nil ? "Add" : "Save changes", enabled: !goal.trimmed.isEmpty, action: saveGoal)
                    }
                    .padding(.top, 14)
                }
            }
            .animation(.deck, value: goal.pillar)
        }
        .sensoryFeedback(.selection, trigger: goal)
    }

    private var waiting: Bool { log.isStacked(opened.trimmed, source: .goal(id: opened.id)) }

    private func step(_ text: String, _ label: String, change: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 0) {
            Text(roomy: text).font(.journal28()).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            ForEach([false, true], id: \.self) { more in
                Button { change(more) } label: {
                    Image(systemName: more ? "plus" : "minus").font(.system(size: 20, weight: .bold))
                        .frame(width: 48, height: 48).contentShape(Rectangle())
                }
                .buttonStyle(JournalPress()).buttonRepeatBehavior(.enabled).accessibilityLabel((more ? "More " : "Less ") + label)
            }
        }
        .frame(height: 54).padding(.trailing, -14)
        .overlay(alignment: .top) { Rectangle().fill(Journal.ink.opacity(0.22)).frame(height: 1) }
    }

    private func kind(_ name: String) -> some View {
        let on = goal.pillar == name
        return Button { goal.pillar = name } label: {
            PillarShape(name).fill(Journal.ink.opacity(on ? 1 : 0))
                .overlay(PillarShape(name).stroke(Journal.ink, style: StrokeStyle(lineWidth: 2.4, lineJoin: .round)))
                .frame(width: 34, height: 34).frame(width: 46, height: 60).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Journal.pillarName(name)).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func saveGoal() {
        guard !goal.trimmed.isEmpty else { return }
        let draft = goal
        change("goals", draft.index == nil ? "Added" : "Saved") { root in
            var entries = goals
            if let index = draft.index, entries.indices.contains(index) {
                entries[index] = draft.applied(to: entries[index])
            } else { entries.append(draft.applied(to: ["id": UUID().uuidString])) }
            root["goals"] = entries
        }
        go(.goals)
    }
}

/// A goal being added or edited.
private struct GoalDraft: Equatable {
    var index: Int?
    var id = ""
    var name = ""
    var pillar = "body"
    var freq = 3
    var minutes = 30

    init() {}

    init(_ item: [String: Any], index: Int) {
        self.index = index
        id = item["id"] as? String ?? ""
        name = item["name"] as? String ?? ""
        pillar = item["pillar"] as? String ?? "body"
        freq = min(7, max(1, item["freq"] as? Int ?? 3))
        minutes = min(180, max(5, item["len"] as? Int ?? 30))
    }

    var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    func applied(to item: [String: Any]) -> [String: Any] {
        item.merging(["name": trimmed, "pillar": pillar, "len": minutes, "freq": freq]) { $1 }
    }

    static func often(_ times: Int) -> String {
        times >= 7 ? "Every day" : times == 1 ? "Once a week" : "\(times) a week"
    }
}
