import SwiftUI
import GRDB
import UniformTypeIdentifiers

enum ImportError: LocalizedError {
    case cannotRead(String)
    case empty
    var errorDescription: String? {
        switch self {
        case .cannotRead(let f): return "Не удалось прочитать файл «\(f)»"
        case .empty: return "Файл пустой"
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var ydSync: YandexDiskSync

    @AppStorage("yd_login") private var ydLogin = ""
    @AppStorage("yd_token") private var ydToken = ""
    @AppStorage("deepseek_api_key") private var deepseekApiKey = ""

    @State private var showFilePicker = false
    @State private var importStatus: ImportStatus = .idle
    @State private var importCount = 0
    @State private var tokenCheckResult: String?
    @State private var isCheckingToken = false

    #if os(iOS)
    @AppStorage("notif_breakfast_on")  private var bfOn  = false
    @AppStorage("notif_breakfast_min") private var bfMin = 480   // 8:00
    @AppStorage("notif_lunch_on")      private var lcOn  = false
    @AppStorage("notif_lunch_min")     private var lcMin = 780   // 13:00
    @AppStorage("notif_dinner_on")     private var dnOn  = false
    @AppStorage("notif_dinner_min")    private var dnMin = 1140  // 19:00
    #endif

    private let db = AppDatabase.shared

    enum ImportStatus { case idle, loading, success, failure(String) }

    #if os(macOS)
    private var desktopFile: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop/caloriebot_local.json")
    }
    #endif

    var body: some View {
        Form {

            // ── Импорт ────────────────────────────────────────────────────
            Section("Импорт данных") {
                // Прямая загрузка с Рабочего стола (macOS без sandbox)
                #if os(macOS)
                if FileManager.default.fileExists(atPath: desktopFile.path) {
                    Button {
                        importFile(url: desktopFile)
                    } label: {
                        Label("Загрузить caloriebot_local.json с Рабочего стола",
                              systemImage: "desktopcomputer.and.arrow.down")
                    }
                }
                #endif

                // Файловый пикер (универсальный)
                Button {
                    showFilePicker = true
                } label: {
                    Label("Выбрать файл вручную…", systemImage: "doc.badge.arrow.up")
                }

                switch importStatus {
                case .idle:
                    EmptyView()
                case .loading:
                    HStack {
                        ProgressView()
                        Text("Импорт…").foregroundStyle(.secondary)
                    }
                case .success:
                    Label("Импортировано \(importCount) записей",
                          systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                case .failure(let msg):
                    Label(msg, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                        .font(.footnote)
                }
            }

            // ── DeepSeek AI ───────────────────────────────────────────────
            Section {
                SecureField("DeepSeek API ключ", text: $deepseekApiKey)
                    .textContentType(.password)
                Text("Получить на platform.deepseek.com → API Keys")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("AI (DeepSeek)") }

            // ── Яндекс Диск ───────────────────────────────────────────────
            Section {
                TextField("Логин (email@yandex.ru)", text: $ydLogin)
                    .textContentType(.emailAddress)
                    #if os(iOS)
                    .keyboardType(.emailAddress)
                    .autocapitalization(.none)
                    #endif
                    .onChange(of: ydLogin) { _, _ in tokenCheckResult = nil }

                SecureField("Пароль приложения", text: $ydToken)
                    .textContentType(.password)
                    .onChange(of: ydToken) { _, _ in tokenCheckResult = nil }

                Text("Яндекс ID → Безопасность → Пароли приложений → Создать → скопируй 16-значный код")
                    .font(.caption).foregroundStyle(.secondary)

                if isCheckingToken {
                    HStack { ProgressView(); Text("Проверка…").foregroundStyle(.secondary) }
                } else {
                    Button("Проверить подключение") {
                        isCheckingToken = true
                        tokenCheckResult = nil
                        Task {
                            tokenCheckResult = await ydSync.checkToken()
                            isCheckingToken = false
                        }
                    }
                    .disabled(ydToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if let result = tokenCheckResult {
                    Text(result)
                        .font(.footnote)
                        .foregroundStyle(result.hasPrefix("✓") ? .green : .red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: { Text("Яндекс Диск") }

            #if os(iOS)
            Section("Напоминания о питании") {
                ReminderRow(title: "Завтрак",  id: "notif_breakfast", isOn: $bfOn, minutes: $bfMin)
                ReminderRow(title: "Обед",     id: "notif_lunch",     isOn: $lcOn, minutes: $lcMin)
                ReminderRow(title: "Ужин",     id: "notif_dinner",    isOn: $dnOn, minutes: $dnMin)
            }
            #endif

            Section("Синхронизация") {
                uploadRow
                downloadRow

                if let err = ydSync.error {
                    Label(err, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red).font(.footnote)
                }
                if let d = ydSync.lastUpload {
                    Text("Выгружено: \(d.formatted(.relative(presentation: .named)))")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let d = ydSync.lastDownload {
                    Text("Загружено: \(d.formatted(.relative(presentation: .named)))")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Настройки")
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .fileImporter(
            isPresented: $showFilePicker,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .failure(let err):
                importStatus = .failure(err.localizedDescription)
            case .success(let urls):
                guard let url = urls.first else { return }
                importFile(url: url)
            }
        }
    }

    // MARK: - Sync rows (both platforms)

    var uploadRow: some View {
        Group {
            if ydSync.isUploading {
                HStack { ProgressView(); Text("Выгрузка…").foregroundStyle(.secondary) }
            } else {
                Button { Task { await ydSync.upload() } } label: {
                    Label("Выгрузить на Яндекс Диск",
                          systemImage: "arrow.up.to.line.circle.fill")
                }
            }
        }
    }

    var downloadRow: some View {
        Group {
            if ydSync.isDownloading {
                HStack { ProgressView(); Text("Загрузка…").foregroundStyle(.secondary) }
            } else {
                Button { Task { await ydSync.download() } } label: {
                    Label("Загрузить с Яндекс Диска",
                          systemImage: "arrow.down.to.line.circle.fill")
                }
            }
        }
    }

    #if os(iOS)
    private func timeBinding(for minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { minutesToDate(minutes.wrappedValue) },
            set: { minutes.wrappedValue = dateToMinutes($0) }
        )
    }
    #endif

    // MARK: - Import

    #if os(iOS)
    private func minutesToDate(_ m: Int) -> Date {
        let today = Calendar.current.startOfDay(for: Date())
        return Calendar.current.date(byAdding: .minute, value: m, to: today) ?? today
    }

    private func dateToMinutes(_ d: Date) -> Int {
        Calendar.current.component(.hour, from: d) * 60 + Calendar.current.component(.minute, from: d)
    }
    #endif

    private func importFile(url: URL) {
        importStatus = .loading
        Task {
            let needsScope = url.startAccessingSecurityScopedResource()
            defer { if needsScope { url.stopAccessingSecurityScopedResource() } }
            do {
                guard let data = try? Data(contentsOf: url), !data.isEmpty else {
                    throw ImportError.cannotRead(url.lastPathComponent)
                }
                try await LocalExport.replace(pool: db.pool, with: data)
                let snap = try await LocalExport.snapshot(pool: db.pool)
                let total = snap.meals.count + snap.products.count
                          + snap.activities.count + snap.weightLogs.count
                await MainActor.run {
                    importCount = total
                    importStatus = .success
                }
            } catch {
                await MainActor.run {
                    importStatus = .failure(error.localizedDescription)
                }
            }
        }
    }
}

// MARK: - ReminderRow (iOS only)

#if os(iOS)
private struct ReminderRow: View {
    let title: String
    let id: String
    @Binding var isOn: Bool
    @Binding var minutes: Int

    private var timeDate: Binding<Date> {
        Binding(
            get: {
                let today = Calendar.current.startOfDay(for: Date())
                return Calendar.current.date(byAdding: .minute, value: minutes, to: today) ?? today
            },
            set: {
                let h = Calendar.current.component(.hour, from: $0)
                let m = Calendar.current.component(.minute, from: $0)
                minutes = h * 60 + m
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(title, isOn: $isOn)
            if isOn {
                DatePicker("Время", selection: timeDate, displayedComponents: .hourAndMinute)
                    .labelsHidden()
            }
        }
        .onChange(of: isOn)    { _, _ in schedule() }
        .onChange(of: minutes) { _, _ in if isOn { schedule() } }
    }

    private func schedule() {
        Task {
            await NotificationService.shared.reschedule(
                id: id,
                title: title,
                enabled: isOn,
                hour: minutes / 60,
                minute: minutes % 60
            )
        }
    }
}
#endif
