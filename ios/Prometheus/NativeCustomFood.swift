import SwiftUI

/// Foods the person made themselves ("Mine"). Kept in the log, so they travel with backups like everything else.
/// Each is stored per serving: name, serving, grams (optional), kcal, p, c, f, and optional fiber, sugar, sodium (mg).
extension NativeLog {
    var customFoods: [[String: Any]] { root["customFoods"] as? [[String: Any]] ?? [] }

    func customFood(id: String) -> [String: Any]? { customFoods.first { $0["id"] as? String == id } }

    @discardableResult
    func saveCustomFood(_ food: [String: Any]) -> Bool {
        update { root in
            var foods = root["customFoods"] as? [[String: Any]] ?? []
            if let index = foods.firstIndex(where: { $0["id"] as? String == food["id"] as? String }) { foods[index] = food }
            else { foods.append(food) }
            root["customFoods"] = foods
        }
    }

    /// Removes a custom food and returns it with its position, so Undo can put it back.
    @discardableResult
    func deleteCustomFood(id: String) -> (food: [String: Any], index: Int)? {
        guard let index = customFoods.firstIndex(where: { $0["id"] as? String == id }) else { return nil }
        let food = customFoods[index]
        update { root in
            var foods = root["customFoods"] as? [[String: Any]] ?? []
            foods.removeAll { $0["id"] as? String == id }
            root["customFoods"] = foods
        }
        return (food, index)
    }

    func restoreCustomFood(_ food: [String: Any], at index: Int) {
        update { root in
            var foods = root["customFoods"] as? [[String: Any]] ?? []
            foods.insert(food, at: min(index, foods.count))
            root["customFoods"] = foods
        }
    }
}

extension CatalogFood {
    /// A custom food in catalog form (per 100 g of its serving), so search, portions and logging treat it like any other.
    init?(custom food: [String: Any]) {
        guard let id = food["id"] as? String, let name = food["name"] as? String,
              let kcal = food["kcal"] as? Double else { return nil }
        let base = (food["grams"] as? Double).flatMap { $0 > 0 ? $0 : nil } ?? 100
        let per100 = 100 / base
        let serving = (food["serving"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "1 serving"
        self.init(name: name, kcal: kcal * per100, protein: (food["p"] as? Double ?? 0) * per100,
                  carbs: (food["c"] as? Double ?? 0) * per100, fat: (food["f"] as? Double ?? 0) * per100,
                  label: serving, grams: base, custom: id)
        servingsOnly = (food["grams"] as? Double ?? 0) <= 0
    }
}

/// Opens Create food: blank, prefilled (from a search, a label, a page), or editing one of "Mine".
struct FoodDraft: Identifiable {
    let id = UUID()
    var facts = NutritionFacts()
    /// Set when editing an existing custom food.
    var editing: String? = nil
}

struct CreateFoodView: View {
    @Environment(\.dismiss) private var dismiss
    let log: NativeLog
    let draft: FoodDraft
    /// Called with the saved custom food, so the caller can log it straight away.
    var onSaved: (CatalogFood) -> Void = { _ in }
    var onDelete: ((String) -> Void)? = nil

    @State private var name = ""
    @State private var serving = ""
    @State private var grams = ""
    @State private var kcal = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""
    @State private var fiber = ""
    @State private var sugar = ""
    @State private var sodium = ""
    @State private var more = false
    @State private var note: String?
    @State private var linking = false
    @State private var link = ""
    @State private var fetching: Task<Void, Never>?
    @FocusState private var linkFocused: Bool

    private func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
            .flatMap { $0.isFinite && $0 >= 0 && $0 <= 100_000 ? $0 : nil }
    }
    private var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && number(kcal) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("Cancel") { dismiss() }.buttonStyle(.plain).frame(minHeight: 44)
                Spacer()
                if let id = draft.editing, let onDelete {
                    Button("Delete", role: .destructive) { dismiss(); onDelete(id) }
                        .buttonStyle(.plain).foregroundStyle(Palette.ember).frame(minHeight: 44)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(draft.editing == nil ? "CREATE FOOD" : "EDIT FOOD").font(.prometheusTitle).accessibilityAddTraits(.isHeader)
                    sources
                    if let note { Text(note).font(.prometheusSmall).foregroundStyle(Palette.stone) }
                    field("Name", text: $name, prompt: "e.g. Mom's lasagna")
                    HStack(spacing: 10) {
                        field("Serving", text: $serving, prompt: "1 slice")
                        field("Weight (g)", text: $grams, prompt: "Optional", keyboard: .decimalPad).frame(width: 120)
                    }
                    field("Calories (kcal)", text: $kcal, prompt: "Per serving", keyboard: .decimalPad)
                    HStack(spacing: 10) {
                        field("Protein g", text: $protein, prompt: "0", keyboard: .decimalPad)
                        field("Carbs g", text: $carbs, prompt: "0", keyboard: .decimalPad)
                        field("Fat g", text: $fat, prompt: "0", keyboard: .decimalPad)
                    }
                    DisclosureGroup(isExpanded: $more) {
                        HStack(spacing: 10) {
                            field("Fiber g", text: $fiber, prompt: "–", keyboard: .decimalPad)
                            field("Sugar g", text: $sugar, prompt: "–", keyboard: .decimalPad)
                            field("Sodium mg", text: $sodium, prompt: "–", keyboard: .decimalPad)
                        }.padding(.top, 8)
                    } label: {
                        Text("Fiber, sugar, sodium").font(.prometheusSmallBold).foregroundStyle(Palette.stone)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.scrollDismissesKeyboard(.interactively)
            Button { save() } label: {
                Text(draft.editing == nil ? "Save food" : "Save changes").frame(maxWidth: .infinity)
            }.buttonStyle(PrometheusPill(fill: .white, ink: Palette.ink)).disabled(!valid).opacity(valid ? 1 : 0.5)
        }
        .padding(16).foregroundStyle(.white).tint(.white)
        .background(Palette.ink.ignoresSafeArea()).environment(\.colorScheme, .dark)
        .onAppear { fill(draft.facts) }
        .onDisappear { fetching?.cancel() }
    }

    /// Other ways to fill the form: scan a label, or read a screenshot or photo. Results fill empty fields for review.
    @ViewBuilder private var sources: some View {
        NutritionImageSources { facts in found(facts, from: "the picture") }
        if linking {
            HStack(spacing: 8) {
                TextField("Paste a link to a food page", text: $link)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($linkFocused).submitLabel(.go).onSubmit(importLink)
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(Palette.charcoal, in: RoundedRectangle(cornerRadius: 12))
                if fetching != nil { ProgressView().frame(width: 60) }
                else {
                    Button("Read", action: importLink).font(.prometheusSmallBold).frame(minWidth: 60, minHeight: 44)
                        .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        } else {
            Button {
                linking = true
                linkFocused = true
            } label: { Label("From a link", systemImage: "link") }
                .buttonStyle(PrometheusPill(fill: Palette.charcoal, ink: .white)).font(.prometheusSmallBold)
        }
    }

    /// Fetches the page and fills the form. Pages that block apps or draw with JavaScript point to the screenshot path.
    private func importLink() {
        let address = link
        fetching?.cancel()
        linkFocused = false
        note = nil
        fetching = Task {
            defer { fetching = nil }
            do {
                let facts = try await LinkImporter.load(address)
                if Task.isCancelled { return }
                found(facts, from: "that page")
            } catch LinkImporter.Failure.badLink {
                note = "That doesn't look like a web link."
            } catch {
                if Task.isCancelled { return }
                note = "Couldn't read that page. Try a screenshot instead: tap From screenshot or photo."
            }
        }
    }

    private func found(_ facts: NutritionFacts, from source: String) {
        guard facts.hasNutrition else {
            note = "Couldn't find nutrition in \(source). Try a sharper picture, or type it in."
            return
        }
        fill(facts, keep: true)
        note = "Read from \(source). Check the numbers before saving."
    }

    private func field(_ label: String, text: Binding<String>, prompt: String, keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased()).font(.prometheusLabel).foregroundStyle(Palette.stone)
            TextField(prompt, text: text).keyboardType(keyboard)
                .textInputAutocapitalization(keyboard == .default ? .sentences : .never)
                .padding(.horizontal, 12).frame(minHeight: 46)
                .background(Palette.charcoal, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    /// Fills empty fields only when `keep` is set, so a scan never wipes what was typed by hand.
    func fill(_ facts: NutritionFacts, keep: Bool = false) {
        func put(_ value: String, into field: inout String) { if !value.isEmpty && (!keep || field.isEmpty) { field = value } }
        func text(_ value: Double?) -> String { value.map { $0.formatted(.number.grouping(.never).precision(.fractionLength(0...1))) } ?? "" }
        put(facts.name, into: &name)
        put(facts.serving, into: &serving)
        put(text(facts.servingGrams), into: &grams)
        put(text(facts.kcal), into: &kcal)
        put(text(facts.protein), into: &protein)
        put(text(facts.carbs), into: &carbs)
        put(text(facts.fat), into: &fat)
        put(text(facts.fiber), into: &fiber)
        put(text(facts.sugar), into: &sugar)
        put(text(facts.sodium), into: &sodium)
        if facts.fiber != nil || facts.sugar != nil || facts.sodium != nil { more = true }
    }

    private func save() {
        guard valid, let energy = number(kcal) else { return }
        var food: [String: Any] = [
            "id": draft.editing ?? UUID().uuidString,
            "name": name.trimmingCharacters(in: .whitespaces),
            "serving": serving.trimmingCharacters(in: .whitespaces).isEmpty ? "1 serving" : serving.trimmingCharacters(in: .whitespaces),
            "kcal": energy, "p": number(protein) ?? 0, "c": number(carbs) ?? 0, "f": number(fat) ?? 0,
            "updated": ISO8601DateFormatter().string(from: Date()),
        ]
        if let value = number(grams), value > 0 { food["grams"] = value }
        if let value = number(fiber) { food["fiber"] = value }
        if let value = number(sugar) { food["sugar"] = value }
        if let value = number(sodium) { food["sodium"] = value }
        guard log.saveCustomFood(food), let item = CatalogFood(custom: food) else { return }
        dismiss()
        onSaved(item)
    }
}
