<div align="center">

<img src="docs/icon.png" width="96" height="96" alt="Bimpy" />

# Bimpy

**Быстрый нативный рабочий стол на macOS для всех ваших ИИ-моделей.**

[English](README.md) · [Русский](README.ru.md)

![macOS 15+](https://img.shields.io/badge/macOS-15%2B-141413?style=flat-square)
![Apple Silicon](https://img.shields.io/badge/Apple_Silicon-arm64-141413?style=flat-square)
![SwiftUI](https://img.shields.io/badge/SwiftUI-Zero_Dependencies-E5653D?style=flat-square)
![License: MIT](https://img.shields.io/badge/License-MIT-141413?style=flat-square)

</div>

---

Bimpy объединяет CLI-подписки (**Antigravity**, **ChatGPT · Codex**), локальный **Apple Intelligence**, локальные серверы (**Ollama**, **LM Studio**) и облачные API (**OpenAI**, **Anthropic**, **Gemini**, **OpenRouter**, **DeepSeek**, **Mistral**, **Grok**, любые OpenAI-совместимые серверы) в одном лёгком нативном приложении.

Написано на чистом SwiftUI, AppKit, SQLite, Keychain, PDFKit и WebKit - без единой внешней зависимости.

## Возможности

- **Нативная интеграция Antigravity и Codex** - Подключение в один клик через ваш аккаунт Google или ChatGPT. Bimpy сам находит установленный CLI, подтягивает доступные модели и поддерживаемые уровни рассуждения и показывает актуальные лимиты.
- **Независимый выбор модели и effort** - Переключайте модели и глубину рассуждений (`Низкая`, `Средняя`, `Высокая`, `Максимальная`) прямо в поле ввода без потери истории переписки.
- **Окно контекста и живые лимиты** - Всплывающая панель в поле ввода показывает заполнение контекста (инструкции, диалог, свободное место) и реальные квоты Antigravity и Codex с временем сброса.
- **Полка** - Полноценный экран с файлами, чатами и проектами в виде сетки или списка, предпросмотром в правом инспекторе и быстрыми шаблонами старта.
- **Проекты, ветвление и быстрый чат** - Группируйте чаты с общими инструкциями и файлами, создавайте ветки от любого сообщения и вызывайте быстрый чат из любого приложения по `⌥ Space`.
- **Локальность и приватность** - История хранится локально в SQLite, ключи API - в Связке ключей macOS. Без телеметрии, облачной синхронизации и скрытых платных переключений.
- **Два языка и две темы** - Русский и английский интерфейс, светлая и тёмная темы.

## Провайдеры

Подробности подключения и адреса серверов - в [PROVIDERS.ru.md](PROVIDERS.ru.md).

| Категория | Провайдеры |
| :--- | :--- |
| **CLI-агенты и подписки** | Antigravity (`agy`), ChatGPT · Codex (`codex`) |
| **На Mac и локально** | Apple Intelligence (macOS 26+), Ollama, LM Studio |
| **Облачные API** | OpenAI, Anthropic, Gemini, OpenRouter, DeepSeek, Mistral, Grok, Свой сервер |

## Горячие клавиши

| Сочетание | Действие |
| :--- | :--- |
| `⌘ N` / `⇧ ⌘ N` | Новый чат / Новое окно |
| `⌘ K` | Палитра команд и поиск по чатам |
| `⇧ ⌘ M` | Выбор модели |
| `⇧ ⌘ S` | Показать / скрыть боковую панель |
| `⌥ Space` | Быстрый чат (настраивается) |
| `⌘ ,` | Настройки |
| `Enter` / `⇧ Enter` | Отправить / Новая строка |

## Скачать

Свежий `Bimpy-x.y.z.dmg` лежит в [Releases](https://github.com/orva-dev/Bimpy/releases/latest). Открой образ и перетащи **Bimpy** в **Программы**.

Сборка подписана локально (без Developer ID и нотаризации). При первом запуске нажми на приложение правой кнопкой → **Открыть**.

## Разработка

Исходники лежат в `Bimpy/`. Тесты ядра запускаются без проектных файлов Xcode:

```bash
bash Tests/run.sh
```

## Архитектура

```text
Bimpy/
├── Main.swift          # Точка входа, меню, глобальный хоткей, быстрый чат
├── Workspace.swift     # Основное окно, сайдбар, экран «Полка», палитра команд
├── Conversation.swift  # Диалог, поле ввода, селекторы модели, effort и режима
├── Models.swift        # Каталог моделей, группировка, иконки, резолв effort
├── Agent.swift         # Адаптеры Antigravity (agy) и Codex (codex app-server)
├── Transport.swift     # HTTP/SSE API и адаптер Apple Intelligence
├── Settings.swift      # Настройки, подключения, видимость моделей, лимиты
├── Components.swift    # Общие UI-компоненты, виджет квот, поповер контекста
├── Document.swift      # Рендер Markdown, подсветка кода, инспектор файлов
├── Profile.swift       # Локальный профиль и статистика активности
├── Data.swift          # SQLite, Keychain, модели данных
└── Localizable.xcstrings
```

## Хранение данных и безопасность

- **История и настройки чатов**: `~/Library/Application Support/studio.orva.Bimpy/history.sqlite`
- **API-ключи**: Связка ключей macOS (`studio.orva.Bimpy`)
- **Временные чаты**: живут только в памяти, в SQLite не сохраняются
- **Безопасность CLI**: Antigravity запускается с `--sandbox` и нативной проверкой разрешений; Codex работает в режиме `read-only`.

## Лицензия

MIT - © 2026 [ORVA DEV](https://github.com/ORVA-dev)
