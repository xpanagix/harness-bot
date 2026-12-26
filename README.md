# Star Bot

[English](README.en.md) | [简体中文](README.md)

> 一个后端，一个 App。把深度研究、多智能体编排与端到端执行，装进手机里。

## 完整演示

**[▶ 观看完整功能演示视频（108 秒 · MP4 · 24 MB）](docs/demo.mp4)**

视频文件就在仓库 `docs/demo.mp4`，点开即可在线播放或下载。下面是从视频里截出的界面。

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

## 它是什么

Star Bot 由 **FastAPI 后端**和 **Flutter Android 客户端**组成，后端基于 [OpenHands Agent SDK](https://github.com/OpenHands/software-agent-sdk) 构建。它会自己搜资料、读网页、跑终端、写文件、出报告，也能在需要动手前先问你一声；对话可以暂停、中断、恢复，长会话能压缩上下文，也能把别的会话的结论带进当前对话。

本地运行，不依赖 Docker 或 WSL。

## 亮点

- **回答强度随手调**：快速 / 均衡 / 深度三档，点标签或拖动拇指，松手吸附并立刻保存；切换时同步切换模型档位，执行中则等本轮结束生效。浅色是白色卡片配火箭尾焰轨道，深色是渐变卡片配点阵火焰，火焰长度与亮度随档位变化。
- **Agent 花名册**：像联系人一样创建自己的 Agent，起名字、挑宠物外观（带眨眼、呼吸与说话口型）、写角色设定、配能力组合与默认强度。每个 Agent 有自己的长期记忆，对话里说「记住……」它就会记下来，下次开场仍然认得你；角色还能导出成 JSON 分享给别人导入。
- **多 Agent 房间**：单聊模式下被 `@` 的成员回复，没人 `@` 就轮转；圆桌模式下一位发言后下一位能看到前面说了什么，房间还有共享记忆，换人发言也不会丢上下文。
- **定时自动化**：绑定某个 Agent，按每天、每周指定星期、每隔 N 分钟定时执行，结果留在会话历史里，重启后照常继续。
- **报告与工件**：结构化 Markdown 报告、PDF / Word / Excel / 图片附件解析、产物预览、多选消息导出 Markdown、语音朗读（系统语音优先，后端兜底）。
- **界面细节**：自动深浅色与跟随系统、会话全文搜索并高亮命中、上下文占用环（按对话 / 工具 / 系统 / 预留输出分段着色）、26 周活跃热力图、趋势与占比可视化、触感反馈开关、减少动效开关、首次三步引导、后台任务完成通知。

## 快速开始

**Windows 双击根目录的 `start.bat`** 即可，首次运行会自动安装依赖。

命令行启动（需要 Python 3.12）：

```bash
uv sync --python 3.12
.venv/Scripts/python.exe run.py
```

打开 <http://127.0.0.1:8000/docs> 可查看交互式接口文档。依赖清单也列在 `requirements.txt`。

### Android 客户端

```bash
cd star_bot_app
flutter pub get
flutter run                 # 模拟器调试
flutter build apk --release # 打 Release 包
```

在 App「设置」里填后端地址：Android 模拟器用 `http://10.0.2.2:8000`，真机用电脑的局域网 IP。未启用鉴权时 Token 留空即可。

## 配置项

复制模板再填自己的值：

```bash
cp .env.example .env
```

| 环境变量 | 默认值 | 说明 |
|---|---|---|
| `DASHSCOPE_API_KEY` | — | 阿里云百炼密钥（必填） |
| `DASHSCOPE_BASE_URL` | DashScope 兼容地址 | OpenAI 兼容端点 |
| `HARNESS_DEFAULT_MODEL_FAST` | `qwen3.8-flash` | 快速档默认模型 |
| `HARNESS_DEFAULT_MODEL` | `qwen3.8-flash` | 均衡档默认模型 |
| `HARNESS_DEFAULT_MODEL_STRONG` | `qwen3.8-max` | 深度档默认模型 |
| `HARNESS_DATA_DIR` | `./data` | 数据根目录 |
| `HARNESS_HOST` / `HARNESS_PORT` | `127.0.0.1` / `8000` | 后端监听地址与端口 |
| `HARNESS_API_TOKEN` | 空 | 设置后启用访问鉴权 |
| `HARNESS_CORS_ORIGINS` | 空 | 逗号分隔或 `*`；默认只允许本机页面跨域 |
| `HARNESS_SEARCH_PROVIDER` | `auto` | 搜索来源：`auto` / `tavily` / `bocha` / `bing` / `duckduckgo` |
| `TAVILY_API_KEY` / `BOCHA_API_KEY` | 空 | 可选，对应搜索服务密钥 |
| `HARNESS_MAX_OUTPUT_TOKENS` | `8192` | 单次输出上限 |
| `HARNESS_LLM_TIMEOUT` | `180` | 模型响应超时秒数 |
| `HARNESS_MAX_ITERATION_PER_RUN` | `150` | 单轮最大步数 |
| `HARNESS_MAX_OPEN_SESSIONS` | `12` | 常驻内存的会话上限，超出后淘汰空闲会话 |
| `HARNESS_FETCH_MAX_CHARS` / `HARNESS_FETCH_MAX_BYTES` | `30000` / `3000000` | 网页正文抓取上限 |

`.env` 已被 `.gitignore` 忽略，请不要提交真实密钥；需要分享配置时只复制 `.env.example`。

App 内可配置：后端地址、访问令牌、默认强度与模型、操作确认策略（每次 / 风险 / 自动）、主题（浅色 / 深色 / 跟随系统）、触感反馈、消息密度与减少动效。

## 目录结构

```
start.bat              Windows 一键启动
run.py                 启动入口
.env.example           环境变量模板（无真实密钥）
app/                   FastAPI 后端：会话运行时、Agent 预设、房间、自动化、检索、语音
star_bot_app/          Flutter Android 客户端：聊天、Agent、房间、自动化、主题与着色器
design/                App 视觉设计规范与图标
docs/demo.mp4          完整功能演示视频
docs/screenshots/      界面截图
vendor/                后端运行所需的可编辑 SDK 包
```
