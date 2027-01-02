import SwiftUI

// How the app moves: every screen is a hand of cards. New cards come up from below and the old ones
// fall back; a finished card is flung off and the one under it slides up into its place. Quick, no bounce.
// Cards only ever move, turn, scale evenly or get uncovered, so their letters are never stretched.

/// What the next move looks like. Set right before the change that animates it.
@MainActor enum Deck {
    /// What a strip says, for its card to show as it opens.
    struct Face {
        let id: String
        let name: String
        let value: String
        let fill: Color
        init(_ id: String, _ name: String, _ value: String = "", fill: Color = Journal.bone) {
            self.id = id; self.name = name; self.value = value; self.fill = fill
        }
    }

    enum Side { case right, left }
    /// `strip` slides up from where it is, under a card being flung off. `shuffle` slides out of the stack,
    /// around its side, and back in on top.
    enum Entry { case strip, shuffle, from(Side) }
    enum Exit { case under, fling(Side) }

    nonisolated static let time = 0.3
    /// Each card further back starts this much later.
    nonisolated static let stagger = 0.035
    nonisolated static let whole = time + 4 * stagger
    /// Out, around and back in takes a little longer than a plain move.
    nonisolated static let shuffleTime = time * 1.8
    nonisolated private static let curve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.22, y: 0.8), endControlPoint: UnitPoint(x: 0.2, y: 1))

    /// Going deeper (Today to Edit), or coming back.
    fileprivate(set) static var forward = true
    /// The front card itself becomes the next screen's card.
    fileprivate(set) static var growing = false
    fileprivate(set) static var entry = Entry.strip
    fileprivate(set) static var exit = Exit.under
    /// Stacks front cards: a flung card passes over the next one, a raised strip over the old one.
    private(set) static var level = 0.0
    /// Which full page moves: 1 rises over and drops off, 0 waits underneath.
    static var topLayer = 1
    static var tabForward = true
    /// Where each strip was last seen, so its card can grow from there.
    static var strips: [String: CGRect] = [:]
    /// How tall Today's front card is.
    static var frontHeight: CGFloat = 276
    private static var turns = 0

    /// How much of a move is left, 0 to 1, for the card `index` places back.
    nonisolated static func left(_ progress: Double, entering: Bool, index: Int = 0, over duration: Double = whole) -> Double {
        let gone = (entering ? 1 - progress : progress) * duration - Double(min(index, 4)) * stagger
        let eased = curve.value(at: min(1, max(0, gone / time)))
        return entering ? 1 - eased : eased
    }

    /// Before changing screens.
    static func screen(forward: Bool, growing: Bool = false) {
        self.forward = forward
        self.growing = growing
    }

    /// How far along part of a move is, smoothly, between two points in it.
    nonisolated static func part(_ done: Double, _ from: Double, _ to: Double, _ shape: UnitCurve = .easeInOut) -> Double {
        shape.value(at: min(1, max(0, (done - from) / (to - from))))
    }

    /// Before bringing a tapped strip to the front.
    static func shuffle() { turn(entry: .shuffle) }

    /// Before changing a stack's front card.
    static func turn(_ exit: Exit = .under, entry: Entry = .strip) {
        self.exit = exit
        self.entry = entry
        if case .fling = exit { level -= 1 } else { level += 1 }
        turns += 1
        let turn = turns
        // A card that changes by itself later isn't flung.
        DispatchQueue.main.asyncAfter(deadline: .now() + shuffleTime + 0.2) {
            if turn == turns { self.exit = .under; self.entry = .strip }
        }
    }
}

extension Animation {
    static var deck: Animation { .timingCurve(0.22, 0.8, 0.2, 1, duration: Deck.time) }
    /// The rest of the stack during a shuffle: it closes up once the tapped card is out from under it.
    static var deckAround: Animation { .deck.delay(Deck.shuffleTime * 0.34) }
}

// MARK: Changing screens

/// The move a screen is in the middle of, for its cards to follow.
struct DeckMotion: Equatable {
    var progress = 0.0
    var entering = true
    /// Falling back behind the new screen, rather than rising over the old one.
    var under = false
    var growing = false
}

private struct DeckMotionKey: EnvironmentKey { static let defaultValue = DeckMotion() }
private struct ClosePageKey: EnvironmentKey { static let defaultValue: () -> Void = {} }

extension EnvironmentValues {
    var deck: DeckMotion {
        get { self[DeckMotionKey.self] }
        set { self[DeckMotionKey.self] = newValue }
    }
    /// Drops the page a `deckCover` raised.
    var closePage: () -> Void {
        get { self[ClosePageKey.self] }
        set { self[ClosePageKey.self] = newValue }
    }
}

private struct DeckScreen: ViewModifier, Animatable {
    var progress: Double
    let entering: Bool
    var animatableData: Double { get { progress } set { progress = newValue } }

    func body(content: Content) -> some View {
        let under = entering != Deck.forward, growing = Deck.growing
        let left = Deck.left(progress, entering: entering)
        content
            .transformEnvironment(\.deck) { deck in
                // Arriving and leaving are two of these, one inside the other: the one at rest says nothing.
                if progress > 0 { deck = DeckMotion(progress: progress, entering: entering, under: under, growing: growing) }
            }
            .compositingGroup()
            .animation(nil) { $0.opacity(progress > 0 && under ? 1 - left * left : 1) }
            .allowsHitTesting(entering || progress == 0)
    }
}

/// One card of a screen, `index` places back.
private struct DeckItem: ViewModifier {
    @Environment(\.deck) private var deck
    let index: Int

    func body(content: Content) -> some View {
        let left = deck.progress == 0 ? 0 : Deck.left(deck.progress, entering: deck.entering, index: index)
        // The card that grows holds still while the other screen's card covers it.
        let grows = deck.growing && index == 0
        let back = deck.under && !deck.growing
        let y: CGFloat = grows ? 0 : back ? 34 * left : 760 * left
        let window = DeckWindow(height: Deck.frontHeight, left: grows && !deck.under ? left : 0)
        // Opening, Edit covers the card at once. Closing, it stays solid until it has shrunk to the card,
        // then hands over in the last fifth, so two titles don't hang over each other.
        let closing = min(1, max(0, 5 * deck.progress * Deck.whole / Deck.time - 4))
        let fade: Double = !grows || deck.under ? 1 : deck.entering ? min(1, (1 - left) * 2.5) : 1 - closing
        let scale: CGFloat = back ? 1 - 0.12 * left : 1
        // The move is worked out frame by frame: animating these again would drag them behind it.
        content.animation(nil) { $0.clipShape(window).opacity(fade).scaleEffect(scale).offset(y: y) }
    }
}

/// A wheel, chart or figure: too big to deal like a card, so it settles into place.
private struct DeckScene: ViewModifier {
    @Environment(\.deck) private var deck

    func body(content: Content) -> some View {
        let left = deck.progress == 0 ? 0 : Deck.left(deck.progress, entering: deck.entering)
        content.animation(nil) { $0.scaleEffect(1 - 0.06 * left).opacity(1 - left) }
    }
}

/// Shows a card's top `height` points, opening to all of it. Uncovers the card instead of stretching it.
private struct DeckWindow: Shape {
    let height: CGFloat
    let left: Double

    func path(in rect: CGRect) -> Path {
        // At rest it's wide open, so the shadow isn't cut.
        guard left > 0 else { return Path(rect.insetBy(dx: -1000, dy: -1000)) }
        let tall = rect.height + (height - rect.height) * left
        return Path(roundedRect: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: max(0, tall)), cornerRadius: 24)
    }
}

// MARK: Changing the front card

private struct DeckFront: ViewModifier, Animatable {
    var progress: Double
    let entering: Bool
    /// The strip this card was, if it was one.
    let strip: Deck.Face?
    var animatableData: Double { get { progress } set { progress = newValue } }

    private var side: Deck.Side? {
        if entering { if case .from(let side) = Deck.entry { return side } } else if case .fling(let side) = Deck.exit { return side }
        return nil
    }

    private var shuffles: Bool {
        if case .shuffle = Deck.entry { return true }
        return false
    }

    func body(content: Content) -> some View {
        let left = progress == 0 ? 0 : Deck.left(progress, entering: entering, over: Deck.shuffleTime)
        let side = progress == 0 ? nil : self.side
        let origin = progress > 0 && entering && side == nil ? strip.flatMap { Deck.strips[$0.id] } : nil
        let sign: CGFloat = side == .left ? -1 : 1
        // A strip is a whole card with only its bottom edge showing. Every move keeps the card whole and
        // solid: it's hidden by what lies over it, never resized or faded.
        // Shuffling, it slides out sideways from under the stack, turns over and climbs while it's out of
        // sight, and slides back in on top. The old front card waits for it.
        let around = origin != nil && self.shuffles, done = 1 - progress
        let out = Deck.part(done, 0, 0.44) - Deck.part(done, 0.5, 1, .easeOut)
        let under = around && done < 0.47
        let low = around ? (under ? 1 : 0) : left
        let x: CGFloat = around ? 380 * out : side == nil ? 0 : 460 * sign * left
        let y: CGFloat = side != nil ? -30 * left : entering && origin == nil ? 46 * left : 0
        let turn = Angle.degrees(around ? (under ? 0 : 5 * out) : side == nil ? 0 : 12 * sign * left)
        // Finishing, the strip's face leaves with the edge of the card flung off it.
        let wiped: CGFloat = around ? 0 : 460 * (1 - left)
        let shown = origin != nil && (under || !around)
        content.animation(nil) { content in
            content
                .overlay { if let strip, shown { face(strip).clipShape(Uncovered(from: wiped)) } }
                .clipShape(Tucked(out: under ? x : nil))
                .visualEffect { view, space in
                    view.offset(y: origin.map { max(0, $0.maxY - space.frame(in: .global).maxY) * low } ?? 0)
                }
                .rotationEffect(turn)
                .offset(x: x, y: y)
        }
        .allowsHitTesting(entering || progress == 0)
    }

    /// The strip's own look on a whole card: its name along the bottom edge.
    private func face(_ strip: Deck.Face) -> some View {
        HStack(spacing: 12) {
            Text(roomy: strip.name).font(.journal28()).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
            Text(strip.value).font(.journal15()).foregroundStyle(strip.fill == Journal.bone ? Journal.dark : Journal.ink).lineLimit(1).layoutPriority(1)
        }
        .foregroundStyle(Journal.ink)
        .padding(.horizontal, 20).frame(height: JournalStrip.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background(strip.fill, in: RoundedRectangle(cornerRadius: 24))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The part of a card that shows while it slides `out` from under the cards above it: its bottom edge,
/// and whatever is already past the side of the stack.
private struct Tucked: Shape {
    let out: CGFloat?
    func path(in rect: CGRect) -> Path {
        guard let out else { return Path(rect.insetBy(dx: -1000, dy: -1000)) }
        let past = max(rect.minX, rect.maxX - out)
        return Path { path in
            path.addRect(CGRect(x: rect.minX, y: rect.maxY - JournalStrip.height, width: rect.width, height: JournalStrip.height))
            path.addRect(CGRect(x: past, y: rect.minY, width: rect.maxX - past, height: max(0, rect.height - JournalStrip.height)))
        }
    }
}

/// What's left of a face once a card has passed over `from` points of it.
private struct Uncovered: Shape {
    let from: CGFloat
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX + from, y: rect.minY, width: max(0, rect.width - from), height: rect.height))
    }
}

// MARK: Pages and tabs

/// A whole page as one big card: it rises over what was there, which steps back.
private struct DeckPage: ViewModifier, Animatable {
    var progress: Double
    let entering: Bool
    let layer: Int
    var animatableData: Double { get { progress } set { progress = newValue } }

    func body(content: Content) -> some View {
        let left = progress == 0 ? 0 : Deck.left(progress, entering: entering)
        let over = layer == Deck.topLayer
        let scale: CGFloat = over ? 1 : 1 - 0.06 * left
        let y: CGFloat = over ? 900 * left : 0
        let fade: Double = over ? 1 : 1 - 0.65 * left
        content
            .animation(nil) { $0.clipShape(DeckEdge(rounded: over && left > 0)).scaleEffect(scale).offset(y: y).opacity(fade) }
            .allowsHitTesting(entering || progress == 0)
    }
}

/// A page's rounded top, drawn above its safe area.
private struct DeckEdge: Shape {
    let rounded: Bool
    func path(in rect: CGRect) -> Path {
        guard rounded else { return Path(rect.insetBy(dx: -1000, dy: -1000)) }
        return Path(roundedRect: CGRect(x: rect.minX, y: rect.minY - 47, width: rect.width, height: rect.height + 400), cornerRadius: 24)
    }
}

/// The five tabs sit side by side on a rail: the old page slides off one edge as the new one slides in.
private struct TabSlide: ViewModifier, Animatable {
    var progress: Double
    let entering: Bool
    var animatableData: Double { get { progress } set { progress = newValue } }

    func body(content: Content) -> some View {
        let widths = (Deck.tabForward == entering ? 1 : -1) * progress
        content
            .animation(nil) { page in
                page.visualEffect { view, space in view.offset(x: space.size.width * widths) }
            }
            .allowsHitTesting(entering || progress == 0)
    }
}

@MainActor extension AnyTransition {
    private static func deck<M: ViewModifier>(_ animation: Animation, _ move: (Double, Bool) -> M) -> AnyTransition {
        guard !UIAccessibility.isReduceMotionEnabled else { return .opacity }
        return .asymmetric(insertion: .modifier(active: move(1, true), identity: move(0, true)),
                           removal: .modifier(active: move(1, false), identity: move(0, false))).animation(animation)
    }

    /// A screen whose cards use `deckItem` and `deckScene`.
    static var deckScreen: AnyTransition { deck(.linear(duration: Deck.whole)) { DeckScreen(progress: $0, entering: $1) } }

    /// A stack's front card. Give it the strip it was, and it grows from there.
    static func deckFront(_ strip: Deck.Face? = nil) -> AnyTransition {
        deck(.linear(duration: Deck.shuffleTime)) { DeckFront(progress: $0, entering: $1, strip: strip) }
    }

    static func deckPage(_ layer: Int) -> AnyTransition {
        deck(.linear(duration: Deck.whole)) { DeckPage(progress: $0, entering: $1, layer: layer) }
    }

    static var deckTab: AnyTransition {
        deck(.timingCurve(0.22, 0.8, 0.2, 1, duration: Deck.time)) { TabSlide(progress: $0, entering: $1) }
    }

    /// A strip joining the stack slides out from under the card above. One leaving has become the front card.
    static var deckStrip: AnyTransition {
        guard !UIAccessibility.isReduceMotionEnabled else { return .opacity }
        return .asymmetric(insertion: .offset(y: -JournalStrip.height), removal: .opacity.animation(.linear(duration: 0.01)))
    }
}

extension View {
    func deckItem(_ index: Int) -> some View { modifier(DeckItem(index: index)) }
    func deckScene() -> some View { modifier(DeckScene()) }

    /// A page under the same header, rising over the one it came from.
    func page() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).background(Journal.ink).transition(.deckPage(1)).zIndex(1)
    }

    /// Raises a page over the whole app. The page drops itself with `closePage`.
    func deckCover<Item, Page: View>(item: Binding<Item?>, @ViewBuilder page: @escaping (Item) -> Page) -> some View {
        modifier(DeckCover(item: item, page: page))
    }

    func deckCover<Page: View>(isPresented: Binding<Bool>, @ViewBuilder page: @escaping () -> Page) -> some View {
        deckCover(item: Binding<Bool?>(get: { isPresented.wrappedValue ? true : nil }, set: { isPresented.wrappedValue = $0 != nil })) { _ in page() }
    }
}

private struct DeckCover<Item, Page: View>: ViewModifier {
    @Binding var item: Item?
    @ViewBuilder let page: (Item) -> Page
    /// Kept while the page drops away.
    @State private var held: Item?
    @State private var shown = false
    @State private var up = false

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $shown) {
                ZStack {
                    Color.clear
                    if up, let held {
                        page(held).environment(\.closePage) { item = nil }.transition(.deckPage(1))
                    }
                }
                .presentationBackground(.clear)
                .onAppear { raise(true) }
            }
            .onChange(of: item != nil, initial: true) { _, open in
                if open {
                    held = item
                    if shown { raise(true) } else { present(true) }
                } else if shown {
                    raise(false)
                    DispatchQueue.main.asyncAfter(deadline: .now() + Deck.whole) {
                        guard item == nil else { return }
                        present(false)
                        held = nil
                    }
                }
            }
    }

    private func raise(_ open: Bool) {
        Deck.topLayer = 1
        withAnimation(.deck) { up = open }
    }

    /// The system's own slide is off: the page inside does the moving.
    private func present(_ open: Bool) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { shown = open }
    }
}
