# Kelivo 设计系统整合规范

> 来源：开源项目 **Kelivo**（Flutter 跨平台 LLM 客户端，AGPL-3.0）。
> 本文件只记录从源码中提取的**设计事实**（数值、层级、状态与交互），不复制其源代码或自绘 SVG；图标统一来自 ISC 许可的 **Lucide**（`lucide_icons_flutter`）。
> 提取基准：`D:/tmp/kelivo-src`（depth-1 clone，已核对 4 张官方截图 `docx/screenshot_1..4.png`）。
> 适用对象：`star_bot_app/`（Flutter，Android）与后续 Web 前端。可直接落地的文件见文末「交付物清单」。

---

## 0. 一句话设计读取

**Reading this as:** 一款“安静、克制、以内容为主角”的移动端 AI 聊天客户端 —— Material 3 的语义色 + 自建 HCT 表层阶梯，iOS 式的触感与按压，磨砂输入区、淡色用户气泡、裸排版助手消息，以及一条带时间轴的「思维链」卡片。

三条不可妥协的原则：

1. **内容优先**：助手正文不套气泡、不套边框；视觉重量集中在输入区和推理时间线。
2. **轻材质**：玻璃只用在输入区与悬浮控件；其余用 1px 发丝线 + 极小阴影分层，而非大阴影堆叠。
3. **触感反馈先于视觉反馈**：移动端无 ripple；按压 = 颜色 tween + 轻微缩放 + 柔和震动。

---

## 1. 主题架构

### 1.1 基础

- Material 3 `ColorScheme` 语义角色，全部颜色从主题派生。
- 9 套静态调色板 + 1 套运行时自定义调色板（Material You `TONAL_SPOT`）+ 系统动态取色（Android 12+ `dynamic_color`）。
- HCT（`material_color_utilities`）负责表层阶梯推导：保持 hue/chroma，只移动 tone。
- 页面表层 = 调色板声明的 `surface`；**卡片 = 另一个层级**，不是白色常量。

### 1.2 表层阶梯（Surface Ladder）

默认模式（`useLayeredSurfaces = false`，与旧版视觉一致）：

| Token | Light | Dark |
| --- | --- | --- |
| page | `surface`（默认 `#F7F7F7`） | `surface`（默认 `#121213`） |
| card | `white @ 0.96` over page | `white @ 0.10` over page |
| surfaceFill | `onSurface @ 0.05` over page | `onSurface @ 0.16` over page |
| surfaceCardFill | 同 surfaceFill | 同 surfaceFill |
| surfaceContainerLowest | `white @ 0.72` over page | `black @ 0.28` over page |
| surfaceContainerLow | `white @ 0.55` | `white @ 0.03` |
| surfaceContainer | `white @ 0.35` | `white @ 0.045` |
| surfaceContainerHigh | `white @ 0.85` | `white @ 0.06` |
| surfaceContainerHighest | `onSurface @ 0.05` | `white @ 0.09` |
| hairline | `outlineVariant @ 0.06` | `outlineVariant @ 0.08` |
| hairlineStrong | `outlineVariant @ 0.38` | `outlineVariant @ 0.26` |

实验模式（`useLayeredSurfaces = true`，设置项，默认关闭）：

- Light：`card = HCT tone + 4`；若页面 tone 到 100 的余量 < 4.5，则 `- 3.5`。
- Dark：`card = tone + 11`；`surfaceFill = + 9`；容器阶梯 `-3 / +4 / +7 / +11 / +14`。
- 发丝线改用 `onSurface`：`0.08 / 0.20`（light）、`0.12 / 0.26`（dark）。
- 弹层（sheet/dialog/menu）使用 `overlaySurface = surfaceCard`；非 layered 模式使用 `surface`。

默认调色板下推导结果（可直接用于 Web）：

| Token | Light | Dark |
| --- | --- | --- |
| card | `#FEFEFE` | `#2A2A2B` |
| surfaceFill / surfaceCardFill | `#ECECEC` | `#373737` |
| containerLowest | `#FDFDFD` | `#0D0D0D` |
| containerLow | `#FBFBFB` | `#19191A` |
| container | `#FAFAFA` | `#1D1D1E` |
| containerHigh | `#FEFEFE` | `#212122` |
| containerHighest | `#ECECEC` | `#282829` |
| hairline | `#0000000F` | `#FFFFFF14` |
| hairlineStrong | `#00000061` | `#FFFFFF42` |

### 1.3 调色板

| id | 中文名 | English | Light primary | Dark primary | Light surface | Dark surface |
| --- | --- | --- | --- | --- | --- | --- |
| `default` | 默认 | Default | `#4D5C92` | `#B6C4FF` | `#F7F7F7` | `#121213` |
| `blue` | 海霄蓝 | Aether Blue | `#3E5E98` | `#ACC7FF` | `#FDFBFF` | `#1B1B1D` |
| `green` | 竹影绿 | Bamboo Green | `#166C47` | `#87D7AA` | `#FBFDF8` | `#191C1A` |
| `purple` | 暮紫韵 | Twilight Purple | `#5D5698` | `#C8BFFF` | `#FFFBFF` | `#1C1B1F` |
| `yellow` | 琥珀金 | Amber Gold | `#855304` | `#FDB967` | `#FFFBF9` | `#1F1B16` |
| `smoky_rose` | 暮霭玫 | Smoky Rose | `#824E6C` | `#F5B3D6` | `#FFFBFF` | `#201A1D` |
| `terracotta` | 陶砂红 | Terracotta Clay | `#8B4E3B` | `#FFB59E` | `#FFFBFF` | `#221A18` |
| `monochrome` | 纸墨灰 | Frost Gray | `#000000` | `#FFFFFF` | `#F7F7F7` | `#121213` |
| `doc_theme` | 樱桃绿 | Verdant Mint | `#00B96B` | `#00B96B` | `#F7F7F7` | `#121213` |

默认调色板完整角色（`tokens.json` 含全部 9 × 2 套）：

| Role | Light | Dark |
| --- | --- | --- |
| primary | `#4D5C92` | `#B6C4FF` |
| onPrimary | `#FFFFFF` | `#1D2D61` |
| primaryContainer | `#DCE1FF` | `#354479` |
| onPrimaryContainer | `#03174B` | `#DCE1FF` |
| secondary | `#595D72` | `#C2C5DD` |
| secondaryContainer | `#DEE1F9` | `#424659` |
| tertiary | `#75546F` | `#E3BADA` |
| tertiaryContainer | `#FFD7F6` | `#5B3D57` |
| error | `#BB0947` | `#FCB4BD` |
| errorContainer | `#FDDADE` | `#910034` |
| surface | `#F7F7F7` | `#121213` |
| onSurface | `#202020` | `#F9F9F9` |
| onSurfaceVariant | `#646464` | `#CECECE` |
| outline | `#0000001A` | `#0000001A` |
| outlineVariant | `#000000` | `#FFFFFF` |
| inverseSurface | `#121213` | `#F7F7F7` |
| inversePrimary | `#4D5C92` | `#B6C4FF` |

> `outline` / `outlineVariant` 在 Kelivo 中刻意不是 M3 默认灰：部分调色板把 `outlineVariant` 定义为纯黑/纯白，再通过低 alpha 作为发丝线使用。**不要直接把 `outlineVariant` 当可见边框**，必须乘 alpha（见 1.2）。

### 1.4 自定义主题公式

用户只选 primary（可选 secondary/tertiary），运行时生成：

```
Variant = TONAL_SPOT
primaryPalette   = TonalPalette.fromHct(primary)
secondaryPalette = TonalPalette.of(primary.hue, 16)        // 未指定时
tertiaryPalette  = TonalPalette.of(primary.hue + 60, 24)   // 未指定时
neutralPalette   = TonalPalette.of(primary.hue, 3.5)
neutralVariant   = TonalPalette.of(primary.hue, 5.0)
contrastLevel    = 0.0
```

### 1.5 语义色 / 图表色

| Token | Light | Dark |
| --- | --- | --- |
| success | `#2E7D32`（与 primary harmonize） | `#81C784`（harmonize） |
| successContainer | `#A5D6A7`（harmonize） | `#1B5E20`（harmonize） |
| onSuccessContainer | `#1B5E20` | `#C8E6C9` |
| warning | `#F57C00`（harmonize） | `#FFB74D`（harmonize） |
| warningContainer | `#FFE0B2`（harmonize） | `#8D4E00`（harmonize） |
| onWarningContainer | `#4E2600` | `#FFE8CC` |
| searchHighlight | `#FFD700 @ 0.55` | `#B8860B @ 0.55` |

图表序列（8 色，顺序固定）：

```
Light: #2563EB #0F8F83 #EA580C #8B5CF6 #E11D48 #16A34A #CA8A04 #0891B2
Dark:  #60A5FA #5EEAD4 #FB923C #A78BFA #FB7185 #86EFAC #FACC15 #67E8F9
```

`success/warning` 使用 `harmonizeWith(primary)`：色相向 primary 靠拢，饱和度保留。若目标端无 harmonize API，可直接用表中基础值，或向 primary 色相插值 20%。

### 1.6 聊天前景色

默认气泡样式下：

| Token | 值 |
| --- | --- |
| strong | `secondary` |
| medium | `secondary @ 0.90` |
| muted | `onSurface @ 0.50` |
| body | `onSurface @ 0.70` |
| divider | light `outline @ 0.15` / dark `onSurface @ 0.24` |
| accent | `primary` |

自定义气泡（frosted/solid）时，以上全部改为以气泡文字色为基色：strong `.78/.88`、medium `.66/.76`、muted `.46/.56`、body `.60/.72`、divider `.14/.16`、accent `.74/.84`（依次为 light/dark）。

### 1.7 可选渐变聊天背景

不是默认开启，但属于 Kelivo 的完整视觉语言：

```
Dark : #1B2A45 → #15223A → #0D1626 → #0A0F18 → #080B12
Light: #AFD0F2 → #CBE0F6 → #F1F7FD
Radial blobs dark : #3E6FB0(.56) #2E7D74(.44) #4A6E96(.48) #7C5F9E(.32)
Radial blobs light: #9EC5F0(.72) #A8E6E0(.56) #B6D7F2(.62) #FFC8D2(.42)
帧率上限 30fps
```

---

## 2. 排版

### 2.1 字体

- 不内嵌字体；使用平台系统字体。
- iOS/macOS：`PingFang SC` → `Heiti SC` → `Hiragino Sans GB` → `Roboto`。
- Android：`sans-serif`。
- Windows：`Twemoji Country Flags` → `Segoe UI` → `Microsoft YaHei` → `SimHei`。
- Web 建议：`-apple-system, BlinkMacSystemFont, "PingFang SC", "Microsoft YaHei", Roboto, sans-serif`。

### 2.2 字重规则

Android 会把字重归一化：`w500 → w400`，`w600 及以上 → w500`。因此 Android 上「medium」和「semibold」视觉差异很小，层级主要靠**字号 + 透明度**。

### 2.3 字号表

| 用途 | 字号 | 字重 | 行高 | 其他 |
| --- | --- | --- | --- | --- |
| AppBar 标题 | 18 | semibold | — | transparent，elevation 0 |
| 助手正文（手机） | 15.7 | normal | 1.5 | 裸排版 |
| 助手正文（桌面） | 14 | normal | 1.5 | |
| 用户正文 | 15.7 / 14 | normal | 1.5 | 与助手一致 |
| 用户名 | 13 | normal | — | `onSurface @ 0.70` |
| 时间戳 | 11 | normal | — | `onSurface @ 0.50` |
| 推理标题 | 13 | semibold | — | 附耗时 `(3.2s)` |
| 推理正文 | 12.5 | normal | 1.32 | 可预览/滚动 |
| 工具标题 | 13 | medium | — | |
| 工具副标题 | 11 | normal | — | `.55` |
| 消息操作图标 | 16 | — | — | 28×28 热区 |
| 输入框 | 15（桌面 14） | normal | — | hint `onSurface @ 0.45` |
| 输入栏图标 | 20 | — | — | 32×32 热区 |
| 抽屉标题（当前会话） | 15 | medium | — | 非当前 14 |
| 抽屉草稿标签 | 11 | medium | — | `primary` |
| 建议气泡 | 13 | medium | 1.2 | 最多 3 条 |
| 来源 chip | 12 | semibold | 1.0 | |
| Toast | 15 | medium | 1.3 | |
| 设置行标题 | 15 | normal | — | |
| 设置行副标题 | 13 | normal | — | `.60` |
| 设置行说明 | 12 | normal | 1.45 | `.55` |
| 设置分区标题 | 13 | semibold | — | `.80` |
| Sheet 标题 | 18 | emphasis | — | 高 34 |
| 更多菜单标题 | 15 | medium | — | |
| 更多菜单副标题 | 12 | normal | — | `.60` |

---

## 3. 空间、形状、阴影

### 3.1 间距

`4 / 8 / 12 / 16 / 20`（xxs / xs / sm / md / lg）。

常用组合：

- 输入区外框：`fromLTRB(12, 4, 12, 8)`；文本框 `fromLTRB(16, 4, 16, 8)`；底部按钮行 `(8, 0, 8, 8)`。
- 用户消息：外层 `(16, 12)`；气泡内 `12`。
- 助手消息：外层 `(20, 12)`。
- 设置行：`horizontal 12, vertical 11`；图标槽 36 + gap 12。
- 工具 sheet 行：高 48（两行 56），左右 12，图标 20 + gap 10。
- Toast：`horizontal 16, vertical 12`；图标 22 + gap 12。

### 3.2 圆角

| Token | 值 | 用途 |
| --- | --- | --- |
| capsule | 28 | 胶囊 |
| composer / sheet | 20 | 输入区、底部弹层、来源 chip |
| sectionEmphasized | 18 | 强调卡片 |
| bubble / chip / suggestion | 16 | 气泡、建议、思维链卡、工具卡 |
| toast / tile | 14 | Toast、设置/工具行 |
| section | 12 | 普通 SectionCard |
| button | 8 | 图标按钮、代码块、引用 |
| handle | 999 | 40×4 拖拽条 |

> 这是**有规则的混合体系**：容器按层级取 12/14/16/20，交互按钮统一 8，胶囊与拖拽条完整圆角。不要全站统一成一个曲率。

### 3.3 阴影

```
soft:  BoxShadow(black @ 0.05, blur 18, offset (0, 6))
toast: BoxShadow(black @ 0.10 light / 0.30 dark, blur 16, offset (0, 4))
```

其余分层一律靠 surface ladder + `0.6px` 发丝线，不用阴影。

### 3.4 玻璃

| 位置 | blur sigma | 半径 | 填充 |
| --- | --- | --- | --- |
| 输入区 | 14 | 20 | light `surface @ 0.8236` + `primary @ 0.02`；dark `surface @ 0.7396` + `onSurface @ 0.07` |
| 悬浮滚动按钮 | 14 | 圆形 | 同输入区的轻量变体 |
| 选择工具栏 | 20 | — | 同系 |
| 气泡（frosted 样式） | 14 | 16 | `surfaceContainerHigh @ 0.66`；边框 `outlineVariant @ 0.14/0.16` |

边框：输入区 light `outline @ 0.20` / dark `onSurface @ 0.10`，宽 1px。气泡边框宽 0.8px。

### 3.5 断点

`mobile < 600`、`tablet ≥ 600`、`desktop ≥ 900`、`wide ≥ 1200`、`ultra ≥ 1600`。

- `< 900` 使用移动布局；`≥ 900` 桌面布局（侧栏 + 更紧凑字号）。
- 桌面端 `defaultTargetPlatform` 判断 Windows/macOS/Linux：消息字号 14、输入框 14、tooltip 250ms、上下文环显示。

---

## 4. 动效

### 4.1 时长

| Token | ms | 用途 |
| --- | --- | --- |
| fast | 180 | 小图标替换、hover |
| base | 240 | 通用过渡 |
| slow | 320 | 大面板 |
| press | 200 | IosCardPress / IosIconButton 颜色 tween |
| sheet | 220 | 底部弹层进出 |
| expand | 300 | 思维链展开/收起（`AnimatedSize`） |
| swap | 260 | 输入栏底部行切换、消息操作行出现 |
| toast | 300 | Toast 滑入 |
| tooltip wait | 350–400 | 长按提示延迟 |

### 4.2 曲线

- 标准：`easeOutCubic`
- 强调：Material `easeInOutCubicEmphasized`
- 步骤展开：`Cubic(0.2, 0.8, 0.2, 1)`
- iOS 按压：`easeOutCubic` 200ms
- 对勾：`easeOutBack` 220ms

### 4.3 具名动画

| 动画 | 规格 |
| --- | --- |
| `AnimatedIconSwap` | Fade + Scale，180ms |
| `AnimatedTextSwap` | 淡入 + 位移 0.15，240ms |
| 发送/停止图标 | 200ms 旋转（0.85 → 1.0）切换 |
| 消息操作行 | 流式结束后 Size + Fade 220ms |
| 流式助手消息 | 260ms `easeOutCubic` 位移/淡入 |
| 思维链卡片 | `AnimatedSize` 300ms `easeInOutCubicEmphasized` |
| 思维链步骤体 | `AnimatedSize` 300ms `Cubic(0.2,0.8,0.2,1)` |
| 「Deep Thinking」光泽 | 2400ms 循环，7 段对角渐变；speed 1.05 / spread 0.52 / intensity 0.68；高光 light 偏白 0.78 / dark 偏黑 0.82 |
| Toast 入场 | 从上方 `Offset(0,-1)` 滑入 300ms `easeOutCubic`，淡入 `easeOut` |
| Toast 堆叠 | 每层下移 8px、缩放 −3%、透明度 −20%，最多 3 条 |
| Toast 退出 | 上滑超过 40px 或速度 < −300 px/s；回弹 250ms |
| 底部弹层 | 220ms `easeOutCubic`，scrim alpha `0.12 × progress` |
| 滚动按钮 | 磨砂 14px，距输入区 12px，右侧 16px，两枚相距 52px |
| 选择工具栏 | 磨砂 20px，图标 18，距底 122px |

---

## 5. 图标体系

- 库：**Lucide**（`lucide_icons_flutter` 3.1.13，ISC）。线性、24 视框、默认 `strokeWidth 2`。
- Kelivo 通过 `lib/icons/lucide_adapter.dart` 做 240 条名称映射（233 个实际图标，含重复别名）。完整表见 [`icons.md`](./icons.md)。
- 常用别名：`Globe → earth`、`Edit → pencil`、`Trash → trash2`、`TextSelect → textCursorInput`、`Edit2 → squarePen`、`Export → folderUp`、`Import2 → folderDown`、`MoreVertical → ellipsis`、`circleDot → circleCheck`。
- 尺寸规范：
  - 14：拖拽柄里的汉堡 `list.svg`、卡片展开箭头
  - 16：消息操作行、来源兜底图标、设置 chevron
  - 18：发送/停止、思维链步骤图标、工具行选中勾
  - 20：AppBar 操作、设置行、工具 sheet 行
  - 22：新会话/临时会话、Toast 状态
  - 28：默认头像 `Avatar`
- 颜色：默认跟随文本；次级用 `onSurface @ 0.55`；选中/强调 `primary`；破坏性 `error`；工具标题用 `accent`。
- 品牌/特殊资产（不是 Lucide）：`assets/icons/` 下的 86 个 SVG，包括 `list.svg`、`list2.svg`、`stop.svg`、`temporary_chat_checked.svg`、5 个推理灯泡 `idea-01-*.svg`（no-rays / stroke-rounded / no-side-rays / more-rays / moremore-rays）以及各模型品牌图标。品牌图标属于各自商标，迁移时请替换为自有品牌或官方允许的素材。
- 推理强度 ≠ 图标数量：budget 档位为 `off 0 / auto −1 / light 1024 / medium 16000 / heavy 32000 / xhigh 64000 / max 128000` tokens。

---

## 6. 组件解剖

### 6.1 全局骨架

- 页面背景 = `surface`（默认非纯白，`#F7F7F7` / `#121213`）；可选渐变背景见 1.7。
- AppBar：`backgroundColor: transparent`、`elevation: 0`、`centerTitle: false`、标题 18 semibold。
- 全局圆角/发丝线由 `AppSemanticColors` 提供；任何“卡片”都应使用 `surfaceCard` 而不是 `white`。

### 6.2 移动端 AppBar

```
[汉堡 40×40] [头像 28] [标题 16/14 medium + 副标题 11 @0.60] ... [Map 20 (44×44)] [新会话 22 (44×44)]
```

- 汉堡图标为 `list.svg`，14×14，按钮最小 40×40。
- 头像 28 圆形；无头像时用首字母，背景 `primary @ 0.15`，字号 `size × 0.42`，字重 emphasis，描边 `0.5px`（dark `onSurface @ 0.24` / light `@ 0.12`）。
- 新会话有三态图标：`MessageCirclePlus`（正常）→ `MessageCircleDashed`（临时会话）→ `temporary_chat_checked.svg`（已开启临时会话）。
- `Map` 打开会话地图；`minSize 44`。

### 6.3 侧边抽屉

- 宽度 75%；scrim 最大 `onSurface @ 0.12`。
- 头部 padding `(16, 4, 16, 0)`；搜索行高 44/42。
- 会话行：`IosCardPress`，圆角 16，padding `(14, 10, 8, 10)`。
- 当前会话背景 `primary @ 0.12`（嵌入模式 0.16）；标题 15 medium，非当前 14。
- 复选框 20；草稿标记 11 medium `primary`。
- 抽屉本身有横向拖拽手势（`interactive_drawer.dart`），拖动时保持内容层跟随。

### 6.4 输入区（Composer）—— 全应用视觉核心

结构：

```
SafeArea
└─ Padding(12, 4, 12, 8)
   └─ ClipRRect(20) + BackdropFilter(sigma 14)
      └─ Container(fill + 1px border, radius 20)
         ├─ 附件/引用/队列横幅（可选）
         ├─ TextField  padding (16, 4, 16, 8)
         │    hint onSurface@0.45 / 15（桌面 14）/ cursor primary
         └─ 底部行 padding (8, 0, 8, 8)
              ├─ 左：模型(Boxes) → 搜索(Globe/Search/brand) → 推理(Brain+档位) → 工作区(FolderCode) → 溢出
              └─ 右：Plus/X（200ms 旋转切换）→ 上下文环（桌面）→ Mic → 发送
```

尺寸与状态：

- 图标按钮 `_CompactIconButton`：图标 20 + padding 6 = 32×32；模型按钮图标 28 + padding 1 = 30×30；tooltip 350ms。
- 推理按钮带档位徽标：宽 `(32 + 档位名长度 × 7).clamp(48, 76)`。
- 发送按钮 `_CompactSendButton`：`CircleBorder`，padding 7，图标 18。
  - 可用：`primary` 底 + `onPrimary` 图标。
  - 不可用：`onSurface @ 0.12` 底 + `onSurface @ 0.38` 图标。
  - 生成中：换成 `stop.svg` 18，200ms 旋转缩放切换。
- 展开/收起：`Minimize2` / `Maximize2`，16。
- 输入区高度随内容增长，由 `AnimatedSize` 260ms `easeOutCubic` 过渡；展开态底部行整体 slide `(0, 0.35)`。

交互：

- 单击发送：轻震动；移动端回车换行，发送需点按钮（桌面 Enter 发送）。
- 长按工具按钮：无额外菜单，直接打开对应 sheet。
- 附件/图片以缩略图行出现在输入框上方，支持拖拽排序、删除。
- 草稿恢复横幅：`primary @ 0.06` 底，带恢复/丢弃两个操作。

### 6.5 用户消息

- 右对齐；`Align.centerRight`，最大宽度 75%。
- 气泡：圆角 16，padding 12，背景 light `primary @ 0.08` / dark `primary @ 0.15`；无边框。
- 外层 padding `(16, 12)`。
- 名称 13 `onSurface @ 0.70`，时间 11 `@ 0.50`，头像 28。
- 附件以 Wrap 排列，间距 8；文件名 13，图标 16，最大宽 180。
- 长文本超过阈值时折叠（`collapsible_user_text.dart`），展开按钮同正文色。
- 交互：长按/右键打开「消息更多」sheet；点击无动作。

### 6.6 助手消息

- 左对齐，**裸排版**：无背景、无边框、无内边距（外层 `(20, 12)`）。
- 头像/`Bot` 32 圆形，名称与时间同用户消息。
- 正文 15.7 / 14，行高 1.5；Markdown 渲染；代码块/表格使用 markdown 表面（见 6.9）。
- 流式：文本逐步追加；完成后操作行淡入。
- 失败：内联错误卡（`errorContainer` 底，radius 12，padding 12），提供重试。
- 引用高亮：`searchHighlight` 同款黄色高亮，点击来源 chip 定位。

### 6.7 消息操作行

- 出现在助手消息正文下方，流式结束后 220ms Size + Fade。
- 每个操作 28×28，图标 16，padding 4，无背景；hover/press 用 `onSurface @ 0.08`。
- 顺序：`Copy` → `RefreshCw` → `Volume2` / `CircleStop`（TTS 播放中）→ `Languages`（翻译）→ `Ellipsis`（更多）。
- 用户消息不显示操作行，操作全在长按菜单。

> **与小程序现状的差异**（`Harness-Bot-wx/miniprogram/pages/chat/chat.wxml` 的 `.msg-actions`）：
> 现在输出的是「图标 + 文字标签」而不是纯 28×28 图标按钮，动作为 复制 / 引用 / 复制代码（有代码块时）/
> 继续（仅最后一条回答且非运行中）。理由是小程序没有 hover 态，纯图标要点准才知道是什么；
> 且 `RefreshCw`（重新生成）、TTS、翻译都还没有对应后端能力。App 侧仍按上面的 Kelivo 规格实现，
> 待办见 [APP开发手册.md](./APP开发手册.md) §10.3。用户消息同样只在长按里复制。

### 6.8 思维链（Chain-of-Thought）时间线卡

这是 Kelivo 最有辨识度的组件。

```
┌──────────────────────────────────────────────┐
│ [灯泡] Deep Thinking (3.2s)        [chevrondown] │
│   │                                          │
│   ● 思考中…                                  │
│   │  （预览最多 100px，上下 12/28px 渐隐）     │
│   ● 工具调用 · web_search        [✓] [>]      │
│   │                                          │
│   ● 已深度思考 3.2s                          │
└──────────────────────────────────────────────┘
```

- 容器：圆角 16，padding `(8, 4)`，背景 light `primaryContainer @ 0.30` / dark `@ 0.25`。
- 标题：13 semibold + 耗时；加载中显示 sheen 光泽（2400ms 循环）。
- 时间轴：图标 18，图标列宽 24，间距 8，竖线 x=11.5；步骤垂直 padding 8。
- 步骤体：12.5 / 1.32；展开/收起 `AnimatedSize` 300ms。
- 预览态：`maxHeight 100`，顶部 12px、底部 28px 的 `dstIn` 渐隐；内容溢出时可内部滚动。
- 结束态：默认收起，显示「已深度思考 3.2s」；点击整行切换。
- 工具步骤：图标 + 标题 + 状态（转圈/✓/✕）+ 展开箭头；点击展开工具详情。
- 错误步骤：`error` 色图标 + 简短原因；不阻断后续步骤。
- 灯泡图标随档位增强：`no-rays → stroke-rounded → no-side-rays → more-rays → moremore-rays`。

### 6.9 工具调用卡 / Markdown 表面

- 工具卡：圆角 16，padding `(16, 12, 12, 12)`，背景 transparent（放在时间线内时用时间线底色）。
- 头部：`Shield` 18 `accent` + 标题 13 medium + 副标题 11 `@0.55`；右侧三个 14px 图标按钮（padding 7）：关闭/确认/展开。
- 代码块：`onSurface @ 0.04`（dark `@ 0.06`）底，圆角 8，等宽 11，padding 8；带复制按钮与语言标签。
- 表格：首行 `onSurface @ 0.06`，发丝线分隔，横向可滚动；表头 12 semibold。
- 图片：圆角 12，最大宽度 100%，点击进入全屏查看器（可缩放/保存）。
- 文件卡：图标 16 + 文件名 13 + 大小 11 `@0.55`；右侧下载/打开。
- 工具详情桌面端使用 `_ToolDetailDesktopDialog`：宽 560，圆角 20，标题 + 可滚动正文。

### 6.10 引用与来源

- 行内引用：上标数字 chip，`primary @ 0.10` 底，圆角 8，11 semibold；点击打开来源。
- 来源汇总 chip：
  - 圆角 20，描边 0.8（light `onSurface @ 0.10` / dark `@ 0.16`），padding `(10, 8)`，最小高 18。
  - 左侧 16px favicon 叠层（槽 18，重叠步进 11，最多 3 个，圆形，0.5px 描边，兜底 `Globe` 16×0.72）。
  - 文案 12 semibold（`onSurface @ 0.86/0.90`）。
  - 点击打开 `citation_sources_sheet`：列表项 56，favicon 20，域名 15，标题 13 @0.6，右侧 `ExternalLink` 16。

### 6.11 建议气泡（空会话）

- 最多 3 条；`Wrap(spacing 8, runSpacing 8)`。
- 背景 light `primaryContainer @ 0.42` / dark `onSurface @ 0.08`；文字 `onSurface @ 0.88/0.92`。
- 圆角 16，padding `(12, 8)`，13 medium / 1.2；按压缩放 0.98，混合 0.10/0.16。
- 点击填入输入框并聚焦（不直接发送）。

### 6.12 长按消息菜单（Message More Sheet）

- `showModalBottomSheet`，背景 `overlaySurface`，顶部圆角 20，`isScrollControlled`。
- 拖拽条 40×4，`onSurface @ 0.20`，圆角 999；内容 padding `(12, 4, 12, 12)`。
- 菜单项：单行 48 / 双行 72；`IosCardPress` 圆角 14，260ms，左右 padding 12；图标 20 + gap 10；标题 15 medium；副标题 12 @0.60。
- 动作：选择复制、复制 Markdown、网页渲染、编辑、选择消息、创建分支、删除、删除全部版本。
- 危险项（删除）使用 `error` 色；需要二次确认。
- 收起：点击 scrim 或下滑；scrim `0.12 × progress`。

### 6.13 工具 Sheet（Composer 的「工具」入口）

- 底部弹层，最大高 80%；顶部圆角 20；背景 `overlaySurface`。
- 结构：8px 顶部留白 → 拖拽条 → 标题 18 emphasis（高 34）→ 分组列表。
- 分组：本地工具（默认折叠）、MCP（默认展开）、工作区（默认展开）；展开状态跨重启记忆。
- 行：高 48（双行 56），圆角 14，左右 12，图标 20 + gap 10，标题 15 medium，右侧 18 chevron @0.55；选中时标题 `primary` + 18 `Check`。
- 底部安全区；列表可滚动，header 不吸顶。

### 6.14 Toast / 通知

- 顶部安全区下方 8px；最大宽 400，水平 16；最多 3 条堆叠。
- 容器：`surfaceContainerHigh @ 0.98`，圆角 14，padding `(16, 12)`，阴影 `black @ 0.10/0.30 blur 16 offset (0,4)`。
- 图标 22：success `check_circle_rounded` / error `error_rounded` / warning `warning_rounded` / info `info_rounded`；颜色 success/warning 用语义色，error 用 `error`，info 用 `primary`。
- 文案 15 medium / 1.3；可选操作按钮 14 semibold `primary`。
- 入场 300ms；停留 3s；点击轻震动并关闭；上滑 >40px 或速度 < −300 关闭；向下拖被禁止。

### 6.15 设置行 / 开关 / 复选框

设置行：

- 左右 padding 12；有副标题时上下 11，否则上下 2（由外层 SectionCard 的 4 补足到约 6–7）。
- 图标槽 36，图标 20；gap 12；标题 15；副标题 13 @0.60；说明 12 @0.55。
- 右侧：13 @0.60 的详情文本；默认 chevron 16；破坏性行标题 `error`。
- 分组：`IosSectionHeader` 13 semibold @0.80，padding `(12, 18/2, 12, 6)`；`IosRowDivider` 高 6、厚 0.6、indent 54、endIndent 12、`outlineVariant @ 0.18`；`IosSectionFooter` 12 / 1.45 / @0.55，padding `(12, 8, 12, 0)`。
- 整行 `IosCardPress`，无背景混合（pressedBlendStrength 0），仅触感反馈。

开关（IosSwitch）：

- 44×26，热区 44×44；圆角 = 高/2；内边距 3；滑块 = 高 − 6 = 20。
- 开：`primary` 纯色轨；关：light `onSurface @ 0.08`，dark `onSurface @ 0.02` over surface；关轨描边 `onSurface @ (0.20/0.24) × 0.65`。
- 滑块：light 白；dark 开 `onSurface @ 0.02` over surface，关 `onSurface @ 0.36` over surface。
- 220ms `easeOutCubic`；按下缩放 0.98，100ms；切换触发 `Haptics.soft()`。

复选框（IosCheckbox）：

- 视觉 22，热区 32；描边 2；开启填充 `primary`，勾 `onPrimary`。
- 180ms 颜色过渡；勾 220ms `easeOutBack`，0.9 → 1.0 缩放；描边动画按路径进度绘制。
- 点击 `HapticFeedback.lightImpact()`。

### 6.16 卡片 SectionCard

- 标准：圆角 12，边框 0.6 `hairline`，内边距垂直 4。
- 强调：圆角 18，边框 `hairlineStrong`。
- 可选分隔线：高 10，厚 0.6，`outlineVariant @ 0.18`。
- 子项间距由子项自身负责；不要叠加 Card 阴影。

### 6.17 悬浮控件

- 滚动到底/顶按钮：磨砂 14px，圆形，图标 16，距右 16，距输入区 12，两枚相距 52。
- 选择工具栏：磨砂 20px，40×40 按钮，图标 18，距底 122；选中计数在左侧，操作为复制/引用/全选/关闭。
- 文本选择：iOS 使用自定义 toolbar（`ios_text_selection_toolbar`），Android 使用 Material toolbar；均跟随主题。

---

## 7. 交互规格

### 7.1 按压模型

Kelivo 不使用 Material ripple。所有可点击表面统一为：

| 组件 | 背景混合（light/dark） | 缩放 | 时长 | 触感 |
| --- | --- | --- | --- | --- |
| `IosIconButton` | 按下 `onSurface @ 0.08/0.12`；hover `@ 0.06`；focus `@ 0.08` | 无 | 背景 160ms，颜色 200ms | `Haptics.light()`（可选） |
| `IosCardPress` | 按下 `onSurface @ 0.12/0.14`，强度可调 | 可配 `pressedScale`（常用 0.98） | 200ms | `Haptics.soft()` |
| 开关 | 轨道色 tween | 0.98 | 100ms / 220ms | `Haptics.soft()` |
| 复选框 | 描边/填充 tween | 0.95 | 100ms / 180ms | `HapticFeedback.lightImpact()` |
| 发送按钮 | 无背景变化 | 无 | 图标 200ms | `Haptics.light()` |
| 建议气泡 | 混合 0.10/0.16 | 0.98 | 200ms | 无 |

规则：**同一屏内只允许一种按压缩放值**（0.98 或 0.95），不要混用。

### 7.2 震动（Haptics）

| 方法 | iOS | Android |
| --- | --- | --- |
| `light` | `UIImpactFeedbackGenerator(light)` | `HapticFeedback.lightImpact()` |
| `medium` | `medium` | `mediumImpact()` |
| `soft` | `soft` | `selectionClick()` |
| `drawerPulse` | 连续两下 light | 两次 `selectionClick()` |

全局开关在设置中；关闭后所有调用 no-op。Web 端恒为 no-op。开关/复选框有独立开关（`hapticsIosSwitch`）。

### 7.3 长按与上下文

- 消息：长按 500ms → 弹出「消息更多」sheet；松手前移动 > 10px 取消。
- 桌面：右键等价；`barrierColor = scrim @ 0.08`。
- 会话行：长按进入多选/重命名菜单；具体动作由 `side_drawer` 处理。
- 输入区工具：单击直接打开 sheet，无长按。

### 7.4 流式与完成

- 流式文本按 token 追加；滚动策略：用户未上滑时自动吸底，上滑后停止吸底并显示「回到底部」按钮。
- 推理卡：加载中自动展开并滚动到底；完成后按设置决定收起或保留。
- 完成后：操作行 220ms 出现；触发一次 `Haptics.light()`（可关）。
- 中止：发送按钮变停止；中止后保留已生成内容，操作行出现「继续」。
- 错误：内联错误条 + 重试；不弹出全屏错误。

### 7.5 弹层与路由

- 底部弹层：220ms `easeOutCubic`；顶部圆角 20；scrim `0.12 × progress`。
- 对话框：圆角 20，`overlaySurface`，最大宽 560（桌面），移动端左右 24。
- 全屏页面：Material 默认路由，AppBar 透明；返回手势保持平台默认。
- 菜单（PopupMenu）：圆角 12，`overlaySurface`，阴影 `soft`。

### 7.6 选择 / 编辑 / 分支

- 选择模式：长按消息 → 选择消息 → 顶部/底部工具条；选择态背景 `primary @ 0.12`；计数 chip `primary`。
- 编辑：进入编辑页，输入区同 Composer 样式；保存后原地替换并保留旧版本。
- 分支：从任意消息创建新会话分支；分支标识显示在 AppBar 副标题。
- 复制：复制纯文本 / Markdown 两档；复制后 Toast「已复制」+ 轻震动。

### 7.7 键盘与焦点

- 移动端输入区随键盘上移；`SafeArea` + `viewInsets`；不使用 `resizeToAvoidBottomInset: false`。
- 桌面端 Enter 发送、Shift+Enter 换行；移动端 Enter 换行。
- 输入框自动聚焦策略：新建会话聚焦；从历史返回不聚焦。

---

## 8. 响应式

| 区间 | 布局 |
| --- | --- |
| `< 600` | 单列；AppBar 紧凑；输入区贴底；消息最大宽 75% |
| `600–899` | 平板：抽屉可常驻；输入区最大宽 720 居中 |
| `900–1199` | 桌面：左侧会话栏 + 右侧对话；消息字号 14；显示上下文环 |
| `≥ 1200` | 宽屏：对话最大宽 860；两侧留白；侧栏 320 |
| `≥ 1600` | 超宽：对话最大宽 960；侧栏 360；不拉伸正文 |

规则：正文最大宽度优先于铺满；输入区与正文同宽；抽屉在宽屏不覆盖内容。

---

## 9. 无障碍

- 所有图标按钮必须有语义标签（`Semantics(label:)` / `tooltip`）。
- 开关/复选框提供 `checked` 语义与 44×44 热区。
- 对比度：正文 `onSurface` 对 `surface` ≥ 12:1；次级文本最低 `@ 0.55`（约 4.6:1）；不要用 `@ 0.38` 承载正文。
- 动效：尊重 `MediaQuery.disableAnimations`；开关/复选框在关闭动画时直接跳变。
- 触控目标最小 44×44（iOS HIG）；紧凑按钮通过透明热区补足。
- 文本缩放：设置行副标题多行时行高按 `textScaler` 扩展；不要固定高度裁切。

---

## 10. 落地到本项目

### 10.1 Flutter（`star_bot_app/`）

1. 加入依赖：`lucide_icons_flutter`（ISC）。若需要 Material You 动态色，再加 `dynamic_color` / `material_color_utilities`；否则先用 `tokens.dart` 的默认调色板。
2. 用 `tokens.dart` 建 `ThemeData`（M3、透明 AppBar、SnackBar floating 12/14px medium），把 `surface` 按 1.2 推导成 `AppSemanticColors`。
3. 先实现 4 个组件即可覆盖 80% 观感：`Composer`、用户气泡、裸助手消息、思维链时间线卡。
4. 图标全部走 Lucide 适配层，不自绘；品牌图标单独放 `assets/brands/`。
5. 触感统一封装成 `Haptics`，跟随全局设置。

### 10.2 Web（未来前端）

1. 直接引入 `tokens.css`；`<html data-palette="default" data-theme="light">`。
2. 用 `--primary-rgb` 等通道变量做 alpha 合成，例如 `rgb(var(--primary-rgb) / 0.08)`。
3. 磨砂：`backdrop-filter: blur(14px)` + 半透明填充；提供 `prefers-reduced-transparency` 回退（纯色 `--surface-card`）。
4. 图标：`mask-image: url(icons/xxx.svg)` + `background: currentColor`，保持单色可染色；或直接使用 `lucide` npm 包。
5. 流式渲染复用仓库 `render/` 层（KaTeX 路线），不要另起解析器。

### 10.3 不要照搬的部分

- Kelivo 的品牌名、Logo、模型厂商图标（商标）。
- 其 AGPL 源代码、自定义 SVG 路径与文案；本规范只保留数值与交互事实。
- 桌面端特有的托盘/窗口行为（如无需求）。

---

## 11. 交付物清单

| 文件 | 用途 |
| --- | --- |
| `DESIGN.md` | 本规范：设计读取、令牌、组件解剖、交互、响应式、落地建议 |
| `tokens.json` | 机器可读令牌：9 套调色板 × 明暗全角色、推导表层、排版、动效、组件数值 |
| `tokens.css` | Web 即用 CSS 变量：`data-theme` + `data-palette`，含 RGB 通道与聊天专用变量 |
| `tokens.dart` | Flutter 纯常量：间距/圆角/时长/默认调色板 ARGB/调色板索引 |
| `icons.md` | 240 条 Lucide 名称映射（含别名与文件名） |
| `icons/` | 69 个精选 Lucide SVG + `LICENSE-lucide.txt`（ISC）；另见 `icons-inline.css`（data-URI 版） |
| `styleguide.html` | 可视化样式板：调色板、表层、排版、动效、图标、明暗双端聊天组件 |
| `APP开发手册.md` | 交给 Flutter 同事的图文交接手册（架构图、解剖图、状态机、里程碑与验收清单） |
| `img/` | 手册插图与界面解剖图（由样式板渲染） |

> 验证方式：`styleguide.html` 已用本机 Edge 无头模式渲染截图核对；如需重新出图：
> `msedge --headless --disable-gpu --screenshot=out.png --window-size=1440,2400 file:///.../styleguide.html`

---

## 12. 来源与许可

- 设计事实提取自 **Kelivo**（https://github.com/Chevey339/kelivo），AGPL-3.0。本仓库不包含其源代码；仅以独立撰写的规范与数值表记录设计。
- 图标来自 **Lucide**（https://lucide.dev），ISC License，副本见 `icons/LICENSE-lucide.txt`。
- 品牌名称与第三方模型图标归各自所有者；迁移到自有产品时请替换。
