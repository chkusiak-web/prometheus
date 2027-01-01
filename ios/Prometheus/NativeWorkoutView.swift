import SwiftUI

// A workout, full screen. The muscle figure is the progress bar: it lights up as sets get done.
// Weight and reps are two tapes you slide, and the rest between sets drains the screen.

struct NativeWorkoutView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let log: NativeLog
    /// The session, template or activity to do. Nil opens the list of workouts.
    let intent: WorkoutIntent?
    /// Goes straight in, without the list.
    let startsNow: Bool
    let close: (JournalToast?) -> Void

    @State private var run: NativeRun?
    /// The sets logged since this opened, so Undo takes back the right one.
    @State private var history: [[Int]] = []
    /// What the tapes show for the set in hand, saved when it's logged.
    @State private var draft = NativeSet(w: 0, r: 10)
    @State private var draftRest = 60
    /// The set the tapes were filled for. They start over on the next one.
    @State private var loaded: [Int] = []
    /// Ending before every set is done.
    @State private var finishing = false
    @State private var choosing: Choosing?
    @State private var discarding = false
    @State private var schedule = false
    @State private var looked = false

    private enum Choosing { case swap, add }

    private let today = BodyDate.today
    private static let orange = Journal.pillar("body")

    init(log: NativeLog, intent: WorkoutIntent? = nil, startsNow: Bool = false, close: @escaping (JournalToast?) -> Void) {
        self.log = log
        self.intent = intent
        self.startsNow = startsNow
        self.close = close
        let saved = log.decode(log.root["run"], as: NativeRun.self)
        _run = State(initialValue: saved?.ex.isEmpty == false ? saved : nil)
    }

    private var prior: [NativeRun] { log.workouts.compactMap { log.decode($0, as: NativeRun.self) } }

    var body: some View {
        ZStack {
            Journal.ink.ignoresSafeArea()
            if let run {
                running(run)
            } else if looked || !startsNow {
                WorkoutList(log: log, today: today, schedule: { schedule = true }, pick: begin) { close(nil) }
            }
        }
        .foregroundStyle(Journal.bone)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .onAppear {
            if run == nil, startsNow, let intent { begin(intent) }
            looked = true
            load()
        }
        .onChange(of: spot) { _, _ in load() }
        .popupSheet(isPresented: $schedule) { TrainingSchedule(log: log, today: today).preferredColorScheme(.light) }
        .confirmationDialog("Discard this workout?", isPresented: $discarding, titleVisibility: .visible) {
            Button("Discard workout", role: .destructive, action: discard)
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: run?.ex.reduce(0) { $0 + $1.sets.filter(\.done).count } ?? 0)
    }

    // MARK: Where it stands

    private func current(_ run: NativeRun) -> Int { min(max(0, run.cur), run.ex.count - 1) }

    /// The set in hand, as a key the tapes reload on.
    private var spot: [Int] {
        guard let run else { return [] }
        let index = current(run)
        return [index, run.ex[index].sets.firstIndex { !$0.done } ?? -1, run.ex.count, run.ex[index].name.hashValue]
    }

    private func load() {
        guard let run else { return }
        let exercise = run.ex[current(run)]
        guard let set = exercise.sets.first(where: { !$0.done }) else { return }
        draft = set
        draftRest = exercise.restSeconds ?? 0
        loaded = spot
    }

    private static func kind(_ name: String) -> ExerciseKind { NativeTraining.library[name] ?? ExerciseKind(weighted: true) }

    @ViewBuilder private func running(_ run: NativeRun) -> some View {
        let index = current(run), exercise = run.ex[index], kind = Self.kind(exercise.name)
        if let choosing {
            ExerciseList(swapping: choosing == .swap ? exercise.name : nil, pick: { name in
                if choosing == .swap { swap(name) } else { add(name) }
                withAnimation(.smooth(duration: 0.3)) { self.choosing = nil }
            }, close: { withAnimation(.smooth(duration: 0.3)) { self.choosing = nil } })
        } else if finishing || BodyLogic.nextOpen(run.ex, from: index) == nil {
            done(run).transition(.opacity)
        } else if let end = run.restUntil, end > NativeTraining.now {
            rest(run, until: end).transition(.opacity)
        } else if kind.cardio == .intervals, let start = run.clock, let pending = exercise.sets.firstIndex(where: { !$0.done }) {
            intervals(run, from: pending, start: start).transition(.opacity)
        } else {
            lifting(run, index: index, kind: kind).transition(.opacity)
        }
    }

    // MARK: Doing a set

    private func lifting(_ run: NativeRun, index: Int, kind: ExerciseKind) -> some View {
        let exercise = run.ex[index], pending = exercise.sets.firstIndex { !$0.done }
        let muscle = NativeTraining.muscles[exercise.name]?.first
        return VStack(spacing: 0) {
            ZStack(alignment: .top) {
                CloseUp(muscle: muscle, tints: tints(run, current: index)).padding(.top, 80)
                    .accessibilityHidden(true)
                HStack(alignment: .top, spacing: 10) {
                    JournalTitle(text: exercise.name, lines: 2, color: Journal.text).padding(.top, 4)
                        .accessibilityAddTraits(.isHeader)
                    options(run, exercise: exercise)
                    JournalRound(label: "Close", icon: .symbol("plus"), turned: true) { close(nil) }
                }
                .padding(.horizontal, Journal.margin)
            }
            .frame(maxHeight: .infinity)
            tapes(kind).id(loaded)
            SetBars(exercises: run.ex, current: index) { go(to: $0) }.padding(.horizontal, Journal.margin)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    if kind.cardio != nil, kind.cardio != .intervals, let start = run.clock {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let left = draft.r * 60 - Int(context.date.timeIntervalSince1970 - start / 1000)
                            Text(roomy: Self.clock(abs(left)) + (left >= 0 ? " left" : " over")).monospacedDigit()
                                .foregroundStyle(left >= 0 ? Journal.text : Self.orange)
                                .sensoryFeedback(.success, trigger: left <= 0)
                        }
                    } else {
                        Text(roomy: "\(Self.word(kind)) \((pending ?? 0) + 1) of \(exercise.sets.count)")
                    }
                    if let note = note(exercise, kind: kind) { Text(note).font(.journal15()) }
                }
                .font(.journal28()).foregroundStyle(Journal.text).lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                if let pending { buttons(run, index: index, set: pending, kind: kind) }
            }
            .frame(height: 88).padding(.horizontal, Journal.margin)
        }
        .padding(.top, 5).padding(.bottom, 24)
    }

    @ViewBuilder private func buttons(_ run: NativeRun, index: Int, set: Int, kind: ExerciseKind) -> some View {
        if kind.cardio == .intervals {
            JournalRound(label: set == 0 ? "Start intervals" : "Carry on", icon: .symbol("play.fill"), size: 72, fill: Self.orange, ink: .white) { startClock(index, set) }
        } else {
            if kind.cardio != nil, run.clock == nil {
                JournalRound(label: "Start a timer", icon: .symbol("timer"), size: 72, fill: Journal.fill, ink: .white) { startClock(index, set) }
            }
            JournalRound(label: "Log this \(Self.word(kind).lowercased())", icon: .symbol("checkmark"), size: 72, fill: Self.orange, ink: .white) { logSet(index, set) }
        }
    }

    /// Everything that isn't part of a normal set.
    private func options(_ run: NativeRun, exercise: NativeExercise) -> some View {
        let word = Self.word(Self.kind(exercise.name)).lowercased()
        return Menu {
            Button("Swap exercise", systemImage: "arrow.left.arrow.right") { withAnimation(.smooth(duration: 0.3)) { choosing = .swap } }
            Button("Add a \(word)", systemImage: "plus") { addSet() }
            Button("Add an exercise", systemImage: "dumbbell") { withAnimation(.smooth(duration: 0.3)) { choosing = .add } }
            Divider()
            if run.ex.contains(where: { $0.sets.contains { $0.done && $0.r > 0 } }) {
                Button("Finish now", systemImage: "checkmark") { withAnimation(.smooth(duration: 0.3)) { finishing = true } }
            }
            Button("Discard workout", systemImage: "trash", role: .destructive) { discarding = true }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 19, weight: .bold)).foregroundStyle(.white)
                .frame(width: 48, height: 48).background(Journal.fill, in: Circle()).contentShape(Circle())
        }
        .accessibilityLabel("More")
    }

    @ViewBuilder private func tapes(_ kind: ExerciseKind) -> some View {
        VStack(spacing: 8) {
            if let cardio = kind.cardio {
                ForEach(cardio.fields, id: \.self) { field in
                    JournalTape(label: field.label, values: field.values, value: field == .rest ? Binding(
                        get: { Double(draftRest) }, set: { draftRest = Int($0) }) : field.binding($draft), width: cardio == .intervals ? 145 : 130) {
                        field.words($0)
                    }
                    .frame(height: cardio.fields.count > 2 ? 54 : 72)
                }
            } else {
                if kind.weighted {
                    JournalTape(label: "Weight", values: Array(stride(from: 0, through: 600, by: 5)), value: $draft.w) { $0.formatted() + " lb" }
                        .frame(height: 72)
                }
                JournalTape(label: kind.timed ? "Seconds" : kind.distance ? "Meters" : "Reps",
                            values: Array(stride(from: 1, through: kind.timed || kind.distance ? 600 : 100, by: 1)),
                            value: Binding(get: { Double(draft.r) }, set: { draft.r = Int($0) })) {
                    "\(Int($0)) " + (kind.unit == "reps" && $0 == 1 ? "rep" : kind.unit)
                }
                .frame(height: 72)
            }
        }
        .padding(.vertical, 2)
    }

    /// "Each side. Last time 15 lb × 12"
    private func note(_ exercise: NativeExercise, kind: ExerciseKind) -> String? {
        let last = prior.reversed().compactMap { record in
            record.ex.first { $0.name == exercise.name && ($0.cardio == true) == (kind.cardio != nil) }
        }.first { $0.sets.contains(where: \.done) }
        let before = last.flatMap { item in item.sets.last(where: \.done).map { set -> String in
            if let cardio = kind.cardio { return Cardio.label(set, kind: cardio, rest: item.restSeconds ?? 0).replacingOccurrences(of: " · ", with: ", ") }
            return kind.weighted ? "\(set.w.formatted()) lb × \(set.r)" : "\(set.r) \(kind.unit)"
        } }
        let parts = [exercise.perSide == true ? "Each side" : nil, before.map { "Last time " + $0 }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ". ")
    }

    private func tints(_ run: NativeRun, current: Int?) -> [String: Color] {
        BodyLogic.heat(run.ex, current: current) { NativeTraining.muscles[$0] ?? [] }.mapValues { heat in
            let mix = { (from: Double, to: Double) in (from + (to - from) * heat) / 255 }
            return Color(red: mix(58, 255), green: mix(54, 90), blue: mix(49, 31))
        }
    }

    private static func word(_ kind: ExerciseKind) -> String {
        kind.cardio == .intervals ? "Round" : kind.cardio != nil ? "Split" : "Set"
    }

    private static func clock(_ seconds: Int) -> String { "\(seconds / 60):" + String(format: "%02d", seconds % 60) }

    // MARK: Resting

    private func rest(_ run: NativeRun, until end: Double) -> some View {
        let index = current(run), exercise = run.ex[index], kind = Self.kind(exercise.name)
        let full = max(1, Double(exercise.restSeconds ?? 60))
        let set = (exercise.sets.firstIndex { !$0.done } ?? 0) + 1
        return TimelineView(.animation(minimumInterval: reduceMotion ? 1 : nil)) { context in
            let left = max(0, end / 1000 - context.date.timeIntervalSince1970)
            Drain(title: "Rest", fill: Self.orange, level: min(1, left / full), clock: Self.clock(Int(left.rounded(.up))),
                  note: "Next: \(exercise.name.lowercased()), \(Self.word(kind).lowercased()) \(set) of \(exercise.sets.count)",
                  close: { close(nil) }) {
                JournalPill(text: "+30 sec") { change { $0.restUntil = end + 30_000 } }
                JournalPill(text: "Undo set", action: undoSet)
                Spacer(minLength: 0)
                JournalRound(label: "Skip rest", icon: .symbol("chevron.right"), size: 72) { skipRest() }
            }
            .onChange(of: left <= 0) { _, over in if over { skipRest() } }
        }
        .sensoryFeedback(.success, trigger: run.restUntil == nil)
        .onDisappear { if run.restUntil != nil, end <= NativeTraining.now { UINotificationFeedbackGenerator().notificationOccurred(.success) } }
    }

    private func skipRest() {
        guard run?.restUntil != nil else { return }
        withAnimation(.smooth(duration: 0.3)) { change { $0.restUntil = nil } }
    }

    private func intervals(_ run: NativeRun, from pending: Int, start: Double) -> some View {
        let index = current(run), item = run.ex[index], rounds = item.sets.count - pending
        let work = item.sets[pending].r, rest = item.restSeconds ?? 0
        return TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : nil)) { context in
            let elapsed = context.date.timeIntervalSince1970 - start / 1000
            let state = Cardio.interval(elapsed: elapsed, work: work, rest: rest, rounds: rounds)
            let within = max(0, elapsed).truncatingRemainder(dividingBy: Double(max(1, work + rest)))
            let level = state.working ? 1 - within / Double(max(1, work)) : 1 - (within - Double(work)) / Double(max(1, rest))
            Drain(title: state.working ? "Work" : "Rest", fill: state.working ? Self.orange : Journal.fill, level: min(1, max(0, level)),
                  clock: Self.clock(state.left), note: "Round \(min(item.sets.count, pending + state.done + (state.working ? 1 : 0))) of \(item.sets.count)",
                  close: { close(nil) }) {
                Spacer(minLength: 0)
                JournalRound(label: "Stop", icon: .symbol("stop.fill"), size: 72) { endIntervals(index, from: pending, done: state.done) }
            }
            .sensoryFeedback(.impact(weight: .heavy), trigger: state.phase)
            .onChange(of: state.finished, initial: true) { _, over in
                if over { endIntervals(index, from: pending, done: state.done) }
            }
        }
    }

    // MARK: Done

    private func done(_ run: NativeRun) -> some View {
        let over = BodyLogic.nextOpen(run.ex, from: 0) == nil
        let tints = tints(run, current: nil)
        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                JournalPageTitle(text: "Workout done").frame(height: 48)
                Spacer(minLength: 0)
                JournalRound(label: "Close", icon: .symbol("plus"), turned: true) { close(nil) }
            }
            .padding(.horizontal, Journal.margin)
            HStack(spacing: 0) {
                ForEach([false, true], id: \.self) { back in
                    BodyFigure(back: back, base: CloseUp.base, muscle: CloseUp.muscle, tints: tints).frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: 440).padding(.top, 14).frame(maxHeight: .infinity)
            .accessibilityHidden(true)
            VStack(spacing: 0) {
                ForEach(totals(run), id: \.0) { name, value in
                    HStack {
                        Text(name).font(.journal15()).foregroundStyle(Journal.text)
                        Spacer()
                        Text(roomy: value).font(.journal28()).foregroundStyle(Journal.text).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(height: 58).accessibilityElement(children: .combine)
                    .overlay(alignment: .bottom) { Rectangle().fill(Journal.rule).frame(height: 1) }
                }
            }
            .padding(.horizontal, Journal.margin)
            HStack {
                if over { JournalPill(text: "Undo set", action: undoSet) } else {
                    JournalPill(text: "Keep going") { withAnimation(.smooth(duration: 0.3)) { finishing = false } }
                }
                Spacer()
                JournalRound(label: "Finish workout", icon: .symbol("checkmark"), size: 72, fill: Self.orange, ink: .white) { finish(run) }
            }
            .frame(height: 88).padding(.horizontal, Journal.margin).padding(.top, 16)
        }
        .padding(.top, 5).padding(.bottom, 24)
    }

    /// Sets, time and weight for lifting; minutes and distance for cardio; and any record.
    private func totals(_ run: NativeRun) -> [(String, String)] {
        var sets = 0, lifted = 0.0, minutes = 0.0
        var distance: [String: Double] = [:]
        for exercise in run.ex {
            let kind = Self.kind(exercise.name), done = exercise.sets.filter { $0.done && $0.r > 0 }
            if let cardio = kind.cardio, exercise.cardio == true {
                minutes += Cardio.minutes(exercise, kind: cardio)
                if let field = cardio.fields.first(where: { [.miles, .meters, .yards].contains($0) }) {
                    distance[field.unit, default: 0] += done.reduce(0) { $0 + ($1.d ?? 0) }
                }
            } else {
                sets += done.count
                if kind.weighted { lifted += done.reduce(0) { $0 + $1.w * Double($1.r) } }
            }
        }
        let whole = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0))
        let time = max(1, Int(((run.endedAt ?? NativeTraining.now) - run.startedAt) / 60_000))
        var rows: [(String, String)] = []
        if sets > 0 { rows.append(("Sets", "\(sets)")) }
        rows.append(("Time", Journal.length(time)))
        if lifted > 0 { rows.append(("Lifted", lifted.formatted(whole) + " lb")) }
        if minutes > 0, sets > 0 || distance.isEmpty { rows.append(("Cardio", minutes.formatted(whole) + " min")) }
        if distance.count == 1, let (unit, total) = distance.first, total > 0 {
            rows.append(("Distance", total.formatted(.number.precision(.fractionLength(0...1))) + " " + unit))
        }
        let best = records(run)
        if let first = best.first { rows.append((best.count == 1 ? "New best" : "New bests", best.count == 1 ? "\(first.0), \(first.1.formatted()) lb" : "\(best.count)")) }
        return rows
    }

    private func records(_ run: NativeRun) -> [(String, Double)] {
        let earlier = prior.filter { $0.id != run.id }
        return run.ex.compactMap { exercise in
            guard Self.kind(exercise.name).weighted, let best = exercise.sets.filter({ $0.done && $0.r > 0 }).map(\.w).max(), best > 0,
                  let before = earlier.flatMap({ $0.ex.filter { $0.name == exercise.name }.flatMap(\.sets) }).filter(\.done).map(\.w).max(), best > before
            else { return nil }
            return (exercise.name, best)
        }
    }

    // MARK: Changing it

    private func persist(_ workout: NativeRun) {
        if log.update({ root in
            root["run"] = try NativeTraining.encode(workout)
            if workout.bodySession != nil && root["bodyWeek"] == nil { root["bodyWeek"] = NativeTraining.dates(in: root, today: today) }
        }) { run = workout }
    }

    private func change(_ edit: (inout NativeRun) -> Void) {
        guard var next = run else { return }
        edit(&next)
        persist(next)
    }

    private func begin(_ intent: WorkoutIntent) {
        guard run == nil else { return }
        let prior = prior
        var name = "", lifts: [LiftPrescription] = [], index: Int?
        if let session = intent.session, let day = NativeTraining.session(session) {
            // Doing a session again doesn't tick its day twice.
            index = prior.contains { $0.bodySession == session && $0.endedAt != nil } ? nil : session
            name = day.name
            if case .lift(_, let list) = day { lifts = list } else {
                let last = prior.reversed().lazy.flatMap(\.ex).first { $0.name == "Walk" && $0.cardio == true }
                let walk = NativeExercise(name: "Walk", sets: [NativeSet(w: 0, r: 30, d: last?.sets.last(where: \.done)?.d ?? 1.5)], restSeconds: 0, cardio: true)
                start("Easy walk", [walk], index: index, block: intent.blockId)
                return
            }
        } else if let template = intent.template {
            (name, lifts) = NativeTraining.templates[template]
        } else if let cardio = intent.cardio {
            (name, lifts) = (cardio, [LiftPrescription(cardio, 1, 1, 1)])
        }
        guard !lifts.isEmpty else { return }
        start(name, lifts.map { NativeTraining.exercise($0, prior: prior) }, index: index, block: intent.blockId)
    }

    private func start(_ name: String, _ exercises: [NativeExercise], index: Int?, block: String) {
        persist(NativeRun(id: UUID().uuidString, name: name, day: today, startedAt: NativeTraining.now, ex: exercises, cur: 0,
                          bodySession: index, blockId: block.isEmpty ? self.intent?.blockId.nonEmpty : block))
        load()
    }

    private func go(to index: Int) {
        withAnimation(.smooth(duration: 0.3)) { change { $0.cur = index; $0.restUntil = nil; $0.clock = nil } }
    }

    private func logSet(_ index: Int, _ set: Int) {
        history.append([index, set])
        withAnimation(.smooth(duration: 0.3)) {
            change { next in
                var finished = draft
                finished.done = true
                next.ex[index].sets[set] = finished
                next.clock = nil
                next.restUntil = nil
                let cardio = next.ex[index].cardio == true
                if !cardio {
                    for later in next.ex[index].sets.indices where later > set && !next.ex[index].sets[later].done {
                        next.ex[index].sets[later].w = finished.w
                        next.ex[index].sets[later].r = finished.r
                    }
                }
                guard let open = BodyLogic.nextOpen(next.ex, from: index) else { return }
                // Splits keep going; a set is followed by its rest.
                let rest = cardio ? 0 : next.ex[index].restSeconds ?? 60
                next.cur = open
                if rest > 0 { next.restUntil = NativeTraining.now + Double(rest) * 1000 }
            }
        }
    }

    private func undoSet() {
        guard let run else { return }
        var last = history.popLast()
        if last == nil || !(run.ex.indices.contains(last![0]) && run.ex[last![0]].sets.indices.contains(last![1]) && run.ex[last![0]].sets[last![1]].done) {
            // Opened again since: the last one done in the exercise you're on, else the last of all.
            let order = [current(run)] + run.ex.indices.reversed()
            last = order.lazy.compactMap { index in run.ex[index].sets.lastIndex(where: \.done).map { [index, $0] } }.first
        }
        guard let last else { return }
        withAnimation(.smooth(duration: 0.3)) {
            finishing = false
            change { $0.ex[last[0]].sets[last[1]].done = false; $0.cur = last[0]; $0.restUntil = nil; $0.clock = nil }
        }
    }

    private func addSet() {
        change { next in
            let index = current(next)
            var copy = next.ex[index].sets.last ?? NativeSet(w: 0, r: 10)
            copy.done = false
            next.ex[index].sets.append(copy)
        }
    }

    private func startClock(_ index: Int, _ set: Int) {
        change { next in
            next.ex[index].sets[set] = draft
            if next.ex[index].restSeconds != draftRest, Self.kind(next.ex[index].name).cardio == .intervals {
                next.ex[index].restSeconds = draftRest
            }
            if Self.kind(next.ex[index].name).cardio == .intervals {
                // The work time applies to every round still to go.
                for later in next.ex[index].sets.indices where later > set && !next.ex[index].sets[later].done { next.ex[index].sets[later].r = draft.r }
            }
            next.clock = NativeTraining.now
            next.cur = index
        }
    }

    /// Logs the rounds finished since the clock started, and stops it.
    private func endIntervals(_ index: Int, from pending: Int, done: Int) {
        guard run?.clock != nil else { return }
        withAnimation(.smooth(duration: 0.3)) {
            change { next in
                for set in next.ex[index].sets.indices where set >= pending && set < pending + done { next.ex[index].sets[set].done = true }
                next.clock = nil
                next.cur = BodyLogic.nextOpen(next.ex, from: index) ?? index
            }
        }
    }

    private func prescription(_ name: String, sets: Int) -> LiftPrescription {
        let kind = Self.kind(name)
        return LiftPrescription(name, sets, kind.timed ? 20 : 8, kind.timed ? 30 : 12, timed: kind.timed)
    }

    private func add(_ name: String) {
        let exercise = NativeTraining.exercise(prescription(name, sets: 3), prior: prior)
        finishing = false
        change { $0.ex.append(exercise); $0.cur = $0.ex.count - 1; $0.restUntil = nil; $0.clock = nil }
    }

    private func swap(_ name: String) {
        guard let run else { return }
        let index = current(run), done = run.ex[index].sets.filter(\.done), left = run.ex[index].sets.count - done.count
        guard left > 0 else { return }
        let replacement = NativeTraining.exercise(prescription(name, sets: left), prior: prior)
        change { next in
            if done.isEmpty { next.ex[index] = replacement } else {
                next.ex[index].sets = done
                next.ex.insert(replacement, at: index + 1)
                next.cur = index + 1
            }
            next.restUntil = nil
            next.clock = nil
        }
        history = []
    }

    private func discard() {
        let before = log.root["run"]
        guard log.update({ $0["run"] = NSNull() }) else { return }
        close(JournalToast(text: "Workout discarded") { log.update { $0["run"] = before } })
    }

    private func finish(_ workout: NativeRun) {
        var finished = workout
        finished.endedAt = NativeTraining.now
        finished.restUntil = nil
        finished.clock = nil
        let before = log.root["run"], plan = DayPlan.Snapshot(log.root, days: [finished.day])
        guard log.update({ root in
            var history = root["workouts"] as? [[String: Any]] ?? []
            guard !history.contains(where: { $0["id"] as? String == finished.id }) else { return }
            if let record = try NativeTraining.encode(finished) as? [String: Any] { history.append(record) }
            root["workouts"] = history
            root["run"] = NSNull()
            var blocks = DayPlan.blocks(root, finished.day)
            if let planned = WorkoutBlocks.blockToTick(blocks, run: finished) {
                // The planned block for this workout: tick it where it is, rather than adding another.
                blocks[planned]["done"] = true
                blocks[planned]["doneAt"] = NativeTraining.now
            } else {
                let clock = Calendar.current.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: finished.startedAt / 1000))
                let hour = clock.hour ?? 0
                let length = max(15, Int(((NativeTraining.now - finished.startedAt) / 900_000).rounded()) * 15)
                blocks.append(["id": UUID().uuidString, "name": finished.name, "pillar": "body",
                               "start": (hour < 4 ? hour + 24 : hour) * 60 + (clock.minute ?? 0), "len": length, "done": true, "doneAt": NativeTraining.now])
            }
            DayPlan.setBlocks(&root, finished.day, blocks)
        }) else { return }
        Health.saveWorkout(start: Date(timeIntervalSince1970: finished.startedAt / 1000),
                           end: Date(timeIntervalSince1970: (finished.endedAt ?? NativeTraining.now) / 1000),
                           activity: Cardio.healthActivity(finished.ex) { NativeTraining.library[$0] }, log: log)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        close(JournalToast(text: "Workout saved") {
            log.update { root in
                root["workouts"] = (root["workouts"] as? [[String: Any]] ?? []).filter { $0["id"] as? String != finished.id }
                root["run"] = before
                plan.restore(&root)
            }
        })
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

private extension CardioField {
    var values: [Double] {
        switch self {
        case .minutes: Array(stride(from: 1, through: 300, by: 1))
        case .speed: (5...150).map { Double($0) / 10 }
        case .incline: Array(stride(from: 0, through: 15, by: 0.5))
        case .level: Array(stride(from: 1, through: 30, by: 1))
        case .miles: (0...1000).map { Double($0) / 10 }
        case .meters: Array(stride(from: 0, through: 50_000, by: 100))
        case .yards: Array(stride(from: 0, through: 10_000, by: 25))
        case .work: Array(stride(from: 5, through: 600, by: 5))
        case .rest: Array(stride(from: 0, through: 600, by: 5))
        }
    }

    func binding(_ set: Binding<NativeSet>) -> Binding<Double> {
        Binding(get: { Cardio.value(self, of: set.wrappedValue, rest: 0) }, set: { value in
            switch self {
            case .minutes, .work: set.wrappedValue.r = Int(value)
            case .speed: set.wrappedValue.s = value
            case .incline: set.wrappedValue.i = value
            case .level: set.wrappedValue.l = Int(value)
            case .miles, .meters, .yards: set.wrappedValue.d = value
            case .rest: break
            }
        })
    }

    func words(_ value: Double) -> String {
        switch self {
        case .speed, .miles: value.formatted(.number.precision(.fractionLength(1))) + " " + unit
        case .incline: value.formatted(.number.precision(.fractionLength(0...1))) + "%"
        case .level: "level \(Int(value))"
        default: Int(value).formatted() + " " + unit
        }
    }
}

// MARK: Pieces

/// A white pill with words, for the few buttons an icon can't explain.
struct JournalPill: View {
    let text: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).font(.journal15(700)).foregroundStyle(Journal.ink).lineLimit(1).fixedSize()
                .padding(.horizontal, 20).frame(height: 52).background(.white, in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(JournalPress())
    }
}

/// Values you slide past the middle: the chosen one big, its neighbours faint at either side.
struct JournalTape: View {
    let label: String
    private let values: [Double]
    @Binding var value: Double
    let width: CGFloat
    let words: (Double) -> String
    @State private var spot: Int?

    init(label: String, values: [Double], value: Binding<Double>, width: CGFloat = 130, words: @escaping (Double) -> String) {
        // A value between two steps keeps its own place.
        let now = value.wrappedValue
        let all = values.contains { abs($0 - now) < 0.001 } ? values : (values + [now]).sorted()
        self.label = label
        self.values = all
        self.width = width
        self.words = words
        _value = value
        _spot = State(initialValue: all.firstIndex { abs($0 - now) < 0.001 })
    }

    var body: some View {
        GeometryReader { space in
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) {
                        ForEach(values.indices, id: \.self) { index in
                            let on = index == spot
                            Button { withAnimation(.smooth(duration: 0.25)) { spot = index } } label: {
                                Text(roomy: words(values[index])).font(on ? .journal42 : .journal28(700)).monospacedDigit()
                                    .lineLimit(1).minimumScaleFactor(0.5).opacity(on ? 1 : 0.4)
                                    .frame(width: width, height: space.size.height).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, max(0, (space.size.width - width) / 2), for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $spot, anchor: .center)
                .onAppear { if let spot { reader.scrollTo(spot, anchor: .center) } }
            }
        }
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.16),
                                   .init(color: .black, location: 0.84), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing)
        }
        .onChange(of: spot) { _, now in if let now, values.indices.contains(now), values[now] != value { value = values[now] } }
        .sensoryFeedback(.selection, trigger: spot)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label).accessibilityValue(words(value))
        .accessibilityAdjustableAction { direction in
            let next = (spot ?? 0) + (direction == .increment ? 1 : -1)
            if values.indices.contains(next) { spot = next }
        }
    }
}

/// The figure zoomed in on what the exercise works, turning to the side it's on.
private struct CloseUp: View {
    static let base = Color(hex: "#4A4641")
    static let muscle = Color(hex: "#2C2A27")
    private static let behind: Set<String> = ["Lats", "Upper back", "Lower back", "Traps", "Triceps", "Glutes", "Hamstrings", "Calves"]

    let muscle: String?
    let tints: [String: Color]

    /// How far down the figure the window starts.
    private var start: CGFloat {
        switch muscle {
        case "Abs", "Obliques", "Lower back", "Hip flexors": 0.16
        case "Glutes", "Adductors", "Quads", "Hamstrings": 0.43
        case "Calves", "Shins": 0.68
        default: 0.083
        }
    }

    /// Legs are shown closer, which leaves the hands out.
    private var zoom: CGFloat {
        ["Glutes", "Adductors", "Quads", "Hamstrings", "Calves", "Shins"].contains(muscle ?? "") ? 1.7 : 1
    }

    var body: some View {
        GeometryReader { space in
            let back = Self.behind.contains(muscle ?? "")
            Turning(angle: back ? 180 : 0) {
                BodyFigure(back: false, base: Self.base, muscle: Self.muscle, tints: tints)
            } back: {
                BodyFigure(back: true, base: Self.base, muscle: Self.muscle, tints: tints)
            }
            .frame(width: space.size.width * zoom, height: space.size.width * zoom / BodyFigure.ratio)
            .offset(y: -start * space.size.width * zoom / BodyFigure.ratio)
            .frame(width: space.size.width, height: space.size.height, alignment: .top)
            .clipped()
            .animation(.timingCurve(0.3, 0.7, 0.2, 1, duration: 0.62), value: muscle)
        }
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.09),
                                   .init(color: .black, location: 0.74), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// Every set of the workout as a bar, grouped by exercise. Tap a group to do it now.
private struct SetBars: View {
    let exercises: [NativeExercise]
    let current: Int
    let pick: (Int) -> Void

    var body: some View {
        GeometryReader { space in
            let gap: CGFloat = exercises.count > 6 ? 7 : 14
            let sets = max(1, exercises.reduce(0) { $0 + $1.sets.count })
            let each = max(0, space.size.width - gap * CGFloat(exercises.count - 1)) / CGFloat(sets)
            HStack(spacing: gap) {
                ForEach(exercises.indices, id: \.self) { index in
                    let item = exercises[index], next = item.sets.firstIndex { !$0.done }
                    Button { if next != nil { pick(index) } } label: {
                        HStack(spacing: sets > 30 ? 1.5 : 4) {
                            ForEach(item.sets.indices, id: \.self) { set in
                                Capsule().fill(item.sets[set].done ? Journal.pillar("body") : index == current && set == next ? Journal.bone : Color(hex: "#4A4641"))
                                    .frame(height: 8)
                            }
                        }
                        .frame(width: each * CGFloat(item.sets.count), height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(item.name), \(item.sets.filter(\.done).count) of \(item.sets.count) done")
                    .accessibilityAddTraits(index == current ? .isSelected : [])
                }
            }
        }
        .frame(height: 44)
    }
}

/// A countdown that fills the screen and runs out.
private struct Drain<Buttons: View>: View {
    let title: String
    let fill: Color
    /// How much is left, 0 to 1.
    let level: Double
    let clock: String
    let note: String
    let close: () -> Void
    @ViewBuilder var buttons: Buttons

    var body: some View {
        ZStack {
            GeometryReader { space in
                Rectangle().fill(fill).frame(height: space.size.height * level).frame(maxHeight: .infinity, alignment: .bottom)
            }
            .ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Text(title.uppercased()).font(.journal42).accessibilityLabel(title).accessibilityAddTraits(.isHeader)
                    Spacer()
                    JournalRound(label: "Close", icon: .symbol("plus"), turned: true, action: close)
                }
                .frame(height: 48)
                Spacer()
                Text(clock).font(Font(Archivo.uiFont(176, weight: 900, width: 62))).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    .frame(height: 170)
                Text(roomy: note).font(.journal28()).multilineTextAlignment(.center).lineLimit(2).padding(.top, 30)
                Spacer()
                Spacer().frame(height: 40)
                HStack(spacing: 10) { buttons }.frame(height: 88)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, Journal.margin).padding(.top, 5).padding(.bottom, 24)
        }
    }
}

// MARK: Lists

/// A full-width line: a name, what it is, and something at the end.
struct JournalLine<End: View>: View {
    let name: String
    let detail: String
    @ViewBuilder var end: End

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(roomy: name).font(.journal28()).foregroundStyle(Journal.bone)
                if !detail.isEmpty { Text(detail).font(.journal12(500)).foregroundStyle(Journal.text) }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            end
        }
        .frame(minHeight: 60).contentShape(Rectangle())
        .overlay(alignment: .bottom) { Rectangle().fill(Journal.rule).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}

/// Every workout there is: today's session, the ready-made ones, then cardio. Tap one to start it.
private struct WorkoutList: View {
    let log: NativeLog
    let today: String
    let schedule: () -> Void
    let pick: (WorkoutIntent) -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 10) {
                JournalPageTitle(text: "Workout")
                Spacer(minLength: 0)
                JournalRound(label: "Training schedule", icon: .symbol("calendar"), action: schedule)
                JournalRound(label: "Close", icon: .symbol("plus"), turned: true, action: close)
            }
            .frame(height: 48)
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    if let index = NativeTraining.dates(in: log.root, today: today).firstIndex(of: today), let session = NativeTraining.session(index) {
                        if case .lift(let name, let lifts) = session { row(name, names(lifts), "Today", WorkoutIntent(blockId: "", session: index)) }
                        else { row("Easy walk", "30 min", "Today", WorkoutIntent(blockId: "", session: index)) }
                    }
                    ForEach(NativeTraining.templates.indices, id: \.self) { index in
                        row(NativeTraining.templates[index].0, names(NativeTraining.templates[index].1), "", WorkoutIntent(blockId: "", template: index))
                    }
                    ForEach(NativeTraining.cardio, id: \.self) { row($0, "Cardio", "", WorkoutIntent(blockId: "", cardio: $0)) }
                }
                .padding(.bottom, 24)
            }
        }
        .padding(.horizontal, Journal.margin).padding(.top, 5)
    }

    private func names(_ lifts: [LiftPrescription]) -> String { lifts.map(\.name).joined(separator: ", ") }

    private func row(_ name: String, _ detail: String, _ when: String, _ intent: WorkoutIntent) -> some View {
        Button { pick(intent) } label: {
            JournalLine(name: name, detail: detail) {
                if !when.isEmpty { Text(when).font(.journal15(700)).foregroundStyle(Journal.bone) }
                Image(systemName: "chevron.right").font(.system(size: 15, weight: .bold)).foregroundStyle(Journal.pillar("body"))
            }
        }
        .buttonStyle(JournalPress()).accessibilityHint("Starts it")
    }
}

/// Every exercise, found by typing. When swapping, ones for the same muscle come first.
private struct ExerciseList: View {
    let swapping: String?
    let pick: (String) -> Void
    let close: () -> Void
    @State private var search = ""
    @FocusState private var typing: Bool

    private var found: [String] {
        let names = NativeTraining.library.keys.sorted().filter { $0 != swapping && (search.isEmpty || $0.localizedCaseInsensitiveContains(search)) }
        guard search.isEmpty, let muscle = swapping.flatMap({ NativeTraining.muscles[$0]?.first }) else { return names }
        let same = names.filter { NativeTraining.muscles[$0]?.first == muscle }
        return same + names.filter { !same.contains($0) }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                JournalPageTitle(text: swapping == nil ? "Add exercise" : "Swap")
                Spacer(minLength: 0)
                JournalRound(label: "Close", icon: .symbol("plus"), turned: true, action: close)
            }
            .frame(height: 48)
            TextField("", text: $search, prompt: Text("Find an exercise").foregroundStyle(Journal.text))
                .font(.journal28()).tint(Journal.pillar("body")).autocorrectionDisabled().focused($typing).submitLabel(.done)
                .frame(height: 52)
                .overlay(alignment: .bottom) { Rectangle().fill(Journal.pillar("body")).frame(height: 1) }
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    ForEach(found, id: \.self) { name in
                        Button { pick(name) } label: {
                            JournalLine(name: name, detail: (NativeTraining.muscles[name] ?? []).joined(separator: ", ")) {
                                Image(systemName: "chevron.right").font(.system(size: 15, weight: .bold)).foregroundStyle(Journal.pillar("body"))
                            }
                        }
                        .buttonStyle(JournalPress())
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .padding(.horizontal, Journal.margin).padding(.top, 5)
    }
}
