import SwiftUI

struct AgendaBlock: Identifiable {
    let id: String
    let raw: [String: Any]
    init?(_ raw: [String: Any]) {
        guard let id = raw["id"] as? String else { return nil }
        self.id = id
        self.raw = raw
    }
}

struct AgendaEdit: View {
    @Environment(\.dismiss) private var dismiss
    let log: NativeLog
    var block: AgendaBlock? = nil
    let source: String
    var activity: (name: String, pillar: String, minutes: Int, tag: String, value: String)? = nil
    @State private var day = Date()
    @State private var name = ""
    @State private var pillar: String?
    @State private var length = 30
    @State private var start: Int?
    @State private var confirmRemove = false
    @State private var initialized = false

    private var destination: String { BodyDate.key(day) }
    private var title: String {
        if block != nil { return "Edit block" }
        return source == BodyDate.today ? "Add to today" : "Add to tomorrow"
    }
    private let durations = [15, 30, 45, 60, 90, 120]

    private var slots: [Int] {
        let busy = log.blocks(destination).compactMap { item -> Range<Int>? in
            guard (item["id"] as? String) != block?.id || block == nil,
                  let start = item["start"] as? Int, (0..<1680).contains(start) else { return nil }
            return start ..< (start + min(360, max(5, item["len"] as? Int ?? 30)))
        }
        let now = BodyDate.minutes(Date())
        let logicalTime = now < 240 ? now + 1440 : now
        let first = destination == BodyDate.today ? max(360, (logicalTime + 14) / 15 * 15) : 360
        let end = 1680 - length
        guard first <= end else { return [] }
        return stride(from: first, through: end, by: 15).filter { candidate in
            !busy.contains { $0.overlaps(candidate ..< (candidate + length)) }
        }.prefix(10).map { $0 }
    }

    private var suggestions: [(name: String, minutes: Int)] {
        guard let pillar else { return [] }
        var seen: Set<String> = []
        let query = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return log.dayMap.keys.sorted(by: >)
            .flatMap { log.blocks($0).reversed() }
            .filter { $0["pillar"] as? String == pillar }
            .compactMap { raw -> (String, Int)? in
                guard let title = raw["name"] as? String, !title.isEmpty,
                      query.isEmpty || title.localizedCaseInsensitiveContains(query),
                      title.caseInsensitiveCompare(query) != .orderedSame,
                      seen.insert(title.lowercased()).inserted else { return nil }
                return (title, min(360, max(5, raw["len"] as? Int ?? 30)))
            }.prefix(5).map { $0 }
    }

    private var accent: Color { Palette.pillar(pillar) }
    private var accentInk: Color { pillar == "soul" ? Palette.ink : .white }
    private var kicker: String {
        let free = slots.first.map { "next free " + AgendaEdit.timeLabel($0) } ?? "no free slots"
        return (destination == BodyDate.today ? "Today · " : TodayFormat.headDate(destination) + " · ") + free
    }

    var body: some View {
        PSheet(kicker: kicker, title: title, detents: block == nil && pillar == nil ? [.medium, .large] : [.large]) {
            PSectionLabel(text: "Pillar")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
                ForEach(["mind", "body", "soul", "todo"], id: \.self) { item in
                    Button { withAnimation(.smooth(duration: 0.2)) { pillar = item } } label: {
                        HStack(spacing: 8) {
                            Circle().fill(Palette.pillar(item)).frame(width: 8, height: 8)
                                .opacity(pillar == item ? 0 : 1)
                            Text(item == "todo" ? "To-do" : item.capitalized)
                        }.frame(maxWidth: .infinity)
                    }.buttonStyle(PrometheusTile(selected: pillar == item, fill: Palette.pillar(item),
                                                 ink: item == "soul" ? Palette.ink : .white))
                        .accessibilityAddTraits(pillar == item ? .isSelected : [])
                }
            }
            .sensoryFeedback(.selection, trigger: pillar)
            if pillar != nil {
                PField(label: "Name", text: $name, prompt: "Or write your own")
                if !suggestions.isEmpty {
                    PSectionLabel(text: "Previous blocks")
                    ForEach(suggestions, id: \.name) { item in
                        Button {
                            name = item.name
                            length = item.minutes
                        } label: {
                            HStack {
                                Text(item.name)
                                Spacer()
                                Text("\(item.minutes) min").foregroundStyle(Palette.muted)
                            }
                        }.buttonStyle(PrometheusTile(selected: name == item.name, fill: accent, ink: accentInk))
                            .accessibilityLabel(item.name)
                            .accessibilityValue("\(item.minutes) minutes")
                    }
                }
                PSectionLabel(text: "How long")
                choices(Array(Set(durations + [length])).sorted(), selected: length, label: { "\($0) min" }) { length = $0 }
                if block != nil {
                    DatePicker("Date", selection: $day, displayedComponents: .date).font(.prometheusBody)
                }
                PSectionLabel(text: destination == BodyDate.today ? "Free today" : "Free slots")
                choices(Array(Set(slots + [start].compactMap { $0 })).sorted(),
                        selected: start, label: AgendaEdit.timeLabel) { start = $0 }
                Button("Not yet") { start = nil }.buttonStyle(PrometheusTile(selected: start == nil, fill: accent, ink: accentInk))
                if block != nil {
                    HStack {
                        Button("Duplicate") { save(copy: true) }
                        Spacer()
                        Button("Remove", role: .destructive) { confirmRemove = true }.foregroundStyle(Palette.ember)
                    }.buttonStyle(.plain).font(.prometheusBody).frame(minHeight: 44)
                }
            }
        } footer: {
            if pillar != nil {
                PPrimaryButton(title: block == nil ? "Add" : "Save",
                               enabled: !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) { save(copy: false) }
            }
        }
        .confirmationDialog("Remove this block?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) {
                guard let block else { return }
                if log.updateBlocks(source, { $0.removeAll { $0["id"] as? String == block.id } }) { dismiss() }
            }
        }
        .onAppear {
            guard !initialized else { return }
            initialized = true
            day = BodyDate.date(source) ?? Date()
            start = block?.raw["start"] as? Int
            name = block?.raw["name"] as? String ?? activity?.name ?? ""
            pillar = block?.raw["pillar"] as? String ?? activity?.pillar
            length = min(360, max(5, block?.raw["len"] as? Int ?? activity?.minutes ?? 30))
        }
    }

    private func choices(_ values: [Int], selected: Int?, label: @escaping (Int) -> String,
                         action: @escaping (Int) -> Void) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 6)], spacing: 6) {
            ForEach(values, id: \.self) { value in
                Button { action(value) } label: { Text(label(value)).frame(maxWidth: .infinity) }
                    .buttonStyle(PrometheusTile(selected: selected == value, fill: accent, ink: accentInk))
                    .accessibilityAddTraits(selected == value ? .isSelected : [])
            }
        }
    }

    static func timeLabel(_ minutes: Int) -> String {
        TodayFormat.time(minutes)
    }

    private func save(copy: Bool) {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let pillar else { return }
        var next = block?.raw ?? ["done": false]
        next["name"] = title
        next["pillar"] = pillar
        next["start"] = start
        next["len"] = length
        if let activity, activity.pillar == pillar { next[activity.tag] = activity.value }
        if copy || block == nil {
            next["id"] = UUID().uuidString
            next["done"] = false
            next["doneAt"] = nil
        }
        if log.update({ data in
            var map = log.dayMap
            if let block, !copy {
                var origin = map[source] ?? [:]
                origin["blocks"] = log.blocks(source).filter { $0["id"] as? String != block.id }
                map[source] = origin
            }
            var day = map[destination] ?? [:]
            var blocks = day["blocks"] as? [[String: Any]] ?? []
            blocks.append(next)
            day["blocks"] = blocks.sorted { ($0["start"] as? Int ?? Int.max) < ($1["start"] as? Int ?? Int.max) }
            map[destination] = day
            data["days"] = map
        }) { dismiss() }
    }
}
