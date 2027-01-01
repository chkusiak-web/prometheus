import SwiftUI
import VisionKit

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

// The food log, written like a note: pick a meal and type "200g chicken". The day's rows, the line
// you're typing, a portion, a new food, the barcode camera and your targets all share one page.

struct FoodLog: View {
    enum Start: Equatable { case typing, resting, scanning }
    private enum Mode: Equatable { case day, make, scan, targets }

    let log: NativeLog
    @Binding var hidesTabs: Bool
    let close: () -> Void

    @State private var mode: Mode
    @State private var typing: Bool
    @State private var toast: JournalToast?
    @State private var portion: Portion?
    @State private var draft = FoodDraft()
    @FocusState private var focused: Bool
    @State private var meal = {
        switch Calendar.current.component(.hour, from: Date()) {
        case 4..<11: "Breakfast"
        case 11..<15: "Lunch"
        case 15..<21: "Dinner"
        default: "Snack"
        }
    }()

    @State private var query = ""
    @State private var local: [CatalogFood] = []
    @State private var online: [CatalogFood] = []
    @State private var searching = false
    @State private var message: String?

    private static let meals = ["Breakfast", "Lunch", "Dinner", "Snack"]
    private static let orange = Journal.pillar("body")

    init(log: NativeLog, start: Start, hidesTabs: Binding<Bool>, close: @escaping () -> Void) {
        self.log = log
        self.close = close
        _hidesTabs = hidesTabs
        _mode = State(initialValue: start == .scanning ? .scan : .day)
        _typing = State(initialValue: start == .typing)
    }

    var body: some View {
        VStack(spacing: 0) {
            JournalHeader(title, toast: $toast) {
                JournalRound(label: "Close", icon: .symbol("plus"), turned: true, action: back)
            }
            .padding(.horizontal, Journal.margin)
            switch mode {
            case .day: dayPage
            case .make:
                NewFood(log: log, draft: draft, saved: made, delete: deleteMine)
            case .scan:
                BarcodePage(found: lookUp, type: { mode = .day; startTyping() }).padding(.top, 12)
            case .targets:
                FoodTargets(log: log).padding(.horizontal, Journal.margin)
            }
        }
        .padding(.top, 5)
        .frame(maxWidth: 520).frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Journal.bone)
        // Opens the on-device store (first time: staples, then the old log moves in) and keeps custom foods in step.
        .task(id: mineSignature) { await FoodLibrary.prepare(log) }
        .task(id: searchKey) { await search() }
        .onAppear { if typing { startTyping() } }
        .onChange(of: focused) { _, now in
            if now { typing = true } else if typing, mode == .day, portion == nil { withAnimation(.smooth(duration: 0.25)) { typing = false } }
        }
        .onChange(of: typing || portion != nil || mode == .make, initial: true) { _, full in hidesTabs = full }
        .sensoryFeedback(.success, trigger: toast?.id) { _, now in now != nil }
        #if DEBUG
        .task {
            switch UserDefaults.standard.string(forKey: "food") {
            case "targets": mode = .targets
            case "make": make(named: "Grandma stew")
            case "portion":
                try? await Task.sleep(for: .seconds(1))
                if let food = await FoodLibrary.search(["chicken", "breast"]).first { ask(food, amount: 200, unit: .grams) }
            case "type":
                try? await Task.sleep(for: .seconds(1))
                query = "200g chick"
            default: break
            }
        }
        #endif
    }

    private var title: String {
        switch mode {
        case .day: "Food"
        case .make: draft.editing == nil ? "New food" : "Edit food"
        case .scan: "Scan"
        case .targets: "Targets"
        }
    }

    private func back() {
        if mode != .day { withAnimation(.smooth(duration: 0.25)) { mode = .day } }
        else if let open = portion {
            withAnimation(.smooth(duration: 0.25)) { portion = nil }
            if open.id == nil { startTyping() }
        } else if typing { query = ""; focused = false; withAnimation(.smooth(duration: 0.25)) { typing = false } }
        else { close() }
    }

    private func startTyping() {
        typing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { if typing { focused = true } }
    }

    private func say(_ text: String, undo: @escaping () -> Void) {
        withAnimation(.smooth(duration: 0.25)) { toast = JournalToast(text: text, undo: undo) }
    }

    // MARK: The day

    private var entries: [[String: Any]] { log.food[BodyDate.today] ?? [] }

    /// Today's food with the portion you're setting already in it, so every number moves as you type.
    private var live: [[String: Any]] {
        guard let portion, let changed = portion.entry else { return entries }
        guard let id = portion.id else { return entries + [changed] }
        return entries.map { $0["id"] as? String == id ? changed : $0 }
    }

    private var shownMeal: String { portion?.meal ?? meal }
    private func rows(_ meal: String) -> [[String: Any]] {
        live.filter { ($0["meal"] as? String ?? "Snack").caseInsensitiveCompare(meal) == .orderedSame }
    }

    private static func calories(_ entries: [[String: Any]]) -> Int { entries.reduce(0) { $0 + ($1["kcal"] as? Int ?? 0) } }

    private var dayPage: some View {
        VStack(spacing: 0) {
            mealTabs.padding(.horizontal, Journal.margin).padding(.top, 6)
            ScrollViewReader { reader in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        let rows = rows(shownMeal)
                        ForEach(Array(rows.enumerated()), id: \.offset) { index, entry in
                            row(entry).id(index == rows.count - 1 ? "last" : "row\(index)")
                        }
                        if typing, portion == nil {
                            line.id("line")
                            matches
                        } else if rows.isEmpty {
                            Text("Nothing logged yet").font(.journal15()).foregroundStyle(Journal.text).frame(height: 44)
                        }
                    }
                    .padding(.horizontal, Journal.margin)
                    // Room to bring the last row all the way up while you type.
                    .padding(.bottom, typing ? 220 : 16)
                }
                .scrollDismissesKeyboard(.never)
                .mask {
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16)
                    }
                }
                .onChange(of: [typing ? 1 : 0, rows(shownMeal).count, query.isEmpty ? 0 : 1, portion == nil ? 0 : 1], initial: true) { _, _ in
                    let rows = rows(shownMeal).count
                    guard typing || portion != nil, rows > 0 else { return }
                    // The last thing logged stays in view above the line.
                    let anchor: UnitPoint = portion == nil ? .top : .bottom
                    DispatchQueue.main.async { withAnimation(.smooth(duration: 0.25)) { reader.scrollTo("last", anchor: anchor) } }
                }
            }
            .padding(.top, 6)
            if let open = portion {
                PortionPanel(portion: Binding(get: { portion ?? open }, set: { portion = $0 }), meals: Self.meals, save: savePortion,
                             delete: open.id.map { id in { deleteEntry(id) } })
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                if !typing {
                    JournalRound(label: "Add food to \(meal.lowercased())", icon: .symbol("plus"), size: 72, fill: Self.orange) { toast = nil; startTyping() }
                        .padding(.vertical, 12)
                }
                strip.padding(.horizontal, Journal.margin).padding(.top, 4).padding(.bottom, typing ? 8 : 10)
            }
        }
    }

    private var mealTabs: some View {
        HStack(alignment: .top) {
            ForEach(Self.meals, id: \.self) { name in
                let left = FoodTargets.meal(name, log) - Self.calories(rows(name)), on = name == shownMeal
                Button {
                    if portion != nil { portion?.meal = name } else { meal = name }
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name).font(.journal28()).foregroundStyle(on ? Journal.bone : Journal.text)
                        Text("\(abs(left).formatted()) \(left < 0 ? "over" : "left")").font(.journal12()).foregroundStyle(Journal.text)
                            .monospacedDigit()
                    }
                    .lineLimit(1).minimumScaleFactor(0.7).frame(minHeight: 50).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                if name != Self.meals.last { Spacer(minLength: 4) }
            }
        }
        .sensoryFeedback(.selection, trigger: shownMeal)
    }

    private func row(_ entry: [String: Any]) -> some View {
        let id = entry["id"] as? String, name = entry["name"] as? String ?? "Food"
        let on = portion != nil && (id == portion?.id || id == Portion.pending)
        return Button {
            guard portion?.id != nil || portion == nil, let id, let saved = entries.first(where: { $0["id"] as? String == id }) else { return }
            toast = nil
            query = ""
            withAnimation(.smooth(duration: 0.25)) { portion = Portion(logged: saved, id: id); typing = false }
            focused = false
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(roomy: name).font(.journal28()).foregroundStyle(on ? Self.orange : Journal.bone)
                    Text(Portion.amount(of: entry)).font(.journal12(500)).foregroundStyle(Journal.text)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Text((entry["kcal"] as? Int ?? 0).formatted()).font(.journal28()).monospacedDigit().foregroundStyle(on ? Self.orange : Journal.bone)
            }
            .frame(minHeight: 60).contentShape(Rectangle())
            .overlay(alignment: .bottom) { Rectangle().fill(Journal.rule).frame(height: 1) }
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityHint("Changes its amount or meal")
    }

    /// Calories left, then the three macros, each over its bar. Opens the targets.
    private var strip: some View {
        let target = log.foodTarget, eaten = Self.calories(live), left = target - eaten
        let whole = ["Breakfast", "Lunch", "Dinner"].allSatisfy { !rows($0).isEmpty }, onTarget = whole && abs(left) <= 50
        return Button { focused = false; typing = false; toast = nil; withAnimation(.smooth(duration: 0.25)) { mode = .targets } } label: {
            GeometryReader { space in
                let unit = (space.size.width - 42) / 4.5
                HStack(alignment: .top, spacing: 14) {
                    meter(onTarget ? "On target" : abs(left).formatted(), onTarget ? "\(eaten.formatted()) cal" : left < 0 ? "cal over" : "cal left",
                          Double(eaten) / Double(target), onTarget ? Color(hex: "#22C07A") : Self.orange).frame(width: unit * 1.5)
                    ForEach(FoodTargets.macros, id: \.key) { macro in
                        let value = live.reduce(0.0) { $0 + ($1[macro.key] as? Double ?? Double($1[macro.key] as? Int ?? 0)) }
                        meter(Int(value.rounded()).formatted() + "g", macro.name.lowercased(), value / max(1, FoodTargets.grams(macro.key, log)), Journal.bone)
                            .frame(width: unit)
                    }
                }
            }
            .frame(height: 58).contentShape(Rectangle())
        }
        .buttonStyle(JournalPress()).accessibilityElement(children: .combine).accessibilityHint("Opens your targets")
    }

    private func meter(_ value: String, _ label: String, _ share: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(roomy: value).font(.journal28()).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
            Capsule().fill(Journal.rule).frame(height: 5).overlay(alignment: .leading) {
                GeometryReader { Capsule().fill(color).frame(width: $0.size.width * min(1, max(0, share))) }
            }
            Text(label).font(.journal12()).foregroundStyle(Journal.text).lineLimit(1)
        }
        .animation(.smooth(duration: 0.4), value: share)
    }

    // MARK: The line you type

    private var typed: FoodLine { FoodLine(query) }
    private var barcode: String? { Catalog.barcode(query.trimmingCharacters(in: .whitespaces)) }

    private struct Hit: Identifiable {
        let food: CatalogFood
        let source: String
        var id: String { food.id + source }
    }

    /// Foods you've logged, then your own, then the rest on the phone, then online.
    private var hits: [Hit] {
        let kinds = local.map { Hit(food: $0, source: $0.custom != nil ? "mine" : $0.used > 0 ? "recent" : "") }
        return kinds.filter { $0.food.used > 0 } + kinds.filter { $0.food.used <= 0 && $0.food.custom != nil }
            + kinds.filter { $0.food.used <= 0 && $0.food.custom == nil } + online.map { Hit(food: $0, source: "online") }
    }

    /// What the line itself would add: the best match, or plain calories.
    private enum Top { case food(CatalogFood), calories(String, Int) }

    private var top: Top? {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, barcode == nil else { return nil }
        if typed.isCalories, let amount = typed.amount { return amount <= 10_000 ? .calories("Just calories", Int(amount.rounded())) : nil }
        if let hit = hits.first { return .food(hit.food) }
        // "leftover curry 450": a name and its calories.
        guard !searching, let split = text.range(of: #"\s+\d+$"#, options: .regularExpression), let value = Int(text[split].trimmingCharacters(in: .whitespaces)),
              value <= 10_000 else { return nil }
        let name = String(text[..<split.lowerBound])
        return .calories(name.prefix(1).uppercased() + name.dropFirst(), value)
    }

    /// The portion the typed amount means for a food, or the food's usual serving.
    private func measure(_ food: CatalogFood) -> Portion { Portion(food: food, amount: typed.amount, unit: typed.unit, meal: meal) }

    private var line: some View {
        let top = top
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .leading) {
                    HStack(spacing: 0) {
                        Text(query).opacity(0)
                        Text(ghost(top)).foregroundStyle(Journal.text)
                    }
                    .lineLimit(1).fixedSize().frame(maxWidth: .infinity, alignment: .leading).clipped().accessibilityHidden(true)
                    TextField("", text: $query).focused($focused).tint(Self.orange).autocorrectionDisabled()
                        .textInputAutocapitalization(.never).submitLabel(.done).onSubmit { if let top { commit(top) } else { startTyping() } }
                        .accessibilityLabel("What did you eat?")
                }
                .font(.journal28()).frame(height: 36)
                Text(under(top)).font(.journal12(500)).foregroundStyle(Journal.text).lineLimit(1)
            }
            if let top {
                Button { commit(top) } label: {
                    Text(energy(top).formatted()).font(.journal28()).monospacedDigit().foregroundStyle(Self.orange).frame(minHeight: 48).contentShape(Rectangle())
                }
                .buttonStyle(JournalPress()).accessibilityLabel("Add this, \(energy(top)) calories")
            } else if query.isEmpty {
                Button { focused = false; typing = false; toast = nil; withAnimation(.smooth(duration: 0.25)) { mode = .scan } } label: {
                    Image(systemName: "barcode.viewfinder").font(.system(size: 26, weight: .medium)).frame(width: 48, height: 48).contentShape(Rectangle())
                }
                .buttonStyle(JournalPress()).padding(.trailing, -10).accessibilityLabel("Scan a barcode")
            } else if searching {
                ProgressView().tint(Journal.text)
            }
        }
        .frame(minHeight: 60)
        .overlay(alignment: .bottom) { Rectangle().fill(Self.orange).frame(height: 1) }
    }

    private func ghost(_ top: Top?) -> String {
        if query.isEmpty { return "Add food" }
        guard case .food(let food)? = top else { return "" }
        return FoodLine.completion(of: query, with: food.name) ?? ""
    }

    private func energy(_ top: Top) -> Int {
        switch top {
        case .food(let food): measure(food).calories
        case .calories(_, let value): value
        }
    }

    private func under(_ top: Top?) -> String {
        if query.isEmpty { return "2 eggs, 200g chicken, or just 450" }
        switch top {
        case .food(let food):
            let portion = measure(food)
            let name = FoodLine.completion(of: query, with: food.name) == nil ? food.name + ", " : ""
            return name + portion.words + ", " + portion.macros
        case .calories: return "Calories only"
        case nil: return searching ? "Searching" : message ?? (query.count < 2 ? "Keep typing" : "Not found. Add its calories, or create it")
        }
    }

    private func commit(_ top: Top) {
        switch top {
        case .food(let food): ask(food, amount: typed.amount, unit: typed.unit)
        case .calories(let name, let value):
            add(["id": UUID().uuidString, "name": name == "Just calories" ? "Quick add" : name, "meal": meal, "kcal": value])
        }
    }

    // MARK: Other matches

    @ViewBuilder private var matches: some View {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            let again = recent, mine = log.customFoods.reversed().compactMap(CatalogFood.init(custom:)).prefix(6)
            if !again.isEmpty || !mine.isEmpty { heading("Recent and yours") }
            ForEach(Array(again.enumerated()), id: \.offset) { _, entry in
                match(entry["name"] as? String ?? "Food", Portion.amount(of: entry), entry["kcal"] as? Int ?? 0, icon: "plus") { addAgain(entry) }
            }
            ForEach(Array(mine)) { food in option(Hit(food: food, source: "mine")) }
        } else {
            let others = hits.dropFirst()
            if !others.isEmpty { heading("Or") }
            ForEach(others.prefix(40)) { option($0) }
            if top == nil, !searching, barcode == nil, text.count > 2 {
                match("Create “\(text)”", "Your own food, with its calories and macros", nil, icon: "plus") { make(named: text.prefix(1).uppercased() + text.dropFirst()) }
            } else if !hits.isEmpty, !searching, text.count > 2 {
                match("Create a new food", "Your own, with its calories and macros", nil, icon: "plus") { make(named: typed.name.prefix(1).uppercased() + typed.name.dropFirst()) }
            }
            if searching, top != nil { ProgressView().tint(Journal.text).frame(maxWidth: .infinity).frame(height: 44) }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.journal12()).foregroundStyle(Journal.text).padding(.top, 12).accessibilityAddTraits(.isHeader)
    }

    private func option(_ hit: Hit) -> some View {
        let portion = measure(hit.food)
        return match(hit.food.name, portion.words + (hit.source.isEmpty ? "" : ", " + hit.source), portion.calories, icon: "chevron.right") {
            ask(hit.food, amount: typed.amount, unit: typed.unit)
        }
        .contextMenu {
            if let id = hit.food.custom {
                Button("Edit", systemImage: "pencil") { edit(id) }
                Button("Delete", systemImage: "trash", role: .destructive) { deleteMine(id) }
            }
        }
    }

    private func match(_ name: String, _ detail: String, _ calories: Int?, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.journal15(600)).foregroundStyle(Journal.bone)
                    Text(detail).font(.journal12(500)).foregroundStyle(Journal.text)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if let calories { Text(calories.formatted()).font(.journal15(600)).monospacedDigit().foregroundStyle(Journal.bone) }
                Image(systemName: icon).font(.system(size: 15, weight: .bold)).foregroundStyle(Self.orange).frame(width: 22)
            }
            .frame(minHeight: 48).contentShape(Rectangle())
            .overlay(alignment: .bottom) { Rectangle().fill(Journal.rule).frame(height: 1) }
        }
        .buttonStyle(JournalPress()).accessibilityElement(children: .combine)
    }

    /// The last six different things you logged, ready to add again as they were.
    private var recent: [[String: Any]] {
        var seen = Set<String>()
        return log.food.keys.sorted(by: >).prefix(60).lazy.flatMap { Array((log.food[$0] ?? []).reversed()) }.filter {
            guard let name = $0["name"] as? String else { return false }
            return seen.insert(name.lowercased()).inserted
        }.prefix(6).map { $0 }
    }

    // MARK: Adding and changing

    private func ask(_ food: CatalogFood, amount: Double? = nil, unit: FoodLine.Unit = .servings) {
        toast = nil
        withAnimation(.smooth(duration: 0.25)) {
            mode = .day
            portion = Portion(food: food, amount: amount, unit: unit, meal: meal)
            typing = false
        }
        focused = false
    }

    private func add(_ entry: [String: Any]) {
        guard log.addFood(entry) else { return }
        query = ""
        let id = entry["id"] as? String ?? ""
        say("Added \((entry["kcal"] as? Int ?? 0).formatted()) cal") { log.removeFood(id: id) }
    }

    private func addAgain(_ entry: [String: Any]) {
        var item = entry
        item["id"] = UUID().uuidString
        item["meal"] = meal
        add(item)
        if let food = FoodDatabase.food(fromLogged: item) { Task.detached { try? await FoodDatabase.shared.remember(food) } }
    }

    private func savePortion() {
        guard let portion, var entry = portion.entry else { return }
        meal = portion.meal
        if let id = portion.id {
            guard let before = entries.first(where: { $0["id"] as? String == id }) else { return }
            log.replaceFood(id: id, with: entry)
            withAnimation(.smooth(duration: 0.25)) { self.portion = nil }
            say("Changed") { log.replaceFood(id: id, with: before) }
        } else {
            entry["id"] = UUID().uuidString
            add(entry)
            // Logged foods are cached on the phone: there offline, and first in search next time.
            if let food = portion.food { Task.detached { try? await FoodDatabase.shared.remember(food) } }
            withAnimation(.smooth(duration: 0.25)) { self.portion = nil }
            startTyping()
        }
    }

    private func deleteEntry(_ id: String) {
        guard let (entry, index) = log.removeFood(id: id) else { return }
        withAnimation(.smooth(duration: 0.25)) { portion = nil }
        say("Deleted") { log.restoreFood(entry, at: index) }
    }

    // MARK: Your own foods

    private func make(named name: String) {
        draft = FoodDraft(facts: NutritionFacts(name: name))
        toast = nil
        focused = false
        typing = false
        withAnimation(.smooth(duration: 0.25)) { mode = .make }
    }

    private func edit(_ id: String) {
        guard let food = log.customFood(id: id) else { return }
        draft = FoodDraft(facts: NutritionFacts(name: food["name"] as? String ?? "", serving: food["serving"] as? String ?? "",
            servingGrams: food["grams"] as? Double, kcal: food["kcal"] as? Double, protein: food["p"] as? Double,
            carbs: food["c"] as? Double, fat: food["f"] as? Double, fiber: food["fiber"] as? Double,
            sugar: food["sugar"] as? Double, sodium: food["sodium"] as? Double), editing: id)
        toast = nil
        focused = false
        typing = false
        withAnimation(.smooth(duration: 0.25)) { mode = .make }
    }

    private func made(_ food: CatalogFood) {
        query = ""
        if draft.editing == nil { ask(food) } else { withAnimation(.smooth(duration: 0.25)) { mode = .day }; startTyping() }
    }

    private func deleteMine(_ id: String) {
        guard let (food, index) = log.deleteCustomFood(id: id) else { return }
        withAnimation(.smooth(duration: 0.25)) { mode = .day }
        say("Deleted") { log.restoreCustomFood(food, at: index) }
    }

    /// Changes whenever a custom food is added, edited or deleted, so the store mirrors them.
    private var mineSignature: String {
        log.customFoods.map { "\($0["id"] as? String ?? "")@\($0["updated"] ?? "")" }.joined(separator: ",")
    }

    // MARK: Searching

    private func lookUp(_ code: String) {
        query = code
        withAnimation(.smooth(duration: 0.25)) { mode = .day }
        startTyping()
    }

    private var searchKey: String { barcode ?? typed.name.lowercased() }

    /// Searches on-device foods at once, then (when typing pauses for 400 ms) USDA and Open Food Facts
    /// in parallel, merged below the local results. A newer query cancels this one.
    private func search() async {
        message = nil
        if let barcode {
            local = []; online = []; searching = true
            defer { if !Task.isCancelled { searching = false } }
            if let known = try? await FoodDatabase.shared.food(barcode: barcode) { scanned(known); return }
            do {
                let found = try await OnlineFoods.barcode(barcode)
                try Task.checkCancellation()
                if let found { scanned(found) } else { message = "No product found. Type its name instead" }
            } catch where !Task.isCancelled {
                message = OnlineFoods.isOffline(error) ? "Offline. Type its name instead" : "Couldn’t look that up. Type its name instead"
            } catch {}
            return
        }
        let text = typed.name, terms = Catalog.terms(text)
        guard let anchor = terms.max(by: { $0.count < $1.count }), anchor.count >= 2, !typed.isCalories else {
            searching = false; local = []; online = []
            return
        }
        let found = await FoodLibrary.search(terms)
        guard !Task.isCancelled else { return }
        local = found
        online = OnlineFoods.dedupe(online.filter { Catalog.matches($0.name, terms) }, against: found)
        guard anchor.count >= 3 else { online = []; searching = false; return }
        searching = true
        do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
        let result = await OnlineFoods.search(text)
        guard !Task.isCancelled else { return }
        let ranked = FoodRank.sorted(result.foods, terms: terms, name: \.name, kcal: \.kcal)
        online = Array(OnlineFoods.dedupe(ranked, against: found).prefix(25))
        searching = false
        if result.offline { message = "Offline. Only foods on this phone" }
        else if result.rateLimited { message = "Online search is busy. Add your free key in Settings" }
    }

    private func scanned(_ food: CatalogFood) {
        query = ""
        ask(food)
    }
}

// MARK: How much

/// How much of a food: a new one, or one already logged.
struct Portion {
    static let pending = "pending"

    let food: CatalogFood?
    /// The logged entry being changed; nil for a new one.
    let id: String?
    private let original: [String: Any]
    /// Each unit and its grams (or mL). Calories when there's nothing to measure.
    let units: [(name: String, size: Double)]
    private(set) var unit: Int
    var text: String
    /// The number was filled in for you, and the next key replaces it.
    var fresh = true
    var meal: String

    init(food: CatalogFood, amount: Double?, unit: FoodLine.Unit, meal: String) {
        self.food = food
        id = nil
        original = [:]
        let units = food.units.map { (name: $0.0.lowercased(), size: $0.1) }
        self.units = units
        self.meal = meal
        func find(_ names: [String]) -> Int? { units.firstIndex { names.contains($0.name) } }
        if let amount {
            let wanted = switch unit {
            case .cups: find(["cups"])
            case .grams: find(["grams", "ml"])
            case .servings: 0
            }
            self.unit = wanted ?? 0
            text = Self.number(amount)
        } else {
            self.unit = find(["cups"]) ?? 0
            text = Self.number(food.serving / units[self.unit].size)
        }
    }

    init(logged entry: [String: Any], id: String) {
        food = nil
        self.id = id
        original = entry
        meal = entry["meal"] as? String ?? "Snack"
        unit = 0
        if let (amount, base) = Self.measured(entry) {
            if let name = entry["unit"] as? String, let size = entry["unitSize"] as? Double, size > 0, name != base {
                units = [(name, size), (base, 1)]
            } else { units = [(base, 1)] }
            text = Self.number(amount / units[0].size)
        } else {
            units = [("calories", 1)]
            text = "\(entry["kcal"] as? Int ?? 0)"
        }
    }

    private static func measured(_ entry: [String: Any]) -> (Double, String)? {
        if let grams = entry["grams"] as? Double, grams > 0 { return (grams, "grams") }
        if let ml = entry["milliliters"] as? Double, ml > 0 { return (ml, "ml") }
        return nil
    }

    static func number(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...(value >= 100 ? 0 : 2))).locale(Locale(identifier: "en_US")))
    }

    private var count: Double { Double(text) ?? 0 }
    private var amount: Double { count * units[unit].size }
    var valid: Bool { amount.isFinite && amount > 0 && amount <= 100_000 }

    mutating func pick(_ index: Int) {
        if valid { text = Self.number(amount / units[index].size) }
        unit = index
        fresh = true
    }

    /// What gets saved, or nil while the amount is empty.
    var entry: [String: Any]? {
        guard valid else { return nil }
        var next = original
        next["meal"] = meal
        if let food {
            next["id"] = Self.pending
            next["name"] = food.name
            next["kcal"] = Int((food.kcal * amount / 100).rounded())
            next["p"] = food.protein * amount / 100
            next["c"] = food.carbs * amount / 100
            next["f"] = food.fat * amount / 100
            next[food.milliliters == nil ? "grams" : "milliliters"] = amount
            if let custom = food.custom { next["custom"] = custom }
            if !food.origin.isEmpty { next["origin"] = food.origin }
        } else if let (before, base) = Self.measured(original) {
            let scale = amount / before
            next[base == "ml" ? "milliliters" : "grams"] = amount
            next["kcal"] = Int((Double(original["kcal"] as? Int ?? 0) * scale).rounded())
            for key in ["p", "c", "f"] { if let grams = original[key] as? Double { next[key] = grams * scale } }
        } else { next["kcal"] = Int(amount.rounded()) }
        if units[unit].name != "calories" {
            next["unit"] = units[unit].name
            next["unitSize"] = units[unit].size
        }
        return next
    }

    var calories: Int { entry?["kcal"] as? Int ?? 0 }
    var name: String { food?.name ?? original["name"] as? String ?? "Food" }
    var words: String { Self.words(count, units[unit].name) }
    var macros: String { entry.map(Self.macros) ?? "" }

    static func macros(_ entry: [String: Any]) -> String {
        [("P", "p"), ("C", "c"), ("F", "f")].compactMap { letter, key in (entry[key] as? Double).map { "\(letter) \(Int($0.rounded()))" } }.joined(separator: "  ")
    }

    private static func words(_ count: Double, _ unit: String) -> String {
        switch unit {
        case "grams": number(count) + " g"
        case "ml": number(count) + " mL"
        case "calories": "Calories only"
        default: number(count) + " " + (abs(count - 1) < 0.005 ? String(unit.dropLast()) : unit)
        }
    }

    /// A logged row's small line: "2 cups", "350 g" or "Calories only".
    static func amount(of entry: [String: Any]) -> String {
        guard let (amount, base) = measured(entry) else { return "Calories only" }
        if let unit = entry["unit"] as? String, let size = entry["unitSize"] as? Double, size > 0 { return words(amount / size, unit) }
        return words(amount, base)
    }
}

/// The portion over the number keys: name, meal, amount, unit and a check.
private struct PortionPanel: View {
    @Binding var portion: Portion
    let meals: [String]
    let save: () -> Void
    let delete: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(roomy: portion.name).font(.journal28()).lineLimit(1).truncationMode(.tail)
                        Text("\(portion.calories.formatted()) cal" + (portion.macros.isEmpty ? "" : ",  " + portion.macros))
                            .font(.journal12()).foregroundStyle(Journal.text).monospacedDigit()
                    }
                    Spacer(minLength: 0)
                    Menu {
                        ForEach(meals, id: \.self) { name in Button(name) { portion.meal = name } }
                    } label: {
                        HStack(spacing: 4) {
                            Text(portion.meal).font(.journal15(700))
                            Image(systemName: "chevron.down").font(.system(size: 11, weight: .heavy))
                        }
                        .foregroundStyle(Journal.bone).frame(height: 44).contentShape(Rectangle())
                    }
                    .fixedSize().padding(.top, -4).accessibilityLabel("Meal").accessibilityValue(portion.meal)
                }
                HStack(spacing: 12) {
                    TypedNumber(text: portion.text, fresh: portion.fresh, caret: true).fixedSize()
                        .accessibilityLabel("Amount").accessibilityValue(portion.words)
                    HStack(spacing: 14) {
                        ForEach(portion.units.indices, id: \.self) { index in
                            Button { portion.pick(index) } label: {
                                Text(portion.units[index].name == "ml" ? "mL" : portion.units[index].name).font(.journal15(700))
                                    .foregroundStyle(index == portion.unit ? Journal.bone : Journal.text).lineLimit(1).fixedSize()
                                    .frame(height: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(index == portion.unit ? .isSelected : [])
                        }
                    }
                    Spacer(minLength: 0)
                    if let delete {
                        Button(action: delete) {
                            Image(systemName: "trash").font(.system(size: 19, weight: .semibold)).foregroundStyle(Journal.text)
                                .frame(width: 44, height: 48).contentShape(Rectangle())
                        }
                        .buttonStyle(JournalPress()).accessibilityLabel("Delete this food")
                    }
                    JournalRound(label: portion.id == nil ? "Add to \(portion.meal)" : "Save the amount", icon: .symbol("checkmark"),
                                 fill: Journal.pillar("body"), ink: .white, action: save)
                        .opacity(portion.valid ? 1 : 0.3).disabled(!portion.valid)
                }
                .frame(height: 76)
            }
            .padding(.horizontal, Journal.margin).padding(.top, 14)
            .overlay(alignment: .top) { Rectangle().fill(Journal.rule).frame(height: 1) }
            NumberPad { key in
                portion.text = BodyLogic.typed(key, into: portion.text, fresh: portion.fresh, decimals: portion.units[portion.unit].name == "calories" ? 0 : 2)
                portion.fresh = false
            }
        }
        .background(Journal.ink)
    }
}

// MARK: Targets

/// Calories for each meal and the share of each macro, stepped up and down.
struct FoodTargets: View {
    let log: NativeLog

    static let macros: [(key: String, name: String, perGram: Double)] = [("p", "Protein", 4), ("c", "Carbs", 4), ("f", "Fat", 9)]
    private static let meals = ["Breakfast", "Lunch", "Dinner", "Snack"]

    static func meals(_ log: NativeLog) -> [String: Int] {
        log.root["mealTargets"] as? [String: Int] ?? ["Breakfast": 500, "Lunch": 700, "Dinner": 900, "Snack": 300]
    }
    static func meal(_ name: String, _ log: NativeLog) -> Int { min(10_000, max(0, meals(log)[name] ?? 0)) }
    private static func shares(_ log: NativeLog) -> [String: Int] { log.root["macroTargets"] as? [String: Int] ?? ["p": 40, "c": 30, "f": 30] }
    private static func share(_ key: String, _ log: NativeLog) -> Int { min(100, max(0, shares(log)[key] ?? 0)) }
    static func grams(_ key: String, _ log: NativeLog) -> Double {
        Double(log.foodTarget * share(key, log)) / (100 * (macros.first { $0.key == key }?.perGram ?? 4))
    }

    var body: some View {
        let planned = Self.meals.reduce(0) { $0 + Self.meal($1, log) }, gap = log.foodTarget - planned
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    number(log.foodTarget.formatted(), "calories a day", Journal.pillar("body"), .leading)
                    Spacer()
                    number(average.map { $0.formatted() } ?? "–", "7-day average", Journal.bone, .trailing)
                }
                .frame(minHeight: 72)
                ForEach(Self.meals, id: \.self) { name in
                    row(name, Self.meal(name, log).formatted(), "cal") { up in step(name, up) }
                }
                Text(gap == 0 ? "The meals add up to your day" : gap < 0 ? "\((-gap).formatted()) calories too many across your meals"
                     : "\(gap.formatted()) calories not given to a meal yet")
                    .font(.journal15(600)).foregroundStyle(gap < 0 ? Journal.pillar("body") : Journal.text).frame(height: 44)
                ForEach(Self.macros, id: \.key) { macro in
                    row(macro.name, "\(Int(Self.grams(macro.key, log).rounded()))g", "\(Self.share(macro.key, log))%") { up in swing(macro.key, up) }
                }
            }
            .padding(.bottom, 12)
        }
        .scrollBounceBehavior(.basedOnSize).padding(.top, 12)
        .sensoryFeedback(.selection, trigger: Self.meals(log)).sensoryFeedback(.selection, trigger: Self.shares(log))
    }

    private func number(_ value: String, _ label: String, _ color: Color, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 0) {
            Text(value).font(.journal42).monospacedDigit().foregroundStyle(color)
            Text(label).font(.journal12()).foregroundStyle(Journal.text)
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ name: String, _ value: String, _ unit: String, step: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 0) {
            Text(name).font(.journal28()).lineLimit(1)
            Spacer(minLength: 0)
            button("minus", 48, "Less for \(name)") { step(false) }
            VStack(spacing: 0) {
                Text(value).font(.journal28()).monospacedDigit()
                Text(unit).font(.journal12()).foregroundStyle(Journal.text)
            }
            .lineLimit(1).frame(width: 78).accessibilityElement(children: .combine)
            button("plus", 36, "More for \(name)") { step(true) }
        }
        .frame(height: 62)
        .overlay(alignment: .top) { Rectangle().fill(Journal.rule).frame(height: 1) }
    }

    private func button(_ icon: String, _ width: CGFloat, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 20, weight: .bold)).foregroundStyle(Journal.pillar("body"))
                .frame(width: width, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(JournalPress()).buttonRepeatBehavior(.enabled).accessibilityLabel(label)
    }

    private var average: Int? {
        let days = (0..<7).compactMap { offset -> Int? in
            guard let entries = log.food[BodyDate.add(BodyDate.today, days: -offset)], !entries.isEmpty else { return nil }
            return entries.reduce(0) { $0 + ($1["kcal"] as? Int ?? 0) }
        }
        return days.isEmpty ? nil : days.reduce(0, +) / days.count
    }

    private func step(_ name: String, _ up: Bool) {
        var targets = Self.meals(log)
        targets[name] = min(10_000, max(0, Self.meal(name, log) + (up ? 50 : -50)))
        guard targets.values.contains(where: { $0 > 0 }) else { return }
        log.update { $0["mealTargets"] = targets }
    }

    /// Five percent more or less, taken from or given to the biggest of the other two.
    private func swing(_ key: String, _ up: Bool) {
        var shares = Self.shares(log)
        guard let other = ["p", "c", "f"].filter({ $0 != key }).max(by: { (shares[$0] ?? 0) < (shares[$1] ?? 0) }) else { return }
        let change = up ? 5 : -5, mine = (shares[key] ?? 0) + change, theirs = (shares[other] ?? 0) - change
        guard (0...100).contains(mine), (0...100).contains(theirs) else { return }
        shares[key] = mine
        shares[other] = theirs
        log.update { $0["macroTargets"] = shares }
    }
}

// MARK: Barcodes

/// The camera with four corners to hold a barcode in.
private struct BarcodePage: View {
    let found: (String) -> Void
    let type: () -> Void
    private var ready: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    var body: some View {
        ZStack {
            Journal.fill
            if ready { BarcodeCamera(onCode: found) }
            VStack(spacing: 40) {
                Corners().stroke(.white, style: StrokeStyle(lineWidth: 5)).frame(width: 280, height: 190)
                if ready { Text("Hold it inside the corners").font(.journal15(600)).foregroundStyle(.white) } else {
                    Button(action: type) {
                        Text("No camera here. Type the barcode instead").font(.journal15(600)).foregroundStyle(Journal.muted).frame(minHeight: 44)
                    }
                    .buttonStyle(JournalPress())
                }
            }
        }
        .clipped()
    }

    private struct Corners: Shape {
        func path(in rect: CGRect) -> Path {
            let arm: CGFloat = 44, round: CGFloat = 18
            return Path { path in
                for (x, y, dx, dy) in [(rect.minX, rect.minY, 1.0, 1.0), (rect.maxX, rect.minY, -1, 1), (rect.maxX, rect.maxY, -1, -1), (rect.minX, rect.maxY, 1, -1)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                    path.move(to: CGPoint(x: x, y: y + dy * arm))
                    path.addLine(to: CGPoint(x: x, y: y + dy * round))
                    path.addQuadCurve(to: CGPoint(x: x + dx * round, y: y), control: CGPoint(x: x, y: y))
                    path.addLine(to: CGPoint(x: x + dx * arm, y: y))
                }
            }
        }
    }
}

private struct BarcodeCamera: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean8, .ean13, .upce])],
            qualityLevel: .balanced, isHighlightingEnabled: false)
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
