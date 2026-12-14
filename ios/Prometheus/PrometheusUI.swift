import SwiftUI

// Shared app-styled pieces, matching the prototype's sheet, row, stepper,
// main button and big light numeral.

/// Paper sheet: uppercase kicker, display title, round ✕, scrolling body and
/// an optional pinned footer (usually a PPrimaryButton).
struct PSheet<Content: View, Footer: View>: View {
    @Environment(\.dismiss) private var dismiss
    let kicker: String
    let title: String
    var background: Color = Palette.paper
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    if !kicker.isEmpty {
                        Text(kicker.uppercased()).font(.prometheusLabel).tracking(0.9)
                            .foregroundStyle(Palette.muted)
                    }
                    Text(title.uppercased()).font(.prometheusTitle)
                        .lineLimit(2).minimumScaleFactor(0.6)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 8)
                PCloseButton { dismiss() }
            }
            .padding(.horizontal, 16).padding(.top, 22).padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) { content }
                    .padding(.horizontal, 16).padding(.bottom, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            footer.padding(.horizontal, 16).padding(.bottom, 8)
        }
        .foregroundStyle(Palette.ink).tint(Palette.ink)
        .presentationBackground(background)
        .popupSize()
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
            Text(title).font(.prometheusBodyBold)
                .frame(maxWidth: .infinity, minHeight: 52)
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
    @Binding var value: Int
    var range: ClosedRange<Int> = 1...5
    var low = ""
    var high = ""
    var selectedFill: Color = Palette.ink
    var selectedInk: Color = .white
    var fill: Color = Palette.bone
    var ink: Color = Palette.ink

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
        .font(.prometheusLabel).tracking(0.9).foregroundStyle(Palette.muted)
        .padding(.top, 6)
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
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }
    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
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

// MARK: Time boxes and start wheel (shared by the block and task sheets)

/// Length is set only with these boxes: 15 min to 2 h. No -/+ stepper.
struct PTimeBoxes: View {
    @Binding var length: Int
    var fill: Color = Palette.ink
    var ink: Color = .white
    static let values = [15, 30, 45, 60, 90, 120]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
            ForEach(Self.values, id: \.self) { value in
                Button { length = value } label: {
                    Text(TodayFormat.length(value)).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
                }
                .buttonStyle(PrometheusTile(selected: length == value, fill: fill, ink: ink))
                .accessibilityAddTraits(length == value ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: length)
    }
}

/// Start time as a wheel in quarter hours. With `allowsNone`, the first row is "Not yet" (nil).
struct PTimeWheel: View {
    @Binding var start: Int?
    let range: ClosedRange<Int>
    var allowsNone = false

    private var values: [Int] {
        let first = (range.lowerBound + PlanMath.step - 1) / PlanMath.step * PlanMath.step
        var out = first <= range.upperBound ? Array(stride(from: first, through: range.upperBound, by: PlanMath.step)) : []
        // Keep an existing off-grid or out-of-range start selectable.
        if let start, !out.contains(start) { out.append(start); out.sort() }
        return out
    }

    var body: some View {
        Picker("Starts", selection: $start) {
            if allowsNone { Text("Not yet").tag(Int?.none) }
            ForEach(values, id: \.self) { Text(TodayFormat.time($0)).tag(Int?.some($0)) }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity).frame(height: 130).clipped()
        .background(Palette.bone, in: RoundedRectangle(cornerRadius: 14))
        .sensoryFeedback(.selection, trigger: start)
    }
}


// MARK: Pop-up sheets: one size everywhere

extension View {
    /// Every pop-up card in the app is exactly 60% of the screen: no other height, and it never grows.
    /// Content that doesn't fit scrolls inside it.
    func popupSize() -> some View {
        presentationDetents([.fraction(0.6)])
            .presentationDragIndicator(.visible)
            .presentationContentInteraction(.scrolls)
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

extension View {
    /// The whole row does what its round button does, not just the button. VoiceOver keeps the button.
    func rowTap(_ action: @escaping () -> Void) -> some View {
        contentShape(RoundedRectangle(cornerRadius: 14)).onTapGesture(perform: action)
    }
}
