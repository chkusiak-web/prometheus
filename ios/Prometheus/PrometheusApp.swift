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

    var description: String {
        switch self {
        case .today: "Your daily agenda will live here."
        case .mind: "Your activities and emotional check-ins will live here."
        case .body: "Your workouts, food log, and steps will live here."
        case .soul: "Your quests and reflections will live here."
        case .hero: "Your goals and weekly progress will live here."
        }
    }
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
    @State private var showAdd = false
    @State private var bodyTool: BodyTool?
    @State private var editingBlock: AgendaBlock?
    @State private var closeDay = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch selection {
                    case .today: todayScreen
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
            .sheet(isPresented: $showAdd) { AgendaEdit(log: log, source: BodyDate.today) }
            .sheet(item: $bodyTool) { BodyToolView(log: log, tool: $0) }
            .sheet(item: $editingBlock) { AgendaEdit(log: log, block: $0, source: BodyDate.today) }
            .fullScreenCover(isPresented: $closeDay) { CloseDayView(log: log) }
            .alert("Could not save or load data", isPresented: Binding(get: { log.error != nil }, set: { if !$0 { log.error = nil } })) {
                Button("OK") { log.error = nil }
            } message: { Text(log.error ?? "") }
        }
        .font(.prometheusBody)
    }

    @State private var back = false

    private var days: [String: [String: Any]] { log.dayMap }
    private var blocks: [[String: Any]] { days[BodyDate.today]?["blocks"] as? [[String: Any]] ?? [] }

    private var todayScreen: some View {
        let next = blocks.first { $0["done"] as? Bool != true }
        return Group {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(BodyDate.date(BodyDate.today) ?? Date(), format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                        .font(.prometheusTitle).textCase(.uppercase).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button(days[BodyDate.today]?["closedAt"] == nil ? "Close day" : "Closed") { closeDay = true }
                        .font(.prometheusLabel)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 7))
                        .foregroundStyle(Palette.ink)
                        .frame(minHeight: 44).contentShape(Rectangle()).buttonStyle(.plain)
                }
                weekStrip
                heroStrip
            }
            .padding(12)
            .background(Palette.ink, in: RoundedRectangle(cornerRadius: 10))
            .foregroundStyle(.white)

            quickActions
            if BodyDate.today == BodyDate.reviewSunday(BodyDate.today),
               (log.root["bodyReviews"] as? [String: Any])?[BodyDate.today] == nil {
                Button("Sunday review due") { bodyTool = .review }.buttonStyle(PrometheusPill())
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("UP NEXT").font(.prometheusLabel)
                if let missed = missedPrompt {
                    Text("MISSED YESTERDAY’S " + missed.recorded.joined(separator: " AND ").uppercased())
                        .font(.prometheusLabel)
                    HStack(alignment: .center, spacing: 3) {
                        Text(("Do it now: " + missed.task).uppercased())
                            .font(.prometheusHeading).frame(maxWidth: .infinity, alignment: .leading)
                        Button("Mark task done", systemImage: "checkmark") {
                            saveMissed(missed.date, recorded: missed.recorded, task: missed.task, done: true)
                        }.labelStyle(.iconOnly).frame(width: 44, height: 44)
                        if let next = missed.alternative {
                            Button("Swap task", systemImage: "arrow.left.arrow.right") {
                                saveMissed(missed.date, recorded: missed.recorded, task: next, done: false)
                            }.labelStyle(.iconOnly).frame(width: 44, height: 44)
                        }
                    }.buttonStyle(.plain)
                } else {
                    Text(next?["name"] as? String ?? (blocks.isEmpty ? "Nothing planned" : "All done"))
                        .font(.prometheusTitle).textCase(.uppercase)
                }
            }.prometheusCard(fill: missedPrompt == nil ? Palette.stone : Palette.ember)

            agendaCalendar
        }
    }

    private var agendaCalendar: some View {
        let timed = blocks.filter { $0["start"] is Int }
        let unscheduled = blocks.filter { !($0["start"] is Int) }
        let now = BodyDate.minutes(Date())
        let currentHour = (now < 240 ? now + 1440 : now) / 60
        let hours = Array(Set(timed.compactMap { ($0["start"] as? Int).map { $0 / 60 } } + Array(6...23) + [currentHour])).sorted()
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("TODAY").font(.prometheusLabel)
                Spacer()
                Button("Today planner", systemImage: "plus") { showAdd = true }
                    .buttonStyle(PrometheusPill()).font(.prometheusLabel)
            }
            if !unscheduled.isEmpty {
                Text("UNSCHEDULED").font(.prometheusLabel).foregroundStyle(Palette.muted)
                ForEach(Array(unscheduled.enumerated()), id: \.offset) { _, block in agendaRow(block) }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(hours, id: \.self) { hour in
                            HStack(alignment: .top, spacing: 6) {
                                Text(AgendaEdit.timeLabel(hour * 60)).font(.prometheusLabel)
                                    .foregroundStyle(Palette.muted).frame(width: 55, alignment: .leading)
                                VStack(spacing: 2) {
                                    Rectangle().fill(hour == currentHour ? Palette.ember : Palette.stone)
                                        .frame(height: 1)
                                    ForEach(Array(timed.filter { ($0["start"] as? Int ?? 0) / 60 == hour }.enumerated()), id: \.offset) { _, block in
                                        agendaRow(block)
                                    }
                                }.padding(.top, 7)
                            }.frame(minHeight: 34, alignment: .top).id(hour)
                        }
                    }
                }
                .frame(height: 330)
                .onAppear { proxy.scrollTo(max(6, currentHour - 1), anchor: .top) }
            }
        }.prometheusCard()
    }

    private func agendaRow(_ block: [String: Any]) -> some View {
        let done = block["done"] as? Bool == true
        let tint = Palette.pillar(block["pillar"] as? String)
        return HStack(spacing: 6) {
            Button {
                editingBlock = AgendaBlock(block)
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(block["name"] as? String ?? "Block").font(.prometheusBody.weight(.semibold))
                    if let start = block["start"] as? Int {
                        Text(AgendaEdit.timeLabel(start) + " · \(block["len"] as? Int ?? 30) min").font(.prometheusLabel)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 8)
            }
            Button(done ? "Mark incomplete" : "Mark complete", systemImage: done ? "checkmark" : "circle") {
                log.updateBlocks(BodyDate.today) { entries in
                    guard let id = block["id"] as? String,
                          let i = entries.firstIndex(where: { $0["id"] as? String == id }) else { return }
                    entries[i]["done"] = !done
                    entries[i]["doneAt"] = done ? nil : NativeTraining.now
                }
            }.labelStyle(.iconOnly).frame(width: 44, height: 44)
        }.buttonStyle(.plain).foregroundStyle(done ? Palette.muted : Palette.ink)
            .background(tint.opacity(done ? 0.09 : 0.24), in: RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder
    private var heroStrip: some View {
        let date = BodyDate.today
        let week = BodyDate.week(date)
        if var quests = log.root["hero"] as? [String: [String: Any]],
           var quest = quests[week[0]], let name = quest["name"] as? String, !name.isEmpty,
           let i = week.firstIndex(of: date) {
            let saved = quest["done"] as? [Bool] ?? []
            let done = saved.indices.contains(i) && saved[i]
            Button {
                var next = Array(saved.prefix(7))
                while next.count < 7 { next.append(false) }
                next[i] = !done
                quest["done"] = next
                quests[week[0]] = quest
                log.update { $0["hero"] = quests }
            } label: {
                HStack {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    Text(name).font(.prometheusSmall.bold())
                    Spacer()
                    Text("\(saved.prefix(7).filter { $0 }.count)/7").font(.prometheusCaption)
                }.padding(8).background(Palette.charcoal, in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain).accessibilityAddTraits(done ? .isSelected : [])
        }
    }

    private var missedPrompt: (date: String, task: String, recorded: [String], alternative: String?)? {
        let yesterday = BodyDate.add(BodyDate.today, days: -1)
        let saved = (log.root["withholds"] as? [String: [String: Any]])?[yesterday]
        guard let since = log.root["since"] as? String, since <= yesterday,
              saved?["done"] as? Bool != true else { return nil }
        let missing = [
            (log.root["weights"] as? [String: Double])?[yesterday] == nil ? "weigh-in" : nil,
            (log.food[yesterday] ?? []).contains { ($0["kcal"] as? Double ?? 0) > 0 } ? nil : "calories"
        ].compactMap { $0 }
        guard !missing.isEmpty || saved != nil else { return nil }
        let plan = log.root["plan"] as? [String: Any]
        let tasks = (plan?["wh"] as? [String] ?? ["Take a 20-minute walk", "Tidy your desk", "Do the dishes"]).filter { !$0.isEmpty }
        let task = saved?["task"] as? String ?? tasks.first ?? "Tidy your desk"
        return (yesterday, task, saved?["missed"] as? [String] ?? missing, tasks.first { $0 != task })
    }

    private func saveMissed(_ date: String, recorded: [String], task: String, done: Bool) {
        log.update { root in
            var missed = root["withholds"] as? [String: [String: Any]] ?? [:]
            missed[date] = ["missed": recorded, "task": task, "done": done]
            root["withholds"] = missed
        }
    }

    private var weekStrip: some View {
        let dates = BodyDate.week(BodyDate.today)
        let offset = dates.firstIndex(of: BodyDate.today) ?? 0
        return HStack(spacing: 5) {
            ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { index, label in
                let date = dates[index]
                let hasWeight = (log.root["weights"] as? [String: Double])?[date] != nil
                let hasFood = (log.food[date] ?? []).contains { ($0["kcal"] as? Double ?? 0) > 0 }
                let logged = hasWeight && hasFood
                Text(logged ? "✓" : label).font(.prometheusLabel)
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .foregroundStyle(index == offset && !logged ? Palette.ink : .white)
                    .background(logged ? Palette.ember : index == offset ? Palette.paper : Palette.charcoal,
                                in: RoundedRectangle(cornerRadius: 5))
                    .accessibilityLabel("\(date)\(logged ? ", logged" : "")")
            }
        }
    }

    private var quickActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { workoutLink; foodLink }
            VStack(spacing: 8) { workoutLink; foodLink }
        }
    }

    private var workoutLink: some View {
        NavigationLink { NativeWorkoutView(log: log) } label: {
            Label("Start workout", systemImage: "dumbbell")
                .frame(maxWidth: .infinity)
        }.buttonStyle(PrometheusPill())
    }

    private var foodLink: some View {
        NavigationLink { NativeFoodView(log: log) } label: {
            Label("Log food", systemImage: "fork.knife")
                .frame(maxWidth: .infinity)
        }.buttonStyle(PrometheusPill(fill: Palette.paper, ink: Palette.ink))
    }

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
        .background(selection == .soul ? Palette.ink : Palette.bone)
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
