import SwiftUI

// Shared app-styled pieces, matching the prototype's sheet, row, stepper,
// main button and big light numeral.

// MARK: The planner's type scale

/// Every pop-up uses only these sizes: 11 label caps, 13, 15, 28 and 44 condensed, 56.
/// They grow with Dynamic Type up to about twice their size, so full layouts still hold.
extension Font {
    static var paperLabel: Font { paper(11, weight: 700, cap: 20) }
    static func paper13(_ weight: CGFloat = 700) -> Font { paper(13, weight: weight, cap: 24) }
    static func paper15(_ weight: CGFloat = 700) -> Font { paper(15, weight: weight, cap: 28) }
    static var paper44: Font { Font(Archivo.paperUIFont(44)) }

    private static func paper(_ size: CGFloat, weight: CGFloat, width: CGFloat = 100, cap: CGFloat) -> Font {
        Font(UIFontMetrics(forTextStyle: .body).scaledFont(for: Archivo.uiFont(size, weight: weight, width: width),
                                                           maximumPointSize: cap))
    }
}

extension Archivo {
    /// A condensed title size (28 or 44), scaled for Dynamic Type.
    static func paperUIFont(_ size: CGFloat) -> UIFont {
        UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: uiFont(size, weight: 800, width: 62),
                                                            maximumPointSize: size * 1.4)
    }
}

/// Paper sheet: uppercase kicker, display title, round ✕, scrolling body and
/// an optional pinned footer (usually a PPrimaryButton).
struct PSheet<Content: View, Footer: View>: View {
    let kicker: String
    let title: String
    var background: Color = Palette.paper
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        PSheetShell(background: background) {
            PSheetTitle(kicker: kicker, title: title)
        } content: { content } footer: { footer }
    }
}

struct PSheetTitle: View {
    let kicker: String
    let title: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !kicker.isEmpty {
                Text(kicker).font(.paperLabel).textCase(.uppercase).tracking(0.9).foregroundStyle(Palette.muted)
                    .lineLimit(2).minimumScaleFactor(0.7)
            }
            Text(title.uppercased()).font(.paper44)
                .lineLimit(2).minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// The frame every paper pop-up shares: a heading beside the ✕, a scrolling body, a pinned footer.
struct PSheetShell<Header: View, Content: View, Footer: View>: View {
    @Environment(\.dismiss) private var dismiss
    var background: Color = Palette.paper
    @ViewBuilder var header: Header
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                header.frame(maxWidth: .infinity, alignment: .leading)
                PCloseButton { dismiss() }
            }
            .padding(.leading, 20).padding(.trailing, 14).padding(.top, 22).padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) { content }
                    .padding(.horizontal, 20).padding(.bottom, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            footer.padding(.horizontal, 20).padding(.top, 8)
        }
        .foregroundStyle(Palette.ink).tint(Palette.ink)
        .presentationBackground(background)
        .preferredColorScheme(.light) // also over a dark planner: its grabber and wheel stay readable
    }
}

extension PSheet where Footer == EmptyView {
    init(kicker: String, title: String, @ViewBuilder content: () -> Content) {
        self.kicker = kicker
        self.title = title
        self.content = content()
        self.footer = EmptyView()
    }
}

struct PCloseButton: View {
    var ink: Color = Palette.ink
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                .foregroundStyle(ink)
                .frame(width: 32, height: 32)
                .background(ink.opacity(0.08), in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("Close")
    }
}

/// Full-width ink capsule. Disabled is a dimmed black, never system grey.
struct PPrimaryButton: View {
    let title: String
    var fill: Color = Palette.ink
    var ink: Color = .white
    var enabled = true
    let action: () -> Void
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            Text(title).font(.paper15()).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(ink)
                .background(fill, in: Capsule())
                .opacity(enabled ? 1 : 0.35)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain).disabled(!enabled)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: taps)
    }
}

/// Bone list row: title, meta line, round black trailing action.
struct PRow<Trailing: View>: View {
    let title: String
    var meta: String? = nil
    var fill: Color = Palette.bone
    /// Plain list style: no card, a hairline under the row (prototype sheet lists).
    var divided = false
    var titleFont: Font = .prometheusSmallSemibold
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(titleFont).lineLimit(2)
                if let meta { Text(meta).font(.prometheusCaption).foregroundStyle(Palette.muted) }
            }
            Spacer(minLength: 4)
            trailing
        }
        .padding(.leading, divided ? 0 : 14).padding(.trailing, divided ? 0 : 6).frame(minHeight: divided ? 64 : 56)
        .background(divided ? .clear : fill, in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .top) { if divided { Rectangle().fill(Palette.stone).frame(height: 1) } }
    }
}

/// The app's one round action button: 48pt, ink fill, white glyph.
/// Done is `checkmark`, Skip is `chevron.right` (see `PRoundAction.done` / `.skip`).
struct PRoundAction: View {
    static let size: CGFloat = 48
    static let done = "checkmark"
    static let skip = "chevron.right"

    let label: String
    let systemImage: String
    var fill: Color = Palette.ink
    var ink: Color = .white
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 18, weight: .bold))
                .foregroundStyle(ink).frame(width: Self.size, height: Self.size)
                .background(fill, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}

/// − value + stepper with a large light numeral.
struct PStepper: View {
    let label: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...999
    var step: Double = 1
    var unit: String = ""
    var fill: Color = Palette.bone
    var ink: Color = Palette.ink

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(label.uppercased()).font(.prometheusLabel).tracking(0.9).opacity(0.6)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value.formatted(.number.precision(.fractionLength(0...1))))
                        .font(.prometheusStat(34)).monospacedDigit()
                        .contentTransition(.numericText(value: value))
                    if !unit.isEmpty { Text(unit).font(.prometheusCaption).opacity(0.6) }
                }
            }
            Spacer(minLength: 4)
            button("minus", "Decrease \(label)") { value = max(range.lowerBound, value - step) }
                .disabled(value <= range.lowerBound)
            button("plus", "Increase \(label)") { value = min(range.upperBound, value + step) }
                .disabled(value >= range.upperBound)
        }
        .foregroundStyle(ink)
        .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 6)
        .background(fill, in: RoundedRectangle(cornerRadius: 14))
        .sensoryFeedback(.selection, trigger: value)
        .accessibilityElement(children: .contain)
        .accessibilityValue("\(value.formatted()) \(unit)")
    }

    private func button(_ image: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: image).font(.system(size: 16, weight: .bold))
                .frame(width: 44, height: 44)
                .background(ink.opacity(0.08), in: Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}

extension PStepper {
    /// Integer convenience.
    init(label: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int = 1, unit: String = "",
         fill: Color = Palette.bone, ink: Color = Palette.ink) {
        self.label = label
        self._value = Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) })
        self.range = Double(range.lowerBound)...Double(range.upperBound)
        self.step = Double(step)
        self.unit = unit
        self.fill = fill
        self.ink = ink
    }
}

/// A 1–5 chip row with end labels.
struct PChips: View {
    let label: String
    /// Nil until a chip is picked: a scale starts empty unless it has a value.
    @Binding var value: Int?
    var range: ClosedRange<Int> = 1...5
    var low = ""
    var high = ""
    var selectedFill: Color = Palette.ink
    var selectedInk: Color = .white
    var fill: Color = Palette.bone
    var ink: Color = Palette.ink

    init(label: String, value: Binding<Int?>, range: ClosedRange<Int> = 1...5, low: String = "", high: String = "",
         selectedFill: Color = Palette.ink, selectedInk: Color = .white, fill: Color = Palette.bone, ink: Color = Palette.ink) {
        self.label = label; _value = value; self.range = range; self.low = low; self.high = high
        self.selectedFill = selectedFill; self.selectedInk = selectedInk; self.fill = fill; self.ink = ink
    }

    /// For a scale that always has a value.
    init(label: String, value: Binding<Int>, range: ClosedRange<Int> = 1...5, low: String = "", high: String = "",
         selectedFill: Color = Palette.ink, selectedInk: Color = .white, fill: Color = Palette.bone, ink: Color = Palette.ink) {
        self.init(label: label, value: Binding<Int?>(get: { value.wrappedValue }, set: { if let new = $0 { value.wrappedValue = new } }),
                  range: range, low: low, high: high, selectedFill: selectedFill, selectedInk: selectedInk, fill: fill, ink: ink)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label.uppercased()).font(.prometheusLabel).tracking(0.9).foregroundStyle(ink.opacity(0.6))
            HStack(spacing: 6) {
                ForEach(Array(range), id: \.self) { option in
                    Button { value = option } label: {
                        Text("\(option)").font(.prometheusHeading)
                            .foregroundStyle(value == option ? selectedInk : ink)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(value == option ? selectedFill : fill, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(label) \(option)")
                    .accessibilityAddTraits(value == option ? .isSelected : [])
                }
            }
            if !low.isEmpty || !high.isEmpty {
                HStack { Text(low); Spacer(); Text(high) }
                    .font(.prometheusLabel).foregroundStyle(ink.opacity(0.5))
            }
        }
        .sensoryFeedback(.selection, trigger: value)
    }
}

/// Big light numeral with an uppercase tracked label and optional coloured delta.
struct PStat: View {
    let value: String
    let label: String
    var delta: String? = nil
    var deltaColor: Color = Color(hex: "#13A06F")
    var size: CGFloat = 34
    var ink: Color = Palette.ink
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(label.uppercased()).font(.prometheusLabel).tracking(0.9).foregroundStyle(ink.opacity(0.55))
            Text(value).font(.prometheusStat(size)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(ink)
            if let delta {
                Text(delta).font(.prometheusCaptionBold).foregroundStyle(deltaColor)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension Font {
    /// Big display numerals: light and condensed, like the prototype's .n (300, 75%).
    static func prometheusStat(_ size: CGFloat) -> Font {
        Archivo.font(size, weight: 300, width: 75, relativeTo: .largeTitle)
    }
}

/// Uppercase tracked section label used inside sheets.
struct PSectionLabel: View {
    let text: String
    var trailing: String? = nil
    var body: some View {
        HStack {
            Text(text.uppercased())
            Spacer()
            if let trailing { Text(trailing) }
        }
        .font(.paperLabel).tracking(0.9).foregroundStyle(Palette.muted)
        .padding(.top, 4)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Bone text field with a small label above.
struct PField: View {
    let label: String
    @Binding var text: String
    var prompt = ""
    var keyboard: UIKeyboardType = .default
    var axis: Axis = .horizontal

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased()).font(.prometheusLabel).tracking(0.9).foregroundStyle(Palette.muted)
            TextField(prompt.isEmpty ? label : prompt, text: $text, axis: axis)
                .keyboardType(keyboard)
                .font(.prometheusBody)
                .padding(.horizontal, 14).frame(minHeight: 48)
                .background(Palette.bone, in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

/// Label/value line inside a bone card.
struct PValueRow: View {
    let label: String
    let value: String
    var body: some View {
        HStack {
            Text(label).font(.prometheusSmall)
            Spacer()
            Text(value).font(.prometheusSmallBold).monospacedDigit()
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// Wrapping row layout for pill chips.
struct PFlow: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? rows.width, height: rows.height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(bounds.width, subviews)
        for (index, point) in rows.points.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                                  proposal: fit(subviews[index], bounds.width).proposal)
        }
    }
    /// A view's own size, or the full row when it is wider than one.
    private func fit(_ view: LayoutSubview, _ width: CGFloat) -> (size: CGSize, proposal: ProposedViewSize) {
        let size = view.sizeThatFits(.unspecified)
        guard size.width > width else { return (size, .unspecified) }
        let proposal = ProposedViewSize(width: width, height: nil)
        return (view.sizeThatFits(proposal), proposal)
    }
    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = fit(view, width).size
            if x > 0 && x + size.width > width { x = 0; y += line + spacing; line = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            widest = max(widest, x - spacing)
            line = max(line, size.height)
        }
        return (points, widest, y + line)
    }
}

/// Pill chip: bone when off, filled with `color` when on.
struct PPill: View {
    let title: String
    let on: Bool
    var color: Color = Palette.ink
    var onInk: Color = .white
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.prometheus(13, .bold))
                .padding(.horizontal, 12).frame(minHeight: 32)
                .foregroundStyle(on ? onInk : Palette.ink)
                .background(on ? color : Palette.bone, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: on)
    }
}

// MARK: Task colors

extension Palette {
    /// A task's fill: its pillar color, warm gray for a to-do.
    static func task(_ name: String?) -> Color { name == "todo" || name == nil ? muted : pillar(name) }
    static func taskInk(_ name: String?) -> Color { text(on: task(name)) }

    /// Text on a colored fill: black on light fills (amber, sky), where white reads below 3:1;
    /// white on the rest.
    static func text(on fill: Color) -> Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(fill).getRed(&r, green: &g, blue: &b, alpha: &a) else { return .white }
        func linear(_ c: CGFloat) -> CGFloat { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        return 1.05 / (luminance + 0.05) < 3 ? ink : .white
    }
}

// MARK: Pop-up sheets: one size everywhere

/// Holds a pop-up at 75% of the screen. iOS lifts a sheet by the keyboard's height; taking that off
/// the sheet's own height keeps its top edge where it was, with the keyboard over its lower part.
private struct PopupSize: ViewModifier {
    @State private var keyboard: CGFloat = 0

    private var height: CGFloat {
        let screen = UIScreen.main.bounds.height
        // Sheet heights leave out the bottom inset, part of which iOS uses as the floating gap.
        return max(160, screen * 0.75 - 15 - keyboard)
    }

    func body(content: Content) -> some View {
        content
            .presentationDetents([.height(height)])
            .presentationDragIndicator(.visible)
            .presentationContentInteraction(.scrolls)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
                keyboard = max(0, UIScreen.main.bounds.height - frame.minY)
            }
    }
}

extension View {
    /// Every pop-up card in the app is exactly 75% of the screen: no other height, and it never grows.
    /// Content that doesn't fit scrolls inside it.
    func popupSize() -> some View {
        modifier(PopupSize())
    }

    /// `.sheet`, always at the shared pop-up size. Use this instead of `.sheet` for every pop-up.
    func popupSheet<Content: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
                                   @ViewBuilder content: @escaping () -> Content) -> some View {
        sheet(isPresented: isPresented, onDismiss: onDismiss) { content().popupSize() }
    }

    func popupSheet<Item: Identifiable, Content: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                       @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        sheet(item: item, onDismiss: onDismiss) { content($0).popupSize() }
    }
}
