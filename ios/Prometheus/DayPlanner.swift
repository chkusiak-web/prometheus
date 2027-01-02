import SwiftUI

/// The planner: one day on a line, with the waiting tasks in a row under it. Tap a task to put it in
/// the next free slot, or drag it to a time. Drag a task to move it (off the line to take it off),
/// drag its grip to change how long. Tasks may share a time: they sit side by side.
struct DayPlanner: View {
    let log: NativeLog
    @Binding var day: String
    /// Step 3 of Close the day: tomorrow only.
    let closing: Bool
    @Binding var toast: JournalToast?
    /// A minute to scroll to: what was just added or edited.
    @Binding var show: Int?
    /// Saves a change and shows a message with Undo.
    let change: (_ text: String, _ edit: (inout [String: Any]) -> Void) -> Void
    let say: (String) -> Void
    let edit: ([String: Any]) -> Void
    let add: () -> Void
    let close: () -> Void
    let done: () -> Void

    private struct Moving {
        enum Kind { case tile, block, length }
        let id: String
        let name: String
        let kind: Kind
        let from: (start: Int, length: Int)
        var start: Int
        var length: Int
        /// Over the line, rather than the row under it.
        var over: Bool
        /// Where the finger is, and how far down the task it holds it. Both in global points.
        var finger: CGPoint?
        var grip: CGFloat?
    }

    @State private var moving: Moving?
    /// The task just held: letting go of it also ends a tap, which must not open it.
    @State private var held: String?
    @State private var line: CGRect = .zero
    @State private var window: CGRect = .zero
    @State private var page: CGRect = .zero
    /// Held near the top or bottom edge, the day scrolls: -1 up, 1 down.
    @State private var drift = 0
    @State private var steps = 0
    @State private var lifts = 0

    private static let scale: CGFloat = 1.6
    private static let top: CGFloat = 14
    private static let left: CGFloat = 84

    private var today: String { BodyDate.today }
    private var now: Int { NativeLog.appMinutes }
    private var isToday: Bool { day == today }

    // MARK: The day

    /// On the line: everything timed that isn't done, and on today isn't over.
    private var blocks: [[String: Any]] {
        let now = now
        return DayPlan.blocks(log.root, day).filter { block in
            guard !DayPlan.isDone(block), let end = PlanMath.end(block) else { return false }
            return !isToday || end > now
        }
    }
    private var waiting: [DayPlan.Waiting] { DayPlan.waiting(log.root, planning: day, today: today, now: now) }
    /// The line starts at 7 tomorrow, or now today. Anything earlier pulls it up.
    private var first: Int {
        let usual = isToday ? PlanMath.planStart(now: now) : 7 * 60
        return min(usual, blocks.compactMap(PlanMath.start).map { $0 / 15 * 15 }.min() ?? usual)
    }
    private var limit: Int { DayPlan.windDown(log.root) }
    private var last: Int { max(limit + 60, blocks.compactMap(PlanMath.end).max() ?? 0) }
    private func y(_ minute: Int) -> CGFloat { Self.top + CGFloat(minute - first) * Self.scale }
    private func slot(_ length: Int) -> Int? {
        DayPlan.freeSlot(in: blocks, length: length, from: isToday ? now : DayPlan.morning, limit: limit)
    }

    var body: some View {
        let waiting = waiting
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.horizontal, Journal.margin).padding(.top, 5)
            timeline(next: moving == nil ? waiting.first.flatMap { item in slot(item.minutes).map { ($0, min(30, item.minutes)) } } : nil)
                .padding(.top, 10)
            tray(waiting).padding(.top, 14)
            bottom.padding(.horizontal, Journal.margin).padding(.top, 10).padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { page = $0 }
        .overlay(alignment: .topLeading) { flying }
        .background(Journal.ink.ignoresSafeArea())
        .sensoryFeedback(.selection, trigger: steps)
        .sensoryFeedback(.impact(weight: .medium), trigger: lifts)
    }

    private var header: some View {
        JournalHeader(toast: $toast) {
            if closing {
                JournalPageTitle(text: "Tomorrow")
            } else {
                HStack(spacing: 20) {
                    dayWord("Today", today)
                    dayWord("Tomorrow", BodyDate.add(today, days: 1))
                }
            }
        } buttons: {
            JournalRound(label: "Close planner", icon: .symbol("plus"), turned: true, action: close)
        }
    }

    private func dayWord(_ name: String, _ key: String) -> some View {
        Button { day = key } label: {
            Text(name.uppercased()).font(.journal28(900)).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(day == key ? Journal.bone : Journal.text)
                .frame(height: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(day == key ? .isSelected : [])
    }

    // MARK: The line

    private func timeline(next: (start: Int, length: Int)?) -> some View {
        let blocks = blocks, first = first, last = last
        let lanes = DayPlan.lanes(blocks.filter { PlanMath.id($0) != moving?.id || moving?.kind == .length })
        return ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                GeometryReader { space in
                    let width = space.size.width - Self.left - Journal.margin
                    ZStack(alignment: .topLeading) {
                        ForEach(Array(stride(from: (first + 59) / 60 * 60, to: last, by: 60)), id: \.self) { hour in
                            hourLine(hour).offset(y: y(hour))
                        }
                        // The words make way for a task that already runs this late.
                        let windDown = max(limit, first)
                        Text(PlanMath.fits(windDown, 30, in: blocks) ? "Wind down" : "").font(.journal15()).foregroundStyle(Journal.muted)
                            .padding(.horizontal, 14).padding(.vertical, 11)
                            .frame(width: width, height: max(0, y(last) - y(windDown)), alignment: .topLeading)
                            .background(Journal.fill, in: RoundedRectangle(cornerRadius: 10))
                            .offset(x: Self.left, y: y(windDown))
                        if let next {
                            Text("Tap a task to put it here").font(.journal15()).foregroundStyle(Journal.text).lineLimit(1)
                                .padding(.horizontal, 12)
                                .frame(width: width, height: CGFloat(next.length) * Self.scale - 2, alignment: .leading)
                                .background(Journal.ink, in: RoundedRectangle(cornerRadius: 10))
                                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Journal.dark, style: StrokeStyle(lineWidth: 2, dash: [6, 5])) }
                                .offset(x: Self.left, y: y(next.start))
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                        ForEach(blocks.compactMap(Item.init)) { item in
                            place(item, lane: lanes[item.id], width: width)
                        }
                        if let moving, moving.kind == .tile, moving.over {
                            face(name: moving.name, start: moving.start, length: moving.length, fill: .white, shared: 1, time: Journal.clock(moving.start))
                                .frame(width: width - 24, height: CGFloat(moving.length) * Self.scale - 2)
                                .compositingGroup().shadow(color: .black.opacity(0.5), radius: 9, y: 6)
                                .offset(x: Self.left + 24, y: y(moving.start)).zIndex(5).allowsHitTesting(false)
                        }
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { line = $0; track() }
                }
                .frame(height: y(last))
                // One marker per quarter hour, for scrolling to a time.
                .background(alignment: .top) {
                    VStack(spacing: 0) {
                        ForEach(Array(stride(from: first, to: last, by: 15)), id: \.self) { minute in
                            Color.clear.frame(height: 15 * Self.scale).id(minute)
                        }
                    }
                }
            }
            .scrollDisabled(moving != nil)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { window = $0 }
            .onAppear { scroll(proxy, to: show ?? opening); show = nil }
            .onChange(of: day) { _, _ in scroll(proxy, to: opening) }
            .onChange(of: show) { _, minute in
                guard let minute else { return }
                show = nil
                let at = line.minY + y(minute)
                if at < window.minY + 20 || at > window.maxY - 80 { withAnimation(.smooth) { scroll(proxy, to: minute) } }
            }
            .task(id: drift) {
                while drift != 0, !Task.isCancelled {
                    let seen = first + Int((window.minY - line.minY) / Self.scale)
                    let to = min(last - 15, max(first, PlanMath.snap(seen) + 15 * drift))
                    withAnimation(.linear(duration: 0.1)) { proxy.scrollTo(to, anchor: .top) }
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
        }
    }

    /// Where the day opens: its first task, or its first free slot.
    private var opening: Int { (blocks.compactMap(PlanMath.start) + [slot(30) ?? first]).min() ?? first }

    private func scroll(_ proxy: ScrollViewProxy, to minute: Int) {
        proxy.scrollTo(min(last - 15, max(first, first + (minute - first) / 15 * 15 - 15)), anchor: .top)
    }

    private func hourLine(_ hour: Int) -> some View {
        ZStack(alignment: .leading) {
            Rectangle().fill(Journal.rule).frame(height: 1)
            Text(TodayFormat.time(hour).lowercased()).font(.journal15()).foregroundStyle(Journal.text)
                .frame(width: 50, alignment: .leading).background(Journal.ink)
        }
        .frame(height: 20).offset(y: -10)
        .padding(.horizontal, Journal.margin)
        .allowsHitTesting(false)
    }

    private struct Item: Identifiable {
        let id: String
        let block: [String: Any]
        let name: String
        let start: Int
        let length: Int
        init?(_ block: [String: Any]) {
            guard let id = PlanMath.id(block), let start = PlanMath.start(block) else { return nil }
            self.id = id; self.block = block; self.start = start
            name = block["name"] as? String ?? "Task"
            length = PlanMath.length(block)
        }
    }

    @ViewBuilder private func place(_ item: Item, lane: DayPlan.Lane?, width: CGFloat) -> some View {
        let mine = moving?.id == item.id ? moving : nil
        let length = mine?.length ?? item.length, start = mine?.start ?? item.start
        let count = CGFloat(lane?.count ?? 1)
        // Being moved: a little narrower than the line, over the others.
        let loose = mine != nil && mine?.kind == .block
        let wide = loose ? width - 24 : (width - 2 * (count - 1)) / count
        let x = loose ? 24 : CGFloat(lane?.index ?? 0) * (wide + 2)
        let size = CGFloat(length) * Self.scale - 2
        if PlanMath.isFixed(item.block) {
            face(name: item.name, start: start, length: length, fill: nil, shared: Int(count), time: count > 1 ? "" : Journal.clock(start))
                .frame(width: wide, height: size)
                .contentShape(Rectangle()).onTapGesture { edit(item.block) }
                .offset(x: Self.left + x, y: y(start))
                .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
                .accessibilityLabel("\(item.name), from your calendar, \(Journal.clock(start)), \(Journal.length(length))")
        } else {
            face(name: item.name, start: start, length: length,
                 fill: mine != nil ? .white : Journal.block(item.block["pillar"] as? String), shared: Int(count),
                 time: mine?.kind == .length ? Journal.length(length) : count > 1 && !loose ? "" : Journal.clock(start))
                .frame(width: wide, height: size)
                .contentShape(Rectangle())
                .onTapGesture { if held != item.id { edit(item.block) } }
                .modifier(HoldToDrag(began: { lift(.block, item.id, item.name, start: item.start, length: item.length) },
                                     changed: { shift, point in drag(by: shift, to: point) },
                                     ended: { shift, _ in drop(cancelled: shift == nil) }))
                .overlay(alignment: .bottom) { if length >= 30 { grip(item) } }
                .compositingGroup().shadow(color: .black.opacity(mine?.over == true ? 0.5 : 0), radius: 9, y: 6)
                .opacity(mine?.over == false ? 0.25 : 1)
                .offset(x: Self.left + x, y: y(start))
                .zIndex(mine != nil ? 5 : 1)
                .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
                .accessibilityLabel("\(item.name), \(Journal.clock(start)), \(Journal.length(length))")
                .accessibilityHint("Opens it to edit")
                .accessibilityActions {
                    Button("15 minutes later") { move(item, to: item.start + 15) }
                    Button("15 minutes earlier") { move(item, to: item.start - 15) }
                    Button("Take off the day") { takeOff(item.id) }
                }
        }
    }

    /// A task on the line: name at the top, its start time beside it while there's room.
    private func face(name: String, start: Int, length: Int, fill: Color?, shared: Int, time: String) -> some View {
        let short = length < 30
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(roomy: name).font(short || shared > 2 ? Font(Journal.uiFont(18, weight: 800, width: 62)) : .journal28()).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
            if !time.isEmpty { Text(time).font(.journal15(600)).lineLimit(1).layoutPriority(1) }
        }
        .foregroundStyle(fill == nil ? Journal.text : Journal.ink)
        .padding(.horizontal, 12).padding(.top, short ? 1 : 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(fill ?? Journal.ink, in: RoundedRectangle(cornerRadius: 10))
        .overlay { if fill == nil { RoundedRectangle(cornerRadius: 10).strokeBorder(Journal.dark, lineWidth: 2) } }
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func grip(_ item: Item) -> some View {
        Capsule().fill(Journal.ink).frame(width: 24, height: 3)
            .frame(width: 80, height: 24).contentShape(Rectangle())
            .offset(y: 7.5)
            .highPriorityGesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        lift(.length, item.id, item.name, start: item.start, length: item.length)
                        guard var next = moving, next.kind == .length else { return }
                        let wanted = PlanMath.dragLength(from: item.length, movedBy: Double(value.translation.height / Self.scale))
                        next.length = max(15, min(wanted, max(limit, item.start + item.length) - item.start))
                        if next.length != moving?.length { moving = next; steps += 1 }
                    }
                    .onEnded { _ in drop(cancelled: false) }
            )
            .accessibilityHidden(true)
    }

    // MARK: Moving

    private func lift(_ kind: Moving.Kind, _ id: String, _ name: String, start: Int, length: Int) {
        guard moving == nil else { return }
        held = id
        lifts += 1
        moving = Moving(id: id, name: name, kind: kind, from: (start, length), start: start, length: length, over: kind != .tile)
    }

    private func drag(by shift: CGSize, to point: CGPoint) {
        guard moving != nil else { return }
        if moving?.grip == nil {
            // A block stays under the finger where it was picked up; a tile hangs just above it.
            moving?.grip = moving?.kind == .block ? point.y - shift.height - line.minY - y(moving?.from.start ?? 0) : 20
        }
        moving?.finger = point
        track()
    }

    /// Where the task under the finger would land, after the finger or the day under it moved.
    private func track() {
        guard var next = moving, next.kind != .length, let finger = next.finger, let grip = next.grip else { return }
        next.over = finger.y < window.maxY
        let minute = first + PlanMath.snap(Double((finger.y - line.minY - Self.top - grip) / Self.scale))
        next.start = max(first, min(max(first, limit - next.length), minute))
        if next.start != moving?.start || next.over != moving?.over { steps += 1 }
        moving = next
        let edge = !next.over ? 0 : finger.y < window.minY + 40 ? -1 : finger.y > window.maxY - 48 ? 1 : 0
        if drift != edge { drift = edge }
    }

    private func drop(cancelled: Bool) {
        drift = 0
        guard let drop = moving else { return }
        moving = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { held = nil }
        guard !cancelled else { return }
        guard drop.over else {
            if drop.kind == .block { takeOff(drop.id) }
            return
        }
        switch drop.kind {
        case .tile:
            put(drop.id, at: drop.start, length: drop.length)
        case .block where drop.start != drop.from.start:
            set(drop.id, start: drop.start, length: drop.length, text: "Moved to " + Journal.clock(drop.start))
        case .length where drop.length != drop.from.length:
            set(drop.id, start: drop.start, length: drop.length, text: "Now " + Journal.length(drop.length))
        default: break
        }
    }

    private func overlap(_ id: String, _ start: Int, _ length: Int) -> String? {
        let names = DayPlan.sharing(start, length, in: blocks, except: id)
        return names.isEmpty ? nil : "Overlaps " + (names.count > 1 ? "\(names.count) tasks" : names[0])
    }

    private func set(_ id: String, start: Int, length: Int, text: String) {
        change(overlap(id, start, length) ?? text) { root in
            guard var block = DayPlan.blocks(root, day).first(where: { PlanMath.id($0) == id }) else { return }
            block["start"] = start
            block["len"] = length
            DayPlan.put(block, on: day, in: &root)
        }
    }

    private func move(_ item: Item, to minute: Int) {
        let start = max(first, min(limit - item.length, minute))
        if start != item.start { set(item.id, start: start, length: item.length, text: "Moved to " + Journal.clock(start)) }
    }

    private func put(_ id: String, at start: Int, length: Int) {
        change(overlap(id, start, length) ?? "Added, " + Journal.clock(start)) { root in
            DayPlan.place(&root, id: id, on: day, today: today, at: start)
        }
    }

    private func takeOff(_ id: String) {
        change("Taken off") { DayPlan.takeOff(&$0, id: id, from: day, today: today) }
    }

    // MARK: The waiting row

    private func tray(_ items: [DayPlan.Waiting]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button(action: add) {
                    Image(systemName: "plus").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 72, height: 96).background(Journal.card, in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(JournalPress()).accessibilityLabel("Write a new task")
                ForEach(items, content: tile)
                if items.isEmpty {
                    Text("Nothing waiting. All placed.").font(.journal15()).foregroundStyle(Journal.text)
                        .padding(.leading, 12)
                }
            }
            .padding(.horizontal, Journal.margin)
        }
        .scrollDisabled(moving != nil)
        .frame(height: 96)
    }

    private func tile(_ item: DayPlan.Waiting) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(item.name).font(.journal15(700)).lineLimit(3).truncationMode(.tail)
            Spacer(minLength: 0)
            HStack {
                PillarShape(item.pillar).fill(Journal.ink).frame(width: 16, height: 16)
                Spacer(minLength: 0)
                Text(item.notDone ? "Not done" : Journal.length(item.minutes)).font(.journal12())
            }
        }
        .foregroundStyle(Journal.ink).padding(12)
        .frame(width: 132, height: 96, alignment: .topLeading)
        .background(Journal.bone, in: RoundedRectangle(cornerRadius: 18))
        .opacity(moving?.id == item.id ? 0.25 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .onTapGesture { if held != item.id { tap(item) } }
        .modifier(LiftToDrag(began: { lift(.tile, item.id, item.name, start: first, length: item.minutes) },
                             changed: { shift, point in drag(by: shift, to: point) },
                             ended: { shift, _ in drop(cancelled: shift == nil) }))
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(item.name), \(Journal.length(item.minutes))" + (item.notDone ? ", not done" : ""))
        .accessibilityHint("Puts it in the next free time")
        .accessibilityAction { tap(item) }
    }

    private func tap(_ item: DayPlan.Waiting) {
        guard let at = slot(item.minutes) else { return say("Day’s full") }
        put(item.id, at: at, length: item.minutes)
        show = at
    }

    /// The tile under the finger on its way up to the line, or a block on its way down.
    @ViewBuilder private var flying: some View {
        if let moving, moving.kind != .length, !moving.over, let finger = moving.finger {
            Text(moving.name).font(.journal15(700)).foregroundStyle(Journal.ink).lineLimit(3)
                .padding(12).frame(width: 132, height: 96, alignment: .topLeading)
                .background(.white, in: RoundedRectangle(cornerRadius: 18))
                .compositingGroup().shadow(color: .black.opacity(0.5), radius: 9, y: 6)
                .offset(x: finger.x - page.minX - 66, y: finger.y - page.minY - 48)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    // MARK: Bottom

    private var bottom: some View {
        let mine = DayPlan.planned(blocks)
        let total = mine.reduce(0) { $0 + PlanMath.length($1) }
        return HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(roomy: mine.count == 1 ? "1 task" : "\(mine.count) tasks").font(.journal28())
                Text(total == 0 ? "Nothing planned yet" : Journal.length(total) + " planned").font(.journal15())
            }
            .foregroundStyle(Journal.text).accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            JournalRound(label: isToday ? "Done planning" : "Next, pick a quest",
                         icon: .symbol(isToday ? "checkmark" : "chevron.right"), size: 72, action: done)
        }
    }
}

/// Tomorrow's soul quest: three suggestions from the traits lived least this week, your own, or none.
struct QuestPicker: View {
    let log: NativeLog
    let day: String
    @Binding var own: Bool
    @Binding var typing: Bool
    /// Nil is no quest.
    let pick: ((name: String, trait: String)?) -> Void
    @State private var options: [(name: String, trait: String)] = []
    @State private var index = 0
    @State private var text = ""

    private static let ownTrait = "Courage"

    var body: some View {
        JournalStack(strips: own ? [] : strips) {
            JournalCard(fill: Journal.soul) {
                VStack(alignment: .leading, spacing: 0) {
                    if own {
                        JournalField(text: $text, prompt: "Your own quest", typing: $typing)
                    } else if options.indices.contains(index) {
                        JournalTitle(text: options[index].name, lines: 6)
                        Spacer(minLength: 0)
                    } else { Spacer(minLength: 0) }
                    HStack {
                        Text(own ? "Soul" : options.indices.contains(index) ? options[index].trait : "").font(.journal15(700))
                        Spacer(minLength: 0)
                        JournalCheck(label: "Pick this quest", enabled: own ? !trimmed.isEmpty : !options.isEmpty) {
                            if own { pick((trimmed, Self.ownTrait)) } else if options.indices.contains(index) { pick(options[index]) }
                        }
                    }
                }
            }
            .id(own ? -1 : index)
            .transition(.deckFront(own ? Deck.Face("own", "Write your own", "")
                                   : options.indices.contains(index) ? Deck.Face(options[index].name, options[index].name, options[index].trait) : nil))
            .zIndex(Deck.level)
        }
        .onAppear { if options.isEmpty { options = suggestions } }
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var strips: [JournalStrip] {
        options.indices.filter { $0 != index }.map { i in
            JournalStrip(id: options[i].name, name: options[i].name, value: options[i].trait) {
                Deck.shuffle()
                withAnimation(.deckAround) { index = i }
            }
        } + [
            JournalStrip(id: "own", name: "Write your own") {
                Deck.shuffle()
                withAnimation(.deckAround) { own = true; typing = true }
            },
            JournalStrip(id: "none", name: "No quest") { pick(nil) }
        ]
    }

    /// The quest already picked for the day, then the longest-not-done quest of each of the weakest traits.
    private var suggestions: [(name: String, trait: String)] {
        var out = DayPlan.blocks(log.root, day).filter(DayPlan.isQuest).prefix(1).map {
            (name: $0["name"] as? String ?? "", trait: $0["trait"] as? String ?? Self.ownTrait)
        }
        var used = Set<String>()
        while out.count < 3, let trait = log.weakestTrait(excluding: used) {
            used.insert(trait)
            if let quest = log.questRotation(trait).first?.text, !out.contains(where: { $0.name == quest }) { out.append((quest, trait)) }
        }
        return out
    }
}

// MARK: Dragging a tile up

/// A waiting task leaves its row when pulled up or down; sideways still scrolls the row.
/// Before iOS 18 it takes a short hold first.
private struct LiftToDrag: ViewModifier {
    let began: () -> Void
    let changed: (CGSize, CGPoint) -> Void
    let ended: (CGSize?, CGPoint?) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(PullRecognizer(began: began, changed: changed, ended: ended))
        } else {
            content.modifier(HoldToDrag(began: began, changed: changed, ended: ended))
        }
    }
}

@available(iOS 18.0, *)
private struct PullRecognizer: UIGestureRecognizerRepresentable {
    let began: () -> Void
    let changed: (CGSize, CGPoint) -> Void
    let ended: (CGSize?, CGPoint?) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: nil)
            return abs(speed.y) > abs(speed.x)
        }

        /// The row waits to see which way the finger goes.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let point = recognizer.location(in: nil), moved = recognizer.translation(in: nil)
        let shift = CGSize(width: moved.x, height: moved.y)
        switch recognizer.state {
        case .began: began(); changed(shift, point)
        case .changed: changed(shift, point)
        case .ended: ended(shift, point)
        case .cancelled, .failed: ended(nil, nil)
        default: break
        }
    }
}
