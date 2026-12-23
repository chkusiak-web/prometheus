import SwiftUI

struct NativeWorkoutView: View {
    @Environment(\.dismiss) private var dismiss
    let log: NativeLog
    /// Set when opened by ticking a workout on Today: that block's session, template or activity.
    var intent: WorkoutIntent? = nil
    @State private var run: NativeRun?
    /// A training-week session other than today's, picked by `intent`.
    @State private var sessionPick: Int?
    @State private var swapIndex: Int?
    @State private var swapSearch = ""
    @State private var discard = false
    @State private var showingSchedule = false
    @State private var template: Int?
    @State private var removed: Set<Int> = []
    @State private var added: [LiftPrescription] = []
    @State private var adding = false
    @State private var summary: NativeRun?
    /// A cardio chip picked in the Start Workout row: a one-exercise cardio session.
    @State private var cardioPick: String?

    private let today = BodyDate.today
    private var dates: [String] { NativeTraining.dates(in: log.root, today: today) }
    private var index: Int? { sessionPick ?? dates.firstIndex(of: today) }
    private var prior: [NativeRun] { log.workouts.compactMap { log.decode($0, as: NativeRun.self) } }
    private var completed: Bool {
        prior.contains { workout in
            workout.bodySession != nil && (workout.bodySession == index || (sessionPick == nil && workout.day == today)) &&
                workout.endedAt != nil && workout.ex.contains { $0.sets.contains { $0.done && $0.r > 0 } }
        }
    }

    private var preview: (name: String, lifts: [LiftPrescription], index: Int?)? {
        if let cardioPick { return (cardioPick, [LiftPrescription(cardioPick, 1, 1, 1)], nil) }
        if let template {
            let item = NativeTraining.templates[template]
            return (item.0, item.1, nil)
        }
        if !completed, let index, case .lift(let name, let lifts) = NativeTraining.session(index) {
            return (name, lifts, index)
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            if let summary {
                finishSummary(summary)
            } else if let run, !run.ex.isEmpty {
                runner(run)
            } else {
                HStack {
                    Button("Back", systemImage: "chevron.left") { dismiss() }
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                    Spacer()
                    Text("START WORKOUT").font(.prometheusLabel)
                    Spacer()
                    Button("Schedule", systemImage: "calendar") { showingSchedule = true }
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                templatePicker.padding(.leading, 16).padding(.bottom, 6)
                cardioPicker.padding(.leading, 16).padding(.bottom, 8)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let preview {
                            workoutPreview(preview.name, lifts: preview.lifts)
                        } else if completed {
                            ContentUnavailableView("Workout saved", systemImage: "checkmark.circle")
                        } else if let index, let session = NativeTraining.session(index),
                                  case .recovery(let name, let text) = session {
                            recoveryCard(name, text, index: index)
                        } else {
                            ContentUnavailableView("No scheduled workout", systemImage: "calendar")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(maxWidth: 520)
                    .padding(16)
                    .frame(maxWidth: .infinity)
                }.safeAreaInset(edge: .bottom, spacing: 0) {
                    if let preview {
                        let combined = preview.lifts + added
                        let visible = combined.indices.filter { !removed.contains($0) }
                        Button {
                            start(preview.name, lifts: visible.map { combined[$0] }, index: preview.index)
                        } label: {
                            Text("Start workout").frame(maxWidth: .infinity)
                        }.buttonStyle(PrometheusPill())
                            .disabled(visible.isEmpty)
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(Palette.paper)
                    }
                }
            }
        }
        .foregroundStyle(Palette.ink)
        .background((run == nil && summary == nil ? Palette.paper : Palette.ink).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(run == nil && summary == nil ? .light : .dark)
        .popupSheet(isPresented: $showingSchedule) { TrainingSchedule(log: log, today: today) }
        .onAppear {
            run = log.decode(log.root["run"], as: NativeRun.self)
            if run == nil, let intent {
                if let session = intent.session { sessionPick = session }
                else if let template = intent.template { pick(template) }
                else if let cardio = intent.cardio { pickCardio(cardio) }
            }
        }
        .confirmationDialog("Discard this workout?", isPresented: $discard) {
            Button("Discard workout", role: .destructive) {
                if log.update({ $0["run"] = NSNull() }) { run = nil }
            }
        }
        .popupSheet(isPresented: Binding(get: { swapIndex != nil || adding }, set: { if !$0 { swapIndex = nil; adding = false } })) {
            NavigationStack {
                List(NativeTraining.library.keys.sorted().filter { swapSearch.isEmpty || $0.localizedCaseInsensitiveContains(swapSearch) }, id: \.self) { name in
                    Button(name) {
                        if adding {
                            let kind = NativeTraining.library[name] ?? ExerciseKind(weighted: true)
                            let lift = LiftPrescription(name, 3, kind.timed ? 20 : 8, kind.timed ? 30 : 12, timed: kind.timed)
                            if var workout = run {
                                workout.ex.append(NativeTraining.exercise(lift, prior: prior))
                                workout.cur = workout.ex.count - 1
                                workout.restUntil = nil
                                persist(workout)
                            } else {
                                added.append(lift)
                            }
                            adding = false
                        } else { swap(name) }
                    }
                }
                .searchable(text: $swapSearch)
                .navigationTitle(adding ? "Add exercise" : "Swap exercise")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { swapIndex = nil; adding = false } } }
            }
        }
    }

    private var templatePicker: some View {
        let suggested = index.flatMap(NativeTraining.session)
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if !completed, let suggested, case .lift(let name, _) = suggested {
                    let chosen = template == nil && cardioPick == nil
                    Button(name) { pick(nil) }
                        .buttonStyle(PrometheusPill(fill: chosen ? Palette.ember : Palette.bone,
                                                    ink: chosen ? .white : Palette.ink))
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                }
                ForEach(NativeTraining.templates.indices, id: \.self) { option in
                    Button(NativeTraining.templates[option].0) { pick(option) }
                        .buttonStyle(PrometheusPill(fill: template == option ? Palette.ember : Palette.bone,
                                                    ink: template == option ? .white : Palette.ink))
                        .accessibilityAddTraits(template == option ? .isSelected : [])
                }
            }
        }.scrollIndicators(.hidden)
    }

    /// Cardio-only sessions: one chip per activity, plus Intervals.
    private var cardioPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Text("CARDIO").font(.prometheusLabel).foregroundStyle(Palette.muted).accessibilityHidden(true)
                ForEach(NativeTraining.cardio, id: \.self) { name in
                    Button(name) { pickCardio(name) }
                        .buttonStyle(PrometheusPill(fill: cardioPick == name ? Palette.ember : Palette.bone,
                                                    ink: cardioPick == name ? .white : Palette.ink))
                        .accessibilityAddTraits(cardioPick == name ? .isSelected : [])
                        .accessibilityLabel("\(name) cardio")
                }
            }
        }.scrollIndicators(.hidden)
    }

    private func pick(_ option: Int?) {
        template = option
        cardioPick = nil
        removed = []
        added = []
    }

    private func pickCardio(_ name: String) {
        pick(nil)
        cardioPick = name
    }

    /// Recovery day: an easy 30-minute walk you can start from here.
    private func recoveryCard(_ name: String, _ text: String, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(name.uppercased()).font(.prometheusLabel).foregroundStyle(Palette.muted)
            Text("EASY WALK · 30 MIN").font(.prometheusTitle).accessibilityAddTraits(.isHeader)
            Text(text).font(.prometheusBody).foregroundStyle(Palette.muted)
            Button {
                startWalk(index: index)
            } label: {
                Label("Start", systemImage: "figure.walk").frame(maxWidth: .infinity)
            }.buttonStyle(PrometheusPill()).padding(.top, 6)
                .accessibilityLabel("Start easy walk")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.bone, in: RoundedRectangle(cornerRadius: 20))
    }

    private func startWalk(index: Int) {
        guard run == nil, !completed else { return }
        let last = prior.reversed().lazy.flatMap(\.ex).first { $0.name == "Walk" && $0.cardio == true }
        let distance = last?.sets.last(where: \.done)?.d ?? 1.5
        let walk = NativeExercise(name: "Walk", sets: [NativeSet(w: 0, r: 30, d: distance)], restSeconds: 0, cardio: true)
        persist(NativeRun(id: UUID().uuidString, name: "Easy walk", day: today, startedAt: NativeTraining.now,
                          ex: [walk], cur: 0, bodySession: index, blockId: intent?.blockId))
    }

    /// What the preview row says under an exercise's name.
    private func planLine(_ lift: LiftPrescription) -> String {
        guard let cardio = NativeTraining.library[lift.name]?.cardio else {
            return "\(lift.count) × \(lift.minimum)–\(lift.maximum) \(lift.timed ? "sec" : "reps")\(lift.perSide ? " per side" : "")"
        }
        let planned = NativeTraining.exercise(lift, prior: prior)
        guard let first = planned.sets.first else { return "Cardio" }
        let rest = planned.restSeconds ?? 0
        if cardio == .intervals { return "\(planned.sets.count) rounds · " + Cardio.label(first, kind: cardio, rest: rest) }
        let splits = planned.sets.count == 1 ? "" : "\(planned.sets.count) splits · "
        return splits + Cardio.label(first, kind: cardio, rest: rest)
    }

    private func workoutPreview(_ name: String, lifts: [LiftPrescription]) -> some View {
        let combined = lifts + added
        let visible = combined.indices.filter { !removed.contains($0) }
        return VStack(alignment: .leading, spacing: 0) {
            Text(name.uppercased()).font(.prometheusTitle).accessibilityAddTraits(.isHeader)
                .padding(.bottom, 14)
            ForEach(visible, id: \.self) { i in
                let lift = combined[i]
                Divider().overlay(Palette.stone)
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(lift.name).font(.prometheusBodySemibold)
                        Text(planLine(lift))
                            .font(.prometheusBody).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    Button("Remove \(lift.name)", systemImage: "xmark") { removed.insert(i) }
                        .labelStyle(.iconOnly).buttonStyle(.plain).frame(width: 44, height: 44)
                }.padding(.vertical, 4)
            }
            Divider().overlay(Palette.stone)
            Button {
                swapSearch = ""
                adding = true
            } label: {
                HStack {
                    Text("Add exercise").font(.prometheusBodySemibold)
                    Spacer()
                    Image(systemName: "plus").frame(width: 34, height: 34)
                        .overlay(Circle().strokeBorder(Palette.ink, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                        .frame(width: 44, height: 44)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }

    private func runner(_ workout: NativeRun) -> some View {
        let index = min(max(0, workout.cur), workout.ex.count - 1)
        let exercise = workout.ex[index]
        let kind = NativeTraining.library[exercise.name] ?? ExerciseKind(weighted: true)
        let pending = exercise.sets.firstIndex { !$0.done }
        let canFinish = workout.ex.contains { $0.sets.contains { $0.done && $0.r > 0 } }
        let muscles = NativeTraining.muscles[exercise.name] ?? []
        let highlights = Dictionary(uniqueKeysWithValues: muscles.enumerated().map {
            ($0.element, $0.offset == 0 ? Palette.ember : Palette.ember.opacity(0.55))
        })
        return VStack(spacing: 12) {
            HStack {
                Menu {
                    Button("Resume later") { dismiss() }
                    Button("Discard workout", role: .destructive) { discard = true }
                } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }.accessibilityLabel("Workout options")
                Spacer()
                VStack(spacing: 3) {
                    Text(workout.name.uppercased()).font(.prometheusLabel).tracking(0.9).lineLimit(1)
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let seconds = max(0, Int(context.date.timeIntervalSince1970 - workout.startedAt / 1000))
                        Text(clockLabel(seconds)).font(.prometheusCaption.monospacedDigit()).foregroundStyle(Palette.stone)
                    }
                }
                Spacer()
                Button("Finish") { finish(workout) }
                    .buttonStyle(PrometheusPill(fill: Palette.charcoal)).disabled(!canFinish).opacity(canFinish ? 1 : 0.45)
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(workout.ex.indices, id: \.self) { position in
                        Button { selectExercise(position, in: workout) } label: {
                            Capsule().fill(position == index ? .white : workout.ex[position].sets.allSatisfy(\.done) ? Palette.ember : Palette.charcoal)
                                .frame(minWidth: 18, maxWidth: 32, minHeight: 5, maxHeight: 5)
                                .frame(height: 32)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityLabel("Exercise \(position + 1), \(workout.ex[position].name)")
                            .accessibilityAddTraits(position == index ? .isSelected : [])
                    }
                }
            }.scrollIndicators(.hidden)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(exercise.name.uppercased()).font(.prometheusTitle)
                                // One word shrinks rather than break mid-word at large text sizes.
                                .lineLimit(exercise.name.contains(" ") ? nil : 1).minimumScaleFactor(0.5)
                                .accessibilityAddTraits(.isHeader)
                            if let previous = prior.reversed().compactMap({ record in
                                record.ex.first { $0.name == exercise.name && ($0.cardio == true) == (kind.cardio != nil) }
                            }).first, let set = previous.sets.last(where: \.done) {
                                Text("Last · " + setLabel(set, kind: kind, rest: previous.restSeconds ?? 0))
                                    .font(.prometheusCaption).foregroundStyle(Palette.stone)
                            }
                        }
                        Spacer(minLength: 4)
                        HStack(spacing: 3) {
                            MuscleFigure(back: false, highlights: highlights)
                            MuscleFigure(back: true, highlights: highlights)
                        }.frame(width: 90, height: 104).accessibilityHidden(true)
                    }
                    ForEach(exercise.sets.indices, id: \.self) { position in
                        let set = exercise.sets[position]
                        let active = position == pending
                        HStack(spacing: 8) {
                            Text("\(position + 1)").font(.prometheusStat(22)).monospacedDigit()
                                .frame(width: 26)
                                .foregroundStyle(active ? Palette.ink : set.done ? Color(hex: "#13A06F") : Palette.stone)
                            if active, let cardio = kind.cardio {
                                cardioSteppers(cardio, exercise: index, set: position, in: exercise)
                            } else if active {
                                if kind.weighted {
                                    inlineStepper(set.w.formatted(), unit: "lb", label: "Weight") { delta in
                                        change(index, position) { $0.w = min(2000, max(0, $0.w + Double(delta) * 5)) }
                                    }
                                }
                                inlineStepper("\(set.r)", unit: kind.unit, label: kind.unit.capitalized) { delta in
                                    change(index, position) { $0.r = min(999, max(1, $0.r + delta)) }
                                }
                            } else {
                                Text(setLabel(set, kind: kind, rest: exercise.restSeconds ?? 0) + (exercise.perSide == true ? " per side" : ""))
                                    .font(.prometheusBody).monospacedDigit()
                                Spacer()
                                if set.done { Image(systemName: "checkmark").foregroundStyle(Color(hex: "#13A06F")) }
                            }
                        }
                        .padding(.horizontal, 10).padding(.vertical, active && kind.cardio != nil ? 6 : 0).frame(minHeight: 56)
                        .foregroundStyle(active ? Palette.ink : .white)
                        .background(active ? Color.white : Palette.charcoal, in: RoundedRectangle(cornerRadius: 16))
                        .accessibilityElement(children: active ? .contain : .combine)
                        .accessibilityLabel("\(setWord(kind)) \(position + 1)")
                    }
                    HStack {
                        Button("Swap") { swapSearch = ""; swapIndex = index }.disabled(pending == nil)
                        Spacer()
                        if kind.cardio == nil {
                            Button("Rest \(clockLabel(exercise.restSeconds ?? 60))") {
                                var next = workout
                                next.restUntil = NativeTraining.now + Double(exercise.restSeconds ?? 60) * 1000
                                persist(next)
                            }
                            Spacer()
                        }
                        Button(setWord(kind), systemImage: "plus") {
                            var next = workout
                            var copy = next.ex[index].sets.last ?? NativeSet(w: 0, r: 10)
                            copy.done = false
                            next.ex[index].sets.append(copy)
                            persist(next)
                        }.accessibilityLabel("Add a \(setWord(kind).lowercased())")
                        Spacer()
                        Button("Exercise", systemImage: "plus") { swapSearch = ""; adding = true }
                            .accessibilityLabel("Add an exercise")
                    }.font(.prometheusSmallBold).buttonStyle(.plain).padding(.vertical, 8)
                        .lineLimit(1).minimumScaleFactor(0.5)
                }
            }.scrollIndicators(.hidden)
            if let cardio = kind.cardio, let pending {
                cardioControls(workout, cardio: cardio, exercise: index, set: pending)
            } else {
            Button {
                if let pending {
                    change(index, pending, markDone: true) { $0.done = true }
                } else if index < workout.ex.count - 1 {
                    selectExercise(index + 1, in: workout)
                } else {
                    finish(workout)
                }
            } label: {
                Text(pending.map { "Log set \($0 + 1)" } ?? (index < workout.ex.count - 1 ? "Next" : "Finish workout"))
                    .frame(maxWidth: .infinity)
            }.buttonStyle(PrometheusPill(fill: .white, ink: Palette.ink))
                .disabled(pending == nil && index == workout.ex.count - 1 && !canFinish)
            }
            HStack {
                Button("Previous exercise", systemImage: "chevron.left") { selectExercise(index - 1, in: workout) }
                    .disabled(index == 0)
                Spacer()
                Button("Next exercise", systemImage: "chevron.right") { selectExercise(index + 1, in: workout) }
                    .disabled(index == workout.ex.count - 1)
            }.labelStyle(.iconOnly).buttonStyle(.plain)
        }
        .padding(16).foregroundStyle(.white).tint(.white).environment(\.colorScheme, .dark)
        .sensoryFeedback(.impact(weight: .medium), trigger: workout.ex.reduce(0) { $0 + $1.sets.filter(\.done).count })
        .overlay {
            if kind.cardio == .intervals, let start = workout.clock, let pending {
                intervalOverlay(workout, exercise: index, from: pending, start: start)
            }
        }
        .overlay {
            if let end = workout.restUntil {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = max(0, Int(ceil((end - context.date.timeIntervalSince1970 * 1000) / 1000)))
                    if left > 0 {
                        let duration = max(1, exercise.restSeconds ?? 60)
                        let upcoming = exercise.sets.first { !$0.done }
                        ZStack {
                            Palette.ink.opacity(0.97).ignoresSafeArea()
                            VStack(spacing: 18) {
                                Spacer()
                                ZStack {
                                    Circle().trim(from: 0, to: min(1, Double(left) / Double(duration)))
                                        .stroke(.white, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                                        .rotationEffect(.degrees(-90))
                                        .animation(.linear(duration: 1), value: left)
                                    Text(clockLabel(left)).font(.prometheusStat(64)).monospacedDigit()
                                        .contentTransition(.numericText(countsDown: true))
                                }.frame(width: 200, height: 200)
                                    .accessibilityElement().accessibilityLabel("Rest, \(left) seconds remaining")
                                if let upcoming {
                                    Text("Next · " + (kind.weighted ? "\(upcoming.w.formatted()) × \(upcoming.r)" : "\(upcoming.r) \(kind.unit)"))
                                        .font(.prometheusSmallBold).foregroundStyle(Palette.stone)
                                }
                                Spacer()
                                PRoundAction(label: "Skip rest", systemImage: PRoundAction.skip, fill: .white, ink: Palette.ink) {
                                    var next = workout
                                    next.restUntil = nil
                                    persist(next)
                                }
                                Button {
                                    var next = workout
                                    next.restUntil = (next.restUntil ?? NativeTraining.now) + 30_000
                                    persist(next)
                                } label: {
                                    Text("+30 s").font(.prometheusSmallBold).underline().frame(minWidth: 64, minHeight: 36)
                                }.buttonStyle(.plain).accessibilityLabel("Add 30 seconds")
                            }.padding(.horizontal, 16).padding(.bottom, 8)
                        }.foregroundStyle(.white)
                    }
                }
            }
        }
    }

    // MARK: Cardio

    /// The active split's steppers, two to a line.
    private func cardioSteppers(_ cardio: CardioKind, exercise: Int, set: Int, in item: NativeExercise) -> some View {
        let fields = cardio.fields
        let rest = item.restSeconds ?? 0
        let lines = stride(from: 0, to: fields.count, by: 2).map { Array(fields[$0 ..< min($0 + 2, fields.count)]) }
        return VStack(spacing: 6) {
            ForEach(lines.indices, id: \.self) { line in
                HStack(spacing: 6) {
                    ForEach(lines[line], id: \.self) { field in
                        inlineStepper(Cardio.text(field, of: item.sets[set], rest: rest), unit: field.unit, label: field.label) { delta in
                            stepCardio(field, exercise: exercise, set: set, by: delta)
                        }
                    }
                    if lines[line].count == 1 && fields.count > 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
    }

    private func stepCardio(_ field: CardioField, exercise: Int, set: Int, by delta: Int) {
        guard var next = run else { return }
        var rest = next.ex[exercise].restSeconds ?? 0
        Cardio.step(field, &next.ex[exercise].sets[set], rest: &rest, by: delta)
        next.ex[exercise].restSeconds = rest
        if field == .work {
            // The work time applies to every round still to go.
            let work = next.ex[exercise].sets[set].r
            for index in next.ex[exercise].sets.indices where index > set && !next.ex[exercise].sets[index].done {
                next.ex[exercise].sets[index].r = work
            }
        }
        next.cur = exercise
        persist(next)
    }

    /// Under a cardio exercise: the split timer and Log split, or Start intervals.
    private func cardioControls(_ workout: NativeRun, cardio: CardioKind, exercise: Int, set: Int) -> some View {
        let split = workout.ex[exercise].sets[set]
        return VStack(spacing: 10) {
            if cardio == .intervals {
                Button {
                    var next = workout
                    next.clock = NativeTraining.now
                    next.cur = exercise
                    persist(next)
                } label: {
                    Text(set == 0 ? "Start intervals" : "Resume intervals").frame(maxWidth: .infinity)
                }.buttonStyle(PrometheusPill(fill: .white, ink: Palette.ink))
            } else {
                if let start = workout.clock {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let left = split.r * 60 - Int(context.date.timeIntervalSince1970 - start / 1000)
                        Text("\(setWord(ExerciseKind(weighted: false, cardio: cardio)).uppercased()) \(set + 1) · "
                             + (left >= 0 ? clockLabel(left) + " left" : "+" + clockLabel(-left) + " over"))
                            .font(.prometheusSmallBold.monospacedDigit())
                            .foregroundStyle(left >= 0 ? .white : Color(hex: "#FFB000"))
                            .sensoryFeedback(.success, trigger: left <= 0)
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                }
                HStack(spacing: 10) {
                    if workout.clock == nil {
                        Button {
                            var next = workout
                            next.clock = NativeTraining.now
                            next.cur = exercise
                            persist(next)
                        } label: {
                            Label("Timer", systemImage: "timer").frame(maxWidth: .infinity)
                        }.buttonStyle(PrometheusPill(fill: Palette.charcoal))
                            .accessibilityLabel("Start split \(set + 1) timer")
                    }
                    Button {
                        change(exercise, set, markDone: true) { $0.done = true }
                    } label: {
                        Text("Log split \(set + 1)").frame(maxWidth: .infinity)
                    }.buttonStyle(PrometheusPill(fill: .white, ink: Palette.ink))
                }
                .lineLimit(1).minimumScaleFactor(0.5)
            }
        }
    }

    /// The interval set, full screen: work and rest count down, with a haptic at each switch.
    private func intervalOverlay(_ workout: NativeRun, exercise: Int, from pending: Int, start: Double) -> some View {
        let item = workout.ex[exercise]
        let rounds = item.sets.count - pending
        let work = item.sets[pending].r
        let rest = item.restSeconds ?? 0
        return TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let state = Cardio.interval(elapsed: context.date.timeIntervalSince1970 - start / 1000,
                                        work: work, rest: rest, rounds: rounds)
            ZStack {
                (state.working ? Palette.ember : Palette.ink).ignoresSafeArea()
                VStack(spacing: 18) {
                    Text("ROUND \(min(item.sets.count, pending + state.done + (state.working ? 1 : 0))) OF \(item.sets.count)")
                        .font(.prometheusLabel).tracking(0.9)
                    Spacer()
                    Text(state.working ? "WORK" : "REST").font(.prometheusTitle)
                    Text(clockLabel(state.left)).font(.prometheusStat(96)).monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .accessibilityLabel("\(state.working ? "Work" : "Rest"), \(state.left) seconds left")
                    Spacer()
                    PPrimaryButton(title: "Stop", fill: .white, ink: Palette.ink) {
                        endIntervals(workout, exercise: exercise, from: pending, done: state.done)
                    }
                }.padding(16)
            }
            .foregroundStyle(.white)
            .sensoryFeedback(.impact(weight: .heavy), trigger: state.phase)
            .onChange(of: state.finished) { _, finished in
                if finished { endIntervals(workout, exercise: exercise, from: pending, done: state.done) }
            }
            .onAppear {
                if state.finished { endIntervals(workout, exercise: exercise, from: pending, done: state.done) }
            }
        }
    }

    /// Logs the rounds finished since the interval set started, and stops its clock.
    private func endIntervals(_ workout: NativeRun, exercise: Int, from pending: Int, done: Int) {
        guard var next = run, next.clock != nil, next.ex.indices.contains(exercise) else { return }
        for index in next.ex[exercise].sets.indices where index >= pending && index < pending + done {
            next.ex[exercise].sets[index].done = true
        }
        next.clock = nil
        persist(next)
    }

    private func finishSummary(_ workout: NativeRun) -> some View {
        let volume = workout.ex.reduce(0.0) { total, exercise in
            let weighted = (NativeTraining.library[exercise.name] ?? ExerciseKind(weighted: true)).weighted
            return total + (weighted ? exercise.sets.filter(\.done).reduce(0) { $0 + $1.w * Double($1.r) } : 0)
        }
        let seconds = Int(((workout.endedAt ?? NativeTraining.now) - workout.startedAt) / 1000)
        let earlier = prior.filter { $0.id != workout.id }
        let records: [(String, Double)] = workout.ex.compactMap { exercise in
            guard (NativeTraining.library[exercise.name] ?? ExerciseKind(weighted: true)).weighted,
                  let best = exercise.sets.filter({ $0.done && $0.r > 0 }).map(\.w).max(), best > 0 else { return nil }
            let before = earlier.flatMap { $0.ex.filter { $0.name == exercise.name }.flatMap(\.sets) }.filter(\.done).map(\.w)
            guard !before.isEmpty, best > (before.max() ?? 0) else { return nil }
            return (exercise.name, best)
        }
        var order: [String] = []
        for exercise in workout.ex where exercise.sets.contains(where: \.done) {
            for muscle in NativeTraining.muscles[exercise.name] ?? [] where !order.contains(muscle) { order.append(muscle) }
        }
        let primary = Set(workout.ex.compactMap { (NativeTraining.muscles[$0.name] ?? []).first })
        let highlights = Dictionary(uniqueKeysWithValues: order.map { ($0, primary.contains($0) ? Palette.ember : Palette.ember.opacity(0.55)) })
        return VStack(alignment: .leading, spacing: 14) {
            Button { summary = nil; dismiss() } label: {
                Image(systemName: "chevron.left").font(.system(size: 15, weight: .bold))
                    .frame(width: 40, height: 40).background(Palette.charcoal, in: Circle())
            }.buttonStyle(.plain).accessibilityLabel("Back")
            Text(workout.name.uppercased()).font(.prometheusTitle).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                ForEach(summaryCards(workout, seconds: seconds, volume: volume, records: records.count), id: \.0) { card in
                    summaryCard(card.0, card.1, unit: card.2)
                }
            }
            HStack(alignment: .center, spacing: 14) {
                HStack(spacing: 2) {
                    MuscleFigure(back: false, highlights: highlights)
                    MuscleFigure(back: true, highlights: highlights)
                }.frame(width: 160, height: 170).accessibilityHidden(true)
                FlowChips(items: order.prefix(6).map { ($0, primary.contains($0)) })
            }
            if !records.isEmpty {
                Divider().overlay(Palette.charcoal)
                ForEach(records, id: \.0) { record in
                    HStack {
                        Text(record.0).font(.prometheusSmallBold)
                        Spacer()
                        Text("\(record.1.formatted()) · PR").font(.prometheusSmallBold).foregroundStyle(Color(hex: "#FFB000"))
                    }
                }
            }
            Spacer(minLength: 0)
            PPrimaryButton(title: "Done", fill: .white, ink: Palette.ink) { summary = nil; dismiss() }
        }
        .padding(16).foregroundStyle(.white)
        .sensoryFeedback(.success, trigger: workout.id)
    }

    /// Time first, then lifting and cardio totals for what the session had; four at most.
    private func summaryCards(_ workout: NativeRun, seconds: Int, volume: Double, records: Int) -> [(String, String, String?)] {
        var lifts = 0, minutes = 0.0
        var distance: [String: Double] = [:]
        for exercise in workout.ex {
            if let cardio = NativeTraining.library[exercise.name]?.cardio, exercise.cardio == true {
                minutes += Cardio.minutes(exercise, kind: cardio)
                if let field = cardio.fields.first(where: { [.miles, .meters, .yards].contains($0) }) {
                    distance[field.unit, default: 0] += exercise.sets.filter(\.done).reduce(0) { $0 + ($1.d ?? 0) }
                }
            } else {
                lifts += exercise.sets.filter { $0.done && $0.r > 0 }.count
            }
        }
        var cards: [(String, String, String?)] = [("Time", clockLabel(seconds), nil)]
        if lifts > 0 {
            cards.append(("Volume", volume.formatted(.number.precision(.fractionLength(0))), "lb"))
            cards.append(("Sets", "\(lifts)", nil))
        }
        if minutes > 0 { cards.append(("Cardio", minutes.formatted(.number.precision(.fractionLength(0...1))), "min")) }
        if distance.count == 1, let (unit, total) = distance.first, total > 0 {
            cards.append(("Distance", total.formatted(.number.precision(.fractionLength(0...1))), unit))
        }
        if lifts > 0 { cards.append(("PRs", "\(records)", nil)) }
        return Array(cards.prefix(4))
    }

    private func summaryCard(_ label: String, _ value: String, unit: String?) -> some View {
        PStat(value: value + (unit.map { " \($0)" } ?? ""), label: label, size: 32, ink: .white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14).background(Palette.charcoal, in: RoundedRectangle(cornerRadius: 14))
    }

    /// Compact white-pill stepper: − value unit +.
    private func inlineStepper(_ value: String, unit: String, label: String, step: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 2) {
            Button { step(-1) } label: {
                Image(systemName: "minus").font(.system(size: 14, weight: .bold)).frame(width: 36, height: 44)
            }.accessibilityLabel("Decrease \(label.lowercased())")
            VStack(spacing: -2) {
                Text(value).font(.prometheusStat(24)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                Text(unit.uppercased()).font(.prometheus(9, .bold)).tracking(0.6).foregroundStyle(Palette.muted)
                    .lineLimit(1).minimumScaleFactor(0.4)
            }.frame(minWidth: 44).accessibilityHidden(true)
            Button { step(1) } label: {
                Image(systemName: "plus").font(.system(size: 14, weight: .bold)).frame(width: 36, height: 44)
            }.accessibilityLabel("Increase \(label.lowercased())")
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .background(Palette.bone, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityValue("\(value) \(unit)")
    }

    private func setWord(_ kind: ExerciseKind) -> String {
        kind.cardio == .intervals ? "Round" : kind.cardio != nil ? "Split" : "Set"
    }

    private func setLabel(_ set: NativeSet, kind: ExerciseKind, rest: Int = 0) -> String {
        if let cardio = kind.cardio { return Cardio.label(set, kind: cardio, rest: rest) }
        let weight = kind.weighted ? "\(set.w.formatted()) lb × " : ""
        return "\(weight)\(set.r) \(kind.unit)"
    }

    private func clockLabel(_ seconds: Int) -> String {
        "\(seconds / 60):" + String(format: "%02d", seconds % 60)
    }

    private func selectExercise(_ index: Int, in workout: NativeRun) {
        guard workout.ex.indices.contains(index) else { return }
        var next = workout
        next.cur = index
        next.restUntil = nil
        next.clock = nil
        persist(next)
    }

    private func start(_ name: String, lifts: [LiftPrescription], index: Int?) {
        guard run == nil, !lifts.isEmpty, index == nil || !completed else { return }
        let workout = NativeRun(id: UUID().uuidString, name: name, day: today, startedAt: NativeTraining.now,
            ex: lifts.map { NativeTraining.exercise($0, prior: prior) }, cur: 0, bodySession: index, blockId: intent?.blockId)
        persist(workout)
    }

    private func persist(_ workout: NativeRun) {
        if log.update({ root in
            root["run"] = try NativeTraining.encode(workout)
            if workout.bodySession != nil && root["bodyWeek"] == nil { root["bodyWeek"] = dates }
        }) { run = workout }
    }

    private func change(_ exercise: Int, _ set: Int, markDone: Bool = false, _ update: (inout NativeSet) -> Void) {
        guard var next = run else { return }
        update(&next.ex[exercise].sets[set])
        next.cur = exercise
        if markDone && next.ex[exercise].cardio == true {
            // Splits keep their own values; no rest timer between them.
            next.clock = nil
            next.restUntil = nil
        } else if markDone {
            let finished = next.ex[exercise].sets[set]
            for index in next.ex[exercise].sets.indices where index > set && !next.ex[exercise].sets[index].done {
                next.ex[exercise].sets[index].w = finished.w
                next.ex[exercise].sets[index].r = finished.r
            }
            next.restUntil = NativeTraining.now + Double(next.ex[exercise].restSeconds ?? 60) * 1000
        }
        persist(next)
    }

    private func swap(_ name: String) {
        guard var next = run, let index = swapIndex else { return }
        let old = next.ex[index]
        let done = old.sets.filter(\.done)
        let remaining = old.sets.count - done.count
        guard remaining > 0 else { return }
        let kind = NativeTraining.library[name] ?? ExerciseKind(weighted: true)
        let replacement = NativeTraining.exercise(.init(name, remaining, kind.timed ? 20 : 8, kind.timed ? 30 : 12, timed: kind.timed), prior: prior)
        if done.isEmpty { next.ex[index] = replacement }
        else {
            next.ex[index].sets = done
            next.ex.insert(replacement, at: index + 1)
            next.cur = index + 1
        }
        next.restUntil = nil
        persist(next)
        swapIndex = nil
    }

    private func finish(_ workout: NativeRun) {
        var finished = workout
        finished.endedAt = NativeTraining.now
        finished.restUntil = nil
        finished.clock = nil
        if log.update({ root in
            var history = log.workouts
            guard !history.contains(where: { $0["id"] as? String == finished.id }) else { return }
            if let record = try NativeTraining.encode(finished) as? [String: Any] { history.append(record) }
            root["workouts"] = history
            root["run"] = NSNull()
            var days = root["days"] as? [String: [String: Any]] ?? [:]
            var day = days[finished.day] ?? ["blocks": [[String: Any]]()]
            var blocks = day["blocks"] as? [[String: Any]] ?? []
            if let planned = WorkoutBlocks.blockToTick(blocks, run: finished) {
                // The planned block for this workout: tick it where it is, rather than adding another.
                blocks[planned]["done"] = true
                blocks[planned]["doneAt"] = NativeTraining.now
            } else {
                let date = Date(timeIntervalSince1970: finished.startedAt / 1000)
                let hour = Calendar.current.component(.hour, from: date)
                let minute = Calendar.current.component(.minute, from: date)
                let start = (hour < 4 ? hour + 24 : hour) * 60 + minute
                let duration = max(15, Int(((NativeTraining.now - finished.startedAt) / 900_000).rounded()) * 15)
                blocks.append(["id": UUID().uuidString, "name": finished.name, "pillar": "body",
                               "start": start, "len": duration, "done": true, "doneAt": NativeTraining.now])
            }
            day["blocks"] = blocks.sorted { ($0["start"] as? Int ?? 0) < ($1["start"] as? Int ?? 0) }
            days[finished.day] = day
            root["days"] = days
        }) {
            Health.saveWorkout(start: Date(timeIntervalSince1970: finished.startedAt / 1000),
                               end: Date(timeIntervalSince1970: (finished.endedAt ?? NativeTraining.now) / 1000),
                               activity: Cardio.healthActivity(finished.ex) { NativeTraining.library[$0] }, log: log)
            summary = finished
            run = nil
            pick(nil)
        }
    }
}

struct TrainingSchedule: View {
    @Environment(\.dismiss) private var dismiss
    let log: NativeLog
    let today: String
    @State private var week: Int?
    @State private var selected: Int?

    private var dates: [String] { NativeTraining.dates(in: log.root, today: today) }
    private var ordered: [Int] {
        let dates = dates
        return dates.indices.sorted { dates[$0] < dates[$1] }
    }
    private var displayedWeek: Int {
        let dates = dates
        return week ?? max(0, (ordered.lastIndex { dates[$0] <= today } ?? 0) / 7)
    }
    private var saved: Set<Int> {
        Set(log.workouts.compactMap { workout in
            guard let record = log.decode(workout, as: NativeRun.self), record.endedAt != nil,
                  record.ex.contains(where: { $0.sets.contains { $0.done && $0.r > 0 } }) else { return nil }
            return record.bodySession
        })
    }
    private var active: Int? { log.decode(log.root["run"], as: NativeRun.self)?.bodySession }

    var body: some View {
        let dates = dates
        let saved = saved
        let active = active
        let week = displayedWeek
        let current = max(0, (ordered.lastIndex { dates[$0] <= today } ?? 0) / 7)
        return PSheetShell {
            HStack(alignment: .bottom, spacing: 0) {
                PSheetTitle(kicker: week == 52 ? "Body · day 365" : "Body · week \(week + 1)",
                            title: week == current ? "This week" : week == 52 ? "Last day" : "Week \(week + 1)")
                Spacer(minLength: 4)
                weekButton("Previous week", "chevron.left", to: week - 1)
                weekButton("Next week", "chevron.right", to: week + 1)
            }
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(ordered.dropFirst(week * 7).prefix(7)), id: \.self) { index in
                    if let session = NativeTraining.session(index) {
                        sessionRow(session, index: index, date: dates[index], done: saved.contains(index),
                                   canSwap: log.root["bodyWeek"] != nil && !saved.contains(index) && index != active)
                    }
                }
                let run = TaskStack.Source.own(pillar: "body", sub: "Cardio")
                StackListRow(title: "Easy run", meta: "Any day · 30 min", added: log.isStacked("Easy run", source: run)) {
                    log.addToStack("Easy run", pillar: "body", source: run, minutes: 30)
                }
            }
        } footer: { EmptyView() }
        .stackToast()
        .popupSheet(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            PSheet(kicker: NativeTraining.session(selected ?? 0)?.name ?? "Session", title: "Swap dates") {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(ordered.filter { dates[$0] >= today && $0 != selected && !saved.contains($0) && $0 != active }, id: \.self) { target in
                        PRow(title: NativeTraining.session(target)?.name ?? "Session", meta: TodayFormat.headDate(dates[target]), divided: true) {
                            PRoundAction(label: "Swap with \(NativeTraining.session(target)?.name ?? "session")",
                                         systemImage: "arrow.left.arrow.right") {
                                if let selected {
                                    var next = dates
                                    next.swapAt(selected, target)
                                    if log.update({ $0["bodyWeek"] = next }) { self.selected = nil }
                                }
                            }
                        }
                    }
                    Rectangle().fill(Palette.stone).frame(height: 1)
                }
            }
        }
    }

    @State private var open: Set<Int> = []

    private func weekButton(_ label: String, _ image: String, to target: Int) -> some View {
        Button { week = target } label: {
            Image(systemName: image).font(.system(size: 13, weight: .bold))
                .frame(width: 32, height: 32).background(Palette.bone, in: Circle())
                .frame(width: 40, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
        .opacity((0...52).contains(target) ? 1 : 0.35).disabled(!(0...52).contains(target))
    }

    private static func minutes(_ session: TrainingDay) -> Int {
        guard case .lift(let name, _) = session else { return 30 }
        return name.localizedCaseInsensitiveContains("accessories") ? 45 : 60
    }

    private static func shortDate(_ key: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d"
        return formatter.string(from: BodyDate.date(key) ?? Date())
    }

    /// Tap a row to see the session and swap its date; "+" sends it to the stack.
    private func sessionRow(_ session: TrainingDay, index: Int, date: String, done: Bool, canSwap: Bool) -> some View {
        let expanded = open.contains(index)
        let source = TaskStack.Source.workout(session: index)
        let minutes = Self.minutes(session)
        return VStack(alignment: .leading, spacing: 0) {
            StackListRow(title: session.name,
                         meta: Self.shortDate(date) + " · " + (done ? "Done" : TodayFormat.length(minutes)),
                         added: log.isStacked(session.name, source: source),
                         tap: { withAnimation(.smooth(duration: 0.2)) { if expanded { open.remove(index) } else { open.insert(index) } } }) {
                log.addToStack(session.name, pillar: "body", source: source, minutes: minutes)
            }
            .accessibilityHint(expanded ? "Hides the session" : "Shows the session")
            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    switch session {
                    case .lift(_, let lifts):
                        ForEach(lifts.indices, id: \.self) { item in
                            let lift = lifts[item]
                            HStack {
                                Text(lift.name).font(.prometheusSmall)
                                Spacer()
                                Text("\(lift.count) × \(lift.minimum)–\(lift.maximum)").font(.prometheusSmall).foregroundStyle(Palette.muted)
                            }
                        }
                    case .recovery(_, let notes):
                        Text(notes).font(.prometheusSmall).foregroundStyle(Palette.muted)
                    }
                    if canSwap {
                        Button { selected = index } label: {
                            Label("Swap dates", systemImage: "arrow.left.arrow.right").font(.prometheus(14, .bold))
                                .padding(.horizontal, 14).frame(minHeight: 40).background(Palette.paper, in: Capsule())
                        }
                        .buttonStyle(.plain).padding(.top, 4)
                    }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.bone, in: RoundedRectangle(cornerRadius: 14))
                .padding(.vertical, 12)
            }
        }
    }

}


/// Muscle chips for the finish screen: worked muscles in ember, supporting ones in charcoal.
private struct FlowChips: View {
    let items: [(String, Bool)]

    var body: some View {
        let rows = stride(from: 0, to: items.count, by: 2).map { Array(items[$0..<min($0 + 2, items.count)]) }
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(rows[row], id: \.0) { item in
                        Text(item.0).font(.prometheus(12, .bold)).padding(.horizontal, 10).padding(.vertical, 6)
                            .background(item.1 ? Palette.ember : Palette.charcoal, in: Capsule())
                    }
                }
            }
        }
    }
}
