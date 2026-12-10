import Foundation
import SQLite3

/// The on-device food store: SQLite with an FTS5 word index (the system libsqlite3, no packages).
/// Holds ~1,500 bundled staples, your custom foods, and every food you've logged (cached when logged,
/// so it is there offline and ranks first next time). Searches run off the main thread in a few ms.
actor FoodDatabase {
    static let shared = FoodDatabase()

    /// Bump when FoodStaples.json changes, so the staples are reloaded.
    private static let staplesVersion = 1
    private static let schemaVersion = 1

    private var db: OpaquePointer?
    private let url: URL?

    /// `url: nil` keeps the store in memory (tests). The app's store lives in Application Support.
    init(url: URL? = FoodDatabase.defaultURL) {
        self.url = url
    }

    static var defaultURL: URL? {
        guard let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Food", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Everything here can be rebuilt: staples ship with the app, custom foods and logged food live in the log.
        var excluded = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? excluded.setResourceValues(values)
        return folder.appendingPathComponent("foods.sqlite")
    }

    deinit { sqlite3_close(db) }

    // MARK: Opening

    /// Opens the store, creating tables and loading staples the first time. `staples` is the bundled
    /// JSON rows ([name, kcal, protein, carbs, fat, label, grams, mL?] per 100 g).
    func open(staples: () -> [CatalogFood]) throws {
        if db != nil { return }
        var handle: OpaquePointer?
        let path = url?.path ?? ":memory:"
        guard sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK
        else { sqlite3_close(handle); throw StoreError.open }
        db = handle
        try exec("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;")
        try exec("""
        CREATE TABLE IF NOT EXISTS food(
          id TEXT PRIMARY KEY, source TEXT NOT NULL, name TEXT NOT NULL,
          kcal REAL NOT NULL, protein REAL NOT NULL, carbs REAL NOT NULL, fat REAL NOT NULL,
          label TEXT NOT NULL DEFAULT '', grams REAL NOT NULL DEFAULT 100, ml REAL,
          barcode TEXT, servings_only INTEGER NOT NULL DEFAULT 0, used REAL NOT NULL DEFAULT 0);
        CREATE INDEX IF NOT EXISTS food_barcode ON food(barcode) WHERE barcode IS NOT NULL;
        CREATE VIRTUAL TABLE IF NOT EXISTS food_words USING fts5(
          name, content='food', content_rowid='rowid', tokenize='unicode61 remove_diacritics 2', prefix='2 3');
        CREATE TRIGGER IF NOT EXISTS food_ai AFTER INSERT ON food BEGIN
          INSERT INTO food_words(rowid, name) VALUES (new.rowid, new.name); END;
        CREATE TRIGGER IF NOT EXISTS food_ad AFTER DELETE ON food BEGIN
          INSERT INTO food_words(food_words, rowid, name) VALUES ('delete', old.rowid, old.name); END;
        CREATE TRIGGER IF NOT EXISTS food_au AFTER UPDATE OF name ON food BEGIN
          INSERT INTO food_words(food_words, rowid, name) VALUES ('delete', old.rowid, old.name);
          INSERT INTO food_words(rowid, name) VALUES (new.rowid, new.name); END;
        CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value INTEGER NOT NULL);
        """)
        if meta("staples") != Self.staplesVersion {
            try transaction {
                try exec("DELETE FROM food WHERE source = 'staple'")
                for food in staples() { try upsert(food, source: "staple", id: "staple:" + food.name.lowercased()) }
                try setMeta("staples", Self.staplesVersion)
            }
        }
    }

    /// True once the old logged foods have been copied in (done once, on first open after the update).
    var migrated: Bool { meta("migrated") == Self.schemaVersion }

    /// One-time move from the old catalog: custom foods and every food in the log become searchable here,
    /// and the old downloaded catalog cache is deleted.
    func migrate(customFoods: [[String: Any]], logged: [String: [[String: Any]]]) throws {
        guard !migrated else { return }
        try transaction {
            try replaceCustom(customFoods)
            for (date, entries) in logged.sorted(by: { $0.key < $1.key }) {
                let when = Self.dayFormatter.date(from: date)?.timeIntervalSince1970 ?? 0
                for entry in entries { if let food = Self.food(fromLogged: entry) { try remember(food, at: when) } }
            }
            try setMeta("migrated", Self.schemaVersion)
        }
        if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            try? FileManager.default.removeItem(at: caches.appendingPathComponent("FoodCatalog", isDirectory: true))
        }
    }

    // MARK: Writing

    /// Mirrors the log's custom foods (the log stays the source of truth, so backups carry them).
    func replaceCustom(_ foods: [[String: Any]]) throws {
        try transaction {
            try exec("DELETE FROM food WHERE source = 'custom'")
            for food in foods {
                guard let item = CatalogFood(custom: food), let id = item.custom else { continue }
                try upsert(item, source: "custom", id: "custom:" + id, used: food["updated"] as? Double ?? 0)
            }
        }
    }

    /// Called when a food is logged: online results are cached for offline use, and every food
    /// remembers when it was last used so it ranks first next time.
    func remember(_ food: CatalogFood, at time: Double = Date().timeIntervalSince1970) throws {
        if let custom = food.custom {
            try run("UPDATE food SET used = ? WHERE id = ?", [time, "custom:" + custom]); return
        }
        let id = food.origin.isEmpty ? "cached:" + food.name.lowercased() : food.origin
        if food.origin.hasPrefix("staple:") || food.origin.hasPrefix("cached:"),
           try scalar("SELECT COUNT(*) FROM food WHERE id = ?", [id]) > 0 {
            try run("UPDATE food SET used = ? WHERE id = ?", [time, id]); return
        }
        try upsert(food, source: "cached", id: id, used: time)
    }

    // MARK: Reading

    /// Foods whose words start with every search term, best first (recently used, then FTS rank).
    func search(_ terms: [String], limit: Int = 60) throws -> [CatalogFood] {
        let words = terms.map { $0.filter { $0.isLetter || $0.isNumber } }.filter { !$0.isEmpty }
        guard !words.isEmpty else { return [] }
        let match = words.map { "\"\($0)\"*" }.joined(separator: " ")
        return try rows("""
            SELECT f.id, f.source, f.name, f.kcal, f.protein, f.carbs, f.fat, f.label, f.grams, f.ml, f.barcode, f.servings_only, f.used
            FROM food_words JOIN food f ON f.rowid = food_words.rowid
            WHERE food_words MATCH ? ORDER BY f.used DESC, bm25(food_words) LIMIT ?
            """, [match, limit])
    }

    func food(barcode: String) throws -> CatalogFood? {
        try rows("""
            SELECT id, source, name, kcal, protein, carbs, fat, label, grams, ml, barcode, servings_only, used
            FROM food WHERE barcode = ? ORDER BY used DESC LIMIT 1
            """, [barcode]).first
    }

    func count(source: String) throws -> Int { try scalar("SELECT COUNT(*) FROM food WHERE source = ?", [source]) }

    // MARK: Logged entries

    /// A logged entry holds totals for the amount eaten; the store keeps per-100 g values.
    static func food(fromLogged entry: [String: Any]) -> CatalogFood? {
        guard entry["custom"] == nil, let name = entry["name"] as? String, !name.isEmpty else { return nil }
        let grams = entry["grams"] as? Double, ml = entry["milliliters"] as? Double
        guard let amount = grams ?? ml, amount > 0 else { return nil }
        func per100(_ key: String) -> Double {
            let value = (entry[key] as? Double) ?? (entry[key] as? Int).map(Double.init) ?? 0
            return value * 100 / amount
        }
        var food = CatalogFood(name: name, kcal: per100("kcal"), protein: per100("p"), carbs: per100("c"), fat: per100("f"),
                               label: "", grams: grams ?? 100, milliliters: ml)
        food.origin = (entry["origin"] as? String) ?? "cached:" + name.lowercased()
        return food
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    // MARK: SQLite

    enum StoreError: Error { case open, sql(String) }

    private func upsert(_ food: CatalogFood, source: String, id: String, used: Double = 0) throws {
        try run("""
            INSERT INTO food(id, source, name, kcal, protein, carbs, fat, label, grams, ml, barcode, servings_only, used)
            VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)
            ON CONFLICT(id) DO UPDATE SET source=excluded.source, name=excluded.name, kcal=excluded.kcal,
              protein=excluded.protein, carbs=excluded.carbs, fat=excluded.fat, label=excluded.label, grams=excluded.grams,
              ml=excluded.ml, barcode=COALESCE(excluded.barcode, food.barcode), servings_only=excluded.servings_only,
              used=MAX(food.used, excluded.used)
            """, [id, source, food.name, food.kcal, food.protein, food.carbs, food.fat, food.label, food.grams,
                  food.milliliters as Any, food.barcode as Any, food.servingsOnly ? 1 : 0, used])
    }

    private func exec(_ sql: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &error) == SQLITE_OK else {
            let message = error.map { String(cString: $0) } ?? "sqlite"
            sqlite3_free(error)
            throw StoreError.sql(message)
        }
    }

    private func transaction(_ body: () throws -> Void) throws {
        try exec("SAVEPOINT work")
        do { try body(); try exec("RELEASE work") } catch { try? exec("ROLLBACK TO work; RELEASE work"); throw error }
    }

    private func prepare(_ sql: String, _ values: [Any]) throws -> OpaquePointer? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StoreError.sql(String(cString: sqlite3_errmsg(db)))
        }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in values.enumerated() { bind(value, statement, Int32(index + 1), transient) }
        return statement
    }

    /// Optionals arrive wrapped in Any; casting unwraps them, and nil binds NULL.
    private func bind(_ value: Any, _ statement: OpaquePointer?, _ position: Int32, _ transient: sqlite3_destructor_type) {
        switch value {
        case let text as String: sqlite3_bind_text(statement, position, text, -1, transient)
        case let number as Double: sqlite3_bind_double(statement, position, number)
        case let number as Int: sqlite3_bind_int64(statement, position, Int64(number))
        default: sqlite3_bind_null(statement, position)
        }
    }

    private func run(_ sql: String, _ values: [Any]) throws {
        let statement = try prepare(sql, values)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_DONE else { throw StoreError.sql(String(cString: sqlite3_errmsg(db))) }
    }

    private func scalar(_ sql: String, _ values: [Any]) throws -> Int {
        let statement = try prepare(sql, values)
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int64(statement, 0)) : 0
    }

    private func meta(_ key: String) -> Int? {
        guard let statement = try? prepare("SELECT value FROM meta WHERE key = ?", [key]) else { return nil }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int64(statement, 0)) : nil
    }

    private func setMeta(_ key: String, _ value: Int) throws {
        try run("INSERT INTO meta(key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", [key, value])
    }

    private func rows(_ sql: String, _ values: [Any]) throws -> [CatalogFood] {
        let statement = try prepare(sql, values)
        defer { sqlite3_finalize(statement) }
        var result: [CatalogFood] = []
        func text(_ column: Int32) -> String? {
            sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : String(cString: sqlite3_column_text(statement, column))
        }
        while sqlite3_step(statement) == SQLITE_ROW {
            let id = text(0) ?? "", source = text(1) ?? ""
            var food = CatalogFood(name: text(2) ?? "", kcal: sqlite3_column_double(statement, 3),
                                   protein: sqlite3_column_double(statement, 4), carbs: sqlite3_column_double(statement, 5),
                                   fat: sqlite3_column_double(statement, 6), label: text(7) ?? "",
                                   grams: sqlite3_column_double(statement, 8),
                                   milliliters: sqlite3_column_type(statement, 9) == SQLITE_NULL ? nil : sqlite3_column_double(statement, 9),
                                   custom: source == "custom" ? String(id.dropFirst("custom:".count)) : nil)
            food.origin = id
            food.barcode = text(10)
            food.servingsOnly = sqlite3_column_int(statement, 11) != 0
            food.used = sqlite3_column_double(statement, 12)
            result.append(food)
        }
        return result
    }
}
