# Star Bot

[English](README.en.md) | [简体中文](README.md)

[![GitHub stars](https://img.shields.io/github/stars/xpanagix/harness-bot?style=social)](https://github.com/xpanagix/harness-bot/stargazers) [![Checks](https://img.shields.io/github/actions/workflow/status/xpanagix/harness-bot/ci.yml?label=checks)](https://github.com/xpanagix/harness-bot/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/xpanagix/harness-bot?display_name=tag)](https://github.com/xpanagix/harness-bot/releases/latest) [![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE) [![Python 3.12](https://img.shields.io/badge/Python-3.12-blue.svg)](pyproject.toml) [![Flutter 3.47](https://img.shields.io/badge/Flutter-3.47-02569B.svg)](star_bot_app)

> One backend, one polished app. Deep research, multi-agent orchestration, and hands-on execution — right in your pocket.

## Full Demo

**[▶ Watch the full demo video (108s · MP4 · 24 MB)](docs/demo.mp4)**  |  [Bilibili (16:9 walkthrough)](https://www.bilibili.com/video/BV1vxSLz5EUz) · [Bilibili (108s demo)](https://www.bilibili.com/video/BV1JdSLz9EXw)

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

**Star Bot = general-purpose agent backend + Flutter Android app**: deep research, multi-agent orchestration, browser and computer use. The backend is built on the [OpenHands Agent SDK](https://github.com/OpenHands/software-agent-sdk); the app offers a full-width answer canvas, live thinking trace, execution steps, source citations, an agent roster, and automatic light/dark themes.

- Python 3.12 + FastAPI + SSE
- Event-sourced sessions that can be resumed, interrupted, and approved
- Models: Alibaba Cloud Model Studio Qwen 3.8 (`qwen3.8-flash` / `qwen3.8-max` via an OpenAI-compatible endpoint)
- Full-text session search, usage & activity visualizations, manual context compaction, cross-session references
- Flutter 3.47 Android client: material-glass shell, pet-shaped agent avatars, tactile effort slider
- Local-first: no Docker or WSL needed; terminal commands on Windows use PowerShell

---

## 1. Quick start

**On Windows, double-click `start.bat`** in the project root (dependencies install automatically on first run).

Or from the command line, using Python 3.12:

```bash
cd <project-root>
uv sync --python 3.12
.venv/Scripts/python.exe run.py
```

> If you hit `ModuleNotFoundError: No module named 'pydantic_settings'`, you are running system Python 3.13 instead of the project's Python 3.12 virtual environment. Activating the venv in PowerShell does not change the interpreter used by VS Code's Run button — call `.venv/Scripts/python.exe` explicitly, or pick it via `Python: Select Interpreter` in VS Code.

Dependencies are also listed in `requirements.txt`:

```bash
pip install -r requirements.txt
```

Or launch directly with uvicorn:

```bash
uv run uvicorn app.main:app --host 127.0.0.1 --port 8000
```

Open <http://127.0.0.1:8000/docs> for the interactive API reference.

### Flutter Android client

Source is in `star_bot_app/`, sharing the same backend:

```bash
cd star_bot_app
flutter pub get
flutter run                      # debug on emulator
flutter build apk --release      # build/app/outputs/flutter-apk/app-release.apk
```

1. In Settings → Backend URL, use `http://10.0.2.2:8000` for the Android emulator or your computer's LAN IP for a physical device. Leave the token field empty when authentication is off.
2. The chat view only scrolls the message flow; the session drawer, agent roster and pet appearance editor, rooms, automations, artifacts, and settings all use mobile layouts. Agent avatars are customizable pets (Blobatar style) with blinking, breathing, and speaking mouth shapes.
3. Effort has three steps — Fast / Balanced / Deep. Tap a label or drag the thumb; it snaps and saves immediately, with an "applies after this turn" hint while running. Tapping the agent name at the top opens the panel in place below the composer, sharing the same shell as the attachment sheet; the message flow yields height automatically, and focusing the input, pressing Back, or tapping "×" closes it. The "+" sheet keeps only File / Album / Camera.
   - Light theme: white card + Canvas rocket-trail orbit, with the current agent's pet as the thumb.
   - Dark theme: gradient card + dot-matrix flame track, with flame length, brightness, and drag glow varying by level.
4. The two effort panels are adapted from [dsh-claude-slider](https://github.com/yicun0316/dsh-claude-slider) and [dsh-effort-slider](https://github.com/2768651338/dsh-effort-slider). The original dark flame used three WebGL2 passes; because Flutter fragment shaders cannot hold an FBO, `shaders/effort_fire.frag` folds it into a single pass — analytic trails replace previous-frame persistence and analytic bloom approximates the blur pass, falling back to a gradient track when shaders are unavailable.
5. Themes support Light / Dark / Follow System (Light by default); haptics can be switched off independently; message density offers Standard / Compact.
6. The session drawer supports full-text search across titles and message content, jumping straight to a hit and highlighting it. The bottom entry opens the usage view — 7 / 30 / 90 day ranges, an overview (total tokens and turns, input/output/cache composition bar), a 26-week activity heatmap (tap a cell for that day's tokens), an activity trend (tap any day for readings), a model share ring, and TOP model / agent rankings.
   Above the composer there is no card by default — just a compact "Context · used / 128k · 24px ring" row; the arc reflects real occupancy (8% is 8%, not a full circle), colored in four segments for conversation / tools / system / reserved output, with the percentage in the center and a warning color past 85%. Tap the row to expand the composition bar and readings in place without covering the input. On entry, the composition bar, heatmap, trend, share ring, and ranking bars play a 760ms staggered animation, or settle immediately when "Reduce motion" is on.
7. Long sessions can be compacted manually (a "context compacted" card appears in the message flow, expandable to read and copy the summary); "Reference other sessions" brings conclusions from up to 3 chats into the current context; multiple messages can be exported as Markdown.
8. Agents support sharing and import: export from the agent editor as JSON and import on another device to reproduce the persona, capabilities, and avatar.
9. An empty chat shows a three-step onboarding (connect backend → pick model → meet your agents), repeatable from Settings. When a task finishes while you are on another page, a "Finished this task" notification lets you jump back; running agents change expression with their tool actions.
10. Empty chats offer 4 quick prompts that fill the composer in one tap; long-pressing any message lets you copy or quote it into the input as a Markdown block; the message flow inserts date separators by day.
11. Transient feedback for copy, favorite, export, and quote validation floats from the top of the page (just below the top bar) via `design/widgets/app_toast.dart`, sharing one card style in light and dark; it slides away after about 2 seconds without intercepting taps or covering the composer. Toasts triggered inside drawers and sheets capture the root overlay before the sheet closes, so they stay visible.

Copy `.env.example` to `.env` and fill in your own key and model tiers; the template holds placeholders only.

> If Star Bot looks interesting, a ⭐ helps others find it. Ideas and issues are always welcome.

---

## 2. Architecture

```
Flutter Android (Star Bot, conversation & execution UI)
   │
   ▼
FastAPI (app/api.py)
   ├── RuntimeManager / SessionRuntime (app/runtime.py)
   │      ├── OpenHands Conversation (event sourcing, persistence, confirmation policy)
   │      ├── EventBus (events.jsonl + live broadcast + replay)
   │      └── Approvals / interrupts / artifacts
   │
   ├── Agent presets (app/agents.py)
   │      ├── research        single-agent deep research
   │      ├── research_team   multi-agent orchestration (task / sub-agents)
   │      └── general         terminal + files + browser + search
   │
   ├── Custom tools (app/tools/)
   │      ├── web_search      Tavily / Bocha / Bing RSS / DuckDuckGo
   │      ├── fetch_url       article extraction (trafilatura), SSRF-guarded
   │      └── write_report    structured Markdown reports
   │
   └── Storage
          ├── SQLite            data/harness.db
          ├── Event logs        data/sessions/<id>/events.jsonl
          ├── SDK persistence   data/persistence/<id>/
          └── Per-session space data/workspaces/<id>/
```

---

## 3. Presets and agents

| Preset | Best for | Capabilities | Default tier |
|---|---|---|---|
| `auto` (default) | Adaptive: answers simple questions directly, searches / executes / delegates on complex ones | task, terminal, file editor, task tracker, web search, fetch, report, browser; sub-agents: researcher / browser_researcher / critic / writer | Fast |
| `research` | Deep research, fact-checking, cited reports | web search, fetch, report, file editor, task tracker, browser | Fast |
| `research_team` | Task breakdown + parallel sub-agents | task, web search, fetch, report, file editor, task tracker; sub-agents with 10–20 iteration limits and task boundaries | Deep |
| `general` | General execution, browser / terminal operations | terminal, file editor, task tracker, web search, fetch, report, browser | Fast |

You can switch between Fast / Balanced / Deep tiers inside a session without losing context.

### Agent roster

Beyond presets, create custom agents like contacts: each has a name, pet avatar, persona, capability set, and default effort. When you start a chat with an agent, its preset and model are used and its persona is folded into the system prompt; a snapshot of the persona is kept in the session, so later edits or deletions won't change conversations already in progress.

Three built-in agents come with Tabler Icons portraits (user-search / user-cog / user-edit), swappable in the editor (8 options).

Each agent keeps its own long-term memory. Say "remember…" in chat and the agent writes it down itself, or add entries manually in the app. The most recent 40 memories are included when a new session starts, so it genuinely remembers you. Memories can be reviewed and deleted one by one in the agent editor.

### Multi-agent rooms

Two modes. **Group**: the `@mentioned` member replies; with no mention, the member who has spoken least takes the turn. **Round-table**: one prompt triggers every member in order, and each can see what the others just said. Replies use a continuous per-agent session in that room, with recent room conversation injected into context, so members know what each other said. Only one reply runs at a time in a room.

Shared room memory is injected into every member's context, so facts established in a round-table survive speaker changes. The room settings sheet in the app lets you add or remove members and inspect or delete shared memories.

### Scheduled automations

Each automation is bound to an agent and supports three rhythms: daily at `HH:MM`, selected weekdays, or every N minutes. When it fires, a session is created and the prompt runs as that agent; results stay in your history, and status (running / waiting for confirmation / failed) is shown on the automation card. The scheduler starts with the backend and resumes from its saved next-run time after a restart.

Confirmation policy: **Ask on risk** (default — high-risk and unknown-risk actions ask), **Ask every time**, or **Fully automatic** (only recommended in a controlled environment).

---

## 4. Reports and artifacts

Structured Markdown reports automatically append a "References" section. Generated reports and other workspace files (images, documents, code) can be previewed, downloaded, or shared right from the app's artifacts view. Select multiple messages and export them as Markdown to keep notes.

---

## 5. Configuration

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
| `HARNESS_CORS_ORIGIN_REGEX` | `^https?://(localhost\|127\.0\.0\.1)(:\d+)?$` | Default local-origin CORS rule |
| `HARNESS_SEARCH_PROVIDER` | `auto` | `auto` / `tavily` / `bocha` / `bing` / `duckduckgo` |
| `TAVILY_API_KEY` / `BOCHA_API_KEY` | empty | Optional search provider keys |
| `HARNESS_MAX_OUTPUT_TOKENS` | `8192` | Per-response output cap |
| `HARNESS_LLM_TIMEOUT` | `180` | Model timeout in seconds |
| `HARNESS_MAX_ITERATION_PER_RUN` | `150` | Max steps per run |
| `HARNESS_MAX_OPEN_SESSIONS` | `12` | In-memory session cap; idle sessions are evicted |
| `HARNESS_FETCH_MAX_CHARS` / `HARNESS_FETCH_MAX_BYTES` | `30000` / `3000000` | Web page fetch limits |

`.env` is gitignored — never commit real credentials. Share `.env.example` instead.

In-app settings: backend URL, access token, default effort and model, confirmation policy (every / risk / automatic), theme (light / dark / system), haptics, message density, and reduced motion.

---

## 6. Security notes and limits

- **Directory-level isolation, not an OS sandbox**: terminal actions in `auto` / `general` run with the privileges of the user who started the backend. It listens on `127.0.0.1` by default; before exposing it externally, set `HARNESS_API_TOKEN` and put it behind a reverse proxy. Binding to a non-loopback address without a token produces a startup warning.
- **CORS allows localhost by default**: set `HARNESS_CORS_ORIGINS` explicitly for remote web access, and avoid `*` unless you truly need it.
- `fetch_url` parses and blocks private, loopback, and link-local addresses, re-checking on every redirect; it is not a complete egress sandbox.
- **Sub-agent limits and approvals**: sub-agents in `research_team` run without interactive confirmation relay, bounded by 10–20 iterations and a per-task execution cap. They only have search / browsing / reporting tools — **no terminal**. For terminal operations that need confirmation, use the `auto`, `general`, or `research` single-agent presets.
- **The browser executor is shared at process level**: concurrent browser tasks across sessions may interfere, so run browser tasks serially.
- A locally available Chromium-based browser is required. If none is detected, install one with `uv run playwright install chromium`.

---

## 7. Credits

Open-source projects this design learned from — thanks to their authors:

| Project | What we took inspiration from |
|---|---|
| [OpenMausBot](https://github.com/milind-soni/OpenMausBot) (Apache-2.0) | "Agents as contacts" roster, per-bot model / persona / memory, multi-bot rooms, inline approvals, model switching mid-chat; automation and trigger product shape |
| [OpenManus](https://github.com/FoundationAgents/OpenManus) (MIT) | Adaptive planning and multi-agent delegation |
| [Open WebUI](https://github.com/open-webui/open-webui) / [LobeChat](https://github.com/lobehub/lobe-chat) | Full-width answer canvas, collapsible execution trace, session management |
| [assistant-ui](https://github.com/assistant-ui/assistant-ui) / Vercel AI SDK generative UI | Reasoning / tool / answer separation and action bar structure |
| [Claude Code](https://claude.com/claude-code) | `/effort`-style effort slider, progressive skill disclosure |
| [dsh-claude-slider](https://github.com/yicun0316/dsh-claude-slider) | Light effort glass card, rocket-trail particle orbit, drag snapping |
| [dsh-effort-slider](https://github.com/2768651338/dsh-effort-slider) (BSD-3-Clause) | Dark effort card and WebGL dot-matrix flame, ported to a single-pass Flutter fragment shader |
| [Conduit](https://github.com/cogwheel0/conduit) | Mobile chat shell, message rendering, composer and inline attachment sheet |
| [Hermes Console](https://github.com/xP3ta/hermes-console) | Blobatar pet avatars and expression animations |
| [liquid_glass_widgets](https://pub.dev/packages/liquid_glass_widgets) | Glass material for top bar, composer, and sheets |
| [Perplexity](https://www.perplexity.ai/) | Source citation chips and "answer first, evidence below" layout |

---

## 8. Directory layout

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

---

## 9. Community & contributing

- [Discussions](https://github.com/xpanagix/harness-bot/discussions) — ideas, usage show-and-tell, roadmap
- [Issues](https://github.com/xpanagix/harness-bot/issues) — bug reports and feature requests; look for `good first issue` to get started
- [Contributing Guide](CONTRIBUTING.md) — local setup and PR checklist
- [Releases](https://github.com/xpanagix/harness-bot/releases) — changelog and downloads
- [Sponsors](https://github.com/sponsors/xpanagix) — support ongoing development

If Star Bot looks interesting, a ⭐ helps others find it.
