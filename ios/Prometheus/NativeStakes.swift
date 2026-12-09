import SwiftUI

// Stakes, as in the prototype: a week spoil earned by winning all 7 days, and forfeits.
// A lost day rolls a forfeit from your list the next morning, sized by misses in a row
// (1st miss Small, 2nd Medium, 3rd+ Large). Honor system.

extension NativeLog {
    static let defaultWeekSpoils = ["One dessert", "Coffee out", "Popcorn at the movies", "A bath or sauna session", "Sleep in on Sunday"]
    static let defaultForfeits: [[String]] = [["50 push-ups", "S"], ["Cold shower", "S"], ["$5 to a cause", "S"],
                                             ["10-min total plank", "M"], ["Clean the kitchen", "M"],
                                             ["Run 5K", "L"], ["Clean the bathroom", "L"]]
    static let forfeitSizes = ["S": "Small", "M": "Medium", "L": "Large"]

    private var stakes: [String: Any] { root["stakes"] as? [String: Any] ?? [:] }
    var weekSpoils: [String] { stakes["week"] as? [String] ?? Self.defaultWeekSpoils }
    var forfeitList: [[String]] { (stakes["ff"] as? [[String]] ?? Self.defaultForfeits).filter { $0.count == 2 } }

    func setStakes(week: [String]? = nil, forfeits: [[String]]? = nil) {
        update { root in
            var value = root["stakes"] as? [String: Any] ?? [:]
            if let week { value["week"] = week }
            if let forfeits { value["ff"] = forfeits }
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

    /// A day counts as lost once it is over, on or after your start date, and not won.
    func isLost(_ day: String) -> Bool {
        guard let since = root["since"] as? String, day >= since, day < BodyDate.today else { return false }
        return !dayStatus(day).won
    }

    /// Lost days in a row ending on `day`, capped at 3.
    func missesInARow(endingAt day: String) -> Int {
        var count = 0
        while count < 3, isLost(BodyDate.add(day, days: -count)) { count += 1 }
        return count
    }

    /// The forfeit for yesterday's loss, rolled once and kept.
    func forfeit(for today: String) -> [String: Any]? {
        let yesterday = BodyDate.add(today, days: -1)
        if let saved = (root["forfeits"] as? [String: [String: Any]])?[yesterday] { return saved }
        let misses = missesInARow(endingAt: yesterday)
        guard misses > 0 else { return nil }
        let size = misses <= 1 ? "S" : misses == 2 ? "M" : "L"
        let list = forfeitList
        let pick = list.filter { $0[1] == size }.randomElement() ?? list.first
        guard let pick else { return nil }
        let entry: [String: Any] = ["name": pick[0], "size": size, "misses": misses, "done": false]
        update { root in
            var all = root["forfeits"] as? [String: [String: Any]] ?? [:]
            all[yesterday] = entry
            root["forfeits"] = all
        }
        return entry
    }

    func acknowledgeForfeit(for today: String) {
        let yesterday = BodyDate.add(today, days: -1)
        update { root in
            var all = root["forfeits"] as? [String: [String: Any]] ?? [:]
            all[yesterday]?["done"] = true
            root["forfeits"] = all
        }
    }
}

/// Today: "Yesterday wasn't won" card with the rolled forfeit.
struct ForfeitCard: View {
    let log: NativeLog
    let today: String
    @State private var entry: [String: Any]?

    var body: some View {
        VStack(spacing: 0) {
            // A zero-height anchor so onAppear fires even when there is no card yet.
            Color.clear.frame(height: 0).onAppear { if entry == nil { entry = log.forfeit(for: today) } }
            if let entry, entry["done"] as? Bool != true {
                let size = entry["size"] as? String ?? "S"
                let misses = entry["misses"] as? Int ?? 1
                VStack(alignment: .leading, spacing: 8) {
                    Text("YESTERDAY WASN’T WON").font(.prometheusLabel).foregroundStyle(Palette.stone)
                    Text("Forfeit: " + (entry["name"] as? String ?? "").lowercased() + " today")
                        .font(.prometheusCondensed(26)).textCase(.uppercase).lineLimit(2).minimumScaleFactor(0.7)
                    HStack(spacing: 8) {
                        Text(NativeLog.forfeitSizes[size] ?? "Small").font(.prometheusCaptionBold)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(size == "L" ? Palette.ember : size == "M" ? Color(hex: "#FFB000") : Palette.charcoal,
                                        in: Capsule())
                            .foregroundStyle(size == "M" ? Palette.ink : .white)
                        Text(["1st", "2nd", "3rd"][min(2, max(0, misses - 1))] + " miss in a row")
                            .font(.prometheusCaption).foregroundStyle(Palette.stone)
                    }
                    Text("Rolled from your list. Honor system. Do it today.")
                        .font(.prometheusSmall).foregroundStyle(Palette.stone)
                    Button("Got it") {
                        log.acknowledgeForfeit(for: today)
                        self.entry?["done"] = true
                    }.buttonStyle(PrometheusPill(fill: .white, ink: Palette.ink))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 14).padding(.horizontal, 16)
                .background(Palette.ink, in: RoundedRectangle(cornerRadius: 22))
            }
        }
    }
}

/// Settings: edit the week spoils and forfeits lists.
struct StakesSettings: View {
    let log: NativeLog
    @State private var newSpoil = ""
    @State private var newForfeit = ""
    @State private var newSize = "S"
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
            PSectionLabel(text: "Forfeits", trailing: "Random · misses size it up")
            ForEach(Array(log.forfeitList.enumerated()), id: \.offset) { index, item in
                PRow(title: item[0], meta: NativeLog.forfeitSizes[item[1]], divided: true) {
                    PRoundAction(label: "Remove \(item[0])", systemImage: "xmark", fill: Palette.bone, ink: Palette.ink) {
                        var list = log.forfeitList
                        list.remove(at: index)
                        log.setStakes(forfeits: list); refresh += 1
                    }
                }
            }
            PFlow(spacing: 6) {
                ForEach(["S", "M", "L"], id: \.self) { size in
                    PPill(title: NativeLog.forfeitSizes[size] ?? size, on: newSize == size, color: Palette.ink) { newSize = size }
                }
            }
            HStack {
                PField(label: "Add a forfeit", text: $newForfeit, prompt: "e.g. 50 push-ups")
                PRoundAction(label: "Add forfeit", systemImage: "plus") {
                    let name = newForfeit.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty else { return }
                    log.setStakes(forfeits: log.forfeitList + [[name, newSize]]); newForfeit = ""; refresh += 1
                }
            }
            Text("Spoils are weekly. Forfeits are effort, paid the day after a loss.")
                .font(.prometheusCaption).foregroundStyle(Palette.muted)
        }
    }
}
