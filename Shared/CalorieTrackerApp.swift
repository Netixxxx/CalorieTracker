import SwiftUI
import GRDB

@main
struct CalorieTrackerApp: App {
    private let db = AppDatabase.shared
    @StateObject private var ydSync: YandexDiskSync
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif

    init() {
        let db = AppDatabase.shared
        _ydSync = StateObject(wrappedValue: YandexDiskSync(db: db))
        #if os(iOS)
        _ = WatchSessionHandler.shared  // activate WCSession on iOS side
        #endif
    }

    // Текущая версия + билд, например "1.0.3"
    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        return "\(v).\(b)"
    }

    var body: some Scene {
        #if os(macOS)
        Window("Calorie Tracker", id: "main") {
            ContentView()
                .environmentObject(ydSync)
                .frame(minWidth: 900, minHeight: 600)
                .task { await autoSyncMac() }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1100, height: 700)
        #else
        WindowGroup {
            ContentView()
                .environmentObject(ydSync)
                .task { await autoSynciOS() }
        }
        #endif
    }

    // MARK: - iOS: скачать если БД пуста или версия изменилась

    #if os(iOS)
    private func autoSynciOS() async {
        await HealthKitService.shared.requestAuthorization()
        await NotificationService.shared.requestAuthorization()
        await HealthKitService.shared.importTodayActivity()

        let token = UserDefaults.standard.string(forKey: "yd_token") ?? ""
        guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        let lastVersion = UserDefaults.standard.string(forKey: "lastLaunchVersion") ?? ""
        let versionChanged = appVersion != lastVersion

        let isEmpty = (try? await db.pool.read { db in
            try Meal.fetchCount(db) == 0 && Profile.fetchCount(db) == 0
        }) ?? true

        if versionChanged || isEmpty {
            await ydSync.download()
        }

        UserDefaults.standard.set(appVersion, forKey: "lastLaunchVersion")
    }
    #endif

    // MARK: - macOS: выгрузить если это первый запуск новой версии

    #if os(macOS)
    private func autoSyncMac() async {
        let token = UserDefaults.standard.string(forKey: "yd_token") ?? ""
        guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        let lastVersion = UserDefaults.standard.string(forKey: "lastLaunchVersion") ?? ""
        if appVersion != lastVersion {
            await ydSync.upload()
        }

        UserDefaults.standard.set(appVersion, forKey: "lastLaunchVersion")
    }
    #endif
}
