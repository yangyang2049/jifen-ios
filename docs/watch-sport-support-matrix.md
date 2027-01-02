# 手表项目支持矩阵与两端联动口径（iOS）

更新时间：2027-01-02  
范围：iOS 手机计分板全项目、Apple Watch 本地支持、手机发起手表联动、3.6.2 / 3.6.3 新增项目与麻将专项核查。

## 0. 判定口径与通用规则

代码事实来源：

- **手表本地首页入口**：`jifenWatch Watch App/Views/WatchHomeTabView.swift` 的 `WatchHomeItem`（23 项）与 `handleTap` / `setupSport(for:)`。其中：
  - `douniu`（斗牛）、`footballShootingTraining`（射门训练）走 `WatchCourtPracticeView` 本地练习板，不走标准 Setup 联动链路；
  - 其余入口走 `WatchSetupSport`（`jifenWatch Watch App/Models/WatchSetupModels.swift`）本地 Setup。
- **手机发起手表联动的四层门槛**：
  1. `WatchSportRegistry`（`Packages/JifenCore/Sources/LinkCore/WatchSportRegistry.swift`）：联动项目白名单与 `supportsPhoneWatchLink` / `isValidLinkedSetup`；联动快照 `LinkedScoreboardSnapshot` 仅有 8 个分支（`rally`、`tennis`、`archery`、`eightBall`、`nineBall`、`snooker`、`football`、`basketballTraining`）。
  2. `AppFeatureFlags.isWatchLinkSupportedSetup`（`jifen/Core/AppFeatureFlags.swift:59`）：决定 Setup 是否显示「在手表上开始」入口。
  3. 各 Setup 弹窗的 `canStartOnWatch`：
     - 通用 `SportsSetupDialogView.swift:794`；
     - 九球 `NineBallSetupDialogView.swift:159`；
     - 投篮训练 `ShotTrainingSetupDialogView.swift:30`。
  4. 实际下发器 `SportsSetupWatchSessionLauncher.start`（`jifen/Features/Home/Services/SportsSetupWatchSessionLauncher.swift`）与底层 `PhoneWatchLinkService.startInteractiveSession`（`PhoneWatchLinkReliability.swift:27` 调用 `phoneInteractiveStartSupported`，再查一次 `WatchSportRegistry`）。
- **所有项目通用的联动限制**（表中不再逐行重复）：
  - 联动只由**手机主动发起**，手表端不能主动向手机发起联动开局；手表本地完赛战绩通过独立可靠队列回传手机（`WatchStandaloneRecordIngestor`），不属于联动。
  - 小组选人模式（`groupSelection != nil`）下，通用/九球 Setup 一律不显示手表联动入口。
  - 必须开启 `AppFeatureFlags.watchLinkEntryEnabled`（`Info.plist` 的 `JifenWatchLinkEntryEnabled`），且当前设备为 iPhone（`isWatchLinkSupportedOnCurrentDevice`）。
  - 手机协作/联机房间（`room != nil`）不使用手表联动开局。

---

## 1. 3.6.2 / 3.6.3 新增项目与台球增量支持矩阵

状态说明：✅ 支持；⚠️ 部分支持（有边界限制）；❌ 不支持。本表已反映本轮修复后的状态。

| 版本 | 新增项目 / 玩法 | iOS 手机 | 手表本地 | 手机发起手表联动 | 不支持 / 部分支持原因 | 鸿蒙手表对照 |
|---|---|---|---|---|---|---|
| 3.6.2 | 斗牛（1V1 / 3–4 人车轮战） | ✅ | ✅ 仅本地练习（首页入口 → `WatchCourtPracticeView`） | ❌ 不支持 | `ScoreCore.GameType.douniu` 设计注释明确「不参与手表联动」；未注册 `WatchSportRegistry`，无联动快照分支 | 同样仅本地练习，无联动 |
| 3.6.2 | 足球射门训练（5 种模式） | ✅ | ✅ 5 模式全支持（仅本地练习） | ❌ 不支持 | `ScoreCore.GameType.footballShootingTraining` 设计注释明确「不参与手表联动」；未注册 registry | 同样仅本地练习，无联动 |
| 3.6.2 | 黑八 2V2 双打 | ✅ | ❌ 无入口 | ❌ 不支持（入口已拦截） | 复用 `.eightBall`，靠 `billiardsMode == "doubles"`（`isPairMode`）区分；`canStartOnWatch` 拦截 `isPairMode`；手表只有 2 人加减局板 | 同样无入口、无联动（一致） |
| 3.6.2 | 三人车轮战 / 三人黑八（含局末续战） | ✅ | ❌ 无入口 | ❌ 不支持（入口已拦截） | `billiardsMode` 为 `rotation` / `three` 时 `isThreePoolMode` 为真，`canStartOnWatch` 与 launcher 均不支持多人半区板 | 同样无入口、无联动（一致） |
| 3.6.2 | 九球让杆翻倍（C+） | ✅ | ⚠️ 本地默认配置未开让杆翻倍；联动开启该规则后支持 | ✅ 支持（本轮已补确认与角标） | 本轮前：手表缺「中途已换手」确认，恒按翻倍结算。本轮已修：`×2` 角标 + 「直接获胜 / 中途已换手」确认面板，传 `handoffInterrupted` | 鸿蒙有翻倍预览/确认口径，本轮已对齐 |
| 3.6.2 | 九球分项罚分细化（`penaltyFoul`） | ✅ | ❌ 手表无主动罚分面板 | ⚠️ 部分支持 | 联动下手机可发起 `penaltyFoul` 并通过快照/reducer 同步到手表；手表本端无分项罚分按钮，只能做普通犯规（固定分值给下家） | — |
| 3.6.2 | 统一结束弹窗（提前结束标记） | ✅ | ✅ 本机非联动按 `endedEarly` 处理；联动按「结束并保存」 | ✅ 支持（见 §5 P1-2 口径复核） | 联动下手机端弹窗故意用 `.referee`（按钮「结束并保存」，`clearEarlyFinishRequest()`），联动终局按当前比分结算，不写 `endedEarly` | 联动按裁判终场保存 |
| 3.6.3 | 斯诺克 2V2 双打 | ✅ | ❌ 无入口 | ❌ 不支持（入口已拦截） | 手机 `canStartOnWatch` 与 launcher 均拦截 `config.isSingles == false`；手表仅 2 人单打局板 | 同样无入口、无联动（一致） |
| 3.6.3 | 黑八让球（`EightBallBallHandicap`） | ✅ | ✅ 本地 Setup 支持，半区文案展示正常 | ✅ 支持 | 不改局分 reducer 规则，仅作让球约定展示；launcher 已传 `ballHandicap` 进 `EightBallState.initial` | — |
| 3.6.3 | 打兔子 / 抓兔子（Pool Rabbit） | ✅ | ❌ 无入口 | ❌ 不支持（入口已拦截） | `canStartOnWatch` 明确拦截 `draft.billiardsMode == "rabbit"`（及 `raceTrackBalls` 击球轨迹） | 同样无入口、无联动（一致） |
| 3.6.3 | 球队花名册（非计分项目） | ✅ 球队管理属性 | 不涉及手表计分 | 不涉及 | 非计分板玩法，无独立计分会话 | 不涉及 |
| 同批增量 | 九球指定球得分 / 结束条件（`NineBallFolkRules`） | ✅ | ❌ 无指定球奖励按钮与结束上限设置 | ❌ 不支持（本轮已补拦截） | 指定球得分按产品规则为**本机专属计分**，手表无 `folkReward` 面板。本轮已在 `canStartOnWatch` 和 launcher 双层拦截 | 本机专属规则 |
| 同批增量 | 九球逐杆记录模式（`nineBallShotBallCount`） | ✅（另受试用/会员校验） | ❌ 无逐杆台面面板 | ❌ 不支持（本轮已补拦截） | 手表只有简易追分事件按钮（`scoringKinds` 不含逐杆台面），若放行手表会派发 `checkedChaseTransfer` 导致台面账与追分账混算。本轮已双层拦截 | — |
| 本版新增 | **麻将** | ✅（`MahjongEntry.available`：CN 地区或简中界面可见） | ❌ **无入口** | ❌ **不支持（两端均无联动）** | 产品明确麻将不进手表、不做两端联动。详见 §3 二次确认，无漏网入口 | 手表同样无麻将入口 |

---

## 2. 历史项目全量对照（手机目录全量 vs 手表）

手机目录取自 `GameCatalog.scoreboardItems` + `MahjongEntry.available` 动态插入（`jifen/Features/Shared/GameCatalog.swift:108–224`）。手机单/双打合并在同一项目卡片内（靠 Setup 的 `isSingles` 切换），手表部分项目拆成两个首页入口。

| 分区 | 手机项目（`GameType`） | 手表本地入口与形式 | 手机发起手表联动 | 边界 / 不支持原因 |
|---|---|---|---|---|
| 球拍 | 羽毛球 `.badminton`（单/双） | ✅ 首页「羽毛球」「羽毛球双打」两个入口 | ✅ 支持（单/双） | `isSingles == false` 时 launcher 映射 `.badmintonDoubles` |
| 球拍 | 网球 `.tennis`（单/双） | ✅ 首页「网球」「网球双打」两个入口 | ✅ 支持（单/双） | 下发完整 `TennisMatchState`（含盘分/抢七/No-Ad 参数） |
| 球拍 | 乒乓球 `.pingpong`（单/双） | ✅ 首页「乒乓球」「乒乓球双打」两个入口 | ✅ 支持（单/双） | 含双打轮转；受通用规则约束 |
| 球拍 | 匹克球 `.pickleball`（单/双） | ✅ 首页「匹克球」「匹克球双打」两个入口 | ✅ 支持（单/双） | launcher 将目标分/封分/发球模型打包下发 |
| 球拍 | 毽球 `.shuttlecock` | ✅ 首页「毽球」Setup | ⚠️ 部分支持 | **团体赛（`competitionFormat == .team`）禁止联动**：`WatchSportRegistry.supportsPhoneWatchLink` 与 `isValidLinkedSetup` 双重拒绝；个人/双打/混双允许 |
| 球拍 | 壁球 `.squash` | ✅ 首页「壁球」Setup | ✅ 支持 | 复用 rally 快照与 `WatchRallyScoreView` |
| 球拍 | 软式网球 `.softTennis` | ❌ 无入口 | ❌ 不支持 | 未注册 `WatchSportRegistry`；launcher 无分支（default 抛 `watchUnavailable`）；手表无对应计分配置 |
| 球拍 | 板式网球 `.padel` | ❌ 无入口 | ❌ 不支持 | 手机固定双打输入；未注册 registry、launcher 无分支、手表无入口 |
| 足球 | 常规足球 `.football` | ✅ 首页「足球」（默认半场 45 分钟） | ✅ 支持 | 联动直接下发 `FootballMatchState`（含时钟锚点/补时） |
| 足球 | 五人制足球 `.football5v5` | ✅ 首页「五人足球」（默认半场 20 分钟） | ✅ 支持 | 使用 `football` 快照族，`isFiveAside = true` |
| 足球 | 射门训练 `.footballShootingTraining` | ✅ 本地练习板（5 模式） | ❌ 不支持 | 设计为本机/练习项目，明确排除联动 |
| 篮球 | 普通篮球 `.basketball`（5v5 等） | ❌ 无入口 | ❌ 不支持 | 未注册 `WatchSportRegistry`，`LinkedScoreboardSnapshot` 无 basketball 分支，手表 target 已无篮球计分视图/路由（`WatchHomeItem`/`WatchSetupModels` 里“保留给联动打开”的注释为**过期残留注释**）。注：鸿蒙手表有 `basketball` 本地入口 |
| 篮球 | 三人篮球 `.threeBasketball`（3x3） | ❌ 无入口 | ❌ 不支持 | 同上（未注册 registry、无快照分支与手表计分视图）。注：鸿蒙手表有 `three_basketball` 本地入口 |
| 篮球 | 斗牛 `.douniu` | ✅ 本地练习板（1V1 / 3–4 人车轮） | ❌ 不支持 | 设计上非手表联动项目（3.6.2 新增） |
| 篮球 | 投篮训练 `.basketballTraining` | ✅ 首页「投篮训练」（选模式 → `WatchBasketballTrainingView`） | ✅ 支持 | 走专用 `ShotTrainingSetupDialogView` 入口与 `.basketballTraining` 快照 |
| 排球 | 排球 `.volleyball` | ✅ 首页「排球」Setup | ✅ 支持 | rally 快照 + `WatchRallyScoreView` |
| 排球 | 沙滩排球 `.beachVolleyball` | ✅ 首页「沙滩排球」Setup | ✅ 支持 | `WatchSportRegistry` 单独注册 `.beachVolleyball` |
| 排球 | 气排球 `.airVolleyball` | ✅ 首页「气排球」Setup | ✅ 支持 | rally 快照 |
| 其他运动 | 射箭 `.archery` | ✅ 首页「射箭」Setup | ⚠️ 支持（映射 `.archeryDual`；注意团体赛制未单独拦截） | launcher 映射 `ScoreCore.GameType.archeryDual`；`WatchSportRegistry` 未像毽球那样拦截 `competitionFormat == .team`，团体箭手轮换依赖共享 `ArcheryMatchReducer` 快照同步 |
| 其他运动 | 拳击 `.boxing` | ❌ 无入口 | ❌ 不支持 | 未注册 registry、launcher default 拒绝、手表无入口 |
| 其他运动 | 桌上足球 `.foosball` | ✅ 首页「桌上足球」Setup（`WatchSetupSport.foosball`） | ✅ 支持（单/双联动） | launcher 按 `isSingles` 映射 `.foosball` / `.foosballDoubles`；手表首页只有单一 `foosball` 本地 Setup 入口 |
| 台球 | 通用台球自由计分 `.billiards` | ❌ 无通用自由计分入口（仅黑八/九球/斯诺克三项） | ❌ 不支持 | `.billiards` 是“自由记录分数或局数”玩法，非黑八别名；未注册 registry，launcher default 拒绝 |
| 台球 | 黑八 `.eightBall` | ✅ 首页「黑八」（抢局 + 让局 + 让球 Setup） | ⚠️ 部分支持（普通 2 人抢局） | 2V2 双打、三人车轮/三人黑八、抓兔子、击球轨迹模式均不支持联动（已拦截或手表无入口）。本轮手表补：双击减局（不再误加 2 局）与菜单「换边」 |
| 台球 | 九球 `.nineBall` | ✅ 首页「九球」（先选 2–4 人，默认民间参数本地开局） | ⚠️ 部分支持 | 支持 v3 民间追分（2–4 人）与 v3 比赛积分（2 人）；经典叠分 v1 禁止；逐杆记录与指定球得分本轮已明确禁止联动；分项罚分手表只能由手机发起 |
| 台球 | 斯诺克 `.snooker` | ✅ 首页「斯诺克」（15 红单打） | ⚠️ 部分支持（仅 15 红单打） | `canStartOnWatch` 拦截非单打（2V2）与非 15 红（6/10 红）；手表不支持自由球 `special: "free"` / 额外红球 `"extraRed"` 按钮与犯规连带进红球数输入（与鸿蒙手表范围相近） |
| 棋牌休闲 | 斗地主 `.doudizhu` | ❌ 无入口 | ❌ 不支持 | 多人纸牌计分，走 `MultiScoreSetupDialogView`，无手表按钮、无手表计分板与快照 |
| 棋牌休闲 | 掼蛋 `.guandan` | ❌ 无入口 | ❌ 不支持 | 同上（牌类专用等级/升级结算逻辑，未进手表体系） |
| 棋牌休闲 | 升级 `.shengji` | ❌ 无入口 | ❌ 不支持 | 同上 |
| 棋牌休闲 | UNO `.uno` | ❌ 无入口 | ❌ 不支持 | 同上 |
| 棋牌休闲 | **麻将 `.mahjong`** | ❌ **无入口** | ❌ **不支持** | 本版新增，产品明确仅手机端。走专用 `MahjongSetupDialogView`（无任何手表代码），未注册 registry。详见 §3 |
| 通用计分 | 简易计分 `.simpleScore` | ❌ 无入口 | ❌ 不支持 | 未注册 registry，手表首页无简易计分入口 |
| 通用计分 | 多人计分板 `.multiScoreboard` | ❌ 无入口 | ❌ 不支持 | 未注册 registry，手表无多人自由加减分面板 |

### 计时器 Tab 工具（非计分板目录，不属于联动范畴）

`GameCatalog.timerSelectableGameTypes`：围棋 `.go`、中国象棋 `.xiangqi`、国际象棋 `.chess`、国际跳棋 `.checkers`、秒表 `.stopwatch`（外加魔方/暂停计时等 `TimerDestination`）。这些是棋钟/计时工具，不是计分板项目；手表首页无对应棋钟入口，也不支持手表联动。

---

## 3. 麻将专项二次确认（结论：两端确实都不支持，且无漏网入口）

按“麻将只上手机、不上手表、也不做两端联动是正常预期”复核了所有可能通道，证据如下：

1. **手表首页与 Watch target 无麻将入口**：`WatchHomeItem.allCases` 共 23 项，不含 `mahjong`（`WatchHomeTabView.swift:5–46`）。整个 `jifenWatch Watch App/` 源码/资源中 `mahjong` 仅出现 1 次：`WatchDefaultTeamNames.swift:58` 的一个默认名称 switch 分支，无 UI、无路由、无计分模型。
2. **手机麻将 Setup 没有任何手表入口**：手机点麻将走 `HomeTab.swift:419` 的 `MahjongSetupDialogView`（绕开通用 `SportsSetupDialogView`）。该文件中 `watch` / `联动` 关键词为 **0**，也不调用 `SportsSetupWatchSessionLauncher.start`。
3. **联动注册表与快照类型双重拒绝**：`WatchSportRegistry` 未注册 `.mahjong`；`LinkedScoreboardSnapshot` 没有麻将分支。即便绕过 UI 直接调 `startInteractiveSession`，底层 `PhoneWatchLinkReliability.swift:27` 的 `phoneInteractiveStartSupported` 也会因 `WatchSportRegistry.supportsPhoneWatchLink(.mahjong) == false` 抛出 `watchUnavailable`；手表接收端 `isValidLinkedSetup` 同样返回 false。
4. **注意区分“两端联动”与“网络房间”**：麻将代码里存在 `/api/mahjong/rooms` 等联网接口与房间快照字段，属于手机端网络房间/云端同步能力，**与 Apple Watch 的 `PhoneWatchLinkService` 联动是两套独立链路**，手表端完全不接入麻将。

本轮已新增单元测试锁死该口径（防止后续误把麻将加进 registry 或手表首页）：

- `Packages/JifenCore/Tests/JifenCoreTests/WatchSportRegistryTests.swift`：`mahjongHasNoWatchEntryOrPhoneWatchLink`
- `jifenTests/PhoneWatchLinkServiceTests.swift`：`testMahjongIsBlockedFromWatchLinkRegistryAndFlags`
- `jifenWatch Watch AppTests/WatchBilliardsInteractionTests.swift`：`testWatchHomeItemsContainBilliardsButNotMahjong`

**结论：麻将现状完全符合“手表没有、两端无联动”的预期，没有需要修补的漏网入口。**

---

## 4. 台球联动的手机端同步视图与计分能力补充

- 手机三块台球计分板在联动中（`watchSessionId != nil`）：
  - 本地 `saveRecord()` 直接返回，战绩统一由联动终局（`LinkedMatchRecordIngestor`）落盘到手机。
  - 菜单重开（`.reset`）走 `BilliardsWatchLink.resetUnavailableMessage` 提示或「再来一场（nextMatch）」流程，不会误发重置清分；手动结束映射为联动 `.finish` 控制指令。
  - 联动手动结束在 UI 上是 `.referee`（「结束并保存」）而非 `.target`（「提前结束并保存」），落盘按当前比分/积分判定胜者。

---

## 5. 本轮缺陷修复记录与复核说明

### 已修复

| 编号 | 问题 | 修复方案与主要文件 |
|---|---|---|
| P1-1 | 手表九球战绩（本地与联动）同步到手机后缺规则配置，`NineBallRecordRuleVersionPolicy` 回退为 1，被误判为「叠分」；分享卡贴错标签，「再来一场」打开经典叠分 v1 并丢自定义分值/让杆/赛制 | 1) `MatchRecordProjector`（`LinkCore`）为九球写入完整 `nineBall*` 字符串配置（新增公开静态方法 `nineBallConfiguration(...)`，含 `nineBallRuleVersion`、`nineBallRuleFamily`、各分值、`nineBallHandoffDoubleEnabled`、`penaltyRules`/`folkRules` JSON 等），与手机 `nineBallRecordConfiguration` 键名一一对应；2) 手机 `WatchLinkMenuSupport` 的 `recordConfiguration` 在 `.nineBall` 分支合并 `state.nineBallRecordConfiguration`（经 `concreteConfiguration` 过滤非空标量/数组），并在 `extraData` 合并 `nineBallRecordExtras`（本地路径也补 `chaseRuleVersion`/`chaseRuleFamily`） |
| P1-3 | 九球逐杆模式与指定球得分未被 `canStartOnWatch` 拦截，放行后手表无对应面板导致规则混算 | `NineBallSetupDialogView.canStartOnWatch` 增加 `family != .folk \|\| SportsSetupWatchSessionLauncher.nineBallSupportsWatchLink(folk)`；launcher 新增纯函数 `nineBallSupportsWatchLink(_:)` 并在 `.nineBall` 分支 guard 拦截 |
| P1-3 | 手表九球让杆缺「中途已换手」确认且恒传 `handoffInterrupted=false`，无 `×2` 角标 | `WatchNineBallScoreView`：名字行补 `×2` 角标；`WatchNineBallSelectionPolicy` 新增 `requiresHandoffWinChoice` / `handoffWinIntent` / `handoffWinPoints`；点击终局得分且让杆挂起有效时弹出确认覆盖层（「直接获胜 +翻倍分」 / 「中途已换手 +普通分」，复用现有 `nine_ball_handoff_direct_win` / `nine_ball_handoff_changed_hand` / `nine_ball_handoff_double_enabled` 多语言 key，无需新增翻译）；确认时校验局次/开球人/挂起未失效防重放；联动快照更新时清理弹窗 |
| P2-1 | 手表斯诺克战绩只写 `maxFrames`，手机「再来一场」读 `maxSets` 导致局数回默认；首局开球人 `servingSide` 缺失回退左方 | `MatchRecordProjector` `.snooker` 同时写 `maxSets`、`maxFrames`、`servingSide`（`state.firstBreaker.rawValue`）、`isSingles` 与非 15 红的 `snookerInitialReds`；`WatchLinkMenuSupport.recordConfiguration` `.snooker` 合并 `ScoreboardRecordConfiguration.snooker(state:)`（与手机本机完全同口径）并保留 `maxFrames` 供手表列表展示判断 |
| P2-2 | 手表黑八只有单击加局，双击半区会变成 +2 局；无换边入口 | `WatchEightBallScoreView`：采用与 `WatchFootballScoreView` 一致的 260ms 双击窗口（单击延时加 1 局，窗口内同侧再点一次取消挂起加局并立即减 1 局，双击净效果为 -1；菜单、撤销、退出、切后台/消失前统一 flush，重开取消挂起）；减局意图由 `WatchEightBallScorePresentation.subtractRackIntent` 生成（`adminAdjust`，守 `canAdjustRacks` 让局下限与终局不再减，兼容联动下发）；菜单新增「换边」（`watch_side_exchange` → `.exchangeSides`，联动白名单允许） |
| P2-3 | 本地手表黑八/九球 `team1SetScore/team2SetScore` 被写成比分本身 | `MatchRecordProjector` 对 `.eightBall` / `.nineBall` 统一写 `nil`（`isStandalone` 分支移除）；已核实手表本地列表 `usesPointScoreInList` 对黑八/九球均为 true，列表比分展示不受影响；同步更新 `M2ProjectorTests` 旧断言并补 `.watchLocal` 用例 |

### P1-2（联动 `manualEnd` 未写 `endedEarly`）复核后**不改代码**的说明

二次深挖代码确认：iOS 联动模式下，三块台球计分板的统一结束弹窗 `matchEndKind` 在 `matchEndLinkedLocked`（含 `watchSessionId != nil`）时**故意返回 `.referee`**（`EightBallScoreboardView.swift:595`、`SnookerScoreboardView.swift:1556`、`NineBallChaseScoreboardView.swift:1585`）：

- 按钮文案是「结束并保存」（`match_end_save_training`），**不是**「提前结束并保存」（`match_end_save_early`）；
- 手机本端在联动弹窗点保存时主动调用 `sessionStore.clearEarlyFinishRequest()`（刻意不置 `earlyFinishRequested`）。

因此「联动终局不写 `endedEarly`、按比分/积分定胜者」是 iOS 联动**既定的裁判终场产品设计**，并非漏读字段导致的 bug。若强行把 `payload.manualEnd` 转成 `endedEarly` 并清空胜者，反而会让手机联动弹窗点「结束并保存」后得到的战绩与手机本端预期相反。故 P1-2 保持现有联动裁判结算行为不变，并在本文档明确口径。

### 同步/新增测试清单

- `Packages/JifenCore/Tests/JifenCoreTests/M2ProjectorTests.swift`（九球/黑八本地无局分、九球全配置与斯诺克 `maxSets`/`servingSide` 键）
- `Packages/JifenCore/Tests/JifenCoreTests/WatchSportRegistryTests.swift`（麻将不入 registry）
- `jifenTests/PhoneWatchLinkServiceTests.swift`（追加 extension 测试：联动/本地九球战绩 ruleVersion 与 `setup(from:)` 回环、斯诺克 `maxSets`/`servingSide` 回环、逐杆/指定球 launcher 拒绝且不开联动会话、麻将 registry 与 FeatureFlag 双重拒绝）
- `jifenWatch Watch AppTests/WatchBilliardsInteractionTests.swift`（新增：黑八减局下限/终局边界、九球让杆确认分支计分验证、手表首页含台球不含麻将）

---

## 6. 遗留观察（不在本轮 P1/P2 范围内，未改动）

1. **普通篮球 / 三人篮球跨端差异**：鸿蒙手表首页有 `basketball` 和 `three_basketball` 本地入口（`jifen-hos/.../WatchHomeTab.ets:411,414`），iOS 手表无这两项本地入口、也无联动能力；且 iOS 手表 `WatchHomeItem` 与 `WatchSetupModels.swift` 顶部仍留有“篮球计分板保留给手机联动打开”的过期注释（实际手表已无该计分视图、路由或快照分支）。若后续希望 iOS 手表对齐鸿蒙的篮球本地入口，属于独立需求（需先补 `LinkedScoreboardSnapshot` / 视图或明确仅做本地篮球 reducer）。
2. **斯诺克自由球 / 额外红球 / 犯规连带红球**：手机支持 `special: "free"`、`"extraRed"` 与 `foulReds`，手表与鸿蒙手表均未提供对应面板（15 红常规进球/犯规路径一致，且手表「换手」在 reducer 中等价于「未进换手」）。
3. **手表九球本地面板无主动分项罚分/指定球奖励按钮**：本轮已确保本机专属规则不会误开联动；联动下手机端发起的 `penaltyFoul` 仍可通过快照正常同步到手表。
