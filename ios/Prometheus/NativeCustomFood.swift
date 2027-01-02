import SwiftUI
import PhotosUI
import VisionKit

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

/// Opens Create food: blank, prefilled (from a search, a label, a page), or editing one of "Mine".
struct FoodDraft: Identifiable {
    let id = UUID()
    var facts = NutritionFacts()
    /// Set when editing an existing custom food.
    var editing: String? = nil
}

/// A food of your own, per serving. Typed in, or read from a label, a photo or a web page to check over.
struct NewFood: View {
    let log: NativeLog
    let draft: FoodDraft
    /// Called with the saved food, so it can be logged straight away.
    let saved: (CatalogFood) -> Void
    let delete: (String) -> Void

    private struct Row { let name: String; let unit: String; let empty: String }
    private static let rows = [
        Row(name: "Weight", unit: " g", empty: "Optional"), Row(name: "Calories", unit: "", empty: "Needed"),
        Row(name: "Protein", unit: " g", empty: "0 g"), Row(name: "Carbs", unit: " g", empty: "0 g"), Row(name: "Fat", unit: " g", empty: "0 g"),
        Row(name: "Fiber", unit: " g", empty: "Optional"), Row(name: "Sugar", unit: " g", empty: "Optional"), Row(name: "Sodium", unit: " mg", empty: "Optional")]
    /// Places in `rows` and `values`.
    private enum Spot { static let weight = 0, calories = 1, protein = 2, carbs = 3, fat = 4, fiber = 5, sugar = 6, sodium = 7 }

    private enum Words { case name, serving }
    @FocusState private var words: Words?
    @State private var name = ""
    @State private var serving = ""
    @State private var values = Array(repeating: "", count: 8)
    @State private var spot = Spot.calories
    @State private var fresh = true
    @State private var note = ""
    @State private var reading = false
    @State private var scanning = false
    @State private var picked: PhotosPickerItem?
    @State private var linking = false
    @State private var link = ""
    @State private var fetching: Task<Void, Never>?

    private static let orange = Journal.pillar("body")
    private func number(_ index: Int) -> Double? { Double(values[index]).flatMap { (0...100_000).contains($0) ? $0 : nil } }
    private var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && number(Spot.calories) != nil }

    var body: some View {
        VStack(spacing: 0) {
            sources.padding(.horizontal, Journal.margin).padding(.top, 6)
            HStack(spacing: 12) {
                TextField("", text: $name, prompt: Text("Name").foregroundStyle(Journal.text)).font(.journal28()).tint(Self.orange)
                    .focused($words, equals: .name).submitLabel(.done).accessibilityLabel("Food name")
                if let id = draft.editing {
                    Button { delete(id) } label: {
                        Image(systemName: "trash").font(.system(size: 19, weight: .semibold)).foregroundStyle(Journal.text).frame(width: 44, height: 48)
                    }
                    .buttonStyle(JournalPress()).accessibilityLabel("Delete this food")
                }
                JournalRound(label: "Save this food", icon: .symbol("checkmark"), fill: Self.orange, ink: .white, action: save)
                    .opacity(valid ? 1 : 0.3).disabled(!valid)
            }
            .frame(height: 60).padding(.horizontal, Journal.margin).padding(.top, 10).padding(.bottom, 4)
            ScrollViewReader { reader in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        HStack {
                            Text("Serving")
                            TextField("", text: $serving, prompt: Text("1 serving").foregroundStyle(Journal.text)).multilineTextAlignment(.trailing)
                                .foregroundStyle(Journal.bone).tint(Self.orange).focused($words, equals: .serving).submitLabel(.done)
                                .accessibilityLabel("Serving size")
                        }
                        .font(.journal15(600)).foregroundStyle(Journal.text).frame(height: 48).overlay(alignment: .top) { rule }
                        ForEach(Self.rows.indices, id: \.self) { row($0).id($0) }
                    }
                    .padding(.horizontal, Journal.margin).padding(.bottom, 12)
                }
                .onChange(of: spot) { _, now in withAnimation(.smooth(duration: 0.2)) { reader.scrollTo(now) } }
            }
            if words == nil {
                NumberPad { key in
                    values[spot] = BodyLogic.typed(key, into: values[spot], fresh: fresh)
                    fresh = false
                }
            }
        }
        .onAppear {
            fill(draft.facts)
            if name.isEmpty { words = .name }
        }
        .onDisappear { fetching?.cancel() }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            reading = true
            Task {
                defer { reading = false; picked = nil }
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { found(NutritionFacts()); return }
                found(await LabelReader.read(image))
            }
        }
        .fullScreenCover(isPresented: $scanning) {
            LabelCameraSheet { image in
                scanning = false
                reading = true
                Task { found(await LabelReader.read(image)); reading = false }
            }
        }
        .alert("Paste a link to a food page", isPresented: $linking) {
            TextField("Link", text: $link).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Read it", action: readLink)
        }
    }

    private var rule: some View { Rectangle().fill(Journal.rule).frame(height: 1) }

    private func row(_ index: Int) -> some View {
        let row = Self.rows[index], on = index == spot && words == nil, value = values[index]
        return Button { words = nil; spot = index; fresh = true } label: {
            HStack {
                Text(row.name).foregroundStyle(on ? Journal.bone : Journal.text)
                Spacer()
                Text(value.isEmpty ? row.empty : value + row.unit).monospacedDigit()
                    .foregroundStyle(on || !value.isEmpty ? Journal.bone : Journal.text)
                    .padding(.horizontal, 4).padding(.vertical, 2)
                    .background(on ? TypedNumber.lit : .clear, in: RoundedRectangle(cornerRadius: 4)).padding(.trailing, -4)
            }
            .font(.journal15(600)).frame(height: 48).contentShape(Rectangle())
            .overlay(alignment: .top) { rule }
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Three ways to fill it in without typing.
    private var sources: some View {
        HStack(spacing: 12) {
            if DataScannerViewController.isSupported, DataScannerViewController.isAvailable {
                round("Scan the label", "text.viewfinder") { scanning = true }
            }
            PhotosPicker(selection: $picked, matching: .any(of: [.screenshots, .images]), photoLibrary: .shared()) { face("photo") }
                .buttonStyle(JournalPress()).accessibilityLabel("Use a photo or screenshot")
            round("Paste a link", "link") { link = ""; linking = true }
            if reading { ProgressView().tint(Journal.text).accessibilityLabel("Reading") }
            Text(note).font(.journal12(500)).foregroundStyle(Journal.text).lineLimit(3)
            Spacer(minLength: 0)
        }
        .frame(height: 48)
    }

    private func round(_ label: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { face(icon) }.buttonStyle(JournalPress()).accessibilityLabel(label)
    }

    private func face(_ icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(Journal.bone)
            .frame(width: 48, height: 48).background(Journal.card, in: Circle()).contentShape(Circle())
    }

    /// Fetches the page and fills the form. Pages that block apps point to a screenshot instead.
    private func readLink() {
        let address = link
        fetching?.cancel()
        reading = true
        fetching = Task {
            defer { reading = false }
            do {
                let facts = try await LinkImporter.load(address)
                if !Task.isCancelled { found(facts) }
            } catch LinkImporter.Failure.badLink { tell("That doesn’t look like a web link") }
            catch { if !Task.isCancelled { tell("Couldn’t read that page. Try a screenshot") } }
        }
    }

    private func tell(_ text: String) {
        note = text
        AccessibilityNotification.Announcement(text).post()
    }

    private func found(_ facts: NutritionFacts) {
        guard facts.hasNutrition else { tell("No nutrition found. Try a sharper picture"); return }
        fill(facts)
        tell("Check it over")
    }

    /// Fills empty fields only, so reading a label never wipes what you typed.
    private func fill(_ facts: NutritionFacts) {
        if name.isEmpty { name = facts.name }
        if serving.isEmpty { serving = facts.serving }
        for (index, value) in [facts.servingGrams, facts.kcal, facts.protein, facts.carbs, facts.fat, facts.fiber, facts.sugar, facts.sodium].enumerated() {
            if values[index].isEmpty, let value { values[index] = String(Portion.number((value * 10).rounded() / 10)) }
        }
    }

    private func save() {
        guard valid, let energy = number(Spot.calories) else { return }
        let size = serving.trimmingCharacters(in: .whitespaces)
        var food: [String: Any] = [
            "id": draft.editing ?? UUID().uuidString, "name": name.trimmingCharacters(in: .whitespaces),
            "serving": size.isEmpty ? "1 serving" : size, "kcal": energy,
            "p": number(Spot.protein) ?? 0, "c": number(Spot.carbs) ?? 0, "f": number(Spot.fat) ?? 0,
            "updated": ISO8601DateFormatter().string(from: Date())]
        if let value = number(Spot.weight), value > 0 { food["grams"] = value }
        for (key, index) in [("fiber", Spot.fiber), ("sugar", Spot.sugar), ("sodium", Spot.sodium)] { if let value = number(index) { food[key] = value } }
        guard log.saveCustomFood(food), let item = CatalogFood(custom: food) else { return }
        saved(item)
    }
}
