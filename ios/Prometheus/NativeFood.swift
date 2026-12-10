import SwiftUI
import VisionKit

/// A food per 100 g (or 100 mL), as the catalog stores it. Custom foods carry their own id in `custom`.
struct CatalogFood: Decodable, Identifiable {
    let name: String
    let kcal: Double
    let protein: Double
    let carbs: Double
    let fat: Double
    let label: String
    let grams: Double
    let milliliters: Double?
    var custom: String? = nil
    /// A custom food saved without a weight can only be portioned in servings.
    var servingsOnly = false

    var id: String { custom ?? "\(name)|\(label)|\(kcal)" }
    var serving: Double { milliliters ?? (grams > 0 ? grams : 100) }

    init(name: String, kcal: Double, protein: Double, carbs: Double, fat: Double, label: String, grams: Double,
         milliliters: Double? = nil, custom: String? = nil) {
        self.name = name; self.kcal = kcal; self.protein = protein; self.carbs = carbs; self.fat = fat
        self.label = label; self.grams = grams; self.milliliters = milliliters; self.custom = custom
    }

    init(from decoder: Decoder) throws {
        var row = try decoder.unkeyedContainer()
        name = try row.decode(String.self)
        kcal = try row.decode(Double.self)
        protein = try row.decode(Double.self)
        carbs = try row.decode(Double.self)
        fat = try row.decode(Double.self)
        label = try row.decode(String.self)
        grams = try row.decode(Double.self)
        milliliters = row.isAtEnd ? nil : try row.decodeIfPresent(Double.self)
    }

    /// Calories for one serving, as shown on a search result.
    var servingKcal: Int { Int((kcal * serving / 100).rounded()) }
    var summary: String {
        let size = label.isEmpty || label.caseInsensitiveCompare("none") == .orderedSame ? "\(serving.formatted(.number.precision(.fractionLength(0...1)))) \(milliliters == nil ? "g" : "mL")" : label
        return "\(servingKcal) kcal · \(size)"
    }

    var units: [(String, Double)] {
        var result: [(String, Double)] = [("Servings", serving)]
        if servingsOnly { return result }
        if let cups = label.range(of: #"^\d+(\.\d+)?(?= cups?\b)"#, options: [.regularExpression, .caseInsensitive]),
           let amount = Double(label[cups]), amount > 0 {
            result.append(("Cups", serving / amount))
        }
        result.append(milliliters != nil ? ("mL", 1) : ("Grams", 1))
        return result
    }
}

enum Catalog {
    static let base = URL(string: "https://chkusiak-web.github.io/prometheus/")!

    /// Fetches a catalog file and keeps a copy on disk, so food search still works offline.
    static func fetch<Value: Decodable>(_ path: String, type: Value.Type) async throws -> Value? {
        let cached = cacheURL(path)
        do {
            let (data, response) = try await URLSession.shared.data(from: base.appendingPathComponent(path))
            if let status = (response as? HTTPURLResponse)?.statusCode {
                if status == 404 { return nil }
                guard status == 200 else { throw URLError(.badServerResponse) }
            }
            let value = try JSONDecoder().decode(type, from: data)
            if let cached {
                try? FileManager.default.createDirectory(at: cached.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: cached, options: .atomic)
            }
            return value
        } catch {
            if let cached, let data = try? Data(contentsOf: cached), let value = try? JSONDecoder().decode(type, from: data) {
                return value
            }
            throw error
        }
    }

    private static func cacheURL(_ path: String) -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("FoodCatalog", isDirectory: true)
            .appendingPathComponent(path.replacingOccurrences(of: "/", with: "_"))
    }

    static func terms(_ value: String) -> [String] {
        value.lowercased().replacingOccurrences(of: #"\boat[-\s]*milk\b"#, with: "oat milk", options: .regularExpression)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    static func matches(_ name: String, _ query: [String]) -> Bool {
        let words = terms(name)
        return query.allSatisfy { token in words.contains { $0.hasPrefix(token) } }
    }

    static func barcode(_ text: String) -> String? {
        guard [8, 12, 13, 14].contains(text.count), text.allSatisfy({ "0123456789".contains($0) })
        else { return nil }
        let value = String(text.drop(while: { $0 == "0" }))
        return value.isEmpty ? nil : value
    }
}

/// Loads the food catalog once per app run and searches it off the main thread.
private actor FoodStore {
    static let shared = FoodStore()
    private struct Entry { let food: CatalogFood; let words: [String] }
    private var basics: [Entry]?
    private var loading: Task<[Entry], Error>?
    private var products: [String: [CatalogFood]] = [:]

    /// Starts (or joins) the one-time load and word index of the basic foods.
    func prepare() async throws {
        if basics != nil { return }
        let task = loading ?? Task {
            async let legacy = Catalog.fetch("foods.json", type: [CatalogFood].self)
            async let survey = Catalog.fetch("catalog/survey.json", type: [CatalogFood].self)
            let foods = try await (legacy ?? []) + (survey ?? [])
            return foods.map { Entry(food: $0, words: Catalog.terms($0.name)) }
        }
        loading = task
        do { basics = try await task.value } catch { loading = nil; throw error }
    }

    func basicMatches(_ terms: [String]) async -> [CatalogFood] {
        guard !terms.isEmpty, let basics else { return [] }
        return basics.lazy
            .filter { entry in terms.allSatisfy { token in entry.words.contains { $0.hasPrefix(token) } } }
            .map(\.food)
            .sortedForSearch(terms)
    }

    /// Branded foods for a three-letter prefix, fetched once each.
    func productMatches(_ terms: [String], anchor: String) async throws -> [CatalogFood] {
        let key = String(anchor.prefix(3))
        let items: [CatalogFood]
        if let cached = products[key] { items = cached }
        else {
            items = try await Catalog.fetch("catalog/search/\(key).json", type: [CatalogFood].self) ?? []
            products[key] = items
        }
        return Array(items.filter { Catalog.matches($0.name, terms) }.sortedForSearch(terms).prefix(25))
    }
}

extension NativeLog {
    /// Removes a logged food and returns it with its position, so it can be put back.
    @discardableResult
    func removeFood(id: String, on date: String = BodyDate.today) -> (entry: [String: Any], index: Int)? {
        guard let index = food[date]?.firstIndex(where: { $0["id"] as? String == id }), let entry = food[date]?[index] else { return nil }
        update { root in
            var meals = food
            meals[date]?.remove(at: index)
            root["food"] = meals
        }
        return (entry, index)
    }

    func restoreFood(_ entry: [String: Any], at index: Int, on date: String = BodyDate.today) {
        update { root in
            var meals = food
            var day = meals[date] ?? []
            day.insert(entry, at: min(index, day.count))
            meals[date] = day
            root["food"] = meals
        }
    }

    func replaceFood(id: String, with entry: [String: Any], on date: String = BodyDate.today) {
        update { root in
            var meals = food
            guard let index = meals[date]?.firstIndex(where: { $0["id"] as? String == id }) else { return }
            meals[date]?[index] = entry
            root["food"] = meals
        }
    }
}

/// A short note at the bottom of the food screen, with an optional Undo.
struct FoodToast: Identifiable {
    let id = UUID()
    let text: String
    let undo: (() -> Void)?
}

struct NativeFoodView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var entering: Bool
    @State private var editingTargets = false
    let log: NativeLog
    /// Opened from Today: closing search returns to Today rather than the food dashboard.
    private let startSearching: Bool
    private let backTitle: String

    init(log: NativeLog, startSearching: Bool = false, backTitle: String = "Body") {
        self.log = log
        self.startSearching = startSearching
        self.backTitle = backTitle
        _entering = State(initialValue: startSearching)
    }
    @State private var query = ""
    @State private var basicResults: [CatalogFood] = []
    @State private var products: [CatalogFood] = []
    @State private var showAll = false
    @State private var scanning = false
    @State private var scannedCode: String?
    @State private var selection: CatalogFood?
    @State private var opening: String?
    @State private var toast: FoodToast?
    @State private var editing: LoggedFood?
    @State private var creating: FoodDraft?
    @State private var quickAdd = false
    @State private var message: String?
    @State private var loading = false
    @State private var meal = {
        switch Calendar.current.component(.hour, from: Date()) {
        case 4..<11: "Breakfast"
        case 11..<15: "Lunch"
        case 15..<21: "Dinner"
        default: "Snack"
        }
    }()

    private var recent: [[String: Any]] {
        var seen = Set<String>()
        return log.food.keys.sorted(by: >).flatMap { Array((log.food[$0] ?? []).reversed()) }.filter {
            guard let name = $0["name"] as? String, Catalog.matches(name, Catalog.terms(query)) else { return false }
            return seen.insert(name.lowercased()).inserted
        }.prefix(6).map { $0 }
    }

    /// Custom foods that match the search (all of them, newest first, when the search is empty).
    private var myFoods: [CatalogFood] {
        let terms = Catalog.terms(query)
        let foods = log.customFoods.reversed().compactMap(CatalogFood.init(custom:))
        guard !terms.isEmpty else { return Array(foods.prefix(6)) }
        return foods.filter { Catalog.matches($0.name, terms) }.sortedForSearch(terms)
    }

    private let meals = ["Breakfast", "Lunch", "Dinner", "Snack"]
    private var todayEntries: [[String: Any]] { log.food[BodyDate.today] ?? [] }
    private var remaining: Int { log.foodTarget - log.caloriesToday }
    private var macroTargets: [String: Int] {
        log.root["macroTargets"] as? [String: Int] ?? ["p": 40, "c": 30, "f": 30]
    }

    private var mealTargets: [String: Int] {
        log.root["mealTargets"] as? [String: Int] ?? ["Breakfast": 500, "Lunch": 700, "Dinner": 900, "Snack": 300]
    }

    private func entries(for meal: String) -> [[String: Any]] {
        todayEntries.filter { ($0["meal"] as? String ?? "Snack").caseInsensitiveCompare(meal) == .orderedSame }
    }

    private func calories(in entries: [[String: Any]]) -> Int {
        entries.reduce(0) { $0 + ($1["kcal"] as? Int ?? 0) }
    }

    /// What is left of the meal's own target, exactly as set in Edit targets.
    private func caloriesLeft(for meal: String) -> Int {
        min(10_000, max(0, mealTargets[meal] ?? 0)) - calories(in: entries(for: meal))
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button(entering ? "Close" : backTitle, systemImage: entering ? "xmark" : "chevron.left") {
                    if entering && !startSearching { entering = false; query = "" }
                    else { dismiss() }
                }.buttonStyle(.plain)
                Spacer()
                if entering {
                    Menu {
                        ForEach(meals, id: \.self) { item in Button(item) { meal = item } }
                    } label: {
                        Label(meal, systemImage: "chevron.down").font(.prometheusHeadline)
                    }
                    Spacer()
                    Button("Scan barcode", systemImage: "barcode.viewfinder") { scanning = true }
                        .labelStyle(.iconOnly).font(.title3).frame(width: 44, height: 44).buttonStyle(.plain)
                } else {
                    Button(editingTargets ? "Done" : "Edit targets") { editingTargets.toggle() }.buttonStyle(.plain)
                }
            }.frame(minHeight: 44)
            ScrollView {
                if entering { entryContent }
                else { dashboard }
            }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            Button {
                if entering && startSearching { dismiss(); return }
                entering.toggle()
                if !entering { query = "" }
            } label: {
                Text(entering ? "Done" : "Log food").frame(maxWidth: .infinity)
            }.buttonStyle(PrometheusPill(fill: .white, ink: Palette.ink))
        }
        .overlay(alignment: .bottom) {
            if let toast { toastView(toast).padding(.bottom, 64) }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(Palette.ink.ignoresSafeArea())
        .foregroundStyle(.white).tint(.white).environment(\.colorScheme, .dark)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .task {
            // Load and index the catalog in the background as soon as the food screen opens.
            do { try await FoodStore.shared.prepare() }
            catch where !Task.isCancelled { message = "Food catalog unavailable. Recent foods and Quick Add still work." }
            catch {}
        }
        .task(id: query) { await search() }
        .sheet(item: $selection, onDismiss: { opening = nil }) { item in
            FoodPortion(food: item, meal: meal, log: log, onAdded: added).onAppear { opening = nil }
        }
        .sheet(item: $editing) { item in
            LoggedFoodEditor(entry: item.entry, meals: meals, log: log) { removed in
                if let id = removed { remove(id) }
            }.presentationDetents([.medium, .large])
        }
        .sheet(item: $creating) { draft in
            CreateFoodView(log: log, draft: draft, onSaved: { item in
                // A new food goes straight to its portion screen, once the form has gone.
                if draft.editing == nil { Task { try? await Task.sleep(for: .milliseconds(600)); selection = item } }
            }, onDelete: deleteCustom)
        }
        .sheet(isPresented: $quickAdd) { QuickFood(query: query, meal: meal, log: log, onAdded: added) }
        .sheet(isPresented: $scanning, onDismiss: {
            guard let code = scannedCode else { return }
            scannedCode = nil
            if query == code { selection = products.first }
            else { query = code }
        }) {
            NavigationStack {
                Group {
                    if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                        BarcodeCamera { code in scannedCode = code; scanning = false }
                    } else {
                        ContentUnavailableView("Camera unavailable", systemImage: "barcode", description: Text("Enter the barcode in food search."))
                    }
                }
                .navigationTitle("Scan barcode")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { scanning = false } } }
            }
        }
    }

    /// Confirms an add with a haptic and a toast; Undo takes the entry back out.
    private func added(_ entry: [String: Any]) {
        let id = entry["id"] as? String
        show(FoodToast(text: "Added to \(entry["meal"] as? String ?? meal) · \(entry["kcal"] as? Int ?? 0) kcal") {
            if let id { log.removeFood(id: id) }
        })
    }

    /// True once a name search came back with nothing at all: offer to create the food.
    private var noMatches: Bool {
        !loading && Catalog.barcode(query) == nil && (Catalog.terms(query).max(by: { $0.count < $1.count })?.count ?? 0) >= 3
            && basicResults.isEmpty && products.isEmpty && myFoods.isEmpty && recent.isEmpty
    }

    private func edit(_ item: CatalogFood) {
        guard let id = item.custom, let food = log.customFood(id: id) else { return }
        creating = FoodDraft(facts: NutritionFacts(name: food["name"] as? String ?? "", serving: food["serving"] as? String ?? "",
            servingGrams: food["grams"] as? Double, kcal: food["kcal"] as? Double, protein: food["p"] as? Double,
            carbs: food["c"] as? Double, fat: food["f"] as? Double, fiber: food["fiber"] as? Double,
            sugar: food["sugar"] as? Double, sodium: food["sodium"] as? Double), editing: id)
    }

    private func deleteCustom(_ id: String) {
        guard let (food, index) = log.deleteCustomFood(id: id) else { return }
        show(FoodToast(text: "Deleted \(food["name"] as? String ?? "food")") { log.restoreCustomFood(food, at: index) })
    }

    /// Deletes a logged food; the toast's Undo puts it back where it was.
    private func remove(_ id: String) {
        guard let (entry, index) = log.removeFood(id: id) else { return }
        show(FoodToast(text: "Removed \(entry["name"] as? String ?? "food")") { log.restoreFood(entry, at: index) })
    }

    private func show(_ note: FoodToast) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.snappy) { toast = note }
        Task {
            try? await Task.sleep(for: .seconds(6))
            if toast?.id == note.id { withAnimation(.snappy) { toast = nil } }
        }
    }

    private func toastView(_ note: FoodToast) -> some View {
        HStack {
            Text(note.text).font(.prometheusSmallSemibold).lineLimit(2)
            Spacer()
            if let undo = note.undo {
                Button("Undo") { undo(); withAnimation(.snappy) { toast = nil } }
                    .font(.prometheusSmallBold).foregroundStyle(Palette.ember).frame(minWidth: 44, minHeight: 44)
            }
        }
        .padding(.leading, 16).padding(.trailing, 8)
        .background(Palette.charcoal, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var dashboard: some View {
        let trackedCalories = (0..<7).compactMap { offset -> Int? in
            guard let entries = log.food[BodyDate.add(BodyDate.today, days: -offset)], !entries.isEmpty else { return nil }
            return calories(in: entries)
        }
        let average = trackedCalories.isEmpty ? 0 : trackedCalories.reduce(0, +) / trackedCalories.count
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .trailing, spacing: 3) {
                // Title and the kcal number share one baseline.
                HStack(alignment: .firstTextBaseline) {
                    Text("FOOD").font(.prometheusTitle).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text(abs(remaining).formatted())
                        .font(.prometheusStat(52)).monospacedDigit()
                        .foregroundStyle(remaining < 0 ? Palette.ember : .white)
                }
                Text("kcal \(remaining < 0 ? "over" : "left") · \(log.foodTarget.formatted()) target")
                    .font(.prometheusCaption).foregroundStyle(Palette.stone)
            }
            HStack(spacing: 8) {
                macro("Protein", key: "p", kcalPerGram: 4)
                macro("Carbs", key: "c", kcalPerGram: 4)
                macro("Fat", key: "f", kcalPerGram: 9)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("7-DAY AVERAGE").font(.prometheusLabel).foregroundStyle(Palette.stone)
                HStack(alignment: .firstTextBaseline) {
                    Text(trackedCalories.isEmpty ? "–" : average.formatted()).font(.prometheusStat(36)).monospacedDigit()
                    Text("/ \(log.foodTarget.formatted()) kcal").font(.prometheusSmall).foregroundStyle(Palette.stone)
                }
                ProgressView(value: min(1, Double(average) / Double(log.foodTarget)))
                    .tint(average > log.foodTarget ? Palette.ember : .white)
            }.prometheusCard(fill: Palette.charcoal)
            if editingTargets {
                let planned = meals.reduce(0) { $0 + min(10_000, max(0, mealTargets[$1] ?? 0)) }
                let gap = log.foodTarget - planned
                Text("Meals add up to \(planned.formatted()) of \(log.foodTarget.formatted()) kcal" +
                     (gap == 0 ? "." : " · \(abs(gap).formatted()) \(gap > 0 ? "unplanned" : "over")"))
                    .font(.prometheusCaption).foregroundStyle(gap < 0 ? Palette.ember : Palette.stone)
            }
            ForEach(meals, id: \.self) { group in
                let entries = entries(for: group)
                let left = caloriesLeft(for: group)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Button { meal = group; entering = true } label: { Label(group, systemImage: "plus.circle") }
                            .buttonStyle(.plain).font(.prometheusHeadline)
                        Spacer()
                        if editingTargets {
                            Stepper("\(mealTargets[group] ?? 0) kcal", value: Binding(get: {
                                min(10_000, max(0, mealTargets[group] ?? 0))
                            }, set: { value in
                                var targets = mealTargets
                                targets[group] = value
                                guard targets.values.contains(where: { $0 > 0 }) else { return }
                                log.update { $0["mealTargets"] = targets }
                            }), in: 0...10_000, step: 50)
                            .font(.prometheusCaption)
                        } else {
                            Text("\(calories(in: entries)) kcal · \(abs(left)) \(left < 0 ? "over" : "left")")
                                .font(.prometheusCaption).foregroundStyle(left < 0 ? Palette.ember : Palette.stone)
                        }
                    }
                    ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                        HStack {
                            // Tap a logged food to change its amount or meal.
                            Button { editing = LoggedFood(entry: entry) } label: {
                                HStack {
                                    Text(entry["name"] as? String ?? "Food").font(.prometheusSmall).multilineTextAlignment(.leading)
                                    Spacer()
                                    Text("\(entry["kcal"] as? Int ?? 0)").font(.prometheusCaption.monospacedDigit()).foregroundStyle(Palette.stone)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(entry["id"] == nil)
                            if let id = entry["id"] as? String {
                                Button("Remove \(entry["name"] as? String ?? "food")", systemImage: "xmark") { remove(id) }
                                    .labelStyle(.iconOnly).buttonStyle(.plain).frame(minWidth: 30, minHeight: 35)
                            }
                        }
                    }
                }.prometheusCard(fill: Palette.charcoal)
            }
        }
    }

    private func macro(_ name: String, key: String, kcalPerGram: Double) -> some View {
        let value = todayEntries.reduce(0.0) { $0 + ($1[key] as? Double ?? 0) }
        let share = min(100, max(0, macroTargets[key] ?? 0))
        let target = Double(log.foodTarget * share) / (100 * kcalPerGram)
        return VStack(spacing: 5) {
            ZStack {
                Circle().strokeBorder(Palette.ink, lineWidth: 4)
                Circle().trim(from: 0, to: target > 0 ? min(1, max(0, value / target)) : 0)
                    .stroke(value > target ? Palette.ember : .white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(2)
                Text(value.formatted(.number.precision(.fractionLength(0))) + "g").font(.prometheusCaptionBold)
            }.frame(width: 50, height: 50)
            Text(name.uppercased()).font(.prometheusLabel)
            if editingTargets {
                Stepper("\(share)%", value: Binding(get: { share }, set: { value in
                    var targets = macroTargets
                    guard let other = ["p", "c", "f"].filter({ $0 != key }).max(by: {
                        (targets[$0] ?? 0) < (targets[$1] ?? 0)
                    }) else { return }
                    let adjusted = (targets[other] ?? 0) - (value - share)
                    guard (0...100).contains(adjusted) else { return }
                    targets[key] = value
                    targets[other] = adjusted
                    log.update { $0["macroTargets"] = targets }
                }), in: 0...100, step: 5)
                    .labelsHidden().accessibilityLabel("\(name) target").accessibilityValue("\(share) percent")
                Text("\(share)%").font(.prometheusCaption)
            } else {
                Text("of \(target.formatted(.number.precision(.fractionLength(0))))g")
                    .font(.prometheusLabel).foregroundStyle(Palette.stone)
            }
        }.frame(maxWidth: .infinity).padding(.vertical, 10).background(Palette.charcoal, in: RoundedRectangle(cornerRadius: 15))
    }

    private var entryContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.stone).accessibilityHidden(true)
                TextField("Search foods or barcode", text: $query)
                    .font(.title3.weight(.semibold)).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .frame(minHeight: 48)
                if !query.isEmpty {
                    Button("Clear search", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly).foregroundStyle(Palette.stone).frame(width: 44, height: 44).buttonStyle(.plain)
                }
            }.padding(.horizontal, 12).background(Palette.charcoal, in: RoundedRectangle(cornerRadius: 14))
            HStack(spacing: 16) {
                Button("Quick add") { quickAdd = true }
                Button("Create food") { creating = FoodDraft(facts: NutritionFacts(name: Catalog.barcode(query) == nil ? query.trimmingCharacters(in: .whitespaces) : "")) }
                Spacer()
                let left = caloriesLeft(for: meal)
                Text("\(abs(left)) \(left < 0 ? "over" : "left")")
                    .font(.prometheusCaption.monospacedDigit()).foregroundStyle(left < 0 ? Palette.ember : Palette.stone)
                    .accessibilityLabel("\(abs(left)) kcal \(left < 0 ? "over" : "left") in \(meal)")
            }.buttonStyle(.plain).font(.prometheusSmallBold).foregroundStyle(Palette.stone).frame(minHeight: 36)
            if let message { Text(message).font(.prometheusSmall).foregroundStyle(Palette.stone) }
            if noMatches {
                Button {
                    creating = FoodDraft(facts: NutritionFacts(name: query.trimmingCharacters(in: .whitespaces)))
                } label: {
                    foodRow("Create “\(query.trimmingCharacters(in: .whitespaces))”", detail: "Add your own food with its calories and macros", icon: "plus")
                }.buttonStyle(.plain)
            }
            if !myFoods.isEmpty {
                Text("MY FOODS").font(.prometheusLabel).foregroundStyle(Palette.stone)
                ForEach(myFoods) { item in
                    Button { selection = item } label: { foodRow(item.name, detail: item.summary + " · Mine", icon: "chevron.right") }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Edit", systemImage: "pencil") { edit(item) }
                            Button("Delete", systemImage: "trash", role: .destructive) { if let id = item.custom { deleteCustom(id) } }
                        }
                }
            }
            if loading { ProgressView("Searching foods") }
            if !recent.isEmpty {
                Text("RECENT").font(.prometheusLabel).foregroundStyle(Palette.stone)
                ForEach(Array(recent.enumerated()), id: \.offset) { _, entry in
                    Button {
                        var item = entry
                        item["id"] = UUID().uuidString
                        item["meal"] = meal
                        if log.addFood(item) { added(item) }
                    } label: {
                        foodRow(entry["name"] as? String ?? "Food", detail: "\(entry["kcal"] as? Int ?? 0) kcal" + (entry["custom"] != nil ? " · Mine" : ""), icon: "plus")
                    }.buttonStyle(.plain)
                }
            }
            if !basicResults.isEmpty {
                Text("BASIC FOODS").font(.prometheusLabel).foregroundStyle(Palette.stone)
                rows(Array(basicResults.prefix(showAll ? 40 : 4)))
                if basicResults.count > 4 {
                    Button(showAll ? "Show fewer" : "Show more") { showAll.toggle() }
                }
            }
            if !products.isEmpty {
                Text("BRANDED FOODS").font(.prometheusLabel).foregroundStyle(Palette.stone)
                rows(products)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rows(_ foods: [CatalogFood]) -> some View {
        ForEach(Array(foods.enumerated()), id: \.offset) { _, item in
            Button { opening = item.id; selection = item } label: {
                foodRow(item.name, detail: item.summary, icon: "chevron.right", busy: opening == item.id)
            }
                .buttonStyle(.plain)
        }
    }

    private func foodRow(_ name: String, detail: String, icon: String, busy: Bool = false) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.prometheusHeadline)
                Text(detail).font(.prometheusCaption).foregroundStyle(Palette.stone)
            }
            Spacer()
            // A spinner stands in for the chevron until the food's detail is on screen.
            if busy { ProgressView().controlSize(.small).accessibilityLabel("Opening") }
            else { Image(systemName: icon).font(.prometheusCaption).foregroundStyle(Palette.stone) }
        }.prometheusCard(fill: Palette.charcoal)
    }

    /// Searches once a word is finished (a space) or typing pauses for 400 ms. A newer query cancels this one.
    private func search() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let barcode = Catalog.barcode(text)
        let terms = Catalog.terms(text)
        guard let anchor = terms.max(by: { $0.count < $1.count }), anchor.count >= 3 || barcode != nil else {
            loading = false; showAll = false; basicResults = []; products = []; message = nil
            return
        }
        if !query.hasSuffix(" ") && barcode == nil {
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
        }
        loading = true
        defer { if !Task.isCancelled { loading = false } }
        do {
            if let barcode {
                let items = try await Catalog.fetch("catalog/barcode/\(barcode.prefix(3)).json", type: [String: CatalogFood].self)
                try Task.checkCancellation()
                showAll = false; basicResults = []; message = nil
                if let item = items?[barcode] {
                    products = [item]
                    selection = item
                } else { products = []; message = "No product found. Try a name search or Quick Add." }
            } else {
                try? await FoodStore.shared.prepare()
                let basics = await FoodStore.shared.basicMatches(terms)
                try Task.checkCancellation()
                let branded = try await FoodStore.shared.productMatches(terms, anchor: anchor)
                try Task.checkCancellation()
                showAll = false
                basicResults = basics
                products = branded
                message = products.isEmpty && basicResults.isEmpty ? "No matches. Try fewer words or Quick Add." : nil
            }
        } catch where !Task.isCancelled {
            message = "Catalog lookup unavailable. Try again or use Quick Add."
        } catch {}
    }
}

extension Sequence where Element == CatalogFood {
    /// Search order: whole foods first (see FoodRank).
    fileprivate func sortedForSearch(_ terms: [String]) -> [CatalogFood] {
        FoodRank.sorted(Array(self), terms: terms, name: \.name, kcal: \.kcal)
    }
}

private struct FoodPortion: View {
    @Environment(\.dismiss) private var dismiss
    let food: CatalogFood
    let meal: String
    let log: NativeLog
    var onAdded: ([String: Any]) -> Void = { _ in }
    @State private var unit: Int
    @State private var quantity: String

    init(food: CatalogFood, meal: String, log: NativeLog, onAdded: @escaping ([String: Any]) -> Void = { _ in }) {
        self.food = food
        self.meal = meal
        self.log = log
        self.onAdded = onAdded
        let index = food.units.firstIndex { $0.0 == "Cups" } ?? 0
        _unit = State(initialValue: index)
        _quantity = State(initialValue: (food.serving / food.units[index].1).formatted(.number.grouping(.never).precision(.fractionLength(0...4))))
    }

    private var amount: Double { (Double(quantity.replacingOccurrences(of: ",", with: ".")) ?? 0) * food.units[unit].1 }
    private var valid: Bool { amount.isFinite && amount > 0 && amount <= 100_000 }
    private var energy: Int { valid ? Int((food.kcal * amount / 100).rounded()) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button("Back", systemImage: "chevron.left") { dismiss() }.buttonStyle(.plain)
                Spacer()
                Text(meal.uppercased()).font(.prometheusLabel)
            }.frame(minHeight: 44)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(food.name.uppercased()).font(.prometheusTitle).accessibilityAddTraits(.isHeader)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(energy)").font(.prometheusStat(52)).monospacedDigit()
                        Text("kcal").font(.prometheusSmall).foregroundStyle(Palette.stone)
                    }
                    HStack(spacing: 16) {
                        Text("P \(grams(food.protein))g")
                        Text("C \(grams(food.carbs))g")
                        Text("F \(grams(food.fat))g")
                    }.font(.prometheusSmall.monospacedDigit()).foregroundStyle(Palette.stone)
                    HStack {
                        TextField("Quantity", text: $quantity).keyboardType(.decimalPad)
                            .font(.title2.monospacedDigit()).accessibilityLabel("Quantity")
                        Picker("Unit", selection: Binding(get: { unit }, set: { next in
                            if valid { quantity = (amount / food.units[next].1).formatted(.number.grouping(.never).precision(.fractionLength(0...4))) }
                            unit = next
                        })) {
                            ForEach(food.units.indices, id: \.self) { Text(food.units[$0].0).tag($0) }
                        }
                    }.prometheusCard(fill: Palette.charcoal)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.scrollDismissesKeyboard(.interactively)
            Button {
                var entry: [String: Any] = ["id": UUID().uuidString, "name": food.name, "meal": meal, "kcal": energy,
                    "p": food.protein * amount / 100, "c": food.carbs * amount / 100, "f": food.fat * amount / 100]
                entry[food.milliliters == nil ? "grams" : "milliliters"] = amount
                if let custom = food.custom { entry["custom"] = custom }
                if log.addFood(entry) { onAdded(entry); dismiss() }
            } label: {
                Text("Add to \(meal)").frame(maxWidth: .infinity)
            }.buttonStyle(PrometheusPill(fill: .white, ink: Palette.ink)).disabled(!valid).opacity(valid ? 1 : 0.5)
        }
        .padding(16).foregroundStyle(.white).tint(.white)
        .background(Palette.ink.ignoresSafeArea()).environment(\.colorScheme, .dark)
    }

    private func grams(_ perHundred: Double) -> String {
        (valid ? perHundred * amount / 100 : 0).formatted(.number.precision(.fractionLength(0...1)))
    }
}

struct LoggedFood: Identifiable {
    let entry: [String: Any]
    var id: String { entry["id"] as? String ?? UUID().uuidString }
}

/// Changes the amount or meal of a food already logged today. Amounts scale kcal and macros together.
private struct LoggedFoodEditor: View {
    @Environment(\.dismiss) private var dismiss
    let entry: [String: Any]
    let meals: [String]
    let log: NativeLog
    /// Called with the entry's id when the person deletes it, so the food screen can offer Undo.
    let onDelete: (String?) -> Void
    @State private var amount = ""
    @State private var meal = ""

    /// Grams or millilitres when the entry has them; otherwise the amount is edited as kcal.
    private var unit: (key: String, label: String)? {
        if entry["grams"] is Double { return ("grams", "g") }
        if entry["milliliters"] is Double { return ("milliliters", "mL") }
        return nil
    }
    private var original: Double {
        if let unit { return entry[unit.key] as? Double ?? 0 }
        return Double(entry["kcal"] as? Int ?? 0)
    }
    private var value: Double? {
        Double(amount.replacingOccurrences(of: ",", with: ".")).flatMap { $0 > 0 && $0 <= 100_000 ? $0 : nil }
    }
    private var scale: Double { original > 0 ? (value ?? 0) / original : 0 }
    private var energy: Int { unit == nil ? Int((value ?? 0).rounded()) : Int((Double(entry["kcal"] as? Int ?? 0) * scale).rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button("Cancel") { dismiss() }.buttonStyle(.plain)
                Spacer()
                Menu {
                    ForEach(meals, id: \.self) { item in Button(item) { meal = item } }
                } label: { Label(meal, systemImage: "chevron.down").font(.prometheusHeadline) }
            }.frame(minHeight: 44)
            Text((entry["name"] as? String ?? "Food").uppercased()).font(.prometheusTitle).lineLimit(3).minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(energy)").font(.prometheusStat(44)).monospacedDigit()
                Text("kcal").font(.prometheusSmall).foregroundStyle(Palette.stone)
            }
            HStack {
                TextField("Amount", text: $amount).keyboardType(.decimalPad).font(.title2.monospacedDigit())
                    .accessibilityLabel(unit == nil ? "Calories" : "Amount in \(unit!.label)")
                Text(unit?.label ?? "kcal").foregroundStyle(Palette.stone)
            }.prometheusCard(fill: Palette.charcoal)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Button("Delete", role: .destructive) {
                    dismiss()
                    onDelete(entry["id"] as? String)
                }.buttonStyle(PrometheusPill(fill: Palette.charcoal, ink: Palette.ember))
                Button { save() } label: { Text("Save").frame(maxWidth: .infinity) }
                    .buttonStyle(PrometheusPill(fill: .white, ink: Palette.ink))
                    .disabled(value == nil).opacity(value == nil ? 0.5 : 1)
            }
        }
        .padding(16).foregroundStyle(.white).tint(.white)
        .background(Palette.ink.ignoresSafeArea()).environment(\.colorScheme, .dark)
        .onAppear {
            meal = entry["meal"] as? String ?? "Snack"
            amount = original.formatted(.number.grouping(.never).precision(.fractionLength(0...1)))
        }
    }

    private func save() {
        guard let id = entry["id"] as? String, value != nil else { return }
        var next = entry
        next["meal"] = meal
        next["kcal"] = energy
        if let unit { next[unit.key] = value }
        for key in ["p", "c", "f"] { if let grams = entry[key] as? Double { next[key] = grams * scale } }
        log.replaceFood(id: id, with: next)
        dismiss()
    }
}

private struct QuickFood: View {
    @Environment(\.dismiss) private var dismiss
    let query: String
    let meal: String
    let log: NativeLog
    var onAdded: ([String: Any]) -> Void = { _ in }
    @State private var name = ""
    @State private var calories = ""
    private var energy: Int? { Int(calories).flatMap { (0...100_000).contains($0) ? $0 : nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button("Cancel", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly).buttonStyle(.plain).frame(width: 44, height: 44)
                Spacer()
                Text(meal.uppercased()).font(.prometheusLabel).foregroundStyle(Palette.stone)
            }
            Text("QUICK ADD").font(.prometheusTitle).accessibilityAddTraits(.isHeader)
            TextField("Food name", text: $name)
                .prometheusCard(fill: Palette.charcoal)
            TextField("Calories", text: $calories).keyboardType(.numberPad)
                .prometheusCard(fill: Palette.charcoal)
            Spacer(minLength: 8)
            Button {
                guard let energy else { return }
                let food = name.trimmingCharacters(in: .whitespacesAndNewlines)
                let entry: [String: Any] = ["id": UUID().uuidString, "name": food.isEmpty ? "Quick Add" : food, "meal": meal, "kcal": energy]
                if log.addFood(entry) { onAdded(entry); dismiss() }
            } label: {
                Text("Add to \(meal)").frame(maxWidth: .infinity)
            }.buttonStyle(PrometheusPill(fill: .white, ink: Palette.ink))
                .disabled(energy == nil).opacity(energy == nil ? 0.5 : 1)
        }
        .padding(16).foregroundStyle(.white).tint(.white)
        .background(Palette.ink.ignoresSafeArea()).environment(\.colorScheme, .dark)
        .onAppear { name = Catalog.barcode(query) == nil ? query : "" }
    }
}

private struct BarcodeCamera: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean8, .ean13, .upce])],
            qualityLevel: .balanced, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning && !context.coordinator.delivered { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let onCode: (String) -> Void
        var delivered = false
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !delivered else { return }
            for item in addedItems {
                if case .barcode(let code) = item, let value = code.payloadStringValue {
                    delivered = true
                    dataScanner.stopScanning()
                    onCode(value)
                    return
                }
            }
        }
    }
}
