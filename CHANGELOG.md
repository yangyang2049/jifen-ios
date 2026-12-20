# Changelog

## [Unreleased]

### Added
- **九球追分民间「让杆翻倍」（2026-12-20，对齐鸿蒙 `5fb2c54f`）**：民间追分 v2/v3 开启让杆后新增独立子开关（新建设置默认开，旧配置缺字段按关），接杆人同一连续访问直接获胜时由让杆人独付 2T（2 人普胜 4→8，4 人黄金九 12→24）；中途换手/犯规/更正击球人/他人获胜/换开球人/重置使挂起失效。覆盖设置、计分板角标/算式与「直接获胜 / 中途已换手」选择、逐杆面板、记录详情/流水/分享、草稿续赛与房间投影字段，旧记录与旧房间兼容；三语手写文案 + 44 语种 catalog 英文兜底。`JifenCore` 511 项测试全过（含新增 12 例）；同树模拟器构建与 8 张验收截图见隔离分支 `cd94f6ba`。同时恢复本地 `Packages/JifenCore` 目录（工程仍以本地 Swift Package 引用）。
- **手机足球记录支持进球分钟（2026-11-23，P1a）**：`LineScoreViewModel` 新增 `snapshotAnnotation(for:)` 钩子，`FootballViewModel` 在 `.pointWon` 时把比赛钟快照写成动作串第六段（`...|scores||football:<period>:<elapsed>`）；`ScoreboardRecordActionAdapter` 解析回 `footballPeriod/footballElapsedSeconds`，记录详情时间线与分享卡把进球时间渲染成 `53′ / 45+2′`（与安卓、鸿蒙同口径，换算逻辑落在 `ScoreCore.FootballGoalMinute`，手表端改为共用同一实现）。新增 `FootballClockAnnotation` 编解码与单测（`swift test` 301→7 项足球专项全过）。
- **手表足球手机联动（2026-11-23，P1b）**：`LinkCore` 新增 `LinkedFootballState` 与 `LinkedScoreboardSnapshot.football`（含 Codable 往返单测）；手机 `SportsSetupWatchSessionLauncher` 支持足球/五人制（11 人制带开表锚点、五人制停在开局态），`FootballScoreboardView` 接 `linkedWatchSessionId`：attach/apply/发布/接管/结束回传与「手表请求接管」确认；手表 `WatchFootballScoreView` 接 `linkedSessionId`，控制器时发布快照、跟随时锁定计分并在菜单给出「手表接管」，结束走 `publishMatchFinished`。顺带修掉 `SportsSetupDialogView` 里重复两遍的「在手表开始」代码块（会连发两次 Setup）。**未做双端 WCSession 端到端验证**（需要解锁的两台设备）。
- **手表记录同步状态与自动同步开关（2026-11-23，P2a）**：`WatchRecordManager` 记录每条记录的同步状态（pending/sent，持久化在 `watch_record_sync_states`），手机确认后由 `clearPendingWatchRecords` 标记已同步；记录详情新增同步卡片（已同步/等待同步/未同步 + 「同步到手机」手动重试）；设置页新增「自动同步记录」开关（默认开，关闭后仅手动同步）。
- **手表足球双击减分 / 计分页布局切换 / 菜单补时值（2026-11-23，P2b）**：单击加球延迟 260ms 等待双击窗口，同侧双击改为减 1 球（`football_goal_undo`），与鸿蒙/手机口径一致；长按菜单新增「上下/左右」布局切换（写偏好并即时生效）；「伤停补时」菜单项在已有补时时直接显示累计值（如 `伤停补时 +02:00`）。
- **手表新增毽子 / 壁球 / 桌上足球（2026-11-23，P3a）**：复用通用 rally 记分板接入三项：首页入口、Setup（毽子 3 局 21 分、壁球 5 局 11 分、桌上足球 3 局 5 分且不追分）、路由与续玩、记录与手机导入、3 个 `icon_3d_*` 图标（192px 2x）、简中/英文案；单测覆盖入口、默认规则与图标打包。
- **手表本地化扩展与工具（2026-11-23，P3b）**：新增 `zh-Hant` 手表语种（`scripts/localization/gen_watch_zh_hant.mjs`：共用键直接取手机 zh-Hant 的审校值 80 条，其余 313 条经 opencc cn→tw + `zh-Hant-terms.json` 术语替换生成；生成结果再过一遍 cn→tw 幂等检查，0 条仍可被转换，说明无简体残留）；手表包现在发布 `en` / `zh-Hans` / `zh-Hant`。新增 `scripts/localization/watch_coverage.py`（每语种可复用键数/覆盖率/缺失清单，`--missing ja` 可导出）与 `scripts/localization/export_watch_keys.py`（导出 `build/localization/watch-keys.json`：393 键、116 可复用、277 待翻、含占位符校验字段）。**其余 44 个语种未写入**：仓库策略（`scripts/localization/README.md`）不接受未经人工审校的机翻，277 个手表专属键需要翻译审校后再按上述脚本落库。**产品决定（2026-11-23）**：按流程等译文，当前只发布 `en` / `zh-Hans` / `zh-Hant`，其余 44 个语种继续英文兜底。
- **Apple Watch 新增足球 / 五人制足球（2026-11-23）**：手表首页在球拍类之后新增「足球」「五人制足球」两项，点进 setup 可设**半场时长**（5/10/15/20/25/30/45/60/90 分钟，默认 45 / 20，按项目各自持久化，默认值排在 chips 首位以免横滑才看见选中项），名称区标题为「队伍」，默认名为「主队 / 客队」。记分板口径对齐手机：点左/右半场各 +1 球（长按菜单撤销 / 重新开始 / 结束比赛），11 人制额外提供「伤停补时」（+1/+2/+5 分钟与「撤销最近一次补时」）；时钟直接复用 `FootballMatchClockSession`：上半场 → 下半场 →（常规时间打平可进加时）→ 加时下半场，11 人制自动走表、五人制可手动开始/暂停（与手机 `allowsManualPause` 一致）。版面按鸿蒙手表：双半场全屏铺满、顶部不放任何条，时钟在**底部**——11 人制是贴底胶囊（1H/2H/1T/2T 徽标 + 主计时 + 补时 `+mm:ss`，到点变琥珀 `#FFB340`，点胶囊进下一半场 / 赛后处理 / 结束比赛），五人制开局前不显示时间、只有一颗会呼吸的开始按钮，开局后换成底部全宽面板（徽标 + 20pt 时间 + 播/停，整条可点）。长按菜单第二行是动态项（下一半场 / 暂停继续 / 加时赛 / 伤停补时），补时为 172 宽卡片 + +15/+30/+60/+90 四颗圆钮与「撤销最近一次补时」；常规时间打平弹「进入加时赛 / 以平局结束」。结束后写 `WatchScoreboardRecord`（`gameType` = `football` / `football_5v5`，`projectConfiguration` 带 `scoreCoreGameType`、`footballHalfLengthSeconds`、`showMatchTime`，局分为 0 与手机「足球不展示局分」口径一致），手机导入沿用既有 `WatchStandaloneRecordIngestor.mapGameType`；未完成对局进续玩（新增 `WatchResumePayload.football`：双方比分 + 时钟快照 + 撤销栈 + 五人制 `kickedOff`），结束即清理，终局后 3 秒内撤销会同时删掉刚写入的记录并在再结束时按同一 id 覆写。进球动作同时写入 `footballPeriod` / `footballElapsedSeconds`（与安卓/鸿蒙 `ScoreAction` 同字段），手表记录详情把进球时间渲染成 `53′` / `45+2′`，并补齐 `football_goal` / `football_period_end` / `football_stoppage_add` / `football_clock_*` 的可读文案；手机端导入手表足球记录时不再落 0:0 局分（`team1SetScore` 置空），并把足球时钟字段透传到 `DetailedScoreAction`。手机端未开放足球联动（`SportsSetupWatchSessionLauncher` 仍走 `watchUnavailable`），手表侧只做本地计分。
- **五人制足球命名三端统一（2026-11-23）**：iOS 手机端 `game_football_5v5` 简中 / 繁中由「5×5 足球」改为「五人制足球」，英文由 `5x5 Football` 改为 `5×5 Football`（乘号 ×），其余 38 个语种里同键的 `5x5` 一并改为 `5×5`；与安卓 `game_type_football_5v5`（values-zh-rCN/zh-rTW「五人制足球」、values「5×5 Football」）、鸿蒙 `tab_football_5v5`（zh_CN/zh_HK/zh_Hant/zh_TW/zh_MO「五人制足球」、en_US/base「5×5 Football」）一致。`GameType.displayName` 与 `ScoreboardRecord` 的中文 fallback 同步改为「五人制足球」（`jifenUITests` 早已按「五人制足球」断言，此前靠 `value:` 兜底才过）。手表端英文同步为 `5×5 Football`。**口径说明**：鸿蒙手表英文用的是 `5-a-side football`，本端按手机口径统一为 `5×5 Football`；如需手表单独跟随鸿蒙措辞，只需改手表 `en.lproj` 一行。
- **手表项目图标改用手机端 3D 图标（2026-11-23）**：新增 `WatchCatalogIconAssets` / `WatchCatalogIcon`，与手机 `AppCatalogIconAssets.game` 同一套 `icon_3d_*` 命名与共图规则（足球与五人制足球同图、篮球三态同图、乒乓球与匹克球各自独立），把手机 `Assets.xcassets` 的 14 个 `icon_3d_*` imageset 拷入手表资源（每个只保留一张 192px 图作为手表 2x 资源，比原来的 128px 少一次重采样）；首页项目行、记录列表、记录详情、续玩条（按 `WatchResumePayload.gameType` 解析）与工具页（抛硬币 / 随机数字 / 十秒挑战 / 计数器）统一渲染 3D 图，显式 `.interpolation(.high)` + `.antialiased(true)`，尺寸由 26/30pt 收小到 **20/22pt**（与鸿蒙手表 28vp 同比例区间），并修掉记录列表「图片 24/28 被 20/24 外框裁切」的双尺寸问题；缺图时回落 `WatchGameType.icon` 的 emoji。手表文案新增 22 个键（`game_football`、`game_football_5v5`、`watch_setup_half_length`、`watch_setup_teams` 及 `football_*`），简中 / 英文各一份，命名与手机统一为「五人制足球 / 5×5 Football」（见下条命名统一）。
- 验证：`xcodebuild -project jifen.xcodeproj -scheme 'jifenWatch Watch App' -destination 'platform=watchOS Simulator,name=Apple Watch Series 12 (42mm)' build` → BUILD SUCCEEDED；手表单测新增 11 项（首页/Setup 入口、默认半场与持久化、payload 映射、时钟周期规则、续玩路由与 Codable 往返、命名、图标映射、**每个入口的 3D 图都在包内**）全通过；模拟器截图确认首页置顶图标与手机同图（40px 渲染、像素级匹配 `icon_3d_football`，MAE 2.20）、足球/五人制记分板横竖版（首行 y=0 起即红/蓝，无黑色顶条；11 人制胶囊 y≈355–415px、五人制面板 y≈350–438px；竖排下半场比分上抬后与底部控件留 19–22px）、setup 时长 chips、补时卡片、菜单与结束弹层，并用一次性脚本跑通「3 球 + 补时 + 结束」，记录落库为 `football 2:1`、动作含 `football_goal` ×3 / `football_stoppage_add` / `game_end`、续玩已清理。**未做真机回归**。遗留（与本轮无关）：`testNineBallFoulAwardsOpponentForTwoPlayersAndDeductsForGroups` 与 `testSpecializedProjectorsKeepMissFoulAndParticipantIdentity` 两项手表旧单测仍失败——`NineBallChaseState.initial` 默认 `ruleVersion` 已为 2，而用例仍走 v1 的 `.chaseEvent`，被 reducer 以「Rule v2 requires a transfer event」拒绝。
- **升级（Shengji）改「打A」规则（2026-11-18，与安卓 `b5c1133e` 对齐）**：此前「任一方级牌升到 A 即终局」。现按安卓 `ShengjiTierReducer.advanceTier` 口径：级牌未到 A 时按步长前进并**封顶到 A**（`index == cap`），此时只是**开始打 A，不结束**；任一方在 A 阶段再赢一局升到 `cap + 1` 才算「过A」结束。改动：`ShengjiTierReducer` 新增 `advanceTier`，终局判定与 `adjust` 的完成条件由 `>= cap` 放宽为 `> cap`，`adminCorrect` 允许把级牌改到 `cap + 1`（原来被夹到 `cap`，无法录入过A）；`ShengjiScoreboardView.level(_:)` 对 `index > cap` 返回「过A」，`applyEdit` 接受编辑框里填「过A」（映射为 `cap + 1`），记分板、分享文案、投屏 `shengjiRedRank` / `shengjiBlueRank` 均走同一函数。文案：新增 `shengji_pass_a`，47 个语种全部补齐（中文「过A / 過A」，英文 `Pass A`，其余语种沿用本语种掼蛋过A 文案去占位符的写法）；`LocalizationIntegrityTests` 的键集合 / 占位符一致性校验通过。恢复路径无需迁移：iOS 过A 由 `ShengjiTierState` 的 `index == cap + 1` 表达，已随 `stateSnapshot` 落库。
- 验证：`swift test`（`Packages/JifenCore`）**288 项全通过**，含新增 `shengjiReachingAStageDoesNotFinishUntilPassed`；`xcodebuild -sdk iphonesimulator -destination "generic/platform=iOS Simulator" -scheme jifen build` → `BUILD SUCCEEDED`；`xcodebuild test -only-testing:jifenTests/LocalizationIntegrityTests` **38 项 0 失败**。**未做真机回归**。
- **本轮三端统一的其余条目在 iOS 的落地（2026-11-17）**：① Setup 名称行序号块由「50% 主题绿 + 主文色」改为**实心绿 + 白字**（浅色 #4CAF50、深色 #2E7D32，与安卓 PrimaryDark 同值；原写法白字只有约 1.6:1）；②「新比赛」弹层标题 `dialog_new_game_title` 简中/繁中改为「选择项目 / 選擇項目」（英文仍 Select Game），与安卓、鸿蒙同版本一致；③九球 Setup 的分值/局数被清空或越界时「开始」置灰，此前无任何说明——现在按钮上方显示红字（复用已有键 `score_custom_adjust_invalid_value`，不新增 47 语种文案）；④`SystemHelpButton` 问号的点击热区由 28pt 扩到 44pt（`contentShape` 外扩，不改布局占位），与安卓 48dp / 鸿蒙 44vp 同口径。
- 经核对**不适用**于 iOS 的本轮条目：Material `Switch` 统一（iOS 无该组件）、鸿蒙 DesignTokens 字号/行高与圆角统一（iOS 无该 token 体系）、台球活动详情首屏骨架（iOS 已是 `ProgressView` 分支，不会闪 1970）、投屏空位/席位号字色容错（iOS 直接读 `gridStyle`，没有面板色解析）。验证：`xcodebuild … build` → BUILD SUCCEEDED。
- **多人计分分页改为固定 5 列 / 3 列（2026-11-17，三端统一）**：平板 / 大窗口（可用短边 ≥ 600）不再按 160×180 最小格自适应挑行列（曾最多 8 列），统一为**横屏 5 列 × 3 行（15/页）、竖屏 3 列 × 3 行（9/页）**，与安卓 `multiScorePageLayout` 和投屏 / 接收端同一套 5 和 3；手机仍是横屏 5×2（10/页）、竖屏 3×3（9/页）。删除 `largeWindowGrid` 与 `minCellWidth` / `minCellHeight`。验证：`xcodebuild … -destination 'generic/platform=iOS Simulator' build` → BUILD SUCCEEDED。
- **UNO 与多人计分的计分板样式拆开（2026-11-17，三端统一口径）**：`PreferencesManager` 新增 `unoScoreboardStyle`，读写 `unoScoreboardStyleMode` / `unoScoreboardSolidColor`，与 `multiScoreboardStyle` 完全镜像（非法值回落彩色 + ink，默认 `.default`，重置本地数据时一并清理）；`MultiScoreSetupDialogView` 拆出 UNO 自己的 `unoBoardStyle`（初值取 UNO 偏好），同一个 `boardStyleRow` 与 `MultiScoreboardStylePicker` 在 `.multiScore` / `.uno` 下各绑自己的 binding，确认时按 `layoutMode` 分别写回；`MultiScoreboardView.gridStyle` 改为多人计分读 multi、UNO 读 UNO、其它项目保持 `.default`，底色 / 分页空位 / 纯色描边与投屏 `displayStyle` 同步使用这份样式；`MultiScoreboardStyle.backgroundHex` 删除 electronic / retro 黑底分支并去掉不再使用的 `theme` 参数，彩色只按 12 色调色板取色，`foregroundHex` 的对比度逻辑不变。开发阶段无已发布老用户，不做数据迁移，新键默认彩色 + ink；未新增任何本地化键（复用 `multi_score_style*` / `multi_score_color_*`）。验证：`xcodebuild -project jifen.xcodeproj -scheme jifen -configuration Debug -destination 'generic/platform=iOS Simulator' build` → `BUILD SUCCEEDED`；`jifenTests/MultiScoreSetupControlsTests` 全部通过（含新增「UNO 样式与多人计分互不影响」与「彩色不受主题影响」两项断言）。
- **台球小组「开始计分 / 补记赛果」改为一步式配置页（2026-11-14，对齐安卓 3.4.3 `8366294c`）**：删除「先选玩法」的 `.sheet` 弹层与 `BilliardsSheet.variant` 状态，概览底栏两个按钮直接进配置页。配置页顶部一排 4 个玩法组 chip（九球 `nine_ball` 前端合并值 / 黑八追局 / 斯诺克 / 普通台球，可横滑），进页按本机上次在该小组开过的玩法预选、无记录落九球；九球的「民间追分 / 比赛积分」改为页内分段（`GroupBilliardsFamily`），不再作为两个独立玩法项；提交前经 `GroupBilliardsGroup.backend(family:)` 还原成后端变体。排版对齐记分板 setup：除「规则设置」外不出现任何小标题，某个玩法没有的项整块不渲染（非九球不出规则族分段、非九球民间不出人数分段、普通台球整块规则设置不出现），规则设置是唯一带标题的一块且折叠时只露一行摘要。参赛成员两人为 A / B 两列（席位 A1 / B1），三 / 四人为纵向序号座位行，下方永远是一排可换行的组内成员胶囊（点座位选中、点成员入座、再点已在场的人移出），空位只留加号图标与占位文案，不再有「我 / 队员」标签。补记与开赛共用同一页，补记只多出逐人成绩、民间追分的 ± 与「净积分合计」（不为 0 时主按钮禁用）、比赛积分「已完成局数」、非民间 / 普通台球「提前结束」与比赛时间；底部吸底主操作只有一个（编排=保存 / 冻结续打=继续计分 / 开赛=开始计分 / 补记=保存并提交成绩），未选齐席位时禁用并显示「选择第 N 位参赛者」。冻结场次（活动场次 / 待上传修复 / 作废更正）保持只读：chip 与席位不可改、规则只给摘要、无展开箭头与「调整」入口。同批修正：编排场次复用入口页时标题改为「编排场次」（不再落到「录入赛果」）；作废 / 取消活动 / 放弃本场改用自绘 `BilliardsPromptDialog`，失败信息显示在弹窗内部而不是被弹窗盖住的页面 banner；开赛保持「先关闭配置页再进入计分板」；灰卡片内次级控件（次按钮 / 徽章 / 席位块 / 输入位）浅色改白底 + 1px 描边、深色沿用既有层次。新增 `GroupBilliardsGroup` / `GroupBilliardsFamily` 与 `GroupBilliardsRules.defaults(for:family:count:)` / `converting(to:count:)`，未新增任何本地化键（九球复用 `schedule_billiards_nine_ball`、规则族复用 `nine_ball_folk`/`nine_ball_tournament`、编排标题复用 `group_edit_lineup`，其余走 `GameType.displayName` 或英文 fallback 重载）。验证：`xcodebuild … -sdk iphonesimulator … build` → `BUILD SUCCEEDED`；`jifenTests/GroupBilliardsTests` 14 项全通过（新增玩法组换算与切族后规则合法性两项）。详见 `docs/groups/billiards-group-port-2026-11-13.md` 的「2026-11-14 更新」段。
- **台球小组内页按安卓定稿重做（2026-11-13）**：概览改为「小组信息卡（图标 / 组名 / 组号复制 / 邀请 / 二维码 + 已确认场次 / 成员 / 待确认三格统计，0 显示「—」）+ 未完成比赛（放弃需二次确认，放弃时 POST `games/{id}/abandon`、清本机队列与开赛绑定并移除可恢复会话）+ 待上传分段（按账号 + 小组过滤，按 `RULES_REVIEW_REQUIRED`/`INVALID_RESULT`/`INVALID_RULES` 分流「补记成绩」与「仅重试」，可移出队列）+ 最新赛果 1 条 + 即将开始活动」，删除原本的 `billiards_group_intro` 说明句；活动页改为「进行中 · 报名中 / 历史活动」两段 + 活动卡（状态 chip、时间地点、默认规则摘要、报名 X/Y、场次数）与同页场次编排（返回列表、报名 / 取消报名二选一、添加场次、编辑 / 移除第 N 场、结束活动、取消活动带原因，结束 / 取消前先 GET lineup 取最新 revision）；战绩页改为玩法 chips + 规则桶 chips（用响应里的 `bucket` 回显）+ 待确认 + 排行（民间追分用净积分榜，其余玩法用胜场榜，胜率不足 5 场显示「场次不足」）+ 记录，三者全空只留一个空态。新增 `BilliardsEntryRequest`/`GroupBilliardsEntryView`：点「开始计分 / 补记赛果」先弹玩法层（5 个玩法 + 取消 / 下一步），确认后导航到独立页面选参赛成员、人数、规则并填分，活动场次、编排、修复、作废后更正直接进页面不弹玩法层。`GroupBilliardsRanking` 补 `bucket`，`GroupBilliardsRank` 补 `averagePoints`/`draws`；`GroupErrorMessage` 补 `SESSION_FROZEN`/`ACTIVITY_NOT_COMPLETE`/`RESULT_VOIDED` 映射；未新增任何本地化键，缺文案一律复用已复核 `billiards_group_*`/`group_*` 键或走英文 fallback 参数。验证：`xcodebuild … -sdk iphonesimulator … build` → `BUILD SUCCEEDED`；`jifenTests/GroupBilliardsTests` 12 项、`jifenTests/GroupPortParityTests` 115 项、`jifenUITests/GroupBilliardsUITests` 2 项通过（顺带修好该 UI 测试里与既有文案 / iOS 26+ 返回键暴露方式不符的旧断言）。
- **扫码页相机权限补救（2026-11-12）**：首次进入时按需触发系统授权。支持相机扫码的设备在用户拒绝授权后显示「去设置」，返回时重新读取权限。设备不支持或权限受系统限制时，直接提示从相册选图。
- **扫码文案统一**：扫码页标题由「扫描二维码」改为「扫码」（繁体「掃碼」，英文 `Scan QR code`），首页扫码入口标签与网页登录码提示同步改为「请到首页扫码」。
- **扫码入口统一（2026-11-12）**：首页扫码与加入小组共用 `QRScanSheet`；网页登录码在扫码页内校验，手机登录过期弹出带说明的 `AccountLoginSheet`，登录成功回到扫码屏重扫，网页码过期提示去网页刷新并原位重试；校验通过后显示目标设备并等待明确允许/拒绝。扫到小组码经 `GroupInvitation.fromScan` 进入加入页先看小组预览，邀请链接仍保留「已在群聊直接进群」；小组入口扫到网页登录码在原页提示「这是网页登录码，请到首页扫码」。新增 `GroupInvitationLink.usesInvitationLinkEntry` 与该判断的单测；模拟器构建与 `LocalizationIntegrityTests`／`GroupPreviewDecodingTests`／`GroupContractTests` 共 70 项测试通过。
- **3.4.1（84）安卓领先功能移植**：多人计分放开 3～50 人（自定义人数输入 + 10/20/30/40/50 锚定浮层 + 批量填写姓名，旧偏好与姓名草稿兼容）、多人计分分页（竖屏 9 / 横屏 10 / 大窗口按空间择页，底部圆点与箭头，末页同尺寸空位，全局席位编号，菜单新增「找人」搜索跳页）、投屏分页（本地大屏 15 人/屏、5×2 与 5×3，跨设备接收端横 15 / 竖 9 自行翻页且页码不进 wire 协议）、匹克球目标分放开 1～99、预约开赛透传篮球规则集/每节时长/加时时长（旧预约兼容）。详见 `docs/2026-10-30-ios-3.4.1-android-parity.md`。
- **多人板文案改安卓口径**：比分清零 / 结算记分 / 结束记分，UNO 保持原共用文案；`scoreboard_usage_hint_multi_scoreboard` 同步改为分页口径（三套语言）。

### Changed
- **设计令牌守门与同值迁移（2026-12-20，内部）**：新增 `scripts/theme_tokens.py`（`audit` / `baseline` / `migrate` / `undo`）与 `scripts/theme_token_baseline.json`，基线棘轮禁止新增裸 padding、Theme 外裸 `Color(hex:)` 与写死 chrome 黑底；首批将 Core/Components、Home、Records、Feedback、Membership、Account 共 36 个文件 180 处等值 padding（4/8/16/24）替换为 `Theme.xs` / `Theme.sm` / `Theme.padding` / `Theme.lg`，裸 padding 1075→895，视觉零变化；第二批覆盖 Tools / Timer / Me / Groups / Display / Onboarding / Scan / Schedule / Activity / Identity / Core/CloudSync 共 35 个文件 128 处，裸 padding 895→767；第三轮补齐 `12 → Theme.spacing` 39 个文件 90 处，裸 padding 767→677，基线刷新为 677/420/11。其余偏离刻度的 6/10/14/18/20 等 513 处按 `docs/audits/theme-offscale-padding-2026-12-20.md` 逐项判定为光学校正或布局常量保留，不新增非刻度 token；`theme_tokens.py` 新增 `report` 子命令输出字面量直方图与逐行清单。
- **篮球时长仅限赛前设置**：按用户确认的规则，移除误加的计分板内“修改时长”入口、弹窗和专用修改方法；赛前/预约的每节与加时时长配置保留，正常暂停、重置时钟及历史配置兼容保留。
- **多人计分手势（本端有意差异）**：分页时保留格内上滑加 1 / 下滑减 1，翻页只用水平滑动与底部圆点箭头；分页模式关闭整页左滑撤销（撤销改由菜单提供），3～9 人单页保留原左滑撤销。安卓 3.4 分页模式是关闭格内滑动的，本端按用户要求保留。
- **多人结果区滚动**：`GameOverDialog` 多人结果超过可视上限时内部滚动，50 人不再撑破弹窗（竖屏同样生效）。
- **本地化键集补齐**：其余 44 个已提升语言以英文源文案临时回填本轮与上一轮共 32 个键，运行时行为与此前 `value:` 兜底一致，正式翻译仍待既有审校流程。

### Fixed
- **计分板 chrome 圆钮在浅色/白底主题下几乎不可见（2026-12-20）**：Rally / Basketball / ShotTraining / NineBallChase / Doudizhu / MultiScoreboard / Tennis 的返回、菜单、编辑、加号、确认等圆形按钮原先写死 `Color.black.opacity(0.25/0.35)`，在 `wrb` 白底主题下对比度极低；现统一改用 `appearance.palette.chrome`（白底主题为 `black 0.72`）。其余 11 处同值写法均为遮罩、徽标、阴影、信号底色等非 chrome 用途，保持不变。iPhone SE2 真机 `wrb` 主题截图验证通过。
- **足球终场后比赛钟继续走（2026-11-23）**：`FootballViewModel.endGame()` 现在会 `clockSession.pause()`，记分板的 1 秒 tick 在 `gameFinished` 后直接返回。此前终场只弹窗+存盘，比赛钟仍在 `checkClockExpiry()` 里刷新，导致随后（切后台/退出）保存的记录 `elapsedSeconds` 比终场时刻更长、`duration` 也随墙钟继续增长。与鸿蒙 `FootballScoreViewModel` 的 `gameFinished` 门控一致。
- **多人计分的折叠/大窗安全区**：按扣除顶部安全区的可用高度选择网格，并让首行与后续行共享相同的内容高度，避免竖向内屏首行比分被压至不可读字号；Duo 原生复现、分页/字号及真实开合回归通过。
- **3.4.1 发版前检查**：修复 10 人 UNO 被多人分页误影响而拆页、无法左滑撤销的问题；修复编辑/复制篮球预约时选择“项目默认”仍恢复旧锁定计时配置的问题；投屏席位号随文字配色适应浅色背景。同步更新多人 50 人与匹克球自定义目标分的旧回归断言。
- **人数浮层与固定开关**：去除 popover 内额外实色背景，常用人数在所有语言下仅显示 10/20/30/40/50；多人“自定义加减分”固定在取消 / 开始按钮上方，长姓名列表滚动时始终可见。SE 2 完整 UI 回归确认名单滚动而开关位置保持不变。
- **多人姓名区样式与间距**：批量输入框去除系统内层底色；“玩家姓名”左对齐并与“自定义加减分”统一字号、字重和颜色，右侧“批量填写”改为无背景入口，人数自定义入口仅保留铅笔。计分板姓名与大分数改为上下分区并预留底部控件净空。SE 2 模拟器浅色、深色交互回归通过；最终 9 人/50 人 UI 及分页单测共 10 项通过。
- **SE 2 人数浮层**：常用人数改用系统锚定 popover，修复遮挡姓名入口与五个按钮宽度溢出，保留独立辅助功能标识。SE 2 真机 56 项定向测试通过；真机 UI Runner 启用超时后，SE 2 模拟器三组交互与布局切换回归通过，见 `docs/verification/se2-regression-2026-10-30/README.md`。
- **3.4.1 审计收尾**：多人分页字号计算扣除底部净空，修复批量扩容提示参数与数字输入，补齐玩家姓名行标题、篮球预约规则/时长编辑及空草稿回退、重置时钟目标时长和篮球偏好清理；预约/记录共用时长摘要。补回五个新增 iOS 测试类的 target 接线，93 项定向回归与 JifenCore 287 项通过。本地投屏已有订阅，经生产根视图只改分页锚点的渲染测试确认会刷新；未做真机投屏验收。

### Removed
- **再次移除 Apple Watch 工程接线（3.4.1 只发手机端）**：Apple 工单 102950865484 至 2026-10-30 仍未回信（见 `docs/verification/watch-transfer-2026-10-27/README.md`）；回退 `project.pbxproj` 的手表 target / Embed Watch Content 与 `Package.swift` 的 `.watchOS`，删除恢复出来的手表源码与单测。删除前已打包备份到 `~/Library/Developer/jifen-ios-release-artifacts/2026-10-27-watch-restore-3.4-83/watch-restored-source-2026-10-30.tar.gz`（sha256 `a9b89b9e…6e73f`）。构建已确认不再嵌入 Watch。

### Fixed
- **全屏弹幕播放中编辑面板可滚动**：`FullscreenBarrageView` 运行态编辑面板（输入框 + 滚动/静态 + 字号/速度 + 两组颜色 + 收起按钮）改为复用 `AdaptiveSetupDialogScrollView`，高度上限取显示区高度的 60%，超出后面板内上下滚动，面板背景与圆角仍按内容收口。此前面板在 iPhone 小屏与 iPad 分屏 / Stage Manager 小窗键盘弹起时，底部控件会被裁掉——与鸿蒙 3.2 `FullscreenBarrage` 两处 Scroll 收口同一目的。
- **iOS 本地化专项修复与校验升级**：以 Android、鸿蒙 2.9 术语为参考，补齐 iPhone/iPad 端 48 个、Apple Watch 端 36 个静态本地化键，清理篮球、斗地主、菜单、记录详情、通知与 Watch 记录动作中的用户可见硬编码；统一“选择比赛 / Select Game”“积分榜 / Standings”“确认 / Confirm”“搜索队伍或比赛 / Search team or game”、追分及“跳棋 / Checkers”术语，并兼容历史系统默认“新积分表”在英文环境下的显示。新增中英文资源键、重复键、占位符、静态/动态键族、英文中文泄漏和关键 UI 原始键名检查。
- **iPad Setup 手表入口**：Apple Watch 仅与 iPhone 配对，iPad 上的运动与追分 Setup 对话框不再显示「在手表开始」按钮，只保留本机「开始游戏」；行为与鸿蒙端仅手机开放手表联动的设备判断一致。
- **手表联动中断通知（P1-2）**：手表被系统中断（来电/通知/Siri）进入后台时，通过 `scenePhase` 监听自动向手机发送 `watchBackgrounded` 消息。手机端收到后在 follower 菜单中显示「⚠️ 手表已进入后台，建议接管计分」提示，用户可直接点击「接管计分」。手表恢复操作（发送新快照）或手机接管成功后自动清除提示。新增 LinkMessageKind.watchBackgrounded、WatchLinkService.notifyBackgrounded()、PhoneWatchLinkService.watchBackgrounded 属性、linked_watch_backgrounded 本地化。
- **设置弹窗常用名称空状态说明**：CommonNameSelectorDialog 在无常用名称时增加说明文案，引导用户在「设置」-「数据」-「常用名称管理」中添加队伍或选手名称；新增 common_names_empty_hint 中英文本地化（对齐鸿蒙常用名称选择器体验）。
- **射箭/简单计分/多人计分英文显示**：主应用英文本地化新增 `project_archery` = "Archery"；Types.displayName 中射箭、简单计分、多人计分的 NSLocalizedString 回退值改为英文（"Archery"、"Simple Score"、"Multi-Score"），ArcheryScoreboardView 导航标题回退值改为 "Archery"，英文环境下显示英文名称。
- **计时 Tab「其他」分组顺序**：改为 魔方、正计时、暂停（GameCatalog.timerOtherItems）。
- **简易计分名称统一为「简单计分」**：zh-Hans 本地化 `game_simple_score` 及 Types.displayName 回退值、相关注释与占位页注释均改为「简单计分」，与 qa/SimulationStubs 等一致。
- **计分 Tab 跳转**：射箭、匹克球、斗地主、掼蛋、简易计分（及拳击、台球、多人计分）从计分 Tab 进入后返回时未清除 `selectedSport`，导致导航状态错乱。上述计分板增加可选 `onNavigationBack`，ScoreboardTab 的 `getScoreboardView` 传入 `onBack`，返回时先执行回调再 `dismiss()`，保证 `selectedSport = nil` 与栈一致。
- **OrientationLock UIKit 警告**：`requestGeometryUpdate` 失败时的 fallback 不再调用 `UIDevice.current.setValue(_, forKey: "orientation")` 与 `attemptRotationToDeviceOrientation()`（系统不支持），仅重置 `isPortraitUpdateInFlight`，依赖 `supportedInterfaceOrientations` 更新后由系统处理旋转，消除 "Setting UIDevice.orientation is not supported" 控制台报错。

### Removed
- **移除 Apple Watch 应用与手机侧联动**：删除 Watch App、Watch 测试目标、WatchConnectivity/WatchLink 手机侧服务、手表入口与专用共享模块；保留历史记录中 `syncFrom == watch` 的只读兼容以及清空本地数据时对旧偏好键的清理，不再启动任何手表通信。
- **篮球 24 秒/12 秒进攻计时器**：移除独立的篮球进攻计时器（BasketballCountdownView）及其在计时 Tab 的入口、GameCatalog 枚举 case、本地化文案（timer_basketball_24s/12s）和相关测试。篮球计分板内嵌的 shot clock 不受影响。与鸿蒙、安卓三端同步删除。
- **Watch 隐私协议与退出流程**：移除 Watch 端独立隐私协议页与「退出」逻辑（原抄自鸿蒙，Apple 未强制要求）。删除 WatchPrivacyAgreementView、WatchAppExit 及 WatchPreferences.privacyAccepted；Watch 启动后直接进入 WatchTabView。
- **新比赛弹窗中移除秒表**：GameCatalog.newGameDialogGameTypes 过滤掉 .stopwatch，新比赛弹窗不再展示秒表；秒表仍在计时 Tab 与工具中使用。
- **新比赛对话框计分/计时双 Tab（对齐鸿蒙）**：NewGameDialogView 顶部增加分段选择「计分」「计时」；计分 Tab 展示全部计分项目（scoreboardGameTypes），计时 Tab 展示可选计时项目（不含秒表）；沿用 scoreboard_title、tab_timer 本地化。
- **新比赛与快速开始设置网格与样式统一**：HomeUtils 新增 GameTypeGridLayout（spacing Theme.md、minItemWidth 110、动态列数），新比赛与快速开始编辑两处共用 columns(containerWidth) 与 spacing；新比赛项改为使用 SportOptionView（与快速开始一致的正方形格、自适应图标/文字），两处内部处理与视觉统一。
- **新比赛用 dialog 呈现（对齐快速开始设置）**：新比赛不再使用可拖拽的 medium/large 多档位 bottom sheet，改为与快速开始设置一致的 .presentationDetents([.large]) + .presentationDragIndicator(.visible)，以整页 dialog 形式展示。
- **自定义主卡片对话框移除秒表**：QuickStartEditView 使用 editDialogSports（availableSports 过滤 .stopwatch），主卡片可选列表中不再出现秒表项。
- **设置弹窗最近记录**：SportsSetupDialogView 中移除「最近记录」区块（横向滚动的最近对局卡片及「点击快速使用」提示）；移除相关状态、loadRecentRecords/loadFromRecord/formatTime/formatSetsInfo/buildRecentGameCard 及 ScoreboardRecordManager 依赖；HomeModels 中移除仅用于该功能的 RecentGameDisplay 结构体。

### Added
- **会员页权益补第 6 项「专业投屏体验」**：`MembershipView.membershipBenefits` 由 5 项增至 6 项，沿用各项专属 SF Symbol（新增 `play.tv`，非统一对勾），三套语言包同步补 `vip_feature_cast`（en "Professional Casting" / zh-Hans「专业投屏体验」/ zh-Hant「專業投屏體驗」），键集合仍完全一致（各 1440 键）。与鸿蒙 `VipPage` 的六项 `FeatureItem(title, icon)` 及安卓 `ic_vip_cast` 同批对齐。
- **所有计分项目均需先走 setup（至少输入名字）**：HomeTab 与 ScoreboardTab 的 sportsWithSetup 扩展为全部计分项目（乒/网/羽/足/篮/排 + 射箭/拳击/台球/匹克球/掼蛋/斗地主/简易计分/多人计分/计数器）。SportsSetupDialogView 的 getTitle 支持上述项目（无单独 key 时用 gameType.displayName +「设置」）。各计分板（Archery/Boxing/Billiards/Pickleball/Guandan/Doudizhu/SimpleScoreboard/MultiScoreboard）增加 initialSetup、onSetupConsumed，在 onAppear 中应用队名/选手名并调用 onSetupConsumed；HomeTab 与 ScoreboardTab 的 getScoreboardView 对上述项目统一传入 initialSetup 与 onSetupConsumed，从设置弹窗确认后进入计分板时名称生效。
- **计分板常用名称与设置弹窗（对齐鸿蒙）**：SportsSetupDialogView 支持「常用名称」选择：队伍名称输入框右侧 Chevron 打开 CommonNameSelectorDialog，从 CommonNamesManager 的常用队名列表中选择并填入。从「新比赛」或首页快速开始主卡/副卡点击乒乓球/网球/羽毛球/足球/篮球/排球时，先弹出 SportsSetupDialogView 设置队名与选项，确认后再进入计分板；新比赛弹窗关闭后延迟 0.35s 再弹出设置弹窗以避免 sheet 冲突。计分板六项支持 initialSetup/onSetupConsumed，在 onAppear 中应用队名与局数/抢七/换边等配置。新增 common_names_title、common_names_empty 本地化。
- **双人计时器设置弹窗**：围棋/象棋/国际象棋在计时 Tab（或从首页新比赛跳转）点击后先弹出 DualTimerSetupView 选择主时间（5/10/15/30/60 分钟），确认后进入 DualPlayerTimerView。新增 dual_timer_main_time 本地化。
- **Watch 工具：计数器**：工具 Tab 新增「计数器」（WatchCounterView）。点击屏幕 +1、底部「重置」按钮二次确认清零；移除底部「计数器」副标题，保留导航栏标题。Watch 本地化 game_counter、press_again_to_reset。

### Changed
- **三位数球类比分自适应**：乒乓球、羽毛球和匹克球的单双打主分达到三位数及以上时，在当前用户字号倍率基础上自动缩小至 75%，两位数保持原字号，并继续使用现有宽高约束防止极端分数溢出。
- **网球单双打计分板布局**：单打使用等高的顶部名称区和底部占位区保持主分垂直居中；存在局分/盘分时降低网球主分默认字号，并为中线发球指示保留随窗口缩放的净空，双打同步采用相同的字号与中线间距规则。
- **主页面卡片背景统一**：以计分/计时 Tab 的 Grid item 深色视觉层级为标准，首页与 Resume Game Bar、计分/计时 Grid、记录列表及详情、我的与手表联动、球局预约、常用数据管理、工具列表及积分榜/AA/随机分组/硬币/秒表/口哨等页面卡片统一使用不透明的自适应卡片色（深色 `#202022`、浅色白色）；移除页面卡片对 `.ultraThinMaterial` 的依赖，避免 iPad Stage Manager 小窗口下背景撞色或变黑。Setup/Dialog、输入区、分段控件及计分板弹层继续保留各自语义层级。
- **全屏弹幕顶部控制按钮安全区**：正在显示弹幕时，返回、旋转与编辑按钮按当前横竖屏安全区避让，并额外保留 6pt 小间距；横屏同时避开左右侧安全区，iPad 窗口内旋转时同步映射对应边缘，避免按钮贴近状态栏、刘海或屏幕边缘。
- **Setup/Dialog 深色背景层级**：统一弹层表面色在浅色模式保持系统白色、深色模式改用 `secondarySystemBackground`，避免 Setup Dialog 与纯黑页面背景融在一起；同步作用于新比赛、筛选及复用该主题色的其他 Dialog/Sheet。
- **Resume Game Bar 深色模式阴影**：深色模式下移除悬浮比赛条的外发光阴影，依靠卡片背景与页面自然分层；浅色模式继续保留黑色阴影。
- **设置弹窗默认名称统一（对齐鸿蒙）**：按项目类型区分选手/单方与队伍。主队/客队：篮球。红队/蓝队：足球、排球、掼蛋、简易计分、计数器等。红方/蓝方：射箭、拳击、乒乓球、羽毛球、网球、台球、匹克球。HomeTab 与 ScoreboardTab 的 defaultTeamNames(for:) 改为 switch 分支；主应用本地化已有 watch_team_red、watch_team_blue。拳击计分板回合结束弹窗空名称回退由 red_team/blue_team 改为 watch_team_red/watch_team_blue。
- **乒/羽/网双打自动填入**：切换到双打时，若两侧名称均不含 "/"，则自动填入 红A、红B、蓝A、蓝B；若含 "/" 则仍按 "/" 拆分为两人。新增本地化 doubles_red_a、doubles_red_b、doubles_blue_a、doubles_blue_b。
- **设置弹窗名称区域（对齐鸿蒙）**：名称区域改为左右对半、中间「vs」隔开的样式，移除「选手名称」「队伍名称」「主队名称」「客队名称」等标题。单打/非双打为一行 [左名] vs [右名]；双打为左半两格、vs、右半两格。
- **斗地主计分板名称与分数字号**：玩家名称由 16pt 改为 32pt（参考羽毛球 TeamSection），分数由 min(w,h)*0.22 改为 max(72, min(w,h)*0.38)，并加 .monospacedDigit()、名称 .minimumScaleFactor(0.7)。
- **计分 Tab 切换项目栈与旋转**：从当前计分板（如掼蛋）通过设置弹窗进入另一项目时，先清空导航栈再 push 新计分板，避免上一计分板留在底层并继续影响横屏锁定。
- **魔方计时提示对话框**：双手准备提示弹窗的「确定」按钮扩大点击区域（minWidth 200、minHeight 52）、加 .contentShape(Rectangle()) 与 .buttonStyle(.plain)，提升点击响应。
- **魔方计时关闭提示后无响应**：TwoFingerSwipeDownDetector 原全屏透明 UIView 拦截所有触摸。改为仅覆盖顶部 120pt（时间区），手掌区与底部按钮不再被遮挡，可正常点击；双指下滑截图仍在顶部区域有效。
- **魔方计时移除双指下滑截图**：删除 TwoFingerSwipeDownDetector 及相关 overlay，截图仅通过底部相机按钮触发。
- **Watch 小屏适配（42mm 及以下）**：屏幕宽度 ≤ 180pt 时视为窄屏（38/40/41/42mm，44mm 及以上为 184+）。各 Tab（计分、工具、记录、设置）左右边距由 12 改为 6，列表行与设置行左右内边距由 16 改为 10。射箭计分：加分面板按钮 44→34、字号与间距缩小、外边距 20→12；菜单 overlay 内边距与按钮高度、图标缩小；暂停/结束 overlay 内边距与按钮宽高缩小。新增 WatchLayout（WatchTheme.swift）集中小屏常量。
- **Watch 射箭加分面板取消按钮**：取消由文字「取消」改为与暂停菜单一致的图标按钮（xmark.circle.fill），并缩小与分数网格的上间距，避免按钮过靠下。
- **Watch 射箭加分面板纵向居中**：与紧凑屏无关，所有尺寸下面板均上下左右对称 padding（.padding(panelPadding)），内容在 overlay 内纵向居中，移除仅紧凑屏的底部收口。
- **Watch 手表端文字取消统一为 x 图标**：计分板「决胜局换边」overlay 的关闭由文字「取消」改为 xmark.circle.fill 图标，与射箭加分面板、暂停菜单一致；系统 alert/confirmationDialog 的取消仍为系统文案。
- **Watch 记录列表第一行显示不全（含 44mm）**：新增 isNarrowForContent（宽度 ≤ 184pt），记录行在窄屏下使用更小左右内边距（10）、图标（20pt）、图标与文字间距（8）；标题增加 .minimumScaleFactor(0.72)，空间不足时自动缩小以尽量完整显示「红方 0 - 1 蓝方」。窄屏下首行 16→14、第二行 12→10 以协调，两行间距 1→5 避免都变小时挤在一起。
- **秒表支持中途计时（分段）**：工具内秒表增加「分段」按钮，运行中或暂停时可记录当前时刻为一条分段；列表展示序号、本段时长、总时长，主显示精确到百分之一秒（00:00.00），刷新间隔 10ms。重置时清空分段记录。新增 stopwatch_total、stopwatch_lap、stopwatch_lap_list_title、stopwatch_lap_no、stopwatch_lap_segment、stopwatch_lap_total 本地化。
- **休息倒计时弹窗**：RestCountdownOverlay 标题改为由调用方传入（羽毛球局间显示「第N局结束」、局中显示「第N局 · 局中间隙」）；右上角小按钮改为「撤销」、底部主按钮改为「继续」。新增 rest_title_set_end、rest_title_mid_game 本地化。
- **计分项目图标统一**：GameType.icon 中简易计分、多人计分改为与计分 Tab（GameCatalog.scoreboardItems）一致：简易计分 🔢、多人计分 👥；新比赛、设置弹窗、最近记录、记录详情等使用 gameType.icon 处与计分 Tab 图标统一。
- **计分板数字等宽与外挂字体**：比分/局分/盘分加 .monospacedDigit()；FontRegistrar 注释说明 iOS 外挂字体（UIAppFonts + fontFamily 传 PostScript 名可对齐鸿蒙数字体）。
- **工具页横屏**：ToolSectionView 标题与网格、网格行/列间距由 12 改为 Theme.md（16pt），两行工具卡片不再挤在一起。
- **首页工具区横屏**：ProToolsSectionView 宽屏网格按可用宽度动态列数 6～8（columnCount：单格约 84pt+spacing），当前常见宽度多为 7 列，避免过疏；行/列间距 Theme.md。
- **首页横屏两栏对齐**：宽屏下「快速开始」与「最近记录」改为同一行绘制（高度 44pt + 下边距），两栏标题顶部对齐；QuickStartGridView 增加 showSectionTitle，宽屏时仅渲染网格，标题由 HomeTab 统一排布。
- **计分板名字**：TeamSection 名字区上边距与字号按设备区分：手机 nameTopPadding 28、nameFontSize 32；平板 36/44，双打名字平板 28。名字不再贴顶、平板上更大易读。
- **计分板大分/局分字号**：大分数在平板上 1.5×、上限 200pt；局分/盘分在平板 80pt、手机 48pt，更充分利用大屏空间。
- **魔方计时**：操作提示改为进入页面时一次性 dialog（双手准备 / 松开开始 + 确定），不再常驻盖住手掌图案；底部退出/拍照/重置按钮对齐计分板，使用 ScoreboardConstants、.ignoresSafeArea(edges: [.bottom, .leading, .trailing]) 贴边。
- **放弃未完成比赛弹窗**：确定按钮由「确认」改为「放弃」，避免语义模糊；新增 unfinished_discard_button 本地化（放弃 / Discard）。
- **比赛详情页内容限制宽度**：ScoreboardRecordDetailPage 内 ScrollView 内容区增加 maxWidth: 600 并居中，宽屏下内容不铺满整屏（参考鸿蒙/项目内 AACalculatorView）。
- **我的球局页面限制内容宽度**：SchedulePage 列表及顶部状态选择器、底部「预约新球局」按钮均限制最大宽度 600pt 并居中，宽屏下与比赛详情页一致。
- **预约新球局时长**：时长行改为左侧显示「时长」、右侧分钟数包裹在 [−] 与 [+] 按钮中（步长 15，30～360 分钟），替代原 Stepper；−/+ 与中间「90分钟」保留间距（HStack spacing: Theme.sm），按钮图标改为白色。
- **射箭计分板层级**：通过梳理 ZStack 层级实现「箭头只比左右半区高一层、按钮和菜单在最上层」。ScoreboardTemplate 使用 contentOverlayProvider: ((Bool) -> AnyView)?，传入 isEditMode，在编辑/底部按钮与 MenuDialog 之间渲染；射箭将发球箭头与左右半区点击层通过 provider 注入。
- **射箭编辑模式不触发加分面板**：射箭与羽毛球等共用同一模板，仅计分逻辑单独处理。TemplateConfig 的 contentOverlayProvider 传入 isEditMode；ArcheryMiddleLayer 在 isEditMode 为 true 时不显示箭头与左右半区点击层，编辑模式仅走模板的编辑能力，不再误触加分面板。
- **自定义主卡片项图标与文字自适应**：SportOptionView 用 GeometryReader 按单元格尺寸计算图标与文字大小（图标 24～56pt、文字 11～18pt 随格子缩放），大屏/平板下每项图标和文字自动变大。
- **常用名称过滤预制名称**：CommonNamesManager 增加预制名称集合（红队/蓝队、主队/客队、选手1/2、红方/蓝方、左队/右队及英文对应），recordUsage 不写入、addName/addNamesBatch 不接纳，与鸿蒙一致。
- **编辑模式下隐藏发球指示器**：TemplateConfig 增加 onEditModeChange 回调，模板在 isEditMode 变化时通知父视图；羽毛球/乒乓球/网球/排球计分板在编辑模式下不再显示 serve indicator（第 N 局发球方三角）。
- **射箭编辑模式局分 ± 生效**：ScoreViewModelProtocol 增加 adjustSets(isLeft:delta:)，默认空实现。模板 onSetsAdjust 内对 ArcheryViewModel 做显式 as? 转换后调用 adjustSets，避免协议默认实现被误派发导致局分不变；其余类型仍走 config.viewModel.adjustSets。
- **编辑模式局分 ± 统一派发**：模板新增 applySetsAdjust，对 Archery/PingPong/Badminton/Tennis/Pickleball/Boxing 等实现 adjustSets 的 ViewModel 均做显式 as? 后调用，修复乒乓球、羽毛球等编辑模式下局分改不动的问题（与射箭同因：协议默认实现被误派发）。
- **对话框标题行统一**：所有带标题 + X 关闭按钮的对话框改为「标题整体居中、X 在右侧」：使用 ZStack 居中标题，HStack { Spacer(); Button(X) } 叠在右侧。涉及 MenuDialog（操作）、射箭加分面板、棋类计时设置（DualTimerSetupView）、拳击回合结束弹窗（BoxingRoundDialog）。
- **首页宽屏两栏布局**：参考鸿蒙 HomeTab.ets，当屏幕宽度 ≥ 768pt 时采用两栏布局：左侧为快速开始、我的球局、工具区（约 2/3 宽），右侧为最近记录（约 1/3 宽，最小 240pt）；窄屏保持单列自上而下。
- **射箭计分板**：移除底部「记箭」按钮，改为点击左侧红方区域或右侧蓝方区域直接弹出对应侧的加分面板（记箭选分），点击哪侧即为该侧记一箭。
- **预约新球局提醒与鸿蒙对齐**：参考鸿蒙 CreateBookingPage.ets：默认提醒改为「2 小时 + 15 分钟」；预约时间早于某档位时该档位不可选并灰显；修改日期/时间时自动去掉已不可选的提醒；提醒区增加「?」按钮，弹窗展示 schedule_reminder_help_title / schedule_reminder_help_message 说明；新增中英文 schedule_reminder_help_title、schedule_reminder_help_message 本地化。提醒选项改为一行 chip 样式（2小时前/30分钟前/15分钟前 三枚可多选芯片），节省空间。
- **骰子/AA 计算器背景与工具统一**：DiceToolView、AACalculatorView 背景改为 Theme.backgroundColor（#1a1a1a），与秒表/口哨/抛硬币等工具一致；dice.html 的 body 背景由 #000000 改为 #1a1a1a，加载失败时的 fallback HTML 同步为 #1a1a1a。
- **设置里「删除全部记录」改为「清除数据」**：SettingsView 数据区入口及确认弹窗标题/按钮改用 clear_data 文案（中文「清除数据」、英文「Clear data」）；记录 Tab 仍使用「删除全部记录」/「Clear All Records」。
- **多人计分多出最后一格显示 🤡**：MultiScoreboardView 网格在玩家数不足整行时，多出的最后一格显示 🤡 emoji，其余多出格为浅色占位。
- **计分项目无论从首页还是计分 Tab 打开均先展示 setup**：首页「新比赛」选择计分后一律先弹出设置弹窗（移除按 sportsWithSetup 分支直接进入计分板的逻辑）；首页快速开始主卡/副卡点击计分项目时一律在首页弹出 setup，确认后再进入计分板（不再跳转计分 Tab 再进）。计分 Tab 内点击任意计分卡片或由首页带 selectedGame 跳转时，均先弹出 setup，确认后再进入对应计分板。
- **计分/计时 Tab 卡片背景**：计分 Tab 与计时 Tab 的网格项背景由 `Theme.homeCardDark` 改为 `.ultraThinMaterial`，与首页工具区一致，提升与页面背景的对比度。
- **计分/计时 Tab 项上下内边距**：计分 Tab 的 SportCardView、计时 Tab 的网格项内容使用 `.padding(.vertical, Theme.md)`（16pt），卡片内纵向留白加大，避免过紧。
- **工具页面网格**：工具列表（ToolsListPageView）内 ToolSectionView 的 LazyVGrid 由每行 2 列改为每行 3 列，至少 3 个 item 一行。
- **记录 Tab 条目纵向内边距**：记录页计分/计时条目的行内容（scoreboardRowContent、timerRowContent）由 `.padding(.vertical, Theme.sm)` 改为 `.padding(.vertical, Theme.md)`（16pt），纵向留白加大。
- **首页最近记录条目纵向内边距**：RecentRecordsSectionView 内计时/计分条目的行内容由 `.padding(.vertical, Theme.sm)` 改为 `.padding(.vertical, Theme.md)`（16pt），与记录 Tab 一致。
- **所有 Tab 隐藏滚动条**：首页、记录、计分、计时、我五个 Tab 的主 ScrollView 增加 `showsIndicators: false`，不再显示滚动条。
- **记录 Tab 搜索栏与分类 Tab 对比度**：搜索栏背景改为 `.ultraThinMaterial` 并加 `Theme.homeOverlayBorder` 描边，图标改为更高对比度；全部/计分/计时芯片未选态背景改为 `Theme.surface`、文字改为 `Theme.textPrimary`，并加描边与略增纵向 padding，选中态保持 accent 色并加字重，整体更突出。
- **计分/计时 Tab 首 section 上边距**：计分 Tab 与计时 Tab 内容区 `.padding(.top)` 由 `Theme.sm` 改为 `Theme.md`（16pt），第一个 section 上方留白增加。
- **计分 Tab 分区标题**：第一分区「体育」改为「运动」（scoreboard_sports 中文文案与 fallback）。
- **比赛详情菜单按钮样式**：ScoreboardRecordDetailPage 右上角菜单按钮改为与记录 Tab 一致，仅使用 `Image(systemName: "ellipsis.circle")`，去掉圆形 material 背景与自定义字体/颜色。
- **删除记录流程**：比赛详情页删除记录时先显示 loading（「正在删除记录...」），删除成功后显示「已删除」toast，约 1 秒后自动退出当前页并刷新记录列表；新增 record_deleted 本地化。
- **暂停/超时页导航栏**：退出按钮由右上角改为左上角（.topBarLeading），文案由 watch_exit（主应用未定义故显示 key）改为使用 exit 本地化（退出/Exit）；右侧不再放置按钮；主应用新增 exit 本地化。
- **首页工具区 item 放大**：ProToolsSectionView 内 ToolItemView 图标 24→32、容器 56×56→64×64、文案 fontCaption→fontBody2、单格宽度 72→84、横向滚动区高度 80→100。
- **计时页退出按钮统一在左侧**：魔方、篮球 24/12 秒、双人计时（围棋/象棋/国际象棋）与暂停/超时一致，退出按钮改为左上角（.topBarLeading），文案统一为 exit 本地化（退出/Exit）；双人计时并交换左右：左侧退出、右侧开始/暂停/继续，游戏结束 overlay 内按钮文案改为 exit。
- **篮球/魔方/暂停/双人计时返回为图标**：BasketballCountdownView、CubeTimerView、TimeoutCountdownView、DualPlayerTimerView 左上角退出按钮由文字「退出」改为 chevron.left 图标，与计分子页一致。
- **骰子工具进入提示**：进入骰子页时底部显示 toast「点击屏幕摇骰子」/「Tap to roll dice」（tap_to_roll），约 2 秒后自动消失。
- **工具中「计时器」改为「秒表」**：首页工具区与工具页内该入口标题改为「秒表」/「Stopwatch」（tool_stopwatch）；StopwatchView 导航标题同步为秒表；布局调整：时间字号 64、Spacer 撑满、按钮 minWidth+padding 与 Theme.surface 背景，保存成功改为底部 ToastView 提示。
- **秒表不进入记录、无保存按钮**：StopwatchView 移除「保存」按钮及保存到记录的逻辑（不再写入 TimerRecordsViewModel）；记录 Tab 与「全部记录」页（RecentActivityPage）展示计时记录时过滤掉 gameType == .stopwatch，秒表不再出现在记录中。
- **时间工具改名为全屏时间**：tool_time、time_tool_title 中文改为「全屏时间」、英文改为「Fullscreen Time」，首页工具区、工具页与 DateTimeToolView 导航标题同步。
- **计时 Tab 分组**：计时页改为「棋类」（围棋、象棋、国际象棋）与「其他」（通用计时、篮球 24/12 秒、魔方、暂停/超时）两组展示；新增 timer_section_board_games、timer_section_other 本地化。
- **计时 Tab 里秒表改为正计时（对齐鸿蒙）**：计时 Tab「其他」中第一项由「秒表」改为「正计时」，使用新视图 CountUpTimerView（从 0 开始正计时，开始/暂停/重置，左上角 chevron 返回）；工具里的秒表仍为 StopwatchView，两者区分。新增 timer_count_up 本地化（正计时 / Count Up）。
- **Quick Start 可选项**：快速开始编辑页（主卡/副卡）中移除「计时器」「计数器」「跳棋」，availableSports 过滤掉 .stopwatch、.counter、.checkers。
- **简易计分修复（对齐鸿蒙）**：SimpleScoreboardView 在 init 中统一创建 SimpleScoreboardController 并以 BaseScoreViewModel(controller:) 注入，保证从首帧起 viewModel 与 controller 绑定，首次点击即可记录并支持撤销；移除依赖 onAppear 再赋 controller 的逻辑。
- **多人计分（对齐鸿蒙）**：MultiScoreboardView 左上角增加「退出」按钮（与计分/计时页一致），菜单内退出文案由 watch_exit 改为 exit 本地化；默认玩家名改为使用 multi_score_player_default 本地化（「玩家 1」～「玩家 4」）；保存记录时标题使用 game_multi_scoreboard 本地化；菜单按钮改为 ellipsis.circle 与 Theme.textPrimary 风格统一。
- **首页工具 section 箭头颜色**：工具区标题右侧「>」由 Theme.accentColor（绿色）改为 Theme.textSecondary，与设置等列表的 chevron 一致。
- **计分板设置改为底部 sheet、羽毛球支持单双打**：SportsSetupDialogView 改为以 bottom sheet 呈现（.presentationDetents([.medium, .large])、.presentationDragIndicator(.visible)），不再整屏占满。羽毛球设置增加「单双打」选项：单打时两栏为「选手1」「选手2」，双打时为「主队名称」「客队名称」；SportsSetupResult 新增 isSingles，确认时写入。新增本地化 player1_name、player2_name、singles、doubles、badminton_singles_doubles。
- **计分 Tab 六项运动统一走 setup bindsheet（对齐鸿蒙）**：乒乓球、网球、羽毛球、足球、篮球、排球在计分 Tab 点击时先弹出 SportsSetupDialogView 的 bottom sheet（.presentationDetents + .presentationDragIndicator），确认后再进入对应计分板并传入 setup 结果；计分 Tab 内用 getScoreboardView(for:setupResult:onSetupConsumed:onBack:) 统一构建六项视图并传入 initialSetup，与首页入口规则一致。
- **计分/计时 Setup 弹窗不再空白（对齐鸿蒙）**：计分板设置弹窗与棋类计时设置弹窗改为基于 item 的 sheet，保证有内容时再呈现。HomeTab 使用 ScoreboardSetupItem (Identifiable) 与 .sheet(item: $pendingScoreboardSetupItem)，Quick Start / 新比赛 选运动后直接设 item 即弹出设置；TimerTab 使用 .sheet(item: $pendingDualTimerDest) 呈现围棋/象棋/国际象棋主时间设置，移除 showDualTimerSetup。DualTimerSetupView 改为与 SportsSetupDialogView 一致的卡片样式（遮罩 + 340pt 宽卡片、标题行、主时间选项、取消/开始游戏按钮）。新增本地化 team_home、team_away、team1_name、team2_name。
- **计分 Tab 返回与内容对齐鸿蒙**：计分子页返回按钮统一为图标样式（chevron.left），与 ScoreboardTemplate 一致。MultiScoreboardView、ArcheryScoreboardView、GuandanScoreboardView、DoudizhuScoreboardView 左上角改为圆形半透明背景 + chevron.left 图标，右上角菜单改为 line.3.horizontal + 同款圆形按钮；射箭/掼蛋/斗地主菜单内退出文案 watch_exit 改为 exit，射箭菜单增加「退出」项。
- **Watch 退出按钮文案**：计分/射箭/篮球训练菜单中的「退出」由 key `watch_exit` 改为 `exit`，并加 NSLocalizedString value 回退 "Exit"，避免界面显示 string_key；Watch 本地化新增 `exit`。
- **移除工具 Tab，首页工具区入口**：底部/侧栏移除「工具」Tab；首页工具 section 标题右侧仅保留「>」箭头（去掉「进入工具页面」文字），点击通过 path 进入工具列表；工具列表改为 ToolsListPageView（无内层 NavigationStack），从首页 push 时在首页栈内用 navigationDestination(for: ToolItem.self) 再 push 具体工具，避免嵌套 NavigationStack 导致进入后自动退出。
- **记录 Tab 编辑模式**：进入编辑模式后，「完成」按钮改为显示在右侧（.topBarTrailing），编辑时右侧仅显示「完成」、隐藏菜单按钮，避免误触菜单。
- **新比赛弹窗支持全部项目**：NewGameDialogView 由 6 项改为 GameType.allCases，可选所有计分与计时类型；选择计时类型时调用 onTimerGameSelected 跳转计时 Tab，其余通过 path 进入计分。HomeTab getScoreboardView 补全 guandan、doudizhu、simpleScore、multiScoreboard、counter（计数器用 SimpleScoreboardView）。弹窗增加 .large 高度以便浏览全部项。
- **Quick Start 配置支持全部项目与计时**：快速开始编辑页（QuickStartEditView）可选范围由 6 项扩展为全部 GameType（availableSports = GameType.allCases），包含所有计分项目与计时类型（围棋/象棋/国际象棋/通用计时等）；主卡/副卡点击时，计时类型（stopwatch/go/xiangqi/chess）跳转计时 Tab 并自动打开对应计时页，其余跳转计分 Tab。MainTabView 新增 pendingTimerGameType，TimerTab 支持 Binding 入参并在 onChange 时打开对应目的地后清空。
- **首页与 Tab 顺序（对齐鸿蒙）**：记录 Tab 调整为第二位（首页 → 记录 → 计分 → 计时 → 我），手机与 iPad 一致；首页「工具」section 扩展为抛硬币、骰子、哨子、红黄牌、积分表、计时器、时间、AA 计算器、十秒挑战等入口，点击仍通过 path 进入对应工具页，工具 Tab 保留完整列表。
- **Watch 使用说明**：「使用说明」从计分 Tab 移至设置 Tab；计分页不再显示使用说明入口与首次进入提示，设置内新增「使用说明」行，点击弹出说明弹窗。

### Fixed
- **BUGS_AND_OPTIMIZATION_REPORT 修复与优化**：FlipCoinView 在 onDisappear 中清理 flipTimer，避免页面消失后定时器仍触发。NewGameDialogView 选项目后先同步执行 onSelect/onTimerGameSelected 再 dismiss，避免 asyncAfter 在 presenter 释放后回调。计分详情/多人计分/计时器/秒表等处 force unwrap 改为 if let 或 guard。计分详情 getScoringActionText、拳击「第 N 回合」改为本地化（record_action_team_*、boxing_round_n）。QuickStartEditView、设置常用名称 sheet 增加 .presentationDragIndicator(.visible)。ScoreboardRecordsViewModel.refreshRecords/refreshRecordsImmediately 将加载与分组放到后台队列，仅主线程更新 @Published。CHANGELOG 将「新比赛对话框计分/计时双 Tab」与「新比赛用 dialog 呈现」拆为两条并补全空条目。
- **计时 Tab 文案显示 string_key**：为计时 Tab 及子页补充主应用本地化。zh-Hans / en 新增：tab_timer、timer_common、timer_go、timer_xiangqi、timer_chess、timer_basketball_24s、timer_basketball_12s、timer_cube、timer_timeout、timer_section_board_games、timer_section_other、exit、pause、resume、wins、dual_timer_player、dual_timer_main_time、cube_hold_to_start、cube_hold、seconds_short、minute、minutes。
- **Watch 右滑返回**：计分/射箭/篮球训练页因 `.navigationBarHidden(true)` 导致系统右滑返回失效。在各自拖拽手势中增加「从左向右滑」（dx > 50 且 |dy| < 50）触发 dismiss()，与系统返回手势一致；退出方式仍保留「上滑 → 菜单 → 退出」。
- **Watch 工具/记录/计时子页导航与返回**：工具子页（抛硬币、随机数字、十秒挑战、计数器）与记录详情、计时详情补全 `.navigationTitle` + `.navigationBarTitleDisplayMode(.inline)`，显示导航栏与系统返回；并统一增加右滑返回手势（同上），保证无导航栏或系统手势不可用时仍可返回。Watch 本地化增加 tab_timer。
- **PointsTableRecord**：增加 `Hashable` 一致性，满足 `NavigationLink(value:)`、`path.append`、`navigationDestination(for:destination:)` 对 Hashable 的要求。
- **MainTabView iPad 布局**：`List(selection: selectedTab)` 在 iOS 上不可用，改为 `List` + `ForEach` + `Button` 手动驱动选中并高亮当前项；iPad 详情不再在闭包内使用 `navigatingFromTab.wrappedValue` / `selectedGame.wrappedValue`，改为通过闭包 `onSetNavigatingFromTab`、`onSetSelectedGame` 由父视图设置，修复 “'init(selection:content:)' is unavailable in iOS” 与 “Value of type 'Int?'/‘GameType?’ has no member 'wrappedValue'”。
- **TimerTab navigationDestination**：闭包参数 `dest` 已是非可选 `TimerDestination`，去掉多余的 `if let dest = dest`，修复 “Initializer for conditional binding must have Optional type”。
- **斗地主/多人计分 history 类型**：`[(scores: [Int])]` 改为 `[[Int]]`，修复 “Cannot create a single-element tuple with an element label”（Swift 不允许单元素元组带标签）。
- **Multiple commands produce PointsTableView.stringsdata**：删除重复的 `jifen/Features/Tools/PointsTableView.swift`（简单玩家积分版），仅保留 `jifen/Features/Tools/PointsTable/PointsTableView.swift`（完整积分表工具）。项目使用 PBXFileSystemSynchronizedRootGroup 同步 jifen 目录，两个同名 struct 导致重复编译产物。
- **全项目本地化审查与修复**：见 LOCALIZATION_AUDIT.md。计分板模板（ScoreboardTemplate）所有 toast 与截图弹窗改用 NSLocalizedString（press_again_to_reset、has_been_reset、no_undo_available、screenshot_failed/saved、unknown_error、please_allow_photo_access、save_failed、screenshot_filename、cancel、save、save_screenshot_title）。羽毛球/乒乓球局结束与换边、局间/中场休息改用 set_ended_winner、change_sides、set_break、halftime_break。网球局/盘结束 toast、盘间休息、换边、抢七改用 tennis_game_end_toast、tennis_set_end_toast、set_break_tennis、change_sides、tennis_tiebreak。十秒挑战「误差」「秒」「开始」「停止」、AA 计算器「请输入有效金额」、抛硬币「Recent Flips」、首页「Game not supported」、时间工具星期（Locale.current）均已本地化或修复。新增 Localizable key：screenshot_filename、save_screenshot_title、tennis_*、ten_second_*、aa_enter_valid_amount、flip_coin_recent、game_not_supported、seconds。
- **羽毛球局结束 toast 本地化**：局结束文案改为 String(format: NSLocalizedString("set_ended_winner", ...), setNumber, winnerName, finalLeftScore, finalRightScore)。
- **足球/篮球/排球默认队名本地化**：FootballViewModel/VolleyballViewModel 默认队名改为 NSLocalizedString("red_team"/"blue_team")；BasketballViewModel 改为 NSLocalizedString("team_home"/"team_away")。新增 team_home、team_away 中英文。
- 所有撤销操作均显示 toast：主应用计分板（菜单撤销、左右滑撤销、休息弹窗撤销）成功时显示「已撤销」；Watch 计分板（羽毛球/网球/乒乓球等）、射箭、篮球训练撤销时显示「已撤销」toast。Watch 新增 watch_undo_toast 本地化。
- Watch App 羽毛球计分板：发球权规则修正为与鸿蒙一致。采用 rally 计分规则：谁得分谁获得下一分发球权；新一局由上局负方先发。新增状态 servingIsRed，并在 ScoreSnapshot/undo 中保存与恢复；乒乓球/网球仍使用原有「每 2 分换发 + 局次决定先发方」或网球按局换发逻辑。
- Watch App 匹克球计分板：暂不显示发球指示器。匹克球有球权/side-out、双打一二发等规则，与简单 rally 计分不同，完整支持较复杂；先隐藏 server indicator，计分与局数逻辑不变。
- 计分板（乒乓球/网球/排球）：在 addScore 中加分之前增加「局/盘/抢七已结束则不再加分」的防护，避免快速连点导致分数超出胜局条件（如乒乓球 12:2）。羽毛球此前已在加分前做局胜判断并 return，逻辑正确未改。
- Watch App: 修复所有界面显示字符串 key（如 tab_score、game_badminton、game_tennis）而非本地化文案的问题。为 Watch 应用添加独立 Resources（en.lproj / zh-Hans.lproj）下的 Localizable.strings，使 NSLocalizedString 从 Watch 自身 bundle 正确加载中英文文案。
- Watch App 抛硬币：修复动画结束时硬币不正对用户的问题。原因是旋转圈数包含小数导致最终角度不是 0°/180°；改用整数圈数（4-6圈随机），确保硬币落地时正面朝上（0°）或反面朝上（180°）。
- Watch App 抛硬币：重新设计硬币外观，与鸿蒙版本风格一致。
- Watch App 随机数字：为起始 👆 emoji 添加脉冲动画，提示用户点击。
- Watch App：将「记录」从计分页移出，改为独立 Tab，顺序为：工具 → 计分 → 记录 → 设置。
- Watch App 十秒挑战：未计时时显示 👆 并添加与随机数字相同的脉冲动画，提示点击开始。
- Watch App 计分 Tab：将网球排在乒乓球之前，顺序为羽毛球 → 网球 → 乒乓球。
- Watch App 记录：列表行显示相对时间戳（如 5分钟前、2小时前、3天前），与鸿蒙 SportsSetupDialog 一致；记录详情「比赛记录」中每条动作为相对比赛开始时间显示 MM:SS 或 HH:MM:SS，与鸿蒙 WatchRecordDetail 一致；盘结束/比赛结束动作用强调色。使用径向渐变模拟金属光泽，添加边缘高光描边增强立体感，文字添加微妙阴影呈现浮雕效果。尺寸比例调整为 120/110/104（与鸿蒙 144/132/124 比例一致）。
- Watch App 抛硬币：引入与主应用/鸿蒙一致的 flip_coin.mp3 音效；将 flip_coin.mp3 放入 Watch App Resources，抛硬币时使用 mp3 播放。
- Watch App 首页 Tabs：计分、工具、记录、设置四个 Tab 的页面标题使用内联样式（.navigationBarTitleDisplayMode(.inline)）。

### 三端一致（iOS 主应用 / Watch / 鸿蒙）
- **休息弹窗 + 撤销**：iOS 主应用局间/局中/盘间休息弹窗（RestCountdownOverlay）增加可选「撤销」按钮；羽毛球/乒乓球/网球计分页在显示休息时传入 onUndo，与 Watch、鸿蒙一致。鸿蒙 Watch 局中休息已在 ViewModel 中调用 showUndoButton。
- **日期同年不显示年份**：iOS 主应用 ScoreboardRecordSummary.date、ScoreboardRecordDetailPage.formatDate 改为同年 MM-dd、跨年 yyyy-MM-dd；鸿蒙多人计分记录详情页（MultiGroupRecordDetailPage）日期改用 formatDateWithConditionalYear。Watch 记录详情此前已改。

### Added
- **足球/篮球菜单「结束比赛」**：计分板菜单（MenuDialog）在足球、篮球下增加「结束比赛」项，点击后设置 gameFinished = true，比赛结束浮层正常显示。ScoreViewModelProtocol 新增 endGame()，BaseScoreViewModel 默认空实现，FootballViewModel/BasketballViewModel 重写并置 gameFinished = true。本地化 menu_end_game。
- **计分项目补全（拳击/台球/匹克球）**：计分 Tab 体育区新增拳击（BoxingScoreboardView）、台球（BilliardsScoreboardView）、匹克球（PickleballScoreboardView）。拳击：回合制，总分+胜回合数，通过「回合结束」弹窗输入本回合双方分数，支持撤销与编辑队名，保存记录含 team1SetScore/team2SetScore。台球：左右两队，单球分值 6/7/8/9/10 点击加分，BilliardsScoreboardController + BaseScoreViewModel + ScoreboardTemplate。匹克球：11 分制、三局两胜、每球得分，PickleballViewModel 与 ScoreboardTemplate，局结束 toast、比赛结束浮层。ScoreboardTemplate 支持 BoxingViewModel/PickleballViewModel（adjustSets/adjustScore）、拳击时左右区点击不触发加分。首页 getScoreboardView 与 ScoreboardTab.sportsItems 接入 .boxing / .billiards / .pickleball。本地化 boxing_end_round、boxing_round_scores、pickleball_set_end。
- **工具：积分表**：工具 Tab 其他区新增「积分表」（PointsTableView）。多张积分表，每张含名称与多队伍（赛/胜/平/负/积分，积分=3×胜+平），排名按积分排序。列表增删、详情编辑名称与队伍数据、添加/删除队伍，本地持久化 UserDefaults key points_table_records。PointsTableModels、PointsTableStorage、PointsTableDetailView、PointsTableTeamEditView。本地化 points_table_*。
- **射箭计分板**：计分 Tab 体育区新增射箭（ArcheryScoreboardView）。局分制先到 6 分胜，每局 3 箭/方、5:5 时 1 箭/方，点击半区弹出 0–10/M 选分，与 Watch 规则一致。GameType 新增 archery；本地化 project_archery、watch_team_red、watch_team_blue、watch_set_end_format、watch_match_finished。首页 getScoreboardView 支持 .archery。
- **计时 Tab 全部实现**：围棋/象棋/国际象棋（DualPlayerTimerView）：双人主时 60 分钟，点击切换行棋方，一方归零即结束并保存记录（GameType.go/xiangqi/chess）。篮球 24 秒/12 秒（BasketballCountdownView）：倒计时、开始/暂停/重置，退出可保存。暂停/超时（TimeoutCountdownView）：预设 15s～30min 倒计时。魔方（CubeTimerView）：长按 0.5 秒开始、点击停止，可保存。GameType 新增 go/xiangqi/chess；本地化 dual_timer_player、resume、seconds_short、minute、minutes、cube_hold_to_start、cube_hold。
- **鸿蒙对齐阶段 1（主框架）**：新增「计时」Tab（TimerTab）：入口为通用计时（StopwatchView）、围棋/象棋/国际象棋/篮球24秒/篮球12秒/魔方/暂停超时，顺序为首页 → 计分 → 记录 → 计时 → 工具。设置页：振动开关与 PreferencesManager 同步持久化；新增「数据」区与「清空全部记录」（计分+计时）。iPad 使用 NavigationSplitView 侧栏（首页/计分/记录/计时/工具）+ 详情，手机保持底部 TabView。本地化 tab_timer、timer_common、timer_go、timer_xiangqi、timer_chess、timer_basketball_24s/12s、timer_cube、timer_timeout、settings_data。
- **计时持久化接入**：工具中新增「计时器」（StopwatchView）：开始/暂停/重置/保存，保存时调用 `TimerRecordsViewModel.shared.addRecord(_:)` 写入 GameRecordSummary（gameType: .stopwatch），记录 Tab 计时子项展示并可点击进入详情。新增 GameType.stopwatch 与 game_stopwatch 本地化。记录 Tab「清空全部」同时清空计分与计时记录，「清空」在两项均为空时禁用。TimerRecordDetailPage 展示单条计时记录（项目、时长、记录时间）。本地化增加 pause / timer_record_saved / timer_record_time / tab_timer_record。
- 计分 Tab 棋牌与计分真实页：**斗地主**（DoudizhuScoreboardView）：3 人 3 列横屏布局，点击加分、菜单编辑名称/撤销/退出，退出时保存记录（extraData 含 players）；**掼蛋**（GuandanScoreboardView）：左右两队 + 中间等级（2~10/J/Q/K/A/王），点击加分、菜单编辑/升级/撤销/退出，保存记录含 level；棋牌两项不再使用占位页。多人计分：右上角菜单按钮唤起菜单；多人记录 extraData 使用 AnyCodable 正确编码保存。
- 计时记录持久化：新增 TimerRecordManager（UserDefaults），TimerRecordsViewModel 启动与增删时读写；记录 Tab 展示的计时数据重启后保留；计时功能侧需调用 `TimerRecordsViewModel.shared.addRecord(_:)` 写入记录。
- Watch 记录列表：与鸿蒙 WatchRecordTab 一致，圆角胶囊行（高 56、圆角 30、背景 #222）、行间距 8；展示所有 Watch 类型（含匹克球、射箭、篮球训练）；匹克球行显示🎾+匹/P 角标。新增 FEATURE_CHECKLIST.md 计分/记录/计时/Watch 收尾清单。
- 计分 / 记录 Tab 对齐鸿蒙（先手机端后手表端）：**手机计分 Tab**：改为分节（体育 / 棋牌 / 计分）+ 网格图标卡片，体育为足球/篮球/排球/乒/羽/网，棋牌为斗地主/掼蛋，计分为简易计分/多人计分；暂仅体育 6 项可进入计分页。**手机记录 Tab**：增加子 Tab「全部 / 计分 / 计时」、搜索框、按日期分组列表，支持编辑模式删除单条；计分数据来自 ScoreboardRecordsViewModel，计时来自 TimerRecordsViewModel。**Watch 计分首页**：最后选择的项目置顶（持久化 watchLastSelectedGame），与鸿蒙 WatchHomeTab 一致。
- Watch App：参考鸿蒙 Watch，新增匹克球、射箭、篮球训练。计分 Tab 增加入口：匹克球（可选 3 局 2 胜 / 5 局 3 胜）、射箭（局分制，先到 6 分胜，每局 3 箭/方，5:5 时 1 箭/方；点击半区弹出 0–10/M 选分）、篮球训练（左出手/右命中，上滑菜单结束训练，下滑撤销）。WatchGameType 与 WatchScoreboardRoute 增加 pickleball、archery、basketballTraining；记录列表与详情支持新类型，篮球训练详情显示命中率。
- Watch App 计分板：参考鸿蒙 Watch 计分页，菜单增加「重置」与「切换布局」。重置：清空本场分数/局/盘/休息/历史并回到 0-0。布局：竖屏（红上蓝下）与横屏（红左蓝右）切换，偏好持久化于 WatchPreferences.scoreboardLayout。中英文 Localizable 增加 menu_undo / menu_reset / watch_continue / watch_stop / watch_layout_vertical / watch_layout_horizontal / watch_reset_toast。
- Watch App 计分板菜单：改为图标 + 文字、2 列网格样式（LazyVGrid），缩短纵向高度。四项：撤销(arrow.uturn.backward)、暂停/继续(stop/play)、重置(arrow.counterclockwise)、切换布局(rectangle.split)。
- Watch App 设置：参考鸿蒙 Watch 设置页，增加「计分板布局」选项（watch_settings_layout_title），点击进入竖屏/横屏选择页，与 WatchPreferences.scoreboardLayout 同步。
- iOS 主应用：新增「记录」Tab（与 Watch 一致）。Tab 顺序为首页 → 计分 → 记录 → 工具；记录 Tab 展示计分记录列表（按日期分组）、空状态与加载态，点击进入记录详情。首页「最近记录」保留最近 3 条，底部「查看全部记录」改为跳转到记录 Tab（onViewAllTapped），不再进入活动页。

### Fixed / Improved
- 计分板：羽毛球、网球导航标题改为 NSLocalizedString（game_badminton / game_tennis），与其余运动一致。
- 计分板：篮球、足球、排球增加比赛结束浮层（GameFinishedOverlay），ViewModel 增加 getWinnerName()，与乒/羽/网一致。
- 计分板：排球局数已通过 TeamData.sets 与 TeamSection 展示，无需改动。
- 计分板：菜单（MenuDialog）标题与项（操作、哨子、截图、交换边、重置、撤销）、休息弹窗撤销按钮、比赛结束浮层「X 获胜」改为本地化文案（operations / menu_whistle / menu_screenshot / menu_swap_sides / menu_reset / menu_undo / game_winner_format）。
- 主应用抛硬币（FlipCoinView）：对齐 Watch 实现——整数圈数（4–6 圈）保证落地 0°/180° 无跳变；硬币外观改为径向渐变（外/中/内 180/165/156）、边缘描边、正反面文字阴影；动画用 ease-out cubic、perspective 0.6、scale 0.25；结束时使用精确 targetAngle 不做二次 snap。
- 快速开始设置：按钮文案由「完成并保存」改为「保存」（中英文 Localizable.strings）。
- 记录详情分享：从鸿蒙 jifen MultiGroupRecordDetailPage 移植分享功能。比赛详情页菜单增加「分享」项；将记录摘要（项目、比分、日期时间等）渲染为图片，通过系统分享面板（UIActivityViewController）分享；新增 RecordDetailShareCardView、ShareActivityView 及 share_match_record 本地化。
- 发布前清理：新增 RELEASE_CHECKLIST.md（除 App Icon、Launch Screen 外的发布检查项）。QuickStartConfigManager.saveConfig 中 fatalError 改为 do/try/throw；所有调试用 print() 包在 #if DEBUG；SportsSetupDialogView 中 CommonNameSelectorDialog 占位按钮移除 print。
- Watch 显示名：与主应用一致。新增 Watch App Resources 下 en.lproj/InfoPlist.strings、zh-Hans.lproj/InfoPlist.strings，CFBundleDisplayName 分别为「iScore」「全能计分器」；移除 project.pbxproj 中 Watch target 的 INFOPLIST_KEY_CFBundleDisplayName = jifenWatch。
