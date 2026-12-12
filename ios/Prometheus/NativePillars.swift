import SwiftUI

private struct ActivitySheet: View {
    @Environment(\.dismiss) private var dismiss
    let log: NativeLog
    let name: String
    let pillar: String
    let templates: [(String, Int)]
    @State private var custom = ""

    private var key: String { pillar == "mind" ? "myTasks" : "myQuests" }
    private var tag: String { pillar == "mind" ? "area" : "trait" }
    private var items: [(String, Int)] {
        templates + ((log.root[key] as? [String: [String]])?[name] ?? []).map { ($0, 15) }
    }

    var body: some View {
        let category = HabitCatalog.current?.cats.first { $0.areas.contains { $0.n == name } }
        return PSheet(kicker: category?.n ?? "Soul quest", title: name, detents: [.fraction(0.7), .large]) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    PRow(title: item.0, meta: TodayFormat.length(item.1), divided: true) {
                        if pillar != "mind" {
                            PRoundAction(label: "Complete \(item.0)", systemImage: "checkmark",
                                         fill: Palette.stone, ink: Palette.ink) { complete(item) }
                        }
                        StackAddButton(label: item.0) { addToStack(item.0, minutes: item.1) }
                    }
                }
                HStack {
                    TextField("Add your own", text: $custom)
                        .onSubmit(saveCustom)
                    PRoundAction(label: "Add", systemImage: "plus", fill: .clear, ink: Palette.ink, action: saveCustom)
                        .overlay(Circle().strokeBorder(Palette.ink, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(width: 32, height: 32))
                        .disabled(custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .font(.prometheusSmall).frame(minHeight: 64)
                .overlay(alignment: .top) { Rectangle().fill(Palette.stone).frame(height: 1) }
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.stone).frame(height: 1) }
                .padding(.bottom, 24)
            }
        }
        .stackToast()
    }

    private func addToStack(_ task: String, minutes: Int) {
        log.addToStack(task, pillar: pillar,
                       source: pillar == "mind" ? .mind(area: name) : .soul(trait: name), minutes: minutes)
    }

    private func saveCustom() {
        let nameText = custom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !nameText.isEmpty else { return }
        if log.update({ root in
            var values = root[key] as? [String: [String]] ?? [:]
            if !(values[name] ?? []).contains(nameText) { values[name, default: []].append(nameText) }
            root[key] = values
        }) {
            custom = ""
            addToStack(nameText, minutes: 15)
        }
    }

    private func complete(_ item: (String, Int)) {
        let today = BodyDate.today
        if let index = log.blocks(today).firstIndex(where: {
            $0["name"] as? String == item.0 && $0[tag] as? String == name
        }) {
            log.updateBlocks(today) { blocks in
                blocks[index]["done"] = true
                blocks[index]["doneAt"] = NativeTraining.now
            }
        } else {
            log.addHabit(name: item.0, pillar: pillar, minutes: item.1, tag: tag, value: name, done: true)
        }
    }
}

struct NativeMindView: View {
    let log: NativeLog
    @State private var area: String?
    @State private var checkIn = false
    @State private var journaling = false

    var body: some View {
        let today = BodyDate.today
        let currentWeek = BodyDate.week(today)
        let blocks = currentWeek.flatMap { log.blocks($0) }
        let todayMind = log.blocks(today).filter { $0["pillar"] as? String == "mind" && $0["done"] as? Bool != true }
        let areas = (HabitCatalog.current?.cats ?? []).flatMap { category in
            category.areas.map { area in
                let count = blocks.filter { $0["area"] as? String == area.n && $0["done"] as? Bool == true }.count
                return WheelItem(name: area.n, color: Color(hex: category.color), count: count, goal: area.goal,
                                 planned: todayMind.contains { $0["area"] as? String == area.n })
            }
        }
        VStack(alignment: .leading, spacing: Spacing.block) {
            HStack(alignment: .lastTextBaseline) {
                Text("MIND").font(.prometheusTitle).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(areas.filter { $0.count > 0 }.count) OF \(areas.count) LIT THIS WEEK")
                    .font(.prometheusLabel).kerning(1.2).foregroundStyle(Palette.muted)
            }
            MindQuoteCard(quote: MindDaily.quote(for: today), dayLabel: Self.weekday(today))
            ZStack {
                MindWheel(areas: areas) { area = $0 }
                // The hub keeps its share of the wheel as the wheel shrinks to fit the screen.
                GeometryReader { space in
                    MindHub(next: nextTask(todayMind), size: min(92, min(space.size.width, space.size.height) * 0.38)) { id in complete(id) }
                        .frame(width: space.size.width, height: space.size.height)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 282, maxHeight: 282)
            .frame(maxWidth: .infinity)
            .layoutPriority(-1) // the wheel gives way so the screen never scrolls
            MindDailyCard(entry: MindDaily.entry(for: today))
            HStack(spacing: Spacing.block) {
                MindCheckInRow { checkIn = true }
                MindJournalButton { journaling = true }
            }
        }
        .sheet(isPresented: $journaling) { JournalSheet(log: log, day: today) }
        .sheet(isPresented: Binding(get: { area != nil }, set: { if !$0 { area = nil } })) {
            if let area {
                let templates = (HabitCatalog.current?.tasks[area] ?? []).map { ($0.name, $0.minutes) }
                ActivitySheet(log: log, name: area, pillar: "mind", templates: templates)
            }
        }
        .fullScreenCover(isPresented: $checkIn) { EmotionCheckIn(log: log) }
    }

    /// The next open Mind block: the first still running or ahead, then any unscheduled one, then the earliest missed.
    private func nextTask(_ open: [[String: Any]]) -> [String: Any]? {
        let now = BodyDate.minutes(Date())
        let timed = open.filter { $0["start"] is Int }.sorted { ($0["start"] as? Int ?? 0) < ($1["start"] as? Int ?? 0) }
        return timed.first { ($0["start"] as? Int ?? 0) + ($0["len"] as? Int ?? 30) > now }
            ?? open.first { !($0["start"] is Int) } ?? timed.first
    }

    private func complete(_ id: String) {
        withAnimation(.spring(duration: 0.8, bounce: 0.25)) {
            _ = log.updateBlocks(BodyDate.today) { blocks in
                guard let match = blocks.firstIndex(where: { $0["id"] as? String == id }) else { return }
                blocks[match]["done"] = true
                blocks[match]["doneAt"] = NativeTraining.now
            }
        }
    }

    private static func weekday(_ key: String) -> String {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return "" }
        return date.formatted(.dateTime.weekday(.abbreviated))
    }
}

/// The wheel's hub: the next Mind task on today's plan. Tap to check it off.
private struct MindHub: View {
    let next: [String: Any]?
    var size: CGFloat = 92
    let done: (String) -> Void

    var body: some View {
        let name = next?["name"] as? String
        let id = next?["id"] as? String
        Button { if let id { done(id) } } label: {
            VStack(spacing: 3) {
                Text(name == nil ? "ALL CLEAR" : "NEXT").font(Archivo.font(TypeScale.small, weight: 800, relativeTo: .caption2)).kerning(1).lineLimit(1)
                    .foregroundStyle(Palette.sky)
                Text(name ?? "Tap a wedge").font(Archivo.font(TypeScale.small, weight: 800, relativeTo: .caption1))
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.4)
                if let next {
                    Text(TodayFormat.length(next["len"] as? Int ?? 30))
                        .font(Archivo.font(TypeScale.small, relativeTo: .caption2)).foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1).minimumScaleFactor(0.4)
                }
            }
            .foregroundStyle(.white).padding(8)
            .minimumScaleFactor(0.5)
            .frame(width: size, height: size)
            .background(Palette.ink, in: Circle())
            .overlay(Circle().strokeBorder(Palette.bone, lineWidth: 5).padding(-5))
            .contentTransition(.opacity)
            .animation(.easeInOut(duration: 0.3), value: id)
        }
        .buttonStyle(.plain)
        .disabled(id == nil)
        .accessibilityLabel(name.map { "Next: \($0). Double tap to mark done" } ?? "Nothing left on today's plan")
    }
}

/// Check-in entry point: a slim pill with a mood-color ring around a black plus.
private struct MindCheckInRow: View {
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Circle()
                    .strokeBorder(AngularGradient(colors: [Palette.ember, Color(hex: "#FFB000"), Color(hex: "#13A06F"),
                                                           Color(hex: "#2F5BEA"), Palette.ember], center: .center), lineWidth: 5)
                    .frame(width: 36, height: 36)
                    .overlay(Image(systemName: "plus").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 26, height: 26).background(Palette.ink, in: Circle()))
                Text("Check in").font(.prometheusBodyBold).foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
            }
            .padding(.leading, 8).padding(.trailing, 12).padding(.vertical, 8)
            .background(Palette.paper, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Check in")
    }
}

/// Journal entry point: the ink twin of the check-in pill.
private struct MindJournalButton: View {
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Image(systemName: "pencil").font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.ink)
                    .frame(width: 36, height: 36).background(.white, in: Circle())
                Text("Journal").font(.prometheusBodyBold).foregroundStyle(.white)
                Spacer(minLength: 0)
            }
            .padding(.leading, 8).padding(.trailing, 12).padding(.vertical, 8)
            .background(Palette.ink, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Journal")
    }
}

/// Today's journal page: free text, saved per day under days[day]["journal"].
struct JournalSheet: View {
    @Environment(\.dismiss) private var dismiss
    let log: NativeLog
    let day: String
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        PSheet(kicker: TodayFormat.headDate(day), title: "Journal") {
            TextEditor(text: $text)
                .font(.prometheusBody)
                .scrollContentBackground(.hidden)
                .focused($focused)
                .frame(minHeight: 320)
                .padding(12)
                .background(Palette.bone, in: RoundedRectangle(cornerRadius: 14))
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("What's on your mind?").font(.prometheusBody).foregroundStyle(Palette.muted)
                            .padding(.horizontal, 17).padding(.vertical, 20).allowsHitTesting(false)
                    }
                }
        } footer: {
            PPrimaryButton(title: "Save") {
                let entry = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if log.updateDay(day, { $0["journal"] = entry.isEmpty ? nil : entry }) { dismiss() }
            }
        }
        .onAppear {
            text = log.dayMap[day]?["journal"] as? String ?? ""
            focused = true
        }
    }
}

private struct EmotionCheckIn: View {
    @Environment(\.dismiss) private var dismiss
    let log: NativeLog
    @State private var corner: HabitCatalog.Corner?
    @State private var word: String?
    @State private var stress = 3
    @State private var drive = 3
    @State private var addedQuest: (name: String, reason: String)?

    /// Stress 4–5, Drive 1 or Drive 5 puts a short Emotion quest on today (as on the web).
    private func emotionQuest() -> (name: String, reason: String)? {
        let area = stress >= 4 ? "Stress" : drive == 1 ? "Drive" : drive == 5 ? "Stability" : nil
        guard let area, let all = HabitCatalog.current?.tasks[area], !all.isEmpty else { return nil }
        let onToday = Set(log.blocks(BodyDate.today).compactMap { $0["name"] as? String })
        let pool = all.filter { $0.minutes <= 15 && !onToday.contains($0.name) }
        guard let task = (pool.isEmpty ? all : pool).randomElement() else { return nil }
        log.addHabit(name: task.name, pillar: "mind", minutes: task.minutes, tag: "area", value: area, done: false)
        let reason = stress >= 4 ? "stress is high" : drive == 1 ? "drive is low" : "drive is maxed out"
        return (task.name, reason)
    }

    var body: some View {
        let entries = log.root["checkins"] as? [[String: Any]] ?? []
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    if let corner, addedQuest == nil {
                        Button(corner.n, systemImage: "chevron.left") { self.corner = nil; word = nil }
                            .font(.prometheusSmallBold).buttonStyle(.plain)
                    } else {
                        Text("CHECK-IN · " + TodayFormat.time(BodyDate.minutes(Date())))
                            .font(.prometheusLabel).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    Button("Close", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly).buttonStyle(.plain).frame(width: 44, height: 44)
                }
                if let addedQuest {
                    Text("ADDED TO TODAY").font(.prometheusLabel).foregroundStyle(Palette.muted)
                    Text(addedQuest.name.uppercased()).font(.prometheusTitle).accessibilityAddTraits(.isHeader)
                    Text("A short Emotion quest, because \(addedQuest.reason). It counts as Mind.")
                        .font(.prometheusBody).foregroundStyle(Palette.muted)
                    PPrimaryButton(title: "OK") { dismiss() }
                } else if let corner {
                    Text("PICK THE WORD").font(.prometheusTitle).accessibilityAddTraits(.isHeader)
                    let counts = entries.reduce(into: [String: Int]()) { result, entry in
                        if let value = entry["word"] as? String { result[value, default: 0] += 1 }
                    }
                    let ordered = corner.words.enumerated().sorted {
                        let first = counts[$0.element, default: 0], second = counts[$1.element, default: 0]
                        return first == second ? $0.offset < $1.offset : first > second
                    }.map(\.element)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(ordered, id: \.self) { choice in
                            Button { word = choice } label: {
                                Text(choice).font(.prometheusBodySemibold)
                                    .lineLimit(1).minimumScaleFactor(0.60)
                                    .padding(.horizontal, 3).frame(maxWidth: .infinity, minHeight: 44)
                                    .foregroundStyle(word == choice || corner.n == "Spent" ? .white : Palette.ink)
                                    .background(word == choice ? Palette.ink : Color(hex: corner.color), in: RoundedRectangle(cornerRadius: 10))
                            }.buttonStyle(.plain)
                                .accessibilityAddTraits(word == choice ? .isSelected : [])
                        }
                    }
                    Text("Most-used words come first").font(.prometheusCaption).foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity)
                    PChips(label: "Stress", value: $stress, low: "Calm", high: "Maxed")
                    PChips(label: "Drive", value: $drive, low: "Flat", high: "Fired up")
                    Button {
                        guard let word else { return }
                        if log.update({ root in
                            var checkins = root["checkins"] as? [[String: Any]] ?? []
                            checkins.append(["ts": NativeTraining.now, "day": BodyDate.today,
                                             "corner": corner.n, "word": word, "stress": stress, "drive": drive])
                            root["checkins"] = checkins
                        }) {
                            if let quest = emotionQuest() { addedQuest = quest } else { dismiss() }
                        }
                    } label: {
                        Text("Save check-in").frame(maxWidth: .infinity)
                    }.buttonStyle(PrometheusPill()).disabled(word == nil).opacity(word == nil ? 0.5 : 1)
                } else {
                    Text("HOW ARE YOU FEELING?")
                        .font(Archivo.display(44))
                        .accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                        ForEach(HabitCatalog.current?.corners ?? [], id: \.n) { item in
                            Button { corner = item } label: {
                                Text(item.n).font(.prometheusHeading)
                                    .foregroundStyle(.white)
                                    .padding(14)
                                    .frame(maxWidth: .infinity, minHeight: 150, alignment: .bottomLeading)
                                    .background(Color(hex: item.color), in: RoundedRectangle(cornerRadius: 22))
                            }.buttonStyle(.plain)
                        }
                    }
                    HStack {
                        Text("← Unpleasant")
                        Spacer()
                        Text("Pleasant →")
                    }.font(.prometheusLabel).foregroundStyle(Palette.muted)
                    if let latest = entries.last?["corner"] as? String {
                        Text("Last check-in · " + latest).font(.prometheusCaption).foregroundStyle(Palette.muted)
                            .frame(maxWidth: .infinity).padding(.top, 14)
                    }
                }
            }.padding(16)
        }.background(Palette.bone.ignoresSafeArea()).foregroundStyle(Palette.ink)
    }
}

struct NativeSoulView: View {
    let log: NativeLog
    @State private var trait: String?
    @State private var triangle = false
    @State private var skippedQuests: Set<String> = []

    var body: some View {
        let traits = ["Order", "Purpose", "Blessing others", "Discipline", "Courage", "Decisive action",
                      "Learning", "Self-awareness", "Mastery", "Connection", "Presence", "Creativity"]
        let date = BodyDate.today
        let recent = (0..<30).flatMap { log.blocks(BodyDate.add(date, days: -$0)) }
        let planned = log.blocks(date).filter { $0["pillar"] as? String == "soul" }
        VStack(alignment: .leading, spacing: Spacing.block) {
            Text("SOUL").font(.prometheusTitle).accessibilityAddTraits(.isHeader)
            let counts = traits.map { name in recent.filter { $0["trait"] as? String == name && $0["done"] as? Bool == true }.count }
            if let quest = planned.first(where: { quest in
                guard let id = quest["id"] as? String else { return false }
                return quest["done"] as? Bool != true && !skippedQuests.contains(id)
            }), let id = quest["id"] as? String {
                questCard(title: "Today’s quest · " + (quest["trait"] as? String ?? "Soul"),
                          name: quest["name"] as? String ?? "Quest", done: {
                    log.updateBlocks(date) { blocks in
                        guard let match = blocks.firstIndex(where: { $0["id"] as? String == id }) else { return }
                        blocks[match]["done"] = true
                        blocks[match]["doneAt"] = NativeTraining.now
                    }
                }, skip: { skippedQuests.insert(id) })
            } else if planned.isEmpty,
                      let name = log.weakestTrait(date, excluding: skippedQuests),
                      let suggestion = log.questRotation(name).first {
                let minutes = ["S": 15, "M": 30, "L": 60][suggestion.size] ?? 30
                questCard(title: "Today’s quest · " + name, name: suggestion.text, done: {
                    log.addHabit(name: suggestion.text, pillar: "soul", minutes: minutes,
                                 tag: "trait", value: name, done: true)
                }, skip: { skippedQuests.insert(name) }, stack: {
                    log.addToStack(suggestion.text, pillar: "soul", source: .soul(trait: name), minutes: minutes)
                })
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("TODAY’S QUESTS").font(.prometheusLabel).foregroundStyle(Color(hex: "#FFB000"))
                    Text(!planned.isEmpty && planned.allSatisfy { $0["done"] as? Bool == true }
                         ? "All done. The fire’s fed." : "Nothing else on today.").font(.prometheusTitle)
                }.prometheusCard(fill: Palette.ink).foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(Int((log.soulScore(BodyDate.week(date)) * 100).rounded()))").font(.prometheusStat(56))
                            .contentTransition(.numericText())
                        VStack(alignment: .leading, spacing: 0) {
                            Text("%").font(.prometheusStat(20))
                            Text("SOUL").font(.prometheusLabel).tracking(0.9).foregroundStyle(Palette.stone)
                        }
                    }.foregroundStyle(.white).accessibilityElement(children: .combine)
                    Spacer()
                    Button("Triangle", systemImage: "triangle") { triangle = true }
                        .buttonStyle(PrometheusPill(fill: Palette.charcoal))
                }
                Spacer(minLength: Spacing.text)
                SoulSky(names: traits, selected: Set(log.dayMap[date]?["triangle"] as? [String] ?? []), counts: counts) {
                    trait = $0
                }
                .frame(maxWidth: 380).frame(maxWidth: .infinity)
                Spacer(minLength: Spacing.text)
            }
            .bleedCard()
        }
        .sheet(isPresented: Binding(get: { trait != nil }, set: { if !$0 { trait = nil } })) {
            if let trait {
                let quests = log.questRotation(trait).map { ($0.text, ["S": 15, "M": 30, "L": 60][$0.size] ?? 30) }
                ActivitySheet(log: log, name: trait, pillar: "soul", templates: quests)
            }
        }
        .sheet(isPresented: $triangle) { CloseDayView(log: log, triangleOnly: true) }
    }
    private func questCard(title: String, name: String, done: @escaping () -> Void, skip: @escaping () -> Void,
                           stack: (() -> Void)? = nil) -> some View {
        VStack(alignment: .leading, spacing: Spacing.text) {
            Text(title.uppercased()).font(.prometheusLabel)
            HStack(spacing: Spacing.text) {
                Text(name).font(.prometheusHeading)
                    .lineLimit(3).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let stack { StackAddButton(label: name, action: stack) }
                PRoundAction(label: "Done", systemImage: PRoundAction.done, action: done)
                PRoundAction(label: "Skip", systemImage: PRoundAction.skip, action: skip)
            }
        }.prometheusCard(fill: Color(hex: "#FFB000"))
    }

}

struct CloseDayView: View {
    @Environment(\.dismiss) private var dismiss
    let log: NativeLog
    var triangleOnly = false
    @State private var rating = 3
    @State private var traits: Set<String> = []
    @State private var stage = 1
    @State private var reflection = ""

    private var onTriangle: Bool { triangleOnly || stage == 2 }
    private var fill: Color { stage == 1 && !triangleOnly ? Color(hex: "#2F5BEA") : Palette.ink }
    private let ink: Color = .white
    private let traitsInOrder = ["Order", "Purpose", "Blessing others", "Discipline", "Courage", "Decisive action",
                                 "Learning", "Self-awareness", "Mastery", "Connection", "Presence", "Creativity"]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if stage <= 2 || triangleOnly {
                HStack {
                    Text(triangleOnly ? "SOUL CHECK-IN" : "CLOSE THE DAY · \(stage) OF 3").font(.prometheusLabel)
                    Spacer()
                    PCloseButton(ink: .white) { dismiss() }
                }
            }
            if onTriangle { triangle }
            else if stage == 1 { evening }
            else if stage == 3 {
                // Step 3 is the Plan tomorrow screen; its Lock it in also saves the rating and triangle.
                PlanTomorrowView(log: log, closing: true, onBack: { stage = 2 },
                                 beforeSave: { root in closeFields(&root) }, onLocked: { stage = 6 })
            }
            else { sleepWell }
        }
        .padding(16).foregroundStyle(ink).tint(ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(fill.ignoresSafeArea())
        .preferredColorScheme(ink == .white ? .dark : .light)
        .animation(.smooth(duration: 0.25), value: stage)
        .onAppear {
            let day = log.dayMap[BodyDate.today]
            rating = min(5, max(1, day?["rating"] as? Int ?? 3))
            traits = Set(day?["triangle"] as? [String] ?? [])
            reflection = day?["reflection"] as? String ?? ""
        }
    }

    /// The trait lived least over the last 30 days; the soul prompt asks about it.
    private var weakestTrait: String {
        let recent = (0..<30).flatMap { log.blocks(BodyDate.add(BodyDate.today, days: -$0)) }
        let counts = traitsInOrder.map { name in
            recent.filter { $0["trait"] as? String == name && $0["done"] as? Bool == true }.count
              + (0..<30).filter { (log.dayMap[BodyDate.add(BodyDate.today, days: -$0)]?["triangle"] as? [String])?.contains(name) == true }.count
        }
        return traitsInOrder[counts.firstIndex(of: counts.min() ?? 0) ?? 4]
    }

    private var evening: some View {
        Group {
            Text("DID YOU LIVE FULLY TODAY?")
                .font(Archivo.display(60))
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 0) {
                ForEach(1...5, id: \.self) { value in
                    Button { rating = value } label: {
                        Text("\(value)").font(.prometheusStat(30))
                            .foregroundStyle(rating == value ? Color(hex: "#2F5BEA") : .white)
                            .frame(width: 58, height: 58)
                            .background(rating == value ? .white : .white.opacity(0.16), in: Circle())
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(.plain)
                        .accessibilityLabel("\(value) of 5")
                        .accessibilityAddTraits(rating == value ? .isSelected : [])
                }
            }
            .sensoryFeedback(.selection, trigger: rating)
            HStack {
                Text("Not at all")
                Spacer()
                Text("Completely")
            }.font(.prometheus(13, .semibold)).opacity(0.75)
            Text("SOUL PROMPT · OPTIONAL").font(.prometheusLabel).tracking(0.9).opacity(0.7).padding(.top, 8)
            TextField("Where did \(weakestTrait) show up today?", text: $reflection, axis: .vertical)
                .lineLimit(6...12).font(.prometheusBody).padding(14)
                .frame(maxHeight: .infinity, alignment: .topLeading)
                .background(.black.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
            PPrimaryButton(title: "Done", fill: .white, ink: Palette.ink) { stage = 2 }
        }
    }

    private var triangle: some View {
        Group {
            Text("WHO DID YOU EMBODY TODAY?").font(.prometheusTitle).accessibilityAddTraits(.isHeader)
            Text("Choose three stars to close the triangle.")
                .font(.prometheusBody).foregroundStyle(Palette.stone)
            SoulSky(names: traitsInOrder, selected: traits, counts: Array(repeating: 0, count: traitsInOrder.count), allLabels: true) { name in
                if traits.contains(name) { traits.remove(name) }
                else if traits.count < 3 { traits.insert(name) }
            }.frame(maxWidth: 350).frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            HStack(spacing: Spacing.block) {
                Button("Redraw") { traits.removeAll() }.buttonStyle(PrometheusPill(fill: Palette.charcoal))
                Spacer()
                // Round Done / Skip pair; inverted (white) because this screen is ink.
                PRoundAction(label: "Done", systemImage: PRoundAction.done, fill: .white, ink: Palette.ink) {
                    if triangleOnly { save() } else { stage = 3 }
                }
                .disabled(traits.count != 3).opacity(traits.count == 3 ? 1 : 0.4)
                if !triangleOnly {
                    PRoundAction(label: "Skip", systemImage: PRoundAction.skip, fill: .white.opacity(0.18), ink: .white) { stage = 3 }
                }
            }
        }
    }

    private var sleepWell: some View {
        VStack(alignment: .leading, spacing: 24) {
            Spacer()
            VStack(alignment: .leading, spacing: -16) {
                Text("SLEEP")
                Text("WELL.")
            }
            .font(Archivo.display(72))
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            PPrimaryButton(title: "Go to home", fill: .white, ink: Palette.ink) { dismiss() }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Today's close: triangle always; rating, reflection and close time for the full close.
    private func closeFields(_ root: inout [String: Any]) {
        let today = BodyDate.today
        var days = root["days"] as? [String: [String: Any]] ?? [:]
        var day = days[today] ?? ["blocks": [[String: Any]]()]
        day["triangle"] = traits.sorted()
        if !triangleOnly {
            day["rating"] = rating
            day["reflection"] = reflection.trimmingCharacters(in: .whitespacesAndNewlines)
            day["closedAt"] = NativeTraining.now
        }
        days[today] = day
        root["days"] = days
    }

    private func save() {
        if log.update({ closeFields(&$0) }) {
            if triangleOnly { dismiss() } else { stage = 6 }
        }
    }
}

extension Color {
    init(hex: String) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
}


private struct WheelItem {
    let name: String
    let color: Color
    let count: Int
    let goal: Int
    var planned = false
}

private struct Wedge: Shape {
    let index: Int
    var fraction: Double
    var animatableData: Double { get { fraction } set { fraction = newValue } }

    func path(in rect: CGRect) -> Path {
        let middle = CGPoint(x: rect.midX, y: rect.midY)
        let scale = min(rect.width, rect.height) / 292
        let inner = 36 * scale
        let outer = (36 + 94 * fraction) * scale
        guard outer > inner + scale else { return Path() }
        let first = Double(index * 30 - 90) * .pi / 180
        let last = first + .pi / 6
        let gap = 7.6 * scale
        func point(_ radius: Double, _ angle: Double) -> CGPoint {
            CGPoint(x: middle.x + radius * cos(angle), y: middle.y + radius * sin(angle))
        }
        let i = gap / inner, o = gap / outer
        return Path { path in
            path.move(to: point(inner, first + i))
            path.addLine(to: point(outer, first + o))
            path.addArc(center: middle, radius: outer, startAngle: .radians(first + o), endAngle: .radians(last - o), clockwise: false)
            path.addLine(to: point(inner, last - i))
            path.closeSubpath()
        }
    }
}

/// The Mind wheel, alive: it breathes slowly, wedges on today's plan pulse, and a check-off sweeps its wedge out.
private struct MindWheel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let areas: [WheelItem]
    let choose: (String) -> Void

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            let breath = 1 + 0.022 * sin(t * 2 * .pi / 4)
            let pulse = reduceMotion ? 0.6 : 0.5 + 0.5 * sin(t * 2 * .pi / 1.8)
            ZStack {
                ForEach(Array(areas.enumerated()), id: \.offset) { index, item in
                    let shape = Wedge(index: index, fraction: 1)
                    let progress = Wedge(index: index, fraction: sqrt(min(1, Double(item.count) / Double(max(1, item.goal)))))
                    Button { choose(item.name) } label: {
                        ZStack {
                            shape.fill(item.color)
                                .overlay(shape.stroke(item.color, style: StrokeStyle(lineWidth: 12, lineJoin: .round)))
                                .compositingGroup().opacity(0.22)
                            if item.planned {
                                // Today's areas pulse between pale and half-lit until they're done.
                                shape.fill(item.color)
                                    .overlay(shape.stroke(item.color, style: StrokeStyle(lineWidth: 12, lineJoin: .round)))
                                    .compositingGroup().opacity(0.45 * pulse)
                            }
                            progress.fill(item.color)
                                .overlay(progress.stroke(item.color, style: StrokeStyle(lineWidth: 12, lineJoin: .round)))
                                .opacity(item.count > 0 ? 1 : 0)
                        }.contentShape(shape)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(item.name), \(item.count) of \(item.goal)" + (item.planned ? ", on today's plan" : ""))
                }
            }
            .scaleEffect(breath)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

private struct SoulSky: View {
    let names: [String]
    let selected: Set<String>
    let counts: [Int]
    /// Show every trait name (check-in). Otherwise only the weakest trait and the chosen stars are named.
    var allLabels = false
    let choose: (String) -> Void
    private let gold = Color(hex: "#FFB000")
    private static let short = ["Blessing others": "Blessing", "Decisive action": "Decisive", "Self-awareness": "Self-aware"]

    var body: some View {
        GeometryReader { proxy in
            let dimension = min(proxy.size.width, proxy.size.height)
            let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
            let radius = dimension * 0.34
            let points = names.indices.map { i in
                let angle = Double(i * 30 - 75) * .pi / 180
                return CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
            }
            let peak = max(1, counts.max() ?? 0)
            let lived = counts.indices.filter { counts[$0] > 0 }
            let hasShape = lived.count >= 3
            let weakest = !lived.isEmpty ? counts.indices.min { counts[$0] < counts[$1] } : nil
            let archetypes = ["King", "Warrior", "Magician", "Lover"]
            ForEach(archetypes.indices, id: \.self) { i in
                Path { path in
                    path.addArc(center: center, radius: dimension * 0.46, startAngle: .degrees(Double(i * 90 - 82)),
                                endAngle: .degrees(Double(i * 90 - 8)), clockwise: false)
                }.stroke(Palette.charcoal, lineWidth: 1)
                CurvedLabel(text: archetypes[i].uppercased(), center: center, radius: dimension * 0.49,
                            degrees: Double(i * 90 - 45), color: gold)
            }
            if hasShape {
                // The shape of the last 30 days: each star pulled out by how often that trait was lived.
                let shape = lived.map { i -> CGPoint in
                    let p = points[i]
                    let scale = 0.35 + 0.65 * Double(counts[i]) / Double(peak)
                    return CGPoint(x: center.x + (p.x - center.x) * scale, y: center.y + (p.y - center.y) * scale)
                }
                Path { path in path.addLines(shape); path.closeSubpath() }
                    .fill(gold.opacity(0.14)).allowsHitTesting(false)
                Path { path in path.addLines(shape); path.closeSubpath() }
                    .stroke(gold.opacity(0.35), lineWidth: 4).blur(radius: 3).allowsHitTesting(false)
                Path { path in path.addLines(shape); path.closeSubpath() }
                    .stroke(gold, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round)).allowsHitTesting(false)
            }
            let triangle = names.indices.filter { selected.contains(names[$0]) }.map { points[$0] }
            if triangle.count > 1 {
                Path { path in path.addLines(triangle); if triangle.count == 3 { path.closeSubpath() } }
                    .stroke(gold, style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                    .shadow(color: gold.opacity(0.6), radius: 6)
                    .allowsHitTesting(false)
                if triangle.count == 3 {
                    Path { path in path.addLines(triangle); path.closeSubpath() }
                        .fill(gold.opacity(0.12)).allowsHitTesting(false)
                }
            }
            ForEach(names.indices, id: \.self) { index in
                let name = names[index]
                let chosen = selected.contains(name)
                let isWeakest = index == weakest && !allLabels
                let lit = counts[index] > 0 || chosen
                Button { choose(name) } label: {
                    VStack(spacing: 3) {
                        ZStack {
                            if isWeakest { Circle().fill(Palette.ember.opacity(0.35)).frame(width: 22, height: 22).blur(radius: 4) }
                            Circle().fill(isWeakest ? Palette.ember : lit ? gold : Palette.stone)
                                .frame(width: chosen ? 12 : lit ? 9 : 6, height: chosen ? 12 : lit ? 9 : 6)
                        }.frame(height: 14)
                        if allLabels || chosen || isWeakest {
                            Text(Self.short[name] ?? name).font(.prometheus(9, isWeakest ? .bold : .medium))
                                .lineLimit(1).foregroundStyle(isWeakest ? Palette.ember : chosen ? gold : .white)
                        } else {
                            Color.clear.frame(height: 11)
                        }
                    }.frame(width: 58, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).position(x: points[index].x, y: points[index].y + 6)
                .accessibilityLabel(name + (isWeakest ? ", needs work" : "") + (chosen ? ", chosen" : ""))
                .accessibilityValue("\(counts[index]) in the last 30 days")
            }
        }.aspectRatio(1, contentMode: .fit)
    }
}

/// Text set along a circle, centred on an angle; reads left-to-right on both the top and bottom halves.
private struct CurvedLabel: View {
    let text: String
    let center: CGPoint
    let radius: CGFloat
    let degrees: Double
    let color: Color

    var body: some View {
        let characters = Array(text)
        let step = 8.2 / Double(radius) * 180 / .pi
        let bottom = sin(degrees * .pi / 180) > 0
        ForEach(characters.indices, id: \.self) { i in
            let offset = (Double(i) - Double(characters.count - 1) / 2) * step
            let angle = bottom ? degrees - offset : degrees + offset
            let radians = angle * .pi / 180
            Text(String(characters[i])).font(.prometheus(9, .bold)).foregroundStyle(color)
                .rotationEffect(.degrees(bottom ? angle - 90 : angle + 90))
                .position(x: center.x + cos(radians) * radius, y: center.y + sin(radians) * radius)
        }
        .accessibilityHidden(true)
    }
}
