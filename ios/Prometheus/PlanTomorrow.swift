import SwiftUI

/// Plan tomorrow: a draggable timeline, the Hero + goals tray, the soul quest and Lock it in.
/// Standalone from Today's "Plan tomorrow" pill (any time of day), and step 3 of Close the day.
/// Opens with tomorrow's saved plan loaded, so it doubles as the editor for it.
///
/// With `forToday` it is Plan today (Today's "Plan today" button): the same screen for the rest of
/// today. The timeline starts at now, the stack comes first in the tray as today's first tasks,
/// and there is no quest step or carrying over.
struct PlanTomorrowView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let log: NativeLog
    var forToday = false
    /// Inside Close the day: no own background or close button; Back returns to the triangle.
    var closing = false
    var onBack: (() -> Void)? = nil
    /// Runs inside the same save, before the plan is written (Close the day's rating and triangle).
    var beforeSave: ((inout [String: Any]) -> Void)? = nil
    /// Called after Lock it in; standalone, the screen closes itself.
    var onLocked: (() -> Void)? = nil

    @State private var stage = 0
    @State private var plan: [[String: Any]] = []
    @State private var loaded = false
    @State private var carry = false
    @State private var skipped: Set<Int> = []
    @State private var bumped: [[String: Any]] = []
    @State private var quest: (name: String, trait: String)?
    @State private var ownQuest = false
    @State private var ownQuestName = ""
    @FocusState private var questFieldFocused: Bool
    @State private var editing: PlanBlockEdit?
    @State private var full: DayFull?
    @State private var dragging: (id: String, start: Int)?
    @State private var resizing: (id: String, length: Int)?
    @State private var snaps = 0
    /// Where the timeline's content and its visible panel sit on screen, for dropping stack pills.
    @State private var timelineFrame: CGRect = .zero
    @State private var planFrame: CGRect = .zero
    @State private var lifts = 0
    /// Earliest start on the timeline: 7 AM tomorrow, or now (next quarter hour) today. Fixed on open.
    @State private var start = 7 * 60
    /// Today's untimed soul quest, kept as it is (it may already be done) and saved back unchanged.
    @State private var keep: [[String: Any]] = []

    private static let hourHeight: CGFloat = 64
    private var firstHour: Int { start / 60 }
    private var lastHour: Int { max(23, min(PlanMath.lastMinute / 60, firstHour + 3)) }
    private var day: String { forToday ? BodyDate.today : BodyDate.add(BodyDate.today, days: 1) }
    private var dayAfter: String { BodyDate.add(day, days: 1) }
    private var dayWeek: String { BodyDate.week(day)[0] }
    private var range: ClosedRange<Int> { start ... lastHour * 60 }

    var body: some View {
        Group {
            if stage == 0 { planStage }
            else if stage == 1 { questPick }
            else { review }
        }
        .foregroundStyle(.white).tint(.white)
        .padding(closing ? 0 : 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { if !closing { Palette.ink.ignoresSafeArea() } }
        .preferredColorScheme(.dark)
        .animation(.smooth(duration: 0.25), value: stage)
        .sensoryFeedback(.selection, trigger: snaps)
        .sensoryFeedback(.impact(weight: .medium), trigger: lifts)
        .popupSheet(item: $editing) { edit in
            PlanBlockSheet(edit: edit, when: day, earliest: start) { name, pillar, start, length in
                apply(edit, name: name, pillar: pillar, start: start, length: length)
            } delete: {
                change { $0.removeAll { PlanMath.id($0) == edit.id } }
            }
        }
        .popupSheet(item: $full) { full in
            DayFullSheet(full: full, nextDay: dayAfter) {
                let moving = plan.filter { full.ids.contains(PlanMath.id($0) ?? "") }
                bumped += moving
                plan.removeAll { full.ids.contains(PlanMath.id($0) ?? "") }
            } undo: {
                plan = full.before
            }
        }
        .onAppear(perform: load)
    }

    // MARK: Loading and saving

    private func load() {
        guard !loaded else { return }
        loaded = true
        start = forToday ? PlanMath.planStart(now: NativeLog.appMinutes) : 7 * 60
        var blocks = log.blocks(day)
        // The soul quest is stored as an untimed soul block with a trait; pick it back up as the quest.
        if let i = blocks.firstIndex(where: { $0["pillar"] as? String == "soul" && $0["trait"] is String && !($0["start"] is Int) }) {
            if forToday { keep = [blocks[i]] }
            else { quest = (blocks[i]["name"] as? String ?? "", blocks[i]["trait"] as? String ?? "Courage") }
            blocks.remove(at: i)
        }
        plan = PlanMath.sorted(blocks)
    }

    private func save() {
        let today = BodyDate.today, planDay = day, dayAfter = dayAfter
        var planned = plan + keep
        if let quest {
            planned.append(["id": UUID().uuidString, "name": quest.name, "pillar": "soul",
                            "trait": quest.trait, "len": 15, "done": false])
        }
        let carry = carry, bumped = bumped
        if log.update({ root in
            beforeSave?(&root)
            root[TaskStack.key] = TaskStack.unplaced(TaskStack.items(root), plan: planned)
            var days = root["days"] as? [String: [String: Any]] ?? [:]
            if carry && !forToday {
                // Carried tasks are already in the plan (same ids); they leave today now.
                var day = days[today] ?? [:]
                day["blocks"] = PlanMath.leavingCarried(day["blocks"] as? [[String: Any]] ?? [], plan: planned)
                days[today] = day
            }
            var next = days[planDay] ?? [:]
            next["blocks"] = PlanMath.sorted(planned)
            days[planDay] = next
            if !bumped.isEmpty {
                var later = days[dayAfter] ?? [:]
                let untimed = bumped.map { block -> [String: Any] in
                    var copy = block
                    copy.removeValue(forKey: "start")
                    return copy
                }
                later["blocks"] = (later["blocks"] as? [[String: Any]] ?? []) + untimed
                days[dayAfter] = later
            }
            root["days"] = days
        }) {
            if let onLocked { onLocked() } else { dismiss() }
        }
    }

    // MARK: Edits

    /// Applies a change to the plan, then offers the Day's full sheet if anything now runs past 10 PM.
    private func change(_ edit: (inout [[String: Any]]) -> Void) {
        let before = plan
        var next = plan
        edit(&next)
        plan = PlanMath.sorted(next)
        let over = PlanMath.overflow(plan)
        if !over.isEmpty {
            full = DayFull(ids: over, names: plan.filter { over.contains(PlanMath.id($0) ?? "") }, before: before)
        }
    }

    private func apply(_ edit: PlanBlockEdit, name: String, pillar: String, start: Int?, length: Int) {
        change { blocks in
            if let i = blocks.firstIndex(where: { PlanMath.id($0) == edit.id }) {
                blocks[i]["name"] = name
                blocks[i]["pillar"] = pillar
            } else {
                blocks.append(["id": edit.id, "name": name, "pillar": pillar, "len": length, "done": false])
            }
            if let start { PlanMath.move(&blocks, id: edit.id, to: start) }
            PlanMath.resize(&blocks, id: edit.id, to: length)
        }
    }

    /// A stack task joins the plan with its own id; it leaves the stack when the plan is saved.
    @discardableResult
    private func placeFromStack(_ id: String, at minute: Int?) -> Bool {
        guard let item = log.stack.first(where: { TaskStack.id($0) == id }),
              let wanted = minute ?? TaskStack.freeSlot(in: plan, length: TaskStack.minutes(item), from: start)
        else { return false }
        let at = min(max(range.lowerBound, PlanMath.snap(wanted)), range.upperBound - TaskStack.minutes(item))
        change { blocks in
            blocks.append(TaskStack.block(from: item, start: at))
            PlanMath.move(&blocks, id: id, to: at)
        }
        return true
    }

    /// Puts a Hero or goal offer in the first free time from the cursor that fits its whole length.
    private func place(_ offer: PlanMath.Offer) {
        guard let from = cursor, let at = PlanMath.freeTime(in: plan, length: offer.length, from: from) else { return }
        var block: [String: Any] = ["id": UUID().uuidString, "name": offer.name, "pillar": offer.pillar,
                                    "start": at, "len": offer.length, "done": false]
        if offer.hero { block["hero"] = true }
        if let goalID = offer.goalID { block["goalId"] = goalID }
        change { $0.append(block) }
    }

    // MARK: Stage 1: the timeline and tray

    private var heroName: String? {
        let name = ((log.root["hero"] as? [String: [String: Any]])?[dayWeek]?["name"] as? String) ?? ""
        return name.isEmpty ? nil : name
    }
    /// Today's tasks Carry would move: only ones already over (or untimed), never later today.
    private var carryable: [[String: Any]] { PlanMath.carryable(log.blocks(BodyDate.today), now: NativeLog.appMinutes) }
    private var unfinished: Int { carryable.count }

    /// Carry switched on: today's unfinished tasks join the plan at once, in their old slot when it's
    /// free, otherwise in the first free time that fits. Switched off: they leave it again.
    private func toggleCarry() {
        carry.toggle()
        let carried = carryable
        let ids = Set(carried.compactMap(PlanMath.id))
        if carry {
            change { $0 = PlanMath.carry(carried, into: $0, from: start) }
        } else {
            plan.removeAll { ids.contains(PlanMath.id($0) ?? "") }
        }
    }
    private var cursor: Int? { PlanMath.nextSlot(in: plan, from: start, skipped: skipped) }
    private var untimed: [[String: Any]] { plan.filter { !($0["start"] is Int) } }
    private var pills: [PlanMath.Offer] {
        PlanMath.offers(hero: heroName, goals: log.root["goals"] as? [[String: Any]] ?? [], planned: plan)
    }

    private func header(_ title: String, back: (() -> Void)?, action: String?, run: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            if let back {
                Button(action: back) {
                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold))
                        .frame(width: 32, height: 32).background(.white.opacity(0.1), in: Circle())
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Back")
            }
            VStack(alignment: .leading, spacing: 0) {
                if !closing && stage == 0 {
                    Text(TodayFormat.headDate(day).uppercased()).font(.prometheusLabel).tracking(0.9)
                        .foregroundStyle(TodayPalette.pastText).lineLimit(1).minimumScaleFactor(0.5)
                }
                Text(title.uppercased()).font(.prometheusTitle)
                    // One line, shrunk to fit; two at accessibility sizes, where shrinking isn't enough.
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(typeSize.isAccessibilitySize ? 0.5 : 0.6)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 4)
            if let action {
                Button(action: run) {
                    Text(action).font(.prometheus(13, .bold)).lineLimit(1).fixedSize()
                        .padding(.horizontal, 12).frame(minHeight: 30)
                        .background(.white.opacity(0.1), in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if !closing { PCloseButton(ink: .white) { dismiss() } }
        }
    }

    private var planStage: some View {
        VStack(alignment: .leading, spacing: Spacing.block) {
            header(closing ? "Tomorrow" : forToday ? "Plan today" : "Plan tomorrow", back: closing ? onBack : nil,
                   action: "Next ›") { stage = forToday ? 2 : 1 }
            timeline(editable: true)
            // Today: the stack comes first, as the first tasks for the rest of the day.
            if forToday { stackTray }
            if !pills.isEmpty {
                Text("HERO + GOALS").font(.prometheusLabel).tracking(0.9).foregroundStyle(TodayPalette.green)
                PFlow(spacing: 8) {
                    ForEach(pills, id: \.name) { pill in
                        PPill(title: pill.name + " · " + TodayFormat.length(pill.length), on: true,
                              color: pill.hero ? TodayPalette.green : Palette.pillar(pill.pillar),
                              onInk: pill.pillar == "soul" && !pill.hero ? Palette.ink : .white) {
                            place(pill)
                        }
                        .disabled(cursor == nil)
                        .accessibilityLabel(pill.name + ", " + TodayFormat.length(pill.length))
                    }
                }
            }
            if !forToday { stackTray }
            Text("OTHER").font(.prometheusLabel).tracking(0.9).foregroundStyle(Palette.stone)
            PFlow(spacing: 8) {
                ForEach(Array(untimed.enumerated()), id: \.offset) { _, block in
                    PPill(title: block["name"] as? String ?? "Block", on: true, color: .white.opacity(0.18)) {
                        guard let start = cursor, let id = PlanMath.id(block) else { return }
                        change { PlanMath.move(&$0, id: id, to: start) }
                    }
                    .disabled(cursor == nil)
                    .accessibilityHint("Not yet timed. Places it in the next free slot.")
                }
                dashed("+ Your own") {
                    editing = PlanBlockEdit(id: UUID().uuidString, name: "", pillar: "mind", start: cursor, length: 30, isNew: true)
                }
                if unfinished > 0 && !forToday {
                    dashed(carry ? "✓ Carry \(unfinished) unfinished" : "Carry \(unfinished) unfinished", on: carry) { toggleCarry() }
                }
                dashed("Leave open") { if let cursor { skipped.insert(cursor) } }.disabled(cursor == nil)
            }
        }
    }

    @ViewBuilder
    private var stackTray: some View {
        Text(forToday ? "FIRST UP · STACK" : "STACK").font(.prometheusLabel).tracking(0.9).foregroundStyle(Palette.stone)
        StackRow(log: log, dark: true, hidden: Set(plan.compactMap(PlanMath.id)),
                 place: { id in placeFromStack(id, at: nil) }) { id, point in
            // Let go over the timeline: place it at that time.
            guard planFrame.contains(point) else { return false }
            return placeFromStack(id, at: firstHour * 60 + Int(((point.y - timelineFrame.minY - 8) / Self.hourHeight * 60).rounded()))
        }
    }

    private func dashed(_ title: String, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.prometheus(13, .bold)).padding(.horizontal, 12).frame(minHeight: 32)
                .background(on ? .white.opacity(0.18) : .clear, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                .contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Timeline

    private func y(_ minute: Int) -> CGFloat { CGFloat(minute - firstHour * 60) / 60 * Self.hourHeight }

    private func timeline(editable: Bool) -> some View {
        let hours = Array(firstHour...lastHour)
        // Today: what ended before the timeline's first hour stays off it.
        let timed = plan.filter { ($0["start"] is Int) && (PlanMath.end($0) ?? 0) > firstHour * 60 }
        return ScrollViewReader { proxy in
            ScrollView {
                ZStack(alignment: .topLeading) {
                    ForEach(hours, id: \.self) { hour in
                        HStack(alignment: .top, spacing: 6) {
                            Text(TodayFormat.hour(hour)).font(.prometheus(10, .semibold))
                                .lineLimit(1).minimumScaleFactor(0.3)
                                .foregroundStyle(TodayPalette.pastText).frame(width: 26, alignment: .leading)
                            Rectangle().fill(.white.opacity(0.06)).frame(height: 1).padding(.top, 6)
                        }
                        .offset(y: y(hour * 60)).id(hour)
                    }
                    // Wind-down: after 10 PM the day is full.
                    Rectangle().fill(Palette.ember.opacity(0.10))
                        .frame(height: max(0, y(lastHour * 60) - y(max(PlanMath.windDown, firstHour * 60))))
                        .overlay(alignment: .topLeading) {
                            Text("WIND-DOWN").font(.prometheus(9, .bold)).tracking(0.8)
                                .foregroundStyle(Palette.ember.opacity(0.8)).padding(6)
                        }
                        .padding(.leading, 32)
                        .offset(y: y(max(PlanMath.windDown, firstHour * 60)) + 6)
                        .allowsHitTesting(false)
                    Group {
                        if editable, let cursor, dragging == nil, resizing == nil {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(.white.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                                .frame(height: y(cursor + 30) - y(cursor) - 4).offset(y: y(cursor) + 8)
                                .allowsHitTesting(false)
                                .accessibilityLabel("Next slot \(TodayFormat.time(cursor))")
                        }
                        ForEach(timed.compactMap { PlanMath.id($0) }, id: \.self) { id in
                            if let block = timed.first(where: { PlanMath.id($0) == id }) {
                                blockView(block, editable: editable)
                            }
                        }
                    }
                    .padding(.leading, 32)
                }
                .frame(height: y(lastHour * 60) + 20, alignment: .top)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { timelineFrame = $0 }
                .padding(10)
                .coordinateSpace(name: "plan")
            }
            .scrollIndicators(.hidden)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if editable { planFrame = $0 } }
            .background(Color(hex: "#202024"), in: RoundedRectangle(cornerRadius: 18))
            .onAppear {
                let first = timed.compactMap(PlanMath.start).min().map { $0 / 60 } ?? firstHour
                proxy.scrollTo(max(firstHour, first), anchor: .top)
            }
        }
    }

    private func fill(_ block: [String: Any]) -> Color {
        if PlanMath.isPinned(block) { return TodayPalette.pastFill }
        if block["hero"] as? Bool == true { return TodayPalette.green }
        let pillar = block["pillar"] as? String
        return pillar == "todo" ? Palette.muted : Palette.pillar(pillar)
    }

    @ViewBuilder
    private func blockView(_ block: [String: Any], editable: Bool) -> some View {
        let id = PlanMath.id(block) ?? ""
        let pinned = PlanMath.isPinned(block)
        let start = dragging?.id == id ? dragging!.start : PlanMath.start(block) ?? 0
        let length = resizing?.id == id ? resizing!.length : PlanMath.length(block)
        let lifted = dragging?.id == id || resizing?.id == id
        let ink: Color = pinned ? TodayPalette.pastText : (block["pillar"] as? String == "soul" && block["hero"] as? Bool != true ? Palette.ink : .white)
        let height = max(14, y(start + length) - y(start) - 2)
        let name = block["name"] as? String ?? "Block"
        HStack(alignment: length < 30 ? .center : .top, spacing: 6) {
            Text(name).font(.prometheus(12, .bold)).lineLimit(1).minimumScaleFactor(0.4)
            if lifted {
                Text(TodayFormat.time(start)).font(.prometheus(11, .semibold)).opacity(0.85)
                    .lineLimit(1).minimumScaleFactor(0.4)
            }
            Spacer(minLength: 0)
            if editable && !pinned {
                Button { change { PlanMath.stretchToNext(&$0, id: id) } } label: {
                    Text(TodayFormat.length(length)).font(.prometheus(11, .semibold)).opacity(0.85)
                        .lineLimit(1).minimumScaleFactor(0.4).fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(TodayFormat.length(length)). Stretch to the next block")
            } else {
                Text(TodayFormat.length(length)).font(.prometheus(11, .semibold)).opacity(0.85)
                    .lineLimit(1).minimumScaleFactor(0.4)
            }
        }
        .foregroundStyle(ink)
        .padding(.leading, 8).padding(.trailing, 2).padding(.vertical, length < 30 ? 0 : 4)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: height, alignment: .topLeading)
        .background(fill(block), in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .bottom) {
            if editable && !pinned { resizeHandle(id: id, length: PlanMath.length(block)) }
        }
        .scaleEffect(lifted ? 1.02 : 1)
        .shadow(color: .black.opacity(lifted ? 0.4 : 0), radius: 8, y: 4)
        .zIndex(lifted ? 1 : 0)
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onTapGesture {
            guard editable, !pinned else { return }
            editing = PlanBlockEdit(id: id, name: name, pillar: block["pillar"] as? String ?? "mind",
                                    start: PlanMath.start(block), length: PlanMath.length(block), isNew: false)
        }
        .gesture(editable && !pinned ? moveGesture(id: id, block: block) : nil)
        .offset(y: y(start) + 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name), \(TodayFormat.time(start)), \(TodayFormat.length(length))\(pinned ? ", fixed" : "")")
        .accessibilityHint(editable && !pinned ? "Opens the block. Touch and hold to drag it." : "")
        .accessibilityAction(named: "15 minutes later") { change { PlanMath.move(&$0, id: id, to: start + 15) } }
        .accessibilityAction(named: "15 minutes earlier") { change { PlanMath.move(&$0, id: id, to: start - 15) } }
    }

    /// Touch and hold, then drag: the block lifts and moves in 15-minute steps with a tick per step.
    /// The hold keeps an ordinary swipe scrolling the timeline.
    private func moveGesture(id: String, block: [String: Any]) -> some Gesture {
        let origin = PlanMath.start(block) ?? 0
        let length = PlanMath.length(block)
        return LongPressGesture(minimumDuration: 0.3)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("plan")))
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
                if to != origin { change { PlanMath.move(&$0, id: id, to: to) } }
            }
    }

    /// The grip on a block's bottom edge: drag to change its length in 15-minute steps.
    private func resizeHandle(id: String, length: Int) -> some View {
        Capsule().fill(.white.opacity(0.55)).frame(width: 26, height: 4)
            .frame(width: 64, height: 14).contentShape(Rectangle())
            .offset(y: 5)
            .highPriorityGesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named("plan"))
                    .onChanged { value in
                        if resizing == nil { lifts += 1 }
                        let next = PlanMath.dragLength(from: length, movedBy: Double(value.translation.height / Self.hourHeight * 60))
                        if resizing?.length != next { resizing = (id, next); snaps += 1 }
                    }
                    .onEnded { _ in
                        guard let resizing, resizing.id == id else { return }
                        let to = resizing.length
                        self.resizing = nil
                        if to != length { change { PlanMath.resize(&$0, id: id, to: to) } }
                    }
            )
            .accessibilityHidden(true)
    }

    // MARK: Stage 2: quest

    /// The three weakest traits this week, each offering its longest-not-done quest.
    private var questOptions: [(name: String, trait: String)] {
        var out: [(String, String)] = []
        var used = Set<String>()
        while out.count < 3, let trait = log.weakestTrait(excluding: used) {
            used.insert(trait)
            if let quest = log.questRotation(trait).first?.text, !out.contains(where: { $0.0 == quest }) {
                out.append((quest, trait))
            }
        }
        return out
    }

    private var questPick: some View {
        VStack(alignment: .leading, spacing: 10) {
            header("Quest", back: { stage = 0 }, action: nil) {}
            Text("One soul quest for tomorrow.").font(.prometheusBody).foregroundStyle(TodayPalette.pastText)
            if let quest {
                Button { stage = 2 } label: {
                    Text("Keep: " + quest.name).font(.prometheus(15, .bold)).multilineTextAlignment(.leading)
                        .foregroundStyle(Palette.ink).padding(.horizontal, 16).padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .background(.white, in: RoundedRectangle(cornerRadius: 14))
                }.buttonStyle(.plain)
            }
            ForEach(questOptions.filter { $0.name != quest?.name }, id: \.name) { option in
                Button { quest = option; stage = 2 } label: {
                    Text(option.name).font(.prometheus(15, .bold)).multilineTextAlignment(.leading)
                        .foregroundStyle(Palette.ink).padding(.horizontal, 16).padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .background(Palette.pillar("soul"), in: RoundedRectangle(cornerRadius: 14))
                }.buttonStyle(.plain).accessibilityHint(option.trait)
            }
            // Your own quest: an inline field in place of the old system alert.
            if ownQuest {
                HStack(spacing: 8) {
                    TextField("", text: $ownQuestName, prompt: Text("Your own quest").foregroundStyle(.white.opacity(0.45)))
                        .font(.prometheus(15, .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 16).frame(minHeight: 48)
                        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                        .focused($questFieldFocused).submitLabel(.done).onSubmit(addOwnQuest)
                    Button(action: addOwnQuest) {
                        Image(systemName: "arrow.right").font(.system(size: 16, weight: .bold)).foregroundStyle(Palette.ink)
                            .frame(width: 48, height: 48).background(Palette.pillar("soul"), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain).accessibilityLabel("Add quest")
                    .disabled(ownQuestName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            HStack(spacing: 8) {
                Button {
                    ownQuestName = ""
                    withAnimation(.smooth(duration: 0.2)) { ownQuest.toggle() }
                    questFieldFocused = ownQuest
                } label: {
                    Image(systemName: ownQuest ? "xmark" : "plus").font(.system(size: 16, weight: .bold)).foregroundStyle(Palette.ink)
                        .frame(width: 48, height: 48).background(.white, in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain).accessibilityLabel(ownQuest ? "Cancel your own quest" : "Your own quest")
                Button { quest = nil; stage = 2 } label: {
                    Text("No quest").font(.prometheus(14, .bold)).frame(maxWidth: .infinity, minHeight: 48)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                }.buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    private func addOwnQuest() {
        let name = ownQuestName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        quest = (name, log.weakestTrait() ?? "Courage")
        ownQuest = false
        questFieldFocused = false
        stage = 2
    }

    // MARK: Stage 3: review

    private var review: some View {
        VStack(alignment: .leading, spacing: 12) {
            header("Your plan", back: { stage = forToday ? 0 : 1 }, action: "Edit") { stage = 0 }
            if let quest {
                Button { stage = 1 } label: {
                    Text(quest.name).font(.prometheus(13, .bold)).foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 12).padding(.vertical, 7).frame(minHeight: 32)
                        .background(Palette.pillar("soul"), in: RoundedRectangle(cornerRadius: 18))
                }.buttonStyle(.plain)
            }
            timeline(editable: false)
            if !bumped.isEmpty {
                Text("\(bumped.count) moved to \(TodayFormat.headDate(dayAfter))")
                    .font(.prometheus(13)).foregroundStyle(TodayPalette.pastText)
            }
            PPrimaryButton(title: "Lock it in", fill: .white, ink: Palette.ink) { save() }
        }
    }
}

// MARK: Block sheet

struct PlanBlockEdit: Identifiable {
    let id: String
    var name: String
    var pillar: String
    var start: Int?
    var length: Int
    var isNew: Bool
}

/// Tap a planned block: rename it, change pillar, start and length, or delete it.
struct PlanBlockSheet: View {
    @Environment(\.dismiss) private var dismiss
    let edit: PlanBlockEdit
    let when: String
    /// The wheel's earliest start: 7 AM, or now when planning today.
    var earliest = 7 * 60
    let save: (String, String, Int?, Int) -> Void
    let delete: () -> Void
    @State private var name = ""
    @State private var pillar = "mind"
    @State private var start = 7 * 60
    @State private var length = 30
    @State private var confirmDelete = false
    @State private var ready = false

    private var accent: Color { Palette.pillar(pillar) }
    private var accentInk: Color { ["soul", "todo"].contains(pillar) ? Palette.ink : .white }
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var wheelStart: Binding<Int?> { Binding { start } set: { if let value = $0 { start = value } } }

    var body: some View {
        PSheet(kicker: TodayFormat.headDate(when) + " · " + TodayFormat.time(start) + "–" + TodayFormat.time(start + length),
               title: edit.isNew ? "Add block" : "Edit block") {
            PField(label: "Name", text: $name, prompt: "What is it?")
            PSectionLabel(text: "Pillar")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(["mind", "body", "soul", "todo"], id: \.self) { item in
                    Button { pillar = item } label: {
                        Text(item == "todo" ? "To-do" : item.capitalized).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
                    }.buttonStyle(PrometheusTile(selected: pillar == item, fill: Palette.pillar(item),
                                                 ink: ["soul", "todo"].contains(item) ? Palette.ink : .white))
                        .accessibilityAddTraits(pillar == item ? .isSelected : [])
                }
            }
            .sensoryFeedback(.selection, trigger: pillar)
            PSectionLabel(text: "How long")
            PTimeBoxes(length: $length, fill: accent, ink: accentInk)
            PSectionLabel(text: "Starts")
            PTimeWheel(start: wheelStart, range: earliest ... max(earliest, PlanMath.lastMinute - length))
            if !edit.isNew {
                Button(confirmDelete ? "Tap again to delete" : "Delete") {
                    if confirmDelete { delete(); dismiss() } else { confirmDelete = true }
                }
                .buttonStyle(.plain).font(.prometheusBodyBold).foregroundStyle(Palette.ember)
                .frame(maxWidth: .infinity, minHeight: 44)
                .sensoryFeedback(.warning, trigger: confirmDelete)
            }
        } footer: {
            PPrimaryButton(title: edit.isNew ? "Add" : "Save", enabled: !trimmed.isEmpty) {
                save(trimmed, pillar, start, length)
                dismiss()
            }
        }
        .environment(\.colorScheme, .light)
        .onAppear {
            guard !ready else { return }
            ready = true
            name = edit.name
            pillar = edit.pillar
            start = edit.start ?? max(earliest, 9 * 60)
            length = edit.length
        }
    }
}

// MARK: Day's full

struct DayFull: Identifiable {
    let id = UUID()
    let ids: [String]
    let names: [[String: Any]]
    let before: [[String: Any]]
}

/// Shown when an edit pushes blocks past the 10 PM wind-down: move them on, or undo.
struct DayFullSheet: View {
    @Environment(\.dismiss) private var dismiss
    let full: DayFull
    let nextDay: String
    let move: () -> Void
    let undo: () -> Void

    var body: some View {
        PSheet(kicker: "Runs past 10 PM", title: "Day's full") {
            Text((full.ids.count == 1 ? "This now runs into your wind-down. Move it to " : "These now run into your wind-down. Move them to ")
                 + TodayFormat.headDate(nextDay) + ", or undo the change.")
                .font(.prometheusBody).foregroundStyle(Palette.muted)
            ForEach(Array(full.names.enumerated()), id: \.offset) { _, block in
                let start = PlanMath.start(block) ?? 0
                PRow(title: block["name"] as? String ?? "Block",
                     meta: TodayFormat.time(start) + " · " + TodayFormat.length(PlanMath.length(block))) { EmptyView() }
            }
        } footer: {
            VStack(spacing: 4) {
                PPrimaryButton(title: full.ids.count == 1 ? "Move it to \(TodayFormat.headDate(nextDay))"
                                                          : "Move \(full.ids.count) to \(TodayFormat.headDate(nextDay))") {
                    move(); dismiss()
                }
                Button("Undo") { undo(); dismiss() }
                    .buttonStyle(.plain).font(.prometheusBodyBold).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .interactiveDismissDisabled()
        .environment(\.colorScheme, .light)
    }
}
