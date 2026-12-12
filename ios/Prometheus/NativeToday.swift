import SwiftUI

// Today, laid out as in the prototype: dark header (date, + Week, won-day row, Hero strip),
// a pillar-coloured Up next card, and a proportional timeline on a paper sheet.

struct DayStatus {
    var count = 0
    var mind = false
    var body = false
    var soul = false
    /// Day won: 3+ check-offs with at least one each in Mind, Body and Soul. Water 8/8, or food within ±50 kcal
    /// with every meal logged, counts as the Body check.
    var won: Bool { count >= 3 && mind && body && soul }
}

extension NativeLog {
    func dayStatus(_ date: String) -> DayStatus {
        let done = blocks(date).filter { $0["done"] as? Bool == true }
        let water = (dayMap[date]?["water"] as? Int ?? 0) >= 8
        var status = DayStatus()
        status.count = done.count + (water || foodOnTarget(date) ? 1 : 0)
        status.mind = done.contains { $0["pillar"] as? String == "mind" }
        status.body = water || foodOnTarget(date) || done.contains { $0["pillar"] as? String == "body" }
        status.soul = done.contains { $0["pillar"] as? String == "soul" }
        return status
    }

    /// Body check by food: every meal logged and the day within ±50 kcal of the target.
    func foodOnTarget(_ date: String) -> Bool {
        let entries = food[date] ?? []
        let meals = Set(entries.compactMap { ($0["meal"] as? String)?.lowercased() })
        guard ["breakfast", "lunch", "dinner"].allSatisfy(meals.contains) else { return false }
        let total = entries.reduce(0.0) { $0 + (($1["kcal"] as? Double) ?? Double($1["kcal"] as? Int ?? 0)) }
        return abs(total - Double(foodTarget)) <= 50
    }

    /// Minutes since midnight of the app day (past 1440 between midnight and the 4 AM rollover).
    static var appMinutes: Int {
        let now = BodyDate.minutes(Date())
        return now < 240 ? now + 1440 : now
    }
}

enum TodayFormat {
    static let heroQuests = ["Run 5K every day", "Finish a book this week", "Call a different person every day",
                             "No phone after 9 pm, all week", "Write 3,500 words this week", "Train 60 minutes every day",
                             "10,000 steps every day", "Sleep 7h+ every night"]
    static let heroSpoils = ["Dinner out / takeaway", "Brunch out", "Buy a book", "A concert or comedy show", "Bottle of wine"]

    /// "3 PM", "3:30 PM"
    static func time(_ minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        let h = m / 60, mm = m % 60
        let h12 = h % 12 == 0 ? 12 : h % 12
        return (mm == 0 ? "\(h12)" : String(format: "%d:%02d", h12, mm)) + (h < 12 ? " AM" : " PM")
    }

    /// Hour rail labels: "10a", "12p"
    static func hour(_ hour: Int) -> String {
        let h = hour % 24
        let h12 = h % 12 == 0 ? 12 : h % 12
        return "\(h12)" + (h < 12 ? "a" : "p")
    }

    /// "Thu 12 Nov", as in the prototype header.
    static func headDate(_ key: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d MMM"
        return formatter.string(from: BodyDate.date(key) ?? Date())
    }

    static func length(_ minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }
}

extension Font {
    static func prometheusCondensed(_ size: CGFloat) -> Font {
        Archivo.display(size)
    }
}

enum TodayPalette {
    static let green = Color(hex: "#13A06F")
    static let rule = Color(hex: "#ECE8E1")
    static let futureStroke = Color(hex: "#34343B")
    static let pastFill = Color(hex: "#2C2C32")
    static let pastText = Color(hex: "#9B958C")
}

struct NativeTodayView: View {
    let log: NativeLog
    @State private var adding = false
    @State private var planningTomorrow = false
    @State private var forfeit: [String: Any]?
    @State private var editing: AgendaBlock?
    @State private var acting: AgendaBlock?
    @State private var dragging: (id: String, start: Int)?
    @State private var resizing: (id: String, length: Int)?
    @State private var snaps = 0
    /// Where the timeline's content and its visible panel sit on screen, for dropping stack pills.
    @State private var timelineFrame: CGRect = .zero
    @State private var agendaFrame: CGRect = .zero
    @State private var lifts = 0
    @State private var pendingEdit: AgendaBlock?
    @State private var swipe: CGFloat = 0
    @State private var closing = false
    @State private var review = false
    @State private var wonMoment = false
    @State private var completions = 0

    private var today: String { BodyDate.today }
    private var blocks: [[String: Any]] { log.blocks(today) }
    private var closed: Bool { log.dayMap[today]?["closedAt"] != nil }

    /// Week spoil: win all 7 days to earn it. Tap to pick the next one on your list.
    /// Hidden once the week is settled (a day missed or all 7 won).
    private var weekSpoilRow: some View {
        let week = BodyDate.week(today)
        let won = week.filter { $0 <= today && log.dayStatus($0).won }.count
        let lost = week.contains { log.isLost($0) }
        return Group {
            if !lost, won < 7, let spoil = log.weekSpoil(week[0]) {
                Button { log.rotateWeekSpoil(week[0]) } label: {
                    HStack(spacing: 6) {
                        Text("WEEK SPOIL").font(.prometheusLabel).foregroundStyle(Palette.muted)
                        Text(spoil).font(.prometheusSmallBold).underline()
                        Spacer()
                        Text("\(won) of 7 won")
                            .font(.prometheusCaption).foregroundStyle(Palette.muted)
                    }
                    .padding(.horizontal, 4).frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Week spoil, \(spoil). \(won) of 7 days won. Tap to change.")
            }
        }
    }

    var body: some View {
        let mins = NativeLog.appMinutes
        VStack(alignment: .leading, spacing: Spacing.block) {
            header
            weekSpoilRow
            if BodyDate.today == BodyDate.reviewSunday(today),
               (log.root["bodyReviews"] as? [String: Any])?[today] == nil {
                Button("Sunday review due") { review = true }.buttonStyle(PrometheusPill())
            }
            if ForfeitCard.shows(forfeit) { ForfeitCard(log: log, today: today, entry: $forfeit) }
            if let missed = missedPrompt { doItNow(missed) }
            upNext(mins)
            untimedBar(mins)
            if mins >= 18 * 60 && !closed { closeCard }
            agenda(mins)
            // The task stack: tap a pill for the next free slot, or drag it onto the timeline.
            StackRow(log: log, place: { id in log.placeFromStack(id, on: today) }, drop: dropFromStack)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .frame(maxWidth: 520, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .onAppear { if forfeit == nil { forfeit = log.forfeit(for: today) } }
        .sheet(isPresented: $adding) { AgendaEdit(log: log, source: today) }
        .fullScreenCover(isPresented: $planningTomorrow) { PlanTomorrowView(log: log) }
        .sheet(item: $editing) { AgendaEdit(log: log, block: $0, source: today) }
        .onChange(of: acting == nil) { _, closed in
            if closed, let next = pendingEdit { pendingEdit = nil; editing = next }
        }
        .sheet(isPresented: $review) { BodyToolView(log: log, tool: .review) }
        .fullScreenCover(isPresented: $closing) { CloseDayView(log: log) }
        .sheet(item: $acting) { block in
            BlockActions(block: block, done: { toggle(block.id) }, edit: { pendingEdit = block },
                         change: { change in log.updateBlocks(today) { change(&$0) } },
                         move: { day, minute in moveBlock(block.id, to: day, at: minute) })
        }
        .overlay { if wonMoment { wonOverlay } }
        .sensoryFeedback(.success, trigger: completions)
        .sensoryFeedback(.selection, trigger: snaps)
        .sensoryFeedback(.impact(weight: .medium), trigger: lifts)
        .sensoryFeedback(trigger: wonMoment) { _, now in now ? .impact(weight: .heavy, intensity: 1) : nil }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(TodayFormat.headDate(today))
                    .font(.prometheusCondensed(28)).textCase(.uppercase)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                // Plan tomorrow, any time of day; opens tomorrow's plan for editing if there is one.
                Button { planningTomorrow = true } label: {
                    Image(systemName: "moon.fill").font(.system(size: 15, weight: .bold))
                        .frame(width: 40, height: 40)
                        .overlay(Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1.5))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                .accessibilityLabel("Plan tomorrow")
                .accessibilityHint(log.blocks(BodyDate.add(today, days: 1)).isEmpty ? "" : "Tomorrow already has a plan; opens it to edit")
                Button { adding = true } label: {
                    Text("+ Today").font(.prometheusBodyBold).lineLimit(1).fixedSize()
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.white, in: Capsule()).foregroundStyle(Palette.ink)
                }
                .buttonStyle(.plain).frame(minHeight: 44).contentShape(Rectangle())
                .accessibilityLabel("Add to today")
            }
            weekRow
            heroStrip
        }
        .padding(Spacing.card)
        .background(Palette.ink, in: RoundedRectangle(cornerRadius: 16))
        .foregroundStyle(.white)
    }

    private var weekRow: some View {
        let dates = BodyDate.week(today)
        let letters = ["M", "T", "W", "T", "F", "S", "S"]
        return HStack(spacing: 5) {
            ForEach(Array(dates.enumerated()), id: \.offset) { index, date in
                let status = log.dayStatus(date)
                let hasBlocks = !log.blocks(date).isEmpty
                let state: String = date == today ? (status.won ? "won" : "now")
                    : date > today ? "future" : status.won ? "won" : hasBlocks ? "lost" : "empty"
                ZStack {
                    switch state {
                    case "won":
                        RoundedRectangle(cornerRadius: 7).fill(Palette.ember)
                        Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                    case "now":
                        RoundedRectangle(cornerRadius: 7).fill(.white)
                        Text(letters[index]).foregroundStyle(Palette.ink)
                    case "future":
                        RoundedRectangle(cornerRadius: 7).strokeBorder(TodayPalette.futureStroke, lineWidth: 1.5)
                        Text(letters[index]).foregroundStyle(Palette.muted)
                    default:
                        RoundedRectangle(cornerRadius: 7).fill(TodayPalette.pastFill)
                        Text(state == "lost" ? "✕" : letters[index]).foregroundStyle(TodayPalette.pastText)
                    }
                }
                .font(.prometheus(11, .bold))
                .frame(maxWidth: .infinity).frame(height: 30)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(date + (state == "won" ? ", won" : state == "lost" ? ", missed" : ""))
            }
        }
    }

    private var heroStrip: some View {
        let week = BodyDate.week(today)
        let quests = log.root["hero"] as? [String: [String: Any]] ?? [:]
        let saved = quests[week[0]]
        let n = quests.count
        let name = (saved?["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? TodayFormat.heroQuests[n % TodayFormat.heroQuests.count]
        var doneDays = (saved?["done"] as? [Bool] ?? []).prefix(7).map { $0 }
        while doneDays.count < 7 { doneDays.append(false) }
        let i = week.firstIndex(of: today) ?? 0
        let on = doneDays[i]
        return Button {
            var quest = saved ?? ["name": name, "spoil": TodayFormat.heroSpoils[n % TodayFormat.heroSpoils.count], "swaps": 0]
            if (quest["name"] as? String ?? "").isEmpty { quest["name"] = name }
            var next = doneDays
            next[i].toggle()
            quest["done"] = next
            log.update { root in
                var all = root["hero"] as? [String: [String: Any]] ?? [:]
                all[week[0]] = quest
                root["hero"] = all
            }
        } label: {
            HStack(spacing: 9) {
                ZStack {
                    Circle().fill(on ? TodayPalette.green : .clear)
                    Circle().strokeBorder(on ? .clear : TodayPalette.green, lineWidth: 2)
                    if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)) }
                }.frame(width: 20, height: 20)
                (Text("Hero").bold().foregroundColor(TodayPalette.green) + Text(" · " + name))
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text("\(doneDays.filter { $0 }.count) of 7").font(.prometheus(13)).foregroundStyle(.white.opacity(0.7))
            }
            .font(.prometheus(13, .semibold))
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(TodayPalette.green.opacity(0.22), in: RoundedRectangle(cornerRadius: 10))
            .background(Palette.ink, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hero: \(name), \(doneDays.filter { $0 }.count) of 7")
        .accessibilityHint(on ? "Marks today not done" : "Marks today done")
    }

    // MARK: Up next

    /// Never show a block that has already ended as "up next": prefer the next
    /// live block, then an unscheduled one, then the latest missed block, labelled so.
    private func nextBlock(_ mins: Int) -> [String: Any]? {
        let open = blocks.filter { $0["done"] as? Bool != true }
        let upcoming = open.first { block in
            guard let start = block["start"] as? Int else { return false }
            return start + (block["len"] as? Int ?? 30) > mins
        }
        return upcoming ?? open.first { !($0["start"] is Int) } ?? open.last
    }

    /// One untimed task at a time, under Up Next. The next one shows once it's done or skipped.
    @ViewBuilder
    private func untimedBar(_ mins: Int) -> some View {
        let shownID = nextBlock(mins).flatMap(AgendaBlock.init)?.id
        let untimed = blocks.first { block in
            !(block["start"] is Int) && block["done"] as? Bool != true && AgendaBlock(block)?.id != shownID
        }
        if let untimed { blockView(untimed, tall: true).frame(height: 44) }
    }

    @ViewBuilder
    private func upNext(_ mins: Int) -> some View {
        let next = nextBlock(mins)
        if let next, let block = AgendaBlock(next) {
            let pillar = next["pillar"] as? String
            let fill = pillar == "todo" ? Palette.muted : Palette.pillar(pillar)
            let ink: Color = ["mind", "body", "todo"].contains(pillar ?? "") ? .white : Palette.ink
            HStack(alignment: .bottom, spacing: 12) {
                Button { acting = block } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(upNextLabel(next)).font(.prometheusLabel).tracking(0.9).opacity(0.85)
                        FitTitle(text: next["name"] as? String ?? "Block", color: ink)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                PRoundAction(label: "Mark \(next["name"] as? String ?? "block") done", systemImage: PRoundAction.done) { toggle(block.id) }
            }
            .foregroundStyle(ink)
            .padding(.vertical, 14).padding(.leading, 16).padding(.trailing, 14)
            .background(fill, in: RoundedRectangle(cornerRadius: 20))
            .offset(x: swipe)
            .gesture(DragGesture(minimumDistance: 24)
                .onChanged { value in if abs(value.translation.width) > abs(value.translation.height) { swipe = max(0, value.translation.width) } }
                .onEnded { value in
                    if value.translation.width > 110 { toggle(block.id) }
                    withAnimation(.spring(duration: 0.3)) { swipe = 0 }
                })
            .accessibilityHint("Swipe right to mark done")
        } else {
            HStack {
                Text(blocks.isEmpty ? "Nothing planned" : "All done").font(.prometheusHeadline)
                Spacer()
                if blocks.isEmpty {
                    Button("Plan today") { adding = true }.buttonStyle(PrometheusPill())
                }
            }
            .padding(.vertical, 14).padding(.horizontal, 16)
            .background(Palette.stone, in: RoundedRectangle(cornerRadius: 20))
        }
    }

    private func upNextLabel(_ block: [String: Any]) -> String {
        let start = block["start"] as? Int
        let missed = start.map { $0 + (block["len"] as? Int ?? 30) <= NativeLog.appMinutes } ?? false
        var parts = [missed ? "MISSED" : "UP NEXT"]
        if let start = block["start"] as? Int { parts.append(TodayFormat.time(start).uppercased()) }
        parts.append(TodayFormat.length(block["len"] as? Int ?? 30).uppercased())
        return parts.joined(separator: " · ")
    }

    // MARK: Do it now, close the day

    private func doItNow(_ missed: (date: String, task: String, recorded: [String], alternative: String?)) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("MISSED YESTERDAY’S " + missed.recorded.joined(separator: " AND ").uppercased())
                .font(.prometheusLabel).opacity(0.85)
            HStack(spacing: Spacing.text) {
                Text("Do it now: " + missed.task)
                    .font(.prometheusCondensed(26)).textCase(.uppercase)
                    .lineLimit(2).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                PRoundAction(label: "Done", systemImage: PRoundAction.done, fill: .white, ink: Palette.ink) {
                    saveMissed(missed.date, recorded: missed.recorded, task: missed.task, done: true)
                }
                if let next = missed.alternative {
                    PRoundAction(label: "Skip, show another task", systemImage: PRoundAction.skip, fill: .white.opacity(0.18), ink: .white) {
                        saveMissed(missed.date, recorded: missed.recorded, task: next, done: false)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.card)
        .onAppear {
            // First showing: pick the task at random and keep it, as the web app does.
            if (log.root["withholds"] as? [String: Any])?[missed.date] == nil {
                let task = ([missed.task] + [missed.alternative].compactMap { $0 }).randomElement() ?? missed.task
                saveMissed(missed.date, recorded: missed.recorded, task: task, done: false)
            }
        }
        .background(Palette.ink, in: RoundedRectangle(cornerRadius: 18))
    }

    private var closeCard: some View {
        Button { closing = true } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("TONIGHT").font(.prometheusLabel).tracking(0.9).foregroundStyle(TodayPalette.pastText)
                    Text("Close the day").font(.prometheusCondensed(26)).textCase(.uppercase)
                }
                Spacer()
                Text("›").font(.prometheus(28))
            }
            .foregroundStyle(.white)
            .padding(.vertical, 14).padding(.horizontal, 16)
            .background(Palette.ink, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain)
    }

    // MARK: Agenda

    private static let hourHeight: CGFloat = 96

    /// The timeline's first hour: 7 AM, an hour before now, or the earliest block, whichever is first.
    private static func firstHour(_ timed: [[String: Any]], mins: Int) -> Int {
        max(0, (([7 * 60, mins - 60] + timed.compactMap { $0["start"] as? Int }).min() ?? 420) / 60)
    }

    private func agenda(_ mins: Int) -> some View {
        let timed = blocks.filter { $0["start"] is Int }
        let ends = timed.compactMap { b in (b["start"] as? Int).map { $0 + (b["len"] as? Int ?? 30) } }
        let last = ([22 * 60, mins + 60] + ends).max() ?? 1320
        let h0 = Self.firstHour(timed, mins: mins), h1 = min(28, (last + 59) / 60)
        return VStack(alignment: .leading, spacing: 0) {
            Text("TODAY").font(.prometheusHeading).foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, Spacing.card).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.ink)
                .padding(.horizontal, -12)
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    ZStack(alignment: .top) {
                        VStack(spacing: 0) {
                            ForEach(h0..<max(h0 + 1, h1), id: \.self) { hour in
                                Color.clear.frame(height: Self.hourHeight).id("h\(hour)")
                            }
                        }
                        timeline(timed, mins: mins, h0: h0, h1: h1)
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { timelineFrame = $0 }
                    .padding(.top, 10)
                    .padding(.bottom, 16)
                }
                .onAppear { proxy.scrollTo("h\(max(h0, (mins - 60) / 60))", anchor: .top) }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { agendaFrame = $0 }
            }
            .padding(.horizontal, -12)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.paper)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal, -4)
    }

    private func timeline(_ timed: [[String: Any]], mins: Int, h0: Int, h1: Int) -> some View {
        let hourHeight = Self.hourHeight
        let y = { (m: Int) -> CGFloat in CGFloat(m - h0 * 60) / 60 * hourHeight }
        // While a block is being dragged or resized, lay it out where it would land.
        let live = timed.map { block -> [String: Any] in
            var block = block
            if let dragging, PlanMath.id(block) == dragging.id { block["start"] = dragging.start }
            if let resizing, PlanMath.id(block) == resizing.id { block["len"] = resizing.length }
            return block
        }
        let placed = Self.lanes(live)
        let range = h0 * 60 ... h1 * 60
        return GeometryReader { geo in
            let width = geo.size.width - 24
            ZStack(alignment: .topLeading) {
                ForEach(h0...h1, id: \.self) { hour in
                    ZStack(alignment: .topLeading) {
                        Rectangle().fill(TodayPalette.rule).frame(height: 1)
                        Text(TodayFormat.hour(hour))
                            .font(.prometheus(12, .bold)).foregroundStyle(Palette.muted)
                            .padding(.trailing, 4).background(Palette.paper)
                            .offset(y: -8)
                    }
                    .frame(width: width, alignment: .topLeading)
                    .offset(y: y(hour * 60))
                }
                ForEach(Array(placed.enumerated()), id: \.offset) { _, item in
                    let start = item.block["start"] as? Int ?? 0
                    let len = item.block["len"] as? Int ?? 30
                    let lane = CGFloat(item.lane), of = CGFloat(item.of)
                    let column = (width - 40) / of
                    let id = PlanMath.id(item.block) ?? ""
                    let lifted = dragging?.id == id || resizing?.id == id
                    blockView(item.block)
                        .frame(width: column - (item.of > 1 ? 4 : 0),
                               height: max(22, CGFloat(len) / 60 * hourHeight - 3))
                        .overlay(alignment: .bottom) {
                            if !PlanMath.isFixed(item.block), let original = timed.first(where: { PlanMath.id($0) == id }) {
                                resizeGrip(id: id, length: PlanMath.length(original))
                            }
                        }
                        .scaleEffect(lifted ? 1.02 : 1)
                        .shadow(color: .black.opacity(lifted ? 0.35 : 0), radius: 8, y: 4)
                        .gesture(PlanMath.isFixed(item.block) ? nil
                                 : moveGesture(timed.first { PlanMath.id($0) == id } ?? item.block, range: range))
                        .offset(x: 40 + column * lane, y: y(start) + 1.5)
                        .zIndex(lifted ? 1 : 0)
                }
                if mins >= h0 * 60 && mins <= h1 * 60 {
                    HStack(spacing: 0) {
                        Circle().fill(Palette.ember).frame(width: 10, height: 10)
                        Rectangle().fill(Palette.ember).frame(height: 2)
                    }
                    .frame(width: width - 29)
                    .offset(x: 29, y: y(mins) - 4)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 12)
        }
        .coordinateSpace(name: "agenda")
        .frame(height: CGFloat(h1 - h0) * hourHeight)
    }

    /// Side-by-side lanes for overlapping blocks, as in the web timeline.
    private static func lanes(_ blocks: [[String: Any]]) -> [(block: [String: Any], lane: Int, of: Int)] {
        var result: [(block: [String: Any], lane: Int, of: Int)] = []
        var group: [(block: [String: Any], lane: Int)] = []
        var groupEnd = -1
        func flush() {
            let of = (group.map(\.lane).max() ?? 0) + 1
            result += group.map { ($0.block, $0.lane, of) }
            group = []
        }
        let sorted = blocks.sorted { ($0["start"] as? Int ?? 0) < ($1["start"] as? Int ?? 0) }
        for block in sorted {
            let start = block["start"] as? Int ?? 0
            let len = block["len"] as? Int ?? 30
            if start >= groupEnd && !group.isEmpty { flush() }
            let used = Set(group.filter { ($0.block["start"] as? Int ?? 0) + ($0.block["len"] as? Int ?? 30) > start }.map(\.lane))
            var lane = 0
            while used.contains(lane) { lane += 1 }
            group.append((block, lane))
            groupEnd = max(groupEnd, start + len)
        }
        if !group.isEmpty { flush() }
        return result
    }

    private func blockView(_ block: [String: Any], tall: Bool = false) -> some View {
        let done = block["done"] as? Bool == true
        let pillar = block["pillar"] as? String
        let len = block["len"] as? Int ?? 30
        let name = block["name"] as? String ?? "Block"
        let fill = done ? Color(hex: "#77716A") : pillar == "todo" ? Palette.muted : Palette.pillar(pillar)
        return HStack(alignment: tall || len < 30 ? .center : .top, spacing: 6) {
            Text(name).font(tall ? .prometheusBodyBold : .prometheus(TypeScale.small, .bold))
                .strikethrough(done).lineLimit(1)
            Spacer(minLength: 0)
            Text(TodayFormat.length(len)).font(tall ? .prometheusBody : .prometheusCaption).strikethrough(done).opacity(0.8).lineLimit(1)
        }
        .padding(.horizontal, tall ? 14 : 10).padding(.vertical, tall ? 0 : len < 30 ? 2 : 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: tall ? .leading : .topLeading)
        .foregroundStyle(pillar == "soul" && !done ? Palette.ink : .white)
        .background(fill, in: RoundedRectangle(cornerRadius: 10))
        .opacity(done ? 0.45 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onTapGesture { acting = AgendaBlock(block) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(PlanMath.isFixed(block) ? "" : "Opens the block. Touch and hold to drag it.")
        .accessibilityActions {
            if let item = AgendaBlock(block) {
                Button(done ? "Mark not done" : "Done") { toggle(item.id) }
                if !PlanMath.isFixed(block) {
                    Button("15 minutes later") { log.updateBlocks(today) { PlanMath.move(&$0, id: item.id, to: (block["start"] as? Int ?? 0) + 15) } }
                    Button("15 minutes earlier") { log.updateBlocks(today) { PlanMath.move(&$0, id: item.id, to: (block["start"] as? Int ?? 0) - 15) } }
                }
                Button("Extend 15 minutes") { log.updateBlocks(today) { BlockActions.extend(item.id, by: 15, in: &$0) } }
                Button("Edit") { editing = item }
            }
        }
        .accessibilityLabel("\(name), \((block["start"] as? Int).map(TodayFormat.time) ?? "not yet"), \(TodayFormat.length(len))\(done ? ", done" : "")")
    }

    // MARK: Dragging

    /// A stack pill let go over the timeline lands at that time (15-minute snap; later blocks cascade).
    private func dropFromStack(_ id: String, at point: CGPoint) -> Bool {
        guard agendaFrame.contains(point) else { return false }
        let h0 = Self.firstHour(blocks.filter { $0["start"] is Int }, mins: NativeLog.appMinutes)
        let minute = h0 * 60 + Int(((point.y - timelineFrame.minY) / Self.hourHeight * 60).rounded())
        return log.placeFromStack(id, on: today, at: minute)
    }

    /// Touch and hold, then drag: the block lifts and moves in 15-minute steps with a tick per step.
    /// The hold keeps an ordinary swipe scrolling the timeline (same gesture as Plan tomorrow).
    private func moveGesture(_ block: [String: Any], range: ClosedRange<Int>) -> some Gesture {
        let id = PlanMath.id(block) ?? ""
        let origin = PlanMath.start(block) ?? 0
        let length = PlanMath.length(block)
        return LongPressGesture(minimumDuration: 0.3)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("agenda")))
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                if dragging == nil { dragging = (id, origin); lifts += 1 }
                guard let drag else { return }
                let minutes = Double(drag.translation.height / Self.hourHeight * 60)
                let next = PlanMath.dragStart(from: origin, movedBy: minutes, length: length, in: range)
                if dragging?.start != next { dragging = (id, next); snaps += 1 }
            }
            .onEnded { _ in
                guard let dragging, dragging.id == id else { return }
                let to = dragging.start
                self.dragging = nil
                if to != origin { log.updateBlocks(today) { PlanMath.move(&$0, id: id, to: to) } }
            }
    }

    /// The grip on a block's bottom edge: drag to change its length in 15-minute steps.
    private func resizeGrip(id: String, length: Int) -> some View {
        Capsule().fill(.white.opacity(0.6)).frame(width: 26, height: 4)
            .frame(width: 64, height: 16).contentShape(Rectangle())
            .offset(y: 4)
            .highPriorityGesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named("agenda"))
                    .onChanged { value in
                        if resizing == nil { lifts += 1 }
                        let next = PlanMath.dragLength(from: length, movedBy: Double(value.translation.height / Self.hourHeight * 60))
                        if resizing?.length != next { resizing = (id, next); snaps += 1 }
                    }
                    .onEnded { _ in
                        guard let resizing, resizing.id == id else { return }
                        let to = resizing.length
                        self.resizing = nil
                        if to != length { log.updateBlocks(today) { PlanMath.resize(&$0, id: id, to: to) } }
                    }
            )
            .accessibilityHidden(true)
    }

    /// Move a block to a start time, today or on another day. Later blocks cascade; on another
    /// day it arrives not done.
    private func moveBlock(_ id: String, to day: String, at minute: Int) {
        if day == today {
            log.updateBlocks(today) { PlanMath.move(&$0, id: id, to: minute) }
            return
        }
        guard var block = blocks.first(where: { PlanMath.id($0) == id }) else { return }
        block["start"] = minute
        block["done"] = false
        block["doneAt"] = nil
        log.updateBlocks(today) { $0.removeAll { PlanMath.id($0) == id } }
        log.updateBlocks(day) { $0.append(block); PlanMath.move(&$0, id: id, to: minute) }
    }

    // MARK: Actions

    private func toggle(_ id: String) {
        let before = log.dayStatus(today).won
        log.updateBlocks(today) { entries in
            guard let i = entries.firstIndex(where: { $0["id"] as? String == id }) else { return }
            let done = entries[i]["done"] as? Bool == true
            entries[i]["done"] = !done
            entries[i]["doneAt"] = done ? nil : NativeTraining.now
            if !done { completions += 1 }
        }
        if !before && log.dayStatus(today).won {
            withAnimation(.spring(duration: 0.4)) { wonMoment = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                withAnimation(.easeOut(duration: 0.3)) { wonMoment = false }
            }
        }
    }

    private var wonOverlay: some View {
        ZStack {
            Palette.ember.ignoresSafeArea()
            VStack(spacing: 8) {
                Text("Day").font(.prometheusCondensed(84))
                Text("won").font(.prometheusCondensed(84))
            }
            .textCase(.uppercase).foregroundStyle(.white)
        }
        .transition(.opacity.combined(with: .scale(scale: 1.05)))
        .onTapGesture { wonMoment = false }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Day won")
    }

    private var missedPrompt: (date: String, task: String, recorded: [String], alternative: String?)? {
        let yesterday = BodyDate.add(today, days: -1)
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
        return (yesterday, task, saved?["missed"] as? [String] ?? missing, tasks.filter { $0 != task }.randomElement())
    }

    private func saveMissed(_ date: String, recorded: [String], task: String, done: Bool) {
        log.update { root in
            var missed = root["withholds"] as? [String: [String: Any]] ?? [:]
            missed[date] = ["missed": recorded, "task": task, "done": done]
            root["withholds"] = missed
        }
    }
}

/// Up next title: condensed caps at 46 pt with a 0.9 line height, shrinking (to 30 pt) until it fits
/// on two lines, as in the prototype. A UILabel, because SwiftUI Text can't tighten line height.
private struct FitTitle: UIViewRepresentable {
    let text: String
    let color: Color

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 2
        label.clipsToBounds = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        label.accessibilityTraits = .staticText
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        label.accessibilityLabel = text
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView label: UILabel, context: Context) -> CGSize? {
        let width = max(1, proposal.width ?? 300)
        // Big (56) by default; shrinks like minimumScaleFactor until the title fits in two lines.
        var size: CGFloat = TypeScale.big
        var string = attributed(size)
        while size > 20, height(string, width) > size * 0.9 * 2 + 4 {
            size -= 2
            string = attributed(size)
        }
        label.attributedText = string
        return CGSize(width: width, height: ceil(height(string, width)))
    }

    private func height(_ string: NSAttributedString, _ width: CGFloat) -> CGFloat {
        string.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                            options: [.usesLineFragmentOrigin], context: nil).height
    }

    private func attributed(_ size: CGFloat) -> NSAttributedString {
        let font = Archivo.uiFont(size, weight: 800, width: 62)
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = size * 0.9
        paragraph.maximumLineHeight = size * 0.9
        paragraph.lineBreakMode = .byWordWrapping
        return NSAttributedString(string: text.uppercased(), attributes: [
            .font: font, .paragraphStyle: paragraph, .foregroundColor: UIColor(color),
            .baselineOffset: -size * 0.05
        ])
    }
}


/// Paper action sheet for a timeline block: Done, then Move, Extend, Edit, Delete.
struct BlockActions: View {
    @Environment(\.dismiss) private var dismiss
    let block: AgendaBlock
    let done: () -> Void
    let edit: () -> Void
    let change: ((inout [[String: Any]]) -> Void) -> Void
    /// Moves the block to a day (a date key) and a start minute.
    let move: (String, Int) -> Void
    @State private var confirmDelete = false
    @State private var moving = false

    var body: some View {
        let isDone = block.raw["done"] as? Bool == true
        let start = block.raw["start"] as? Int
        let len = block.raw["len"] as? Int ?? 30
        let pillar = block.raw["pillar"] as? String
        let kicker = [start.map { TodayFormat.time($0) + "–" + TodayFormat.time($0 + len) } ?? "Not yet timed",
                      TodayFormat.length(len), pillar == "todo" ? "To-do" : (pillar ?? "").capitalized].filter { !$0.isEmpty }.joined(separator: " · ")
        PSheet(kicker: kicker, title: block.raw["name"] as? String ?? "Block", detents: [.height(430), .large]) {
            if moving {
                BlockMovePicker(start: start ?? NativeLog.appMinutes, length: len) { day, minute in
                    move(day, minute); dismiss()
                } cancel: { moving = false }
            } else {
                PPrimaryButton(title: isDone ? "Mark not done" : "Done",
                               fill: isDone ? Palette.charcoal : pillar == "todo" ? Palette.muted : Palette.pillar(pillar),
                               ink: pillar == "soul" && !isDone ? Palette.ink : .white) { done(); dismiss() }
                VStack(spacing: 6) {
                    if !PlanMath.isFixed(block.raw) {
                        PRow(title: "Move") {
                            PRoundAction(label: "Move", systemImage: "clock.arrow.circlepath") { moving = true }
                        }
                    }
                    PRow(title: "Extend") {
                        PRoundAction(label: "Extend 15 minutes", systemImage: "plus") {
                            change { BlockActions.extend(block.id, by: 15, in: &$0) }; dismiss()
                        }
                    }
                    PRow(title: "Edit") {
                        PRoundAction(label: "Edit", systemImage: "pencil") { edit(); dismiss() }
                    }
                    PRow(title: confirmDelete ? "Tap again to delete" : "Delete",
                         fill: Palette.ember.opacity(confirmDelete ? 0.22 : 0.10)) {
                        PRoundAction(label: "Delete", systemImage: "trash", fill: Palette.ember) {
                            if confirmDelete {
                                change { $0.removeAll { $0["id"] as? String == block.id } }
                                dismiss()
                            } else { confirmDelete = true }
                        }
                    }
                    .foregroundStyle(Palette.ember)
                }
            }
        }
        .animation(.smooth(duration: 0.2), value: moving)
        .sensoryFeedback(.warning, trigger: confirmDelete)
    }

    /// Extend, then push later blocks it now overlaps, in a cascade (as on the web).
    /// Done blocks and calendar events never move, so the cascade stops at them.
    static func extend(_ id: String, by minutes: Int, in blocks: inout [[String: Any]]) {
        blocks.sort { ($0["start"] as? Int ?? 0) < ($1["start"] as? Int ?? 0) }
        guard var i = blocks.firstIndex(where: { $0["id"] as? String == id }) else { return }
        let start = blocks[i]["start"] as? Int ?? 0
        blocks[i]["len"] = min(1680 - start, min(360, (blocks[i]["len"] as? Int ?? 30) + minutes))
        while i < blocks.count - 1 {
            let end = (blocks[i]["start"] as? Int ?? 0) + (blocks[i]["len"] as? Int ?? 30)
            let next = blocks[i + 1]
            guard let nextStart = next["start"] as? Int, nextStart < end,
                  next["done"] as? Bool != true, !isFixed(next) else { break }
            blocks[i + 1]["start"] = min(1680 - (next["len"] as? Int ?? 30), end)
            i += 1
        }
    }

    /// Calendar events keep their time.
    static func isFixed(_ block: [String: Any]) -> Bool { PlanMath.isFixed(block) }
}


/// Move a block: pick the day (today, tomorrow or a date) and a start time in 15-minute steps.
struct BlockMovePicker: View {
    let length: Int
    let apply: (String, Int) -> Void
    let cancel: () -> Void
    @State private var day = 0
    @State private var date = Date()
    @State private var minute: Int

    init(start: Int, length: Int, apply: @escaping (String, Int) -> Void, cancel: @escaping () -> Void) {
        self.length = length
        self.apply = apply
        self.cancel = cancel
        _minute = State(initialValue: min(PlanMath.lastMinute - length, max(5 * 60, PlanMath.snap(start))))
    }

    private var target: String {
        let today = BodyDate.today
        switch day {
        case 0: return today
        case 1: return BodyDate.add(today, days: 1)
        default: return BodyDate.key(date)
        }
    }

    var body: some View {
        VStack(spacing: Spacing.block) {
            Picker("Day", selection: $day) {
                Text("Today").tag(0)
                Text("Tomorrow").tag(1)
                Text("Date").tag(2)
            }
            .pickerStyle(.segmented)
            if day == 2 {
                DatePicker("Date", selection: $date, in: Date()..., displayedComponents: .date)
                    .font(.prometheusBodyBold)
            }
            Picker("Start", selection: $minute) {
                ForEach(Array(stride(from: 5 * 60, through: PlanMath.lastMinute - length, by: PlanMath.step)), id: \.self) { m in
                    Text(TodayFormat.time(m)).tag(m)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: day == 2 ? 120 : 150)
            .clipped()
            HStack(spacing: 8) {
                Button("Cancel", action: cancel)
                    .font(.prometheusBodyBold).foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Palette.bone, in: Capsule())
                    .buttonStyle(.plain)
                PPrimaryButton(title: "Move") { apply(target, minute) }
            }
        }
        .sensoryFeedback(.selection, trigger: minute)
    }
}
