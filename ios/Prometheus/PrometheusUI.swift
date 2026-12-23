import SwiftUI

// Shared app-styled pieces, matching the prototype's sheet, row, stepper,
// main button and big light numeral.

// MARK: The planner's type scale

/// The planner and every pop-up use only these sizes: 11 label caps, 13, 15, 28 and 44 condensed, 56.
/// They grow with Dynamic Type up to about twice their size, so full layouts still hold.
extension Font {
    static var paperLabel: Font { paper(11, weight: 700, cap: 20) }
    static func paper13(_ weight: CGFloat = 700) -> Font { paper(13, weight: weight, cap: 24) }
    static func paper15(_ weight: CGFloat = 700) -> Font { paper(15, weight: weight, cap: 28) }
    static var paper28: Font { paper(28, weight: 800, width: 62, cap: 44) }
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

// MARK: Pillar tiles, length boxes and the start wheel (shared by the task, block and move sheets)

/// The four pillars, each with its color dot; the chosen one fills.
struct PPillarTiles: View {
    @Binding var pillar: String?

    var body: some View {
        HStack(spacing: 6) {
            ForEach(["mind", "body", "soul", "todo"], id: \.self) { item in
                let on = pillar == item
                let color = Palette.task(item), ink = Palette.taskInk(item)
                Button { withAnimation(.smooth(duration: 0.2)) { pillar = item } } label: {
                    HStack(spacing: 6) {
                        Circle().fill(on ? ink : color).frame(width: 9, height: 9)
                        Text(item == "todo" ? "To-do" : item.capitalized).font(.paper13()).lineLimit(1).minimumScaleFactor(0.5)
                    }
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(on ? ink : Palette.ink)
                    .background(on ? color : Palette.bone, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: pillar)
    }
}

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

    /// A ticked task: a quiet fill with full-strength gray text and a tick, never faded.
    static let doneFill = Color(red: 236 / 255, green: 232 / 255, blue: 225 / 255)
    static let doneInk = Color(hex: "#5E5952")
    /// The same on the dark planner.
    static let doneFillDark = Color(hex: "#3A3A3F")
    static let doneInkDark = Color(hex: "#C9C3BA")
}

/// Length is set only with these boxes: 15 min to 2 h, three across.
struct PTimeBoxes: View {
    @Binding var length: Int?
    static let values = [15, 30, 45, 60, 90, 120]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(Self.values, id: \.self) { value in
                let on = length == value
                Button { length = value } label: {
                    Text(TodayFormat.length(value)).font(.paper15(800)).lineLimit(1).minimumScaleFactor(0.5)
                        .padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(on ? .white : Palette.ink)
                        .background(on ? Palette.ink : Palette.bone, in: RoundedRectangle(cornerRadius: 14))
                        .contentShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: length)
    }
}

/// One choice out of a few, side by side in a bone track.
struct PSegment: View {
    let options: [String]
    @Binding var selected: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, title in
                Button { selected = index } label: {
                    Text(title).font(.paper13()).lineLimit(1).minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .foregroundStyle(selected == index ? Palette.ink : Palette.muted)
                        .background(selected == index ? .white : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(selected == index ? .isSelected : [])
            }
        }
        .padding(3).background(Palette.bone, in: RoundedRectangle(cornerRadius: 11))
        .sensoryFeedback(.selection, trigger: selected)
    }
}

/// Start time as a full-width wheel in quarter hours, seven rows tall, the middle one large.
/// With `allowsNone`, the first row is "Not yet" (nil).
struct PTimeWheel: View {
    @Binding var start: Int?
    let range: ClosedRange<Int>
    var allowsNone = false

    private var values: [Int?] {
        let first = (range.lowerBound + PlanMath.step - 1) / PlanMath.step * PlanMath.step
        var out = first <= range.upperBound ? Array(stride(from: first, through: range.upperBound, by: PlanMath.step)) : []
        // Keep an existing off-grid or out-of-range start selectable.
        if let start, !out.contains(start) { out.append(start); out.sort() }
        return (allowsNone ? [nil] : []) + out
    }

    var body: some View {
        let values = values
        let index = values.firstIndex(of: start) ?? 0
        WheelRows(values: values, selected: index) { start = values[$0] }
            .frame(height: 250)
            .background { RoundedRectangle(cornerRadius: 8).fill(.white).frame(height: 44).padding(.horizontal, 6) }
            .background(Palette.bone, in: RoundedRectangle(cornerRadius: 12))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .sensoryFeedback(.selection, trigger: start)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Starts")
            .accessibilityValue(start.map(TodayFormat.time) ?? "Not yet")
            .accessibilityAdjustableAction { direction in
                let next = index + (direction == .increment ? 1 : -1)
                if values.indices.contains(next) { start = values[next] }
            }
    }
}

/// The wheel's rows. A UIKit table: a SwiftUI scroll view inside the sheet's own one never gets the drag.
private struct WheelRows: UIViewRepresentable {
    let values: [Int?]
    let selected: Int
    let pick: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Table {
        let table = Table(frame: .zero, style: .plain)
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.register(Row.self, forCellReuseIdentifier: "row")
        table.rowHeight = Table.row
        table.separatorStyle = .none
        table.backgroundColor = .clear
        table.showsVerticalScrollIndicator = false
        table.decelerationRate = .fast
        table.scrollsToTop = false
        table.contentInsetAdjustmentBehavior = .never
        table.selected = selected
        return table
    }

    func updateUIView(_ table: Table, context: Context) {
        let changed = context.coordinator.parent.values != values
        context.coordinator.parent = self
        if changed { table.reloadData() }
        // Follow a quick pick, never the wheel's own turning.
        guard changed || table.selected != selected, !table.isTracking, !table.isDecelerating else { return }
        table.selected = selected
        table.center(selected, animated: !changed && table.window != nil)
    }

    final class Table: UITableView {
        static let row: CGFloat = 34
        var selected = 0
        private var laidOut: CGFloat = 0

        func center(_ index: Int, animated: Bool) {
            setContentOffset(CGPoint(x: 0, y: CGFloat(index) * Self.row - contentInset.top), animated: animated)
        }

        var centered: Int { Int(((contentOffset.y + contentInset.top) / Self.row).rounded()) }

        override func layoutSubviews() {
            if bounds.height > 0, laidOut != bounds.height {
                laidOut = bounds.height
                contentInset.top = (bounds.height - Self.row) / 2
                contentInset.bottom = contentInset.top
                super.layoutSubviews()
                center(selected, animated: false)
            }
            super.layoutSubviews()
            let middle = centered
            for case let cell as Row in visibleCells {
                if let index = indexPath(for: cell)?.row { cell.style(distance: abs(index - middle)) }
            }
        }
    }

    /// Hour, minute and AM/PM in columns. The wheel keeps its size at every text size: its middle
    /// row is already large type.
    final class Row: UITableViewCell {
        private let hour = UILabel(), minute = UILabel(), half = UILabel(), none = UILabel()

        override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
            super.init(style: style, reuseIdentifier: reuseIdentifier)
            backgroundColor = .clear
            selectionStyle = .none
            hour.textAlignment = .right
            minute.textAlignment = .center
            none.textAlignment = .center
            for label in [hour, minute, half, none] { contentView.addSubview(label) }
        }

        required init?(coder: NSCoder) { nil }

        func show(_ value: Int?) {
            let parts = value.map { TodayFormat.clock($0).split(whereSeparator: { $0 == ":" || $0 == " " }).map(String.init) }
            hour.text = parts?[0]
            minute.text = parts?[1]
            half.text = parts?[2]
            none.text = value == nil ? "Not yet" : nil
        }

        func style(distance: Int) {
            let font = distance == 0 ? Archivo.uiFont(28, weight: 700) : Archivo.uiFont(distance > 2 ? 13 : 15, weight: 600)
            let ink = UIColor(distance == 0 ? Palette.ink : Color(hex: distance > 2 ? "#B5AFA6" : "#8B857C"))
            for label in [hour, minute, half, none] { label.font = font; label.textColor = ink }
            half.isHidden = distance != 0
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let middle = contentView.bounds.midX, height = contentView.bounds.height
            minute.frame = CGRect(x: middle - 24, y: 0, width: 48, height: height)
            hour.frame = CGRect(x: middle - 94, y: 0, width: 60, height: height)
            half.frame = CGRect(x: middle + 34, y: 0, width: 70, height: height)
            none.frame = contentView.bounds
        }
    }

    final class Coordinator: NSObject, UITableViewDataSource, UITableViewDelegate {
        var parent: WheelRows
        init(_ parent: WheelRows) { self.parent = parent }

        func tableView(_ table: UITableView, numberOfRowsInSection section: Int) -> Int { parent.values.count }

        func tableView(_ table: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
            let cell = table.dequeueReusableCell(withIdentifier: "row", for: path)
            (cell as? Row)?.show(parent.values[path.row])
            return cell
        }

        func tableView(_ table: UITableView, didSelectRowAt path: IndexPath) {
            (table as? Table)?.center(path.row, animated: true)
            parent.pick(path.row)
            (table as? Table)?.selected = path.row
        }

        func scrollViewDidScroll(_ scroll: UIScrollView) {
            guard let table = scroll as? Table, table.isTracking || table.isDecelerating,
                  parent.values.indices.contains(table.centered), table.selected != table.centered else { return }
            table.selected = table.centered
            parent.pick(table.centered)
        }

        func scrollViewWillEndDragging(_ scroll: UIScrollView, withVelocity velocity: CGPoint,
                                       targetContentOffset target: UnsafeMutablePointer<CGPoint>) {
            let top = scroll.contentInset.top
            let index = min(max(0, ((target.pointee.y + top) / Table.row).rounded()), CGFloat(parent.values.count - 1))
            target.pointee.y = index * Table.row - top
        }
    }
}

// MARK: The headline you type into

/// A task's name as the sheet's big condensed title. Shown in capitals, stored as typed.
struct PHeadlineField: View {
    @Binding var text: String
    var prompt = "What needs doing?"

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(prompt.uppercased()).font(.paper44).foregroundStyle(Color(hex: "#C4BEB5"))
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            CapsTextView(text: $text, label: prompt)
        }
        .padding(.top, 4)
    }
}

private struct CapsTextView: UIViewRepresentable {
    @Binding var text: String
    let label: String

    func makeCoordinator() -> Coordinator { Coordinator($text) }

    func makeUIView(context: Context) -> CapsView {
        let view = CapsView(usingTextLayoutManager: false)
        view.layoutManager.delegate = context.coordinator
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.returnKeyType = .done
        view.tintColor = UIColor(Palette.pillar("mind"))
        view.textColor = UIColor(Palette.ink)
        view.font = Archivo.paperUIFont(44)
        view.accessibilityLabel = label
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: CapsView, context: Context) {
        context.coordinator.text = $text
        if view.text != text { view.text = text }
        view.setNeedsLayout()
    }

    /// 44 pt while the name fits two lines, 28 pt beyond that. SwiftUI also asks about widths it
    /// won't use, so measuring never touches the view; the real width sets the font in `CapsView`.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: CapsView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: ceil(CapsView.height(text, CapsView.font(for: text, width: width), width)))
    }

    final class CapsView: UITextView {
        override func layoutSubviews() {
            super.layoutSubviews()
            let next = Self.font(for: text, width: bounds.width)
            if bounds.width > 0, font != next { font = next }
        }

        static func font(for text: String, width: CGFloat) -> UIFont {
            let big = Archivo.paperUIFont(44)
            return height(text, big, width) > big.lineHeight * 2.5 ? Archivo.paperUIFont(28) : big
        }

        static func height(_ text: String, _ font: UIFont, _ width: CGFloat) -> CGFloat {
            max(font.lineHeight, (text.uppercased() as NSString).boundingRect(
                with: CGSize(width: width, height: .greatestFiniteMagnitude),
                options: .usesLineFragmentOrigin, attributes: [.font: font], context: nil).height)
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate, NSLayoutManagerDelegate {
        var text: Binding<String>
        init(_ text: Binding<String>) { self.text = text }

        func textViewDidChange(_ view: UITextView) { text.wrappedValue = view.text }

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
