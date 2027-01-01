import SwiftUI

/// A Mind area's or Soul trait's tasks, names only. "+" sends one to the stack.
private struct ActivitySheet: View {
    let log: NativeLog
    let name: String
    let pillar: String
    let templates: [(String, Int)]
    @State private var listHeight: CGFloat = 0

    /// The area's own tasks, then any you saved to it before.
    private var items: [(String, Int)] {
        let key = pillar == "mind" ? "myTasks" : "myQuests"
        var seen = Set<String>()
        return (templates + ((log.root[key] as? [String: [String]])?[name] ?? []).map { ($0, 15) })
            .filter { seen.insert($0.0).inserted }
    }

    var body: some View {
        let category = HabitCatalog.current?.cats.first { $0.areas.contains { $0.n == name } }
        let source: TaskStack.Source = pillar == "mind" ? .mind(area: name) : .soul(trait: name)
        PSheet(kicker: pillar == "mind" ? "Mind" + (category.map { " · " + $0.n } ?? "") : "Soul quest", title: name) {
            VStack(spacing: 0) {
                ForEach(items, id: \.0) { item in
                    // Eight rows fill the sheet; a longer list scrolls.
                    StackListRow(title: item.0, height: max(52, listHeight / 8), added: log.isStacked(item.0, source: source)) {
                        log.addToStack(item.0, pillar: pillar, source: source, minutes: item.1)
                    }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            // What's left under the heading, once.
            if listHeight == 0 { listHeight = max(0, height - 120) }
        }
        .stackToast()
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
                }, skip: { skippedQuests.insert(name) }, stacked: log.isStacked(suggestion.text, source: .soul(trait: name)), stack: {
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
        .popupSheet(isPresented: Binding(get: { trait != nil }, set: { if !$0 { trait = nil } })) {
            if let trait {
                let quests = log.questRotation(trait).map { ($0.text, ["S": 15, "M": 30, "L": 60][$0.size] ?? 30) }
                ActivitySheet(log: log, name: trait, pillar: "soul", templates: quests)
            }
        }
        .popupSheet(isPresented: $triangle) { SoulCheckIn(log: log) }
    }
    private func questCard(title: String, name: String, done: @escaping () -> Void, skip: @escaping () -> Void,
                           stacked: Bool = false, stack: (() -> Void)? = nil) -> some View {
        VStack(alignment: .leading, spacing: Spacing.text) {
            Text(title.uppercased()).font(.prometheusLabel)
            HStack(spacing: Spacing.text) {
                Text(name).font(.prometheusHeading)
                    .lineLimit(3).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let stack { StackAddButton(label: name, added: stacked, action: stack) }
                PRoundAction(label: "Done", systemImage: PRoundAction.done, action: done)
                PRoundAction(label: "Skip", systemImage: PRoundAction.skip, action: skip)
            }
        }.prometheusCard(fill: Color(hex: "#FFB000"))
    }

}

/// Soul's check-in: the three traits you lived today.
struct SoulCheckIn: View {
    @Environment(\.dismiss) private var dismiss
    let log: NativeLog
    @State private var traits: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("SOUL CHECK-IN").font(.prometheusLabel)
                Spacer()
                PCloseButton(ink: .white) { dismiss() }
            }
            Text("WHO DID YOU EMBODY TODAY?").font(.prometheusTitle).accessibilityAddTraits(.isHeader)
            Text("Choose three stars to close the triangle.")
                .font(.prometheusBody).foregroundStyle(Palette.stone)
            SoulSky(names: NativeLog.soulTraits, selected: traits, counts: Array(repeating: 0, count: NativeLog.soulTraits.count), allLabels: true) { name in
                if traits.contains(name) { traits.remove(name) }
                else if traits.count < 3 { traits.insert(name) }
            }.frame(maxWidth: 350).frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            HStack(spacing: Spacing.block) {
                Button("Redraw") { traits.removeAll() }.buttonStyle(PrometheusPill(fill: Palette.charcoal))
                Spacer()
                PRoundAction(label: "Done", systemImage: PRoundAction.done, fill: .white, ink: Palette.ink) {
                    if log.updateDay(BodyDate.today, { $0["triangle"] = traits.sorted() }) { dismiss() }
                }
                .disabled(traits.count != 3).opacity(traits.count == 3 ? 1 : 0.4)
            }
        }
        .padding(16).foregroundStyle(.white).tint(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.ink.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear { traits = Set(log.dayMap[BodyDate.today]?["triangle"] as? [String] ?? []) }
    }
}

extension Color {
    init(hex: String) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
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
