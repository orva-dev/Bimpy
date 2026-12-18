# Провайдеры

[English](PROVIDERS.md) · [Русский](PROVIDERS.ru.md)

У каждого подключения в Bimpy свой список моделей и настройки видимости. Откройте **Настройки → Подключения** (`⌘ ,`), чтобы добавить, обновить или отключить источник.

## CLI-подписки и агенты

### Antigravity (`agy`)

Bimpy автоматически находит `~/.local/bin/agy` (а также стандартные каталоги Homebrew и локальные пути), включая запуск приложения вне Терминала.

1. Установите официальный [Antigravity CLI](https://antigravity.google/docs/getting-started/?tab=cli), если он ещё не установлен:
   ```bash
   curl -fsSL https://antigravity.google/cli/install.sh | bash
   ```
2. Откройте **Настройки → Подключения → Добавить подключение → Antigravity** и нажмите **Подключить**.
3. Bimpy использует текущую сессию Google (или откроет вход в браузере), автоматически загрузит доступные модели из `agy models`, сопоставит поддерживаемые уровни effort (`Низкая`, `Средняя`, `Высокая`, `Максимальная`) и прочитает лимиты через `agy usage`.

Запросы Antigravity выполняются с `--sandbox` и сохранением нативных разрешений CLI.

### ChatGPT · Codex (`codex`)

Bimpy работает с официальным `codex app-server` по stdio и находит `codex` в локальных каталогах и внутри `ChatGPT.app`.

1. Откройте **Настройки → Подключения → Добавить подключение → ChatGPT · Codex** и нажмите **Подключить**.
2. При необходимости подтвердите вход через ChatGPT в браузере.
3. Bimpy загрузит список моделей, уровни рассуждений и текущие окна лимитов (`account/rateLimits/read`).

Codex запускается в режиме `read-only` без подтверждения внешних инструментов.

## Локальные модели

| Провайдер | Адрес / движок | Примечание |
| :--- | :--- | :--- |
| **Apple Intelligence** | Foundation Models (macOS 26+) | На устройстве, только текст |
| **Ollama** | `http://127.0.0.1:11434/v1` | Запустите Ollama и загрузите модель |
| **LM Studio** | `http://127.0.0.1:1234/v1` | Включите локальный OpenAI-совместимый сервер |

## Облачные API

Ключи API хранятся в Связке ключей macOS.

| Провайдер | Базовый URL |
| :--- | :--- |
| **OpenAI** | `https://api.openai.com/v1` |
| **Anthropic** | `https://api.anthropic.com/v1` |
| **Gemini API** | `https://generativelanguage.googleapis.com/v1beta/openai` |
| **OpenRouter** | `https://openrouter.ai/api/v1` |
| **DeepSeek** | `https://api.deepseek.com` |
| **Mistral** | `https://api.mistral.ai/v1` |
| **Grok** | `https://api.x.ai/v1` |
| **Свой сервер** | Любой HTTPS OpenAI-совместимый URL (HTTP разрешён на `localhost`) |
