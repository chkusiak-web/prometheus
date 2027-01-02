import SwiftUI

// The black journal look: a black page, cream and pillar-coloured cards, condensed Archivo,
// white round buttons. Today, the planner and Mind use it; the other tabs move over one at a time.

enum Journal {
    static let ink = Color(hex: "#0A0A0A")
    static let fill = Color(hex: "#1E1E1E")
    static let card = Color(hex: "#2B2B2B")
    static let rule = Color(hex: "#2E2E2E")
    /// Text on the black page.
    static let text = Color(hex: "#7A766E")
    /// Small text on a dark card.
    static let muted = Color(hex: "#B0AAA0")
    static let bone = Color(hex: "#F2EEE6")
    /// Second text on cream; dashed and calendar outlines on black.
    static let dark = Color(hex: "#55514B")
    static let soul = Color(hex: "#FFB000")

    /// The page's side margins.
    static let margin: CGFloat = 26

    /// A card's colour: its pillar, or white for a to-do.
    static func pillar(_ name: String?) -> Color {
        switch name {
        case "mind": Color(hex: "#5B82FF")
        case "body": Color(hex: "#FF5A1F")
        case "soul": soul
        default: .white
        }
    }

    /// On the planner's line a to-do is cream, so white stays for the one being dragged.
    static func block(_ name: String?) -> Color {
        ["mind", "body", "soul"].contains(name) ? pillar(name) : bone
    }

    static func pillarName(_ name: String?) -> String {
        switch name {
        case "mind": "Mind"
        case "body": "Body"
        case "soul": "Soul"
        default: "To-do"
        }
    }

    /// "9:00 am", or "Anytime" without a time.
    static func clock(_ minutes: Int?) -> String {
        guard let minutes else { return "Anytime" }
        return TodayFormat.clock(minutes).lowercased()
    }

    /// "45 min", "1 hr", "1 hr 30 min"
    static func length(_ minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes) min" }
        return "\(minutes / 60) hr" + (minutes % 60 == 0 ? "" : " \(minutes % 60) min")
    }

    /// An Archivo size that grows with the text size setting, up to a quarter bigger.
    static func uiFont(_ size: CGFloat, weight: CGFloat, width: CGFloat = 100) -> UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(for: Archivo.uiFont(size, weight: weight, width: width),
                                                      maximumPointSize: size * 1.25)
    }
}

/// The only sizes: 42, 28, 15 and 12. The time bar's numbers (36) and "Sleep well" (128) are the two exceptions.
extension Font {
    static var journal42: Font { Font(Journal.uiFont(42, weight: 900, width: 62)) }
    static var journal36: Font { Font(Journal.uiFont(36, weight: 800, width: 62)) }
    static func journal28(_ weight: CGFloat = 800) -> Font { Font(Journal.uiFont(28, weight: weight, width: 62)) }
    static func journal15(_ weight: CGFloat = 500) -> Font { Font(Journal.uiFont(15, weight: weight)) }
    static func journal12(_ weight: CGFloat = 600) -> Font { Font(Journal.uiFont(12, weight: weight)) }
}

extension Text {
    /// Condensed text with a little more room between its words: 4 points at 42, 3 at 28.
    init(roomy text: String, gap: CGFloat = 3) {
        var string = AttributedString(text)
        for index in string.characters.indices where string.characters[index] == " " {
            string[index ..< string.characters.index(after: index)].kern = gap
        }
        self.init(string)
    }
}

// MARK: Shapes

/// One shape per tab and kind of task: Mind circle, Body square, Soul diamond, to-do and Today triangle.
struct PillarShape: InsettableShape {
    let kind: String
    var insetAmount: CGFloat = 0

    init(_ kind: String?) { self.kind = kind ?? "todo" }

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: insetAmount, dy: insetAmount)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: box.minX + box.width * x / 24, y: box.minY + box.height * y / 24)
        }
        func polygon(_ points: [CGPoint]) -> Path {
            Path { $0.addLines(points); $0.closeSubpath() }
        }
        switch kind {
        case "mind":
            return Path(ellipseIn: CGRect(origin: point(4.5, 4.5), size: CGSize(width: box.width * 15 / 24, height: box.height * 15 / 24)))
        case "body":
            return Path(CGRect(origin: point(5, 5), size: CGSize(width: box.width * 14 / 24, height: box.height * 14 / 24)))
        case "soul": return polygon([point(12, 3.5), point(20.5, 12), point(12, 20.5), point(3.5, 12)])
        case "hero": return polygon([point(12, 5), point(20, 18), point(4, 18)])
        default: return polygon([point(4, 6), point(20, 6), point(12, 19)])
        }
    }

    func inset(by amount: CGFloat) -> Self {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

/// The planner's icon: three staggered bars, a day with things on it.
private struct PlanIcon: Shape {
    func path(in rect: CGRect) -> Path {
        func x(_ value: CGFloat) -> CGFloat { rect.minX + rect.width * value / 24 }
        func y(_ value: CGFloat) -> CGFloat { rect.minY + rect.height * value / 24 }
        return Path { path in
            for (from, to, at) in [(4.0, 13.0, 6.0), (8, 20, 12), (4, 11, 18)] as [(CGFloat, CGFloat, CGFloat)] {
                path.move(to: CGPoint(x: x(from), y: y(at)))
                path.addLine(to: CGPoint(x: x(to), y: y(at)))
            }
        }
    }
}

/// An outlined pencil, for the journal.
private struct PencilIcon: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines([(4, 20), (5.2, 15.2), (16.5, 4), (20, 7.5), (8.8, 18.8)].map { (x: CGFloat, y: CGFloat) in
                CGPoint(x: rect.minX + rect.width * x / 24, y: rect.minY + rect.height * y / 24)
            })
            path.closeSubpath()
        }
    }
}

// MARK: Buttons

/// Every button that isn't a whole card: a filled circle, 48 in a header and 72 for the main action.
struct JournalRound: View {
    enum Icon { case plan, pencil, triangle, symbol(String) }

    let label: String
    let icon: Icon
    var size: CGFloat = 48
    var fill = Color.white
    var ink = Journal.ink
    /// The plus turns into a close cross.
    var turned = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                switch icon {
                case .plan: PlanIcon().stroke(style: StrokeStyle(lineWidth: 2.8, lineCap: .round)).frame(width: 24, height: 24)
                case .pencil:
                    let big = size == 72
                    PencilIcon().stroke(style: StrokeStyle(lineWidth: big ? 4.5 : 2.2, lineCap: .round, lineJoin: .round))
                        .frame(width: big ? 40 : 26, height: big ? 40 : 26)
                case .triangle: PillarShape("hero").stroke(style: StrokeStyle(lineWidth: 3.3, lineJoin: .round)).frame(width: 38, height: 38)
                case .symbol(let name): Image(systemName: name).font(.system(size: size == 72 ? 24 : 19, weight: .bold))
                }
            }
            .foregroundStyle(ink)
            .rotationEffect(.degrees(turned ? 45 : 0))
            .frame(width: size, height: size)
            .background(fill, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(JournalPress())
        .accessibilityLabel(label)
    }
}

/// The black check on a coloured card.
struct JournalCheck: View {
    let label: String
    var enabled = true
    let action: () -> Void

    var body: some View {
        JournalRound(label: label, icon: .symbol("checkmark"), size: 72, fill: Journal.ink, ink: .white, action: action)
            .opacity(enabled ? 1 : 0.3).disabled(!enabled)
    }
}

struct JournalPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}

// MARK: Header and message

/// What just happened, shown in the title's place for five seconds with a way back.
struct JournalToast {
    let id = UUID()
    let text: String
    let undo: () -> Void
}

/// A page's top row: its title (or the latest message) and its round buttons.
struct JournalHeader<Title: View, Buttons: View>: View {
    @Binding var toast: JournalToast?
    @ViewBuilder var title: Title
    @ViewBuilder var buttons: Buttons

    var body: some View {
        HStack(spacing: 10) {
            if let toast {
                Text(roomy: toast.text).font(.journal28()).lineLimit(1).truncationMode(.tail)
                    .foregroundStyle(Journal.text).transition(.opacity)
                Spacer(minLength: 0)
                Button {
                    withAnimation(.deck) { self.toast = nil; toast.undo() }
                } label: {
                    Text("Undo").font(.journal15(700)).foregroundStyle(Journal.ink)
                        .padding(.horizontal, 18).frame(height: 44)
                        .background(.white, in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(JournalPress()).transition(.opacity)
            } else {
                title
                Spacer(minLength: 0)
            }
            buttons
        }
        .frame(height: 48)
        .task(id: toast?.id) {
            guard let toast else { return }
            AccessibilityNotification.Announcement(toast.text).post()
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            withAnimation(.deck) { self.toast = nil }
        }
    }
}

extension JournalHeader where Title == JournalPageTitle {
    init(_ title: String, toast: Binding<JournalToast?>, @ViewBuilder buttons: () -> Buttons) {
        self.init(toast: toast, title: { JournalPageTitle(text: title) }, buttons: buttons)
    }
}

struct JournalPageTitle: View {
    let text: String
    var body: some View {
        ZStack(alignment: .leading) {
            Text(roomy: text.uppercased(), gap: 4).font(.journal42).foregroundStyle(Journal.text)
                .lineLimit(1).minimumScaleFactor(0.7).accessibilityLabel(text).accessibilityAddTraits(.isHeader)
                .id(text)
                // The old title is gone before the new one shows.
                .transition(.asymmetric(insertion: .offset(y: 14).combined(with: .opacity).animation(.deck.delay(0.09)),
                                        removal: .opacity.animation(.easeOut(duration: 0.09))))
        }
    }
}

// MARK: Small pages

/// A black page that slides up over a tab: its title, its round buttons, and a close cross.
struct JournalPage<Buttons: View, Content: View>: View {
    private let title: String
    @Binding private var toast: JournalToast?
    private let close: () -> Void
    private let buttons: Buttons
    private let content: Content

    init(_ title: String, toast: Binding<JournalToast?>, close: @escaping () -> Void,
         @ViewBuilder buttons: () -> Buttons, @ViewBuilder content: () -> Content) {
        self.title = title
        _toast = toast
        self.close = close
        self.buttons = buttons()
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 18) {
            JournalHeader(title, toast: $toast) {
                buttons
                JournalRound(label: "Close", icon: .symbol("plus"), turned: true, action: close)
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .foregroundStyle(Journal.bone)
        .padding(.horizontal, Journal.margin).padding(.top, 5)
        .frame(maxWidth: 520).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Journal.ink.ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .preferredColorScheme(.dark)
    }
}

extension JournalPage where Buttons == EmptyView {
    init(_ title: String, toast: Binding<JournalToast?>, close: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.init(title, toast: toast, close: close, buttons: { EmptyView() }, content: content)
    }
}

/// Fills the page when there's room, and scrolls when there isn't.
struct JournalFill<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        GeometryReader { space in
            ScrollView(showsIndicators: false) { content.frame(minHeight: space.size.height) }
                .scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
        }
    }
}

/// A number with a minus and a plus beside it. Hold either to keep going.
struct JournalStep: View {
    let name: String
    let value: String
    let unit: String
    /// True for more, false for less.
    let step: (Bool) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Text(roomy: name).font(.journal28()).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            button("minus", 48, "Less for \(name)") { step(false) }
            VStack(spacing: 0) {
                Text(value).font(.journal28()).monospacedDigit()
                Text(unit).font(.journal12()).foregroundStyle(Journal.text)
            }
            .lineLimit(1).frame(width: 78).accessibilityElement(children: .combine)
            button("plus", 36, "More for \(name)") { step(true) }
        }
        .frame(height: 62)
        .overlay(alignment: .top) { Rectangle().fill(Journal.rule).frame(height: 1) }
        .sensoryFeedback(.selection, trigger: value)
    }

    private func button(_ icon: String, _ width: CGFloat, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 20, weight: .bold)).foregroundStyle(Journal.pillar("body"))
                .frame(width: width, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(JournalPress()).buttonRepeatBehavior(.enabled).accessibilityLabel(label)
    }
}

/// On is filled, off is outlined.
struct JournalSwitch: ToggleStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        Button { withAnimation(.smooth(duration: 0.2)) { configuration.isOn.toggle() } } label: {
            Capsule().fill(on ? Journal.bone : .clear)
                .overlay(Capsule().strokeBorder(on ? Journal.bone : Journal.text, lineWidth: 2))
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle().fill(on ? Journal.ink : Journal.text).frame(width: 22, height: 22).padding(5)
                }
                .frame(width: 54, height: 32).frame(height: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain).opacity(enabled ? 1 : 0.4)
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

// MARK: Cards

/// A card's rounded shape and its shadow. Kept behind the content, so the letters cast none.
struct JournalCardShape: View {
    let fill: Color
    var body: some View {
        RoundedRectangle(cornerRadius: 24).fill(fill).shadow(color: .black.opacity(0.28), radius: 7, y: 4)
    }
}

/// The coloured card at the front of a stack.
struct JournalCard<Content: View>: View {
    let fill: Color
    var bottom: CGFloat = 20
    @ViewBuilder var content: Content

    var body: some View {
        content
            .foregroundStyle(Journal.ink)
            .padding([.horizontal, .top], 20).padding(.bottom, bottom)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(JournalCardShape(fill: fill))
    }
}

/// A cream card further back: 66 points of it show, the rest is tucked under the card above it.
struct JournalStrip: Identifiable {
    let id: String
    let name: String
    var value = ""
    var hint = ""
    var fill = Journal.bone
    let action: () -> Void

    static let height: CGFloat = 66
    static let tuck: CGFloat = 40
}

struct JournalStripView: View {
    let strip: JournalStrip

    var body: some View {
        Button(action: strip.action) {
            HStack(spacing: 12) {
                Text(roomy: strip.name).font(.journal28()).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Text(strip.value).font(.journal15()).foregroundStyle(strip.fill == Journal.bone ? Journal.dark : Journal.ink).lineLimit(1).layoutPriority(1)
            }
            .foregroundStyle(Journal.ink)
            .padding(.horizontal, 20).frame(height: JournalStrip.height)
            .padding(.top, JournalStrip.tuck)
            .background(JournalCardShape(fill: strip.fill))
            .contentShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
        .accessibilityHint(strip.hint)
        // The part that shows, for its card to grow from.
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
            Deck.strips[strip.id] = CGRect(x: $0.minX, y: $0.minY + JournalStrip.tuck, width: $0.width, height: JournalStrip.height)
        }
        .padding(.top, -JournalStrip.tuck)
    }
}

/// A front card that fills the page, with its strips under it.
struct JournalStack<Front: View>: View {
    var strips: [JournalStrip] = []
    @ViewBuilder var front: Front

    var body: some View {
        VStack(spacing: 0) {
            ZStack { front }.deckItem(0).zIndex(Double(strips.count + 1))
            ForEach(Array(strips.enumerated()), id: \.element.id) { index, strip in
                JournalStripView(strip: strip).deckItem(index + 1).zIndex(Double(strips.count - index)).transition(.deckStrip)
            }
        }
        .padding(.bottom, 14)
    }
}

// MARK: Big text

/// Condensed capitals with tight lines, shrinking until they fit `lines`. A UILabel, because
/// SwiftUI's Text can't set lines closer than the font's own height.
struct JournalTitle: UIViewRepresentable {
    let text: String
    var size: CGFloat = 42
    var tightness: CGFloat = 0.98
    var lines = 4
    var color = Journal.ink

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.clipsToBounds = false
        // Never stretched while its card changes size.
        label.contentMode = .topLeft
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        label.accessibilityLabel = text.replacingOccurrences(of: "\n", with: " ")
        if label.bounds.width > 0 { label.attributedText = fitted(label.bounds.width) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView label: UILabel, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let string = fitted(width)
        label.attributedText = string
        return CGSize(width: width, height: ceil(height(string, width)))
    }

    private func fitted(_ width: CGFloat) -> NSAttributedString {
        var points = Journal.uiFont(size, weight: 900, width: 62).pointSize
        var string = attributed(points)
        while points > 20, height(string, width) > points * tightness * CGFloat(lines) + 2 || !wordsFit(points, width) {
            points -= 2
            string = attributed(points)
        }
        return string
    }

    /// No word is broken across lines.
    private func wordsFit(_ points: CGFloat, _ width: CGFloat) -> Bool {
        let font = Archivo.uiFont(points, weight: 900, width: 62)
        return text.uppercased().split(whereSeparator: \.isWhitespace).allSatisfy {
            (String($0) as NSString).size(withAttributes: [.font: font]).width <= width
        }
    }

    private func height(_ string: NSAttributedString, _ width: CGFloat) -> CGFloat {
        string.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                            options: .usesLineFragmentOrigin, context: nil).height
    }

    private func attributed(_ points: CGFloat) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = points * tightness
        paragraph.maximumLineHeight = points * tightness
        paragraph.lineBreakMode = .byWordWrapping
        let string = NSMutableAttributedString(string: text.uppercased(), attributes: [
            .font: Archivo.uiFont(points, weight: 900, width: 62), .paragraphStyle: paragraph,
            .foregroundColor: UIColor(color), .baselineOffset: points * (tightness - 1) / 2
        ])
        for (index, unit) in string.string.utf16.enumerated() where unit == 32 {
            string.addAttribute(.kern, value: 4, range: NSRange(location: index, length: 1))
        }
        return string
    }
}

/// A card's title you type into: shown in capitals, stored as typed. 42, then 28 for a long name.
struct JournalField: View {
    @Binding var text: String
    let prompt: String
    /// Whether the keyboard is up for it. Starts true to open with the keyboard.
    @Binding var typing: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(roomy: prompt.uppercased(), gap: 4).font(.journal42).foregroundStyle(Journal.ink.opacity(0.35))
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            CapsTextView(text: $text, typing: $typing, label: prompt)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct CapsTextView: UIViewRepresentable {
    @Binding var text: String
    @Binding var typing: Bool
    let label: String

    private static var big: UIFont { Journal.uiFont(42, weight: 900, width: 62) }
    private static var small: UIFont { Journal.uiFont(28, weight: 900, width: 62) }

    func makeCoordinator() -> Coordinator { Coordinator($text, $typing) }

    func makeUIView(context: Context) -> CapsView {
        let view = CapsView(usingTextLayoutManager: false)
        view.layoutManager.delegate = context.coordinator
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.contentMode = .topLeft
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.showsVerticalScrollIndicator = false
        view.returnKeyType = .done
        view.keyboardAppearance = .dark
        view.tintColor = UIColor(Journal.ink)
        view.textColor = UIColor(Journal.ink)
        view.font = Self.big
        view.accessibilityLabel = label
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        if typing { DispatchQueue.main.async { view.becomeFirstResponder() } }
        return view
    }

    func updateUIView(_ view: CapsView, context: Context) {
        context.coordinator.text = $text
        context.coordinator.typing = $typing
        if view.text != text { view.text = text }
        if !typing, view.isFirstResponder { DispatchQueue.main.async { view.resignFirstResponder() } }
        view.setNeedsLayout()
    }

    final class CapsView: UITextView {
        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.width > 0 else { return }
            let big = CapsTextView.big
            let height = (text.uppercased() as NSString).boundingRect(
                with: CGSize(width: bounds.width, height: .greatestFiniteMagnitude),
                options: .usesLineFragmentOrigin, attributes: [.font: big], context: nil).height
            let next = height > big.lineHeight * 2.5 ? CapsTextView.small : big
            if font != next { font = next }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate, NSLayoutManagerDelegate {
        var text: Binding<String>
        var typing: Binding<Bool>
        init(_ text: Binding<String>, _ typing: Binding<Bool>) { self.text = text; self.typing = typing }

        func textViewDidChange(_ view: UITextView) { text.wrappedValue = view.text }
        func textViewDidBeginEditing(_ view: UITextView) { if !typing.wrappedValue { typing.wrappedValue = true } }
        func textViewDidEndEditing(_ view: UITextView) { if typing.wrappedValue { typing.wrappedValue = false } }

        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText new: String) -> Bool {
            guard new.contains("\n") else { return true }
            if new == "\n" { view.resignFirstResponder() }
            return false
        }

        /// Draws each letter with its capital's glyph, so the stored text keeps its own case.
        func layoutManager(_ manager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                           properties: UnsafePointer<NSLayoutManager.GlyphProperty>,
                           characterIndexes: UnsafePointer<Int>, font: UIFont, forGlyphRange range: NSRange) -> Int {
            guard let string = manager.textStorage?.string as NSString? else { return 0 }
            var caps = Array(UnsafeBufferPointer(start: glyphs, count: range.length))
            for i in 0..<range.length {
                let character = string.substring(with: NSRange(location: characterIndexes[i], length: 1))
                let upper = Array(character.uppercased().utf16)
                guard upper.count == 1, character.utf16.first != upper[0] else { continue }
                var glyph = CGGlyph()
                if CTFontGetGlyphsForCharacters(font as CTFont, upper, &glyph, 1) { caps[i] = glyph }
            }
            manager.setGlyphs(caps, properties: properties, characterIndexes: characterIndexes, font: font, forGlyphRange: range)
            return range.length
        }
    }
}
