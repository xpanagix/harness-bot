# Kelivo 设计开发手册（Flutter App 交接版）

> **给做 App 的同学**：这份手册把 Kelivo 的视觉与交互拆成可以直接开工的规格，配套 9 张图。先读第 0 节，再按第 7 节的里程碑推进。
>
> **配套文件（同目录）**
> - [DESIGN.md](./DESIGN.md)：完整规范，所有表格与边界条件的权威版本
> - [tokens.dart](./tokens.dart)：间距 / 圆角 / 时长 / 默认调色板常量
> - [tokens.json](./tokens.json)：9 套调色板 × 明暗全角色，机器可读
> - [styleguide.html](./styleguide.html)：可交互样式板（切调色板、切明暗、Toast / Sheet / 开关演示）
> - [icons.md](./icons.md)：240 条图标映射；[icons/](./icons/) 为 Lucide SVG 原件，[icons-inline.css](./icons-inline.css) 为 data-URI 版
>
> **来源与校验**：设计事实来自 Kelivo 公开源码（AGPL-3.0）中的主题与组件实现，并用官方截图、复刻样式板的浅色 / 深色 / 多调色板渲染交叉核对。Kelivo 是开源项目，直接读 Dart 源码比逆向 APK 更精确，因此本手册未以逆向产物为依据；正文不含上游代码与自绘 SVG。

---

## 0. 开工前必须记住的 8 条

1. **页面永远不是纯白**：页面 = 调色板 `surface`（默认浅色 `#F7F7F7`、深色 `#121213`），卡片是叠在页面上的白色 96% / 10%。
2. **用户气泡有底色，助手正文裸排版**：用户消息右对齐、`primary 8%`（深色 15%）底色；助手消息无背景无边框，是页面的主角。
3. **没有 ripple**：所有按压 = 颜色 tween 200ms + 轻微缩放（同屏统一 0.98）+ 触感，不用 Material 水波纹。
4. **圆角是有规则的混合体系**：容器 12 / 14 / 16 / 20 按层级取用，交互按钮统一 8，胶囊 20–28，拖拽条全圆。
5. **发丝线必须带 alpha**：`outlineVariant` 在部分调色板里是纯黑或纯白，只能以 6% / 8% 透明度当边框，不能直接描。
6. **动效短、轻、有终点**：180 / 200 / 220 / 240 / 300ms，标准曲线 `easeOutCubic`；不做无限装饰动画，只有思维链标题的 2400ms 光泽例外。
7. **图标只来自 Lucide**：`lucide_icons_flutter`，24 视框、stroke 2；不手绘、不自造。品牌图标单独放 `assets/brands/`。
8. **失败不打断**：不弹全屏错误；用内联错误条 + 重试，保留已生成内容。

---

## 1. 客户端分层

![Flutter 客户端分层](img/architecture.png)

**依赖只向下**：App Shell → Feature → Shared UI → Theme，反过来禁止。主题层不认识聊天模型，共享组件不持有业务状态。

建议目录（feature-first，和 Kelivo 的组织方式一致）：

```
lib/
├─ app.dart                     # MaterialApp、路由、主题注入
├─ theme/
│  ├─ palettes.dart             # 9 套 ColorScheme（light + dark）
│  ├─ surface_ladder.dart       # 页面/卡片/填充的推导公式
│  └─ theme_extension.dart      # KelivoColors：气泡、磨砂、发丝线
├─ shared/
│  ├─ widgets/ios_pressable.dart
│  ├─ widgets/toast.dart
│  ├─ widgets/ios_switch.dart
│  ├─ widgets/settings_rows.dart
│  └─ widgets/glass.dart
├─ features/chat/
│  ├─ pages/chat_page.dart
│  ├─ widgets/{message_list,user_bubble,assistant_block,composer}.dart
│  ├─ widgets/{thinking_timeline,tool_call_card,sources_chip}.dart
│  ├─ widgets/{suggestion_bubbles,message_more_sheet,tools_sheet}.dart
│  ├─ models/
│  └─ utils/
└─ services/                    # SSE、存储、附件、TTS、搜索
```

约定：

- 跨 feature 复用先下沉到 `shared/`，不允许 feature 之间直接 import。
- 组件只通过 `Theme.of(context)` 或 `KelivoColors` 取色，禁止硬编码十六进制。
- 图标统一走 `AppIcons` 适配层（见第 4 节），避免各页面各写各的。

---

## 2. 主题与令牌

### 2.1 九套调色板

![九套调色板](img/palettes.png)

| id | 名称 | Light primary | Dark primary | Light surface | Dark surface |
| --- | --- | --- | --- | --- | --- |
| `default` | 默认 | `#4D5C92` | `#B6C4FF` | `#F7F7F7` | `#121213` |
| `blue` | 海霄蓝 | `#3E5E98` | `#ACC7FF` | `#FDFBFF` | `#1B1B1D` |
| `green` | 竹影绿 | `#166C47` | `#87D7AA` | `#FBFDF8` | `#191C1A` |
| `purple` | 暮紫韵 | `#5D5698` | `#C8BFFF` | `#FFFBFF` | `#1C1B1F` |
| `yellow` | 琥珀金 | `#855304` | `#FDB967` | `#FFFBF9` | `#1F1B16` |
| `smoky_rose` | 暮霭玫 | `#824E6C` | `#F5B3D6` | `#FFFBFF` | `#201A1D` |
| `terracotta` | 陶砂红 | `#8B4E3B` | `#FFB59E` | `#FFFBFF` | `#221A18` |
| `monochrome` | 纸墨灰 | `#000000` | `#FFFFFF` | `#F7F7F7` | `#121213` |
| `doc_theme` | 樱桃绿 | `#00B96B` | `#00B96B` | `#F7F7F7` | `#121213` |

默认调色板完整角色（其余 8 套见 `tokens.json`）：

| Role | Light | Dark | Role | Light | Dark |
| --- | --- | --- | --- | --- | --- |
| primary | `#4D5C92` | `#B6C4FF` | surface | `#F7F7F7` | `#121213` |
| onPrimary | `#FFFFFF` | `#1D2D61` | onSurface | `#202020` | `#F9F9F9` |
| primaryContainer | `#DCE1FF` | `#354479` | onSurfaceVariant | `#646464` | `#CECECE` |
| onPrimaryContainer | `#03174B` | `#DCE1FF` | outline | `#0000001A` | `#0000001A` |
| secondary | `#595D72` | `#C2C5DD` | outlineVariant | `#000000` | `#FFFFFF` |
| secondaryContainer | `#DEE1F9` | `#424659` | error | `#BB0947` | `#FCB4BD` |
| tertiary | `#75546F` | `#E3BADA` | errorContainer | `#FDDADE` | `#910034` |
| inverseSurface | `#121213` | `#F7F7F7` | inversePrimary | `#4D5C92` | `#B6C4FF` |

> 注意 `outlineVariant` 是纯黑 / 纯白，这是刻意设计：它只作为发丝线基色使用。可见边框请用 `outline` 或 `onSurface` 的低透明度。

### 2.2 表面阶梯

![表面阶梯](img/surface-ladder-diagram.png)

默认模式（`useLayeredSurfaces = false`）：

| Token | Light | Dark |
| --- | --- | --- |
| page | `surface` | `surface` |
| card | 白 96% over page → `#FEFEFE` | 白 10% over page → `#2A2A2B` |
| surfaceFill | onSurface 5% → `#ECECEC` | onSurface 16% → `#373737` |
| containerLowest | 白 72% → `#FDFDFD` | 黑 28% → `#0D0D0D` |
| containerLow | 白 55% → `#FBFBFB` | 白 3% → `#19191A` |
| container | 白 35% → `#FAFAFA` | 白 4.5% → `#1D1D1E` |
| containerHigh | 白 85% → `#FEFEFE` | 白 6% → `#212122` |
| containerHighest | onSurface 5% → `#ECECEC` | 白 9% → `#282829` |
| hairline | outlineVariant 6% → `#0000000F` | outlineVariant 8% → `#FFFFFF14` |
| hairlineStrong | outlineVariant 38% → `#00000061` | outlineVariant 26% → `#FFFFFF42` |

Dart 推导（写成 theme extension，不要在组件里现算）：

```dart
Color _mix(Color fg, Color bg) => Color.alphaBlend(fg, bg);

@immutable
class KelivoColors extends ThemeExtension<KelivoColors> {
  const KelivoColors({
    required this.page,
    required this.card,
    required this.fill,
    required this.hairline,
    required this.hairlineStrong,
    required this.userBubble,
    required this.composerFill,
  });

  final Color page, card, fill, hairline, hairlineStrong, userBubble, composerFill;

  factory KelivoColors.fromScheme(ColorScheme s) {
    final dark = s.brightness == Brightness.dark;
    final page = s.surface;
    final composerBase = page.withValues(alpha: dark ? .72 : .82);
    final composerTint = dark
        ? s.onSurface.withValues(alpha: .07)
        : s.primary.withValues(alpha: .02);

    return KelivoColors(
      page: page,
      card: _mix(Colors.white.withValues(alpha: dark ? .10 : .96), page),
      fill: _mix(s.onSurface.withValues(alpha: dark ? .16 : .05), page),
      hairline: s.outlineVariant.withValues(alpha: dark ? .08 : .06),
      hairlineStrong: s.outlineVariant.withValues(alpha: dark ? .26 : .38),
      userBubble: s.primary.withValues(alpha: dark ? .15 : .08),
      composerFill: _mix(composerTint, composerBase),
    );
  }

  @override
  KelivoColors copyWith({
    Color? page,
    Color? card,
    Color? fill,
    Color? hairline,
    Color? hairlineStrong,
    Color? userBubble,
    Color? composerFill,
  }) =>
      KelivoColors(
        page: page ?? this.page,
        card: card ?? this.card,
        fill: fill ?? this.fill,
        hairline: hairline ?? this.hairline,
        hairlineStrong: hairlineStrong ?? this.hairlineStrong,
        userBubble: userBubble ?? this.userBubble,
        composerFill: composerFill ?? this.composerFill,
      );

  @override
  KelivoColors lerp(KelivoColors? other, double t) => other == null
      ? this
      : KelivoColors(
          page: Color.lerp(page, other.page, t)!,
          card: Color.lerp(card, other.card, t)!,
          fill: Color.lerp(fill, other.fill, t)!,
          hairline: Color.lerp(hairline, other.hairline, t)!,
          hairlineStrong: Color.lerp(hairlineStrong, other.hairlineStrong, t)!,
          userBubble: Color.lerp(userBubble, other.userBubble, t)!,
          composerFill: Color.lerp(composerFill, other.composerFill, t)!,
        );
}
```

接入：

```dart
ThemeData buildTheme(ColorScheme scheme) => ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      extensions: [KelivoColors.fromScheme(scheme)],
    );
```

> 片段使用 Flutter 3.27+ 的 `Color.withValues(alpha:)`；若工程还在旧版本，等价替换为 `withOpacity()`。

**可选分层模式**（设置项，默认关闭）：卡片 = page tone +4（深色 +11），填充 +9，容器 −3/+4/+7/+11/+14；发丝线改用 onSurface 8%/20%（浅）、12%/26%（深）。需要 `material_color_utilities` 的 HCT，不熟悉就先保持默认模式。

### 2.3 聊天专用色与磨砂

| Token | Light | Dark |
| --- | --- | --- |
| chatQuietFill（聊天底） | onSurface 4% | onSurface 6% |
| 用户气泡 | primary 8% | primary 15% |
| 正文 | onSurface 70% | onSurface 70% |
| 次级文本 | secondary 90% | secondary 90% |
| 弱文本 | onSurface 50% | onSurface 50% |
| 分割线 | outline 15% | onSurface 24% |
| 强调 | primary | primary |

Composer 磨砂：

```dart
ClipRRect(
  borderRadius: BorderRadius.circular(20),
  child: BackdropFilter(
    filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: colors.composerFill, // 浅色 alpha 0.8236 / 深色 0.7396
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: dark
              ? scheme.onSurface.withValues(alpha: .10)
              : scheme.outline.withValues(alpha: .20),
        ),
      ),
      child: child,
    ),
  ),
)
```

浅色等效 `#F3F3F5D2`，深色等效 `#222223BD`（`tokens.css` 里对页面平铺后的值；Flutter 端按公式实时合成即可）。无磨砂能力或 `prefers-reduced-transparency` 场景回退为不透明 `card`。

### 2.4 字体与排版

- 不内嵌字体，用平台系统字体；Android 会把 `w500 → w400`、`w600+ → w500`，所以**层级靠字号与透明度，不靠字重**。
- 正文：手机 15.7 / 1.5，桌面 14 / 1.5；用户与助手一致。
- AppBar 标题 18 semibold；推理标题 13 semibold；推理正文 12.5 / 1.32；工具标题 13 medium、副标题 11 @55%；来源 chip 12 semibold；Toast 15 medium / 1.3。
- 设置行：标题 15、副标题 13 @60%、说明 12 / 1.45 @55%；分区标题 13 semibold @80%。

完整字号表见 [DESIGN.md §2.3](./DESIGN.md)。

---

## 3. 聊天界面

### 3.1 双端效果

| 浅色 | 深色 |
| --- | --- |
| <img src="img/phone-light.png" width="330" alt="浅色聊天界面"> | <img src="img/phone-dark.png" width="330" alt="深色聊天界面"> |

深色不是简单反色：页面 `#121213`、卡片 `#2A2A2B`、填充 `#373737` 是独立推导的一套值；气泡透明度也从 8% 提到 15%，保证深色背景上的存在感。

### 3.2 界面解剖

![聊天界面解剖](img/anatomy.png)

按编号对应的实现要点：

| # | 组件 | 关键数值 |
| --- | --- | --- |
| 1 | Toast | 圆角 14；`surfaceContainerHigh @ 98%`；图标 22 + 文案 15 medium / 1.3；最多 3 条堆叠（每层 +8px、−3% 缩放、−20% 透明度）；上滑 >40px 或速度 < −300 关闭 |
| 2 | 用户气泡 | 右对齐；最大宽 75%；圆角 16；内边距 12；外层 `(16, 12)`；时间 11 @50%；名称 13 @70% |
| 3 | 思维链头 | 整卡圆角 16、内边距 `(8, 4)`、`primaryContainer 30%`（深 25%）；标题 13 semibold + 耗时；箭头 18 |
| 4 | 时间线 | 图标 18 / 图标列 24 / 间距 8；竖线宽 1、x=11.5、`primary 22%`；步骤纵向 padding 8 |
| 5 | 工具步骤 | 标题 13 / 600；状态与耗时 11；耗时胶囊 `onSurface 5%`；成功 check、失败警示三角，不阻断后续步骤 |
| 6 | 助手正文 | 裸排版；外层 `(20, 12)`；流式完成后操作行 220ms Size+Fade 出现 |
| 7 | 行内引用 | 上标角标 `primary 10%`、圆角 5–8、10–11 semibold；点击定位来源 |
| 8 | 来源 chip | 圆角 20；描边 0.8 `onSurface 10%`（深 16%）；favicon 16、槽 18、重叠步进 11、最多 3；文案 12 semibold |
| 9 | 操作行 | 28×28 热区、图标 16、间距 13；顺序：复制 → 重新生成 → 朗读/停止 → 翻译 → 更多 |
| 10 | Composer | 圆角 20、磨砂 sigma 14、1px 边框；文本框 `(16,4,16,8)`；底栏 `(8,0,8,8)` |
| 11 | 发送 / 停止 | 32×32；图标 18；生成中切 stop，200ms 旋转缩放；不可用时 `onSurface 12%` 底 + `onSurface 38%` 图标 |

### 3.3 结构骨架

```
Scaffold(backgroundColor: surface)
├─ AppBar(transparent, elevation 0)
│   [菜单 40×40] [头像 28] [标题 16/14 medium + 副标题 11 @60%]
│   …… [地图 20] [新会话 22（三态图标）]
├─ MessageList（用户 16/12，助手 20/12）
│   └─ AssistantBlock
│       ├─ ThinkingTimeline（流式展开 / 完成收起）
│       ├─ Markdown（代码块 onSurface 4% / 圆角 8 / 等宽 11）
│       ├─ InlineCitation + SourcesChip
│       └─ ActionRow
└─ Composer（SafeArea + viewInsets）
    模型 → 搜索 → 推理档位 → 工作区 → 溢出 | + → 上下文环(桌面) → 麦克风 → 发送
```

### 3.4 思维链卡（最有辨识度的组件）

- 流式期间自动展开，标题显示「Deep Thinking · 加载中」，sheen 2400ms 循环；完成后默认收起为一行「已深度思考 3.2s」。
- 预览态最高 100px，上下 12 / 28px 渐隐；内容溢出时内部滚动。
- 展开 / 收起 `AnimatedSize` 300ms（正文用 `Cubic(0.2, 0.8, 0.2, 1)`）。
- 推理强度只用灯泡档位表达，不靠图标数量；档位 tokens：off 0 / auto −1 / light 1024 / medium 16000 / heavy 32000 / xhigh 64000 / max 128000。
- 步骤类型：思考文本、工具调用、错误。错误步骤用 `error` 色，但后续步骤继续展示。

### 3.5 工具卡、来源、建议气泡

- 工具卡：圆角 16、padding `(16, 12, 12, 12)`、透明底；头部 Shield 18 `accent` + 标题 13 + 副标题 11 @55%；右侧三个 14px 图标按钮（关闭 / 确认 / 展开），padding 7。
- 代码块：`onSurface 4%`（深 6%）底、圆角 8、等宽 11、padding 8，带复制与语言标签。
- 来源 sheet：列表项高 56、favicon 20、域名 15、标题 13 @60%、右侧 ExternalLink 16。
- 建议气泡：最多 3 条，`Wrap` 间距 8；浅色 `primaryContainer 42%`、深色 `onSurface 8%`；圆角 16、padding `(12, 8)`、13 medium / 1.2；点击填入输入框并聚焦，不直接发送。

### 3.6 其他常用组件

| 组件 | 规格 |
| --- | --- |
| Message More Sheet | 顶部圆角 20；拖拽条 40×4 @20%；行 48 / 双行 72、圆角 14、260ms；标题 15 medium，副标题 12 @60%；删除项 `error` 且二次确认 |
| Tools Sheet | 最大高 80%；标题 18 emphasis 高 34；分组默认：MCP / 工作区展开，本地工具折叠；行高 48 / 56，图标 20 + gap 10 |
| Toast | 见第 3.2 节；停留 3s，点击轻震动关闭，禁止下拉 |
| 设置行 | 左右 12、上下 11；图标槽 36 + gap 12；chevron 16；分割线厚 0.6、indent 54、@18% |
| IosSwitch | 44×26、热区 44、滑块 20、内边距 3；开 primary 纯色；关轨 `onSurface 8%`（深 2%）；220ms |
| IosCheckbox | 视觉 22、热区 32、描边 2；勾 220ms `easeOutBack` 0.9→1.0 |
| SectionCard | 标准圆角 12 / 边框 0.6；强调 18 / hairlineStrong；不加阴影 |

---

## 4. 图标

![Lucide 图标总览](img/icon-grid.png)

- 依赖：`lucide_icons_flutter` 3.1.13（ISC）；线性、24 视框、stroke 2。
- 尺寸：14（拖拽柄 / 卡片箭头）、16（操作行 / chevron / 来源兜底）、18（发送停止 / 步骤图标 / 选中勾）、20（AppBar / 设置行 / 工具行）、22（新会话 / Toast）、28（默认头像）。
- 颜色：跟随文本；次级 `onSurface 55%`；强调 `primary`；破坏性 `error`。
- 适配层示例：

```dart
abstract final class AppIcons {
  static const menu = LucideIcons.menu;          // list.svg → menu
  static const globe = LucideIcons.earth;        // Globe → earth
  static const edit = LucideIcons.pencil;        // Edit → pencil
  static const trash = LucideIcons.trash2;
  static const more = LucideIcons.ellipsis;
  static const send = LucideIcons.arrowUp;
  static const stop = LucideIcons.circleStop;
}
```

- 240 条完整映射（含重复别名）见 [icons.md](./icons.md)；常用别名：`Edit2 → squarePen`、`Export → folderUp`、`Import2 → folderDown`、`TextSelect → textCursorInput`、`MoreVertical → ellipsis`、`circleDot → circleCheck`。
- **禁止手绘 SVG**；`assets/icons/` 里的 86 个 Kelivo 自绘资产（灯泡、stop、品牌 logo 等）属于 AGPL / 商标范围，迁移时一律替换为 Lucide 或自有素材。

---

## 5. 动效与交互

![动效时长与曲线](img/motion.png)

### 5.1 时长与曲线

| Token | ms | 用途 |
| --- | --- | --- |
| fast | 180 | 图标替换、hover |
| press | 200 | 所有按压的颜色 tween |
| sheet | 220 | 底部弹层进出 |
| base | 240 | 通用过渡 |
| swap | 260 | 输入栏底行切换、流式消息进入 |
| expand | 300 | 思维链展开（AnimatedSize） |
| toast | 300 | Toast 滑入 |
| slow | 320 | 大面板 |

曲线：标准 `easeOutCubic`；强调 `easeInOutCubicEmphasized`；步骤展开 `Cubic(0.2, 0.8, 0.2, 1)`；对勾 `easeOutBack` 220ms。发送/停止 200ms 旋转（0.85 → 1.0）；思维链 sheen 2400ms。

### 5.2 按压与触感

| 组件 | 背景混合 | 缩放 | 触感 |
| --- | --- | --- | --- |
| IosIconButton | 按下 onSurface 8% / 12%（深） | 无 | light（可选） |
| IosCardPress | 按下 onSurface 12% / 14% | 0.98 | soft |
| 开关 | 轨道 tween | 0.98 / 100ms | soft |
| 复选框 | 描边与填充 tween | 0.95 / 100ms | lightImpact |
| 发送 | 无背景变化 | 无 | light |
| 建议气泡 | 混合 10% / 16% | 0.98 | 无 |

规则：**同一屏只允许一种缩放值**；所有触感封装成 `Haptics`，跟随全局开关，Web 端 no-op：

```dart
abstract final class Haptics {
  static bool enabled = true;
  static void light() { if (enabled) HapticFeedback.lightImpact(); }
  static void soft() { if (enabled) HapticFeedback.selectionClick(); }
  static void medium() { if (enabled) HapticFeedback.mediumImpact(); }
}
```

长按消息 500ms 打开「消息更多」，松开前移动 >10px 取消；输入区工具单击即开 sheet，没有长按。

### 5.3 一轮对话的 UI 状态机

![流式状态机](img/stream-flow.png)

配套实现：

- 滚动：用户未上滑时自动吸底；上滑后停止吸底并显示「回到底部」（磨砂 14，距右 16、距输入区 12）。
- 中止：停止按钮保留已生成内容，操作行出现「继续」。
- 失败：内联错误条 + 重试；不弹全屏。
- 完成：操作行 220ms 出现 + 一次 `Haptics.light()`（可关）。
- 草稿：输入停止 400ms 后保存；恢复横幅 `primary 6%` 底，带恢复 / 丢弃。

---

## 6. 响应式与无障碍

| 区间 | 布局 |
| --- | --- |
| < 600 | 单列；消息最大宽 75%；输入区贴底 |
| 600–899 | 抽屉可常驻；输入区最大宽 720 居中 |
| 900–1199 | 左侧会话栏 + 右侧对话；正文 14；显示上下文环 |
| 1200–1599 | 对话最大宽 860；侧栏 320 |
| ≥ 1600 | 对话最大宽 960；侧栏 360；不拉伸正文 |

无障碍底线：

- 图标按钮必须有语义标签；开关 / 复选框提供 checked 语义与 44×44 热区。
- 正文对比度 ≥ 12:1；次级文本最低 55%（约 4.6:1），不要用 38% 承载正文。
- 尊重 `MediaQuery.disableAnimations`，开关直接跳变。
- 设置行副标题随 `textScaler` 换行，不固定高度裁切。
- 键盘：移动端随 `viewInsets` 上移；桌面 Enter 发送、Shift+Enter 换行。

---

## 7. 开发顺序

| 里程碑 | 内容 | 验收信号 |
| --- | --- | --- |
| M1 主题 | `palettes.dart` + `KelivoColors` + tokens.dart 接入 | 切换明暗 / 调色板，页面、卡片、气泡全部跟随，无硬编码色 |
| M2 静态聊天 | MessageList + 用户气泡 + 裸助手正文 + AppBar | 双端截图与第 3.1 节一致 |
| M3 输入与流式 | Composer 磨砂 + 发送/停止 + SSE 追加 + 吸底 | 发送、停止、自动滚动、草稿恢复可用 |
| M4 推理与工具 | 思维链时间线 + 工具步骤 + sheen + 收起 | 展开 / 收起 300ms，步骤状态正确 |
| M5 浮层与操作 | 操作行、来源 chip / sheet、Toast、长按菜单、工具 sheet | 复制、重试、引用跳转、危险项二次确认 |
| M6 打磨 | 空态、错误态、触感、a11y、宽屏布局 | 第 8 节清单全绿 |

先把 M1–M3 做扎实：Composer、用户气泡、裸助手消息、思维链卡四个组件就能覆盖 80% 的观感。

---

## 8. 验收清单

**视觉**

- [ ] 页面是 `surface`，卡片是叠色，不是纯白常量
- [ ] 发丝线全部带 alpha，没有把 `outlineVariant` 直接当边框
- [ ] 圆角按层级取 12/14/16/20，按钮 8，胶囊全圆
- [ ] 用户气泡 8%（深 15%），助手正文无背景
- [ ] 深色模式逐项对照 `tokens.json`，不是简单反色

**交互**

- [ ] 全应用无 ripple；按压统一 200ms + 0.98 + 触感
- [ ] 生成中发送变停止；中止保留内容并出现「继续」
- [ ] 操作行在流式结束后才出现，220ms
- [ ] 长按 500ms 打开菜单，移动 >10px 取消
- [ ] Toast 最多 3 条，可上滑关闭，点击轻震动

**工程质量**

- [ ] 无硬编码颜色 / 圆角 / 时长（全部走 tokens 或 theme extension）
- [ ] 图标无自绘 SVG，尺寸与 stroke 统一
- [ ] 流式时列表不整页 rebuild，token 追加不丢滚动位置
- [ ] 深色、浅色、系统字号放大三态均无截断

---

## 9. 许可与边界

- Kelivo 采用 **AGPL-3.0**：不要复制其源码、自绘 SVG、文案与品牌资产。本手册与 `design/kelivo/` 只记录设计数值、公式与交互事实，属于独立撰写的规范。
- 图标使用 **Lucide（ISC）**，许可证见 [icons/LICENSE-lucide.txt](./icons/LICENSE-lucide.txt)。
- 模型厂商 logo、Kelivo 名称与图标归各自权利人；本项目 UI 中如需展示，换成自有素材或官方允许的资源。
- 未来 Web 端直接复用 [tokens.css](./tokens.css)（`data-palette` / `data-theme` + RGB 通道），磨砂与图标方案见 [DESIGN.md §10.2](./DESIGN.md)。

---

## 10. App 端待办（从小程序本轮优化同步过来）

小程序（`Harness-Bot-wx/`）是移动端联调与 UI 试验场，最终形态走 Flutter 单栈（不再加 SwiftUI 原生层）。下面三条分别是：必须同步的缺陷、只有 App 能做的能力、以及开工前要补的里程碑缺口。行号以当前 main 为准，动手前再核一次。

### 10.1 必须同步的缺陷修复（小程序已改，App 同构代码仍是旧行为）

| 问题 | App 现状 | 小程序改法 |
| --- | --- | --- |
| ~~一轮跑完就把工具轨迹**删掉**~~ **已修复（2026-11-06）** | `chat_reducer.dart` 已改为「封档不删除」：`UiMessage.toolClosed` + `ToolStatus.stopped`，`_findToolGroup` 只认未封档组，`idle`/`paused`/`error` 都调用 `_closeToolGroup`；`_completeTurn` 不再清空 `reasoning` | 与小程序 `reducer.ts` `closeToolGroup` / `completeTurn` 语义一致；新增回归测试见 `star_bot_app/test/chat_reducer_test.dart` |
| ~~中止后没有「继续」入口~~ **已修复** | 输入区上方已有 `_ResumeBar`（`chat_page.dart`），`continueRun` 由「继续任务」按钮触发 | 操作行仍只有长按菜单里的 复制 / 引用 / 收藏 / 朗读；「继续 / 复制代码」等四个操作行见 10.3 M5 |
| 乐观消息被服务端 seq 覆盖 id 后，按 id 定位的操作全部失效 | 同样的去重逻辑在 `applyUserMessage`，改增量下发后必现 | 换 id 时一并置脏（`reducer.ts:363`），让视图收到新 id |
| 切会话时旧加载结果不丢弃：慢会话的 `raw-events` 回来后，把上一个会话的消息泼进已经打开的新会话 | `openSession` 直接 await 后写 state，没有并发保护 | 加会话加载令牌：每次重置 `+1`，每个 await 之后校验令牌，只有当前令牌才允许落地；`finally` 同样按令牌收尾 |
| 打开历史会话只转圈，布局空白 | 只有 `chat_page.dart:699` 一处 shimmer，首屏与历史加载仍是转圈 | 不再弹全屏 loading，改为贴合真实布局的骨架屏（见 10.3），值已实测可直接抄 |

App 侧照搬**语义**，不要照搬代码；小程序的 `publishedRefs` / setData 路径 patch 是微信桥接层特有的，Flutter 不需要。

### 10.2 只有 App 能做的能力（微信限制，别在小程序里追）

- **常驻与真推送**：小程序只有一次性订阅消息，切后台约 5 秒网络即被杀。长任务跑完主动通知（FCM/APNs）、断网续传、开机自启的常驻 Agent 体验（Grok Bot / Gemini Spark 那一类）只能在 App 落地。
- **系统分享与导出**：单条回答或产物导出图片 / PDF 走系统分享面板；小程序只能 `wx.shareFileMessage`，且不能分享任意文本卡片。
- **本地库与秒开**：`drift` 已在 [pubspec.yaml:40](../../star_bot_app/pubspec.yaml#L40)，但 `lib/` 里 0 引用——会话缓存、事件重放、离线可读都还没接。接完才能谈冷启动秒开与弱网可看。
- **安全存储**：`flutter_secure_storage`（[pubspec.yaml:42](../../star_bot_app/pubspec.yaml#L42)）需真正接到 API token 与敏感会话上，配合生物识别解锁。
- **真虚拟列表 + 增量渲染**：小程序 WebView 没有回收型列表，只能靠路径 patch 减小 setData；App 用 `SliverList` + 稳定 key，流式时只重建尾巴，长会话不掉帧，也不必再受 1MB / 20 次每秒的桥接预算约束。参考实测：小程序每帧重渲染整段回答，成本是每条回答 O(n²)——1840 字约 1–2ms/帧，9200 字约 7–10ms/帧，因此节流停在 180ms 不再往下调；「稳定块 + 尾部活动块」的增量解析在小程序里仍是待办，App 可以直接按增量做，别重走整段重解析这条路。
- **字体**：`wx.loadFontFace` 只吃 https / Data URL 且首屏会闪；App 直接在 pubspec 声明 assets，可变字重随便用。
- **多窗格**：Artifacts 侧栏 + 分屏 + 侧边追问（Muse 的 artifacts + side chat）。小程序只能全屏 sheet，做不出并排。
- **键盘与快捷键**：桌面 / 平板 Enter 发送、Shift+Enter 换行、⌘K 会话搜索；小程序无键盘语义。

### 10.3 Kelivo 里程碑缺口

- **M1 调色板**：小程序只有固定深 / 浅两套；`tokens.json` 的 9 套调色板 × 明暗要在 App 按 [tokens.dart](./tokens.dart) 全量接入，这才是 M1 的验收信号。
- **M5 操作行**：长按菜单已有 复制 / 引用 / 收藏 / 朗读；仍缺 重新生成 / 编辑重发 / 分享单条 / 点赞反馈——这四项卡在接口，见 10.4。
- **骨架屏**：`skeletonizer` 已在 [pubspec.yaml:45](../../star_bot_app/pubspec.yaml#L45) 但 0 引用，现在只有 `chat_page.dart:699` 一处 flutter_animate shimmer。首屏与历史加载换成贴合真实布局的骨架（用户气泡 + 正文行），别用转圈。小程序本轮落地的形状（`chat.wxss` 的 `.sk-*`，rpx 按 2 倍换算近似 px）：4 行 = 用户气泡 / 正文块 / 细用户气泡 / 正文块；正文块是 3 条不同宽度的行（满宽 / 64% / 38%），行高 13px、圆角 4px、行间距 8px；用户气泡 46% 宽、33px 高、圆角 `13 13 4 13`；shimmer 为 100° 三段渐变、1.4s linear 循环，深色 `#1d1d21 → #27272c`，浅色 `#e2e2e6 → #f1f1f3`（第一版浅色用 `#ececee`，在 `#f4f4f5` 页面上几乎看不见，别再往浅走）。
- **内联重试条**：某轮中断或报错时挂在时间线末尾，不是 toast、不是全屏错误：`alert-circle` 图标 + 「这一轮没有跑完」+ 右侧「重试」胶囊，点击用该轮原始用户问题原样重发。已经有半截回答时不出现（交给操作行的「继续」），运行中也不出现。配色：深色底 `#1b1616` + `rgba(248,113,113,.26)` 描边，浅色底 `#fdf3f2` + `rgba(194,65,59,.22)`，胶囊文字用 danger 本色。
- **图标**：`lib/` 里 Material `Icons.*` 已基本清完（当前 2 处），其余走 `AppIcons`（Material Symbols）。第 4 节要求 Lucide（`lucide_icons_flutter`，24 视框 stroke 2）；小程序侧本轮用 Tabler（MIT）出图，两端按 [icons.md](./icons.md) 的语义名对齐，不要各叫各的。
- **渲染一致性**：小程序走自研引擎 + `render/scripts/parity.ts` 门禁，App 用 `gpt_markdown`（[pubspec.yaml:46](../../star_bot_app/pubspec.yaml#L46)）。三端（web / 小程序 / App）必须跑同一份 `render/fixtures/` 黄金语料，否则公式与代码块会在 App 上重现小程序已修掉的偏差。
- **门禁**：小程序已把 `npm run check`（tsc + WXML 绑定 / dataset 静态校验，[scripts/check-bindings.js](../../Harness-Bot-wx/scripts/check-bindings.js)）固化成一条命令。App 对应 `flutter analyze` + `flutter test`，建议同样加一条聚合脚本，别只靠手跑。

### 10.4 需要新增的后端接口（消息级操作行的前提）

| 接口 | 用途 | 要点 |
| --- | --- | --- |
| `POST /v1/sessions/{id}/messages/{seq}/regenerate` | 重新生成 | 事件流是 append-only，用「逻辑截断」标记末轮，不要物理删行，避免 seq 复用把已重连的客户端搞乱 |
| `PATCH /v1/sessions/{id}/messages/{seq}` | 编辑重发 | 编辑后产生新分支，原回答保留可回看 |
| `POST /v1/sessions/{id}/messages/{seq}/feedback` | 点赞 / 点踩 | 只写评价表，不动事件；带原因枚举比纯 thumbs 更有用 |
| `GET /v1/sessions/{id}/tree` | 分支树 | 需要 `parent_seq`；交互参考 SillyTavern 的 swipe、信息架构参考 LibreChat 的分支 |

存储继续用 SQLite（`app/storage.py:65`，WAL）。出现多个 API 进程抢写、需要集中备份与多租户权限、或事件量到千万级需要分区时，再迁 **PostgreSQL**（SQLAlchemy + Alembic），不迁 MySQL。

---

## 附录：文件索引

| 文件 | 用途 |
| --- | --- |
| [DESIGN.md](./DESIGN.md) | 完整规范（权威版） |
| [tokens.dart](./tokens.dart) | Flutter 常量：间距 / 圆角 / 时长 / 默认调色板 |
| [tokens.json](./tokens.json) | 9 × 2 调色板全角色 + 组件数值 |
| [tokens.css](./tokens.css) | Web 变量与调色板作用域 |
| [styleguide.html](./styleguide.html) | 可交互样式板 |
| [icons.md](./icons.md) | 240 条图标映射 |
| [icons/](./icons/) | 69 个 Lucide SVG + 许可证 |
| [icons-inline.css](./icons-inline.css) | 图标 data-URI（file:// 可用） |
| `img/` | 本手册插图（由样式板渲染） |
