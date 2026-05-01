import Foundation
import GRDB

/// Shared export/import logic used by both the Mac HTTP server and iPhone sync client.
enum LocalExport {

    struct PortionSnapshot: Codable {
        var productNormalizedName: String
        var name: String
        var grams: Double
    }

    struct Snapshot: Codable {
        var profile: Profile?
        var meals: [Meal]
        var products: [Product]
        var activities: [Activity]
        var weightLogs: [WeightLog]
        var reminders: [Reminder]
        var portions: [PortionSnapshot]?
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    // Supports ISO 8601 with and without fractional seconds, with/without Z
    private static let isoFull: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let c = try dec.singleValueContainer()
            let s = try c.decode(String.self)
            if let date = isoFull.date(from: s)  { return date }
            if let date = isoPlain.date(from: s) { return date }
            // Dates without timezone (e.g. "2024-01-15T10:30:00.949") — treat as UTC
            var normalized = s
            if let dotIdx = normalized.lastIndex(of: ".") {
                normalized = String(normalized[..<dotIdx])
            }
            if !normalized.hasSuffix("Z") { normalized += "Z" }
            if let date = isoPlain.date(from: normalized) { return date }
            throw DecodingError.dataCorruptedError(
                in: c, debugDescription: "Неверный формат даты: \(s)"
            )
        }
        return d
    }()

    // MARK: - Export (Mac → JSON)

    static func snapshot(pool: DatabasePool) async throws -> Snapshot {
        try await pool.read { db in
            let portionRows = try Row.fetchAll(db, sql: """
                SELECT pp.name, pp.grams, p.normalizedName AS productNormalizedName
                FROM productPortion pp
                JOIN product p ON p.id = pp.productId
            """)
            let portions = portionRows.map {
                PortionSnapshot(
                    productNormalizedName: $0["productNormalizedName"],
                    name: $0["name"],
                    grams: $0["grams"]
                )
            }
            return Snapshot(
                profile:    try Profile.fetchOne(db),
                meals:      try Meal.order(Column("eatenAt")).fetchAll(db),
                products:   try Product.order(Column("name")).fetchAll(db),
                activities: try Activity.order(Column("performedAt")).fetchAll(db),
                weightLogs: try WeightLog.order(Column("loggedAt")).fetchAll(db),
                reminders:  try Reminder.fetchAll(db),
                portions:   portions
            )
        }
    }

    static func encode(pool: DatabasePool) async throws -> Data {
        let snap = try await snapshot(pool: pool)
        return try encoder.encode(snap)
    }

    // MARK: - Import (JSON → iPhone GRDB)

    static func replace(pool: DatabasePool, with data: Data) async throws {
        let snap = try decoder.decode(Snapshot.self, from: data)
        try await pool.write { db in
            try db.execute(sql: "DELETE FROM productPortion")
            try db.execute(sql: "DELETE FROM meal")
            try db.execute(sql: "DELETE FROM product")
            try db.execute(sql: "DELETE FROM activity")
            try db.execute(sql: "DELETE FROM weightLog")
            try db.execute(sql: "DELETE FROM reminder")
            try db.execute(sql: "DELETE FROM profile")

            if var p = snap.profile { p.id = nil; try p.insert(db) }
            for var m in snap.meals      { m.id = nil; try m.insert(db) }
            for var p in snap.products   { p.id = nil; try p.insert(db) }
            for var a in snap.activities { a.id = nil; try a.insert(db) }
            for var w in snap.weightLogs { w.id = nil; try w.insert(db) }
            for var r in snap.reminders  { r.id = nil; try r.insert(db) }

            for portion in snap.portions ?? [] {
                if let product = try Product
                    .filter(Column("normalizedName") == portion.productNormalizedName)
                    .fetchOne(db),
                   let productId = product.id {
                    var pp = ProductPortion(productId: productId, name: portion.name, grams: portion.grams)
                    try pp.insert(db)
                }
            }
        }
    }
}
