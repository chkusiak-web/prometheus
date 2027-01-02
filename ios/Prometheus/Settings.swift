import SwiftUI

/// Settings: reminders and bedtime on the first page; the food key and backups one tap in.
struct SettingsPage: View {
    private enum Screen { case list, food, backup }

    @Environment(\.closePage) private var dismiss
    let log: NativeLog
    @State private var screen = Screen.list
    @State private var toast: JournalToast?
    @State private var reminders = Reminders.Settings(nil)
    /// The time row whose tape is open.
    @State private var tape: String?
    @State private var morning = 480.0
    @State private var bedtime = 1380.0
    @State private var health = false
    /// Why a switch wouldn't stay on.
    @State private var problem: String?

    var body: some View {
        JournalPage(screen == .list ? "Settings" : screen == .food ? "Food search" : "Backup", toast: $toast, close: close) {
            ZStack(alignment: .top) {
                switch screen {
                case .list: list.transition(.deckPage(0))
                case .food: FoodKeyPage(toast: $toast).page()
                case .backup: BackupPage(toast: $toast, changed: log.reload).page()
                }
            }
        }
        .onAppear {
            reminders = Reminders.Settings(log.root["reminders"] as? [String: Any])
            morning = Double(reminders.morningMinutes)
            bedtime = Double(DayPlan.bedtime(log.root))
            health = Health.enabled(log)
            #if DEBUG
            switch UserDefaults.standard.string(forKey: "small") {
            case "food": screen = .food
            case "backup": screen = .backup
            case "bedtime": tape = "Bedtime"
            default: break
            }
            #endif
        }
        // Times save once the tape rests, so the reminders aren't rebuilt at every stop.
        .task(id: bedtime) { if await rested() { saveBedtime() } }
        .task(id: morning) { if await rested() { saveMorning() } }
        .onDisappear { saveBedtime(); saveMorning() }
    }

    private func close() {
        guard screen != .list else { dismiss(); return }
        withAnimation(.deck) { screen = .list }
    }

    private var list: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                timeRow("Bedtime", $bedtime, values: stride(from: 19 * 60, through: 27 * 60, by: 15).map { Double($0) }) { EmptyView() }
                row("Close the day", "An hour before bed, \(Journal.clock(DayPlan.windDown(log.root)))") {
                    toggle("Close the day", \.close)
                }
                timeRow("Morning plan", $morning, values: stride(from: 4 * 60, through: 12 * 60, by: 15).map { Double($0) }) {
                    toggle("Morning plan", \.morning)
                }
                row("Mood check-ins", "11 am, 2, 5 and 8 pm") { toggle("Mood check-ins", \.checkIns) }
                row("Apple Health", "Sleep, steps, weight and workouts") {
                    Toggle("Apple Health", isOn: Binding(get: { health }, set: setHealth)).toggleStyle(JournalSwitch()).disabled(!Health.available)
                }
                link("Food search", FoodAPIKey.current == nil ? "Uses the shared key" : "Uses your key", .food)
                link("Backup", "Save or load everything", .backup)
                if let problem {
                    Text(problem).font(.journal15()).foregroundStyle(Journal.pillar("body")).padding(.top, 18)
                }
            }
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    // MARK: Rows

    private func row<End: View>(_ name: String, _ detail: String, @ViewBuilder end: () -> End) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(roomy: name).font(.journal28())
                Text(detail).font(.journal12(500)).foregroundStyle(Journal.text)
            }
            .lineLimit(1).accessibilityHidden(true)
            Spacer(minLength: 0)
            end()
        }
        .frame(minHeight: 68)
        .overlay(alignment: .bottom) { Rectangle().fill(Journal.rule).frame(height: 1) }
    }

    private func link(_ name: String, _ detail: String, _ to: Screen) -> some View {
        Button {
            toast = nil
            withAnimation(.deck) { screen = to }
        } label: {
            row(name, detail) { Image(systemName: "chevron.right").font(.system(size: 15, weight: .bold)) }.contentShape(Rectangle())
        }
        .buttonStyle(JournalPress()).accessibilityLabel("\(name). \(detail)")
    }

    /// Tap the time and a tape of times opens under it.
    private func timeRow<End: View>(_ name: String, _ minutes: Binding<Double>, values: [Double], @ViewBuilder end: () -> End) -> some View {
        let open = tape == name
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { withAnimation(.deck) { tape = open ? nil : name } } label: {
                    HStack(spacing: 8) {
                        Text(roomy: name).font(.journal28())
                        Spacer(minLength: 0)
                        Text(Journal.clock(Int(minutes.wrappedValue) % 1440)).font(.journal15(700)).monospacedDigit()
                        Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).rotationEffect(.degrees(open ? 180 : 0))
                    }
                    .lineLimit(1).frame(maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(JournalPress()).accessibilityHint(open ? "Closes the times" : "Changes the time")
                end()
            }
            .frame(height: 68)
            if open {
                JournalTape(label: name, values: values, value: minutes, width: 110) { tick($0) }
                    .frame(height: 64).padding(.bottom, 12).transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Journal.rule).frame(height: 1) }
    }

    /// "11:45": the row above says am or pm, and without it the times beside it fit whole.
    private func tick(_ minutes: Double) -> String { String(Journal.clock(Int(minutes) % 1440).prefix { $0 != " " }) }

    // MARK: Saving

    private func rested() async -> Bool { (try? await Task.sleep(for: .milliseconds(500))) != nil }

    /// Bedtime sets when Close the day shows up, where the planner's day ends, and its reminder.
    private func saveBedtime() {
        guard Int(bedtime) != DayPlan.bedtime(log.root) else { return }
        log.update { $0["bedtime"] = Int(bedtime) % 1440 }
        Reminders.followBedtime(log)
        reminders = Reminders.Settings(log.root["reminders"] as? [String: Any])
    }

    private func saveMorning() {
        guard Int(morning) != reminders.morningMinutes else { return }
        reminders.morningMinutes = Int(morning)
        saveReminders(asking: false)
    }

    private func toggle(_ name: String, _ key: WritableKeyPath<Reminders.Settings, Bool>) -> some View {
        Toggle(name, isOn: Binding(get: { reminders[keyPath: key] }, set: { on in
            reminders[keyPath: key] = on
            saveReminders(asking: on)
        }))
        .toggleStyle(JournalSwitch())
    }

    private func saveReminders(asking: Bool) {
        reminders.closeMinutes = DayPlan.windDown(log.root) % 1440
        let next = reminders
        Task { @MainActor in
            if asking, !(await Reminders.requestPermission()) {
                problem = "Notifications are off for Prometheus. Turn them on in the iPhone’s Settings, under Notifications."
                reminders = Reminders.Settings(log.root["reminders"] as? [String: Any])
                return
            }
            problem = nil
            log.update { $0["reminders"] = next.dictionary }
            Reminders.schedule(next)
        }
    }

    private func setHealth(_ on: Bool) {
        health = on
        Task { @MainActor in
            if on, !(await Health.requestAccess()) {
                health = false
                problem = "Couldn’t reach Apple Health. Check the iPhone’s Settings, under Health, Data Access."
                return
            }
            problem = nil
            Health.setEnabled(on, log: log)
            if on { await Health.sync(log) }
        }
    }
}

/// Your own key for the food database, kept in the Keychain.
private struct FoodKeyPage: View {
    @Binding var toast: JournalToast?
    @State private var key = ""
    @State private var saved = FoodAPIKey.current != nil
    @State private var failed = false
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Food search shares a key with everyone else, and it runs out. A free one of your own doesn’t.")
                .font(.journal15()).lineSpacing(4).foregroundStyle(Journal.text).padding(.top, 12)
            SecureField("", text: $key, prompt: Text(saved ? "Your key is saved" : "Paste your key").foregroundStyle(Journal.text))
                .textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.password)
                .font(.journal28()).focused($typing).submitLabel(.done).onSubmit(save)
                .frame(height: 52)
                .overlay(alignment: .bottom) { Rectangle().fill(Journal.bone).frame(height: 1) }
                .accessibilityLabel("Food search key")
            Link(destination: URL(string: "https://fdc.nal.usda.gov/api-key-signup")!) {
                Label("Get a free key", systemImage: "arrow.up.right").font(.journal15(700)).foregroundStyle(Journal.bone)
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            if failed { Text("The key couldn’t be saved.").font(.journal15()).foregroundStyle(Journal.pillar("body")) }
            Spacer(minLength: 0)
            HStack {
                if saved, key.isEmpty { JournalPill(text: "Remove my key", action: remove) }
                Spacer(minLength: 0)
                JournalRound(label: "Save key", icon: .symbol("checkmark"), size: 72, action: save)
                    .opacity(key.isEmpty ? 0.3 : 1).disabled(key.isEmpty)
            }
            .padding(.bottom, 14)
        }
    }

    private func save() {
        let before = FoodAPIKey.current
        guard !key.isEmpty else { return }
        failed = !FoodAPIKey.save(key)
        guard !failed else { return }
        key = ""
        typing = false
        changed("Key saved", back: before)
    }

    private func remove() {
        let before = FoodAPIKey.current
        FoodAPIKey.remove()
        changed("Key removed", back: before)
    }

    private func changed(_ text: String, back: String?) {
        saved = FoodAPIKey.current != nil
        toast = JournalToast(text: text) {
            if let back { _ = FoodAPIKey.save(back) } else { FoodAPIKey.remove() }
            saved = FoodAPIKey.current != nil
        }
    }
}

#if DEBUG
/// Simulator checks: launch with -small and a page's name to open it over the app.
struct SmallPagePreview: ViewModifier {
    let log: NativeLog
    @State private var page: String?

    func body(content: Content) -> some View {
        content
            .task { page = UserDefaults.standard.string(forKey: "small") }
            .deckCover(isPresented: Binding(get: { page != nil }, set: { if !$0 { page = nil } })) {
                switch page {
                case "weight": WeightGoal(log: log)
                case "review": SundayReview(log: log) { _ in }
                case "schedule": TrainingSchedule(log: log, today: BodyDate.today)
                default: SettingsPage(log: log)
                }
            }
    }
}
#endif
