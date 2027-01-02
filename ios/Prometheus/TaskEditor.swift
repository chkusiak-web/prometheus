import SwiftUI

/// What Add and Edit are working on.
struct TaskEdit {
    /// The day it opened from. Saving can still land it on the next one.
    let day: String
    /// The task as saved; nil for a new one.
    let block: [String: Any]?
    /// Opened from the planner, and goes back there.
    var fromPlanner = false
    /// The time bar's reach, in the day's app minutes. Past 1680 (4 AM) is the next day.
    let range: ClosedRange<Int>
    /// What else is on the bar.
    let busy: [TimeBar.Busy]
    let original: DayPlan.Draft
    var draft: DayPlan.Draft

    var isNew: Bool { block == nil }
    var isFixed: Bool { block.map(PlanMath.isFixed) ?? false }
    var changed: Bool { isNew ? !draft.trimmed.isEmpty : draft != original }
}

/// Add or Edit: one card in the task's colour with its name, time, kind and a check.
struct TaskEditor: View {
    @Binding var edit: TaskEdit
    @Binding var typing: Bool
    /// Whether the bar's times need "Tonight" or "Tomorrow" with them.
    let spansDays: Bool
    var strips: [JournalStrip]
    let save: () -> Void

    private static let kinds = ["mind", "body", "soul", "todo"]

    var body: some View {
        JournalStack(strips: typing ? [] : strips) {
            JournalCard(fill: Journal.pillar(edit.draft.pillar)) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 12) {
                        JournalField(text: $edit.draft.name, prompt: "New task", typing: $typing)
                        // Today's card has its time here: the same room keeps the name's lines where they were.
                        if !edit.isNew, !edit.fromPlanner {
                            Text(Journal.clock(edit.original.start)).font(.journal15(700)).lineLimit(1).hidden()
                        }
                    }
                    tagPicker
                    numbers.padding(.top, 8)
                    TimeBar(start: $edit.draft.start, length: $edit.draft.length, range: edit.range, busy: edit.busy, locked: edit.isFixed)
                        .padding(.top, 10)
                    HStack {
                        HStack(spacing: 0) { ForEach(Self.kinds, id: \.self, content: kind) }.padding(.leading, -8)
                        Spacer(minLength: 0)
                        JournalCheck(label: edit.isNew ? "Add" : "Save changes", enabled: !edit.draft.trimmed.isEmpty, action: save)
                    }
                    .padding(.top, 10)
                }
            }
            .animation(.easeOut(duration: 0.22), value: edit.draft.pillar)
        }
        .sensoryFeedback(.selection, trigger: edit.draft.pillar)
    }

    private func kind(_ name: String) -> some View {
        let on = edit.draft.pillar == name
        return Button {
            guard !on else { return }
            edit.draft.pillar = name
            edit.draft.tag = edit.original.pillar == name ? edit.original.tag : nil
        } label: {
            PillarShape(name).fill(Journal.ink.opacity(on ? 1 : 0))
                .overlay(PillarShape(name).stroke(Journal.ink, style: StrokeStyle(lineWidth: 2.4, lineJoin: .round)))
                .frame(width: 34, height: 34).frame(width: 46, height: 60).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Journal.pillarName(name)).accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Area or trait

    private var tags: (name: String, options: [String])? {
        switch edit.draft.pillar {
        case "mind": ("Area", (HabitCatalog.current?.cats ?? []).flatMap { $0.areas.map(\.n) })
        case "soul": ("Trait", NativeLog.soulTraits)
        case "body": ("Type", TaskStack.bodyTypes)
        default: nil
        }
    }

    /// Optional: what the task counts toward.
    @ViewBuilder private var tagPicker: some View {
        if let tags {
            Menu {
                Picker(tags.name, selection: $edit.draft.tag) {
                    Text("None").tag(String?.none)
                    ForEach(tags.options, id: \.self) { Text($0).tag(String?.some($0)) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(edit.draft.tag ?? tags.name).font(.journal15(700)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .heavy))
                }
                .foregroundStyle(Journal.ink).frame(height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(tags.name).accessibilityValue(edit.draft.tag ?? "None, optional")
        }
    }

    // MARK: Time

    private var numbers: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(note.isEmpty ? " " : note).font(.journal15(700)).lineLimit(1).accessibilityHidden(note.isEmpty)
            HStack {
                Text(Journal.clock(edit.draft.start)).contentTransition(.numericText())
                Spacer(minLength: 8)
                Text(Journal.length(edit.draft.length)).contentTransition(.numericText())
            }
            .font(.journal36).monospacedDigit().lineLimit(1)
        }
    }

    /// "Same time as Dentist", with the day in front when the bar runs into tomorrow.
    private var note: String {
        guard let start = edit.draft.start else { return "" }
        let end = start + edit.draft.length
        let names = edit.busy.filter { $0.start < end && start < $0.start + $0.length }.map(\.name)
        let same = names.isEmpty ? "" : "same time as " + (names.count > 2 ? "\(names.count) tasks" : names.joined(separator: " and "))
        let day = spansDays ? (start >= PlanMath.lastMinute ? "Tomorrow" : "Tonight") : ""
        let line = [day, same].filter { !$0.isEmpty }.joined(separator: ", ")
        return line.prefix(1).uppercased() + line.dropFirst()
    }
}

/// The day on a black bar. Slide it to change the start, drag the white block to move it, drag its
/// edge (or tap it) to change how long. Everything lands on a quarter hour.
struct TimeBar: View {
    struct Busy: Identifiable {
        let id: String
        let name: String
        let start: Int
        let length: Int
        let color: Color
    }

    @Binding var start: Int?
    @Binding var length: Int
    let range: ClosedRange<Int>
    let busy: [Busy]
    /// A calendar event: shown, never moved.
    var locked = false

    /// How far the day has slid, and how far the white block is from its resting place.
    @State private var slide: CGFloat = 0
    @State private var shift: CGFloat = 0
    @State private var slideFrom: CGFloat?
    @State private var shiftFrom: CGFloat?
    @State private var lengthFrom: Int?
    /// Held against an edge, the day runs on: -1 back, 1 forward.
    @State private var push = 0

    private static let scale: CGFloat = 1.2
    private static let rest: CGFloat = 60

    private var last: Int { max(range.lowerBound, range.upperBound - length) }
    private func x(_ minute: Int) -> CGFloat { CGFloat(minute - range.lowerBound) * Self.scale }
    private func minute(at x: CGFloat) -> Int {
        min(last, max(range.lowerBound, range.lowerBound + Int((x / Self.scale / 15).rounded()) * 15))
    }

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(busy) { item in
                    RoundedRectangle(cornerRadius: 6).fill(item.color)
                        .frame(width: max(4, CGFloat(item.length) * Self.scale - 2), height: 44)
                        .offset(x: Self.rest + x(item.start) - slide, y: 4)
                        .accessibilityHidden(true)
                }
                if start != nil { own(space.size.width) }
            }
            .contentShape(Rectangle())
            .onTapGesture { point in
                guard !locked else { return }
                settle(at: minute(at: (point.x + slide - Self.rest) - 7 * Self.scale))
            }
            .gesture(locked ? nil : slideGesture)
        }
        .frame(height: 52)
        .background(Journal.ink)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Journal.ink, lineWidth: 4).allowsHitTesting(false) }
        .onAppear { slide = start.map(x) ?? 0 }
        .onChange(of: start) { _, now in
            guard let now, slideFrom == nil, shiftFrom == nil, push == 0 else { return }
            withAnimation(.smooth(duration: 0.26)) { slide = x(now) }
        }
        .task(id: push) {
            while push != 0, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                slide = min(x(last) - shift, max(-shift, slide + CGFloat(push) * 3.5))
                update(minute(at: slide + shift))
            }
        }
        .sensoryFeedback(.selection, trigger: start)
        .sensoryFeedback(.selection, trigger: length)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Time")
        .accessibilityValue(Journal.clock(start) + ", " + Journal.length(length))
        .accessibilityAdjustableAction { direction in
            guard !locked else { return }
            settle(at: min(last, max(range.lowerBound, (start ?? range.lowerBound) + (direction == .increment ? 15 : -15))))
        }
        .accessibilityAction(named: "Change how long") { stepLength() }
    }

    /// The task you're editing: white, with a grip on its right edge.
    private func own(_ width: CGFloat) -> some View {
        let size = CGFloat(length) * Self.scale
        return RoundedRectangle(cornerRadius: 6).fill(.white)
            .frame(width: size, height: 44)
            .overlay(alignment: .trailing) {
                if !locked { Capsule().fill(Journal.ink).frame(width: 4, height: 18).padding(.trailing, size < 24 ? 5 : 7) }
            }
            .background { RoundedRectangle(cornerRadius: 8).fill(Journal.ink).padding(-2) }
            .frame(height: 52)
            .padding(.leading, 16).contentShape(Rectangle())
            .onTapGesture { if !locked { stepLength() } }
            .gesture(locked ? nil : moveGesture(room: width - size - 4))
            .overlay(alignment: .trailing) {
                if !locked {
                    Color.clear.frame(width: 38, height: 52).contentShape(Rectangle()).offset(x: 26)
                        .onTapGesture { stepLength() }
                        .gesture(lengthGesture)
                }
            }
            .offset(x: Self.rest + shift - 16)
    }

    private var slideGesture: some Gesture {
        DragGesture(minimumDistance: 5)
            .onChanged { value in
                let from = slideFrom ?? slide
                slideFrom = from
                slide = min(x(last), max(0, from - value.translation.width))
                update(minute(at: slide))
            }
            .onEnded { value in
                let from = slideFrom ?? slide
                slideFrom = nil
                settle(at: minute(at: min(x(last), max(0, from - value.predictedEndTranslation.width))))
            }
    }

    private func moveGesture(room: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { value in
                shiftFrom = shiftFrom ?? shift
                let wanted = (shiftFrom ?? 0) + value.translation.width
                let edge = room - Self.rest
                shift = min(max(wanted, -Self.rest + 4, -slide), edge, x(last) - slide)
                push = wanted > edge - 6 ? 1 : wanted < -44 ? -1 : 0
                update(minute(at: slide + shift))
            }
            .onEnded { _ in
                shiftFrom = nil
                push = 0
                settle(at: minute(at: slide + shift))
            }
    }

    private var lengthGesture: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { value in
                let from = lengthFrom ?? length
                lengthFrom = from
                let most = min(max(180, from), range.upperBound - (start ?? range.lowerBound))
                let next = min(most, max(15, PlanMath.snap(Double(from) + Double(value.translation.width / Self.scale))))
                if next != length { length = next }
            }
            .onEnded { _ in lengthFrom = nil }
    }

    private func update(_ minute: Int) { if start != minute { start = minute } }

    private func settle(at minute: Int) {
        update(minute)
        withAnimation(.smooth(duration: 0.26)) { slide = x(minute); shift = 0 }
    }

    /// 15, 30, 45, 60, then around again.
    private func stepLength() {
        let room = range.upperBound - (start ?? range.lowerBound)
        length = [15, 30, 45, 60].first { $0 > length && $0 <= room } ?? 15
    }
}
