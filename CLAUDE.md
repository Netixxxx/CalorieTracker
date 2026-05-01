# CLAUDE.md — CalorieTracker (native macOS + iOS)

## Проект

Нативное приложение для трекинга питания и калорий.
Две платформы: macOS 14+ и iOS 17+, единая кодовая база в `Shared/`.

## Стек

| Компонент | Технология |
|-----------|-----------|
| UI | SwiftUI (нативный, не Catalyst) |
| БД | GRDB (SQLite via SPM) |
| AI | DeepSeek API — распознавание продуктов |
| Синхронизация | Яндекс Диск (WebDAV, OAuth токен) |
| Сборка | XcodeGen (`project.yml`) |
| Цели | `CalorieTracker-macOS`, `CalorieTracker-iOS` |

## Структура

```
Shared/
  CalorieTrackerApp.swift     # @main, YandexDiskSync env
  Models/Models.swift         # Profile, Meal, Product, Activity, WeightLog, Reminder
  Database/                   # AppDatabase (GRDB pool), Migrations
  Design/Colors.swift         # Color.ctXxx расширения, ctCard() ViewModifier
  Services/DeepSeekService.swift
  Sync/
    YandexDiskSync.swift      # Mac→загрузка, iOS→скачивание (WebDAV)
    LocalExport.swift         # encode/replace GRDB snapshot ↔ JSON
  Features/
    ContentView.swift         # macOS: NavigationSplitView / iOS: TabView
    Diary/                    # DiaryView, ActivityRingsView, AddMealView
    Insights/InsightsView.swift
    Products/ProductsView.swift
    Profile/ProfileView.swift
    Settings/SettingsView.swift
macOS/   # Assets, Info.plist, macOS.entitlements
iOS/     # Assets, Info.plist, iOS.entitlements
```

## Ключевые правила кода

- Всегда `#if os(macOS)` / `#if os(iOS)` для платформенных различий
- Это нативный macOS, **не Catalyst** — `#if targetEnvironment(macCatalyst)` не используется
- Платформенные API UIKit: `#if canImport(UIKit)`
- Цвета только через `Color.ctXxx` (не `.ctXxx` — SourceKit не резолвит ShapeStyle dot-syntax)
- Фон карточек: `.ctCard()` ViewModifier
- GRDB вызывает SourceKit false positives `No such module 'GRDB'` — это нормально, проверять сборку через `xcodebuild`

## Бизнес-логика

- **BMR** (Mifflin-St Jeor): М: `10*вес + 6.25*рост - 5*возраст + 5`, Ж: `... - 161`
- **TDEE** = BMR × PAL (1.2–1.9)
- **Баланс калорий** = (TDEE + доп.активность) − потреблено
- **КБЖУ порции** = КБЖУ_на_100г × (вес_г / 100)
- Прогноз веса: 7700 ккал ≈ 1 кг

## Синхронизация

- **macOS** — источник правды, загружает базу на Яндекс Диск (`upload()`)
- **iOS** — скачивает базу с Яндекс Диска (`download()`)
- Формат: JSON-снапшот через `LocalExport`
- Токен OAuth хранится в `@AppStorage("yd_token")`

## Сборка и проверка

```bash
# Пересоздать xcodeproj из project.yml
xcodegen generate --spec project.yml

# Проверить реальные ошибки компилятора (не SourceKit)
xcodebuild -project CalorieTracker.xcodeproj \
  -scheme CalorieTracker-macOS \
  -destination 'platform=macOS' \
  build 2>&1 | grep -E 'error:|warning:|BUILD'
```

## Настройки (UserDefaults / AppStorage)

| Ключ | Описание |
|------|----------|
| `yd_token` | OAuth токен Яндекс Диска |
| `deepseek_api_key` | Ключ DeepSeek API |
| `yd_lastUpload` | Дата последней загрузки |
| `yd_lastDownload` | Дата последнего скачивания |
