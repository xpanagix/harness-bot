# Star Bot

[English](README.en.md) | [简体中文](README.md)

> 一个后端，两个客户端。把深度研究、多智能体编排与端到端执行，装进手机里。

![Star Bot 深色回答画布](docs/screenshots/chat-dark.jpg)

[完整功能演示视频（108 秒）](docs/demo.mp4) · [Agent 花名册与会话抽屉](docs/screenshots/agents-drawer.jpg) · [定时自动化](docs/screenshots/automation-scheduler.jpg) · [浅色回答画布](docs/screenshots/chat-light.jpg)

---


**Star Bot = 通用智能体后端 + Flutter Android 客户端**：深度研究 / 多智能体编排 / 浏览器与电脑操作。后端基于 [OpenHands Agent SDK](https://github.com/OpenHands/software-agent-sdk) 构建，对外提供 REST + SSE 接口；客户端共用同一套 `/v1` 接口，提供全宽回答画布、思考过程、执行步骤、来源引用、Agent 花名册与自动深浅色。

- Python 3.12 + FastAPI + SSE
- 事件溯源会话、可恢复、可中断、可审批
- 模型：阿里云百炼 Qwen 3.8（`qwen3.8-flash` / `qwen3.8-max`，通过 OpenAI 兼容接口）
- 会话全文搜索、Token 用量统计（阿里云真实单价，¥ 计价）、手动压缩上下文、跨会话引用
- Flutter 3.47 Android 客户端：材质玻璃外壳、宠物形象 Agent、回答强度动效（`star_bot_app/`）
- 本地运行，不需要 Docker / WSL；Windows 下终端使用 PowerShell

---

## 1. 快速启动

**Windows 直接双击项目根目录的 `start.bat`** 即可（首次运行会自动安装依赖）。

命令行启动（必须使用本项目 `.venv` 的 Python）：

```bash
cd D:\APP\harness-bot
uv sync --python 3.12
.venv\Scripts\python.exe run.py
```

> 若启动时报 `ModuleNotFoundError: No module named 'pydantic_settings'`，说明当前用的是系统 Python 3.13，而不是项目的 `.venv`（Python 3.12）。PowerShell 里激活虚拟环境不等于 VS Code 的「运行」按钮也会用虚拟环境：请按上面的命令显式调用 `.venv\Scripts\python.exe`，或直接双击 `start.bat`；在 VS Code 里用 `Python: Select Interpreter` 选中 `D:\APP\harness-bot\.venv\Scripts\python.exe`。

依赖也可以手动安装，清单见 `requirements.txt`：

```bash
pip install -r requirements.txt
```

也可以直接用 uvicorn：

```bash
uv run uvicorn app.main:app --host 127.0.0.1 --port 8000
```

打开 <http://127.0.0.1:8000/docs> 查看交互式 API 文档。

> **升级提示**：本版新增 `/v1/search`、`/v1/usage`（`days` 上限放宽到 365，响应带 `currency`）、`POST /v1/sessions/{id}/compact`、`reference_session_ids` 与房间记忆接口，并在 `app/agents.py` 中接入阿里云百炼的真实单价。如果后端进程还在运行旧代码，需要重启一次（`start.bat` 或 `run.py`）才能看到这些接口；客户端连不上新入口时先检查 `/v1/health` 的 `features` 是否包含 `search, usage, references, compaction, room_memory`。

### Flutter Android 客户端

源码在 `star_bot_app/`，调用同一套后端：

```bash
cd D:\APP\harness-bot\star_bot_app
flutter pub get
flutter run                      # 调试（模拟器）
flutter build apk --release      # 产物：build\app\outputs\flutter-apk\app-release.apk
```

1. 设置 → 后端地址：模拟器填 `http://10.0.2.2:8000`，真机填电脑局域网 IP；未启用鉴权时 API Token 留空。
2. 对话页只滚动消息流；会话抽屉、Agent 花名册与宠物外观编辑、房间、自动化、产物、设置均为移动端布局。Agent 头像使用可自定义的宠物形象（Blobatar 风格，带眨眼、呼吸与说话口型）。
3. 回答强度分快速 / 均衡 / 深度三档，点按档位或拖动拇指，松手吸附并立即保存；正在执行时切换会提示「本轮结束后生效」。点击顶部 Agent 名称即可打开，面板在输入栏下方就地展开（与附件面板同一套外壳），消息流会自动让出面板高度，聚焦输入框、按返回键或点「×」收起；「+」面板只保留文件 / 相册 / 拍照。
   - 浅色主题：白色卡片 + Canvas 火箭尾焰轨道，拇指是当前 Agent 的宠物；
   - 深色主题：渐变卡片 + 点阵火焰轨道，火焰长度、亮度与拖拽光晕随档位变化。
4. 两套强度面板分别移植自 [dsh-claude-slider](https://github.com/yicun0316/dsh-claude-slider) 与 [dsh-effort-slider](https://github.com/2768651338/dsh-effort-slider)。深色火焰原实现是 WebGL2 三趟渲染（模拟 / 模糊 / 合成），Flutter 片段着色器不能持有 FBO，因此在 `shaders/effort_fire.frag` 中折叠为单趟：火焰模型保持原样，前帧残影用解析拖影代替，模糊叠加用解析 bloom 近似；着色器不可用时自动退回渐变轨道。
5. 主题支持浅色 / 深色 / 跟随系统，默认浅色；触感反馈可单独关闭；消息密度可选标准 / 紧凑。
6. 会话抽屉支持全文搜索：命中标题或消息内容，点结果直接跳到该会话并定位、高亮命中消息；抽屉底部入口可进入用量页——近 7 / 30 / 90 天切换，自上而下是「用量概览」（¥ 总成本、token 与轮次、输入/输出/缓存构成条）、26 周活跃热力图（点格子读当天 tokens）、token 与花费双线趋势（点选任意一天看读数）、模型花费占比环、TOP 模型排行和 Agent 排行。
   输入栏上方不再套卡片，默认折叠时只在输入栏右上方露出一行「Context · 已用 / 128k · 24px 小环」；环的弧长对应真实占用（8% 就是 8%，不是满圈），弧内按「对话 / 工具 / 系统 / 预留输出」四段着色，环心显示百分比，超过 85% 转警示色；点这一行原地展开带边框的构成条与读数，点任一图例查看该段 tokens 与占已用空间的比例，不遮挡输入框。用量页的构成条、热力图、趋势图、占比环与排行条在进入时播放一次 760ms 入场编排（环扫过、折线左→右画出、热力逐列淡入），开启「减少动效」时直接落位。
7. 长会话可手动压缩（消息流内出现「上下文已压缩」卡片，可展开查看摘要并复制）；输入栏「引用其他会话」最多选 3 条，把其他会话的结论带进当前上下文；多选消息可导出为 Markdown。
8. Agent 支持分享 / 导入：在 Agent 编辑面板导出为 JSON，在另一台设备导入即可复刻角色、能力与头像。
9. 首次进入空对话会显示三步引导（连接后端 → 选模型 → 认识 Agent），设置里可重新查看；应用不在对话页时任务完成会弹出「完成了这次任务」通知，点「查看」回到对话；运行中的 Agent 头像会随工具动作切换表情。
10. 空对话提供 4 条快捷指令，点一下直接填入输入框；长按任意消息可在「复制」与「引用到输入框」之间选择，引用会以 Markdown 引用块带入下一条消息；消息流按天自动插入日期分隔。
11. 复制、收藏、导出、引用校验等瞬时提示统一从页面顶部（顶栏下方）浮出（`design/widgets/app_toast.dart`），浅色 / 深色共用同一套卡片；约 2 秒后自动上滑收起，期间不拦截点击，也不会盖住输入栏。抽屉、弹层里触发的提示会先捕获根 Overlay 再关闭自身，所以关掉弹层后提示仍然可见。

`.env`（已在 `.gitignore` 中，不会提交）：

```ini
DASHSCOPE_API_KEY=你的阿里云百炼密钥
DASHSCOPE_BASE_URL=https://dashscope.aliyuncs.com/compatible-mode/v1
HARNESS_DEFAULT_MODEL=qwen3.8-flash
HARNESS_DEFAULT_MODEL_STRONG=qwen3.8-max
HARNESS_DEFAULT_MODEL_FAST=qwen3.8-flash
```

> 当前模型列表以 `/v1/models` 与阿里云百炼控制台为准；`qwen3.8-plus` 在该账号下不可用，因此默认使用 `qwen3.8-flash`。

> `vendor/software-agent-sdk` 是本地 vendor 副本，已随仓库提交（约 1900 个文件，SDK 1.59.0）；重新拉取 SDK 时注意保留下面的本地修复。已修复 Windows 中文环境下恢复会话时 `base_state.json` 按 GBK 读取导致的 `UnicodeDecodeError`（`local_conversation.py::_recover_persisted_client_tools` 改为 `read_text(encoding="utf-8")`）。重新拉取 SDK 后请同步该修复。

---

## 2. 架构

```
Flutter Android (Star Bot，对话/执行式 UI)
   │  REST + SSE
   ▼
FastAPI (app/api.py)
   │
   ├── RuntimeManager / SessionRuntime (app/runtime.py)
   │      ├── OpenHands Conversation（事件溯源、持久化、确认策略）
   │      ├── EventBus（events.jsonl + 实时 SSE 广播 + Last-Event-ID 续传）
   │      └── 审批 / 中断 / 工件
   │
   ├── Agent 预设 (app/agents.py)
   │      ├── research       单智能体深度研究
   │      ├── research_team  多智能体编排（task / 子智能体）
   │      └── general        终端 + 文件 + 浏览器 + 检索
   │
   ├── 自定义工具 (app/tools/)
   │      ├── web_search     搜索（Tavily / Bocha / Bing RSS / DuckDuckGo）
   │      ├── fetch_url      正文抽取（trafilatura），含 SSRF 防护
   │      └── write_report   结构化 Markdown 报告 → reports/
   │
   └── 存储
          ├── SQLite            data/harness.db
          ├── 线协议事件日志     data/sessions/<id>/events.jsonl
          ├── SDK 会话持久化     data/persistence/<id>/
          └── 每会话工作区       data/workspaces/<id>/
```

---

## 3. 预设

| preset | 面向场景 | 工具 | 默认模型 |
|---|---|---|---|
| `auto`（默认） | 自适应：简单问题直接答，复杂任务自动检索/执行/委派子智能体 | task、terminal、file_editor、task_tracker、web_search、fetch_url、write_report、browser；子智能体：researcher / browser_researcher / critic / writer | flash |
| `research` | 深度研究、事实核查、带引用报告 | web_search、fetch_url、write_report、file_editor、task_tracker、browser | flash |
| `research_team` | 复杂任务拆解 + 并行子智能体 | task、web_search、fetch_url、write_report、file_editor、task_tracker；子智能体：researcher / browser_researcher / critic / writer（各自 10-20 轮迭代上限与成本预算） | max |
| `general` | 通用执行、浏览器/终端操作 | terminal、file_editor、task_tracker、web_search、fetch_url、write_report、browser | flash |

会话请求可覆盖模型：`"model": "default" | "strong" | "fast"`，或直接传模型 id（如 `"qwen3.8-max"`）。

### Agent 花名册

除了 preset，还可以创建自定义 Agent（对标 Grok Bot 的“联系人”）：每个 Agent 有名字、头像 emoji、角色设定、能力组合和默认强度。新建会话时带上 `bot_id`，后端会用该 Agent 的 preset / 模型，并把角色设定拼进系统提示词；会话里会保存一份角色快照，Agent 后续被修改或删除也不影响已经开始的对话。

内置三个 Agent，头像使用 Tabler Icons 的人像图标（user-search / user-cog / user-edit），可在编辑面板里更换（共 8 款）。

每个 Agent 有独立的长期记忆（`data/bots/<bot_id>/memory.jsonl`）。对话里说“记住……”时，Agent 可以调用 `remember` 工具自己写入；也可以在 App 里手动添加。新建会话时会把最近 40 条记忆拼进系统提示词，形成“它记得你”的连续感。记忆可在 Agent 编辑面板里逐条查看和删除。

### 多 Agent 房间

房间有两种模式。**单聊**：由被 `@名字` 的成员回复，没有 @ 时交给“发言最少”的成员（轮转）。**圆桌**：一句话触发全体成员依次发言，后面的成员能看到前面成员说了什么。回复用的是该 Agent 在这个房间里的专属会话（上下文连续），并且会把房间最近的对话注入提示词，所以成员之间知道彼此说过什么。房间记录保存在 `data/rooms/<room_id>/messages.json`；同一房间同时只有一条回复在跑。

| 方法 | 路径 | 说明 |
|---|---|---|
| GET / POST | `/v1/rooms` | 房间列表 / 新建（name、emoji、member_ids） |
| GET / PUT / DELETE | `/v1/rooms/{id}` | 详情 / 修改 / 删除 |
| GET | `/v1/rooms/{id}/messages` | 房间消息 + `pending` |
| POST | `/v1/rooms/{id}/messages` | 发言（202，异步回复） |
| GET / POST | `/v1/rooms/{id}/memory` | 房间共享记忆：列表 / 添加 `{"text":"…"}` |
| DELETE | `/v1/rooms/{id}/memory/{note_id}` | 删除一条共享记忆 |

房间共享记忆会注入每个成员的提示词，圆桌里说过的事实不会因为换人发言而丢失；App 的「房间设置」弹层里可以增删成员、查看与删除共享记忆。

### 自动化（定时任务）

每个自动化绑定一个 Agent，支持三种节奏：每天 `HH:MM`、每周选星期、每隔 N 分钟。到点后后端会新建一条会话并以该 Agent 的身份执行 prompt，结果保留在历史里；执行中/等待审批/失败都会记录在自动化卡片上。调度器随 FastAPI 进程启动，重启后按 `next_run_ts` 继续。

> 后端是通用的：Bots / Memory / Automations 与界面无关，Android 客户端调用同一套 `/v1`。`GET /v1/health` 的 `features` 会返回 `bots, memory, automations, artifacts, approvals, model_switch, attachments, vision, search, usage, references, compaction, room_memory`，客户端可据此决定展示哪些入口，不需要后端开“手机/网页”开关。

确认模式：

- `risky`（默认）：只有高风险动作需要确认；未知风险也会确认。
- `always`：每个工具动作都等待审批。
- `never`：全自动（仅建议在受控环境使用）。

---

## 4. API

所有接口前缀 `/v1`。若设置了 `HARNESS_API_TOKEN`，请求需带 `Authorization: Bearer <token>` 或 `X-API-Key: <token>`；SSE 也可以用 `?token=`。

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/v1/health` | 健康检查（`features` 含 `tts`） |
| POST | `/v1/tts` | 文本转语音，返回 `audio/mpeg`（Edge TTS，免费、无需密钥） |
| GET | `/v1/models` | 模型档位 |
| GET | `/v1/presets` | 预设与工具清单 |
| GET | `/v1/search?q=&limit=` | 全文搜索会话标题与消息、房间消息；返回会话 / 消息命中与高亮片段 |
| GET | `/v1/usage?days=` | Token 用量（1-365 天，默认 7）：总计、按日、按模型、按 Agent；金额按 `currency`（CNY）计 |
| GET | `/v1/bots` | Agent 花名册（含最近一条会话） |
| POST | `/v1/bots` | 新建 Agent |
| PUT / PATCH | `/v1/bots/{id}` | 修改名字、头像、角色、能力、默认强度 |
| DELETE | `/v1/bots/{id}` | 删除 Agent（已有会话保留） |
| GET | `/v1/bots/{id}/memory` | 该 Agent 的记忆列表 |
| POST | `/v1/bots/{id}/memory` | 手动添加记忆 `{"text":"…"}` |
| DELETE | `/v1/bots/{id}/memory/{note_id}` | 删除一条记忆 |
| GET | `/v1/automations` | 定时任务列表（含下次触发时间、上次状态） |
| POST | `/v1/automations` | 新建定时任务 |
| PUT / PATCH | `/v1/automations/{id}` | 修改任务或启停 |
| DELETE | `/v1/automations/{id}` | 删除任务 |
| POST | `/v1/automations/{id}/run` | 立即运行一次 |
| POST | `/v1/sessions` | 创建会话；可带 `bot_id` 继承 Agent 设定 |
| GET | `/v1/sessions` | 会话列表；`?include_internal=true` 才包含房间内部的会话 |
| GET | `/v1/sessions/{id}` | 会话详情（含 `pending_count`、`pinned`） |
| PUT / PATCH | `/v1/sessions/{id}` | 修改标题、置顶或切换模型：`{"title":"…"}` / `{"pinned":true}` / `{"model":"strong"}`。切到会话当前已用的模型是幂等操作（执行中也不返回 409）；切到不同模型时若正在执行 / 待审批则返回 409 |
| DELETE | `/v1/sessions/{id}?purge=true` | 删除会话；`purge` 同时删除文件 |
| POST | `/v1/sessions/{id}/messages` | 发送用户消息（异步执行，202）；可带 `attachment_ids`、`reference_session_ids`（≤3） |
| POST | `/v1/sessions/{id}/compact` | 手动压缩上下文，折叠历史为摘要（运行中返回 409） |
| GET | `/v1/sessions/{id}/events` | SSE 事件流，支持 `Last-Event-ID` / `?after=` |
| GET | `/v1/sessions/{id}/raw-events?after=&limit=` | 已持久化事件的 JSON 数组（调试/补拉）；`limit` 默认 5000、最大 20000，客户端用返回的最后一个 `seq` 作下一次 `after` 翻页 |
| GET | `/v1/sessions/{id}/pending` | 待审批动作 |
| POST | `/v1/sessions/{id}/approval` | 审批：`approve` / `reject` |
| POST | `/v1/sessions/{id}/interrupt` | 中断当前运行 |
| GET | `/v1/sessions/{id}/artifacts` | 工作区文件列表 |
| GET | `/v1/sessions/{id}/artifacts/{path}` | 下载/预览文件 |

### 创建会话

```bash
curl -X POST http://127.0.0.1:8000/v1/sessions \
  -H "Content-Type: application/json" \
  -d '{"preset":"research","confirmation":"risky","title":"行业研究"}'

# 或者直接交给某个 Agent
curl -X POST http://127.0.0.1:8000/v1/sessions \
  -H "Content-Type: application/json" \
  -d '{"bot_id":"<bot-id>","confirmation":"risky"}'
```

### 发送消息

```bash
curl -X POST http://127.0.0.1:8000/v1/sessions/<id>/messages \
  -H "Content-Type: application/json" \
  -d '{"content":"研究 2026 年 AI Agent 框架格局，输出带引用的报告"}'
```

### 前端事件流

浏览器原生 `EventSource`：

```js
let lastSeq = 0;
const es = new EventSource(`http://127.0.0.1:8000/v1/sessions/${id}/events?after=${lastSeq}`);
for (const type of ["message", "action", "observation", "status", "approval_required", "error"]) {
  es.addEventListener(type, (event) => {
    const frame = JSON.parse(event.data); // {seq, type, ts, data}
    if (frame.seq) lastSeq = frame.seq;
    render(frame);
  });
}
```

断线重连时可用 `?after=<lastSeq>` 或标准 `Last-Event-ID` 续传；服务端会先分页回放 `events.jsonl`（每页 1000 帧，直到追平），再接上实时流。长会话不会再因为单次回放上限而丢中间的帧——客户端补拉 `raw-events` 时应同样按 `seq` 循环翻页（App 已内置分页）。

### 事件类型

| type | 说明 |
|---|---|
| `message` | 用户/智能体消息；含 `content`、`reasoning_content`、`source` |
| `action` | 工具调用意图；含 `tool_name`、`summary`、`security_risk`、`action` |
| `observation` | 工具执行结果；含 `content`、`is_error` |
| `rejection` | 用户拒绝动作 |
| `error` | 运行错误 / 工具错误 |
| `security` | 安全分析器给出的风险等级 |
| `approval_required` | 等待审批；`data.actions` 为待审批列表 |
| `approval_resolved` | 审批结果 |
| `status` | 会话状态变化：`running` / `idle` / `waiting_confirmation` / `paused` / `error` |
| `token` | **瞬时**流式增量（不落盘、无 seq），`kind` 为 `reasoning` / `content` / `tool_name` / `tool_args` |
| `condensation` | 上下文压缩摘要 |

`data.content` 在 SSE 中最多 12000 字符，完整内容保留在 SDK 事件日志中。

### 审批

```bash
curl http://127.0.0.1:8000/v1/sessions/<id>/pending
curl -X POST http://127.0.0.1:8000/v1/sessions/<id>/approval \
  -H "Content-Type: application/json" \
  -d '{"decision":"approve"}'
```

拒绝后智能体会收到 `UserRejectObservation` 并继续响应（通常会解释或换一种做法）。

### 成本计价（CNY）

`app/agents.py` 中的 `CNY_PRICE_PER_MILLION` 按阿里云百炼（北京）标准时段单价写入，单位是「元 / 百万 token」：

| 模型 | 输入 | 输出 | 缓存命中 | 缓存写入 |
|---|---|---|---|---|
| `qwen3.8-27b` | 3 | 12 | 0.6 | 3.75 |
| `qwen3.8-flash` | 0.8 | 2.7 | 0.1 | 1.25 |
| `qwen3.8-max` | 12 | 36 | 1.2 | 15 |
| `qwen3.8-max-prime` | 24 | 72 | 2.4 | 30 |
| `deepseek-v4.1-flash` | 2 | 8 | 0.2 | 2 |
| `deepseek-v4-pro` | 12 | 24 | 2.4 | 15 |
| `deepseek-v4-pro-0813` | 9 | 27 | 0.9 | 11.25 |
| `qwen3.8-2.4t-a95b` | 12 | 36 | 1.2 | 15 |

### 语音合成（TTS）

`POST /v1/tts` 使用 [edge-tts](https://github.com/rany2/edge-tts) 调用微软 Edge「大声朗读」的在线神经语音：免费、无需 API Key，中文音色为 `zh-CN-XiaoxiaoNeural`（另可选 `zh-CN-YunxiNeural` 等 14 个中文音色）。相比 Windows SAPI（机械音）和需要密钥/额度的云厂商，它在这台 Windows + 国内网络环境下音质最好且零成本。

```bash
curl -X POST http://127.0.0.1:8000/v1/tts \
  -H "Content-Type: application/json" \
  -d '{"text":"你好，我是 Star Bot。","rate":0.5,"voice":"zh-CN-XiaoxiaoNeural"}' \
  -o speech.mp3
```

| 字段 | 说明 |
|---|---|
| `text` | 必填，1–6000 字符 |
| `rate` | 可选，`0.2`–`1.0`，与 App 语速一致：`0.5` 为常速，换算成 Edge 的偏移百分比（±50%） |
| `voice` | 可选；留空按文本语种自动选择中/英文音色 |

失败返回 `502`。该接口依赖外网访问 Edge 朗读服务，离线时 App 会回退到本机系统语音。

Flutter 客户端的朗读顺序是「本机系统语音优先，后端兜底」：系统语音 1.5 秒内没有真正开口，就并行请求 `/v1/tts` 并用原生 `MediaPlayer` 播放 MP3；某个语种一旦走过兜底，后续同语种直接走后端，避免再等 Google TTS 约 7 秒的联网重试。设置页「试听语音」和消息朗读共用这套逻辑。
| `kimi-k3` | 20 | 100 | 2 | 20 |

计价逻辑集中在 `app/pricing.py`，解析顺序：

1. `data/pricing.json`（本地覆盖，gitignored）——复制 `pricing.example.json` 后按需修改，**换模型不用改代码**；
2. 内置人民币表（上表），按模型名精确匹配或最长前缀匹配（如 `qwen3.8-27b-2026xx` 命中 `qwen3.8-27b`）；
3. LiteLLM 内置目录里的任意 provider 条目（USD × 7.1）；
4. 都没有时打警告，`/v1/usage` 记为 0，不会让请求失败。

- `accumulated_cost` 直接是人民币金额；`GET /v1/models` 会返回每个档位的 `pricing`（input/output/cache_read/cache_write/currency/source），客户端可据此标出“未定价模型”。
- `data/pricing.json` 只需写 `input` 与 `output`，缓存单价缺省时按输入价的 0.1 倍（命中）和 1.25 倍（写入）估算：
  ```json
  {"my-new-model": {"input": 12, "output": 36}}
  ```
- `/v1/usage` 按 `usage_id` 分别记账：主 Agent、压缩器（condenser）和每个子智能体（`task:<id>`）都会单独成行，`by_model` 能看到子智能体实际用的模型与成本。
- 子智能体预算是人民币金额（`SUBAGENT_BUDGET_CNY`），SDK 自身错误文案里的 `$` 是上游文案，实际比较的是人民币累计成本。
- `deepseek-v4-pro-0813` 与 `deepseek-v4.1-flash` 的夜间（22:00–08:00）5 折没有建模，统一按标准/忙时计价；需要按实际账单时可自行调低 `data/pricing.json` 的值。

---

## 5. 报告与工件

`write_report` 将 Markdown 写入工作区 `reports/`，自动追加「参考来源」。前端可：

```bash
curl http://127.0.0.1:8000/v1/sessions/<id>/artifacts
curl http://127.0.0.1:8000/v1/sessions/<id>/artifacts/reports/xxx.md
```

---

## 6. 配置项

| 环境变量 | 默认值 | 说明 |
|---|---|---|
| `DASHSCOPE_API_KEY` | — | 阿里云百炼密钥（必填） |
| `DASHSCOPE_BASE_URL` | DashScope 兼容地址 | OpenAI 兼容端点 |
| `HARNESS_DEFAULT_MODEL` | `qwen3.8-flash` | 默认模型 |
| `HARNESS_DEFAULT_MODEL_STRONG` | `qwen3.8-max` | 强模型（团队编排/审稿） |
| `HARNESS_DEFAULT_MODEL_FAST` | `qwen3.8-flash` | 快速档 |
| `HARNESS_DATA_DIR` | `./data` | 数据根目录 |
| `HARNESS_PRICING_FILE` | `./data/pricing.json` | 模型单价覆盖文件（可选） |
| `HARNESS_HOST` | `127.0.0.1` | 监听地址（run.py / start.bat 使用） |
| `HARNESS_PORT` | `8000` | 监听端口（run.py / start.bat 使用） |
| `HARNESS_API_TOKEN` | 空 | 设置后启用 Bearer 鉴权 |
| `HARNESS_CORS_ORIGINS` | 空 | 逗号分隔或 `*`；空表示只靠下面的正则 |
| `HARNESS_CORS_ORIGIN_REGEX` | `^https?://(localhost\|127\.0\.0\.1)(:\d+)?$` | 默认只允许本机页面跨域 |
| `HARNESS_SEARCH_PROVIDER` | `auto` | `auto`/`tavily`/`bocha`/`bing`/`duckduckgo` |
| `TAVILY_API_KEY` | 空 | 可选，优先使用 |
| `BOCHA_API_KEY` | 空 | 可选 |
| `HARNESS_MAX_OUTPUT_TOKENS` | 8192 | 单次 LLM 输出上限 |
| `HARNESS_LLM_TIMEOUT` | 180 | LLM 超时秒数 |
| `HARNESS_MAX_ITERATION_PER_RUN` | 150 | 单轮最大步数 |
| `HARNESS_MAX_OPEN_SESSIONS` | 12 | 常驻内存的会话运行时上限（超出后按最近使用淘汰空闲会话；再次打开会从持久化恢复） |
| `HARNESS_FETCH_MAX_CHARS` | 30000 | 抓取正文返回上限 |
| `HARNESS_FETCH_MAX_BYTES` | 3000000 | 抓取下载字节上限 |

---

## 7. 安全边界与已知限制

- **目录级隔离，不是 OS 沙箱**：`auto` / `general` 的 terminal 以启动服务的用户权限运行。默认只监听 `127.0.0.1`；对外暴露前请设置 `HARNESS_API_TOKEN` 并置于反向代理后。绑定非回环地址却没设 Token 时，启动日志会打警告。
- **默认 CORS 只放行本机页面**：`HARNESS_CORS_ORIGINS` 默认为空，`HARNESS_CORS_ORIGIN_REGEX` 默认匹配 `localhost` / `127.0.0.1`。需要网页端远程访问时显式设置；除非确有需要，不要设成 `*`。
- **上传文件按附件下载**：`/uploads/{id}` 使用 `Content-Disposition: attachment`，避免用户上传的 HTML/SVG 在浏览器里以 API 同源执行脚本。
- `fetch_url` 会解析并阻断私有/回环/链路本地地址，每次重定向都会重新校验；但它不是完整的出网沙箱。
- **子智能体预算与审批**：`research_team` 的子智能体在注册时显式设为 `permission_mode="never_confirm"`，并通过 `max_iteration_per_run`（10-20 轮）与 `max_budget_per_run` 限制单个子任务的开销；它们只配置了检索/浏览/写报告类工具，**没有 terminal**。OpenHands `TaskToolSet` 在没有审批中继处理器时不会把子智能体的待审批动作转给用户，因此需要审批的终端操作请使用 `auto`、`general` 或 `research` 单智能体预设。
- **浏览器执行器是进程级共享**：多个会话会复用同一个浏览器实例（SDK 设计），并发浏览器任务可能相互影响。建议浏览器任务串行使用。
- 需要本机可用的 Chromium 内核浏览器。当前环境已检测到系统 Chrome；若没有，可执行 `uv run playwright install chromium`。
- 启动时已设置 `LITELLM_LOCAL_MODEL_COST_MAP=True`，不会联网拉取价格表；常用模型的人民币单价在 `app/agents.py` 中注册（见「成本计价」），不依赖 LiteLLM 内置条目。新增未收录模型会回退到美元价 × 7.1，仍可能偶发 cost warning，不影响运行。
- SSE 的 `token` 帧不落盘，重连后只能拿到最终消息；完整的事件历史以 `events.jsonl` 为准。

---

## 8. 参考项目

设计时对标/借鉴的开源项目，感谢这些作者：

| 项目 | 借鉴点 |
|---|---|
| [OpenMausBot](https://github.com/milind-soni/OpenMausBot)（Apache-2.0） | “Agent 当联系人”的花名册、每 Bot 独立模型/人格/记忆、房间多 Bot 协作、内联审批、会话中切换模型；自动化/触发器的产品形态 |
| [OpenManus](https://github.com/FoundationAgents/OpenManus)（MIT） | 自适应任务规划与多 Agent 委派的思路 |
| [Open WebUI](https://github.com/open-webui/open-webui) / [LobeChat](https://github.com/lobehub/lobe-chat) | 全宽回答画布、折叠的执行过程、会话管理交互 |
| [assistant-ui](https://github.com/assistant-ui/assistant-ui) / Vercel AI SDK 生成式 UI | reasoning / tool / answer 分区与操作栏的数据结构 |
| [Claude Code](https://claude.com/claude-code) | `/effort` 式回答强度滑杆、Skills 渐进披露 |
| [dsh-claude-slider](https://github.com/yicun0316/dsh-claude-slider) | 浅色推理强度玻璃卡、火箭尾焰粒子轨道与拖拽吸附 |
| [dsh-effort-slider](https://github.com/2768651338/dsh-effort-slider)（BSD-3-Clause） | 深色推理强度卡与 WebGL 点阵火焰；移植为 Flutter 单 pass 片元着色器 |
| [Conduit](https://github.com/cogwheel0/conduit) | 移动端聊天壳层、消息渲染、输入栏与内联附件面板 |
| [Hermes Console](https://github.com/xP3ta/hermes-console) | Blobatar 宠物头像与表情动效 |
| [liquid_glass_widgets](https://pub.dev/packages/liquid_glass_widgets) | 顶栏 / 输入栏 / 弹层的玻璃材质 |
| [Perplexity](https://www.perplexity.ai/) | 来源引用 chip 与“先结论后证据”的排版 |

## 9. 计划中（暂未开工）

按优先级排序，想做时随时可以继续：

1. **表情吉祥物**：品牌吉祥物 + 每个 Agent 的表情状态（思考中/执行中/出错了），带动画。
2. **多语言**：i18n 框架与语言切换（先中/英，再日/韩）。
3. 之后：房间圆桌的发言顺序策略、网页端壳。

## 9.1 质量门禁

Flutter 客户端可运行静态分析与单元测试：

`pyproject.toml` 已包含 PDF / Word / Excel 附件解析依赖，`uv sync` 后即可使用。

### Flutter 客户端验证

- **状态：静态分析与单元测试已通过（2026-11-06，Flutter 3.47.9 / Dart 3.13.7）。**
  ```bash
  cd star_bot_app
  flutter pub get
  flutter analyze   # No issues found
  flutter test      # 10 个用例全部通过（chat_reducer_test.dart）
  ```
- 这一轮涉及的工具轨迹封档（`toolClosed` / `ToolStatus.stopped`）、`rawEvents` 分页、切档幂等三处改动，单元测试已覆盖 reducer 的封档、停止态、历史思考保留与空草稿清理；仍需在真机/模拟器做一次手动回归：轮次结束工具轨迹保留并收起、暂停/中断后步骤显示「已停止」、长会话（>5000 帧）完整加载、快速/均衡/深度切档生效。
- 相关文件：`lib/features/chat/domain/chat_models.dart`、`domain/chat_reducer.dart`、`presentation/chat_controller.dart`、`presentation/widgets/message_tile.dart`、`lib/core/network/api_client.dart`。
- **语音朗读（2026-11-07，模拟器实测）**：设置页「试听语音」先走系统 TTS，模拟器无中文离线音色、Google TTS 联网重试 1.5 秒未开口后自动切到 `/v1/tts`，`MediaPlayer` 播放约 6 秒音频，结束/停止后按钮恢复正常；同语种第二次朗读跳过系统 TTS。回退期间系统引擎的 cancel/error 回调不再清除朗读态或误报失败。相关文件：`lib/core/tts.dart`、`lib/app.dart`（把后端地址/Token 注入 TtsService）、`android/.../MainActivity.kt`（`starbot/audio` 通道）、`app/tts.py`。

### 分支策略

仓库只保留 `main`。功能分支合并进 `main` 后即删除，避免远端长期存在过期分支；合并前请确认 `main` 是分支的祖先（可直接 fast-forward）或已完成合并。

---

## 10. 目录结构

```
start.bat             双击启动（Windows）
run.py                启动入口（读取 .env 的 HARNESS_HOST / HARNESS_PORT 后运行 uvicorn）
requirements.txt      运行依赖清单（含两个本地 SDK 包）
app/
  main.py             FastAPI 工厂与生命周期
  api.py              路由
  runtime.py          会话运行时、事件映射、审批、工件
  events.py           事件总线 + JSONL + SSE 扇出
  storage.py          SQLite 元数据
  agents.py           LLM/预设/子智能体
  pricing.py          模型单价解析（内置 CNY 表 / data/pricing.json / LiteLLM 回退）
  usage.py            按 usage_id 的用量与成本增量记账
  rooms.py            多 Agent 房间与共享记忆
  search.py           会话 / 消息 / 房间全文检索
  tts.py              文本转语音（Edge TTS 神经音色，返回 MP3）
  schemas.py          API 模型
  config.py           配置
  tools/
    web_search.py
    fetch_url.py
    report.py
star_bot_app/         Flutter Android 客户端
  lib/
    features/chat     聊天页、会话抽屉（搜索/批量导出）、回答强度面板
    features/agents   Agent 花名册、宠物外观编辑、分享/导入
    features/rooms    多 Agent 房间、成员与共享记忆
    features/usage    用量页（概览 / 活跃热力图 / token-花费双线 / 模型占比环 / TOP 与 Agent 排行）
    design/widgets    品牌玻璃、图标、Blobatar 宠物引擎、顶部瞬时提示
    core/tts.dart     朗读：系统语音优先，后端 /v1/tts 兜底
    theme/            设计 token 与深浅色主题
  shaders/
    effort_fire.frag  深色回答强度的点阵火焰（片段着色器）
  android/            品牌图标、启动图与原生配置
docs/demo.mp4 / screenshots/   功能演示视频与界面截图
vendor/
  software-agent-sdk/ 本地可编辑的 OpenHands SDK（已提交）
data/                 SQLite / 事件日志 / 持久化 / 工作区（gitignored，启动时自动创建）
```
