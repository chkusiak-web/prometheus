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
    @State private var eating = false
    @State private var planningWeek = false
    @State private var planningTomorrow = false
    @State private var forfeit: [String: Any]?
    @State private var editing: AgendaBlock?
    @State private var acting: AgendaBlock?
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
        VStack(alignment: .leading, spacing: 10) {
            header
            weekSpoilRow
            if BodyDate.today == BodyDate.reviewSunday(today),
               (log.root["bodyReviews"] as? [String: Any])?[today] == nil {
                Button("Sunday review due") { review = true }.buttonStyle(PrometheusPill())
            }
            if ForfeitCard.shows(forfeit) { ForfeitCard(log: log, today: today, entry: $forfeit) }
            if let missed = missedPrompt { doItNow(missed) }
            upNext(mins)
            if mins >= 18 * 60 && !closed { closeCard }
            agenda(mins)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .frame(maxWidth: 520, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .onAppear { if forfeit == nil { forfeit = log.forfeit(for: today) } }
        .sheet(isPresented: $adding) { AgendaEdit(log: log, source: today) }
        .fullScreenCover(isPresented: $eating) { NavigationStack { NativeFoodView(log: log, startSearching: true, backTitle: "Today") } }
        .sheet(isPresented: $planningWeek) { WeekFocusView(log: log) }
        .fullScreenCover(isPresented: $planningTomorrow) { PlanTomorrowView(log: log) }
        .sheet(item: $editing) { AgendaEdit(log: log, block: $0, source: today) }
        .onChange(of: acting == nil) { _, closed in
            if closed, let next = pendingEdit { pendingEdit = nil; editing = next }
        }
        .sheet(isPresented: $review) { BodyToolView(log: log, tool: .review) }
        .fullScreenCover(isPresented: $closing) { CloseDayView(log: log) }
        .sheet(item: $acting) { block in
            BlockActions(block: block, done: { toggle(block.id) }, edit: { pendingEdit = block },
                         change: { change in log.updateBlocks(today) { change(&$0) } })
        }
        .overlay { if wonMoment { wonOverlay } }
        .sensoryFeedback(.success, trigger: completions)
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
                    Label("Tomorrow", systemImage: "moon.fill").labelStyle(HeaderPillLabel())
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 13).padding(.vertical, 7)
                        .overlay(Capsule().strokeBorder(.white.opacity(0.45), lineWidth: 1.5))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain).frame(minHeight: 44).contentShape(Rectangle())
                .accessibilityLabel("Plan tomorrow")
                .accessibilityHint(log.blocks(BodyDate.add(today, days: 1)).isEmpty ? "" : "Tomorrow already has a plan; opens it to edit")
                Button { planningWeek = true } label: {
                    Text("+ Week").font(.system(size: 13, weight: .bold)).lineLimit(1).fixedSize()
                        .padding(.horizontal, 13).padding(.vertical, 7)
                        .background(.white, in: Capsule()).foregroundStyle(Palette.ink)
                }
                .buttonStyle(.plain).frame(minHeight: 44).contentShape(Rectangle())
                .accessibilityLabel("Plan the week")
            }
            weekRow
            heroStrip
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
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
                .font(.system(size: 11, weight: .bold))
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
                Text("\(doneDays.filter { $0 }.count) of 7").font(.system(size: 12)).foregroundStyle(TodayPalette.pastText)
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(TodayPalette.green.opacity(0.22), in: RoundedRectangle(cornerRadius: 10))
            .background(Palette.ink, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hero: \(name), \(doneDays.filter { $0 }.count) of 7")
        .accessibilityHint(on ? "Marks today not done" : "Marks today done")
    }

    // MARK: Up next

    @ViewBuilder
    private func upNext(_ mins: Int) -> some View {
        let open = blocks.filter { $0["done"] as? Bool != true }
        let upcoming = open.first { block in
            guard let start = block["start"] as? Int else { return false }
            return start + (block["len"] as? Int ?? 30) > mins
        }
        // Never show a block that has already ended as "up next": prefer the next
        // live block, then an unscheduled one, then the latest missed block, labelled so.
        let next = upcoming ?? open.first { !($0["start"] is Int) } ?? open.last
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
                Button { toggle(block.id) } label: {
                    Image(systemName: "checkmark").font(.system(size: 20, weight: .bold))
                        .foregroundStyle(fill)
                        .frame(width: 46, height: 46)
                        .background(.white, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Mark \(next["name"] as? String ?? "block") done")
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
            Text("Do it now: " + missed.task)
                .font(.prometheusCondensed(26)).textCase(.uppercase)
                .lineLimit(2).minimumScaleFactor(0.7)
            HStack(spacing: 8) {
                Button("Done") { saveMissed(missed.date, recorded: missed.recorded, task: missed.task, done: true) }
                    .buttonStyle(PrometheusPill(fill: .white, ink: Palette.ink))
                if let next = missed.alternative {
                    Button("Swap") { saveMissed(missed.date, recorded: missed.recorded, task: next, done: false) }
                        .buttonStyle(PrometheusPill(fill: .white.opacity(0.18), ink: .white))
                }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 14).padding(.horizontal, 16)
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
                Text("›").font(.system(size: 28))
            }
            .foregroundStyle(.white)
            .padding(.vertical, 14).padding(.horizontal, 16)
            .background(Palette.ink, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain)
    }

    // MARK: Agenda

    private static let hourHeight: CGFloat = 96

    private func agenda(_ mins: Int) -> some View {
        let timed = blocks.filter { $0["start"] is Int }
        let unscheduled = blocks.filter { !($0["start"] is Int) }
        let starts = timed.compactMap { $0["start"] as? Int }
        let ends = timed.compactMap { b in (b["start"] as? Int).map { $0 + (b["len"] as? Int ?? 30) } }
        let first = ([7 * 60, mins - 60] + starts).min() ?? 420
        let last = ([22 * 60, mins + 60] + ends).max() ?? 1320
        let h0 = max(0, first / 60), h1 = min(28, (last + 59) / 60)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("TODAY").font(.prometheusLabel).tracking(0.9).foregroundStyle(Palette.muted)
                Spacer()
                // Log food straight from Today; it opens the food search for the current meal.
                Button { eating = true } label: {
                    Label("Food", systemImage: "fork.knife").font(.system(size: 14, weight: .bold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Palette.stone.opacity(0.6), in: Capsule()).foregroundStyle(Palette.ink)
                }.buttonStyle(.plain).frame(minHeight: 44).contentShape(Rectangle()).accessibilityLabel("Log food")
                Button { adding = true } label: {
                    Text("+ Today").font(.system(size: 14, weight: .bold))
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Palette.ink, in: Capsule()).foregroundStyle(.white)
                }.buttonStyle(.plain).frame(minHeight: 44).contentShape(Rectangle())
            }
            .padding(.horizontal, 2).padding(.bottom, 2)
            if !unscheduled.isEmpty {
                Text("NOT YET").font(.prometheusLabel).foregroundStyle(Palette.muted).padding(.bottom, 4)
                VStack(spacing: 4) {
                    ForEach(Array(unscheduled.enumerated()), id: \.offset) { _, block in
                        blockView(block).frame(height: 30)
                    }
                }.padding(.bottom, 6)
            }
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
                    .padding(.top, 10)
                    .padding(.bottom, 120)
                }
                .onAppear { proxy.scrollTo("h\(max(h0, (mins - 60) / 60))", anchor: .top) }
            }
            .padding(.horizontal, -12)
        }
        .padding(.horizontal, 12).padding(.top, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.paper, in: UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20))
        .padding(.horizontal, -4)
        .ignoresSafeArea(edges: .bottom)
    }

    private func timeline(_ timed: [[String: Any]], mins: Int, h0: Int, h1: Int) -> some View {
        let hourHeight = Self.hourHeight
        let y = { (m: Int) -> CGFloat in CGFloat(m - h0 * 60) / 60 * hourHeight }
        let placed = Self.lanes(timed)
        return GeometryReader { geo in
            let width = geo.size.width - 24
            ZStack(alignment: .topLeading) {
                ForEach(h0...h1, id: \.self) { hour in
                    ZStack(alignment: .topLeading) {
                        Rectangle().fill(TodayPalette.rule).frame(height: 1)
                        Text(TodayFormat.hour(hour))
                            .font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.muted)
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
                    blockView(item.block)
                        .frame(width: column - (item.of > 1 ? 4 : 0),
                               height: max(22, CGFloat(len) / 60 * hourHeight - 3))
                        .offset(x: 40 + column * lane, y: y(start) + 1.5)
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

    private func blockView(_ block: [String: Any]) -> some View {
        let done = block["done"] as? Bool == true
        let pillar = block["pillar"] as? String
        let len = block["len"] as? Int ?? 30
        let name = block["name"] as? String ?? "Block"
        let fill = done ? Color(hex: "#77716A") : pillar == "todo" ? Palette.muted : Palette.pillar(pillar)
        return Button {
            acting = AgendaBlock(block)
        } label: {
            HStack(alignment: len < 30 ? .center : .top, spacing: 6) {
                Text(name).font(.system(size: len < 30 ? 12 : 14, weight: .bold))
                    .strikethrough(done).lineLimit(1)
                Spacer(minLength: 0)
                Text(TodayFormat.length(len)).font(.system(size: 11)).strikethrough(done).opacity(0.8).lineLimit(1)
            }
            .padding(.horizontal, 10).padding(.vertical, len < 30 ? 2 : 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .foregroundStyle(pillar == "soul" && !done ? Palette.ink : .white)
            .background(fill, in: RoundedRectangle(cornerRadius: 10))
            .opacity(done ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let item = AgendaBlock(block) {
                Button(done ? "Mark not done" : "Done", systemImage: "checkmark") { toggle(item.id) }
                Button("Move 30 min later", systemImage: "arrow.down") {
                    log.updateBlocks(today) { BlockActions.shift(item.id, by: 30, in: &$0) }
                }
                Button("Extend 15 min", systemImage: "arrow.up.and.down") {
                    log.updateBlocks(today) { BlockActions.extend(item.id, by: 15, in: &$0) }
                }
                Button("Edit", systemImage: "pencil") { editing = item }
                Button("Delete", systemImage: "trash", role: .destructive) {
                    log.updateBlocks(today) { $0.removeAll { $0["id"] as? String == item.id } }
                }
            }
        }
        .accessibilityLabel("\(name), \((block["start"] as? Int).map(TodayFormat.time) ?? "not yet"), \(TodayFormat.length(len))\(done ? ", done" : "")")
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
        label.numberOfLines = 0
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
        var size: CGFloat = 46
        var string = attributed(size)
        while size > 30, height(string, width) > size * 0.9 * 2 + 4 {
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


/// Paper action sheet for a timeline block: Done, Move, Extend, Duplicate, Edit, Delete.
struct BlockActions: View {
    @Environment(\.dismiss) private var dismiss
    let block: AgendaBlock
    let done: () -> Void
    let edit: () -> Void
    let change: ((inout [[String: Any]]) -> Void) -> Void
    @State private var confirmDelete = false

    var body: some View {
        let isDone = block.raw["done"] as? Bool == true
        let start = block.raw["start"] as? Int
        let len = block.raw["len"] as? Int ?? 30
        let pillar = block.raw["pillar"] as? String
        let kicker = [start.map { TodayFormat.time($0) + "–" + TodayFormat.time($0 + len) } ?? "Not yet timed",
                      TodayFormat.length(len), pillar == "todo" ? "To-do" : (pillar ?? "").capitalized].filter { !$0.isEmpty }.joined(separator: " · ")
        PSheet(kicker: kicker, title: block.raw["name"] as? String ?? "Block", detents: [.height(560), .large]) {
            PPrimaryButton(title: isDone ? "Mark not done" : "Done",
                           fill: isDone ? Palette.charcoal : pillar == "todo" ? Palette.muted : Palette.pillar(pillar),
                           ink: pillar == "soul" && !isDone ? Palette.ink : .white) { done(); dismiss() }
            VStack(spacing: 6) {
                if start != nil {
                    row("Move", meta: "30 min later", icon: "arrow.down") { BlockActions.shift(block.id, by: 30, in: &$0) }
                    row("Move earlier", meta: "30 min earlier", icon: "arrow.up") { BlockActions.shift(block.id, by: -30, in: &$0) }
                }
                row("Extend", meta: "Add 15 min", icon: "plus") { BlockActions.extend(block.id, by: 15, in: &$0) }
                row("Duplicate", meta: "Right after this one", icon: "plus.square.on.square") { blocks in
                    guard let i = blocks.firstIndex(where: { $0["id"] as? String == block.id }) else { return }
                    var copy = blocks[i]
                    copy["id"] = UUID().uuidString
                    copy["done"] = false
                    copy["doneAt"] = nil
                    if let start = copy["start"] as? Int { copy["start"] = min(1680 - len, start + len) }
                    blocks.insert(copy, at: i + 1)
                }
                PRow(title: "Edit", meta: "Name, time, length") {
                    PRoundAction(label: "Edit", systemImage: "pencil") { edit(); dismiss() }
                }
                PRow(title: confirmDelete ? "Tap again to delete" : "Delete", meta: "Removes it from today",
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
        .sensoryFeedback(.warning, trigger: confirmDelete)
    }

    private func row(_ title: String, meta: String, icon: String, _ apply: @escaping (inout [[String: Any]]) -> Void) -> some View {
        PRow(title: title, meta: meta) {
            PRoundAction(label: title, systemImage: icon) { change(apply); dismiss() }
        }
    }

    static func shift(_ id: String, by minutes: Int, in blocks: inout [[String: Any]]) {
        guard let i = blocks.firstIndex(where: { $0["id"] as? String == id }), let start = blocks[i]["start"] as? Int else { return }
        let len = blocks[i]["len"] as? Int ?? 30
        blocks[i]["start"] = min(1680 - len, max(0, start + minutes))
        blocks.sort { ($0["start"] as? Int ?? 0) < ($1["start"] as? Int ?? 0) }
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

// MARK: This Week (weekly focus)

struct WeekFocusView: View {
    @Environment(\.dismiss) private var dismiss
    let log: NativeLog
    @State private var picked: [String: [String]] = [:]

    static let areas: [(pillar: String, items: [String])] = [
        ("mind", ["Chinese", "Reading", "Writing", "Classwork", "Research", "Skills", "Music", "Film",
                  "Visual art", "Building", "Cooking", "Meditation", "Journaling", "Social", "Planning"]),
        ("body", ["Strength", "Run", "Bike", "Swim", "Row / HIIT", "Sport", "Stretch", "Mobility", "Walk", "Sleep"]),
        ("soul", ["Order", "Purpose", "Blessing others", "Discipline", "Courage", "Decisive action",
                  "Learning", "Self-awareness", "Mastery", "Connection", "Presence", "Creativity"]),
    ]

    private var monday: String { BodyDate.week(BodyDate.today)[0] }

    var body: some View {
        PSheet(kicker: "Week of \(TodayFormat.headDate(monday))", title: "This week", background: Palette.bone) {
            ForEach(Self.areas, id: \.pillar) { area in
                VStack(alignment: .leading, spacing: 10) {
                    Text(area.pillar.uppercased()).font(.prometheusLabel).tracking(0.9)
                        .foregroundStyle(area.pillar == "soul" ? Color(hex: "#B07A00") : Palette.pillar(area.pillar))
                    PFlow(spacing: 8) {
                        ForEach(area.items, id: \.self) { item in
                            let on = picked[area.pillar, default: []].contains(item)
                            PPill(title: item, on: on, color: Palette.pillar(area.pillar),
                                  onInk: area.pillar == "soul" ? Palette.ink : .white) {
                                var list = picked[area.pillar, default: []]
                                if let index = list.firstIndex(of: item) { list.remove(at: index) } else { list.append(item) }
                                picked[area.pillar] = list
                            }
                        }
                    }
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.paper, in: RoundedRectangle(cornerRadius: 16))
            }
        } footer: {
            PPrimaryButton(title: "Save") { save() }
        }
        .onAppear {
            let all = log.root["weekFocus"] as? [String: [String: [String]]] ?? [:]
            picked = all[monday] ?? [:]
        }
    }

    private func save() {
        let week = monday, value = picked
        if log.update({ root in
            var all = root["weekFocus"] as? [String: Any] ?? [:]
            all[week] = value
            root["weekFocus"] = all
        }) { dismiss() }
    }
}

/// Icon + title for the small header pills: one line, never wraps.
private struct HeaderPillLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.font(.system(size: 11, weight: .bold))
            configuration.title.lineLimit(1)
        }
        .fixedSize()
    }
}
