import SwiftUI
import CoreText

@main
struct PrometheusApp: App {
    init() {
        for face in ["Archivo-Regular", "Archivo-PrometheusDisplay", "Archivo-PrometheusLabel"] {
            if let url = Bundle.main.url(forResource: face, withExtension: "ttf", subdirectory: "Fonts") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            PrometheusRootView()
        }
    }
}

private enum PrometheusTab: String, CaseIterable, Identifiable {
    case today = "Today"
    case mind = "Mind"
    case body = "Body"
    case soul = "Soul"
    case hero = "Hero"

    var id: Self { self }

}

enum Palette {
    static let bone = Color(red: 236 / 255, green: 232 / 255, blue: 225 / 255)
    static let paper = Color(red: 251 / 255, green: 250 / 255, blue: 247 / 255)
    static let ink = Color(red: 23 / 255, green: 23 / 255, blue: 26 / 255)
    static let charcoal = Color(red: 42 / 255, green: 42 / 255, blue: 46 / 255)
    static let muted = Color(red: 111 / 255, green: 106 / 255, blue: 99 / 255)
    static let stone = Color(red: 217 / 255, green: 212 / 255, blue: 204 / 255)
    static func pillar(_ name: String?) -> Color {
        switch name {
        case "mind": Color(hex: "#2F5BEA")
        case "body": ember
        case "soul": Color(hex: "#FFB000")
        default: stone
        }
    }
    static let ember = Color(red: 255 / 255, green: 74 / 255, blue: 28 / 255)
}

private struct PrometheusRootView: View {
    @State private var log = NativeLog()
    @State private var selection: PrometheusTab = .today
    @State private var bodyTool: BodyTool?

    var body: some View {
        NavigationStack {
            Group {
                if selection == .today {
                    NativeTodayView(log: log)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            switch selection {
                            case .today: EmptyView()
                            case .body: bodyScreen
                            case .mind: NativeMindView(log: log)
                            case .soul: NativeSoulView(log: log)
                            case .hero: NativeHeroView(log: log)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(maxWidth: 520)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .foregroundStyle(Palette.ink)
            .background(alignment: .top) {
                if selection == .soul {
                    Palette.bone.frame(height: 300).ignoresSafeArea(edges: .top)
                }
            }
            .background((selection == .soul ? Palette.ink : Palette.bone).ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { tabBar }
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: selection) { _, _ in log.reload() }
            .sheet(item: $bodyTool) { BodyToolView(log: log, tool: $0) }
            .alert("Could not save or load data", isPresented: Binding(get: { log.error != nil }, set: { if !$0 { log.error = nil } })) {
                Button("OK") { log.error = nil }
            } message: { Text(log.error ?? "") }
        }
        .font(.prometheusBody)
    }

    @State private var back = false

    private var days: [String: [String: Any]] { log.dayMap }
    private var bodyScreen: some View {
        let weights = log.root["weights"] as? [String: Double] ?? [:]
        let weight = weights.keys.sorted().last.flatMap { weights[$0] }
        let sleep = days[BodyDate.today]?["sleep"] as? [String: Int]
        let weekly = log.liftDays(in: BodyDate.week(BodyDate.today))
        let today = BodyDate.today
        let training = NativeTraining.dates(in: log.root, today: today)
        let workouts = log.workouts.compactMap { log.decode($0, as: NativeRun.self) }
        let lifted = workouts.contains { $0.day == today && $0.endedAt != nil && $0.bodySession != nil }
        var highlights: [String: Color] = [:]
        for workout in workouts where workout.endedAt != nil && (workout.day == today || workout.day == BodyDate.add(today, days: -1)) {
            for exercise in workout.ex where exercise.sets.contains(where: \.done) {
                if let muscle = NativeTraining.muscles[exercise.name]?.first { highlights[muscle] = Color(hex: "#A8201A") }
            }
        }
        if !lifted, let index = training.firstIndex(of: today), case .lift(_, let lifts) = NativeTraining.session(index) {
            for lift in lifts {
                if let muscle = NativeTraining.muscles[lift.name]?.first { highlights[muscle] = Palette.ember }
            }
        }
        return Group {
            Text("BODY").font(.prometheusTitle).accessibilityAddTraits(.isHeader)
            HStack(spacing: 10) {
                Button { bodyTool = .weight } label: { stat("Weight", weight.map { $0.formatted() + " lb" } ?? "–") }.buttonStyle(.plain)
                Divider()
                Button { bodyTool = .sleep } label: { stat("Sleep", sleepLabel(sleep)) }.buttonStyle(.plain)
                Divider()
                stat("Lifting days", "\(weekly)/\(log.liftingTarget)")
            }.prometheusCard()
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                NavigationLink { NativeWorkoutView(log: log) } label: {
                    bodyTile("Start workout", icon: "dumbbell")
                }.buttonStyle(.plain)
                Button { bodyTool = .steps } label: { bodyTile("Steps", icon: "figure.walk") }.buttonStyle(.plain)
                NavigationLink { NativeFoodView(log: log) } label: {
                    bodyTile("Log food", icon: "fork.knife")
                }.buttonStyle(.plain)
                Button {
                    log.updateDay(today) { day in
                        let count = day["water"] as? Int ?? 0
                        day["water"] = count >= 8 ? 0 : count + 1
                    }
                } label: {
                    bodyTile("Water", icon: "drop", detail: "\(days[today]?["water"] as? Int ?? 0)/8")
                }.buttonStyle(.plain).accessibilityHint("Add a glass")
            }.frame(maxWidth: 264).frame(maxWidth: .infinity)
            ZStack(alignment: .bottomLeading) {
                MuscleFigure(back: back, highlights: highlights)
                    .frame(height: 406)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(back ? "Back muscle illustration" : "Front muscle illustration")
                HStack(spacing: 0) {
                    ForEach([false, true], id: \.self) { side in
                        Button(side ? "Back" : "Front") { back = side }
                            .font(.prometheusCaption.weight(.semibold))
                            .foregroundStyle(back == side ? .white : Palette.muted)
                            .padding(.horizontal, 9).padding(.vertical, 6)
                            .background(back == side ? Palette.ink : .clear, in: Capsule())
                            .frame(minHeight: 44)
                            .accessibilityAddTraits(back == side ? .isSelected : [])
                    }
                }.buttonStyle(.plain)
            }
            HStack(spacing: 14) {
                legend("Today’s plan", symbol: "circle.fill", color: Palette.ember)
                legend("Sore", symbol: "circle.fill", color: Color(hex: "#A8201A"))
                legend("Ready", symbol: "circle", color: Palette.muted)
            }.font(.prometheusLabel).frame(maxWidth: .infinity)
        }
    }

    private func bodyTile(_ title: String, icon: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).font(.system(size: 20, weight: .medium))
            Spacer(minLength: 2)
            Text(title).font(.prometheusBody.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            if let detail { Text(detail).font(.prometheusLabel).monospacedDigit().foregroundStyle(Palette.muted) }
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .aspectRatio(1, contentMode: .fit)
        .foregroundStyle(Palette.ink).background(Palette.paper, in: RoundedRectangle(cornerRadius: 14))
        .contentShape(Rectangle()).accessibilityElement(children: .combine)
    }

    private func legend(_ title: String, symbol: String, color: Color) -> some View {
        Label { Text(title).foregroundStyle(Palette.ink) } icon: { Image(systemName: symbol).foregroundStyle(color) }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Text(label).font(.prometheusLabel).foregroundStyle(Palette.muted)
            Text(value).font(.title3.monospacedDigit())
        }.frame(maxWidth: .infinity)
    }

    private func sleepLabel(_ sleep: [String: Int]?) -> String {
        guard let bed = sleep?["bed"], let wake = sleep?["wake"] else { return "–" }
        let minutes = (wake - bed + 1440) % 1440
        return String(format: "%dh %02dm", minutes / 60, minutes % 60)
    }

    private func blockTimeLabel(_ minutes: Int) -> String {
        let date = Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(minutes % 1440) * 60)
        return date.formatted(.dateTime.hour().minute())
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(PrometheusTab.allCases) { tab in
                Button {
                    selection = tab
                } label: {
                    TabGlyph(tab: tab)
                        .strokeBorder(selection == tab ? .white : Palette.stone, lineWidth: 1.8)
                        .frame(width: 24, height: 24)
                        .frame(width: 48, height: 44)
                        .background(selection == tab ? Palette.ember : .clear, in: Capsule())
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.rawValue)
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .padding(6)
        .background(selection == .hero || selection == .soul ? Palette.charcoal : Palette.ink, in: Capsule())
        .frame(maxWidth: 488)
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity)
        .background(selection == .soul ? Palette.ink : selection == .today ? Color.clear : Palette.bone)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }
}

private struct TabGlyph: InsettableShape {
    let tab: PrometheusTab
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: insetAmount, dy: insetAmount)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: box.minX + box.width * x / 24, y: box.minY + box.height * y / 24)
        }

        switch tab {
        case .mind:
            return Path(ellipseIn: CGRect(origin: point(4.5, 4.5), size: CGSize(width: box.width * 15 / 24, height: box.height * 15 / 24)))
        case .body:
            return Path(CGRect(origin: point(5, 5), size: CGSize(width: box.width * 14 / 24, height: box.height * 14 / 24)))
        case .today:
            return polygon([point(4, 6), point(20, 6), point(12, 20)])
        case .soul:
            return polygon([point(12, 3.5), point(20.5, 12), point(12, 20.5), point(3.5, 12)])
        case .hero:
            return polygon([point(12, 4), point(20.5, 19), point(3.5, 19)])
        }
    }

    func inset(by amount: CGFloat) -> Self {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    private func polygon(_ points: [CGPoint]) -> Path {
        Path { path in
            path.addLines(points)
            path.closeSubpath()
        }
    }
}

extension Font {
    static let prometheusTitle = Font.custom("Archivo-PrometheusDisplay", size: 44, relativeTo: .largeTitle)
    static let prometheusHeading = Font.custom("Archivo-PrometheusDisplay", size: 30, relativeTo: .title)
    static let prometheusLabel = Font.custom("Archivo-PrometheusLabel", size: 11, relativeTo: .caption)
    static let prometheusBody = Font.custom("Archivo-Regular", size: 15, relativeTo: .body)
    static let prometheusHeadline = prometheusBody.weight(.semibold)
    static let prometheusSmall = Font.custom("Archivo-Regular", size: 13, relativeTo: .subheadline)
    static let prometheusCaption = Font.custom("Archivo-Regular", size: 12, relativeTo: .caption)

}

extension View {
    func prometheusCard(fill: Color = Palette.paper) -> some View {
        self.frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(fill, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct PrometheusPill: ButtonStyle {
    var fill = Palette.ink
    var ink = Color.white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.prometheusBody.weight(.bold))
            .foregroundStyle(ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(fill.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
    }
}

struct MuscleFigure: View {
    let back: Bool
    let highlights: [String: Color]

    var body: some View {
        let base = back ? "MuscleBack" : "MuscleFront"
        Image(base).resizable()
            .overlay {
                ForEach(highlights.keys.sorted(), id: \.self) { muscle in
                    Image("\(base)-\(muscle)").renderingMode(.template).resizable()
                        .foregroundStyle(highlights[muscle] ?? .clear)
                }
            }
            .aspectRatio(495.0 / 1050, contentMode: .fit)
    }
}


struct PrometheusTile: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.prometheusBody.weight(.semibold))
            .foregroundStyle(selected ? .white : Palette.ink)
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .background((selected ? Palette.ink : Palette.bone).opacity(configuration.isPressed ? 0.75 : 1),
                        in: RoundedRectangle(cornerRadius: 8))
    }
}
