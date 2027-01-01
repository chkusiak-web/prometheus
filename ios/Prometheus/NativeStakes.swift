import SwiftUI

// Stakes: a week spoil, earned by winning all 7 days. Honor system.

extension NativeLog {
    static let defaultWeekSpoils = ["One dessert", "Coffee out", "Popcorn at the movies", "A bath or sauna session", "Sleep in on Sunday"]

    private var stakes: [String: Any] { root["stakes"] as? [String: Any] ?? [:] }
    var weekSpoils: [String] { stakes["week"] as? [String] ?? Self.defaultWeekSpoils }

    func setStakes(week: [String]) {
        update { root in
            var value = root["stakes"] as? [String: Any] ?? [:]
            value["week"] = week
            root["stakes"] = value
        }
    }

    /// This week's spoil: the one you picked, else the first on your list.
    func weekSpoil(_ monday: String) -> String? {
        (root["weekSpoil"] as? [String: String])?[monday] ?? weekSpoils.first
    }

    func rotateWeekSpoil(_ monday: String) {
        let list = weekSpoils
        guard !list.isEmpty else { return }
        let current = weekSpoil(monday) ?? list[0]
        let next = list[((list.firstIndex(of: current) ?? -1) + 1) % list.count]
        update { root in
            var all = root["weekSpoil"] as? [String: String] ?? [:]
            all[monday] = next
            root["weekSpoil"] = all
        }
    }
}

/// Settings: edit the week spoils.
struct StakesSettings: View {
    let log: NativeLog
    @State private var newSpoil = ""
    @State private var refresh = 0

    var body: some View {
        let _ = refresh
        VStack(alignment: .leading, spacing: 10) {
            PSectionLabel(text: "Week spoils", trailing: "Win all 7 days")
            ForEach(Array(log.weekSpoils.enumerated()), id: \.offset) { index, spoil in
                PRow(title: spoil, divided: true) {
                    PRoundAction(label: "Remove \(spoil)", systemImage: "xmark", fill: Palette.bone, ink: Palette.ink) {
                        var list = log.weekSpoils
                        list.remove(at: index)
                        log.setStakes(week: list); refresh += 1
                    }
                }
            }
            HStack {
                PField(label: "Add a spoil", text: $newSpoil, prompt: "e.g. Coffee out")
                PRoundAction(label: "Add spoil", systemImage: "plus") {
                    let name = newSpoil.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty else { return }
                    log.setStakes(week: log.weekSpoils + [name]); newSpoil = ""; refresh += 1
                }
            }
            Text("Win all 7 days and it's yours.")
                .font(.prometheusCaption).foregroundStyle(Palette.muted)
        }
    }
}
