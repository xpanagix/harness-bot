# Star Bot

[English](README.en.md) | [简体中文](README.md)

[![GitHub stars](https://img.shields.io/github/stars/xpanagix/harness-bot?style=social)](https://github.com/xpanagix/harness-bot/stargazers) [![Checks](https://img.shields.io/github/actions/workflow/status/xpanagix/harness-bot/ci.yml?label=checks)](https://github.com/xpanagix/harness-bot/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/xpanagix/harness-bot?display_name=tag)](https://github.com/xpanagix/harness-bot/releases/latest) [![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE) [![Python 3.12](https://img.shields.io/badge/Python-3.12-blue.svg)](pyproject.toml) [![Flutter 3.47](https://img.shields.io/badge/Flutter-3.47-02569B.svg)](star_bot_app)

> 一个后端，一个 App。把深度研究、多智能体编排与端到端执行，装进手机里。

## 完整演示

**[▶ 观看完整功能演示视频（108 秒 · MP4 · 24 MB）](docs/demo.mp4)**  |  [B站横屏讲解版](https://www.bilibili.com/video/BV1vxSLz5EUz) · [B站竖屏演示版](https://www.bilibili.com/video/BV1JdSLz9EXw)

视频文件就在仓库 `docs/demo.mp4`，点开即可在线播放或下载。下面是视频里的界面截图。

| 浅色对话画布 | 深色回答画布 |
| :---: | :---: |
| <img src="docs/screenshots/01-chat-light.jpg" width="260"> | <img src="docs/screenshots/10-chat-dark.jpg" width="260"> |

| 表格与代码渲染 | 附件面板（文件 / 相册 / 拍照） |
| :---: | :---: |
| <img src="docs/screenshots/02-markdown-render.jpg" width="260"> | <img src="docs/screenshots/03-attachments.jpg" width="260"> |

| 会话抽屉与 Agent 花名册 | 深色设置页 |
| :---: | :---: |
| <img src="docs/screenshots/07-agent-drawer.jpg" width="260"> | <img src="docs/screenshots/08-settings-dark.jpg" width="260"> |

| 创建 Agent：宠物形象与角色 | 创建 Agent：能力组合与默认强度 |
| :---: | :---: |
| <img src="docs/screenshots/04-agent-pet.jpg" width="260"> | <img src="docs/screenshots/05-agent-capabilities.jpg" width="260"> |

| 新建自动化 | 圆形时间选择器 |
| :---: | :---: |
| <img src="docs/screenshots/06-automation-form.jpg" width="260"> | <img src="docs/screenshots/06b-automation-time.jpg" width="260"> |

| 深色回答强度滑块（点阵火焰） | 深色表格与代码细节 |
| :---: | :---: |
| <img src="docs/screenshots/09-effort-slider-dark.jpg" width="260"> | <img src="docs/screenshots/02-markdown-render.jpg" width="260"> |

---

**Star Bot = 通用智能体后端 + Flutter Android 客户端**：深度研究 / 多智能体编排 / 浏览器与电脑操作。后端基于 [OpenHands Agent SDK](https://github.com/OpenHands/software-agent-sdk) 构建，客户端提供全宽回答画布、思考过程、执行步骤、来源引用、Agent 花名册与自动深浅色。

- Python 3.12 + FastAPI + SSE
- 事件溯源会话、可恢复、可中断、可审批
- 模型：阿里云百炼 Qwen 3.8（`qwen3.8-flash` / `qwen3.8-max`，通过 OpenAI 兼容接口）
- 会话全文搜索、用量与活跃度可视化、手动压缩上下文、跨会话引用
- Flutter 3.47 Android 客户端：材质玻璃外壳、宠物形象 Agent、回答强度动效（`star_bot_app/`）
- 本地运行，不需要 Docker / WSL；Windows 下终端使用 PowerShell

---

## 1. 快速启动

**Windows 直接双击项目根目录的 `start.bat`** 即可（首次运行会自动安装依赖）。

命令行启动（必须使用本项目 `.venv` 的 Python）：

```bash
cd <project-root>
uv sync --python 3.12
.venv\Scripts\python.exe run.py
```

> 若启动时报 `ModuleNotFoundError: No module named 'pydantic_settings'`，说明当前用的是系统 Python 3.13，而不是项目的 `.venv`（Python 3.12）。PowerShell 里激活虚拟环境不等于 VS Code 的「运行」按钮也会用虚拟环境：请按上面的命令显式调用 `.venv/Scripts/python.exe`，或直接双击 `start.bat`；在 VS Code 里用 `Python: Select Interpreter` 选中 `<project-root>/.venv/Scripts/python.exe`。

依赖也可以手动安装，清单见 `requirements.txt`：

```bash
pip install -r requirements.txt
```

也可以直接用 uvicorn：

```bash
uv run uvicorn app.main:app --host 127.0.0.1 --port 8000
```

打开 <http://127.0.0.1:8000/docs> 查看交互式 API 文档。


### Flutter Android 客户端

源码在 `star_bot_app/`，调用同一套后端：

```bash
cd star_bot_app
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
6. 会话抽屉支持全文搜索：命中标题或消息内容，点结果直接跳到该会话并定位、高亮命中消息；抽屉底部入口可进入用量页——近 7 / 30 / 90 天切换，自上而下是「用量概览」（总 token 与轮次、输入/输出/缓存构成条）、26 周活跃热力图（点格子读当天 tokens）、token 活跃趋势（点选任意一天看读数）、模型占比环、TOP 模型排行和 Agent 排行。
   输入栏上方不再套卡片，默认折叠时只在输入栏右上方露出一行「Context · 已用 / 128k · 24px 小环」；环的弧长对应真实占用（8% 就是 8%，不是满圈），弧内按「对话 / 工具 / 系统 / 预留输出」四段着色，环心显示百分比，超过 85% 转警示色；点这一行原地展开带边框的构成条与读数，点任一图例查看该段 tokens 与占已用空间的比例，不遮挡输入框。用量页的构成条、热力图、趋势图、占比环与排行条在进入时播放一次 760ms 入场编排（环扫过、折线左→右画出、热力逐列淡入），开启「减少动效」时直接落位。
7. 长会话可手动压缩（消息流内出现「上下文已压缩」卡片，可展开查看摘要并复制）；输入栏「引用其他会话」最多选 3 条，把其他会话的结论带进当前上下文；多选消息可导出为 Markdown。
8. Agent 支持分享 / 导入：在 Agent 编辑面板导出为 JSON，在另一台设备导入即可复刻角色、能力与头像。
9. 首次进入空对话会显示三步引导（连接后端 → 选模型 → 认识 Agent），设置里可重新查看；应用不在对话页时任务完成会弹出「完成了这次任务」通知，点「查看」回到对话；运行中的 Agent 头像会随工具动作切换表情。
10. 空对话提供 4 条快捷指令，点一下直接填入输入框；长按任意消息可在「复制」与「引用到输入框」之间选择，引用会以 Markdown 引用块带入下一条消息；消息流按天自动插入日期分隔。
11. 复制、收藏、导出、引用校验等瞬时提示统一从页面顶部（顶栏下方）浮出（`design/widgets/app_toast.dart`），浅色 / 深色共用同一套卡片；约 2 秒后自动上滑收起，期间不拦截点击，也不会盖住输入栏。抽屉、弹层里触发的提示会先捕获根 Overlay 再关闭自身，所以关掉弹层后提示仍然可见。

请复制 `.env.example` 为 `.env` 并填入自己的密钥与模型档位，模板中的占位值不含任何真实凭据。


> 如果 Star Bot 让你觉得有意思，点个 ⭐ 让更多人看到它；也欢迎提 Issue 聊聊想法。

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
   │      ├── EventBus (events.jsonl + 实时 SSE 广播 + Last-Event-ID 续传)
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
| `research_team` | 复杂任务拆解 + 并行子智能体 | task、web_search、fetch_url、write_report、file_editor、task_tracker；子智能体：researcher / browser_researcher / critic / writer（各自 10-20 轮迭代上限与任务边界） | max |
| `general` | 通用执行、浏览器/终端操作 | terminal、file_editor、task_tracker、web_search、fetch_url、write_report、browser | flash |

会话中可随时切换快速 / 均衡 / 深度三档模型，切换时保留已有上下文。

### Agent 花名册

除了 preset，还可以创建自定义 Agent（对标 Grok Bot 的“联系人”）：每个 Agent 有名字、头像 emoji、角色设定、能力组合和默认强度。新建会话时选中该 Agent，就会沿用它的能力组合与模型，并把角色设定拼进系统提示词；会话里会保存一份角色快照，Agent 后续被修改或删除也不影响已经开始的对话。

内置三个 Agent，头像使用 Tabler Icons 的人像图标（user-search / user-cog / user-edit），可在编辑面板里更换（共 8 款）。

每个 Agent 有独立的长期记忆（`data/bots/<bot_id>/memory.jsonl`）。对话里说“记住……”时，Agent 可以调用 `remember` 工具自己写入；也可以在 App 里手动添加。新建会话时会把最近 40 条记忆拼进系统提示词，形成“它记得你”的连续感。记忆可在 Agent 编辑面板里逐条查看和删除。

### 多 Agent 房间

房间有两种模式。**单聊**：由被 `@名字` 的成员回复，没有 @ 时交给「发言最少」的成员（轮转）。**圆桌**：一句话触发全体成员依次发言，后面的成员能看到前面成员说了什么。回复用的是该 Agent 在这个房间里的专属会话（上下文连续），并且会把房间最近的对话注入提示词，所以成员之间知道彼此说过什么；同一房间同时只有一条回复在跑。

房间共享记忆会注入每个成员的提示词，圆桌里说过的事实不会因为换人发言而丢失；App 的「房间设置」弹层里可以增删成员、查看与删除共享记忆。

### 自动化（定时任务）

每个自动化绑定一个 Agent，支持三种节奏：每天 `HH:MM`、每周选星期、每隔 N 分钟。到点后后端会新建一条会话并以该 Agent 的身份执行 prompt，结果保留在历史里；执行中/等待审批/失败都会记录在自动化卡片上。调度器随 FastAPI 进程启动，重启后按 `next_run_ts` 继续。


确认模式：

- **只问风险**（默认）：只有高风险动作需要确认，未知风险也会确认。
- **每次都问**：每个工具动作都等待确认。
- **全自动**：不再打断（仅建议在受控环境使用）。

---

## 4. 报告与工件

结构化 Markdown 报告会自动追加「参考来源」，生成后可以直接在 App 的产物页里预览、下载或分享；工作区里的其他文件（图片、文档、代码等）也能随时翻看。多条消息可以勾选后一键导出为 Markdown，方便整理成笔记。

---

## 5. 配置项

| 环境变量 | 默认值 | 说明 |
|---|---|---|
| `DASHSCOPE_API_KEY` | — | 阿里云百炼密钥（必填） |
| `DASHSCOPE_BASE_URL` | DashScope 兼容地址 | OpenAI 兼容端点 |
| `HARNESS_DEFAULT_MODEL` | `qwen3.8-flash` | 默认模型 |
| `HARNESS_DEFAULT_MODEL_STRONG` | `qwen3.8-max` | 强模型（团队编排/审稿） |
| `HARNESS_DEFAULT_MODEL_FAST` | `qwen3.8-flash` | 快速档 |
| `HARNESS_DATA_DIR` | `./data` | 数据根目录 |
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

## 6. 安全边界与已知限制

- **目录级隔离，不是 OS 沙箱**：`auto` / `general` 的 terminal 以启动服务的用户权限运行。默认只监听 `127.0.0.1`；对外暴露前请设置 `HARNESS_API_TOKEN` 并置于反向代理后。绑定非回环地址却没设 Token 时，启动日志会打警告。
- **默认 CORS 只放行本机页面**：`HARNESS_CORS_ORIGINS` 默认为空，`HARNESS_CORS_ORIGIN_REGEX` 默认匹配 `localhost` / `127.0.0.1`。需要网页端远程访问时显式设置；除非确有需要，不要设成 `*`。
- `fetch_url` 会解析并阻断私有/回环/链路本地地址，每次重定向都会重新校验；但它不是完整的出网沙箱。
- **子智能体预算与审批**：`research_team` 的子智能体在注册时显式设为 `permission_mode="never_confirm"`，并通过 10-20 轮的迭代上限与单任务开销限制约束执行；它们只配置了检索/浏览/写报告类工具，**没有 terminal**。OpenHands `TaskToolSet` 在没有审批中继处理器时不会把子智能体的待审批动作转给用户，因此需要审批的终端操作请使用 `auto`、`general` 或 `research` 单智能体预设。
- **浏览器执行器是进程级共享**：多个会话会复用同一个浏览器实例（SDK 设计），并发浏览器任务可能相互影响。建议浏览器任务串行使用。
- 需要本机可用的 Chromium 内核浏览器。当前环境已检测到系统 Chrome；若没有，可执行 `uv run playwright install chromium`。

---

## 7. 参考项目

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

## 8. 目录结构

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
  usage.py            用量与活跃度统计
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
    features/usage    用量页（概览 / 活跃热力图 / token 活跃趋势 / 模型占比环 / TOP 与 Agent 排行）
    design/widgets    品牌玻璃、图标、Blobatar 宠物引擎、顶部瞬时提示
    core/tts.dart     朗读：系统语音优先，后端兜底
    theme/            设计 token 与深浅色主题
  shaders/
    effort_fire.frag  深色回答强度的点阵火焰（片段着色器）
  android/            品牌图标、启动图与原生配置
docs/demo.mp4          完整功能演示视频
docs/screenshots/      界面截图
vendor/
  software-agent-sdk/ 本地可编辑的 OpenHands SDK（已提交）
data/                 SQLite / 事件日志 / 持久化 / 工作区（gitignored，启动时自动创建）
```

---

## 9. 参与与社区

- [Discussions](https://github.com/xpanagix/harness-bot/discussions) —— 交流想法、展示用法、讨论 Roadmap
- [Issues](https://github.com/xpanagix/harness-bot/issues) —— 报 Bug、提需求；带 `good first issue` 标签的任务适合首次贡献
- [Contributing Guide](CONTRIBUTING.md) —— 本地开发与提交规范
- [Releases](https://github.com/xpanagix/harness-bot/releases) —— 版本更新与发布说明
- [Sponsors](https://github.com/sponsors/xpanagix) —— 支持项目持续迭代

如果 Star Bot 帮到了你，点个 ⭐ 让更多人看到它。
