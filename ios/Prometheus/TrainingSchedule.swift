import SwiftUI

/// The training year, a week at a time: what each day is, swapping two days, and saving one for later.
struct TrainingSchedule: View {
    @Environment(\.dismiss) private var dismiss
    let log: NativeLog
    let today: String
    @State private var toast: JournalToast?
    @State private var week: Int?
    @State private var open: Int?
    /// The session that's changing places.
    @State private var moving: Int?

    private var dates: [String] { NativeTraining.dates(in: log.root, today: today) }
    private var active: Int? { log.decode(log.root["run"], as: NativeRun.self)?.bodySession }
    private var done: Set<Int> {
        Set(log.workouts.compactMap { workout in
            guard let record = log.decode(workout, as: NativeRun.self), record.endedAt != nil,
                  record.ex.contains(where: { $0.sets.contains { $0.done && $0.r > 0 } }) else { return nil }
            return record.bodySession
        })
    }

    var body: some View {
        let dates = dates, done = done, active = active
        let ordered = dates.indices.sorted { dates[$0] < dates[$1] }
        let now = max(0, (ordered.lastIndex { dates[$0] <= today } ?? 0) / 7), shown = week ?? now
        JournalPage(moving != nil ? "Swap with" : shown == now ? "This week" : shown == 52 ? "Last day" : "Week \(shown + 1)",
                    toast: $toast, close: { if moving != nil { withAnimation(.smooth(duration: 0.3)) { moving = nil } } else { dismiss() } }) {
            if moving == nil {
                arrow("Week before", "chevron.left", to: shown - 1)
                arrow("Week after", "chevron.right", to: shown + 1)
            }
        } content: {
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    if let moving {
                        ForEach(ordered.filter { dates[$0] >= today && $0 != moving && !done.contains($0) && $0 != active }, id: \.self) { other in
                            Button { swap(moving, other) } label: {
                                line(other, dates[other]) { Image(systemName: "arrow.left.arrow.right").font(.system(size: 15, weight: .bold)) }
                            }
                            .buttonStyle(JournalPress()).accessibilityHint("Swaps the two days")
                        }
                    } else {
                        ForEach(ordered.dropFirst(shown * 7).prefix(7), id: \.self) { index in
                            day(index, dates[index], done: done.contains(index),
                                canSwap: log.root["bodyWeek"] != nil && !done.contains(index) && index != active)
                        }
                        let run = TaskStack.Source.own(pillar: "body", sub: "Cardio")
                        Button { save("Easy run", run, 30) } label: {
                            JournalLine(name: "Easy run", detail: "Any day · 30 min") {
                                Image(systemName: log.isStacked("Easy run", source: run) ? "checkmark" : "plus").font(.system(size: 17, weight: .bold))
                            }
                        }
                        .buttonStyle(JournalPress()).accessibilityHint("Saves it for later")
                    }
                }
                .padding(.bottom, 24)
            }
            .id(moving ?? -1)
        }
        .sensoryFeedback(.selection, trigger: shown)
    }

    private func arrow(_ label: String, _ icon: String, to target: Int) -> some View {
        JournalRound(label: label, icon: .symbol(icon)) { week = target; open = nil; toast = nil }
            .opacity((0...52).contains(target) ? 1 : 0.3).disabled(!(0...52).contains(target))
    }

    private func line<End: View>(_ index: Int, _ date: String, @ViewBuilder end: () -> End) -> some View {
        let session = NativeTraining.session(index)
        let when = date == today ? "Today" : (BodyDate.date(date) ?? Date()).formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        return JournalLine(name: session?.name ?? "Session", detail: when + (session.map { " · " + Journal.length($0.minutes) } ?? ""), end: end)
    }

    /// Tap a day to see what's in it, save it for later or move it.
    @ViewBuilder private func day(_ index: Int, _ date: String, done: Bool, canSwap: Bool) -> some View {
        if let session = NativeTraining.session(index) {
            let expanded = open == index, source = TaskStack.Source.workout(session: index)
            Button { withAnimation(.smooth(duration: 0.2)) { open = expanded ? nil : index } } label: {
                line(index, date) {
                    if done { Image(systemName: "checkmark").font(.system(size: 17, weight: .bold)).foregroundStyle(Journal.pillar("body")).accessibilityLabel("Done") }
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).rotationEffect(.degrees(expanded ? 180 : 0))
                }
            }
            .buttonStyle(JournalPress()).accessibilityHint(expanded ? "Hides what’s in it" : "Shows what’s in it")
            if expanded {
                VStack(alignment: .leading, spacing: 10) {
                    switch session {
                    case .lift(_, let lifts):
                        ForEach(lifts.indices, id: \.self) { item in
                            HStack(spacing: 12) {
                                Text(lifts[item].name)
                                Spacer(minLength: 0)
                                Text("\(lifts[item].count) × \(lifts[item].minimum)–\(lifts[item].maximum)").foregroundStyle(Journal.muted)
                            }
                            .lineLimit(1)
                        }
                    case .recovery(_, let notes):
                        Text(notes).lineSpacing(4)
                    }
                    HStack(spacing: 10) {
                        JournalPill(text: log.isStacked(session.name, source: source) ? "Saved" : "Save for later") { save(session.name, source, session.minutes) }
                        if canSwap {
                            JournalPill(text: "Swap days") { toast = nil; withAnimation(.smooth(duration: 0.3)) { moving = index } }
                        }
                    }
                    .padding(.top, 8)
                }
                .font(.journal15()).padding(20).frame(maxWidth: .infinity, alignment: .leading)
                .background(Journal.card, in: RoundedRectangle(cornerRadius: 24))
                .padding(.vertical, 12).transition(.opacity)
            }
        }
    }

    private func save(_ name: String, _ source: TaskStack.Source, _ minutes: Int) {
        if let message = log.toggleSaved(name, pillar: "body", source: source, minutes: minutes) { toast = message }
    }

    private func swap(_ a: Int, _ b: Int) {
        let before = log.root["bodyWeek"]
        var next = dates
        next.swapAt(a, b)
        guard log.update({ $0["bodyWeek"] = next }) else { return }
        withAnimation(.smooth(duration: 0.3)) { moving = nil; open = nil }
        toast = JournalToast(text: "Days swapped") { log.update { $0["bodyWeek"] = before } }
    }
}
