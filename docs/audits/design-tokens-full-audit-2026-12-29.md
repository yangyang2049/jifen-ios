# iOS & watchOS Design Tokens 全量审计报告（2026-12-29）

## 1. 审计范围与总体结论

本次审计覆盖整个仓库的 **475 个 iOS Swift 源码文件**（`jifen/`）、**62 个 watchOS Swift 源码文件**（`jifenWatch Watch App/`）、**7 个 Asset Catalog `.colorset`**、**1 个内置 WebView 样式表**（`jifen/Resources/mahjong-room.html`），以及现有校验脚本 `scripts/theme_tokens.py` 与 `scripts/verify_setup_tokens.py`。

### 现有门禁现状
- `python3 scripts/theme_tokens.py audit`：**PASS**（`raw_padding: 402` vs 基线 477；`raw_hex_color: 286` vs 基线 332；`hardcoded_chrome: 7` vs 基线 9）。
- `python3 scripts/verify_setup_tokens.py`：**PASS**（24 个 Setup Swift 文件、21 处开关标题、11 处主确认按钮及麻将 WebView 表单全部通过）。

### 核心健康度结论
项目已经建立起较好的深浅色适配纪律（全仓仅剩 **1 个文件 2 处** 视图层 `colorScheme == .dark/.light` 分支，其余均由 `Theme.adaptive` / `Theme.tintedFill` 收口），但 Design Tokens 体系当前存在明显的两极分化：
1. **局部过度令牌化（Token Inflation）**：iOS 端共有 **501 个** 公开样式令牌（含 `Theme`、`Theme.Inset`、`SetupTokens`、`ScoreboardTokens`、`BilliardsTokens`、`SetupDialog*Metrics`、`ScoreboardConstants`），其中 **20 个零引用死令牌**、**196 个单次引用令牌（占比 39.1%）**；尤其是 `SetupTokens`（148 个，72 个仅用 1 次）与 `Theme.Inset`（38 个，将 1pt–88pt 几乎逐像素封装），偏离了「少量语义/刻度令牌」的初衷。
2. **广域硬编码未纳管**：现有棘轮脚本只监控了 `.padding(...)`、`Color(hex:)` 与两档 `Color.black.opacity(0.25/0.35)`，对 **Stack `spacing:`（1,481 处）**、**字号 `.system(size:)`（1,422 处）**、**圆角 `cornerRadius`（563 处，其中 276 处与现有 `Theme` 圆角完全同值）**、**系统色字面量（1,124 处）** 以及 **watchOS 全端（660 处硬编码）** 均无覆盖。

---

## 2. Design Tokens 资产盘点

### 2.1 iOS 端令牌分布（共 501 个）

| 命名空间 / 来源文件 | 令牌数 | 0 次引用 | 仅 1 次引用 | 定位评价 |
|---|---:|---:|---:|---|
| `SetupTokens` (`Core/Theme/SetupTokens.swift`) | 148 | 0 | 72 | **严重膨胀**（48.6% 仅用 1 次，大量单页尺寸常量） |
| `Theme` (`Core/Theme/Theme.swift`) | 121 | 15 | 18 | 核心层，存在大量历史鸿蒙别名与冗余常量 |
| `PairDoublesPalette` (`Core/Theme/BilliardsTokens.swift`) | 39 | 3 | 18 | 顶层独立命名空间，未归入 `Theme.*` |
| `Theme.Inset` (`Core/Theme/Insets.swift`) | 38 | 0 | 10 | **违背既定刻度原则**，把 1–88pt 全部包装成 token |
| `Theme.Football` (`Core/Theme/ScoreboardTokens.swift`) | 27 | 0 | 21 | 业务专色较多，77.8% 仅引用 1 次 |
| `Theme.NineBall` (`Core/Theme/BilliardsTokens.swift`) | 24 | 0 | 18 | 75.0% 仅引用 1 次，部分与 `Theme.Chrome` 重复 |
| `Theme.Chrome` (`Core/Theme/ScoreboardTokens.swift`) | 18 | 0 | 11 | 定位清晰，但仍有 7 处裸 `black.opacity(0.25/0.35)` 未迁 |
| `PoolRabbitPalette` (`Core/Theme/BilliardsTokens.swift`) | 13 | 0 | 3 | 顶层独立命名空间，未归入 `Theme.*` |
| `Theme.Basketball` (`Core/Theme/ScoreboardTokens.swift`) | 11 | 0 | 6 | 合理，可进一步与公共告警色对齐 |
| `Theme.Billiards` (`Core/Theme/BilliardsTokens.swift`) | 10 | 0 | 3 | 较紧凑 |
| `ScoreboardConstants` (`Features/Scoreboard/Shared/ScoreboardConstants.swift`) | 9 | 1 | 1 | 散落在 Features 目录下，且文件内部反含 2 处裸 hex |
| `Theme.CoScoring` (`Core/Theme/ScoreboardTokens.swift`) | 8 | 0 | 5 | 与 `Theme.syncStatus*` 语义重叠 |
| `Theme.Snooker` (`Core/Theme/BilliardsTokens.swift`) | 7 | 0 | 3 | 合理（斯诺克球色为强领域语义） |
| `SetupDialogFieldMetrics` (`CenteredSetupDialogContainer.swift`) | 7 | 0 | 0 | 复用率高，建议与 `SetupTokens` 归口 |
| `SetupDialogHeaderMetrics` (`CenteredSetupDialogContainer.swift`) | 6 | 0 | 0 | 复用率高，建议与 `SetupTokens` 归口 |
| `Theme.DisplayGrid` (`Core/Theme/Theme.swift`) | 4 | 1 | 2 | 较轻量，有 1 个死令牌 |
| `Theme.Profile` (`Core/Theme/ScoreboardTokens.swift`) | 4 | 0 | 4 | 全部为单次引用，挂在 `ScoreboardTokens.swift` 下归属不当 |
| `SetupDialogActionMetrics` (`CenteredSetupDialogContainer.swift`) | 4 | 0 | 0 | 复用率高 |
| `Theme.Archery` (`Core/Theme/ScoreboardTokens.swift`) | 3 | 0 | 1 | 合理 |
| **合计** | **501** | **20** | **196** | — |

### 2.2 watchOS 端令牌分布（共 84 个，`jifenWatch Watch App/WatchTheme.swift`）
包含 `WatchLayout`、`WatchScoreTypography`、`WatchTheme`、`WatchMetrics`、`WatchAnimations`、`WatchTiming`，其中 **11 个零引用死令牌**、**21 个单次引用令牌**。

### 2.3 高频核心令牌（iOS 非 Theme 目录引用 Top 15）
`Theme.textSecondary` (623) · `Theme.sm` (506) · `Theme.textPrimary` (345) · `Theme.padding` (283) · `Theme.primary` (256) · `Theme.spacing` (229) · `Theme.accentForeground` (203) · `Theme.xs` (198) · `Theme.textOnPrimary` (114) · `Theme.lg` (113) · `Theme.usesPadLayout` (113) · `Theme.dialogControlBackground` (96) · `Theme.md` (89) · `Theme.Inset.control` (77) · `Theme.fontBody2` (74)。

---

## 3. Design Tokens 合理性深度诊断

### 3.1 结构与设计规范冲突（高优先级）

1. **`Theme.Inset`（38 个令牌）与既有间距规范直接冲突**
   - `docs/audits/theme-offscale-padding-2026-12-20.md` 明确裁定：「基础刻度 4/8/12/16/24，不新增非刻度 token，也不强行把偏离值吸附到最近刻度」。
   - 但 `jifen/Core/Theme/Insets.swift` 引入了 **38 个中间刻度与避让常量**（从 1pt 到 88pt 几乎每个整数都有独立命名：`fine=1, tight=2, mini=3, compact=5, small=6, chip=7, row=9, control=10, badge=11, section=13, field=14, button=15, panelBottom=17, large=18, header=19, block=20, action=22, title=26, panel=28, wideControl=30, wide=32...`），其中 **10 个仅被引用 1 次**（如 `archeryHeader=80`, `compactFootballControls=47`, `footballAction=78`, `snookerAction=46`, `neutralBalls=36`），另有 **6 个仅被引用 2 次**。
   - 这种做法把「局部布局避让常量」提升为全局 Design Token，既破坏了刻度约束，又制造了「为了绕过 `raw_padding` 检查而给魔数套壳」的虚假合规。

2. **`SetupTokens` 过度令牌化（148 个令牌，72 个仅用 1 次）**
   - 为了满足 `scripts/verify_setup_tokens.py` 对所有数字字面量的零容忍正则，大量纯单页布局尺寸（如 `disclosureOffset = 8.4`, `ruleBlock = 76`, `rulesLimit = 592`, `rulesBase = 276`, `stepperWidth = 37`, `scoreStepWidth = 43`, `helpHeight = 206`, `rulesWidth = 284`, `extendedList = 420`）被塞进全局 `SetupTokens`。
   - 此外，`SetupTokens` 还与 `Theme.Inset` 形成了**二次套壳**（如 `SetupTokens.tight = Theme.Inset.tight`、`SetupTokens.small = Theme.Inset.small`、`SetupTokens.controlInset = Theme.Inset.control`）。

3. **命名语义歧义与命名空间分裂**
   - **尺寸/圆角命名冲突**：在 `Theme.swift` 中，`Theme.xs` (4)、`Theme.sm` (8)、`Theme.md` (16)、`Theme.lg` (24) 是 **Spacing（间距）**，而紧邻其后的 `Theme.xl` (22) 和 `Theme.xxl` (24) 却是 **Corner Radius（圆角）**。极易导致误用。
   - **同值多别名**：
     - `16pt` 间距同时有 `Theme.padding` (283次)、`Theme.md` (89次)、`Theme.cardPadding` 三套名字；
     - `12pt` 间距同时有 `Theme.spacing` (229次)、`Theme.sectionContentSpacing`、`Theme.gridSpacing`、`Theme.compactCardPadding`、`Theme.recordRowVerticalPadding`；
     - 主绿色同时有 `Theme.primary` (256次) 和 `Theme.accentColor` (47次)；
     - 卡片底色同时有 `Theme.appCardBackground`、`Theme.surface`、`Theme.homeCardDark`、`Theme.homeNeutralCardBackground`；
     - 弹窗底色同时有 `Theme.dialogSurfaceBackground` 和 `Theme.homeDialogBackground`。
   - **命名空间不统一**：`BilliardsTokens.swift` 中 `Theme.Billiards`、`Theme.Snooker`、`Theme.NineBall` 挂在 `Theme` 下，但同文件的 `PairDoublesPalette` 和 `PoolRabbitPalette` 却是顶层 `enum`。
   - **归属错位**：`Theme.Profile`（个人页徽标色）定义在 `ScoreboardTokens.swift` 中；`SetupDialogHeaderMetrics` / `SetupDialogFieldMetrics` / `SetupDialogActionMetrics` 定义在 `Features/Home/Components/CenteredSetupDialogContainer.swift` 而非 `Core/Theme/`。

4. **双源真理与跨端色值漂移**
   - **Asset Catalog vs Swift 代码分裂**：`GoldText`、`PositiveText`、`WarningText`、`DestructiveText` 放在 `Assets.xcassets`，而同级语义文本色 `accentForeground`、`helperText`、`infoText`、`moderationNoticeText`、`syncStatusConnected` 写在 `Theme.swift` 的 `Theme.adaptive(...)` 里。
   - **深色模式绿/红语义不统一**：
     - `PositiveText.colorset` 深色为 `#4CAF50`，`Theme.accentForeground` 深色为 `#30D158`，`Theme.syncStatusConnected` 深色为 `#4ADE80`——同一 App 深色模式下出现 3 种不同的「成功/正向绿」。
   - **iOS 与 watchOS 漂移**：
     - `jifenWatch Watch App/Assets.xcassets/AccentColor.colorset` 为 `#32D74B`，而 `WatchTheme.accent` 为 `#30D158`；
     - `WatchTheme.teamRed` (`0xE53935`) / `teamBlue` (`0x1E88E5`) 与 iOS `SetupTokens.teamRed` (`#C62828`) / `teamBlue` (`#007AFF`) 及 `PairDoublesPalette.red` (`#C62D32`) / `blue` (`#077BEB`) 互不一致；
     - iOS 用 `Color(hex: String)`，watchOS 用 `Color(hex: UInt32)`，无法共享核心调色板。

### 3.2 重复色值汇总（16 组 Hex 重复定义）

以下色值在多个令牌中重复硬编码，修改时容易遗漏：

| Hex | 重复定义的令牌 |
|---|---|
| `#FBBF24` | `Theme.DisplayGrid.winner`, `Theme.moderationNoticeText`(dark), `Theme.syncStatusPending`(dark), `Theme.syncDialogStatusPending` |
| `#B45309` | `Theme.moderationNoticeText`(light), `Theme.syncStatusPending`(light), `Theme.CoScoring.pendingReview`, `PairDoublesPalette.breakText` |
| `#30D158` | `Theme.accentColor`(dark), `Theme.homeSecondaryCardGreen`, `Theme.homeEditButtonGreen`, `Theme.Chrome.serving`, `Theme.NineBall.win` |
| `#FFE56D` | `Theme.Archery.nextArrow`, `PairDoublesPalette.highlight`, `PoolRabbitPalette.accent` |
| `#3A3A3C` | `Theme.scoreboardDialogControl`, `Theme.Profile.badgeText` |
| `#C7C7CC` | `Theme.helperText`(dark), `Theme.Chrome.secondary` |
| `#4ADE80` | `Theme.syncStatusConnected`(dark), `Theme.syncDialogStatusConnected` |
| `#F87171` | `Theme.syncStatusError`(dark), `Theme.syncDialogStatusError` |
| `#F97316` | `Theme.homePrimaryCardOrange`, `Theme.Football.penalties` |
| `#EF4444` | `Theme.toolWhistleRed`, `Theme.Basketball.expired` |
| `#C62828` | `SetupTokens.teamRed`, `Theme.Football.destructive` |
| `#34C759` | `Theme.Chrome.selection`, `Theme.Snooker.green` |
| `#FF3B30` | `Theme.Profile.whistle`, `Theme.Snooker.red` |
| `#FFD166` | `Theme.CoScoring.pending`, `Theme.Football.notice` |
| `#22C55E` | `Theme.CoScoring.syncEntry`, `Theme.Football.firstHalf` |
| `#F59E0B` | `Theme.Football.extraTime`, `PairDoublesPalette.breakFill` |

### 3.3 零引用死令牌清单（共 31 个，可直接清理）

- **iOS 端（20 个）**：
  - `Theme.swift` (16)：`Theme.DisplayGrid.mahjongSeal`、`Theme.homeButtonShadow`、`Theme.homeCardDark`、`Theme.homeCardLight`、`Theme.homeDividerLight`、`Theme.homeOverlayBorderLight`、`Theme.homeShadowLight`、`Theme.homeTextDisabledDark`、`Theme.homeTextDisabledLight`、`Theme.homeOverlayWhite`、`Theme.homeOverlayDark`、`Theme.homeCardTextSecondary`、`Theme.homeCardTextTertiary`、`Theme.homeBackgroundLight`、`Theme.toolRankingsIndigo`、`Theme.recordRowVerticalPadding`
  - `BilliardsTokens.swift` (3)：`PairDoublesPalette.solid`、`PairDoublesPalette.overlay`、`PairDoublesPalette.waiting`
  - `ScoreboardConstants.swift` (1)：`ScoreboardConstants.editButtonBottomPadding`
- **watchOS 端（11 个）**：
  - `WatchTheme.swift`：`WatchLayout.archeryMenuPadding`、`WatchLayout.archeryMenuButtonHeight`、`WatchLayout.archeryMenuIconSize`、`WatchTheme.warningOrange`、`WatchMetrics.pagePadding`、`WatchMetrics.navBarHeight`、`WatchMetrics.indicatorSpacing`、`WatchMetrics.activeIndicator`、`WatchMetrics.inactiveIndicator`、`WatchMetrics.cardRadius`、`WatchAnimations.swapChipFade`

---

## 4. 全量硬编码使用情况统计

### 4.1 全局汇总（排除 `Core/Theme/` 与 `WatchTheme.swift`）

| 硬编码维度 | iOS 端 (`jifen/`) | watchOS 端 (`jifenWatch Watch App/`) | 说明与已有令牌覆盖情况 |
|---|---:|---:|---|
| **Stack/Grid `spacing:` 字面量** | **1,481** | **155** | Top 值：0(366)、8(235)、10(165)、6(151)、12(144)、4(117)、16(51)；其中 4/8/12/16 合计 **547 处**可直接用 `Theme.xs/sm/spacing/md` |
| **字号 `.system(size:)` 字面量** | **1,422** | **130** | Top 值：14(252)、13(248)、12(201)、15(179)、16(136)、11(75)、17(68)、18(65)、20(52)、24(19)；其中 12/14/16/18/20/24 合计 **725 处**已有 `Theme.font*` 却未用 |
| **系统色字面量 (`Color.white/black/...` & `.foregroundStyle(.white/...)`)** | **1,124** | **174** | 含大量 `Color.white.opacity(0.14/0.12/0.08)`（62 处）和 `Color.black.opacity(0.5/0.8/0.30/0.45)` |
| **圆角 `cornerRadius` 字面量** | **563** | **40** | Top 值：**12(134)、16(81)**、8(73)、10(71)、**20(42)**、14(35)、**22(10)、24(9)**；其中 **276 处（49%）** 与现有 `Theme` 圆角完全同值 |
| **裸 `.padding(...)` 字面量** | **402** | **120** | iOS 中 **83 处** 在基础刻度（4/8/12/16/24）上未迁移，主要集中在 Scoreboard；Watch 中 **59 处** 在基础刻度上 |
| **裸 `Color(hex:)` / `UIColor(hex:)`** | **402** | **41** | 注：iOS 含 `HomeUtils.swift` 运动渐变预设 112 处（见 4.3 分类甄别）；真实 UI 散落硬编码约 **260+ 处** |
| **裸 `Color/UIColor(red:green:blue:)`** | **70** | **0** | 未被 `theme_tokens.py` 监控，存在漏网风险 |
| **硬编码 Chrome 遮罩 `black.opacity(0.25/0.35)`** | **7** | **0** | 已有 `Theme.Chrome.control` / `Theme.Chrome.badge`，可直接替换 |
| **视图层 `colorScheme == .dark/.light`** | **2** | **0** | 全仓仅剩 1 处（`GroupFormComponents.swift:139-140`），表现极佳 |

> 注：`theme_tokens.py` 报告 `raw_hex_color = 286`（仅匹配无 `#` 前缀的 `Color(hex: "XXXXXX")`），本次全量扫描补齐了带 `#` 前缀的 `Color(hex: "#XXXXXX")` 及 `UIColor(hex:)`，实际为 **402 处**——说明 `theme_tokens.py` 的正则 `Color\(\s*hex:\s*"[0-9A-Fa-f]{6,8}"\s*\)` **漏检了 116 处带 `#` 的十六进制色值**！

### 4.2 按模块分布（iOS Top 15）

| 模块 | 裸 Hex | 裸 Padding（含同刻度） | 裸 Spacing | 裸圆角 | 裸字号 | 系统色字面量 | `colorScheme` 分支 |
|---|---:|---:|---:|---:|---:|---:|---:|
| `Features/Scoreboard/Sports` | 96 | 66 (33) | 521 | 190 | 558 | 605 | 0 |
| `Features/Records` | 12 | 48 (0) | 188 | 47 | 179 | 14 | 0 |
| `Features/Display` | 16 | 18 (0) | 138 | 40 | 161 | 147 | 0 |
| `Features/Scoreboard/Shared` | 39 | 49 (32) | 116 | 58 | 91 | 104 | 0 |
| `Features/Home` | 134* | 20 (0) | 73 | 20 | 45 | 13 | 0 |
| `Features/Tools` | 65 | 34 (0) | 55 | 27 | 57 | 28 | 0 |
| `Features/Membership` | 0 | 27 (3) | 52 | 14 | 63 | 24 | 0 |
| `Features/Account` | 1 | 21 (0) | 41 | 27 | 57 | 25 | 0 |
| `Features/Groups` | 0 | 22 (0) | 45 | 59 | 3 | 7 | 2 |
| `Features/Feedback` | 6 | 20 (0) | 31 | 13 | 49 | 7 | 0 |
| `Features/Me` | 0 | 7 (0) | 36 | 13 | 51 | 8 | 0 |
| `Features/Timer` | 16 | 18 (0) | 19 | 7 | 28 | 37 | 0 |
| `Features/Scoreboard/MultiScore` | 0 | 5 (4) | 37 | 10 | 32 | 22 | 0 |
| `Features/Scoreboard/Cards` | 0 | 15 (7) | 29 | 4 | 15 | 21 | 0 |
| `Features/Scoreboard/UsageHintAnimation` | 14 | 8 (4) | 7 | 7 | 2 | 22 | 0 |

*\*注：`Features/Home` 的 134 处 Hex 中有 112 处来自 `HomeUtils.swift` 的 `GAME_GRADIENTS` 运动渐变预设表。*

### 4.3 重点硬编码热点文件与精准定位

#### A. 可立即消除的「低挂果实」（已有明确 Token 对应）
1. **7 处 `Color.black.opacity(0.25/0.35)` → `Theme.Chrome.control` / `Theme.Chrome.badge`**：
   - `jifen/Features/Records/ScoreboardRecordDetailPage.swift:92`
   - `jifen/Features/Scoreboard/Sports/Billiards/NineBallShotBoardView.swift:343`
   - `jifen/Features/Scoreboard/Sports/Boxing/BoxingScoreboardView.swift:289`
   - `jifen/Features/Timer/CubeTimerView.swift:225`
   - `jifen/Features/Timer/DualPlayerTimerView.swift:46, 325, 511`
2. **2 处 `colorScheme == .light` → `Theme.adaptive(...)`**：
   - `jifen/Features/Groups/GroupFormComponents.swift:139-140`
3. **`ScoreboardConstants.swift:69-71` 内部裸色**：
   - `Color(hex: "42EE9B")` 与 `Color(hex: "155E46")`（语音徽标），应迁入 `Theme.Chrome`。
4. **高频重复的品牌/语义裸 Hex（直接替换为现有 `Theme` 令牌）**：
   - `4CAF50` (13 处) → `Theme.primary` / `Theme.NineBall.confirmed`
   - `FF3B30` (12 处) → `Theme.Profile.whistle` / `Theme.Snooker.red` / 语义 destructive token
   - `22C55E` (7 处)、`30D158` (6 处)、`FF453A` (4 处) → 统一归入 `Theme` 语义色
5. **83 处同刻度裸 `.padding(4/8/12/16/24)`**：
   - 集中在 `ScoreboardStyleEditOverlay.swift` (17)、`NineBallShotBoardView.swift` (8)、`ThreePoolPopups.swift` (8)、`NineBallPenaltyPanelView.swift` (5)、`BadmintonOpeningCourtDialog.swift` (4)、`HintAnimationPlayerView.swift` (4)、`MembershipView.swift` (3)、`ThreePoolBoardView.swift` (3) 等，可用 `scripts/theme_tokens.py migrate` 配合人工核对快速清零。

#### B. 高密度硬编码业务文件（Top 12 真实 UI 热点，已排除 `HomeUtils.swift` 渐变预设表）
1. `jifen/Features/Scoreboard/Shared/ScoreboardStyleEditOverlay.swift`（hex=25, pad=23/同刻度17, spc=47, rad=17, font=39, sysCol=43）
2. `jifen/Features/Scoreboard/Sports/Billiards/NineBallShotBoardView.swift`（hex=21, pad=12/同刻度8, spc=32, rad=15, font=52, sysCol=36）
3. `jifen/Features/Scoreboard/Sports/Billiards/ThreePoolBoardView.swift`（hex=27, pad=5/同刻度3, font=13, sysCol=31）
4. `jifen/Features/Scoreboard/Sports/Billiards/NineBallPenaltyPanelView.swift`（hex=19, pad=8/同刻度5, spc=16, rad=5, font=20）
5. `jifen/Features/Scoreboard/Sports/Badminton/BadmintonOpeningCourtDialog.swift`（hex=20, pad=13/同刻度4, spc=16, rad=5, font=13）
6. `jifen/Features/Feedback/FeedbackViews.swift`（hex=6, pad=20, spc=31, rad=13, font=49）
7. `jifen/Features/Records/NineBallChaseRecordViews.swift`（hex=9, pad=11, spc=36, rad=3, font=57）
8. `jifen/Features/Scoreboard/Sports/Billiards/ThreePoolPopups.swift`（hex=3, pad=16/同刻度8, spc=24, rad=15, font=29）
9. `jifen/Features/Scoreboard/Sports/Billiards/ThreePoolPanels.swift`（spc=53, rad=14, font=64, sysCol=38）
10. `jifen/Features/Scoreboard/Sports/Billiards/PoolRabbitPanels.swift`（spc=39, rad=13, font=55, sysCol=43）
11. `jifen/Features/Tools/FullscreenBarrageView.swift`（hex=16，含弹幕预设调色板；pad=5, spc=11）
12. `jifen/Features/Timer/DualPlayerTimerView.swift`（hex=13, pad=4, font=12, sysCol=23, chrome=3）

#### C. watchOS 热点文件（Top 6）
1. `jifenWatch Watch App/Components/WatchScoreboardComponents.swift`（hex=8, pad=15, spc=8, rad=3, font=5, sysCol=20）
2. `jifenWatch Watch App/Scoreboard/WatchFootballScoreView.swift`（hex=7, pad=9, spc=8, rad=3, font=8, sysCol=15）
3. `jifenWatch Watch App/Scoreboard/WatchNineBallScoreView.swift`（hex=5, pad=9, spc=15, rad=5, font=5, sysCol=14）
4. `jifenWatch Watch App/Tools/WatchFlipCoinView.swift`（hex=10，硬币金属渐变色）
5. `jifenWatch Watch App/Views/WatchRecordDetailView.swift`（pad=4, spc=15, rad=6, font=22）
6. `jifenWatch Watch App/Views/WatchSportsSetupView.swift`（pad=11, spc=7, rad=3, font=12）

#### D. 合理保留的领域/数据调色板（无需强行令牌化）
- `jifen/Features/Home/HomeUtils.swift` 中的 `GAME_GRADIENTS`（112 处 Hex，属于 20+ 运动项目的品牌渐变配置表，建议从 `HomeUtils` 拆出独立 `SportPalette.swift` 并在脚本白名单中显式登记）。
- `jifen/Features/Tools/FullscreenBarrageView.swift` 与 `ScoreboardStyleEditOverlay.swift` 中供用户选择的自定义背景/文字色板。
- `jifen/Resources/mahjong-room.html` 中通过 `--setup-*` CSS 变量与原生桥接的样式（已通过 `verify_setup_tokens.py` 校验，但独立 LED/牌局区域仍有静态深浅色变量如 `--panel`/`--well`/`--accent: #17ad68`，可按需与 `Theme` 对齐）。

---

## 5. 分阶段优化与治理建议

### P0（1–2 天，零风险快速收益）
1. **清理 31 个死令牌**（iOS 20 个 + watchOS 11 个），减少心智负担。
2. **修复 `scripts/theme_tokens.py` 正则漏洞**：将 `HEX_COLOR_RE` 更新为匹配带 `#` 前缀的 `Color(hex: "#...")` 与 `UIColor(hex: ...)`，并将 `HomeUtils.swift` 渐变表等数据调色板加入显式白名单。
3. **收口 7 处 `hardcoded_chrome`、2 处 `GroupFormComponents.swift` 的 `colorScheme` 分支、以及 `ScoreboardConstants.swift` 内 2 处裸 Hex**，使 `hardcoded_chrome` 与视图层 `colorScheme` 分支均清零。
4. **修复 `WatchTheme` 与 `Assets.xcassets` 漂移**：将 watchOS `AccentColor.colorset` (`#32D74B`) 与 `WatchTheme.accent` (`#30D158`) 对齐，统一 `PositiveText.colorset` 深色绿。

### P1（1 周，架构纠偏与去冗余）
1. **重整 `Theme` 命名规范**：
   - 将圆角令牌收拢至 `Theme.Radius`（`sm=8, md=12, lg=16, dialog=20, xl=22, xxl=24`），废弃容易与间距混淆的顶层 `Theme.xl` / `Theme.xxl`；
   - 合并间距同值别名（统一保留 `Theme.xs/sm/spacing/md/lg`，淘汰 `Theme.padding` vs `Theme.md` 并存）；
   - 将 `PairDoublesPalette`、`PoolRabbitPalette` 归入 `Theme.PairDoubles`、`Theme.PoolRabbit`；将 `Theme.Profile` 从 `ScoreboardTokens.swift` 移出。
2. **瘦身 `Theme.Inset` 与 `SetupTokens`**：
   - 将仅使用 1–2 次的页面专属避让常量（如 `archeryHeader=80`、`compactFootballControls=47`、`rulesLimit=592`、`helpHeight=206`）降级回各自页面的 `private enum Layout`，避免全局 Token 污染；
   - 消除 `SetupTokens` 对 `Theme.Inset` 的二次套壳别名。
3. **收口 83 处同刻度裸 `.padding(4/8/12/16/24)`**（主要在 `Scoreboard` 模块），以及 **276 处与现有 `Theme` 同值的裸圆角**（12/16/20/22/24）。

### P2（持续治理，扩大棘轮覆盖面）
1. **扩展 `scripts/theme_tokens.py` 监控维度**：新增 `raw_radius`、`raw_font_size`、`raw_rgb_color` 与 `jifenWatch Watch App/` 目录的棘轮基线。
2. **建立 Typography 语义令牌层**：当前裸 `.system(size:)` 高达 1,422 处（其中 13pt 248 处、15pt 179 处、11pt 75 处均无对应 `Theme.font*`），建议补齐 `Theme.Typography` 语义层级（支持 Dynamic Type 或统一字阶），替代散落的字号字面量。
3. **建立半透明表面令牌**：`Color.white.opacity(0.14)` (24 处)、`0.12` (22 处)、`0.08` (16 处) 在深色计分牌中被高频复用，建议在 `Theme.Chrome` 下抽离 `surfaceSubtle` / `surfaceElevated` / `borderSubtle` 统一管理。
