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

/// Edit a placed block, from Today or a planner: name, pillar, start and length.
struct BlockEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    /// The wheel's times, before the block's own length is taken off the end.
    let range: ClosedRange<Int>
    /// Calendar events keep their time and length.
    let fixed: Bool
    /// An untimed block may stay that way.
    let untimed: Bool
    let save: (String, String, Int?, Int) -> Void
    let delete: () -> Void
    @State private var name: String
    @State private var pillar: String?
    @State private var start: Int?
    @State private var length: Int?
    @State private var confirmDelete = false

    init(block: [String: Any], range: ClosedRange<Int>, save: @escaping (String, String, Int?, Int) -> Void,
         delete: @escaping () -> Void) {
        self.range = range
        self.save = save
        self.delete = delete
        fixed = PlanMath.isFixed(block)
        untimed = PlanMath.start(block) == nil
        _name = State(initialValue: block["name"] as? String ?? "")
        _pillar = State(initialValue: block["pillar"] as? String ?? "todo")
        _start = State(initialValue: PlanMath.start(block))
        _length = State(initialValue: PlanMath.length(block))
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        PSheetShell {
            PHeadlineField(text: $name)
        } content: {
            PPillarTiles(pillar: $pillar)
            if !fixed {
                PTimeWheel(start: $start, range: range.lowerBound ... max(range.lowerBound, range.upperBound - (length ?? 30)),
                           allowsNone: untimed)
                PTimeBoxes(length: $length)
            }
        } footer: {
            HStack(spacing: 10) {
                Button(confirmDelete ? "Tap again" : "Delete") {
                    if confirmDelete { delete(); dismiss() } else { confirmDelete = true }
                }
                .buttonStyle(.plain).font(.paper15()).foregroundStyle(Palette.ember).lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 12).frame(minHeight: 50).contentShape(Rectangle())
                PPrimaryButton(title: "Save", enabled: !trimmed.isEmpty) {
                    save(trimmed, pillar ?? "todo", start, length ?? 30)
                    dismiss()
                }
            }
        }
        .environment(\.colorScheme, .light)
        .ignoresSafeArea(.keyboard)
        .sensoryFeedback(.warning, trigger: confirmDelete)
    }

    /// Writes the sheet's changes onto a day's blocks. Later blocks make room, as when dragging.
    static func apply(_ blocks: inout [[String: Any]], id: String, name: String, pillar: String, start: Int?, length: Int) {
        guard let i = blocks.firstIndex(where: { PlanMath.id($0) == id }) else { return }
        blocks[i]["name"] = name
        if blocks[i]["pillar"] as? String != pillar {
            blocks[i]["pillar"] = pillar
            // The old pillar's area or trait no longer applies.
            for tag in ["area", "trait", "bodyType", "session"] { blocks[i].removeValue(forKey: tag) }
        }
        let moved = start != PlanMath.start(blocks[i]), resized = length != PlanMath.length(blocks[i])
        if moved, let start { PlanMath.move(&blocks, id: id, to: start) }
        if resized { PlanMath.resize(&blocks, id: id, to: length) }
    }
}
