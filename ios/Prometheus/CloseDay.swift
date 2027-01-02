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
    @State private var traits: [String: Int] = [:]
    @FocusState private var writing: Bool

    private var today: String { BodyDate.today }
    private var day: [String: Any] { log.dayMap[today] ?? [:] }
    private var rating: Int? { day["rating"] as? Int }

    var body: some View {
        JournalStack(strips: typing ? [] : strips) {
            Group { if step == 1 { question } else { triangle } }
                .id(step).transition(.deckFront(step == 1 ? Deck.Face("today", "Today", rating.map { "\($0) of 5" } ?? "Not answered")
                                                 : Deck.Face("triangle", "Triangle", "\(traits.count) of 3"))).zIndex(Deck.level)
        }
        .onAppear {
            reflection = day["reflection"] as? String ?? ""
            traits = Triangle.read(day)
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

    private func go(_ to: Int) {
        Deck.shuffle()
        withAnimation(.deckAround) { step = to }
    }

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
                          prompt: Text("Where did \((log.trainingTraits(today).first ?? "courage").lowercased()) show up?").foregroundStyle(Journal.ink.opacity(0.45)),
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
                    Text(traits.isEmpty ? "Which three were you today?" : NativeLog.soulTraits.filter { traits[$0] != nil }.map(TraitChart.short).joined(separator: ", "))
                        .font(.journal28()).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                    Text("\(traits.count) of 3").font(.journal15(700)).lineLimit(1).layoutPriority(1)
                }
                TraitChart(selected: Set(traits.keys), levels: traits) { name in
                    traits = Triangle.tap(name, in: traits)
                }
                .padding(.horizontal, -20)
                HStack {
                    Button {
                        traits = [:]
                        log.updateDay(today) { Triangle.write(nil, to: &$0) }
                        planTomorrow()
                    } label: {
                        Text("Skip").font(.journal15(700)).frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(JournalPress())
                    Spacer(minLength: 0)
                    Text(TraitChart.scale).font(.journal12()).lineLimit(1)
                    Spacer(minLength: 0)
                    JournalCheck(label: "Save triangle", enabled: traits.count == 3, action: planTomorrow)
                }
            }
        }
    }
}
