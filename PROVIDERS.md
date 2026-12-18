# Providers

[English](PROVIDERS.md) · [Русский](PROVIDERS.ru.md)

Each connection in Bimpy maintains its own model catalog and visibility settings. Open **Settings → Connections** (`⌘ ,`) to add, refresh, or disconnect providers.

## CLI Subscriptions & Agents

### Antigravity (`agy`)

Bimpy detects `~/.local/bin/agy` (and standard Homebrew/local paths) automatically, even when launched outside Terminal.

1. Install the official [Antigravity CLI](https://antigravity.google/docs/getting-started/?tab=cli) if not already installed:
   ```bash
   curl -fsSL https://antigravity.google/cli/install.sh | bash
   ```
2. Open **Settings → Connections → Add connection → Antigravity** and click **Connect**.
3. Bimpy reuses your existing Google session (or opens browser sign-in if needed), fetches available models from `agy models`, maps supported reasoning efforts (`Low`, `Medium`, `High`, `XHigh`) automatically, and reads quota usage via `agy usage`.

Antigravity requests run with `--sandbox` and native CLI permission checks preserved.

### ChatGPT · Codex (`codex`)

Bimpy communicates with the official `codex app-server` over stdio and detects `codex` in standard local paths and inside `ChatGPT.app`.

1. Open **Settings → Connections → Add connection → ChatGPT · Codex** and click **Connect**.
2. Sign in with ChatGPT in your browser if prompted.
3. Bimpy loads available models, supported reasoning levels, and live rate-limit windows (`account/rateLimits/read`).

Codex runs in `read-only` sandbox mode with tool approval disabled.

## On-Device & Local Models

| Provider | Endpoint / Runtime | Notes |
| :--- | :--- | :--- |
| **Apple Intelligence** | Foundation Models (macOS 26+) | On-device, text only |
| **Ollama** | `http://127.0.0.1:11434/v1` | Start Ollama and pull a model before connecting |
| **LM Studio** | `http://127.0.0.1:1234/v1` | Enable the local OpenAI-compatible server |

## Cloud APIs

API keys are stored securely in macOS Keychain.

| Provider | Base URL |
| :--- | :--- |
| **OpenAI** | `https://api.openai.com/v1` |
| **Anthropic** | `https://api.anthropic.com/v1` |
| **Gemini API** | `https://generativelanguage.googleapis.com/v1beta/openai` |
| **OpenRouter** | `https://openrouter.ai/api/v1` |
| **DeepSeek** | `https://api.deepseek.com` |
| **Mistral** | `https://api.mistral.ai/v1` |
| **Grok** | `https://api.x.ai/v1` |
| **Custom** | Any HTTPS OpenAI-compatible `/v1` endpoint (HTTP allowed on `localhost`) |
