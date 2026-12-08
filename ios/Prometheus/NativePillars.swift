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
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text((category?.n ?? "Soul quest").uppercased())
                        .font(.prometheusLabel).foregroundStyle(Palette.muted)
                    Text(name.uppercased()).font(.prometheusTitle).accessibilityAddTraits(.isHeader)
                }
                Spacer()
                Button("Close", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly).buttonStyle(.plain).frame(width: 44, height: 44)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        PRow(title: item.0, meta: "\(item.1) min") {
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
                    .font(.prometheusSmall).padding(.leading, 14).padding(.trailing, 6).frame(minHeight: 56)
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.stone, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                    .padding(.bottom, 24)
                }
            }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
        }
        .padding(.horizontal, 16).padding(.top, 23)
        .foregroundStyle(Palette.ink).tint(Palette.ink)
        .presentationBackground(Palette.paper)
        .presentationDetents([.fraction(0.7), .large])
        .presentationDragIndicator(.visible)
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
    var initialCorner: HabitCatalog.Corner?

    var body: some View {
        let entries = log.root["checkins"] as? [[String: Any]] ?? []
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    if let corner {
                        Button(corner.n, systemImage: "chevron.left") { self.corner = nil; word = nil }
                            .font(.prometheusSmall.bold()).buttonStyle(.plain)
                    } else {
                        Text("CHECK-IN · " + TodayFormat.time(BodyDate.minutes(Date())))
                            .font(.prometheusLabel).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    Button("Close", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly).buttonStyle(.plain).frame(width: 44, height: 44)
                }
                if let corner {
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
                                Text(choice).font(.prometheusBody.weight(.semibold))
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
                        }) { dismiss() }
                    } label: {
                        Text("Save check-in").frame(maxWidth: .infinity)
                    }.buttonStyle(PrometheusPill()).disabled(word == nil).opacity(word == nil ? 0.5 : 1)
                } else {
                    Text("HOW ARE YOU FEELING?")
                        .font(.custom("Archivo-PrometheusDisplay", size: 44, relativeTo: .largeTitle))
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
        let dominant = corners.max { first, second in
            entries.filter { $0["corner"] as? String == first.n }.count <
                entries.filter { $0["corner"] as? String == second.n }.count
        }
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
                        .overlay(Circle().strokeBorder(entries.isEmpty ? Palette.stone : Color(hex: dominant?.color ?? "#D9D4CC"), lineWidth: 3))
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
                        .font(.prometheusCaption.bold()).foregroundStyle(Palette.ink)
                        .offset(x: left ? -104 : 104, y: top ? -54 : 54)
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
    @State private var planningTomorrow = false

    private var tomorrow: String { BodyDate.add(BodyDate.today, days: 1) }
    private var onTriangle: Bool { triangleOnly || stage == 2 }
    private var fill: Color { onTriangle ? Palette.ink : stage == 1 ? Color(hex: "#2F5BEA") : Palette.bone }
    private var ink: Color { stage == 3 && !triangleOnly ? Palette.ink : .white }
    private let traitsInOrder = ["Order", "Purpose", "Blessing others", "Discipline", "Courage", "Decisive action",
                                 "Learning", "Self-awareness", "Mastery", "Connection", "Presence", "Creativity"]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(triangleOnly ? "SOUL CHECK-IN" : "CLOSE THE DAY · \(stage) OF 3").font(.prometheusLabel)
                Spacer()
                Button("Close", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly).frame(width: 44, height: 44).buttonStyle(.plain)
            }
            if onTriangle { triangle }
            else if stage == 1 { evening }
            else { tomorrowPlan }
        }
        .padding(16).foregroundStyle(ink).tint(ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(fill.ignoresSafeArea())
        .preferredColorScheme(ink == .white ? .dark : .light)
        .sheet(isPresented: $planningTomorrow) { AgendaEdit(log: log, source: tomorrow) }
        .onAppear {
            let day = log.dayMap[BodyDate.today]
            rating = min(5, max(1, day?["rating"] as? Int ?? 3))
            traits = Set(day?["triangle"] as? [String] ?? [])
            reflection = day?["reflection"] as? String ?? ""
        }
    }

    private var evening: some View {
        Group {
            Text("DID YOU LIVE FULLY TODAY?")
                .font(.custom("Archivo-PrometheusDisplay", size: 60, relativeTo: .largeTitle))
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { value in
                    Button { rating = value } label: {
                        Text("\(value)").font(.prometheusHeading)
                            .foregroundStyle(rating == value ? Palette.ink : .white)
                            .frame(maxWidth: .infinity, minHeight: 49)
                            .background(rating == value ? .white : .white.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain).accessibilityAddTraits(rating == value ? .isSelected : [])
                }
            }
            HStack {
                Text("NOT AT ALL")
                Spacer()
                Text("COMPLETELY")
            }.font(.prometheusLabel)
            TextField("Soul prompt · optional", text: $reflection, axis: .vertical)
                .lineLimit(3...7).font(.prometheusBody).padding(12)
                .background(.black.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
            Spacer(minLength: 0)
            Button {
                stage = 2
            } label: { Text("Done").frame(maxWidth: .infinity) }
                .buttonStyle(PrometheusPill(fill: .white, ink: Palette.ink))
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

    private var tomorrowPlan: some View {
        Group {
            Text("PLAN TOMORROW").font(.prometheusTitle).accessibilityAddTraits(.isHeader)
            Toggle("Move unfinished blocks to tomorrow", isOn: $carry)
                .font(.prometheusBody).tint(Palette.ember).prometheusCard()
            Button("Add a block", systemImage: "plus") { planningTomorrow = true }
                .buttonStyle(PrometheusTile())
            ForEach(Array(log.blocks(tomorrow).enumerated()), id: \.offset) { _, block in
                Text(block["name"] as? String ?? "Block").font(.prometheusBody).prometheusCard()
            }
            Spacer(minLength: 0)
            Button(action: save) { Text("Close day").frame(maxWidth: .infinity) }
                .buttonStyle(PrometheusPill())
        }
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
                if carry {
                    let blocks = log.blocks(today)
                    let tomorrow = BodyDate.add(today, days: 1)
                    var next = days[tomorrow] ?? [:]
                    next["blocks"] = (log.blocks(tomorrow) + blocks.filter { $0["done"] as? Bool != true })
                        .sorted { ($0["start"] as? Int ?? 0) < ($1["start"] as? Int ?? 0) }
                    days[tomorrow] = next
                    day["blocks"] = blocks.filter { $0["done"] as? Bool == true }
                }
            }
            days[today] = day
            root["days"] = days
        }) { dismiss() }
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
                            .compositingGroup().opacity(0.20)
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
