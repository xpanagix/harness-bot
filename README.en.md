# Star Bot

[English](README.en.md) | [简体中文](README.md)

> One backend, one polished client. Deep research, multi-agent orchestration, and hands-on execution — right in your pocket.

![Star Bot dark chat canvas](docs/screenshots/chat-dark.jpg)

[Watch the full demo (108s, MP4)](docs/demo.mp4) · [Agent roster & session drawer](docs/screenshots/agents-drawer.jpg) · [Scheduled automations](docs/screenshots/automation-scheduler.jpg) · [Light theme](docs/screenshots/chat-light.jpg)

---

Star Bot pairs a general-purpose agent backend with a **Flutter Android app** talking to the same REST + SSE `/v1` API. The backend is built on the [OpenHands Agent SDK](https://github.com/OpenHands/software-agent-sdk); the clients share a full-width answer canvas, live thinking trace, execution steps, source citations, agent roster, and automatic light/dark themes.

- Python 3.12 + FastAPI + SSE, event-sourced sessions that can be resumed, interrupted, and approved
- Works out of the box with Alibaba Cloud Model Studio (Qwen via OpenAI-compatible endpoint), or any compatible model
- Full-text session search, token & cost analytics (CNY pricing), manual context compaction, cross-session references
- Flutter 3.47 Android client with a material-glass shell, pet-shaped agent avatars, and a tactile effort slider
- Local-first: no Docker or WSL required; terminal commands on Windows use PowerShell

## What it can do

| Capability | Details |
|---|---|
| **Adaptive agent presets** | `auto` answers simple questions directly and escalates to search, browser, terminal, or sub-agents when a task calls for it. Also `research`, `research_team`, and `general`. |
| **Agent roster** | Create custom agents with names, pet avatars, personas, tool sets, and a default effort level. Each agent keeps its own long-term memory, so it actually remembers you across sessions. |
| **Multi-agent rooms** | Group chats with `@mention` routing or round-table discussions where agents see each other's replies and share room memory. |
| **Automations** | Daily, weekly, or interval schedules bound to an agent; results land in your session history and survive backend restarts. |
| **Human-in-the-loop** | `risky` (default), `always`, or `never` approval modes before tool execution. |
| **Artifacts & reports** | Structured Markdown reports, generated files, attachments, vision input, and Edge TTS speech output (no API key needed for TTS). |
| **UI craft** | Three-step effort slider (Fast / Balanced / Deep) with light rocket-trail and dark single-pass shader flame animations, 26-week activity heatmap, cost breakdown rings, entrance choreography, and a reduced-motion switch. |

## Architecture

```
Android app / Flutter Android
   │  REST + SSE (/v1)
   ▼
FastAPI (app/api.py)
   ├── RuntimeManager / SessionRuntime (app/runtime.py)
   │      ├── OpenHands Conversation (event sourcing, persistence, approval policy)
   │      ├── EventBus (events.jsonl + SSE broadcast + Last-Event-ID replay)
   │      └── Approvals / interrupts / artifacts
   ├── Agent presets (app/agents.py)
   │      ├── research / research_team / general / auto
   │      └── custom bots + long-term memory
   ├── Custom tools (app/tools/)
   │      └── web_search / fetch_url (SSRF-guarded) / write_report
   └── Storage
          └── SQLite + per-session event logs, persistence state, workspaces
```

## Quick start

Copy the example environment file and add your own key:

```bash
cp .env.example .env
# then set DASHSCOPE_API_KEY in .env
```

On Windows, double-click `start.bat` (it installs dependencies on first run). Or run manually:

```bash
uv sync --python 3.12
.venv/Scripts/python.exe run.py
```

Then open <http://127.0.0.1:8000/docs> for the interactive API reference. The main dependencies are also listed in `requirements.txt`.

### Android client

```bash
cd star_bot_app
flutter pub get
flutter run                 # emulator
flutter build apk --release # release APK
```

In Settings → Backend URL, use `http://10.0.2.2:8000` for the Android emulator or your computer's LAN IP for a physical device.

## Configuration

See `.env.example` for the full set of variables: `DASHSCOPE_API_KEY`, `DASHSCOPE_BASE_URL`, and the three model-tier defaults (`HARNESS_DEFAULT_MODEL_FAST`, `HARNESS_DEFAULT_MODEL`, `HARNESS_DEFAULT_MODEL_STRONG`). Optional `HARNESS_API_TOKEN` enables Bearer / `X-API-Key` authentication. Never commit your real `.env`.

## API overview

All endpoints are prefixed with `/v1`: `/health`, `/models`, `/presets`, `/sessions`, `/search`, `/usage`, `/tts`, `/bots`, `/rooms`, `/automations`, `/artifacts`, and `/messages` (SSE streaming). `GET /v1/health` returns a `features` list so clients can adapt to the capabilities available on the server.

## Notes

- This project stores conversations and generated files locally under `data/` (gitignored).
- `vendor/software-agent-sdk/` contains the two editable OpenHands SDK packages required by `pyproject.toml`, so the backend runs after a plain `uv sync`.
- See [README.md](README.md) for the full Chinese documentation, including API payloads, cost calculation, and security boundaries.
