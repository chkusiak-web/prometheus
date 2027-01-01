import SwiftUI

/// A check-in in progress. Everything starts empty, so nothing you didn't choose is ever saved.
struct Feeling {
    var corner: String?
    var word: String?
    var stress: Int?
    var drive: Int?

    /// The four kinds of feeling, in the button's order: clockwise from the top left.
    static let ring = ["Wired", "Bright", "Easy", "Spent"]

    static func color(_ corner: String?) -> Color {
        switch corner {
        case "Wired": Journal.pillar("body")
        case "Bright": Journal.soul
        case "Easy": Color(hex: "#22C07A")
        default: Journal.pillar("mind")
        }
    }
}

/// A black plus in a ring of the four feelings, or all in the colour of your last one.
struct FeelingButton: View {
    let corner: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                ForEach(Array(Feeling.ring.enumerated()), id: \.offset) { index, name in
                    Quarter(index: index).fill(Feeling.color(corner.flatMap { Feeling.ring.contains($0) ? $0 : nil } ?? name))
                }
                Circle().fill(Journal.ink).frame(width: 45, height: 45)
                Image(systemName: "plus").font(.system(size: 19, weight: .bold)).foregroundStyle(.white)
            }
            .frame(width: 72, height: 72).contentShape(Circle())
        }
        .buttonStyle(JournalPress())
        .accessibilityLabel("Check in on feelings")
    }

    private struct Quarter: Shape {
        let index: Int
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.midX, y: rect.midY))
                path.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: rect.width / 2,
                            startAngle: .degrees(Double(index) * 90 + 180), endAngle: .degrees(Double(index) * 90 + 270), clockwise: false)
                path.closeSubpath()
            }
        }
    }
}

/// Four big feelings, then how stressed and how driven.
struct FeelingPicker: View {
    @Binding var feeling: Feeling
    let next: () -> Void

    private var ready: Bool { feeling.corner != nil && feeling.stress != nil && feeling.drive != nil }

    var body: some View {
        VStack(spacing: 0) {
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow { tile("Wired"); tile("Bright") }
                GridRow { tile("Spent"); tile("Easy") }
            }
            .aspectRatio(1, contentMode: .fit)
            VStack(spacing: 0) {
                level("Stress", $feeling.stress)
                level("Drive", $feeling.drive)
            }
            .padding(.top, 22)
            Spacer(minLength: 0)
            HStack {
                Spacer()
                JournalRound(label: "Choose a word", icon: .symbol("chevron.right"), size: 72, action: next)
                    .opacity(ready ? 1 : 0.3).disabled(!ready)
            }
        }
        .padding(.bottom, 24)
        .sensoryFeedback(.selection, trigger: feeling.corner)
        .sensoryFeedback(.selection, trigger: feeling.stress)
        .sensoryFeedback(.selection, trigger: feeling.drive)
    }

    private func tile(_ name: String) -> some View {
        let on = feeling.corner == name, dimmed = feeling.corner != nil && !on
        return Button {
            withAnimation(.smooth(duration: 0.2)) {
                if !on { feeling.word = nil }
                feeling.corner = name
            }
        } label: {
            Text(name.uppercased()).font(.journal42).foregroundStyle(Journal.ink).lineLimit(1).minimumScaleFactor(0.6)
                .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .background(Feeling.color(name), in: RoundedRectangle(cornerRadius: 24))
                .contentShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .opacity(dimmed ? 0.5 : 1).scaleEffect(dimmed ? 0.94 : 1)
        .accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func level(_ name: String, _ value: Binding<Int?>) -> some View {
        HStack(spacing: 0) {
            Text(name).font(.journal28()).foregroundStyle(Journal.text).lineLimit(1)
            Spacer(minLength: 0)
            ForEach(1...5, id: \.self) { step in
                Button { withAnimation(.easeOut(duration: 0.16)) { value.wrappedValue = step } } label: {
                    Circle().fill(Journal.bone.opacity(step <= value.wrappedValue ?? 0 ? 1 : 0))
                        .overlay(Circle().strokeBorder(Journal.bone, lineWidth: 2))
                        .frame(width: 30, height: 30).frame(width: 48, height: 48).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(name) \(step) of 5").accessibilityAddTraits(step == value.wrappedValue ? .isSelected : [])
            }
        }
        .padding(.trailing, -9).frame(height: 64)
    }
}

/// The feeling's 24 words as a honeycomb, the ones you use most first.
struct WordPicker: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var feeling: Feeling
    let counts: [String: Int]
    let save: () -> Void
    @State private var shown = false

    private var words: [String] {
        let all = HabitCatalog.current?.corners.first { $0.n == feeling.corner }?.words ?? []
        return MindLogic.mostUsed(all, counts: counts)
    }

    var body: some View {
        let color = Feeling.color(feeling.corner)
        VStack(spacing: 8) {
            GeometryReader { space in
                let words = words
                let comb = Honeycomb(count: words.count, size: space.size)
                ForEach(Array(words.enumerated()), id: \.element) { index, word in
                    let on = feeling.word == word, spot = comb.spot(index)
                    Button { withAnimation(.easeOut(duration: 0.2)) { feeling.word = word } } label: {
                        ZStack {
                            Hexagon().fill(Journal.ink)
                            Hexagon().fill(color.opacity(on ? 1 : 0.34))
                            Text(word).font(Font(Archivo.uiFont(15, weight: 800, width: 62)))
                                .foregroundStyle(on ? Journal.ink : Journal.bone).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 6)
                        }
                        .frame(width: comb.width, height: comb.height).contentShape(Hexagon())
                    }
                    .buttonStyle(.plain)
                    .scaleEffect(shown ? 1 : 0.4).opacity(shown ? 1 : 0)
                    .animation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.3).delay(Double(spot.row) * 0.035 + Double(spot.column) * 0.02), value: shown)
                    .position(spot.center)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            // The comb runs wider than the page's margins.
            .padding(.horizontal, -Journal.margin)
            HStack(spacing: 12) {
                Text(roomy: (feeling.word ?? "Pick a word").uppercased(), gap: 4).font(.journal42).foregroundStyle(color)
                    .lineLimit(1).minimumScaleFactor(0.6).opacity(feeling.word == nil ? 0.7 : 1)
                Spacer(minLength: 0)
                JournalRound(label: "Save check-in", icon: .symbol("checkmark"), size: 72, action: save)
                    .opacity(feeling.word == nil ? 0.3 : 1).disabled(feeling.word == nil)
            }
        }
        .padding(.top, -10).padding(.bottom, 24)
        .onAppear { shown = true }
        .sensoryFeedback(.selection, trigger: feeling.word)
    }
}

/// Rows of three and four hexagons, sized to fill the space they get.
private struct Honeycomb {
    let width: CGFloat
    let height: CGFloat
    private let stepX: CGFloat
    private let stepY: CGFloat
    private let middle: CGFloat

    init(count: Int, size: CGSize) {
        // 84 by 96 with 2 points between, in seven rows, on a 390-point page.
        let rows = CGFloat((count / 7) * 2 + (count % 7 == 0 ? 0 : count % 7 > 3 ? 2 : 1))
        let scale = min(size.width / 390, size.height / ((max(1, rows) - 1) * 74.48 + 96), 1.2)
        width = 84 * scale
        height = 96 * scale
        stepX = 86 * scale
        stepY = 74.48 * scale
        middle = size.width / 2
    }

    func spot(_ index: Int) -> (row: Int, column: Int, center: CGPoint) {
        let place = index % 7, long = place > 2
        let row = index / 7 * 2 + (long ? 1 : 0), column = long ? place - 3 : place
        return (row, column, CGPoint(x: middle + (CGFloat(column) - (long ? 1.5 : 1)) * stepX, y: height / 2 + CGFloat(row) * stepY))
    }
}

/// A pointy-topped hexagon with soft corners.
private struct Hexagon: Shape {
    func path(in rect: CGRect) -> Path {
        let corner = rect.width * 4 / 84
        let x = rect.width / 2, y = rect.height / 2
        let points = [(0, -1), (1, -0.5), (1, 0.5), (0, 1), (-1, 0.5), (-1, -0.5)].map {
            CGPoint(x: rect.midX + $0.0 * (x - 0.8), y: rect.midY + $0.1 * (y - 1))
        }
        return Path { path in
            path.move(to: CGPoint(x: (points[5].x + points[0].x) / 2, y: (points[5].y + points[0].y) / 2))
            for i in points.indices { path.addArc(tangent1End: points[i], tangent2End: points[(i + 1) % 6], radius: corner) }
            path.closeSubpath()
        }
    }
}
