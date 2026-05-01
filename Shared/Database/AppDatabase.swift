import Foundation
import GRDB

private let iCloudContainerID = "iCloud.com.grunskiy.calorietracker"

final class AppDatabase: ObservableObject {
    static private(set) var startupError: String?

    static let shared: AppDatabase = {
        let url = resolveURL()
        // Try primary path (iCloud or local docs)
        if let db = try? AppDatabase(at: url) { return db }
        // iCloud failed — fall back to local Documents
        let localURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CalorieTracker.db")
        if url.path != localURL.path, let db = try? AppDatabase(at: localURL) {
            startupError = "iCloud недоступен — используется локальное хранилище"
            return db
        }
        // Possibly corrupt/failed migration — wipe and recreate
        try? FileManager.default.removeItem(at: url)
        if let db = try? AppDatabase(at: url) {
            startupError = "База данных была повреждена и пересоздана"
            return db
        }
        fatalError("DB init failed at all paths")
    }()

    let pool: DatabasePool

    private init(at url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var config = Configuration()
        config.label = "CalorieTracker"
        pool = try DatabasePool(path: url.path, configuration: config)
        var migrator = DatabaseMigrator()
        AppMigrations.register(in: &migrator)
        try migrator.migrate(pool)
    }

    static func resolveURL() -> URL {
        if let container = FileManager.default.url(forUbiquityContainerIdentifier: iCloudContainerID) {
            let dir = container.appendingPathComponent("Documents")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir.appendingPathComponent("CalorieTracker.db")
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("CalorieTracker.db")
    }

    var isUsingiCloud: Bool {
        pool.path.contains("Mobile Documents")
    }
}
