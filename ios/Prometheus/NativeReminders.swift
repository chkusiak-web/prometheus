import SwiftUI
import UserNotifications

// Local reminders only (no push): 8 AM plan/review, a check-in nudge every 3 waking hours with
// four one-tap mood buttons, and Close the day an hour before bed. Settings live in root["reminders"].

enum Reminders {
    static let checkInCategory = "CHECKIN"
    static let checkInHours = [11, 14, 17, 20]
    static let moods = ["Wired", "Bright", "Spent", "Easy"]

    struct Settings {
        var morning = false
        var morningMinutes = 8 * 60
        var checkIns = false
        var close = false
        var closeMinutes = 21 * 60

        init(_ value: [String: Any]?) {
            guard let value else { return }
            morning = value["morning"] as? Bool ?? false
            morningMinutes = value["morningAt"] as? Int ?? 8 * 60
            checkIns = value["checkins"] as? Bool ?? false
            close = value["close"] as? Bool ?? false
            closeMinutes = value["closeAt"] as? Int ?? 21 * 60
        }

        var dictionary: [String: Any] {
            ["morning": morning, "morningAt": morningMinutes, "checkins": checkIns, "close": close, "closeAt": closeMinutes]
        }
        var any: Bool { morning || checkIns || close }
    }

    static func registerCategories() {
        let actions = moods.map { UNNotificationAction(identifier: "mood." + $0, title: $0, options: []) }
        let category = UNNotificationCategory(identifier: checkInCategory, actions: actions, intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    /// Asks once, the first time a reminder is switched on.
    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let current = await center.notificationSettings()
        switch current.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        default: return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        }
    }

    /// "Close the day" comes an hour before bed, when Today offers it. Moves the saved reminder there.
    static func followBedtime(_ log: NativeLog) {
        var settings = Settings(log.root["reminders"] as? [String: Any])
        let minutes = DayPlan.windDown(log.root) % 1440
        guard settings.closeMinutes != minutes, log.root["reminders"] != nil else { return }
        settings.closeMinutes = minutes
        if log.update({ $0["reminders"] = settings.dictionary }) { schedule(settings) }
    }

    /// Replaces every Prometheus reminder with the ones the settings ask for.
    static func schedule(_ settings: Settings) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        func add(_ id: String, minutes: Int, title: String, body: String, category: String? = nil) {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            if let category { content.categoryIdentifier = category }
            var when = DateComponents()
            when.hour = minutes / 60
            when.minute = minutes % 60
            center.add(UNNotificationRequest(identifier: id, content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true)))
        }
        if settings.morning {
            add("morning", minutes: settings.morningMinutes, title: "Plan your day", body: "Check today’s plan and yesterday’s review.")
        }
        if settings.checkIns {
            for hour in checkInHours {
                add("checkin.\(hour)", minutes: hour * 60, title: "How are you feeling?",
                    body: "Long-press to tap a mood.", category: checkInCategory)
            }
        }
        if settings.close {
            add("close", minutes: settings.closeMinutes, title: "Close the day", body: "Rate it, plan tomorrow, sleep well.")
        }
    }

    /// A mood button on a check-in nudge: saves a quick check-in without opening the app.
    static func record(mood: String) {
        let log = NativeLog()
        log.update { root in
            var checkins = root["checkins"] as? [[String: Any]] ?? []
            checkins.append(["ts": NativeTraining.now, "day": BodyDate.today, "corner": mood, "source": "notification"])
            root["checkins"] = checkins
        }
    }
}

final class ReminderDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Reminders.registerCategories()
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.actionIdentifier
        if id.hasPrefix("mood.") { Reminders.record(mood: String(id.dropFirst(5))) }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound] }
}

/// Hero › Settings › Reminders.
struct RemindersSettings: View {
    let log: NativeLog
    @State private var settings = Reminders.Settings(nil)
    @State private var denied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PSectionLabel(text: "Reminders")
            toggle("Morning plan", isOn: $settings.morning, minutes: $settings.morningMinutes)
            toggle("Check-in nudges", meta: "11 AM, 2, 5 and 8 PM · tap a mood", isOn: $settings.checkIns)
            time("Bedtime", minutes: Binding(get: { DayPlan.bedtime(log.root) % 1440 }, set: setBedtime))
            toggle("Close the day", meta: "An hour before bed, " + TodayFormat.time(DayPlan.windDown(log.root)), isOn: $settings.close)
            if denied {
                Text("Notifications are off for Prometheus. Turn them on in iPhone Settings › Notifications.")
                    .font(.prometheusCaption).foregroundStyle(Palette.ember)
            }
        }
        .onAppear { settings = Reminders.Settings(log.root["reminders"] as? [String: Any]) }
    }

    private func toggle(_ title: String, meta: String? = nil, isOn: Binding<Bool>, minutes: Binding<Int>? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(get: { isOn.wrappedValue }, set: { on in
                isOn.wrappedValue = on
                save(askFirst: on)
            })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.prometheusSmallSemibold)
                    if let meta { Text(meta).font(.prometheusCaption).foregroundStyle(Palette.muted) }
                }
            }.tint(Palette.ember)
            if let minutes, isOn.wrappedValue {
                time("Time", minutes: Binding(get: { minutes.wrappedValue }, set: { value in
                    minutes.wrappedValue = value
                    save(askFirst: false)
                }))
            }
        }
        .padding(.vertical, 6)
    }

    private func time(_ title: String, minutes: Binding<Int>) -> some View {
        DatePicker(title, selection: Binding(get: {
            Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60, second: 0, of: Date()) ?? Date()
        }, set: { minutes.wrappedValue = BodyDate.minutes($0) }), displayedComponents: .hourAndMinute)
        .font(.prometheusSmallSemibold)
    }

    /// Bedtime sets when Close the day shows up, where the planner's day ends, and this reminder.
    private func setBedtime(_ minutes: Int) {
        log.update { $0["bedtime"] = minutes }
        Reminders.followBedtime(log)
        settings = Reminders.Settings(log.root["reminders"] as? [String: Any])
    }

    private func save(askFirst: Bool) {
        settings.closeMinutes = DayPlan.windDown(log.root) % 1440
        let next = settings
        Task { @MainActor in
            if askFirst, !(await Reminders.requestPermission()) {
                denied = true
                settings = Reminders.Settings(log.root["reminders"] as? [String: Any])
                return
            }
            denied = false
            log.update { $0["reminders"] = next.dictionary }
            Reminders.schedule(next)
        }
    }
}
