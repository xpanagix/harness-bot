# Star Bot · Flutter Android 客户端

对话式智能体客户端，连接本仓库的 FastAPI 后端（`../app`）。深色 / 浅色双主题、宠物形象 Agent、回答强度滑杆、用量统计与多 Agent 房间都在这里实现。

后端启动、API 契约与计价规则见 [根目录 README](../README.md)；设计令牌与组件规格见 [Kelivo 设计开发手册](../design/kelivo/APP开发手册.md)。

## 运行

```bash
flutter pub get
flutter run
```

模拟器在后端地址填 `http://10.0.2.2:8000`，真机填电脑局域网 IP；未启用鉴权时 API Token 留空。

## 构建

> **2026-11-06 已验证**：工具轨迹封档（`toolClosed` / `ToolStatus.stopped`）、`rawEvents` 分页、切档幂等三处改动已通过 `flutter analyze`（No issues found）与 `flutter test`（10 个用例全部通过，Flutter 3.47.9 / Dart 3.13.7）。真机层的工具轨迹收起、停止态与长会话加载仍需手动回归。

```bash
flutter analyze
flutter build apk --release      # 产物：build\app\outputs\flutter-apk\app-release.apk
```

## 目录

```
lib/
  core/          网络、SSE、本地配置、触感、TTS
  features/chat  对话页、会话抽屉、消息渲染、回答强度、发送队列
  features/agents    Agent 花名册、宠物外观、分享/导入
  features/rooms     多 Agent 房间、成员与共享记忆
  features/usage     用量页：概览 / 26 周热力图 / token-花费双线 / 模型占比环 / TOP 与 Agent 排行（进入播放 760ms 入场编排）
  features/favorites 收藏夹
  design/widgets     品牌玻璃、图标、Blobatar 宠物引擎
  theme/             设计 token、明暗主题与数据配色（Radix 低饱和，data_palette.dart）
shaders/
  effort_fire.frag   深色回答强度的点阵火焰（单 pass 片段着色器）
```

界面文案、文档与注释统一使用中文。
