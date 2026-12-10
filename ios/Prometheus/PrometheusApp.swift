import SwiftUI
import Combine
import CoreText

@main
struct PrometheusApp: App {
    @UIApplicationDelegateAdaptor(ReminderDelegate.self) private var reminderDelegate
    init() {
        if let url = Bundle.main.url(forResource: "Archivo-Variable", withExtension: "ttf", subdirectory: "Fonts") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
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
    /// The Mind quote label blue; also fills the daily idea card.
    static let sky = Color(hex: "#3FA9F5")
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
    /// The app day rolls at 4 AM. Rebuild the screens when it does, even if the app stays open.
    @State private var appDay = BodyDate.today
    @Environment(\.scenePhase) private var scenePhase
    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    private func checkRollover() {
        let day = BodyDate.today
        guard day != appDay else { return }
        log.reload()
        appDay = day
    }

    var body: some View {
        NavigationStack {
            Group {
                if selection == .today {
                    NativeTodayView(log: log)
                } else {
                    // The reader gives the visible height (inside the safe area and above the tab bar), so
                    // Soul's and Hero's last card can stretch to the bottom of the screen and no further.
                    GeometryReader { viewport in
                    ScrollView {
                        VStack(alignment: .leading, spacing: Spacing.block) {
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
                        .frame(minHeight: max(0, viewport.size.height - 20), alignment: .top)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                    }
                    // Extra room under the last row so it clears the floating tab bar.
                    .contentMargins(.bottom, Spacing.block, for: .scrollContent)
                    }
                }
            }
            .foregroundStyle(Palette.ink)
            .background(Palette.bone.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { tabBar }
            .toolbar(.hidden, for: .navigationBar)
            .id(appDay)
            .onChange(of: selection) { _, _ in log.reload() }
            .onChange(of: scenePhase) { _, phase in
                // Reload too: a mood tapped on a notification is saved while the app is in the background.
                if phase == .active { log.reload(); checkRollover(); Task { await Health.sync(log) } }
            }
            .onReceive(clock) { _ in checkRollover() }
            #if DEBUG
            // Simulator checks: launch with -openFood to land on the food screen.
            .task { if CommandLine.arguments.contains("-openFood") { selection = .body; eating = true } }
            #endif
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
            statsStrip
            // The figure gets the height; the Front/Back switch and the legend sit in its top corners.
            MuscleFigure(back: back, highlights: highlights)
                .frame(height: 468)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(back ? "Back muscle illustration" : "Front muscle illustration")
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 0) {
                        ForEach([false, true], id: \.self) { side in
                            Button(side ? "Back" : "Front") { back = side }
                                .font(.prometheusCaptionBold)
                                .foregroundStyle(back == side ? .white : Palette.muted)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(back == side ? Palette.ink : .clear, in: Capsule())
                                .accessibilityAddTraits(back == side ? .isSelected : [])
                        }
                    }
                    .buttonStyle(.plain).padding(3).background(Palette.stone.opacity(0.6), in: Capsule())
                    .frame(minHeight: 44)
                }
                .overlay(alignment: .topTrailing) {
                    VStack(alignment: .leading, spacing: 6) {
                        legend("Today’s plan", symbol: "circle.fill", color: Palette.ember)
                        legend("Sore", symbol: "circle.fill", color: Color(hex: "#A8201A"))
                        legend("Ready", symbol: "circle", color: Palette.muted)
                    }.font(.prometheusLabel).padding(.top, 8)
                }
            PPrimaryButton(title: "+ Log") { logging = true }
        }
        .sheet(isPresented: $logging, onDismiss: runPendingLog) { logSheet }
        .navigationDestination(isPresented: $workingOut) { NativeWorkoutView(log: log) }
        .navigationDestination(isPresented: $eating) { NativeFoodView(log: log) }
    }

    // MARK: Body stats and log sheet

    @State private var logging = false
    @State private var pendingLog: (() -> Void)?
    @State private var workingOut = false
    @State private var eating = false

    private var statsStrip: some View {
        let weights = log.root["weights"] as? [String: Double] ?? [:]
        let keys = weights.keys.sorted()
        let latestKey = keys.last
        let latest = latestKey.flatMap { weights[$0] }
        let earlier = latestKey.flatMap { last in keys.last { $0 <= BodyDate.add(last, days: -7) } }.flatMap { weights[$0] }
        let change = latest.flatMap { now in earlier.map { now - $0 } }
        let today = BodyDate.today
        let sleeps = (0..<7).compactMap { sleepMinutes(days[BodyDate.add(today, days: -$0)]?["sleep"] as? [String: Int]) }
        let tonight = sleepMinutes(days[today]?["sleep"] as? [String: Int])
        let average = sleeps.isEmpty ? nil : sleeps.reduce(0, +) / sleeps.count
        let weekly = log.liftDays(in: BodyDate.week(today))
        let lastWeek = log.liftDays(in: BodyDate.week(BodyDate.add(today, days: -7)))
        let amber = Color(hex: "#C98A00"), green = Color(hex: "#13A06F")
        return HStack(spacing: 0) {
            Button { bodyTool = .weight } label: {
                PStat(value: latest.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "–", label: "Weight",
                      delta: change.map { ($0 <= 0 ? "↓" : "↑") + abs($0).formatted(.number.precision(.fractionLength(1))) + " lb" } ?? " ",
                      deltaColor: amber, size: 30, alignment: .center).frame(maxWidth: .infinity)
            }.buttonStyle(.plain)
            Rectangle().fill(Palette.stone).frame(width: 1, height: 46)
            Button { bodyTool = .sleep } label: {
                PStat(value: (tonight ?? sleeps.first).map(clock) ?? "–", label: "Sleep",
                      delta: average.map { "avg " + clock($0) } ?? " ", deltaColor: amber, size: 30, alignment: .center)
                    .frame(maxWidth: .infinity)
            }.buttonStyle(.plain)
            Rectangle().fill(Palette.stone).frame(width: 1, height: 46)
            PStat(value: "\(weekly)/\(log.liftingTarget)", label: "Lifts",
                  delta: weekly == lastWeek ? "this week" : (weekly > lastWeek ? "↑" : "↓") + "\(abs(weekly - lastWeek)) vs last",
                  deltaColor: weekly >= lastWeek ? green : Palette.ember, size: 30, alignment: .center)
                .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 14)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 18))
    }

    private var logSheet: some View {
        let today = BodyDate.today
        let water = days[today]?["water"] as? Int ?? 0
        let left = log.foodTarget - log.caloriesToday
        let weights = log.root["weights"] as? [String: Double] ?? [:]
        let weight = weights[today] ?? weights.keys.sorted().last.flatMap { weights[$0] }
        let sleepDay = (0..<7).map { BodyDate.add(today, days: -$0) }.first { days[$0]?["sleep"] != nil }
        let sleep = sleepDay.flatMap { sleepMinutes(days[$0]?["sleep"] as? [String: Int]) }
        let training = NativeTraining.dates(in: log.root, today: today)
        let session = training.firstIndex(of: today).flatMap(NativeTraining.session)
        let lifted = log.workouts.compactMap { log.decode($0, as: NativeRun.self) }
            .contains { $0.day == today && $0.endedAt != nil && $0.bodySession != nil }
        let subtitle = lifted ? "\(session?.name ?? "Today’s lift") done · pick a routine"
            : (session?.name ?? "Pick a routine") + " · up next"
        let steps = (log.root["steps"] as? [String: Double])?[today]
        return PSheet(kicker: "", title: "Log", detents: [.fraction(0.64), .large]) {
            Button { closeLog { workingOut = true } } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("START WORKOUT").font(.prometheusTitle).lineLimit(1).minimumScaleFactor(0.6)
                    Text(subtitle).font(.prometheusSmall)
                }
                .foregroundStyle(.white).padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.ember, in: RoundedRectangle(cornerRadius: 18))
            }.buttonStyle(.plain)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                Button { closeLog { eating = true } } label: {
                    logTile("Food", value: "\(abs(left))", unit: "kcal \(left < 0 ? "over" : "left")", fill: Color(hex: "#4E9F6E"))
                }.buttonStyle(.plain)
                Button {
                    log.updateDay(today) { day in day["water"] = (day["water"] as? Int ?? 0) + 1 }
                } label: {
                    logTile("Water · tap +1", value: "\(water)/8", unit: "glasses", fill: Color(hex: "#3B5BDB"))
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.increase, trigger: water)
                .contextMenu {
                    Button("Remove a glass", systemImage: "minus") {
                        log.updateDay(today) { day in day["water"] = max(0, (day["water"] as? Int ?? 0) - 1) }
                    }
                }
                .accessibilityHint("Adds a glass. Hold to remove one.")
                Button { closeLog { bodyTool = .weight } } label: {
                    logTile("Weight", value: weight.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "–",
                            unit: weights[today] == nil ? "tap to weigh in" : "lb today", fill: Color(hex: "#F2B33D"), ink: Palette.ink)
                }.buttonStyle(.plain)
                Button { closeLog { bodyTool = .sleep } } label: {
                    logTile("Sleep", value: sleep.map { "\($0 / 60)H \($0 % 60)M" } ?? "–",
                            unit: sleepDay == nil ? "tap to log" : sleepDay == today ? "last night" : TodayFormat.headDate(sleepDay ?? today), fill: Color(hex: "#1B2A78"))
                }.buttonStyle(.plain)
            }
            Button { closeLog { bodyTool = .steps } } label: {
                HStack {
                    Text("STEPS").font(.prometheusLabel).tracking(0.9)
                    Spacer()
                    Text(steps.map { Int($0).formatted() } ?? "Log steps").font(.prometheusStat(20)).monospacedDigit()
                }
                .foregroundStyle(.white).padding(.horizontal, 16).frame(minHeight: 52)
                .background(Palette.charcoal, in: RoundedRectangle(cornerRadius: 14))
            }.buttonStyle(.plain)
        }
    }

    private func logTile(_ title: String, value: String, unit: String, fill: Color, ink: Color = .white) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title.uppercased()).font(.prometheusLabel).tracking(0.9).foregroundStyle(.white)
                .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                .background(Palette.ink)
            Spacer(minLength: 8)
            Text(value).font(Archivo.display(40))
                .lineLimit(1).minimumScaleFactor(0.5).monospacedDigit()
                .contentTransition(.numericText()).padding(.horizontal, 14)
            Text(unit).font(.prometheusSmall).padding(.horizontal, 14).padding(.bottom, 12)
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .leading)
        .background(fill)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }

    private func closeLog(_ then: @escaping () -> Void) {
        pendingLog = then
        logging = false
    }

    private func runPendingLog() {
        pendingLog?()
        pendingLog = nil
    }

    private func sleepMinutes(_ sleep: [String: Int]?) -> Int? {
        guard let bed = sleep?["bed"], let wake = sleep?["wake"] else { return nil }
        return (wake - bed + 1440) % 1440
    }

    private func clock(_ minutes: Int) -> String { "\(minutes / 60):" + String(format: "%02d", minutes % 60) }

    private func legend(_ title: String, symbol: String, color: Color) -> some View {
        Label { Text(title).foregroundStyle(Palette.ink) } icon: { Image(systemName: symbol).foregroundStyle(color) }
    }


    /// Soul and Hero end in a full-bleed ink card, so their bar flips to cream over it.
    private var creamBar: Bool { selection == .soul || selection == .hero }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(PrometheusTab.allCases) { tab in
                Button {
                    selection = tab
                } label: {
                    TabGlyph(tab: tab)
                        .strokeBorder(selection == tab ? .white : creamBar ? Palette.ink : Palette.stone, lineWidth: 1.8)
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
        .background(creamBar ? Palette.bone : Palette.ink, in: Capsule())
        .frame(maxWidth: 488)
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity)
        .background((creamBar ? Palette.ink : selection == .today ? Color.clear : Palette.bone).ignoresSafeArea(edges: .bottom))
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

/// Archivo variable font (wght 100–900, wdth 62–125), set by axis like the prototype's CSS.
enum Archivo {
    private static let postScriptName = "Archivo-SemiBold" // the variable font's default instance
    private static let weightAxis = 0x7767_6874 as NSNumber // 'wght'
    private static let widthAxis = 0x7764_7468 as NSNumber  // 'wdth'

    static func uiFont(_ size: CGFloat, weight: CGFloat = 400, width: CGFloat = 100) -> UIFont {
        let descriptor = UIFontDescriptor(fontAttributes: [
            .name: postScriptName,
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [weightAxis: weight, widthAxis: width]
        ])
        return UIFont(descriptor: descriptor, size: size)
    }

    /// Scales with Dynamic Type through UIFontMetrics. Every size snaps to the 4-size scale.
    static func font(_ size: CGFloat, weight: CGFloat = 400, width: CGFloat = 100, relativeTo style: UIFont.TextStyle = .body) -> Font {
        Font(UIFontMetrics(forTextStyle: style).scaledFont(for: uiFont(TypeScale.snap(size), weight: weight, width: width)))
    }

    /// Display: heavy and condensed (prototype: 800, 62%).
    static func display(_ size: CGFloat, relativeTo style: UIFont.TextStyle = .largeTitle) -> Font {
        font(size, weight: 800, width: 62, relativeTo: style)
    }
}

/// The app's only four text sizes. Weight, width and caps carry the rest of the hierarchy.
enum TypeScale {
    static let big: CGFloat = 56
    static let heading: CGFloat = 32
    static let body: CGFloat = 17
    static let small: CGFloat = 13

    /// Snap any requested size onto the scale.
    static func snap(_ size: CGFloat) -> CGFloat {
        size < 15 ? small : size < 24 ? body : size < 44 ? heading : big
    }
}

/// Shared spacing: between blocks, inside cards, between lines of text in a card.
enum Spacing {
    static let block: CGFloat = 12
    static let card: CGFloat = 16
    static let text: CGFloat = 8
}

extension Font {
    static var prometheusTitle: Font { Archivo.display(TypeScale.big) }
    static var prometheusHeading: Font { Archivo.display(TypeScale.heading, relativeTo: .title1) }
    static var prometheusLabel: Font { Archivo.font(TypeScale.small, weight: 600, width: 87, relativeTo: .caption1) }
    static var prometheusBody: Font { Archivo.font(TypeScale.body) }
    static var prometheusHeadline: Font { prometheusBodySemibold }
    static var prometheusBodySemibold: Font { Archivo.font(TypeScale.body, weight: 600) }
    static var prometheusBodyBold: Font { Archivo.font(TypeScale.body, weight: 700) }
    static var prometheusSmall: Font { Archivo.font(TypeScale.small, relativeTo: .subheadline) }
    static var prometheusSmallSemibold: Font { Archivo.font(TypeScale.small, weight: 600, relativeTo: .subheadline) }
    static var prometheusSmallBold: Font { Archivo.font(TypeScale.small, weight: 700, relativeTo: .subheadline) }
    static var prometheusCaption: Font { Archivo.font(TypeScale.small, relativeTo: .caption1) }
    static var prometheusCaptionBold: Font { Archivo.font(TypeScale.small, weight: 700, relativeTo: .caption1) }

    /// Archivo at a snapped scale size; replaces ad-hoc `.system(size:)` text.
    static func prometheus(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let w: CGFloat = switch weight {
        case .medium: 500
        case .semibold: 600
        case .bold: 700
        case .heavy: 800
        case .black: 900
        default: 400
        }
        return Archivo.font(size, weight: w, relativeTo: size < 15 ? .caption1 : .body)
    }
}

extension View {
    /// The last card on Soul and Hero: full width, ink, running down under the tab bar.
    /// It takes whatever height is left above the bar (the root pins the page to at least the
    /// visible height), and its fill carries on under the bar to the bottom edge.
    func bleedCard() -> some View {
        self.padding(.horizontal, Spacing.card).padding(.top, Spacing.card)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28)
                    .fill(Palette.ink).padding(.horizontal, -16).padding(.bottom, -1000)
            }
    }

    func prometheusCard(fill: Color = Palette.paper) -> some View {
        self.frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.card)
            .background(fill, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct PrometheusPill: ButtonStyle {
    var fill = Palette.ink
    var ink = Color.white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.prometheusBodyBold)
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
    var fill: Color = Palette.ink
    var ink: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.prometheusBodySemibold)
            .foregroundStyle(selected ? ink : Palette.ink)
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .background((selected ? fill : Palette.bone).opacity(configuration.isPressed ? 0.75 : 1),
                        in: RoundedRectangle(cornerRadius: 8))
    }
}
