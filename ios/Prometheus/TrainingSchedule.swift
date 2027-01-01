import SwiftUI

/// The training year, a week at a time: what each day is, swapping two days, and saving one for later.
struct TrainingSchedule: View {
    @Environment(\.dismiss) private var dismiss
    let log: NativeLog
    let today: String
    @State private var week: Int?
    @State private var selected: Int?

    private var dates: [String] { NativeTraining.dates(in: log.root, today: today) }
    private var ordered: [Int] {
        let dates = dates
        return dates.indices.sorted { dates[$0] < dates[$1] }
    }
    private var displayedWeek: Int {
        let dates = dates
        return week ?? max(0, (ordered.lastIndex { dates[$0] <= today } ?? 0) / 7)
    }
    private var saved: Set<Int> {
        Set(log.workouts.compactMap { workout in
            guard let record = log.decode(workout, as: NativeRun.self), record.endedAt != nil,
                  record.ex.contains(where: { $0.sets.contains { $0.done && $0.r > 0 } }) else { return nil }
            return record.bodySession
        })
    }
    private var active: Int? { log.decode(log.root["run"], as: NativeRun.self)?.bodySession }

    var body: some View {
        let dates = dates
        let saved = saved
        let active = active
        let week = displayedWeek
        let current = max(0, (ordered.lastIndex { dates[$0] <= today } ?? 0) / 7)
        return PSheetShell {
            HStack(alignment: .bottom, spacing: 0) {
                PSheetTitle(kicker: week == 52 ? "Body · day 365" : "Body · week \(week + 1)",
                            title: week == current ? "This week" : week == 52 ? "Last day" : "Week \(week + 1)")
                Spacer(minLength: 4)
                weekButton("Previous week", "chevron.left", to: week - 1)
                weekButton("Next week", "chevron.right", to: week + 1)
            }
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(ordered.dropFirst(week * 7).prefix(7)), id: \.self) { index in
                    if let session = NativeTraining.session(index) {
                        sessionRow(session, index: index, date: dates[index], done: saved.contains(index),
                                   canSwap: log.root["bodyWeek"] != nil && !saved.contains(index) && index != active)
                    }
                }
                let run = TaskStack.Source.own(pillar: "body", sub: "Cardio")
                StackListRow(title: "Easy run", meta: "Any day · 30 min", added: log.isStacked("Easy run", source: run)) {
                    log.addToStack("Easy run", pillar: "body", source: run, minutes: 30)
                }
            }
        } footer: { EmptyView() }
        .stackToast()
        .popupSheet(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            PSheet(kicker: NativeTraining.session(selected ?? 0)?.name ?? "Session", title: "Swap dates") {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(ordered.filter { dates[$0] >= today && $0 != selected && !saved.contains($0) && $0 != active }, id: \.self) { target in
                        PRow(title: NativeTraining.session(target)?.name ?? "Session", meta: TodayFormat.headDate(dates[target]), divided: true) {
                            PRoundAction(label: "Swap with \(NativeTraining.session(target)?.name ?? "session")",
                                         systemImage: "arrow.left.arrow.right") {
                                if let selected {
                                    var next = dates
                                    next.swapAt(selected, target)
                                    if log.update({ $0["bodyWeek"] = next }) { self.selected = nil }
                                }
                            }
                        }
                    }
                    Rectangle().fill(Palette.stone).frame(height: 1)
                }
            }
        }
    }

    @State private var open: Set<Int> = []

    private func weekButton(_ label: String, _ image: String, to target: Int) -> some View {
        Button { week = target } label: {
            Image(systemName: image).font(.system(size: 13, weight: .bold))
                .frame(width: 32, height: 32).background(Palette.bone, in: Circle())
                .frame(width: 40, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
        .opacity((0...52).contains(target) ? 1 : 0.35).disabled(!(0...52).contains(target))
    }

    private static func shortDate(_ key: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d"
        return formatter.string(from: BodyDate.date(key) ?? Date())
    }

    /// Tap a row to see the session and swap its date; "+" sends it to the stack.
    private func sessionRow(_ session: TrainingDay, index: Int, date: String, done: Bool, canSwap: Bool) -> some View {
        let expanded = open.contains(index)
        let source = TaskStack.Source.workout(session: index)
        let minutes = session.minutes
        return VStack(alignment: .leading, spacing: 0) {
            StackListRow(title: session.name,
                         meta: Self.shortDate(date) + " · " + (done ? "Done" : TodayFormat.length(minutes)),
                         added: log.isStacked(session.name, source: source),
                         tap: { withAnimation(.smooth(duration: 0.2)) { if expanded { open.remove(index) } else { open.insert(index) } } }) {
                log.addToStack(session.name, pillar: "body", source: source, minutes: minutes)
            }
            .accessibilityHint(expanded ? "Hides the session" : "Shows the session")
            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    switch session {
                    case .lift(_, let lifts):
                        ForEach(lifts.indices, id: \.self) { item in
                            let lift = lifts[item]
                            HStack {
                                Text(lift.name).font(.prometheusSmall)
                                Spacer()
                                Text("\(lift.count) × \(lift.minimum)–\(lift.maximum)").font(.prometheusSmall).foregroundStyle(Palette.muted)
                            }
                        }
                    case .recovery(_, let notes):
                        Text(notes).font(.prometheusSmall).foregroundStyle(Palette.muted)
                    }
                    if canSwap {
                        Button { selected = index } label: {
                            Label("Swap dates", systemImage: "arrow.left.arrow.right").font(.prometheus(14, .bold))
                                .padding(.horizontal, 14).frame(minHeight: 40).background(Palette.paper, in: Capsule())
                        }
                        .buttonStyle(.plain).padding(.top, 4)
                    }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.bone, in: RoundedRectangle(cornerRadius: 14))
                .padding(.vertical, 12)
            }
        }
    }

}
