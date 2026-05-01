import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var ydSync: YandexDiskSync
    @State private var dbWarning: String?
    @State private var selectedTab = 0

    var body: some View {
        Group {
            #if os(macOS)
            macOSLayout
            #else
            iOSLayout
            #endif
        }
        .onAppear { dbWarning = AppDatabase.startupError }
        .alert("Хранилище данных", isPresented: Binding(
            get: { dbWarning != nil },
            set: { if !$0 { dbWarning = nil } }
        )) {
            Button("OK") { dbWarning = nil }
        } message: {
            Text(dbWarning ?? "")
        }
    }

    #if os(macOS)
    var macOSLayout: some View {
        NavigationSplitView {
            List {
                NavigationLink(destination: DiaryView())    { Label("Дневник",   systemImage: "book.fill") }
                NavigationLink(destination: ProfileView())  { Label("Профиль",   systemImage: "person.fill") }
                NavigationLink(destination: InsightsView()) { Label("Аналитика", systemImage: "chart.bar.fill") }
                NavigationLink(destination: ProductsView()) { Label("Продукты",  systemImage: "fork.knife") }
                NavigationLink(destination: SettingsView()) { Label("Настройки", systemImage: "gear") }
            }
            .listStyle(.sidebar)
            .navigationTitle("CalorieTracker")
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } detail: {
            DiaryView()
        }
    }
    #endif

    var iOSLayout: some View {
        TabView(selection: $selectedTab) {
            NavigationStack { DiaryView() }
                .tabItem { Label("Дневник",   systemImage: "book.fill") }
                .tag(0)
            NavigationStack { InsightsView() }
                .tabItem { Label("Аналитика", systemImage: "chart.bar.fill") }
                .tag(1)
            NavigationStack { ProductsView() }
                .tabItem { Label("Продукты",  systemImage: "fork.knife") }
                .tag(2)
            NavigationStack { ProfileView() }
                .tabItem { Label("Профиль",   systemImage: "person.fill") }
                .tag(3)
            NavigationStack { SettingsView() }
                .tabItem { Label("Настройки", systemImage: "gear") }
                .tag(4)
        }
        .tint(Color.ctAccent)
        .onReceive(NotificationCenter.default.publisher(for: .ctOpenAddMeal)) { _ in
            selectedTab = 0
        }
    }
}
