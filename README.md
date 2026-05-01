# CalorieTracker

Нативное приложение для трекинга питания и калорий. Работает на iPhone и Mac из одной кодовой базы.

## Что умеет

- **Дневник питания** — завтрак, обед, ужин, перекус. Счётчик калорий, белков, жиров и углеводов за день
- **ИИ-распознавание** — описываешь блюдо текстом, нейросеть DeepSeek возвращает КБЖУ. Без поиска по базе
- **Свои продукты** — личный каталог: добавляешь один раз, потом быстро выбираешь
- **Норма калорий** — считается по формуле BMR (Mifflin-St Jeor) с учётом активности и цели (похудеть / держать вес / набрать)
- **Синхронизация** — данные автоматически передаются между Mac и iPhone через Яндекс Диск
- **Apple Health** — подтягивает активность и вес с iPhone и Apple Watch
- **График веса** — история взвешиваний и тренд
- **Apple Watch** — просмотр дневника и добавление еды с запястья

## Технологии

| Компонент | Что использовали |
|-----------|-----------------|
| Интерфейс | SwiftUI — один код для iPhone и Mac |
| База данных | GRDB (SQLite) |
| ИИ | DeepSeek API |
| Синхронизация | Яндекс Диск (WebDAV + OAuth) |
| Здоровье | Apple HealthKit |
| Сборка | XcodeGen (`project.yml`) |

## Требования

- macOS 14+ или iOS 17+
- Xcode 15+
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)

## Запуск

```bash
# Установить XcodeGen если нет
brew install xcodegen

# Склонировать репозиторий
git clone git@github.com:Netixxxx/CalorieTracker.git
cd CalorieTracker

# Сгенерировать проект
xcodegen generate --spec project.yml

# Открыть в Xcode
open CalorieTracker.xcodeproj
```

Выбрать схему `CalorieTracker-iOS` или `CalorieTracker-macOS` и запустить.

## Настройка

В разделе **Настройки** внутри приложения нужно указать:

- **DeepSeek API ключ** — получить на [platform.deepseek.com](https://platform.deepseek.com). Очень дёшево: за месяц активного использования выходит меньше 50 рублей
- **Токен Яндекс Диска** — получить на [oauth.yandex.ru](https://oauth.yandex.ru) (нужен для синхронизации между устройствами)

Без ключей приложение работает, но ИИ-распознавание и синхронизация недоступны.

## Структура проекта

```
Shared/               — общий код для iOS и macOS
  CalorieTrackerApp.swift
  Models/             — модели данных (Profile, Meal, Product, WeightLog, Activity)
  Database/           — AppDatabase, миграции
  Design/             — цвета и стили
  Services/           — DeepSeekService, HealthKitService
  Sync/               — YandexDiskSync, LocalExport
  Features/
    Diary/            — дневник питания
    Products/         — каталог продуктов
    Insights/         — аналитика и графики
    Profile/          — профиль и вес
    Settings/         — настройки
iOS/                  — точка входа и ресурсы iOS
macOS/                — точка входа и ресурсы macOS
watchOS/              — приложение для Apple Watch
watchOSWidget/        — виджет для циферблата
project.yml           — конфиг XcodeGen
```

## Как работает синхронизация

**Mac** — источник данных: загружает базу на Яндекс Диск.  
**iPhone** — скачивает базу с Яндекс Диска при открытии.

Формат передачи — JSON-снапшот через `LocalExport`. Конфликты не возникают, потому что направление всегда одно: Mac → Яндекс Диск → iPhone.

## Как работает ИИ

Пользователь пишет что съел — например «тарелка гречки с котлетой, 300 грамм». Приложение отправляет запрос в DeepSeek, нейросеть возвращает калории и КБЖУ для этой порции. Данные сразу попадают в дневник.
