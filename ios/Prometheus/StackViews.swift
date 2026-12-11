import SwiftUI

// MARK: Store

extension NativeLog {
    var stack: [[String: Any]] { TaskStack.items(root) }

    /// Adds a task to the stack and says so ("Added to stack" or "Already in stack").
    @discardableResult
    @MainActor func addToStack(_ label: String, pillar: String, source: TaskStack.Source, minutes: Int?) -> Bool {
        var result = TaskStack.AddResult.duplicate
        let saved = update { root in
            var stack = TaskStack.items(root)
            result = TaskStack.add(&stack, label: label, pillar: pillar, source: source, minutes: minutes)
            root[TaskStack.key] = stack
        }
        guard saved else { return false }
        if case .added = result { StackNotice.shared.show("Added to stack", added: true); return true }
        StackNotice.shared.show("Already in stack", added: false)
        return false
    }

    func removeFromStack(_ id: String) {
        update { root in
            var stack = TaskStack.items(root)
            TaskStack.remove(&stack, id: id)
            root[TaskStack.key] = stack
        }
    }

    /// Places a stack task on `day` (at `minute`, or the next free slot) and takes it off the stack,
    /// in one save. Says so when the day has no room.
    @discardableResult
    @MainActor func placeFromStack(_ id: String, on day: String, at minute: Int? = nil) -> Bool {
        var placed = false
        let now = BodyDate.minutes(Date())
        let from = day == BodyDate.today ? max(5 * 60, now + (now < 240 ? 1440 : 0)) : 7 * 60
        update { root in
            var stack = TaskStack.items(root)
            var days = root["days"] as? [String: [String: Any]] ?? [:]
            var entry = days[day] ?? [:]
            var blocks = entry["blocks"] as? [[String: Any]] ?? []
            placed = TaskStack.place(&stack, id: id, into: &blocks, at: minute, from: from)
            guard placed else { return }
            entry["blocks"] = blocks
            days[day] = entry
            root["days"] = days
            root[TaskStack.key] = stack
        }
        if !placed { StackNotice.shared.show("No free slot left today", added: false) }
        return placed
    }
}

// MARK: Toast

/// The "Added to stack" note. Shared, so a sheet and the screen under it show the same one.
@MainActor @Observable
final class StackNotice {
    static let shared = StackNotice()
    private(set) var text: String?
    private(set) var count = 0
    private(set) var added = 0

    func show(_ text: String, added: Bool) {
        withAnimation(.snappy) { self.text = text }
        count += 1
        if added { self.added += 1 }
        let shown = count
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))
            if self.count == shown { withAnimation(.snappy) { self.text = nil } }
        }
    }
}

private struct StackToast: ViewModifier {
    @State private var notice = StackNotice.shared
    var bottom: CGFloat

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let text = notice.text {
                    Label(text, systemImage: text == "Added to stack" ? "tray.and.arrow.down.fill" : "tray.fill")
                        .font(.prometheusSmallBold).foregroundStyle(.white)
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .background(Palette.charcoal, in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
                        .padding(.bottom, bottom)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .allowsHitTesting(false)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            .sensoryFeedback(.success, trigger: notice.added)
            .sensoryFeedback(.warning, trigger: notice.count) { _, _ in notice.text != "Added to stack" }
    }
}

extension View {
    /// Shows the stack's "Added to stack" note over this view.
    func stackToast(bottom: CGFloat = 16) -> some View { modifier(StackToast(bottom: bottom)) }
}

/// The round "+" that sends a task row to the stack.
struct StackAddButton: View {
    let label: String
    var fill: Color = Palette.ink
    var ink: Color = .white
    let action: () -> Void

    var body: some View {
        PRoundAction(label: "Add \(label) to stack", systemImage: "plus", fill: fill, ink: ink, action: action)
    }
}

// MARK: The pill row

/// The stack as a pill row: "+ New" first, then each task in its pillar color.
/// Tap a pill to place it in the next free slot. Touch and hold, then drag it onto the timeline
/// to place it at a time (`drop` gets the global point; it returns false to send the pill back).
/// Touch and hold without moving to delete it.
struct StackRow: View {
    let log: NativeLog
    var dark = false
    /// Tasks already placed in an unsaved plan (Plan tomorrow); hidden here.
    var hidden: Set<String> = []
    let place: (String) -> Void
    var drop: ((String, CGPoint) -> Bool)? = nil
    @State private var writing = false
    @State private var dragging: (id: String, offset: CGSize)?
    @State private var deleting: (id: String, label: String)?
    @State private var lifts = 0
    @State private var held: String?

    var body: some View {
        let items = log.stack.filter { !hidden.contains(TaskStack.id($0) ?? "") }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { writing = true } label: {
                    Text("+ New").font(.prometheus(13, .bold))
                        .padding(.horizontal, 14).frame(minHeight: 36)
                        .foregroundStyle(dark ? .white : Palette.ink)
                        .overlay(Capsule().strokeBorder(dark ? .white.opacity(0.4) : Palette.ink.opacity(0.5),
                                                        style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                        .frame(minHeight: 44).contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("New task for the stack")
                if items.isEmpty {
                    Text("Your stack is empty. Tap + on any task.").font(.prometheusCaption)
                        .foregroundStyle(dark ? TodayPalette.pastText : Palette.muted)
                        .lineLimit(1)
                }
                ForEach(items.compactMap { item in TaskStack.id(item).map { ($0, item) } }, id: \.0) { id, item in
                    pill(id: id, item: item)
                }
            }
            .padding(.horizontal, 2)
        }
        .scrollClipDisabled()
        .scrollDisabled(dragging != nil)
        .frame(height: 44)
        .zIndex(dragging == nil ? 0 : 10)
        .sensoryFeedback(.impact(weight: .medium), trigger: lifts)
        .sheet(isPresented: $writing) { NewStackTask(log: log) }
        .confirmationDialog("Delete “\(deleting?.label ?? "")” from the stack?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { target in
            Button("Delete", role: .destructive) { log.removeFromStack(target.id) }
        }
    }

    private func pill(id: String, item: [String: Any]) -> some View {
        let pillar = item["pillar"] as? String
        let fill = pillar == "todo" || pillar == nil ? (dark ? Color.white.opacity(0.18) : Palette.muted) : Palette.pillar(pillar)
        let ink: Color = pillar == "soul" ? Palette.ink : .white
        let label = TaskStack.label(item)
        let lifted = dragging?.id == id
        return HStack(spacing: 6) {
            Text(label).font(.prometheus(13, .bold)).lineLimit(1)
            Text(TodayFormat.length(TaskStack.minutes(item))).font(.prometheus(11, .semibold)).opacity(0.8)
        }
        .padding(.horizontal, 14).frame(minHeight: 36)
        .foregroundStyle(ink)
        .background(fill, in: Capsule())
        .frame(minHeight: 44).contentShape(Capsule())
        .scaleEffect(lifted ? 1.06 : 1)
        .shadow(color: .black.opacity(lifted ? 0.3 : 0), radius: 10, y: 6)
        .offset(lifted ? dragging!.offset : .zero)
        .zIndex(lifted ? 1 : 0)
        .onTapGesture {
            // Letting go after a hold also ends a tap: that one is not a tap.
            if held == id { held = nil } else { place(id) }
        }
        .gesture(
            // Hold, then drag onto the timeline; hold and let go without moving to delete.
            LongPressGesture(minimumDuration: 0.35)
                .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
                .onChanged { value in
                    guard case .second(true, let drag) = value else { return }
                    if dragging == nil { dragging = (id, .zero); held = id; lifts += 1 }
                    if let drag { dragging = (id, drag.translation) }
                }
                .onEnded { value in
                    Task { try? await Task.sleep(for: .milliseconds(400)); if held == id { held = nil } }
                    let moved = dragging.map { hypot($0.offset.width, $0.offset.height) > 12 } ?? false
                    guard case .second(true, let drag) = value else { dragging = nil; return }
                    if moved, let drag, let drop, drop(id, drag.location) {
                        dragging = nil
                    } else if !moved {
                        dragging = nil
                        deleting = (id, label)
                    } else {
                        withAnimation(.snappy) { dragging = nil }
                    }
                }
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(label), \(TodayFormat.length(TaskStack.minutes(item)))")
        .accessibilityHint("Places it in the next free slot. Touch and hold to drag it onto the timeline.")
        .accessibilityAction(named: "Delete") { log.removeFromStack(id) }
    }
}

// MARK: Write your own

struct NewStackTask: View {
    @Environment(\.dismiss) private var dismiss
    let log: NativeLog
    @State private var name = ""
    @State private var pillar = "mind"
    @State private var minutes = 30
    @FocusState private var focused: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        PSheet(kicker: "Task stack", title: "New task", detents: [.height(400), .large]) {
            TextField("What needs doing?", text: $name)
                .font(.prometheusBody).padding(.horizontal, 14).frame(minHeight: 52)
                .background(Palette.bone, in: RoundedRectangle(cornerRadius: 14))
                .focused($focused).submitLabel(.done).onSubmit(save)
            HStack(spacing: 6) {
                ForEach([("mind", "Mind"), ("body", "Body"), ("soul", "Soul"), ("todo", "To-do")], id: \.0) { value, title in
                    PPill(title: title, on: pillar == value,
                          color: value == "todo" ? Palette.muted : Palette.pillar(value),
                          onInk: value == "soul" ? Palette.ink : .white) { pillar = value }
                }
            }
            HStack(spacing: 6) {
                ForEach([15, 30, 60], id: \.self) { value in
                    PPill(title: TodayFormat.length(value), on: minutes == value) { minutes = value }
                }
            }
        } footer: {
            PPrimaryButton(title: "Add to stack", enabled: !trimmed.isEmpty, action: save)
        }
        .onAppear { focused = true }
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        if log.addToStack(trimmed, pillar: pillar, source: .custom, minutes: minutes) { dismiss() }
    }
}
