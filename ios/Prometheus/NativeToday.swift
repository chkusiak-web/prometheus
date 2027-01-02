import SwiftUI

// Today: the next task on a big card, the rest of the day stacked under it. The plus opens Add,
// the bars open the planner, and an hour before bed "Close the day" joins the stack.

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
        return abs(total - Double(foodTarget(on: date))) <= 50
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

    /// "3:00 PM": always with minutes.
    static func clock(_ minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        let h12 = (m / 60) % 12 == 0 ? 12 : (m / 60) % 12
        return String(format: "%d:%02d", h12, m % 60) + (m < 720 ? " AM" : " PM")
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

struct NativeTodayView: View {
    let log: NativeLog
    /// The planner and the keyboard take the whole screen, so the tab bar steps aside.
    @Binding var hidesTabs: Bool

    private enum Screen { case day, editor, planner, quest, close }

    @State private var screen = Screen.day
    @State private var toast: JournalToast?
    @State private var typing = false
    /// The card brought to the front by tapping it; nil is the next task.
    @State private var open: String?
    @State private var edit: TaskEdit?
    @State private var confirmDelete = false
    @State private var planDay = BodyDate.today
    /// The planner is step 3 of Close the day.
    @State private var closing = false
    @State private var closeStep = 1
    @State private var ownQuest = false
    /// A time for the planner to scroll to.
    @State private var show: Int?
    @State private var review = false
    @State private var wonMoment = false
    /// Add and the quest rise over the planner; Today waits under it.
    @State private var pageOver = false
    @State private var completions = 0
    /// A workout opened from its card; finishing it ticks the task.
    @State private var workout: WorkoutIntent?

    private var today: String { BodyDate.today }
    private var tomorrow: String { BodyDate.add(today, days: 1) }
    private var blocks: [[String: Any]] { log.blocks(today) }
    private var closed: Bool { log.dayMap[today]?["closedAt"] != nil }
    /// An hour before bed: time to close the day, and new tasks go to tomorrow.
    private var evening: Bool { NativeLog.appMinutes >= DayPlan.windDown(log.root) }

    var body: some View {
        ZStack {
            if screen == .planner {
                planner.transition(.deckPage(1)).zIndex(1)
            } else {
                page.background(Journal.ink.ignoresSafeArea()).transition(.deckPage(0)).zIndex(pageOver ? 2 : 0)
            }
        }
        .background(Journal.ink.ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .onChange(of: screen == .planner || typing, initial: true) { _, full in hidesTabs = full }
        .onDisappear { hidesTabs = false }
        #if DEBUG
        // Simulator checks: launch with -screen and one of these to land there.
        .task {
            switch UserDefaults.standard.string(forKey: "screen") {
            case "add": add(to: today)
            case "edit": if let task = DayPlan.order(blocks, now: NativeLog.appMinutes).first { openEditor(task) }
            case "planToday": openPlanner(today)
            case "plan": openPlanner(tomorrow)
            case "quest": go(.quest)
            case "close": closeStep = 1; go(.close)
            case "triangle": closeStep = 2; go(.close)
            case "closePlan": planTomorrowToClose()
            default: break
            }
        }
        #endif
        .deckCover(isPresented: $review) { SundayReview(log: log) { toast = $0 } }
        .deckCover(item: $workout) { intent in
            NativeWorkoutView(log: log, intent: intent, startsNow: true) { message in
                workout = nil
                toast = message
            }
        }
        .overlay { if wonMoment { wonOverlay } }
        .sensoryFeedback(.success, trigger: completions)
        .sensoryFeedback(.warning, trigger: confirmDelete) { _, now in now }
        .sensoryFeedback(trigger: wonMoment) { _, now in now ? .impact(weight: .heavy, intensity: 1) : nil }
    }

    /// Every screen but the planner: a title row, then one stack of cards.
    private var page: some View {
        VStack(spacing: 18) {
            JournalHeader(title, toast: $toast) {
                if screen == .day {
                    JournalRound(label: "Plan the day", icon: .plan) { openPlanner(evening ? tomorrow : today) }
                }
                JournalRound(label: screen == .day ? "Add a task" : "Close", icon: .symbol("plus"), turned: screen != .day, action: plus)
            }
            ZStack {
                switch screen {
                case .day: TimelineView(.everyMinute) { _ in deck }.transition(.deckScreen)
                case .editor: editor.transition(.deckScreen).zIndex(1)
                case .close: CloseDay(log: log, step: $closeStep, typing: $typing) { planTomorrowToClose() }.transition(.deckScreen).zIndex(1)
                case .quest: QuestPicker(log: log, day: tomorrow, own: $ownQuest, typing: $typing, pick: pickQuest).transition(.deckScreen).zIndex(1)
                case .planner: EmptyView()
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, Journal.margin).padding(.top, 5)
        .frame(maxWidth: 520).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var title: String {
        switch screen {
        case .day, .planner: "Today"
        case .editor: edit?.isNew == false ? "Edit" : "Add"
        case .close: "Close"
        case .quest: "Quest"
        }
    }

    /// `growing`: the task's own card opens into Edit, or closes back into the stack.
    private func go(_ next: Screen, growing: Bool = false) {
        typing = false
        raise(next, growing: growing)
    }

    private func raise(_ next: Screen, growing: Bool = false) {
        Deck.screen(forward: next != .day, growing: growing)
        if next == .planner || screen == .planner {
            pageOver = [next, screen].contains(.editor) || [next, screen].contains(.quest)
            Deck.topLayer = pageOver ? 0 : 1
        }
        withAnimation(.deck) { screen = next }
    }

    /// The plus on Today; the cross everywhere else.
    private func plus() {
        switch screen {
        case .day: add(to: today)
        case .editor: leaveEditor()
        case .quest:
            if ownQuest { typing = false; Deck.shuffle(); withAnimation(.deckAround) { ownQuest = false } } else { go(.planner) }
        case .close, .planner: go(.day)
        }
    }

    // MARK: Saying and undoing

    /// Saves a change to the tasks and says what happened, with Undo.
    private func change(_ text: String, _ edit: (inout [String: Any]) -> Void) {
        let before = DayPlan.Snapshot(log.root, days: [today, tomorrow])
        guard log.update({ edit(&$0) }) else { return }
        say(text) { log.update { before.restore(&$0) } }
    }

    private func say(_ text: String, undo: @escaping () -> Void = {}) {
        withAnimation(.deck) { toast = JournalToast(text: text, undo: undo) }
    }

    // MARK: The day

    private static let frontHeight: CGFloat = 276

    private var deck: some View {
        let now = NativeLog.appMinutes
        let tasks = DayPlan.order(blocks, now: now)
        let front = tasks.first { PlanMath.id($0) == open } ?? tasks.first
        let others = tasks.filter { PlanMath.id($0) != front.flatMap(PlanMath.id) }
        var strips = others.compactMap { task -> JournalStrip? in
            guard let id = PlanMath.id(task) else { return nil }
            return JournalStrip(id: id, name: task["name"] as? String ?? "Task", value: Journal.clock(PlanMath.start(task)),
                                hint: "Brings it to the front") {
                Deck.shuffle()
                withAnimation(.deckAround) { open = id }
            }
        }
        if today == BodyDate.reviewSunday(today), (log.root["bodyReviews"] as? [String: Any])?[today] == nil {
            strips.append(JournalStrip(id: "review", name: "Sunday review") { review = true })
        }
        if evening, front != nil { strips.append(JournalStrip(id: "close", name: "Close the day") { openClose() }) }
        return GeometryReader { space in
            if closed {
                sleepWell.padding(.bottom, 14)
            } else {
                // Alone, the front card takes all the room its strips leave.
                let fill = space.size.height - 14 - CGFloat(strips.count) * JournalStrip.height
                let height = others.isEmpty ? max(Self.frontHeight, fill) : Self.frontHeight
                ZStack(alignment: .top) {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            ForEach(Array(strips.enumerated()), id: \.element.id) { index, strip in
                                JournalStripView(strip: strip).deckItem(index + 1).zIndex(Double(strips.count - index)).transition(.deckStrip)
                            }
                        }
                        .padding(.top, JournalStrip.tuck + 4).padding(.bottom, 14)
                        .padding(.horizontal, 16)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .padding(.horizontal, -16)
                    .padding(.top, height - JournalStrip.tuck - 4)
                    ZStack {
                        if let front { taskCard(front) } else { nothingLeft.transition(.deckFront()).zIndex(Deck.level) }
                    }
                    .frame(height: height).deckItem(0)
                    .onChange(of: height, initial: true) { _, tall in Deck.frontHeight = tall }
                }
            }
        }
    }

    private func taskCard(_ task: [String: Any]) -> some View {
        let id = PlanMath.id(task) ?? "", name = task["name"] as? String ?? "Task"
        let logs = needsLogging(task)
        return JournalCard(fill: Journal.pillar(task["pillar"] as? String), bottom: 0) {
            VStack(spacing: 0) {
                Button { openEditor(task) } label: {
                    HStack(alignment: .top, spacing: 12) {
                        JournalTitle(text: name, size: name.count > 27 ? 28 : 42, lines: 3)
                        Text(Journal.clock(PlanMath.start(task))).font(.journal15(700)).lineLimit(1).layoutPriority(1).padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityHint("Opens it to edit")
                HStack {
                    Spacer()
                    JournalCheck(label: (logs ? "Log sets for " : "Mark done: ") + name) { finish(task) }
                }
                .padding(.bottom, 14)
                Rectangle().fill(Journal.ink.opacity(0.22)).frame(height: 1)
                HStack {
                    Text(Journal.pillarName(task["pillar"] as? String))
                    Spacer(minLength: 8)
                    Text("\(blocks.filter(DayPlan.isDone).count) of \(blocks.count) done")
                }
                .font(.journal15()).lineLimit(1).frame(height: 44)
            }
        }
        .id(id).transition(.deckFront(Deck.Face(id, name, Journal.clock(PlanMath.start(task))))).zIndex(Deck.level)
    }

    /// Nothing open: all done, or nothing planned yet.
    private var nothingLeft: some View {
        let last = blocks.filter(DayPlan.isDone).max { ($0["doneAt"] as? Double ?? 0) < ($1["doneAt"] as? Double ?? 0) }
        return VStack(alignment: .leading, spacing: 0) {
            JournalTitle(text: blocks.isEmpty ? "Nothing planned" : "All done", color: Journal.bone)
            Spacer(minLength: 0)
            if let last, let id = PlanMath.id(last) {
                Button {
                    Deck.turn(entry: .from(.right))
                    withAnimation(.deck) { setDone(id, false) }
                } label: {
                    Text("Undo the last one").font(.journal15(700)).foregroundStyle(Journal.ink)
                        .padding(.horizontal, 20).frame(height: 52)
                        .background(.white, in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(JournalPress()).padding(.bottom, 20)
            }
            Rectangle().fill(Color(hex: "#3A3A3A")).frame(height: 1)
            HStack {
                Text(roomy: blocks.isEmpty ? "Plan the day" : "Close the day").font(.journal28())
                Spacer(minLength: 0)
                JournalRound(label: blocks.isEmpty ? "Plan the day" : "Close the day", icon: .symbol("chevron.right"), size: 72) {
                    if blocks.isEmpty { openPlanner(evening ? tomorrow : today) } else { openClose() }
                }
            }
            .padding(.top, 16)
        }
        .foregroundStyle(Journal.bone).padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Journal.fill, in: RoundedRectangle(cornerRadius: 24))
    }

    private var sleepWell: some View {
        let first = PlanMath.sorted(log.blocks(tomorrow)).first { !DayPlan.isQuest($0) } ?? log.blocks(tomorrow).first
        return VStack(alignment: .leading, spacing: 6) {
            JournalTitle(text: "Sleep\nwell", size: 128, tightness: 0.84, lines: 2, color: Journal.bone)
                .padding(.top, 6).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Text(first.map { "Tomorrow, " + Journal.clock(PlanMath.start($0)).lowercased() } ?? "Tomorrow")
                .font(.journal15()).foregroundStyle(Journal.muted)
            Text(roomy: first?["name"] as? String ?? "Nothing planned").font(.journal28()).lineLimit(2)
            Button {
                log.updateDay(today) { $0["closedAt"] = nil }
            } label: {
                Text("Reopen today").font(.journal15()).foregroundStyle(Journal.muted)
                    .frame(height: 44).contentShape(Rectangle())
            }
            .buttonStyle(JournalPress()).padding(.top, 8)
        }
        .foregroundStyle(Journal.bone).padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Journal.fill, in: RoundedRectangle(cornerRadius: 24))
    }

    // MARK: Done

    private func needsLogging(_ block: [String: Any]) -> Bool {
        WorkoutBlocks.needsLogging(block, finished: log.workouts.compactMap { log.decode($0, as: NativeRun.self) })
    }

    private func finish(_ task: [String: Any]) {
        guard let id = PlanMath.id(task) else { return }
        // A workout isn't ticked by hand: it opens to log sets, and finishing it ticks the task.
        if needsLogging(task) { workout = WorkoutBlocks.intent(for: task); return }
        let won = log.dayStatus(today).won
        Deck.turn(.fling(.right))
        withAnimation(.deck) {
            open = nil
            setDone(id, true)
        }
        completions += 1
        say("Done") {
            Deck.turn(entry: .from(.right))
            withAnimation(.deck) { setDone(id, false); open = id }
        }
        if !won, log.dayStatus(today).won {
            withAnimation(.spring(duration: 0.4)) { wonMoment = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                withAnimation(.easeOut(duration: 0.3)) { wonMoment = false }
            }
        }
    }

    private func setDone(_ id: String, _ done: Bool) {
        log.updateBlocks(today) { entries in
            guard let i = entries.firstIndex(where: { PlanMath.id($0) == id }) else { return }
            entries[i]["done"] = done
            entries[i]["doneAt"] = done ? NativeTraining.now : nil
        }
    }

    private var wonOverlay: some View {
        JournalTitle(text: "Day\nwon", size: 128, tightness: 0.84, lines: 2)
            .padding(Journal.margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Journal.pillar("body").ignoresSafeArea())
            .transition(.opacity.combined(with: .scale(scale: 1.05)))
            .onTapGesture { wonMoment = false }
            .accessibilityElement(children: .ignore).accessibilityLabel("Day won")
    }

    // MARK: Add and Edit

    private func add(to day: String, fromPlanner: Bool = false) {
        beginEdit(nil, on: day, fromPlanner: fromPlanner)
        typing = true
    }

    private func openEditor(_ block: [String: Any]) { beginEdit(block, on: today, fromPlanner: false) }

    private func beginEdit(_ block: [String: Any]?, on day: String, fromPlanner: Bool) {
        let limit = DayPlan.windDown(log.root), now = PlanMath.planStart(now: NativeLog.appMinutes)
        // In the evening Today's bar runs on into tomorrow.
        let spans = evening && !fromPlanner
        var draft = block.map(DayPlan.Draft.init) ?? DayPlan.Draft()
        if block == nil {
            draft.start = spans
                ? DayPlan.freeSlot(in: log.blocks(tomorrow), length: draft.length, from: DayPlan.morning, limit: limit).map { $0 + 1440 }
                : DayPlan.freeSlot(in: log.blocks(day), length: draft.length, from: day == today ? now : DayPlan.morning,
                                   limit: fromPlanner ? limit : max(1440, limit))
        }
        var from = day == today ? now : 7 * 60
        var to = spans ? 1440 + limit : fromPlanner ? limit : max(1440, limit + 60)
        if let start = draft.start {
            from = min(from, start)
            to = max(to, start + draft.length)
        }
        func busy(_ day: String, _ shift: Int) -> [TimeBar.Busy] {
            log.blocks(day).compactMap { other in
                guard !DayPlan.isDone(other), let id = PlanMath.id(other), id != block.flatMap(PlanMath.id), let start = PlanMath.start(other) else { return nil }
                return TimeBar.Busy(id: "\(shift)" + id, name: other["name"] as? String ?? "a task", start: start + shift,
                                    length: PlanMath.length(other), color: Journal.block(other["pillar"] as? String))
            }
        }
        edit = TaskEdit(day: day, block: block, fromPlanner: fromPlanner, range: from ... max(from + 15, to),
                        busy: busy(day, 0) + (spans ? busy(tomorrow, 1440) : []), original: draft, draft: draft)
        confirmDelete = false
        toast = nil
        raise(.editor, growing: screen == .day && block != nil)
    }

    @ViewBuilder private var editor: some View {
        if let current = edit {
            TaskEditor(edit: Binding(get: { edit ?? current }, set: { edit = $0 }), typing: $typing,
                       spansDays: current.range.upperBound > PlanMath.lastMinute, strips: editStrips(current), save: save)
        }
    }

    private func editStrips(_ current: TaskEdit) -> [JournalStrip] {
        guard let block = current.block, let id = PlanMath.id(block) else { return [] }
        let delete = JournalStrip(id: "delete", name: confirmDelete ? "Tap again to delete" : "Delete") {
            if confirmDelete {
                change("Deleted") { DayPlan.remove(id, from: current.day, in: &$0) }
                leave(current)
            } else { confirmDelete = true }
        }
        // A calendar event keeps its day and time.
        guard !current.isFixed else { return [delete] }
        func edited() -> [String: Any] {
            var draft = current.draft
            if draft.trimmed.isEmpty { draft.name = current.original.name }
            return draft.applied(to: block)
        }
        let later = JournalStrip(id: "later", name: "Save for later", value: "No date") {
            change("Saved for later") { root in
                DayPlan.remove(id, from: current.day, in: &root)
                DayPlan.save(edited(), forLaterIn: &root)
            }
            leave(current)
        }
        guard current.day == today else { return [later, delete] }
        let weekday = BodyDate.date(tomorrow).map { $0.formatted(.dateTime.weekday(.wide)) } ?? "Tomorrow"
        return [JournalStrip(id: "tomorrow", name: "Do it tomorrow", value: weekday) {
            var moved = edited()
            if let start = PlanMath.start(moved), start >= PlanMath.lastMinute { moved["start"] = start - 1440 }
            change("Moved to \(weekday)") { DayPlan.toTomorrow(moved, today: today, tomorrow: tomorrow, in: &$0) }
            leave(current)
        }, later, delete]
    }

    private func save() {
        guard let current = edit, !current.draft.trimmed.isEmpty else { return }
        var draft = current.draft
        var day = current.day
        // Past 4 AM on the bar is tomorrow.
        if let start = draft.start, start >= PlanMath.lastMinute { day = tomorrow; draft.start = start - 1440 }
        let block = current.block.map(draft.applied) ?? draft.newBlock()
        let overlaps = draft.start.map { DayPlan.sharing($0, draft.length, in: log.blocks(day), except: PlanMath.id(block)) } ?? []
        let text: String
        if current.fromPlanner, !overlaps.isEmpty {
            text = "Overlaps " + (overlaps.count > 1 ? "\(overlaps.count) tasks" : overlaps[0])
        } else if day != current.day {
            text = current.isNew ? "Added to tomorrow" : "Moved to tomorrow"
        } else {
            text = !current.isNew ? "Saved" : current.fromPlanner ? "Added, " + Journal.clock(draft.start) : "Added"
        }
        change(text) { root in
            if day != current.day, let id = PlanMath.id(block) { DayPlan.remove(id, from: current.day, in: &root) }
            DayPlan.put(block, on: day, in: &root)
        }
        if current.fromPlanner { show = draft.start }
        // Back where it was opened, the card closes into itself.
        leave(current, growing: !current.isNew && !current.fromPlanner && day == current.day)
    }

    private func leave(_ current: TaskEdit, growing: Bool = false) {
        open = nil
        go(current.fromPlanner ? .planner : .day, growing: growing)
    }

    private func leaveEditor() {
        guard let current = edit else { return go(.day) }
        if current.changed {
            say(current.isNew ? "Not added" : "Changes dropped") {
                edit = current
                confirmDelete = false
                go(.editor)
            }
        }
        go(current.fromPlanner ? .planner : .day, growing: !current.isNew && !current.fromPlanner)
    }

    // MARK: Planning

    private func openPlanner(_ day: String, closing: Bool = false) {
        planDay = day
        self.closing = closing
        toast = nil
        go(.planner)
    }

    private var planner: some View {
        DayPlanner(log: log, day: $planDay, closing: closing, toast: $toast, show: $show,
                   change: change, say: { say($0) },
                   edit: { beginEdit($0, on: planDay, fromPlanner: true) },
                   add: { add(to: planDay, fromPlanner: true) },
                   close: { go(.day) },
                   done: {
                       guard planDay != today else { return go(.day) }
                       ownQuest = false
                       toast = nil
                       go(.quest)
                   })
    }

    /// The last step: tomorrow's quest, and the day itself when this was Close the day.
    private func pickQuest(_ quest: (name: String, trait: String)?) {
        ownQuest = false
        guard closing else {
            change("Tomorrow is set") { DayPlan.setQuest(quest, on: tomorrow, in: &$0) }
            return go(.day)
        }
        let rating = log.dayMap[today]?["rating"] as? Int
        log.update { root in
            DayPlan.setQuest(quest, on: tomorrow, in: &root)
            guard rating != nil else { return }
            var days = root["days"] as? [String: [String: Any]] ?? [:]
            var day = days[today] ?? ["blocks": [[String: Any]]()]
            CloseDayProgress.finish(&day, rating: rating, reflection: day["reflection"] as? String ?? "",
                                    traits: Set(day["triangle"] as? [String] ?? []), now: NativeTraining.now)
            days[today] = day
            root["days"] = days
        }
        // Jumped ahead without rating the day: that's the one answer closing it needs.
        if rating == nil { closeStep = 1; go(.close) } else { go(.day) }
    }

    // MARK: Closing

    private func openClose() {
        toast = nil
        let step = CloseDayProgress.resumeStep(log.dayMap[today] ?? [:])
        closeStep = min(2, step)
        if step == 3 { openPlanner(tomorrow, closing: true) } else { go(.close) }
    }

    private func planTomorrowToClose() {
        closeStep = 3
        openPlanner(tomorrow, closing: true)
    }
}
