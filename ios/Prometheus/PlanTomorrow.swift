import SwiftUI

/// Plan tomorrow: a draggable timeline, the stack and today's unfinished tasks in a tray, the soul
/// quest and Lock it in. Standalone from Today's moon button (any time of day), and step 3 of Close
/// the day. Opens with tomorrow's saved plan loaded, so it doubles as the editor for it.
///
/// With `forToday` it is Plan today (Today's "Plan today" button): the same screen for the rest of
/// today, starting at now, saved with Done. There is no quest, carrying over or review.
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
    @State private var skipped: Set<Int> = []
    @State private var bumped: [[String: Any]] = []
    @State private var quest: (name: String, trait: String, len: Int)?
    @State private var ownQuest = false
    @State private var writing = false
    @State private var editing: AgendaBlock?
    @State private var full: DayFull?
    @State private var dragging: (id: String, start: Int)?
    @State private var resizing: (id: String, length: Int)?
    @State private var snaps = 0
    /// Where the timeline's content and its visible panel sit on screen, for dropping stack pills.
    @State private var timelineFrame: CGRect = .zero
    @State private var planFrame: CGRect = .zero
    @State private var lifts = 0
    /// A tray pill on its way to the timeline, and where the finger is on screen.
    @State private var lifted: (pill: TrayItem, at: CGPoint)?
    /// The pill just held: letting go of it also ends a tap, which must not place it.
    @State private var held: String?
    @State private var deleting: TrayItem?
    @State private var trayHeight: CGFloat = 0
    /// Earliest start on the timeline: 7 AM tomorrow, or now (next quarter hour) today. Fixed on open.
    @State private var start = 7 * 60
    /// Today's untimed soul quest, kept as it is (it may already be done) and saved back unchanged.
    @State private var keep: [[String: Any]] = []

    private static let hourHeight: CGFloat = 64 // a 15-minute block still fits its name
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
        .padding(.horizontal, closing ? 0 : 14).padding(.top, closing ? 0 : 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { if !closing { Palette.ink.ignoresSafeArea() } }
        .preferredColorScheme(.dark)
        .animation(.smooth(duration: 0.25), value: stage)
        .sensoryFeedback(.selection, trigger: snaps)
        .sensoryFeedback(.impact(weight: .medium), trigger: lifts)
        .overlay { liftedPill }
        .stackToast(bottom: 24)
        .popupSheet(item: $editing) { block in
            BlockEditSheet(block: block.raw, range: min(start, PlanMath.start(block.raw) ?? start) ... PlanMath.lastMinute) { name, pillar, start, length in
                change { BlockEditSheet.apply(&$0, id: block.id, name: name, pillar: pillar, start: start, length: length) }
            } delete: {
                change { $0.removeAll { PlanMath.id($0) == block.id } }
            }
        }
        .popupSheet(isPresented: $writing) { TaskSheet(log: log) }
        .popupSheet(isPresented: $ownQuest) {
            TaskSheet(log: log) { name, trait, minutes in quest = (name, trait, minutes); stage = 2 }
        }
        .confirmationDialog("Delete “\(deleting?.label ?? "")” from the stack?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { pill in
            Button("Delete", role: .destructive) { log.removeFromStack(pill.id) }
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
            else { quest = (blocks[i]["name"] as? String ?? "", blocks[i]["trait"] as? String ?? "Courage", PlanMath.length(blocks[i])) }
            blocks.remove(at: i)
        }
        plan = PlanMath.sorted(blocks)
    }

    private func save() {
        let today = BodyDate.today, planDay = day, dayAfter = dayAfter
        var planned = plan + keep
        if let quest {
            planned.append(["id": UUID().uuidString, "name": quest.name, "pillar": "soul",
                            "trait": quest.trait, "len": quest.len, "done": false])
        }
        let bumped = bumped
        if log.update({ root in
            beforeSave?(&root)
            root[TaskStack.key] = TaskStack.unplaced(TaskStack.items(root), plan: planned)
            var days = root["days"] as? [String: [String: Any]] ?? [:]
            if !forToday {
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

    /// Puts a tray pill on the timeline: at `minute`, or in the first free time from the marker that
    /// fits it. It keeps its id, so a stack task leaves the stack, and a carried one leaves today, on save.
    private func place(_ pill: TrayItem, at minute: Int? = nil) {
        guard let wanted = minute ?? TaskStack.freeSlot(in: plan, length: pill.minutes, from: cursor ?? start) else { return }
        let at = clamp(wanted, length: pill.minutes)
        change { blocks in
            blocks.append(pill.carried ? PlanMath.carried(pill.raw, start: at) : TaskStack.block(from: pill.raw, start: at))
            PlanMath.move(&blocks, id: pill.id, to: at)
        }
    }

    private func clamp(_ minute: Int, length: Int) -> Int {
        max(range.lowerBound, min(PlanMath.snap(minute), range.upperBound - length))
    }

    // MARK: Stage 1: the timeline and tray

    struct TrayItem: Equatable {
        let id: String
        let label: String
        let minutes: Int
        let pillar: String?
        var carried = false
        let raw: [String: Any]
        static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    }

    /// Newest first, without the ones already on the timeline.
    private var stackPills: [TrayItem] {
        let planned = Set(plan.compactMap(PlanMath.id))
        return log.stack.reversed().compactMap { item in
            guard let id = TaskStack.id(item), !planned.contains(id) else { return nil }
            return TrayItem(id: id, label: TaskStack.label(item), minutes: TaskStack.minutes(item),
                            pillar: item["pillar"] as? String ?? "todo", raw: item)
        }
    }

    /// Today's unfinished tasks, only once their time has passed (or they never had one).
    private var carryPills: [TrayItem] {
        guard !forToday else { return [] }
        let planned = Set((plan + bumped).compactMap(PlanMath.id))
        return PlanMath.carryable(log.blocks(BodyDate.today), now: NativeLog.appMinutes).compactMap { block in
            guard let id = PlanMath.id(block), !planned.contains(id) else { return nil }
            return TrayItem(id: id, label: block["name"] as? String ?? "Block", minutes: PlanMath.length(block),
                            pillar: block["pillar"] as? String ?? "todo", carried: true, raw: block)
        }
    }
    private var cursor: Int? { PlanMath.nextSlot(in: plan, from: start, skipped: skipped) }
    private var untimed: [[String: Any]] { plan.filter { !($0["start"] is Int) } }

    private func header(_ title: String, label: String? = nil, back: (() -> Void)?, action: String?, run: @escaping () -> Void) -> some View {
        HStack(alignment: .bottom, spacing: 4) {
            if let back {
                Button(action: back) {
                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold))
                        .frame(width: 34, height: 34).background(.white.opacity(0.1), in: Circle())
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Back")
            }
            VStack(alignment: .leading, spacing: 2) {
                if let label {
                    Text(label).font(.paperLabel).textCase(.uppercase).tracking(0.9)
                        .foregroundStyle(Color(hex: "#8B857C")).lineLimit(1).minimumScaleFactor(0.5)
                }
                ZStack(alignment: Alignment(horizontal: .leading, vertical: .lastTextBaseline)) {
                    // Keeps the header's height when a long title has to shrink.
                    Text(" ").font(.paper44).accessibilityHidden(true)
                    Text(title.uppercased()).font(.paper44).lineLimit(1).minimumScaleFactor(0.5)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            Spacer(minLength: 4)
            if let action {
                Button(action: run) {
                    Text(action).font(.paper13()).lineLimit(1).fixedSize()
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 14).frame(minHeight: 32)
                        .background(.white, in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if !closing { PCloseButton(ink: .white) { dismiss() } }
        }
        .padding(.leading, 4)
    }

    private var planStage: some View {
        VStack(alignment: .leading, spacing: 10) {
            header(forToday ? "Plan today" : "Tomorrow", label: TodayFormat.headDate(day) + (forToday ? " · from now" : ""),
                   back: closing ? onBack : nil, action: forToday ? "Done" : "Next ›") {
                if forToday { save() } else { stage = 1 }
            }
            timeline(editable: true)
            // As tall as its pills, up to a third of the screen; past that it scrolls.
            ScrollView {
                tray.padding(.horizontal, 4).padding(.top, 4).padding(.bottom, 12)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { trayHeight = $0 }
            }
            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
            .scrollDisabled(lifted != nil)
            .frame(height: min(trayHeight, typeSize.isAccessibilitySize ? 320 : 264))
        }
    }

    private func trayLabel(_ text: String) -> some View {
        Text(text).font(.paperLabel).textCase(.uppercase).tracking(0.9).foregroundStyle(Color(hex: "#8B857C"))
            .accessibilityAddTraits(.isHeader)
    }

    private var tray: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !stackPills.isEmpty {
                trayLabel("Stack")
                PFlow(spacing: 7) { ForEach(stackPills, id: \.id) { trayPill($0) } }.padding(.bottom, 4)
            }
            if !carryPills.isEmpty {
                trayLabel("Not done today · carry over")
                PFlow(spacing: 7) { ForEach(carryPills, id: \.id) { trayPill($0) } }.padding(.bottom, 4)
            }
            trayLabel("Other")
            PFlow(spacing: 7) {
                // Blocks already on this day without a time.
                ForEach(untimed.compactMap(AgendaBlock.init)) { block in
                    Button {
                        guard let at = TaskStack.freeSlot(in: plan, length: PlanMath.length(block.raw), from: cursor ?? start) else { return }
                        change { PlanMath.move(&$0, id: block.id, to: at) }
                    } label: {
                        TrayPill(label: block.raw["name"] as? String ?? "Block", minutes: PlanMath.length(block.raw),
                                 pillar: block.raw["pillar"] as? String)
                    }
                    .buttonStyle(.plain).accessibilityHint("Not yet timed. Places it in the next free slot.")
                }
                dashed("+ Your own") { writing = true }
                dashed("Leave open") { if let cursor { skipped.formUnion([cursor, cursor + PlanMath.step]) } }.disabled(cursor == nil)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func trayPill(_ pill: TrayItem) -> some View {
        TrayPill(label: pill.label, minutes: pill.minutes, pillar: pill.pillar, outlined: pill.carried)
            .opacity(lifted?.pill == pill ? 0.3 : 1)
            .onTapGesture {
                if held == pill.id { held = nil } else { place(pill) }
            }
            // Hold, then drag onto the timeline; a stack pill let go without moving asks to be deleted.
            .modifier(HoldToDrag(began: {
                if lifted == nil { held = pill.id; lifts += 1 }
            }, changed: { translation, point in
                guard lifted != nil || hypot(translation.width, translation.height) > 8 else { return }
                let before = dropMinute
                lifted = (pill, point)
                if dropMinute != before { snaps += 1 }
            }, ended: { translation, _ in
                Task { try? await Task.sleep(for: .milliseconds(400)); if held == pill.id { held = nil } }
                if translation != nil, lifted == nil, !pill.carried { deleting = pill; return }
                if translation != nil, let minute = dropMinute { place(pill, at: minute) }
                lifted = nil
            }))
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("\(pill.label), \(TodayFormat.length(pill.minutes))\(pill.carried ? ", not done today" : "")")
            .accessibilityHint("Places it in the next free slot")
            .accessibilityAction { place(pill) }
            .accessibilityActions {
                if !pill.carried { Button("Delete") { log.removeFromStack(pill.id) } }
            }
    }

    /// Where the lifted pill would land: the quarter hour under the finger. Nil off the timeline.
    private var dropMinute: Int? {
        guard let lifted, planFrame.contains(lifted.at) else { return nil }
        let minute = firstHour * 60 + Int(((lifted.at.y - timelineFrame.minY - 8) / Self.hourHeight * 60).rounded())
        return clamp(minute, length: lifted.pill.minutes)
    }

    @ViewBuilder
    private var liftedPill: some View {
        if let lifted {
            GeometryReader { space in
                let origin = space.frame(in: .global).origin
                // Just above the finger, so the marker under it stays in view.
                TrayPill(label: lifted.pill.label, minutes: lifted.pill.minutes, pillar: lifted.pill.pillar,
                         outlined: lifted.pill.carried, lifted: true)
                    .fixedSize()
                    .position(x: lifted.at.x - origin.x, y: lifted.at.y - origin.y - 34)
            }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private func dashed(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.paper13()).lineLimit(1).padding(.horizontal, 13).frame(minHeight: 34)
                .overlay(Capsule().strokeBorder(.white.opacity(0.38), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                .contentShape(Capsule())
        }.buttonStyle(.plain)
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
                            Text(TodayFormat.hour(hour)).font(.paperLabel)
                                .lineLimit(1).minimumScaleFactor(0.3)
                                .foregroundStyle(Color(hex: "#8B857C")).frame(width: 28, alignment: .leading)
                            Rectangle().fill(.white.opacity(0.08)).frame(height: 1).padding(.top, 6)
                        }
                        .offset(y: y(hour * 60)).id(hour)
                    }
                    // Wind-down: after 10 PM the day is full.
                    Rectangle().fill(Palette.ember.opacity(0.10))
                        .frame(height: max(0, y(lastHour * 60) - y(max(PlanMath.windDown, firstHour * 60))))
                        .overlay(alignment: .topLeading) {
                            Text("WIND-DOWN").font(.paperLabel).tracking(0.9)
                                .foregroundStyle(Palette.ember.opacity(0.8)).padding(6)
                        }
                        .padding(.leading, 36)
                        .offset(y: y(max(PlanMath.windDown, firstHour * 60)) + 6)
                        .allowsHitTesting(false)
                    Group {
                        if editable, dragging == nil, resizing == nil, let slot = dropMinute ?? cursor {
                            // The next free quarter hour; ember and under the finger while a pill is dragged.
                            let hot = dropMinute != nil
                            RoundedRectangle(cornerRadius: 8)
                                .fill(hot ? Palette.ember.opacity(0.14) : .clear)
                                .strokeBorder(hot ? Palette.ember : .white.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                                .frame(height: Self.hourHeight / 4 - 2).offset(y: y(slot) + 8)
                                .allowsHitTesting(false).zIndex(hot ? 2 : 0)
                                .accessibilityLabel("Next slot \(TodayFormat.time(slot))")
                        }
                        ForEach(timed.compactMap { PlanMath.id($0) }, id: \.self) { id in
                            if let block = timed.first(where: { PlanMath.id($0) == id }) {
                                blockView(block, editable: editable)
                            }
                        }
                    }
                    .padding(.leading, 36)
                    if forToday {
                        HStack(spacing: 0) {
                            Circle().fill(Palette.ember).frame(width: 10, height: 10)
                            Rectangle().fill(Palette.ember).frame(height: 2)
                        }
                        .padding(.leading, 26).offset(y: y(NativeLog.appMinutes) + 3)
                        .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .frame(height: y(lastHour * 60) + 20, alignment: .top)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { timelineFrame = $0 }
                .padding(.horizontal, 10).padding(.bottom, 10)
                .coordinateSpace(name: "plan")
            }
            .contentMargins(.top, 10, for: .scrollContent)
            .scrollIndicators(.hidden)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if editable { planFrame = $0 } }
            .background(Color(hex: "#212125"), in: RoundedRectangle(cornerRadius: 14))
            .onAppear {
                let first = timed.compactMap(PlanMath.start).min().map { $0 / 60 } ?? firstHour
                proxy.scrollTo(max(firstHour, first), anchor: .top)
            }
        }
    }

    private func fill(_ block: [String: Any]) -> Color {
        if PlanMath.isFixed(block) { return .clear }
        if block["done"] as? Bool == true { return Palette.doneFillDark }
        if block["hero"] as? Bool == true { return TodayPalette.green }
        return Palette.task(block["pillar"] as? String)
    }

    @ViewBuilder
    private func blockView(_ block: [String: Any], editable: Bool) -> some View {
        let id = PlanMath.id(block) ?? ""
        let pinned = PlanMath.isPinned(block)
        let start = dragging?.id == id ? dragging!.start : PlanMath.start(block) ?? 0
        let length = resizing?.id == id ? resizing!.length : PlanMath.length(block)
        let lifted = dragging?.id == id || resizing?.id == id
        let done = block["done"] as? Bool == true
        let ink: Color = pinned ? Color(hex: "#B9B3AA") : done ? Palette.doneInkDark
            : block["hero"] as? Bool == true ? .white : Palette.taskInk(block["pillar"] as? String)
        let height = max(14, y(start + length) - y(start) - 2)
        let name = block["name"] as? String ?? "Block"
        HStack(alignment: length < 30 ? .center : .top, spacing: 6) {
            if done { Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).accessibilityHidden(true) }
            Text(name).font(.paper13()).lineLimit(1).minimumScaleFactor(0.4)
            if block["carried"] as? Bool == true {
                Text("· carried").font(.paper13()).opacity(0.7).lineLimit(1).minimumScaleFactor(0.4).layoutPriority(-1)
            }
            if lifted {
                Text(TodayFormat.time(start)).font(.paper13(500)).opacity(0.85)
                    .lineLimit(1).minimumScaleFactor(0.4)
            }
            Spacer(minLength: 0)
            if editable && !pinned {
                Button { change { PlanMath.stretchToNext(&$0, id: id) } } label: {
                    Text(TodayFormat.length(length)).font(.paper13(500)).opacity(0.85)
                        .lineLimit(1).minimumScaleFactor(0.4).fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(TodayFormat.length(length)). Stretch to the next block")
            } else {
                Text(TodayFormat.length(length)).font(.paper13(500)).opacity(0.85)
                    .lineLimit(1).minimumScaleFactor(0.4).padding(.trailing, 6)
            }
        }
        .foregroundStyle(ink)
        .padding(.leading, 8).padding(.trailing, 2).padding(.vertical, length < 30 ? 0 : 4)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: height, alignment: .topLeading)
        .background(fill(block), in: RoundedRectangle(cornerRadius: 8))
        .overlay { if PlanMath.isFixed(block) { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: "#5A5A60"), lineWidth: 1.5) } }
        .overlay(alignment: .bottom) {
            if editable && !pinned { resizeHandle(id: id, length: PlanMath.length(block)) }
        }
        .scaleEffect(lifted ? 1.02 : 1)
        .shadow(color: .black.opacity(lifted ? 0.4 : 0), radius: 8, y: 4)
        .zIndex(lifted ? 1 : 0)
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onTapGesture {
            guard editable, !pinned else { return }
            editing = AgendaBlock(block)
        }
        .gesture(editable && !pinned ? moveGesture(id: id, block: block) : nil)
        .offset(y: y(start) + 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name), \(TodayFormat.time(start)), \(TodayFormat.length(length))\(block["carried"] as? Bool == true ? ", carried over" : "")\(pinned ? ", fixed" : "")")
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
            header("Quest", label: TodayFormat.headDate(day), back: { stage = 0 }, action: nil) {}
            ScrollView {
                VStack(spacing: 8) {
                    if let quest { questRow(quest.name, fill: .white, selected: true) { stage = 2 } }
                    ForEach(questOptions.filter { $0.name != quest?.name }, id: \.name) { option in
                        questRow(option.name, fill: Palette.pillar("soul")) { quest = (option.name, option.trait, 15); stage = 2 }
                            .accessibilityHint(option.trait)
                    }
                    PFlow(spacing: 7) {
                        dashed("+ Your own quest") { ownQuest = true }
                        dashed("No quest") { quest = nil; stage = 2 }
                    }
                    .padding(.top, 4)
                }
            }
            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
        }
    }

    private func questRow(_ name: String, fill: Color, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(name).font(.paper15()).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)) }
            }
            .foregroundStyle(Palette.ink).padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Stage 3: review

    private var review: some View {
        VStack(alignment: .leading, spacing: 10) {
            header("Your plan", label: TodayFormat.headDate(day), back: { stage = 1 }, action: "Lock it in") { save() }
            timeline(editable: false)
            if !bumped.isEmpty {
                Text("\(bumped.count) moved to \(TodayFormat.headDate(dayAfter))")
                    .font(.paper13(500)).foregroundStyle(TodayPalette.pastText)
            }
            if let quest {
                Button { stage = 1 } label: {
                    Text("Quest · " + quest.name).font(.paper13()).foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 13).padding(.vertical, 8).frame(minHeight: 34)
                        .background(Palette.pillar("soul"), in: RoundedRectangle(cornerRadius: 17))
                }.buttonStyle(.plain).padding(.leading, 4).padding(.bottom, 12)
            }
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
