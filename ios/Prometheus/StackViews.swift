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

    /// Saves a task for later, or takes it back off. Returns the message to show, with its undo.
    func toggleSaved(_ label: String, pillar: String, source: TaskStack.Source, minutes: Int) -> JournalToast? {
        let before = root[TaskStack.key]
        let waiting = stack.first { TaskStack.Source($0["source"]) == source && TaskStack.label($0) == label }.flatMap(TaskStack.id)
        guard update({ root in
            var stack = TaskStack.items(root)
            if let waiting { TaskStack.remove(&stack, id: waiting) } else {
                TaskStack.add(&stack, label: label, pillar: pillar, source: source, minutes: minutes)
            }
            root[TaskStack.key] = stack
        }) else { return nil }
        return JournalToast(text: waiting == nil ? "Saved for later" : "Taken off") { self.update { $0[TaskStack.key] = before } }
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

// MARK: Hold to drag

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
