import SwiftUI

private struct ActivitySheet: View {
    @Environment(\.dismiss) private var dismiss
    let log: NativeLog
    let name: String
    let pillar: String
    let templates: [(String, Int)]
    @State private var custom = ""
    @State private var planningItem: PlannedActivity?

    private struct PlannedActivity: Identifiable {
        let id = UUID()
        let name: String
        let minutes: Int
    }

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
                        PRoundAction(label: "Plan \(item.0)", systemImage: "plus") {
                            planningItem = PlannedActivity(name: item.0, minutes: item.1)
                        }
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
        .sheet(item: $planningItem) { item in
            AgendaEdit(log: log, source: BodyDate.today,
                       activity: (item.name, pillar, item.minutes, tag, name))
        }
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
            if pillar == "mind" { planningItem = PlannedActivity(name: nameText, minutes: 15) }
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
    @State private var initialCorner: HabitCatalog.Corner?

    var body: some View {
        let currentWeek = BodyDate.week(BodyDate.today)
        let blocks = currentWeek.flatMap { log.blocks($0) }
        VStack(alignment: .leading, spacing: 12) {
            Text("MIND").font(.prometheusTitle).accessibilityAddTraits(.isHeader)
            let areas = (HabitCatalog.current?.cats ?? []).flatMap { category in
                category.areas.map { area in
                    let count = blocks.filter { $0["area"] as? String == area.n && $0["done"] as? Bool == true }.count
                    return WheelItem(name: area.n, color: Color(hex: category.color), count: count, goal: area.goal)
                }
            }
            MindWheel(areas: areas) { area = $0 }
                .frame(maxWidth: 306)
                .frame(maxWidth: .infinity)
            EmotionRing(log: log) { initialCorner = $0; checkIn = true }

        }
        .sheet(isPresented: Binding(get: { area != nil }, set: { if !$0 { area = nil } })) {
            if let area {
                let templates = (HabitCatalog.current?.tasks[area] ?? []).map { ($0.name, $0.minutes) }
                ActivitySheet(log: log, name: area, pillar: "mind", templates: templates)
            }
        }
        .fullScreenCover(isPresented: $checkIn) { EmotionCheckIn(log: log, initialCorner: initialCorner) }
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
    var initialCorner: HabitCatalog.Corner?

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
            .onAppear { corner = initialCorner }
    }
}

private struct EmotionRing: View {
    let log: NativeLog
    let choose: (HabitCatalog.Corner?) -> Void

    var body: some View {
        let corners = HabitCatalog.current?.corners ?? []
        let entries = log.root["checkins"] as? [[String: Any]] ?? []
        let today = entries.filter { $0["day"] as? String == BodyDate.today }
        return VStack(spacing: 12) {
            ZStack {
                let green = Color(hex: "#13A06F"), blue = Color(hex: "#2F5BEA"), yellow = Color(hex: "#FFB000")
                Circle().strokeBorder(AngularGradient(
                    stops: [.init(color: Color(hex: "#FF8A0E"), location: 0), .init(color: yellow, location: 0.125),
                            .init(color: green, location: 0.375), .init(color: blue, location: 0.625),
                            .init(color: Palette.ember, location: 0.875), .init(color: Color(hex: "#FF8A0E"), location: 1)],
                    center: .center, angle: .degrees(-90)), lineWidth: 26)
                    .frame(width: 160, height: 160)
                Button { choose(nil) } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "plus").font(.system(size: 29, weight: .light))
                        Text("CHECK IN").font(.prometheusLabel)
                    }.foregroundStyle(.white).frame(width: 90, height: 90)
                        .background(Palette.ink, in: Circle())
                        .overlay(Circle().strokeBorder(Color(hex: "#FFB000"), lineWidth: 3))
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                }.buttonStyle(.plain).accessibilityLabel("Check in")
                ForEach(Array(corners.enumerated()), id: \.offset) { i, corner in
                    let count = today.filter { $0["corner"] as? String == corner.n }.count
                    let left = i % 2 == 0
                    let top = i < 2
                    Button { choose(corner) } label: {
                        Circle().fill(.white).frame(width: 10, height: 10)
                            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityLabel(count == 0 ? corner.n : "\(corner.n), \(count) check-ins today")
                        .offset(x: left ? -54 : 54, y: top ? -54 : 54)
                    Text(count == 0 ? corner.n : "\(corner.n) \(count)")
                        .font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.ink)
                        .offset(x: left ? -100 : 100, y: top ? -54 : 54)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }.frame(height: 184)
            if let word = entries.last?["word"] as? String {
                Text("Last check-in · " + word).font(.prometheusCaption).foregroundStyle(Palette.muted)
            }
        }.frame(maxWidth: .infinity)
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
        VStack(alignment: .leading, spacing: 12) {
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
                      let weakest = traits.indices.filter({ !skippedQuests.contains(traits[$0]) }).min(by: { counts[$0] < counts[$1] }),
                      let suggestion = HabitCatalog.current?.quests[traits[weakest]]?.first, suggestion.count == 2 {
                let name = traits[weakest]
                questCard(title: "Today’s quest · " + name, name: suggestion[1], done: {
                    log.addHabit(name: suggestion[1], pillar: "soul", minutes: ["S": 15, "M": 30, "L": 60][suggestion[0]] ?? 15,
                                 tag: "trait", value: name, done: true)
                }, skip: { skippedQuests.insert(name) })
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
                SoulSky(names: traits, selected: Set(log.dayMap[date]?["triangle"] as? [String] ?? []), counts: counts) {
                    trait = $0
                }
                .frame(maxWidth: 302).frame(maxWidth: .infinity)
                .padding(.top, 2)
                Spacer(minLength: 10)
            }
            .padding(.horizontal, 18).padding(.top, 16)
            .frame(minHeight: 408, alignment: .top)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28)
                    .fill(Palette.ink).padding(.horizontal, -16).padding(.bottom, -18)
            }

        }
        .sheet(isPresented: Binding(get: { trait != nil }, set: { if !$0 { trait = nil } })) {
            if let trait {
                let quests = (HabitCatalog.current?.quests[trait] ?? []).compactMap { row -> (String, Int)? in
                    guard row.count == 2 else { return nil }
                    return (row[1], ["S": 15, "M": 30, "L": 60][row[0]] ?? 15)
                }
                ActivitySheet(log: log, name: trait, pillar: "soul", templates: quests)
            }
        }
        .sheet(isPresented: $triangle) { CloseDayView(log: log, triangleOnly: true) }
    }
    private func questCard(title: String, name: String, done: @escaping () -> Void, skip: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.prometheusLabel)
            Text(name).font(.title2.weight(.black).width(.condensed))
            HStack {
                Button("Done", action: done).buttonStyle(PrometheusPill())
                Button("Skip", action: skip).buttonStyle(PrometheusPill(fill: Palette.ink.opacity(0.12), ink: Palette.ink))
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
    @State private var carry = false
    @State private var stage = 1
    @State private var reflection = ""
    @State private var placed: [[String: Any]] = []
    @State private var skipped: Set<Int> = []
    @State private var quest: (name: String, trait: String)?
    @State private var ownQuest = false
    @State private var ownQuestName = ""

    private var tomorrow: String { BodyDate.add(BodyDate.today, days: 1) }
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
            else if stage == 3 { tomorrowPlan }
            else if stage == 4 { questPick }
            else if stage == 5 { review }
            else { sleepWell }
        }
        .padding(16).foregroundStyle(ink).tint(ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(fill.ignoresSafeArea())
        .preferredColorScheme(ink == .white ? .dark : .light)
        .animation(.smooth(duration: 0.25), value: stage)
        .alert("Your own quest", isPresented: $ownQuest) {
            TextField("Quest", text: $ownQuestName)
            Button("Cancel", role: .cancel) {}
            Button("Add") {
                let name = ownQuestName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { quest = (name, questTraits.first ?? "Courage"); stage = 5 }
            }
        }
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
            }.font(.system(size: 13, weight: .semibold)).opacity(0.75)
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
            HStack {
                Button("Redraw") { traits.removeAll() }.buttonStyle(PrometheusPill(fill: Palette.charcoal))
                Button {
                    if triangleOnly { save() }
                    else { stage = 3 }
                } label: {
                    Text("Done").frame(maxWidth: .infinity)
                }.buttonStyle(PrometheusPill(fill: Palette.ember))
                    .disabled(traits.count != 3).opacity(traits.count == 3 ? 1 : 0.4)
            }
            if !triangleOnly {
                Button("Skip") { stage = 3 }.buttonStyle(.plain).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    // MARK: Night plan (step 3)

    private static let firstHour = 7, lastHour = 22, hourHeight: CGFloat = 52
    private var tomorrowWeek: String { BodyDate.week(tomorrow)[0] }
    private var focus: [String: [String]] {
        (log.root["weekFocus"] as? [String: [String: [String]]])?[tomorrowWeek] ?? [:]
    }
    private var heroName: String? {
        let name = ((log.root["hero"] as? [String: [String: Any]])?[tomorrowWeek]?["name"] as? String) ?? ""
        return name.isEmpty ? nil : name
    }
    private var unfinished: Int { log.blocks(BodyDate.today).filter { $0["done"] as? Bool != true }.count }
    private var existing: [[String: Any]] {
        log.blocks(tomorrow).filter { $0["start"] is Int }
    }
    private func span(_ block: [String: Any]) -> Range<Int> {
        let start = block["start"] as? Int ?? 0
        return start ..< start + min(360, max(15, block["len"] as? Int ?? 30))
    }
    private var busy: [Range<Int>] { (existing + placed).map(span) }
    /// Next free 30-minute slot, the one a tapped pill drops into.
    private var cursor: Int? {
        stride(from: Self.firstHour * 60, through: Self.lastHour * 60 - 30, by: 30).first { start in
            !skipped.contains(start) && !busy.contains { $0.overlaps(start ..< start + 30) }
        }
    }
    private var pills: [(name: String, pillar: String, hero: Bool)] {
        var out: [(String, String, Bool)] = []
        if let heroName { out.append((heroName, "todo", true)) }
        for pillar in ["mind", "body"] { for area in focus[pillar] ?? [] { out.append((area, pillar, false)) } }
        let used = Set((log.blocks(tomorrow) + placed).compactMap { $0["name"] as? String })
        return out.filter { !used.contains($0.0) }
    }

    private func nightHeader(_ title: String, back: Int?, action: String?, run: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            if let back {
                Button { stage = back } label: {
                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold))
                        .frame(width: 32, height: 32).background(.white.opacity(0.1), in: Circle())
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Back")
            }
            Text(title.uppercased()).font(.prometheusTitle).accessibilityAddTraits(.isHeader)
            Spacer()
            if let action {
                Button(action: run) {
                    Text(action).font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 12).frame(minHeight: 30)
                        .background(.white.opacity(0.1), in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }

    private func timeline(editable: Bool) -> some View {
        let h = Self.hourHeight, top = Self.firstHour * 60
        let y = { (minute: Int) -> CGFloat in CGFloat(minute - top) / 60 * h }
        let hours = Array(Self.firstHour...Self.lastHour)
        return ScrollView {
            ZStack(alignment: .topLeading) {
                ForEach(hours, id: \.self) { hour in
                    HStack(alignment: .top, spacing: 6) {
                        Text(TodayFormat.hour(hour)).font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(TodayPalette.pastText).frame(width: 26, alignment: .leading)
                        Rectangle().fill(.white.opacity(0.06)).frame(height: 1).padding(.top, 6)
                    }.offset(y: y(hour * 60))
                }
                Group {
                    if editable {
                        ForEach(freeGaps, id: \.lowerBound) { gap in
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(.white.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                .frame(height: y(gap.upperBound) - y(gap.lowerBound) - 4).offset(y: y(gap.lowerBound) + 2)
                        }
                        if let cursor {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(.white, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                                .frame(height: y(cursor + 30) - y(cursor) - 4).offset(y: y(cursor) + 2)
                                .accessibilityLabel("Next slot \(TodayFormat.time(cursor))")
                        }
                    }
                    ForEach(Array(existing.enumerated()), id: \.offset) { _, block in
                        let r = span(block)
                        Text(block["name"] as? String ?? "Block").font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(TodayPalette.pastText)
                            .padding(8).frame(maxWidth: .infinity, alignment: .topLeading)
                            .frame(height: max(22, y(r.upperBound) - y(r.lowerBound) - 4), alignment: .topLeading)
                            .background(TodayPalette.pastFill, in: RoundedRectangle(cornerRadius: 8))
                            .offset(y: y(r.lowerBound) + 2)
                    }
                    ForEach(Array(placed.enumerated()), id: \.offset) { index, block in
                        let r = span(block)
                        HStack(alignment: .top) {
                            Text(block["name"] as? String ?? "").font(.system(size: 12, weight: .bold))
                            Spacer()
                            Text("\(r.count)m").font(.system(size: 11, weight: .semibold)).opacity(0.8)
                            if editable {
                                Button { placed.remove(at: index) } label: {
                                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                                        .frame(width: 18, height: 18).background(.black.opacity(0.2), in: Circle())
                                }.buttonStyle(.plain).accessibilityLabel("Remove \(block["name"] as? String ?? "")")
                            }
                        }
                        .foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 6)
                        .frame(height: y(r.upperBound) - y(r.lowerBound) - 4, alignment: .top)
                        .background(TodayPalette.green, in: RoundedRectangle(cornerRadius: 8))
                        .offset(y: y(r.lowerBound) + 2)
                    }
                }.padding(.leading, 32)
            }
            .frame(height: y(Self.lastHour * 60) + 20, alignment: .top)
            .padding(10)
        }
        .scrollIndicators(.hidden)
        .background(Color(hex: "#202024"), in: RoundedRectangle(cornerRadius: 16))
    }

    private var freeGaps: [Range<Int>] {
        var gaps: [Range<Int>] = []
        var at = Self.firstHour * 60
        for r in busy.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if r.lowerBound - at >= 30 { gaps.append(at ..< r.lowerBound) }
            at = max(at, r.upperBound)
        }
        if Self.lastHour * 60 - at >= 30 { gaps.append(at ..< Self.lastHour * 60) }
        return gaps
    }

    private var tomorrowPlan: some View {
        VStack(alignment: .leading, spacing: 12) {
            nightHeader("Tomorrow", back: 2, action: "Done ›") { stage = 4 }
            timeline(editable: true)
            Text("HERO + GOALS FIRST").font(.prometheusLabel).tracking(0.9).foregroundStyle(TodayPalette.green)
            PFlow(spacing: 8) {
                ForEach(pills, id: \.name) { pill in
                    PPill(title: pill.name, on: true, color: TodayPalette.green) {
                        guard let start = cursor else { return }
                        var block: [String: Any] = ["id": UUID().uuidString, "name": pill.name, "pillar": pill.pillar,
                                                    "start": start, "len": 30, "done": false]
                        if pill.hero { block["hero"] = true }
                        placed.append(block)
                    }.disabled(cursor == nil)
                }
                if unfinished > 0 {
                    Button { carry.toggle() } label: {
                        Text(carry ? "✓ Carry \(unfinished) unfinished" : "Carry \(unfinished) unfinished")
                            .font(.system(size: 13, weight: .bold)).padding(.horizontal, 12).frame(minHeight: 32)
                            .background(carry ? .white.opacity(0.18) : .clear, in: Capsule())
                            .overlay(Capsule().strokeBorder(.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    }.buttonStyle(.plain).accessibilityAddTraits(carry ? .isSelected : [])
                }
                Button { if let cursor { skipped.insert(cursor) } } label: {
                    Text("Leave open").font(.system(size: 13, weight: .bold)).padding(.horizontal, 12).frame(minHeight: 32)
                        .overlay(Capsule().strokeBorder(.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                }.buttonStyle(.plain).disabled(cursor == nil)
            }
            if pills.isEmpty && heroName == nil && focus.isEmpty {
                Text("Pick this week’s focus with + Week to get goal pills here.")
                    .font(.system(size: 13)).foregroundStyle(TodayPalette.pastText)
            }
        }
    }

    private var questTraits: [String] {
        let picked = focus["soul"] ?? []
        return picked.isEmpty ? ["Courage"] : picked
    }

    private var questOptions: [(name: String, trait: String)] {
        var out: [(String, String)] = []
        let traits = questTraits
        for i in 0..<8 where out.count < 3 {
            let trait = traits[i % traits.count]
            let list = (HabitCatalog.current?.quests[trait] ?? []).compactMap { $0.count == 2 ? $0[1] : $0.first }
            guard !list.isEmpty else { continue }
            let name = list[(i / traits.count) % list.count]
            if !out.contains(where: { $0.0 == name }) { out.append((name, trait)) }
        }
        return out
    }

    private var questPick: some View {
        VStack(alignment: .leading, spacing: 10) {
            nightHeader("", back: 3, action: nil) {}
            Text("QUEST").font(.prometheusTitle).accessibilityAddTraits(.isHeader)
            Text("One soul quest for tomorrow.").font(.prometheusBody).foregroundStyle(TodayPalette.pastText)
            ForEach(questOptions, id: \.name) { option in
                Button { quest = option; stage = 5 } label: {
                    Text(option.name).font(.system(size: 15, weight: .bold)).multilineTextAlignment(.leading)
                        .foregroundStyle(Palette.ink).padding(.horizontal, 16).padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .background(Palette.pillar("soul"), in: RoundedRectangle(cornerRadius: 14))
                }.buttonStyle(.plain).accessibilityHint(option.trait)
            }
            HStack(spacing: 8) {
                Button { ownQuestName = ""; ownQuest = true } label: {
                    Image(systemName: "plus").font(.system(size: 16, weight: .bold)).foregroundStyle(Palette.ink)
                        .frame(width: 48, height: 48).background(.white, in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain).accessibilityLabel("Your own quest")
                Button { quest = nil; stage = 5 } label: {
                    Text("No quest").font(.system(size: 14, weight: .bold)).frame(maxWidth: .infinity, minHeight: 48)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                }.buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 12) {
            nightHeader("Your plan", back: 4, action: "Edit") { stage = 3 }
            if let quest {
                Button { stage = 4 } label: {
                    Text(quest.name).font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 12).padding(.vertical, 7).frame(minHeight: 32)
                        .background(Palette.pillar("soul"), in: RoundedRectangle(cornerRadius: 16))
                }.buttonStyle(.plain)
            }
            timeline(editable: false)
            PPrimaryButton(title: "Lock it in", fill: .white, ink: Palette.ink) { save() }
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

    private func save() {
        let today = BodyDate.today
        if log.update({ root in
            var days = log.dayMap
            var day = days[today] ?? ["blocks": [[String: Any]]()]
            day["triangle"] = traits.sorted()
            if !triangleOnly {
                day["rating"] = rating
                day["reflection"] = reflection.trimmingCharacters(in: .whitespacesAndNewlines)
                day["closedAt"] = NativeTraining.now
                let blocks = log.blocks(today)
                let tomorrow = BodyDate.add(today, days: 1)
                var next = days[tomorrow] ?? [:]
                var planned = log.blocks(tomorrow) + placed
                if carry {
                    planned += blocks.filter { $0["done"] as? Bool != true }
                    day["blocks"] = blocks.filter { $0["done"] as? Bool == true }
                }
                if let quest {
                    planned.append(["id": UUID().uuidString, "name": quest.name, "pillar": "soul",
                                    "trait": quest.trait, "len": 15, "done": false])
                }
                next["blocks"] = planned.sorted { ($0["start"] as? Int ?? Int.max) < ($1["start"] as? Int ?? Int.max) }
                days[tomorrow] = next
            }
            days[today] = day
            root["days"] = days
        }) {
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
}

private struct Wedge: Shape {
    let index: Int
    let fraction: Double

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

private struct MindWheel: View {
    let areas: [WheelItem]
    let choose: (String) -> Void

    var body: some View {
        ZStack {
            ForEach(Array(areas.enumerated()), id: \.offset) { index, item in
                let shape = Wedge(index: index, fraction: 1)
                Button { choose(item.name) } label: {
                    ZStack {
                        shape.fill(item.color)
                            .overlay(shape.stroke(item.color, style: StrokeStyle(lineWidth: 12, lineJoin: .round)))
                            .compositingGroup().opacity(0.30)
                        if item.count > 0 {
                            let progress = Wedge(index: index, fraction: sqrt(min(1, Double(item.count) / Double(max(1, item.goal)))))
                            progress.fill(item.color)
                                .overlay(progress.stroke(item.color, style: StrokeStyle(lineWidth: 12, lineJoin: .round)))
                        }
                    }.contentShape(shape)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(item.name), \(item.count) of \(item.goal)")
            }
        }.aspectRatio(1, contentMode: .fit)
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
                            Text(Self.short[name] ?? name).font(.system(size: 9, weight: isWeakest ? .bold : .medium))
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
            Text(String(characters[i])).font(.system(size: 9, weight: .bold)).foregroundStyle(color)
                .rotationEffect(.degrees(bottom ? angle - 90 : angle + 90))
                .position(x: center.x + cos(radians) * radius, y: center.y + sin(radians) * radius)
        }
        .accessibilityHidden(true)
    }
}
