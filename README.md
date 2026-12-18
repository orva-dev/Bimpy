<div align="center">

<img src="Bimpy/AppIcon.icon/Assets/Bimpy.svg" width="84" height="84" alt="Bimpy" />

# Bimpy

**A fast, native macOS desktop workspace for every AI model you use.**

[English](README.md) · [Русский](README.ru.md)

![macOS 15+](https://img.shields.io/badge/macOS-15%2B-141413?style=flat-square)
![Apple Silicon](https://img.shields.io/badge/Apple_Silicon-arm64-141413?style=flat-square)
![SwiftUI](https://img.shields.io/badge/SwiftUI-Zero_Dependencies-E5653D?style=flat-square)
![License: MIT](https://img.shields.io/badge/License-MIT-141413?style=flat-square)

</div>

---

Bimpy brings subscription CLIs (**Antigravity**, **ChatGPT · Codex**), on-device **Apple Intelligence**, local servers (**Ollama**, **LM Studio**), and cloud APIs (**OpenAI**, **Anthropic**, **Gemini**, **OpenRouter**, **DeepSeek**, **Mistral**, **Grok**, custom OpenAI-compatible endpoints) into a single lightweight native app.

Built purely with SwiftUI, AppKit, SQLite, Keychain, PDFKit, and WebKit. Zero third-party packages.

## Highlights

- **First-class Antigravity & Codex integration** — Connect once at the provider level with your existing Google or ChatGPT session. Bimpy discovers installed CLIs automatically, fetches available models and supported reasoning levels, and displays live usage limits.
- **Independent model & effort switching** — Switch models and reasoning effort (`Low`, `Medium`, `High`, `XHigh`) directly in the composer without losing conversation context.
- **Context window & live quota monitor** — Inspect estimated context usage (instructions, conversation, free capacity) alongside real-time Antigravity and Codex quota windows from a single popover in the composer.
- **Shelf** — Full-screen workspace hub for browsing attachments, chats, and projects in grid or list view, with instant document inspection and quick-start templates.
- **Projects, branching & quick chat** — Organize chats with shared instructions and files, branch from any message, or invoke a floating quick chat window from anywhere with `⌥ Space`.
- **Private & local by default** — Chat history lives locally in SQLite; API keys are stored in macOS Keychain. No telemetry, no cloud sync, no automatic paid fallback.
- **Bilingual UI** — Full English and Russian localization, Light and Dark appearance.

## Supported Providers

See [PROVIDERS.md](PROVIDERS.md) for setup details and endpoints.

| Category | Providers |
| :--- | :--- |
| **CLI Agents & Subscriptions** | Antigravity (`agy`), ChatGPT · Codex (`codex`) |
| **On-Device & Local** | Apple Intelligence (macOS 26+), Ollama, LM Studio |
| **Cloud APIs** | OpenAI, Anthropic, Gemini, OpenRouter, DeepSeek, Mistral, Grok, Custom OpenAI-compatible |

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `⌘ N` / `⇧ ⌘ N` | New chat / New window |
| `⌘ K` | Command palette & chat search |
| `⇧ ⌘ M` | Model switcher |
| `⇧ ⌘ S` | Toggle sidebar |
| `⌥ Space` | Global quick chat (configurable in Settings) |
| `⌘ ,` | Settings |
| `Enter` / `⇧ Enter` | Send / New line |

## Build from Source

Requires **macOS 15+** (Apple Silicon) and **Xcode 16+**.

```bash
git clone https://github.com/ORVA-dev/Bimpy.git
cd Bimpy
xcodebuild -project Bimpy.xcodeproj -scheme Bimpy -configuration Release build
```

Or open `Bimpy.xcodeproj` in Xcode, select the `Bimpy` scheme on **My Mac**, and press `⌘ R`.

To run the core test suite:

```bash
bash Tests/run.sh
```

## Architecture

Bimpy is intentionally compact and dependency-free:

```text
Bimpy/
├── Main.swift          # App entry point, menus, global hotkey, quick chat panel
├── Workspace.swift     # Split-view shell, sidebar, Shelf view, command palette
├── Conversation.swift  # Chat timeline, composer, model/effort/mode selectors
├── Models.swift        # Model catalog, family grouping, icons, effort resolution
├── Agent.swift         # Antigravity (agy) & Codex (codex app-server) adapters
├── Transport.swift     # HTTP/SSE API adapter & Apple Intelligence adapter
├── Settings.swift      # Preferences, Connections, Model visibility, Usage
├── Components.swift    # Shared UI components, quota widgets, context popover
├── Document.swift      # Markdown renderer, code highlighting, HTML/file inspector
├── Profile.swift       # Local profile & activity streak statistics
├── Data.swift          # SQLite persistence, Keychain vault, core models
└── Localizable.xcstrings
```

## Privacy & Data Storage

- **History & workspace**: `~/Library/Application Support/studio.orva.Bimpy/history.sqlite`
- **API keys**: macOS Keychain (`studio.orva.Bimpy`)
- **Temporary chats**: kept strictly in memory, never written to SQLite
- **CLI security**: Antigravity runs with `--sandbox` and native permission review; Codex runs in `read-only` mode.

## Third-Party Assets

Provider brand marks are bundled in `Bimpy/Assets.xcassets`. Licensing notes are listed in [Bimpy/ThirdParty.txt](Bimpy/ThirdParty.txt).

## License

MIT — © 2026 [ORVA DEV](https://github.com/ORVA-dev)
