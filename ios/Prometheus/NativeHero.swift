import SwiftUI

struct NativeHeroView: View {
    let log: NativeLog
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var questName = ""
    @State private var reward = ""
    @State private var goalTarget: GoalTarget?
    @State private var panel: Panel?

    private struct GoalTarget: Identifiable {
        let id = UUID()
        let index: Int?
    }

    private enum Panel: String, Identifiable {
        case mind = "Mind", body = "Body", soul = "Soul", quest = "Weekly Hero Quest", goals = "Goals", settings = "Settings"
        var id: Self { self }
    }

    private var dates: [String] { BodyDate.week(BodyDate.today) }
    private var monday: String { dates[0] }
    private var quests: [String: [String: Any]] { log.root["hero"] as? [String: [String: Any]] ?? [:] }
    /// This week's Hero Quest; a new week gets a fresh one, rotating through the list (as on the web).
    private var quest: [String: Any] {
        if let saved = quests[monday] { return saved }
        let n = quests.count
        return ["name": TodayFormat.heroQuests[n % TodayFormat.heroQuests.count],
                "spoil": TodayFormat.heroSpoils[n % TodayFormat.heroSpoils.count],
                "done": Array(repeating: false, count: 7), "swaps": 0]
    }
    /// The week counts as started once its quest is saved. Then 1 free swap, no more.
    private var questStarted: Bool { quests[monday] != nil }
    private var canSwap: Bool { !questStarted || (quest["swaps"] as? Int ?? 0) < 1 }

    private func pickQuest(_ name: String) {
        let current = quest["name"] as? String ?? ""
        let started = questStarted
        updateQuest { q in
            if started && name != current { q["swaps"] = (q["swaps"] as? Int ?? 0) + 1 }
            q["name"] = name
        }
        questName = name
    }
    private var goals: [[String: Any]] { log.root["goals"] as? [[String: Any]] ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.block) {
            HStack {
                Text("HERO").font(.prometheusTitle).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Goals") { panel = .goals }
                    .buttonStyle(PrometheusPill(fill: Palette.paper, ink: Palette.ink))
                Button("Settings", systemImage: "gearshape") { panel = .settings }
                    .labelStyle(.iconOnly).buttonStyle(PrometheusPill(fill: Palette.paper, ink: Palette.ink))
            }
            dashboard
        }
        .sheet(item: $panel) { selected in
            Group {
                switch selected {
                case .quest: questEditor
                case .goals: goalsPanel
                case .settings:
                    PSheet(kicker: "Hero", title: "Settings") {
                        RemindersSettings(log: log)
                        HealthSettings(log: log)
                        FoodSettings()
                        StakesSettings(log: log)
                        BackupView(onImport: log.reload)
                    }
                case .mind, .body, .soul: detail(selected)
                }
            }
            .sheet(item: $goalTarget) { target in
                GoalEditor(log: log, goal: target.index) { goalTarget = nil }
            }
        }
    }

    private var questEditor: some View {
        let saved = quest["done"] as? [Bool] ?? []
        let hasQuest = !(quest["name"] as? String ?? "").isEmpty
        return PSheet(kicker: "This week", title: "Hero quest") {
            Text("One hard thing, every day this week. Win all seven to earn the spoil.")
                .font(.prometheusSmall).foregroundStyle(Palette.muted)
            Text((quest["name"] as? String ?? "").uppercased()).font(.prometheusHeading)
            PSectionLabel(text: "Spoil")
            PFlow(spacing: 6) {
                ForEach(Array(Set([quest["spoil"] as? String ?? ""] + TodayFormat.heroSpoils)).filter { !$0.isEmpty }.sorted(), id: \.self) { spoil in
                    PPill(title: spoil, on: (quest["spoil"] as? String) == spoil, color: Palette.ember) {
                        updateQuest { $0["spoil"] = spoil }
                        reward = spoil
                    }
                }
            }
            PSectionLabel(text: canSwap ? (questStarted ? "1 free swap left" : "Pick this week") : "Swap used this week")
            if canSwap {
                ForEach(TodayFormat.heroQuests.filter { $0 != quest["name"] as? String }, id: \.self) { option in
                    PRow(title: option, divided: true, titleFont: .prometheusBodyBold) {
                        PRoundAction(label: "Pick \(option)", systemImage: "chevron.right") { pickQuest(option) }
                    }
                }
                PField(label: "Your own", text: $questName, prompt: "Type your own quest")
            }
            PSectionLabel(text: "Days", trailing: "\(saved.prefix(7).filter { $0 }.count) of 7")
            HStack(spacing: 5) {
                ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { index, letter in
                    let done = saved.indices.contains(index) && saved[index]
                    Button {
                        updateQuest { entry in
                            var states = Array((entry["done"] as? [Bool] ?? []).prefix(7))
                            while states.count < 7 { states.append(false) }
                            states[index].toggle()
                            entry["done"] = states
                        }
                    } label: {
                        Text(letter).font(.prometheusLabel)
                            .foregroundStyle(done ? .white : Palette.ink)
                            .frame(maxWidth: .infinity).frame(height: 44)
                            .background(done ? Palette.ember : Palette.bone, in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain).accessibilityAddTraits(done ? .isSelected : [])
                        .disabled(!hasQuest || dates[index] > BodyDate.today)
                        .opacity(dates[index] > BodyDate.today ? 0.45 : 1)
                }
            }
        } footer: {
            PPrimaryButton(title: "Done") {
                let own = questName.trimmingCharacters(in: .whitespaces)
                if canSwap, !own.isEmpty, own != quest["name"] as? String { pickQuest(own) }
                else if !questStarted { updateQuest { _ in } }
                panel = nil
            }
        }
        .onAppear {
            questName = ""
            reward = quest["spoil"] as? String ?? ""
        }
    }

    private var goalsPanel: some View {
        PSheet(kicker: "Long-term", title: "Goals") {
            Text("Offered first in any free slot they fit.").font(.prometheusSmall).foregroundStyle(Palette.muted)
            ForEach(Array(goals.enumerated()), id: \.offset) { _, item in
                let minutes = item["len"] as? Int ?? 30
                let frequency = item["freq"] as? Int ?? 1
                Button { edit(item) } label: {
                    PRow(title: item["name"] as? String ?? "Goal",
                         meta: TodayFormat.length(minutes) + " · " + (frequency >= 7 ? "Daily" : "\(frequency)×/wk")) {
                        PRoundAction(label: "Plan \(item["name"] as? String ?? "goal") today", systemImage: "plus") { planGoal(item) }
                    }
                }.buttonStyle(.plain)
            }
            Button { edit(nil) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("New goal").font(.prometheusSmallBold)
                        Text("Name, length, how often").font(.prometheusCaption).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    Image(systemName: "plus").frame(width: 32, height: 32)
                        .overlay(Circle().strokeBorder(Palette.ink, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                        .frame(width: 44, height: 44)
                }
                .padding(.leading, 14).padding(.trailing, 6).frame(minHeight: 56)
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.stone, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }

    private func scores(for dates: [String]) -> (mind: Double, body: Double, soul: Double, hero: Double) {
        let blocks = dates.flatMap { log.blocks($0) }.filter { $0["done"] as? Bool == true }
        let areas = HabitCatalog.current?.cats.flatMap(\.areas) ?? []
        let mind = areas.reduce(0.0) { sum, area in
            let count = blocks.filter { $0["area"] as? String == area.n }.count
            return sum + min(1, Double(count) / Double(area.goal))
        } / Double(max(1, areas.count))
        let soul = log.soulScore(dates)
        let lifts = min(1, Double(log.liftDays(in: dates)) / Double(log.liftingTarget))
        let weights = log.root["weights"] as? [String: Double] ?? [:]
        let logged = dates.filter { weights[$0] != nil }.count + dates.filter { !(log.food[$0] ?? []).isEmpty }.count
        let body = 0.7 * lifts + 0.3 * min(1, Double(logged) / 12)
        let hero = Double((quests[dates[0]]?["done"] as? [Bool] ?? []).prefix(7).filter { $0 }.count) / 7
        return (mind, body, soul, hero)
    }

    private var dashboard: some View {
        let scores = scores(for: dates)
        let prior = self.scores(for: dates.map { BodyDate.add($0, days: -7) })
        let overall = (scores.mind + scores.body + scores.soul + scores.hero) / 4
        let before = (prior.mind + prior.body + prior.soul + prior.hero) / 4
        let delta = Int(((overall - before) * 100).rounded())
        return VStack(alignment: .leading, spacing: Spacing.block) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Spacing.block), GridItem(.flexible())], spacing: Spacing.block) {
                scoreTile("Mind", fraction: scores.mind, color: Palette.pillar("mind"), panel: .mind)
                scoreTile("Body", fraction: scores.body, color: Palette.ember, panel: .body)
                scoreTile("Soul", fraction: scores.soul, color: Palette.pillar("soul"), panel: .soul)
                scoreTile("Hero", fraction: scores.hero, color: Color(hex: "#13A06F"), panel: .quest)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 10) {
                    Text("\(Int((overall * 100).rounded()))")
                        .font(.prometheusStat(52)).monospacedDigit()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("OVERALL").font(.prometheusLabel).tracking(0.9).foregroundStyle(Palette.stone)
                        Text("\(delta >= 0 ? "+" : "")\(delta)% VS LAST WEEK")
                            .font(.prometheusLabel).tracking(0.6).foregroundStyle(delta < 0 ? Palette.ember : Color(red: 0.35, green: 0.82, blue: 0.62))
                    }.padding(.top, 5)
                    Spacer()
                }
                flame(overall).padding(.vertical, Spacing.text)
            }
            .bleedCard()
            .foregroundStyle(.white)
        }
    }

    private func scoreTile(_ name: String, fraction: Double, color: Color, panel: Panel) -> some View {
        let value = min(1, max(0, fraction))
        let badge = panel == .quest ? "\(Int((fraction * 7).rounded()))/7" : value.formatted(.percent.precision(.fractionLength(0)))
        return Button { self.panel = panel } label: {
            ZStack(alignment: .bottomLeading) {
                Palette.ink
                GeometryReader { geometry in
                    color.frame(height: geometry.size.height * value)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                Text(name.uppercased()).font(.prometheusHeading)
                    .foregroundStyle(.white).padding(12)
                    .shadow(color: .black.opacity(value < 0.35 ? 0 : 0.12), radius: 1, y: 1)
            }
            .overlay(alignment: .topTrailing) {
                Text(badge).font(.prometheusLabel).monospacedDigit()
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(.white, in: Capsule())
                    .padding(9)
            }
            .frame(height: 104)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .animation(.easeOut(duration: 0.5), value: value)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name), \(badge)")
    }

    /// Fills the space left in the Overall card (it stops above the tab bar); a fuller week, a taller flame.
    private func flame(_ overall: Double) -> some View {
        GeometryReader { space in
            let height = min(space.size.height, 420) * (0.75 + 0.25 * min(1, max(0, overall)))
            let width = height * 432 / 528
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

    private func detail(_ selected: Panel) -> some View {
        let current = scores(for: dates)
        let prior = scores(for: dates.map { BodyDate.add($0, days: -7) })
        let value = selected == .mind ? current.mind : selected == .body ? current.body : current.soul
        let before = selected == .mind ? prior.mind : selected == .body ? prior.body : prior.soul
        let delta = Int(((value - before) * 100).rounded())
        return PSheet(kicker: "This week", title: selected.rawValue, detents: [.medium, .large]) {
            PStat(value: value.formatted(.percent.precision(.fractionLength(0))), label: selected.rawValue + " score",
                  delta: "\(delta >= 0 ? "↑" : "↓")\(abs(delta))% vs last week",
                  deltaColor: delta >= 0 ? Color(hex: "#13A06F") : Palette.ember, size: 56)
            VStack(spacing: 2) {
                switch selected {
                case .mind:
                    let blocks = dates.flatMap { log.blocks($0) }
                    ForEach(HabitCatalog.current?.cats.flatMap(\.areas) ?? [], id: \.n) { area in
                        let done = blocks.filter { $0["area"] as? String == area.n && $0["done"] as? Bool == true }.count
                        PValueRow(label: area.n, value: "\(done)/\(area.goal)")
                    }
                case .body:
                    PValueRow(label: "Lifting days", value: "\(log.liftDays(in: dates))/\(log.liftingTarget)")
                    PValueRow(label: "Food logs", value: dates.filter { !(log.food[$0] ?? []).isEmpty }.count.formatted())
                case .soul:
                    ForEach(HabitCatalog.current?.quests.keys.sorted() ?? [], id: \.self) { trait in
                        let count = dates.flatMap { log.blocks($0) }.filter { $0["trait"] as? String == trait && $0["done"] as? Bool == true }.count
                        PValueRow(label: trait, value: count.formatted())
                    }
                default: EmptyView()
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Palette.bone, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func updateQuest(_ change: (inout [String: Any]) -> Void) {
        log.update { root in
            var entries = quests
            var next = quest
            change(&next)
            entries[monday] = next
            root["hero"] = entries
        }
    }

    private func edit(_ goal: [String: Any]?) {
        goalTarget = GoalTarget(index: goal.map { item in goals.firstIndex { ($0 as NSDictionary) == (item as NSDictionary) } ?? -1 })
    }

    private func planGoal(_ item: [String: Any]) {
        guard let name = item["name"] as? String, let id = item["id"] as? String else { return }
        log.addHabit(name: name, pillar: item["pillar"] as? String ?? "body", minutes: item["len"] as? Int ?? 30,
                     tag: "goalId", value: id, done: false)
    }
}


/// New or edited long-term goal. Owns its own fields so the nested sheet always shows the goal it opened with.
private struct GoalEditor: View {
    let log: NativeLog
    let index: Int?
    let done: () -> Void
    @State private var name: String
    @State private var pillar: String
    @State private var frequency: Int
    @State private var minutes: Int

    init(log: NativeLog, goal index: Int?, done: @escaping () -> Void) {
        self.log = log
        self.done = done
        let goals = log.root["goals"] as? [[String: Any]] ?? []
        let item = index.flatMap { goals.indices.contains($0) ? goals[$0] : nil }
        self.index = item == nil ? nil : index
        _name = State(initialValue: item?["name"] as? String ?? "")
        _pillar = State(initialValue: item?["pillar"] as? String ?? "body")
        _frequency = State(initialValue: min(7, max(1, item?["freq"] as? Int ?? 3)))
        _minutes = State(initialValue: min(180, max(5, item?["len"] as? Int ?? 30)))
    }

    private var goals: [[String: Any]] { log.root["goals"] as? [[String: Any]] ?? [] }

    var body: some View {
        PSheet(kicker: "Long-term goal", title: index == nil ? "New goal" : "Edit goal") {
            PField(label: "Goal", text: $name, prompt: "Learn Chinese")
            PSectionLabel(text: "Pillar")
            HStack(spacing: 6) {
                ForEach(["mind", "body", "soul"], id: \.self) { option in
                    Button { pillar = option } label: {
                        Text(option.capitalized).font(.prometheusSmallBold)
                            .foregroundStyle(pillar == option ? (option == "soul" ? Palette.ink : .white) : Palette.ink)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(pillar == option ? Palette.pillar(option) : Palette.bone, in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain).accessibilityAddTraits(pillar == option ? .isSelected : [])
                }
            }
            PStepper(label: "Times per week", value: $frequency, range: 1...7, unit: frequency == 7 ? "daily" : "×")
            PStepper(label: "Each session", value: $minutes, range: 5...180, step: 5, unit: "min")
            if let index {
                Button("Remove goal", role: .destructive) {
                    if log.update({ root in
                        var entries = goals
                        if entries.indices.contains(index) { entries.remove(at: index) }
                        root["goals"] = entries
                    }) { done() }
                }
                .font(.prometheusSmallBold).foregroundStyle(Palette.ember)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
        } footer: {
            PPrimaryButton(title: "Save goal", enabled: !name.trimmingCharacters(in: .whitespaces).isEmpty) {
                let title = name.trimmingCharacters(in: .whitespaces)
                guard !title.isEmpty else { return }
                if log.update({ root in
                    var entries = goals
                    var record = index.flatMap { entries.indices.contains($0) ? entries[$0] : nil } ?? ["id": UUID().uuidString]
                    record["name"] = title
                    record["pillar"] = pillar
                    record["len"] = minutes
                    record["freq"] = frequency
                    if let index, entries.indices.contains(index) { entries[index] = record } else { entries.append(record) }
                    root["goals"] = entries
                }) { done() }
            }
        }
    }
}
