import Foundation
import GRDB

/// Syncs the local GRDB snapshot via Yandex Disk WebDAV.
/// Поддерживает два режима авторизации:
///   • Basic Auth — логин + пароль приложения (Яндекс ID → Безопасность → Пароли приложений)
///   • OAuth      — токен из oauth.yandex.ru (оставляй логин пустым)
@MainActor
final class YandexDiskSync: ObservableObject {

    @Published var isUploading = false
    @Published var isDownloading = false
    @Published var lastUpload: Date?   = UserDefaults.standard.object(forKey: "yd_lastUpload") as? Date
    @Published var lastDownload: Date? = UserDefaults.standard.object(forKey: "yd_lastDownload") as? Date
    @Published var error: String?

    private let db: AppDatabase
    private let remotePath = "/CalorieTracker/sync.json"
    private let baseURL    = "https://webdav.yandex.ru"

    init(db: AppDatabase) { self.db = db }

    private var login: String {
        (UserDefaults.standard.string(forKey: "yd_login") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var password: String {
        (UserDefaults.standard.string(forKey: "yd_token") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Заголовок Authorization: Basic если логин задан, иначе OAuth.
    private var authHeader: String {
        if !login.isEmpty {
            let creds = Data("\(login):\(password)".utf8).base64EncodedString()
            return "Basic \(creds)"
        }
        return "OAuth \(password)"
    }

    private var hasCredentials: Bool { !password.isEmpty }

    // MARK: - Upload (Mac → Yandex Disk)

    func upload() async {
        guard hasCredentials else { error = "Введите данные Яндекса в Настройках"; return }
        isUploading = true; error = nil
        defer { isUploading = false }

        do {
            let data = try await LocalExport.encode(pool: db.pool)
            try await ensureFolder()
            try await put(data: data)
            lastUpload = Date()
            UserDefaults.standard.set(lastUpload, forKey: "yd_lastUpload")
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - Download (Yandex Disk → iPhone)

    func download() async {
        guard hasCredentials else { error = "Введите данные Яндекса в Настройках"; return }
        isDownloading = true; error = nil
        defer { isDownloading = false }

        do {
            let data = try await get()
            try await LocalExport.replace(pool: db.pool, with: data)
            lastDownload = Date()
            UserDefaults.standard.set(lastDownload, forKey: "yd_lastDownload")
            #if os(iOS)
            await syncHealthKitAfterDownload()
            #endif
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - Connection check

    /// Проверяет подключение через WebDAV PROPFIND.
    /// Работает как для Basic Auth (пароль приложения), так и для OAuth.
    func checkToken() async -> String {
        guard hasCredentials else { return "Введите пароль / токен" }

        guard let url = URL(string: "https://webdav.yandex.ru/") else { return "Ошибка URL" }
        var req = URLRequest(url: url)
        req.httpMethod = "PROPFIND"
        req.setValue(authHeader, forHTTPHeaderField: "Authorization")
        req.setValue("0", forHTTPHeaderField: "Depth")
        req.timeoutInterval = 15

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0

            if code == 207 {
                let mode = login.isEmpty ? "OAuth" : "Basic (\(login))"
                return "✓ Подключено (\(mode))"
            }

            let body = String(data: data.prefix(400), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "(нет тела)"
            return "✗ HTTP \(code): \(body)"
        } catch {
            return "✗ Сетевая ошибка: \(error.localizedDescription)"
        }
    }

    #if os(iOS)
    private func syncHealthKitAfterDownload() async {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        let meals = (try? await db.pool.read { db in
            try Meal.filter(Column("eatenAt") >= cutoff).fetchAll(db)
        }) ?? []
        let grouped = Dictionary(grouping: meals) { Calendar.current.startOfDay(for: $0.eatenAt) }
        for (date, dayMeals) in grouped {
            await HealthKitService.shared.syncNutrition(for: date, meals: dayMeals)
        }
    }
    #endif

    // MARK: - WebDAV helpers

    private func request(method: String, path: String, body: Data? = nil, contentType: String? = nil) -> URLRequest {
        let urlString = baseURL + path
        guard let url = URL(string: urlString) else { fatalError("Bad URL: \(urlString)") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(authHeader, forHTTPHeaderField: "Authorization")
        if let ct = contentType { req.setValue(ct, forHTTPHeaderField: "Content-Type") }
        req.timeoutInterval = 60
        if let body { req.httpBody = body }
        return req
    }

    private func ensureFolder() async throws {
        let req = request(method: "MKCOL", path: "/CalorieTracker")
        let (body, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        // 201 = создана, 405/409 = уже существует
        guard code == 201 || code == 405 || code == 409 else {
            throw SyncError.http(code, "MKCOL /CalorieTracker", body)
        }
    }

    private func put(data: Data) async throws {
        var req = request(method: "PUT", path: remotePath, body: data, contentType: "application/octet-stream")
        req.setValue(String(data.count), forHTTPHeaderField: "Content-Length")
        let (body, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else {
            throw SyncError.http(code, "PUT \(remotePath)", body)
        }
    }

    private func get() async throws -> Data {
        let req = request(method: "GET", path: remotePath)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200: return data
        case 404: throw SyncError.noSnapshot
        default:  throw SyncError.http(code, "GET \(remotePath)", data)
        }
    }
}

// MARK: - SyncError

enum SyncError: LocalizedError {
    case noSnapshot
    case http(Int, String, Data)

    var errorDescription: String? {
        switch self {
        case .noSnapshot:
            return "Снимок не найден на Яндекс Диске. Сначала загрузите с Mac."
        case .http(let code, let op, let body):
            let hint = String(data: body.prefix(300), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return "HTTP \(code) при \(op)" + (hint.isEmpty ? "" : "\n\(hint)")
        }
    }
}
