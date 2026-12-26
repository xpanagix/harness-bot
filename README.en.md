# Star Bot

[English](README.en.md) | [简体中文](README.md)

> One backend, one polished app. Deep research, multi-agent orchestration, and hands-on execution — right in your pocket.

## Full Demo

**[▶ Watch the full demo video (108s · MP4 · 24 MB)](docs/demo.mp4)**

The video lives at `docs/demo.mp4` in this repo — click to play in the browser or download it. Here are stills taken straight from it.

| Light chat canvas | Dark answer canvas |
| :---: | :---: |
| <img src="docs/screenshots/01-chat-light.jpg" width="260"> | <img src="docs/screenshots/10-chat-dark.jpg" width="260"> |

| Tables & code rendering | Attachment sheet (file / album / camera) |
| :---: | :---: |
| <img src="docs/screenshots/02-markdown-render.jpg" width="260"> | <img src="docs/screenshots/03-attachments.jpg" width="260"> |

| Session drawer & agent roster | Dark settings |
| :---: | :---: |
| <img src="docs/screenshots/07-agent-drawer.jpg" width="260"> | <img src="docs/screenshots/08-settings-dark.jpg" width="260"> |

| Creating an agent: pet & persona | Creating an agent: capabilities & effort |
| :---: | :---: |
| <img src="docs/screenshots/04-agent-pet.jpg" width="260"> | <img src="docs/screenshots/05-agent-capabilities.jpg" width="260"> |

| New automation | Circular time picker |
| :---: | :---: |
| <img src="docs/screenshots/06-automation-form.jpg" width="260"> | <img src="docs/screenshots/06b-automation-time.jpg" width="260"> |

| Dark effort slider (dot-matrix flame) | Dark Markdown & code detail |
| :---: | :---: |
| <img src="docs/screenshots/09-effort-slider-dark.jpg" width="260"> | <img src="docs/screenshots/02-markdown-render.jpg" width="260"> |

---

## What it is

Star Bot is a **FastAPI backend** paired with a **Flutter Android app**, built on the [OpenHands Agent SDK](https://github.com/OpenHands/software-agent-sdk). It searches the web, reads pages, runs commands, writes files, and produces structured reports — asking before risky actions. Conversations can be paused, interrupted, and resumed; long ones can be compacted, and conclusions from other chats can be pulled into the current one.

Runs locally with no Docker or WSL required.

## Highlights

- **Effort, by feel**: Fast / Balanced / Deep. Tap a label or drag the thumb — it snaps and saves immediately. Light theme uses a white card with a rocket-trail orbit; dark theme uses a gradient card with a dot-matrix flame whose length and glow respond to the level.
- **Agent roster**: Create agents like contacts — give them a name, a pet avatar (with blinking, breathing, and speaking mouth shapes), a persona, a capability set, and a default effort. Each agent has its own long-term memory, so it remembers what you told it across sessions. Export any agent to JSON to share it.
- **Multi-agent rooms**: In group mode, `@mention` picks who replies, or turn-taking rotates through members. In round-table mode, each member sees what the others said, plus a shared room memory so context isn't lost when speakers change.
- **Scheduled automations**: Bind a task to an agent and run it daily, on chosen weekdays, or every N minutes. Results stay in your history and scheduling continues after a restart.
- **Reports & artifacts**: Structured Markdown reports with sources, PDF / Word / Excel / image attachment parsing, artifact preview, multi-message Markdown export, and speech playback (system voice first, backend fallback).
- **The small things**: automatic light/dark themes, full-text session search with highlighted matches, a segmented context-usage ring, a 26-week activity heatmap, trend and share visualizations, haptics toggle, reduced-motion switch, three-step onboarding, and completion notifications.

## Quick start

On Windows, double-click `start.bat` in the project root (dependencies install automatically on first run). Or run manually with Python 3.12:

```bash
uv sync --python 3.12
.venv/Scripts/python.exe run.py
```

Open <http://127.0.0.1:8000/docs> for interactive API docs. Dependencies are also listed in `requirements.txt`.

### Android client

```bash
cd star_bot_app
flutter pub get
flutter run                 # emulator
flutter build apk --release # release APK
```

In Settings → Backend URL, use `http://10.0.2.2:8000` for the Android emulator or your computer's LAN IP for a physical device. Leave the token field empty if authentication is off.

## Configuration

Copy the template and fill in your own values:

```bash
cp .env.example .env
```

| Variable | Default | Purpose |
|---|---|---|
| `DASHSCOPE_API_KEY` | — | Alibaba Cloud Model Studio key (required) |
| `DASHSCOPE_BASE_URL` | DashScope compatible endpoint | OpenAI-compatible base URL |
| `HARNESS_DEFAULT_MODEL_FAST` | `qwen3.8-flash` | Fast tier model |
| `HARNESS_DEFAULT_MODEL` | `qwen3.8-flash` | Balanced tier model |
| `HARNESS_DEFAULT_MODEL_STRONG` | `qwen3.8-max` | Deep tier model |
| `HARNESS_DATA_DIR` | `./data` | Data root directory |
| `HARNESS_HOST` / `HARNESS_PORT` | `127.0.0.1` / `8000` | Listen address and port |
| `HARNESS_API_TOKEN` | empty | Enables access authentication when set |
| `HARNESS_CORS_ORIGINS` | empty | Comma-separated origins or `*`; defaults to localhost only |
| `HARNESS_SEARCH_PROVIDER` | `auto` | `auto` / `tavily` / `bocha` / `bing` / `duckduckgo` |
| `TAVILY_API_KEY` / `BOCHA_API_KEY` | empty | Optional search provider keys |
| `HARNESS_MAX_OUTPUT_TOKENS` | `8192` | Per-response output cap |
| `HARNESS_LLM_TIMEOUT` | `180` | Model timeout in seconds |
| `HARNESS_MAX_ITERATION_PER_RUN` | `150` | Max steps per run |
| `HARNESS_MAX_OPEN_SESSIONS` | `12` | In-memory session cap; idle sessions are evicted |
| `HARNESS_FETCH_MAX_CHARS` / `HARNESS_FETCH_MAX_BYTES` | `30000` / `3000000` | Web page fetch limits |

`.env` is gitignored — never commit real credentials. Share `.env.example` instead.

In-app settings: backend URL, access token, default effort and model, confirmation policy (every / risky / automatic), theme (light / dark / system), haptics, message density, and reduced motion.

## Directory layout

```
start.bat              One-click Windows launcher
run.py                 Entry point
.env.example           Environment template (no secrets)
app/                   FastAPI backend: runtime, agent presets, rooms, automations, search, TTS
star_bot_app/          Flutter Android client: chat, agents, rooms, automations, themes, shaders
design/                App visual design specs and icons
docs/demo.mp4          Full demo video
docs/screenshots/      UI screenshots
vendor/                Editable SDK packages required by the backend
```
