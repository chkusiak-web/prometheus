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

    /// Whether this task, from this source, is waiting in the stack.
    func isStacked(_ label: String, source: TaskStack.Source) -> Bool {
        stack.contains { TaskStack.Source($0["source"]) == source && TaskStack.label($0) == label }
    }

    func removeFromStack(_ id: String) {
        update { root in
            var stack = TaskStack.items(root)
            TaskStack.remove(&stack, id: id)
            root[TaskStack.key] = stack
        }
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

/// The round "+" that sends a task row to the stack. A tick once the task is in there.
struct StackAddButton: View {
    let label: String
    var added = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: added ? "checkmark" : "plus").font(.system(size: 15, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(added ? Palette.ink : .white)
                .frame(width: 40, height: 40)
                .background(added ? Palette.bone : Palette.ink, in: Circle())
                .frame(width: 48, height: 48).contentShape(Circle())
        }
        .buttonStyle(.plain).disabled(added)
        .accessibilityLabel(added ? "\(label), in your stack" : "Add \(label) to stack")
    }
}

/// A row in a paper list sheet: name, an optional small line under it, a trailing "+", a hairline below.
struct StackListRow: View {
    let title: String
    var meta: String? = nil
    /// The pillar dot in front (Hero goals).
    var dot: Color? = nil
    var height: CGFloat = 56
    let added: Bool
    var tap: (() -> Void)? = nil
    let add: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button { tap?() } label: {
                HStack(spacing: 12) {
                    if let dot { Circle().fill(dot).frame(width: 10, height: 10) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.paper15()).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                        if let meta { Text(meta).font(.paper13(500)).foregroundStyle(Palette.muted) }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(.plain).allowsHitTesting(tap != nil)
            StackAddButton(label: title, added: added, action: add)
        }
        .padding(.vertical, 4).frame(minHeight: height)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.stone).frame(height: 1) }
    }
}

// MARK: Tray pills

/// One task pill in a planner's tray. Tap places it in the next free slot; touch and hold, then drag
/// it onto the timeline. `outlined` is a task carried over from today.
struct TrayPill: View {
    let label: String
    let minutes: Int
    let pillar: String?
    var outlined = false
    var lifted = false

    var body: some View {
        let color = Palette.task(pillar)
        HStack(spacing: 6) {
            Text(label).font(.paper13()).lineLimit(1).minimumScaleFactor(0.85)
            Text(TodayFormat.length(minutes)).font(.paper13(500)).opacity(0.8).lineLimit(1).layoutPriority(1)
        }
        .padding(.horizontal, 13).frame(minHeight: 34)
        .foregroundStyle(outlined ? .white : Palette.taskInk(pillar))
        .background(outlined ? (lifted ? Palette.ink : .clear) : color, in: Capsule())
        .overlay { if outlined { Capsule().strokeBorder(pillar == "todo" ? Color(hex: "#8B857C") : color, lineWidth: 1.5) } }
        .rotationEffect(.degrees(lifted ? -3 : 0)).scaleEffect(lifted ? 1.06 : 1)
        .shadow(color: .black.opacity(lifted ? 0.6 : 0), radius: 12, y: 10)
        .contentShape(Capsule())
    }
}

/// Touch and hold (0.35 s), then drag. Reports the drag's translation and its location in global
/// coordinates; both are nil at the end when the hold was cancelled. A swipe that starts on the view
/// still scrolls: on iOS 18+ the hold is a UIKit long press, which scrolling beats when the finger moves first.
struct HoldToDrag: ViewModifier {
    let began: () -> Void
    let changed: (CGSize, CGPoint) -> Void
    let ended: (CGSize?, CGPoint?) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(HoldRecognizer(began: began, changed: changed, ended: ended))
        } else {
            content.gesture(
                LongPressGesture(minimumDuration: 0.35)
                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
                    .onChanged { value in
                        guard case .second(true, let drag) = value else { return }
                        began()
                        if let drag { changed(drag.translation, drag.location) }
                    }
                    .onEnded { value in
                        guard case .second(true, let drag) = value else { ended(nil, nil); return }
                        ended(drag?.translation ?? .zero, drag?.location)
                    }
            )
        }
    }
}

@available(iOS 18.0, *)
private struct HoldRecognizer: UIGestureRecognizerRepresentable {
    let began: () -> Void
    let changed: (CGSize, CGPoint) -> Void
    let ended: (CGSize?, CGPoint?) -> Void

    final class Coordinator { var start: CGPoint = .zero }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.35
        recognizer.allowableMovement = 10
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let point = recognizer.location(in: nil)
        let translation = CGSize(width: point.x - context.coordinator.start.x, height: point.y - context.coordinator.start.y)
        switch recognizer.state {
        case .began:
            context.coordinator.start = point
            began()
        case .changed:
            changed(translation, point)
        case .ended:
            ended(translation, point)
        case .cancelled, .failed:
            ended(nil, nil)
        default:
            break
        }
    }
}

// MARK: The task sheet

/// Write your own task: a name and a pillar are enough to add it. Area and length come up with the
/// pillar; area is optional and length starts at 30 minutes. Every task goes to the stack; a time comes later.
struct TaskSheet: View {
    @Environment(\.dismiss) private var dismiss
    let log: NativeLog
    /// Set to write tomorrow's soul quest instead: no pillar choice, and the task is handed back here.
    var quest: ((_ name: String, _ trait: String, _ minutes: Int) -> Void)? = nil
    @State private var name = ""
    @State private var pillar: String?
    @State private var sub: String?
    @State private var minutes: Int? = TaskDraft.defaultMinutes

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var kind: String? { quest == nil ? pillar : "soul" }
    /// What comes up once a pillar is picked. A to-do has none and goes straight to length.
    private var subcategories: [String] {
        switch kind {
        case "mind": (HabitCatalog.current?.cats ?? []).flatMap { $0.areas.map(\.n) }
        case "soul": NativeLog.soulTraits
        case "body": TaskStack.bodyTypes
        default: []
        }
    }

    var body: some View {
        PSheetShell {
            PHeadlineField(text: $name)
        } content: {
            if quest == nil { PPillarTiles(pillar: $pillar) }
            if let kind, !subcategories.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    PSectionLabel(text: kind == "mind" ? "Area" : kind == "soul" ? "Trait" : "Type")
                    PFlow(spacing: 6) {
                        ForEach(subcategories, id: \.self) { item in chip(item, pillar: kind) }
                    }
                }
                .transition(.opacity)
            }
            if kind != nil {
                VStack(alignment: .leading, spacing: 8) {
                    PSectionLabel(text: "Length")
                    PTimeBoxes(length: $minutes)
                }
                .transition(.opacity)
            }
        } footer: {
            if kind != nil {
                PPrimaryButton(title: quest == nil ? "Add to stack" : "Set quest", enabled: TaskDraft.ready(name: name, pillar: kind), action: save)
                    .transition(.opacity)
            }
        }
        .environment(\.colorScheme, .light)
        .ignoresSafeArea(.keyboard)
        .animation(.smooth(duration: 0.2), value: kind)
        .onChange(of: pillar) { _, _ in
            sub = nil
            hideKeyboard()
        }
        .onChange(of: sub) { _, now in if now != nil { hideKeyboard() } }
        .sensoryFeedback(.selection, trigger: sub)
    }

    /// The next choices come up where the keyboard is.
    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func chip(_ item: String, pillar: String) -> some View {
        let on = sub == item
        // Optional: tap again to clear.
        return Button { sub = on ? nil : item } label: {
            Text(item).font(.paper13()).lineLimit(1)
                .padding(.horizontal, 11).frame(minHeight: 34)
                .foregroundStyle(on ? Palette.taskInk(pillar) : Palette.ink)
                .background(on ? Palette.task(pillar) : .clear, in: Capsule())
                .overlay { if !on { Capsule().strokeBorder(Palette.stone, lineWidth: 1.5) } }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func save() {
        guard TaskDraft.ready(name: name, pillar: kind), let kind else { return }
        let minutes = minutes ?? TaskDraft.defaultMinutes
        if let quest {
            quest(trimmed, sub ?? "Courage", minutes)
            dismiss()
        } else if log.addToStack(trimmed, pillar: kind, source: .own(pillar: kind, sub: sub), minutes: minutes) {
            dismiss()
        }
    }
}
