import SwiftUI

/// Close the day's first two cards: how today went, then the three traits you lived.
/// Each answer is saved as you give it, so closing early loses nothing.
struct CloseDay: View {
    let log: NativeLog
    @Binding var step: Int
    @Binding var typing: Bool
    /// On to tomorrow's plan, step 3.
    let planTomorrow: () -> Void
    @State private var reflection = ""
    @State private var traits: Set<String> = []
    @FocusState private var writing: Bool

    private var today: String { BodyDate.today }
    private var day: [String: Any] { log.dayMap[today] ?? [:] }
    private var rating: Int? { day["rating"] as? Int }

    var body: some View {
        JournalStack(strips: typing ? [] : strips) {
            Group { if step == 1 { question } else { triangle } }
                .id(step).transition(.cardUp)
        }
        .onAppear {
            reflection = day["reflection"] as? String ?? ""
            traits = Set(day["triangle"] as? [String] ?? [])
        }
        .onDisappear { save() }
        .onChange(of: writing) { _, now in typing = now }
        .onChange(of: step) { _, _ in writing = false; save() }
        .sensoryFeedback(.selection, trigger: rating)
        .sensoryFeedback(.selection, trigger: traits)
    }

    private func save() { save(rating: rating) }

    private func save(rating: Int?) {
        log.updateDay(today) { CloseDayProgress.save(&$0, rating: rating, reflection: reflection, traits: traits, step: step) }
    }

    private func go(_ to: Int) { withAnimation(.smooth(duration: 0.3)) { step = to } }

    private var strips: [JournalStrip] {
        let count = DayPlan.planned(DayPlan.blocks(log.root, BodyDate.add(today, days: 1))).count
        let tomorrow = JournalStrip(id: "tomorrow", name: "Tomorrow", value: count == 1 ? "1 task" : "\(count) tasks", action: planTomorrow)
        return step == 1
            ? [JournalStrip(id: "triangle", name: "Triangle", value: "\(traits.count) of 3") { go(2) }, tomorrow]
            : [tomorrow, JournalStrip(id: "today", name: "Today", value: rating.map { "\($0) of 5" } ?? "Not answered") { go(1) }]
    }

    // MARK: Did you live fully today?

    private static let words = ["Not at all", "A little", "Halfway", "Mostly", "Completely"]

    private var question: some View {
        JournalCard(fill: .white) {
            VStack(alignment: .leading, spacing: 14) {
                JournalTitle(text: "Did you live fully today?").accessibilityAddTraits(.isHeader)
                TextField("Reflection", text: $reflection,
                          prompt: Text("Where did \((log.weakestTrait(today) ?? "courage").lowercased()) show up?").foregroundStyle(Journal.ink.opacity(0.45)),
                          axis: .vertical)
                    .font(.journal15()).lineSpacing(4).focused($writing)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle()).onTapGesture { writing = true }
                HStack {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 0) {
                            ForEach(1...5, id: \.self) { value in
                                Button { save(rating: value) } label: {
                                    Circle().fill(Journal.ink.opacity(value <= rating ?? 0 ? 1 : 0))
                                        .overlay(Circle().strokeBorder(Journal.ink, lineWidth: 2))
                                        .frame(width: 22, height: 22).frame(width: 38, height: 44).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(value) of 5, \(Self.words[value - 1])")
                                .accessibilityAddTraits(value == rating ? .isSelected : [])
                            }
                        }
                        .padding(.leading, -8)
                        Text(rating.flatMap { Self.words.indices.contains($0 - 1) ? Self.words[$0 - 1] : nil } ?? "Tap to answer").font(.journal12())
                    }
                    Spacer(minLength: 0)
                    JournalCheck(label: "Save and go on", enabled: rating != nil) { go(2) }
                }
            }
        }
    }

    // MARK: The triangle

    private var triangle: some View {
        JournalCard(fill: Journal.soul) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(traits.isEmpty ? "Which three were you today?" : NativeLog.soulTraits.filter(traits.contains).map(TraitChart.short).joined(separator: ", "))
                        .font(.journal28()).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                    Text("\(traits.count) of 3").font(.journal15(700)).lineLimit(1).layoutPriority(1)
                }
                TraitChart(selected: traits) { name in
                    if traits.contains(name) { traits.remove(name) } else if traits.count < 3 { traits.insert(name) }
                }
                .padding(.horizontal, -20)
                HStack {
                    Button {
                        traits = []
                        log.updateDay(today) { $0["triangle"] = nil }
                        planTomorrow()
                    } label: {
                        Text("Skip").font(.journal15(700)).frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(JournalPress())
                    Spacer(minLength: 0)
                    JournalCheck(label: "Save triangle", enabled: traits.count == 3, action: planTomorrow)
                }
            }
        }
    }
}

/// Twelve traits on a ring, drawn in black on the gold card. Three chosen ones close the triangle.
struct TraitChart: View {
    let selected: Set<String>
    let choose: (String) -> Void

    private static let corners = ["King", "Warrior", "Magician", "Lover"]
    static func short(_ name: String) -> String {
        ["Blessing others": "Blessing", "Decisive action": "Decisive", "Self-awareness": "Self-aware"][name] ?? name
    }

    var body: some View {
        GeometryReader { space in
            let size = min(space.size.width, space.size.height * 338 / 312)
            let scale = size / 338
            let center = CGPoint(x: space.size.width / 2, y: space.size.height / 2)
            let names = NativeLog.soulTraits
            let points = names.indices.map { i -> CGPoint in
                let angle = Double(i * 30 - 75) * .pi / 180
                return CGPoint(x: center.x + cos(angle) * 100 * scale, y: center.y + sin(angle) * 100 * scale)
            }
            ForEach(Self.corners.indices, id: \.self) { i in
                let middle = Double(i * 90 - 45)
                Path { $0.addArc(center: center, radius: 139 * scale, startAngle: .degrees(middle - 37), endAngle: .degrees(middle + 37), clockwise: false) }
                    .stroke(Journal.ink.opacity(0.35), lineWidth: 1)
                ArcLabel(text: Self.corners[i].uppercased(), center: center, radius: 150 * scale, degrees: middle)
            }
            let chosen = names.indices.filter { selected.contains(names[$0]) }.map { points[$0] }
            if chosen.count > 1 {
                let shape = Path { $0.addLines(chosen); if chosen.count == 3 { $0.closeSubpath() } }
                shape.fill(Journal.ink.opacity(chosen.count == 3 ? 0.14 : 0)).allowsHitTesting(false)
                shape.stroke(Journal.ink, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round)).allowsHitTesting(false)
            }
            ForEach(names.indices, id: \.self) { i in
                let on = selected.contains(names[i]), above = i < 3 || i > 8
                Button { choose(names[i]) } label: {
                    Circle().fill(Journal.ink).frame(width: on ? 18 : 10, height: on ? 18 : 10)
                        .frame(width: 52, height: 48)
                        .overlay(alignment: above ? .top : .bottom) {
                            Text(Self.short(names[i])).font(.journal12(on ? 800 : 600)).fixedSize()
                                .shadow(color: Journal.soul, radius: 1).shadow(color: Journal.soul, radius: 1)
                                .offset(x: [0: 4, 11: -4, 5: 6, 6: -6][i] ?? 0)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .position(points[i])
                .accessibilityLabel(names[i]).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .animation(.smooth(duration: 0.18), value: selected)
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
