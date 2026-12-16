# iOS 3.6 鸿蒙同步 · 分批执行总览

2026-12-16 · 配套审计：[ios-3.6-hos-parity-2026-12-16.md](ios-3.6-hos-parity-2026-12-16.md)。本文件只做排期与进度跟踪，开始时未改产品代码。

## 使用与断点续做规则

- **每批只做一个编号（Bxx）**，做完即在本文件改状态、补执行日志并单独提交；不要跨批混提交，也不要回滚工作区里已有的 237 个未提交改动。
- 新会话接手：先读本文件总览表 → 找第一个 `⬜` → 执行 `git status --short` 和 `git log --oneline -3` 确认现场 → 若上一批是 `🚧`，按该批的“断点”行继续，不重做已完成部分。
- 做到一半 Token 不够时：把该批改为 `🚧 进行中`，在“断点”里写清已改文件、未完成项、下一步命令，再结束。
- 每批固定收尾：相关单测通过 + 对应 UI/模拟器用例（涉及界面时）+ 如改动用户可见文案则走 `scripts/localization/localize.py` 目录生成并校验 + 更新本文件状态和日志。发布候选前另跑 `python3 scripts/verify_multi_score_release.py --simulator <UDID>`。
- 测试产物放仓库外：`python3 scripts/test_artifacts.py new-run <label> --active`，结束后 `finish`。不要直接改 `*.lproj` 的非手写语种。

## 总览表

状态：`⬜ 待开始` · `🚧 进行中` · `✅ 已完成` · `⏸ 暂缓`

| 批次 | 内容 | 类型 | 依赖 | 规模 | 状态 |
| --- | --- | --- | --- | --- | --- |
| B01 | 跨端房间回放兼容：斯诺克特殊进球、九球自定义罚分字段 | 修复/地基 | — | S | ✅ |
| B02 | 协同计分待确认操作持久化与幂等恢复 | 修复/地基 | — | M | ✅ |
| B03 | 普通台球计分房间（补齐 `billiards`，34/34） | 全新功能 | B01 | M | ✅ |
| B04 | 九球首局开球人选择 | 全新功能 | — | S | ✅ |
| B05 | 九球自定义罚分规则（黑九、名称、金额、收款方） | 全新功能 | B01 | M | ✅ |
| B06 | 九球逐杆记录与复盘（民间 4/6/9 球） | 全新功能 | B05 | L | ✅ |
| B07 | 掼蛋 / 升级多局系列赛（`cardSeries`） | 全新功能 | — | L | ✅ |
| B08 | UNO 多局系列赛（`unoSeries`） | 全新功能 | B07 的系列赛模型 | M | ✅ |
| B09 | 三人黑八与车轮战（先限个人本机） | 全新功能 | — | L | ✅ |
| B10 | 停止首页扫描自动归档其他有效会话 + 多草稿列表/详情 | 续赛缺口 | — | M | ✅ |
| B11 | 首页 10 天可见规则 + 隐藏/放弃分离与二次放弃校验 | 续赛缺口 | B10 | M | ✅ |
| B12 | 分段计时（排除离场时长） | 续赛缺口 | B10 | M | ⬜ |
| B13 | 斯诺克手机/手表收尾（末黑 7 分、房间撤销版本） | 补齐 | B01 | S | ⬜ |
| B14 | 双打发往手表前确认站位 | 补齐 | — | M | ✅ |
| B15 | 131 个文案键补译（44 个生成语言） | 补齐 | — | S | ✅ |
| B16 | 本地已实现未提交改动验收与提交（工具排序、开局记忆、斯诺克本地、跨年活动部分） | 验收/提交 | — | M | ✅ |
| B17 | 羽双 / 乒双专门引导动画 | 可选 | — | S | ✅ |

## 分组说明

- **第 0 组（B01–B02）**：体量小、直接影响比分正确性，且是 B03/B05/B06/B13 的协议前提。不想先做修复时可把 B01 并入 B03 一起做，但不要跳过。
- **第 1 组（B03–B09）**：完全没做的新功能，按“改动小、独立可验收”排前，棋牌与三人台球排后。每项都要覆盖规则、撤销、草稿/续赛、旧记录、复盘、投屏六条线中适用的部分。
- **第 2 组（B10–B12）**：未完赛生命周期，缺口大且涉及用户数据，单独成组，不与新玩法混做。
- **第 3 组（B13–B17）**：已有部分实现的收尾与验收，可穿插在第 1 组之间做。

## 分批详情

### B01 跨端房间回放兼容
- 现状：iOS `PotBall` 解码只读 `points`，不读 `special`；九球回放未取 `penaltyAmount/penaltyReceiver/blackNine/penaltyName`，犯规固定付给下一位。
- 落点：`jifen/Core/CloudSync/NativeRoomCueRules.swift`、`NativeRoomNineBallRules.swift`、`Packages/JifenCore/Sources/ScoreCore/s2/NineBallChaseTransfers.swift`、`SnookerScoreboard.swift`、`jifen/Core/CloudSync/CoScoringSession.swift`。
- 完成条件：同时兼容鸿蒙与 iOS 两种写法；普通进球/自由球/同杆多红后紧接彩球可回放；九球四人局 A 犯规每人收 4 回放为 −12/+4/+4/+4 且下一杆轮转正确；无法解释的事件提示并限制写入，不静默算错。
- 验收：JifenCore 单测新增跨端夹具；比对实时快照、完赛明细与第 257 次操作；`swift test --package-path Packages/JifenCore`。
- 完成（2026-12-16）：`PotBall` 兼容 `special`（extraRed / free），`PotBallAsSide` 保持；九球新增 `NineBallPenaltyReceiver` 与 `penaltyFoul` 意图，按鸿蒙规则结算 next/prev/all/opposite、黑九仅限开球人、旧规则走 actor 计分；房间 `ChaseEvent/ChaseTransfer` 读取 `penaltyAmount/penaltyReceiver/blackNine`，`penaltyName` 写入记录 `operationPayload`；时间线无法回放时 `timelineUnreadable` 拦截写入并在原生板显示只读提示；新增文案 `co_score_replay_blocked` 并补齐 47 个语言资源。未做实房联调。
- 断点：已完成。

### B02 协同计分待确认操作持久化
- 现状：iOS `CoScoringSession` 恢复数据有已确认比分，篮球/S1/专项待确认项在内存，杀进程后丢失。
- 落点：`jifen/Core/CloudSync/CoScoringSession.swift`、`NativeRoomProjectBridge.swift`、各计分桥接层。
- 完成条件：统一三种桥接层恢复约定；模拟“服务端未收到”和“已收到但确认丢失”，杀进程重进只计一次；切号、换项目、撤权、换席、终局不重发旧操作；无法判断时保留核对入口。
- 验收：模拟器杀进程用例 + 单测；相关房间 UI 回归。
- 完成（2026-12-16）：新增 `CoScorePendingJournal.swift`（每账号一份 JSON，按 account/room/role/seat/protocol/projectStartRevision 绑定，原子写入，最多 2 条：原始 head + 累计 tail，非法/重复 opId 直接拒绝）；`CoScoringSession` 统一 pending 身份、保存、发送、清理与确认结算；篮球、S1、专项（NativeRoomProjectBridge）三种桥接都在首次发送前落盘，重启后以原 opId/expectedRevision/payload 重发，确认丢失时由服务端 opId 幂等结清，且不重放 reducer；恢复的冻结提交遇到他端改动时进入 `recoveryConflict`，暂停编辑并保留「待确认的计分」核对入口（放弃本地待确认 / 已核对）；切号、换项目、撤权、换席、终局清除日志，不重发旧操作。新增 `co_score_pending_review_title/message/discard/done` 四个文案，en、zh-Hans、zh-Hant + 44 个生成语言。
- 验收（2026-12-16）：新增 `CoScoringPendingJournalTests` 10 个通过（日志身份/校验、篮球「服务端未收到」重启同 opId 重发、「已收到但确认丢失」重启只计一次、冲突核对后放弃、切号/换项目/撤权/换席/终局清理、S1 与专项桥接恢复）。回归：`CoScoringProtocolTests`、`CoScoringS1ProtocolTests`、`LocalizationIntegrityTests`、`NativeCueRoomTests`。未跑真机/实房，模拟器杀进程用例需后端联调（本地无 E2E 服务）。
- 断点：已完成。

### B03 普通台球计分房间
- 现状：iOS 本地自由计分已有，房间项目清单缺 `billiards`；鸿蒙新局不设目标，只对旧数据有效 `winningScore` 恢复抢局。
- 落点：`CoScoringProtocol.swift`、`CoScoreS1Protocol.swift`、`NativeSpecialtyRoomCatalog.swift`、`NativeRoomCueRules.swift`、`CoScoringRoomViews.swift`、`BilliardsScoreboardView.swift`、`BilliardsSessionStore.swift`。
- 完成条件：选择项目、板内邀请、只读、恢复、投屏、记录全链路；新局自由计数，旧局有明确目标才抢局，黑八独立不变。
- 验收：模拟器建房/加入/恢复/投屏；与鸿蒙实房联调（或按协议夹具）核对回放。
- 断点：—

### B04 九球首局开球人选择
- 现状：iOS 已有 `nineBallBreakerPlayer` 字段和手动菜单，缺新局规则版本 ≥2 时的进板选人流程（点人、随机、沿用、点球杆再选）。
- 落点：`NineBallSetupDialogView.swift`、`NineBallChaseScoreboardView.swift`、`SportsSetupDraft.swift`、`ResumeSessionLifecycle.swift`。
- 完成条件：仅新局触发一次；续赛、小组、房间、手表联动不重复弹；记录正确保存与回放。
- 验收：设置/记录单测 + 模拟器新局/续赛路径。
- 断点：—

### B05 九球自定义罚分规则
- 现状：iOS 只有一般犯规分，没有黑九、罚分名称、金额、收款方（上一家/下一家/所有人/对家）。
- 落点：`Packages/JifenCore/Sources/ScoreCore/s2/NineBallChaseTransfers.swift`、`NineBallChaseScoreboardView.swift`、`NativeRoomNineBallRules.swift`、`NineBallRulesView.swift`、记录详情。
- 完成条件：本地规则、结算守恒、改判/撤销重算、下一局开球推导、房间读写与投屏一致；旧记录兼容。
- 验收：JifenCore 单测覆盖四种收款方与多人收支守恒；房间夹具回放；模拟器核验。
- 完成（2026-12-16）：新增 `NineBallPenaltyRules`（enabled/black/link/value/receiver，兼容鸿蒙 JSON）与 `NineBallPenaltyItem`（名称≤10、金额 1…99、收款方校验与 upsert）；`NineBallChaseConfig.penaltyRules` 可选字段，旧记录解码为 nil；设置页新增罚分规则面板（黑九开关、来源/固定分、收款方、常用自定义罚分本机持久化），规则说明展示当前罚分设置；计分板玩家操作面板新增「罚分」入口，面板支持黑金九/自定义/常用项、按规则计算黑九分值、四种收款方与多人预览，提交走 `.penaltyFoul` 并写入 `penaltyName`，黑九按规则版本与开球人/本局进度限制；本地记录动作 `nine_ball_penalty_foul` 与详情标题展示罚分名称与每人变化；房间标签读写 `labels.penaltyRules`，新增 `.nineBallPenalty` 动作与 `penaltyAmount/penaltyReceiver/blackNine/penaltyName/expectedRoundNumber/expectedBreakerPlayer` 线格式，回放校验规则禁用与黑九限制；本地与房间投屏快照均带 `chasePenaltyRules`；记录配置/续赛快照保存 `nineBallPenaltyRules/chasePenaltyRules`；新增 26 条文案，en、zh-Hans、zh-Hant + 44 个生成语言。
- 验收（2026-12-16）：JifenCore 全量 483 个测试通过（新增 `NineBallPenaltyRulesTests` 7 个，覆盖配置兼容、黑九分值来源、自定义罚分校验/合并、2/3/4 人四种收款方收支守恒、罚分后局号/开球人与下一局开球推导、黑九限制、撤销后改判）；`NativeCueRoomTests` 新增房间标签读写/黑九限制/记录 payload/投屏字段用例并通过；受影响 app 测试集合 360 个全部通过；`localize.py validate --all --require-reviewed --check-resources` 无阻塞。未做真机/实房联调与模拟器手动点按核验。
- 断点：已完成。

### B06 九球逐杆记录与复盘
- 现状：无逐杆模型；iOS 详情只能解释部分转分。
- 落点：`ScoreCore/s2` 新逐杆模型、`NineBallChaseScoreboardView.swift`、`ScoreboardRecordDetailPage.swift`、`ScoreActionProjector.swift`、草稿/续赛序列化。
- 完成条件：民间 4/6/9 球逐杆记录（球号、每杆动作）、纠正与撤销、每局收支、逐杆详情、草稿与旧记录兼容。
- 验收：JifenCore 单测 + 记录详情 UI 回归；含撤销后链路重算。
- 完成（2026-12-16）：新增 `NineBallShot` / `NineBallShotRules` 逐杆模型（4/6/9 球号表、桌面重放、目标球、金牌/小金/黑八/普通胜推断、每杆校验与 `chaseShot` payload 编解码），`NineBallChaseConfig.shotBallCount` 仅接受 4/6/9，旧配置解码为 nil；民间非小组开局新增逐杆模式开关与球数选择，记录/续赛/投屏配置保存 `nineBallShotBallCount/chaseShotBallCount`，规则说明补充提示，房间与小组清空逐杆模式；计分板新增逐杆面板（球号栏、多选进球、未进、纠正击球人/开球人、让杆、获胜类型与付款人/收支预览、犯规转入罚分面板并附带逐杆、每局收支与逐杆详情、撤回最后一杆），纯逐杆动作写入本地时间线并持久化/续赛恢复，计分动作通过 payload 附带 `chaseShot`，撤销后按剩余逐杆重放桌面与击球人，黑九限制按逐杆桌面判定；记录详情标题支持 `nine_ball_shot_` 前缀并显示球号与动作摘要；新增 30 条 B06 文案并补齐遗漏静态键 `ok`、`scoring_room_room_link`，覆盖 en、zh-Hans、zh-Hant 与 44 个生成语言。
- 验收（2026-12-16）：JifenCore 全量 488 个测试通过（新增 `NineBallShotTests` 5 个，覆盖球号/配置兼容、桌面重放与纠正、胜型推断、逐杆校验与 payload 解码、撤销后链式重算）；app 构建通过，受影响 app 测试集合 306 个通过（含 `ScoreboardRecordV4Tests` 108、`LocalizationIntegrityTests` 38 及新增 `nine_ball_shot_` 记录标题断言）；`localize.py validate --all --require-reviewed --check-resources` 无阻塞。未做真机与模拟器手动逐杆点按核验。
- 断点：已完成。

### B07 掼蛋 / 升级多局系列赛
- 现状：已有每手结算与升降级，无同场续开下一大局、胜局统计、达标/约定/未结区分、系列赛续赛与复盘。
- 落点：`jifen/Features/Scoreboard/Cards/Guandan/`、`Cards/Shengji/`、`Records/ScoreboardRecordDetailPage.swift`、`ScoreboardRecordManager.swift`、投屏视图。
- 完成条件：系列赛模型贯通开局、每局结算、续赛、记录详情、投屏复盘；旧单局记录可读。
- 验收：单测 + 模拟器多局流程 + 投屏检查。
- 完成（2026-12-16）：在 `ScoreCore/s2` 新增 `CardSeries` 模型与规则（`CardRound` / 达标·约定·未结 / 过A胜局 / 序号范围 / 草稿剔除未结局 / 旧字段容错解码），供 B08 复用；新增 `CardSeriesSupport` 共享复盘对话框（过A：结束系列赛/下一局/撤销上一手；手动结束：保留/不计或计入领先方胜局/确认结束）；掼蛋/升级接入同场多局：过A结算弹系列赛对话框、下一局保留同记录并清空撤销栈与手牌现场、手动结束按当前局选择是否计胜、撤销/重置/新局清理系列赛状态；`GuandanResumeState`、升级 `stateSnapshot` 与记录 `extraData` 持久化 `cardRounds`、`cardPendingPass`、`cardSeriesAward/cardSeriesFinalized`，续赛恢复已完成局并在未决局时重开对话框；系列赛 ≥2 局时结算弹窗与记录使用胜局比分与胜者；投屏快照带 `leftSets/rightSets`、胜局明细与 `cardRound`；记录复盘优先按 `extraData.cardRounds` 分节展示每局与胜负，旧单局记录仍走原动作分组；新增 14 条文案覆盖 47 语言。
- 验收（2026-12-16）：JifenCore 全量 492 个测试通过（新增 `CardSeriesTests` 4 个：未结/过A/胜局、末动作排除与领先计胜、草稿剔除未结局、旧字段解码）；app 构建通过，`CardSeriesParityTests` 3 个（投屏胜局与局号、按 `cardRounds` 复盘、续赛字段编解码）、`CardResumeAndWinnerIdentityTests` / `LocalScoreboardDisplayStateTests` / `LocalizationIntegrityTests` 合计 107 个通过；`localize.py validate --all --require-reviewed --check-resources` 无阻塞。未做真机与模拟器手动多局点按/投屏目视核验。
- 断点：已完成。

### B08 UNO 多局系列赛 ✅
- 现状：UNO 有目标分和每手积分，无系列赛（复用 B07 模型）。
- 落点：`jifen/Features/Scoreboard/MultiScore/MultiScoreboardView.swift`、`MultiScoreSetupDialogView.swift`、记录与投屏。
- 完成条件：同 B07，并保留 UNO 现有目标分玩法。
- 验收：单测 + 模拟器多局流程。
- 断点：—
- 完成：Core 新增 `UnoSeriesState`/`UnoSeriesRules`（对齐鸿蒙 `unoSeries.ts`，单局看积分、多局有胜者后看胜局、无胜者保留累计积分）；本地 UNO 达标弹出系列赛面板（下一局清零保留目标分/累计手数与胜局、结束并结算、撤销本局），手动结束/按积分结算可选择保留或按积分计胜局；状态快照、撤销条目、`extraData.unoSeries`/`winnerPlayerIds`/玩家 `playerId`、续赛与旧快照兼容、投屏终局胜局/积分与局号+目标徽标、记录复盘多局分节、GameOver 面板系列赛标题与 “UNO · 胜局” 标签；保留原目标分与手牌结算玩法。未改动设置页（目标分入口已存在）。

### B09 三人黑八与车轮战 ✅
- 现状：完全未做（抽签、花色/号码分配、犯规与奖分、开球音效、专用台面、投屏、草稿、个人战绩与两两交手）。
- 落点：`Features/Scoreboard/Sports/Billiards/`、`Features/Home/Components/SportsSetupDialogView.swift`、`SportsSetupDraft.swift`、记录/战绩统计、投屏。
- 完成条件：先限个人本机（从本机黑八进入），三席身份与统计完整；房间、小组、协同暂不开放；旧黑八不受影响。
- 验收：单测 + 模拟器完整一局 + 记录/投屏检查。
- 断点：—
- 完成（2026-12-16）：`ScoreCore/s2/ThreePool.swift` 新增 `BilliardsRotationRules`、`ThreeEightRules`（字段缺失回退、随机分组强制按顺序、首位积分限 2/3、奖励 0…99）、`ThreeShot`/`ThreeAction`、`RotationMatch`（固定 0…2 座、留台/开球规则、局末待确认、撤销、结束、统计、流水与恢复）及 `ThreeEightMatch`/`ThreeRack`（分组五球随机抽球与正负号球、每席 5 球、名次积分与第二名、犯规退球/扣分、花色计分、换手换色、自由球指定花色、旧 SOLIDS/STRIPES 定色、首进者/下一席清台奖励、先手/轮换黑八、撤销/下一局/指定开球/结束、流水重放与非法恢复拒绝）。本机黑八设置新增玩法（抢局/车轮战/三人黑八）、第三位玩家输入与两组规则面板；房间/小组/协同保持仅抢局，旧双人黑八视图与设置路径不变。新增 `ThreePoolScoreboardView`：三席比分/身份、车轮战选胜者与下一局轮休开球预告、三人黑八抽球/分组/花色/犯规/黑八/清台操作、撤销、局末指定下局开球与结束、再来一场、记录详情入口、分享、投屏快照（三席 + 终局胜者）与本地草稿保存/续赛恢复；记录写 `billiardsMode`、`playerCount:3`、`players` 三席、规则 JSON、`threePoolActions`、`stateSnapshot`，终局写 `winnerPlayerIds` 与参与者索引胜者；`ScoreboardRecordConfiguration` 可还原设置，记录解析与 `PersonalRecordAdapter` 支持三席身份/统计；`SportsSetupDraft` 支持三席与规则往返。新增 73 条文案补齐 en/zh-Hans/zh-Hant 与 44 个生成语言目录。未做真机与模拟器手动点按/投屏目视核验。
- 验收（2026-12-16）：JifenCore `ThreePoolTests` 6 个通过（规则回退、车轮战局末/轮休/开球/撤销/结束/恢复、随机五球整局与推进/撤销/结束/恢复、第二名胜出与犯规退球、花色换手换色/自由球/清台奖励、非法流水拒绝）；app 构建通过；`SportsSetupDraftTests` 全部通过（含新增三席设置往返与记录三席/规则还原）；`localize.py validate --all --require-reviewed --check-resources` 无阻塞。

### B10 停止自动归档 + 多草稿列表/详情 ✅
- 现状：`HomeTab.swift` 选好一场后仍处理更早普通会话；`ScoreboardRecordManager` 过滤历史状态，详情“再来一场”是新比赛，缺多草稿入口。
- 落点：`jifen/Features/Home/HomeTab.swift`、`jifen/Features/Records/ResumeSessionLifecycle.swift`、`ScoreboardRecordManager.swift`、`ScoreboardRecordDetailPage.swift`、`PersistenceCore.swift`。
- 完成条件：首页不再自动归档其他有效个人会话；记录列表可见完整草稿，详情可继续原场或结束；已完赛统计排除草稿；旧云草稿与未知格式只读；小组与 Watch 保护不变。
- 验收：A/B 两场交替续赛、49 小时、改备注等夹具单测 + 模拟器。
- 完成（2026-12-16）：`PersistenceCore` 新增同步摘要读取 `ResumeSessionRepository.liveSummariesSync`；`AbandonedResumeRecordBuilder.buildDraft` 把当前格式的本地快照投影为草稿（不写入历史文件库）；新增 `DraftRecordSupport.swift`：草稿备注覆盖层 `DraftRecordNoteStore`（结束/完赛保存时并入正式记录并清理）、`ResumeDraftRecordLoader`（未知/损坏版本保留只读行，旧云草稿按 `nativePayload.status == draft` 识别为只读）、`ScoreboardDraftList` 合并已完赛与本地草稿（已完赛同 ID 优先）；`ScoreboardRecordSummary` 新增向后兼容的 `status/readOnlyDraft/lastProgressAt` 字段与解码；`ScoreboardRecordsViewModel` 分离已完赛 `records` 与列表 `listRecords`，监听 resume 仓储变更；记录列表行与详情显示「未完赛」，个人统计条数与项目数排除本地/旧云草稿；草稿详情提供「继续原场」（跳转原续赛会话）与「结束」（确认后归档为历史记录并移除续赛），旧云草稿、损坏或未知格式草稿只读并隐藏编辑/结束/继续；`HomeResumeSessionScanner` 不再归档或放弃任何普通个人草稿，仅保留小组活跃会话与 Watch 本地会话的过期清理路径。新增 6 条文案（`record_list_unfinished_label`、`record_draft_continue/finish/finish_title/finish_message/readonly_hint`）补齐 en、zh-Hans、zh-Hant 与 44 个生成语言目录。未做真机与模拟器手动点按核验。
- 验收（2026-12-16）：`ResumeSessionLifecycleTests` 21 个通过（含 A/B 两场交替续赛且都保持可续、49 小时个人草稿不归档、草稿备注覆盖层与经 `ScoreboardRecordManager.updateRecordNote` 改写且不生成历史记录、损坏快照只读展示与旧云草稿识别、旧摘要 JSON 解码为已完赛、小组/过期小组与个人保留语义）；`ScoreboardRecordV4Tests` 108 个与 `LocalDataResetCoordinatorTests` 全部通过；`PersonalRecordsTransportTests`、`PersonalRecordAccessPolicyTests` 40 个通过；app 构建通过；JifenCore 496 个通过；`localize.py validate --all --require-reviewed --check-resources` 无阻塞。
- 断点：—

### B11 10 天可见 + 隐藏/放弃分离 ✅
- 现状：iOS 从开赛起算 48 小时归档；无独立隐藏；二次放弃未完整校验进度。
- 落点：`HomeTab.swift`、`ResumeSessionLifecycle.swift`、`PersistenceCore.swift`、相关文案。
- 完成条件：从最近一次有效进度起 10 天内首页显示最近一场，满期仅隐藏仍可从记录继续；隐藏与放弃分开，3 秒内复核同场/同进度/同操作，新增进度可重新显示。
- 验收：第 10 天边界、隐藏后再记分、同场进度变化后二次放弃、跨夜两段各 15 分钟共 30 分钟。
- 完成（2026-12-16）：新增 `HomeUnfinishedRules.swift`：`HomeUnfinishedRules`（10 天窗口按最近一次有效进度计算，正好满 10 天仅隐藏；持久化 `home_hidden_unfinished_record` 的稳定场次 ID 与进度，仅同场更新进度后重新显示）、`DraftProgressClock`（`lastProgressAt` 优先，其次最后有效进度动作；跳过 `abandoned_snapshot` 检查点，查看/改备注不续期）、`PendingUnfinishedClose` 二次关闭 3 秒内校验同场/同进度/同操作、`PlaySegmentClock` 分段累计（离场不计时、跨夜连续仍为一段，为 B12 记录展示提供基础）。`UnfinishedGameSummary` 记录候选最近有效进度；`HomeTab` 加载候选时应用 10 天与隐藏状态（过期/隐藏只隐藏入口，不删除快照，仍可从记录继续），关闭前先区分「隐藏」（有进度、有备注或未知/损坏数据安全保留）与「放弃」（仅空白无笔记会话走归档清理），首次点击记录待确认状态，3 秒内二次点击不匹配时改为新的待确认而不是执行。`ResumeDraftRecordLoader.closeAction` 与草稿摘要 `lastProgressAt` 改用有效进度时钟。沿用现有文案，无新增本地化键。
- 验收（2026-12-16）：`ResumeSessionLifecycleTests` 27 个通过（含第 10 天边界前后、查看/改备注不续期、隐藏后新进度重新显示、不同场次互不影响、3 秒内同场/同进度/同操作二次关闭、空白丢弃与有进度/备注/损坏数据隐藏、跨夜两段各 15 分钟共 30 分钟与跨午夜连续一段）；app 构建通过；未做真机与模拟器手动点按核验；B12 还需把分段时长接入记录详情与各计分板保存。
- 断点：—

### B12 分段计时 ✅
- 现状：局分概览只展示比分，时长仍按首尾相减。
- 落点：`jifen/Features/Records/RecordSegmentOverview.swift`、`RallySessionStore.swift`、`MultiScoreboardView.swift`、`ResumeSessionLifecycle.swift`。
- 完成条件：按实际打球时间分段累计，续赛排除离场时长；旧记录回退首尾相减。
- 验收：单测 + 记录详情显示检查。
- 完成（2026-12-16）：新增 `PlaySegmentSupport.swift`：`PlaySessionTimeline` 校验分段并按 `activeMs` 累计、跨天判断与续赛分隔线、旧记录无分段回退 `duration` 或首尾相减；`PlaySessionTracker` 记录续赛与前后台时钟；`PlaySessionRecordPreparer` 对齐鸿蒙分段规则（续赛新段排除离场、无进度保存不延长、未变化保存不重复计时，小组/Watch/协同记录不重算）。`ScoreboardLifecyclePersistence` 与 `FinishedSessionCommitCoordinator` 保存前统一准备 `extraData.sessionVersion/lastProgressAt/playSegments` 与时长；`MultiScoreboardView` 续赛恢复绑定时钟并在保存前计算；`RallySessionStore` 恢复绑定时钟并完赛记录写入分段；`ResumeSessionLifecycle` 归档记录写入分段；`ScoreboardRecordDetailPage` 概览显示有效实打时长，多段或跨天时显示累计实打时间入口与分段明细弹窗；`ScoreboardLaunchView` 恢复时绑定续赛时钟并响应前后台切换。新增文案 `match_session_time`，补齐 en、zh-Hans、zh-Hant 与 44 个生成语言目录及资源。未做真机与模拟器手动点按核验。
- 验收（2026-12-16）：`ResumeSessionLifecycleTests` 30 通过（跨周 106+30 分钟分段累计与无进度保存不延长、续赛完赛排除 1 天离场只计 10+15 分钟、旧记录无分段回退首尾相减、非法分段拒收）；`ScoreboardRecordV4Tests` 108 与 `LocalizationIntegrityTests` 38 通过；app 构建通过；`localize.py validate --all --require-reviewed --check-resources` 无阻塞。
- 断点：—

### B13 斯诺克手机/手表收尾 ✅
- 现状：本地核心与手机已加合法进球、自由球、同杆多红、末黑罚 7；手表 `WatchSnookerScoreView.swift` 仍列 4–7；房间撤销在 iOS 关闭。
- 落点：`Packages/JifenCore/Sources/ScoreCore/s2/SnookerScoreboard.swift`、`SnookerScoreboardView.swift`、`jifenWatch Watch App/Scoreboard/WatchSnookerScoreView.swift`、房间桥接。
- 完成条件：手表末黑只展示 7 分，实罚、平分重摆、单杆清零、下一局、撤销、旧存档与手机互控通过；房间撤销以服务端版本为准，不撤掉他人新提交。
- 验收：JifenCore 单测 + 手表模拟器 + 手机互控用例。
- 完成（2026-12-16）：手表 `WatchSnookerFoulOptions` 在末黑阶段只展示 7 分罚球选项；`SnookerReducer.adminCorrect` 补齐当前局号与双方局分归一下限；手机 `SnookerScoreboardView` 接入 `canPot` 合法球限制、自由球/同杆多红入口、末黑只展示 7 分、房间撤销改走 `.snookerUndo(expectedVersion:)`；`CueRoomRules` 记录撤销要求服务端版本匹配，撤销时移除时间线末条并从 `replaySeedState` 重放，旧版本撤销直接拒绝不会撤掉他人新提交；`SpecialtyAction` 新增版本化撤销动作。
- 验收（2026-12-16）：JifenCore 全量 496 测试通过；`NativeCueRoomTests` 13 通过（含房间撤销版本校验、重放状态恢复、过期撤销拒绝且保留他端新提交）；手表模拟器 `WatchSportsSetupTests.testWatchSnookerFinalBlackOnlyOffersSevenPointFoul` 通过，watch app 构建通过；未做真机与双机实房联调。
- 断点：—

### B14 双打发往手表前确认站位 ✅
- 现状：iOS 进入本机计分板后才确认，传表前可选站位未对齐。
- 落点：`jifen/Features/Scoreboard/Sports/Rally/RallyScoreboardView.swift`、`DoublesRotation.swift`、手表联动发送逻辑。
- 完成条件：开赛或发往手表前确认；手机、手表、外显使用同一原始阵容与换位参数；排除已联动、恢复、协同板；覆盖右队先发、两侧换人、换场、只确认未得分。
- 验收：单测 + 手机/手表模拟器联动。
- 完成（2026-12-16）：`SportsSetupDialogView` 在羽毛球、乒乓球、匹克球双打点击「在手表开始」时先弹出 `BadmintonOpeningCourtDialog` 确认站位，确认结果写入 `SportsSetupResult.doublesOpeningCourt`；`SportsSetupWatchSessionLauncher.rallyInitialState` 在下发前应用同一站位（发球/接发槽位、两侧换人、换场与重放基线）；`RallySessionStore` 接收确认站位，手表联动开局时手机本机与外显共享同一初始阵容和换位参数；本地开赛仍由计分板内站位确认，已有联动、恢复草稿、协同板和单打不弹；`BadmintonOpeningCourt` 支持 Codable 往返。
- 验收（2026-12-16）：`BadmintonOpeningCourtTests` 17 通过（羽/乒/匹双打全部发球方、两侧换人、换场、右队先发、只确认未得分、原始阵容不变、无确认回退、单打/其他项目不应用、设置结果往返）；`PhoneWatchLinkServiceTests` 39 与 `SportsSetupDraftTests` 36 通过；app 构建通过；未做真机与双机手动联动。
- 断点：—

### B15 131 个文案键补译 ✅
- 现状：`scoring_room_` 60、`co_score_` 41、`random_team_` 10、`court_` 10、`badminton_opening_` 10 个键在 44 个生成语言中全部等于英文。
- 落点：`scripts/localization/catalogs/*.jsonl`、`jifen/Resources/en.lproj`。
- 完成条件：逐键判断专名与需翻译项，只改目录并运行 `localize.py` 生成；`validate --locale <id> --require-reviewed` 通过；Swift 单测键集合与占位符一致。
- 验收：`python3 scripts/localization/localize.py validate ...` + 本地化单测。
- 完成（2026-12-16）：实际核对 `scoring_room_` / `co_score_` / `random_team_` / `court_` / `badminton_opening_` 前缀下共 132 个全英文回退键；44 个生成语言的 `scripts/localization/catalogs/*.jsonl` 全部按语言完成母语化翻译（保留 `%d`、`%@` 占位符与 `iScoreboard` 产品名），状态置为 `reviewed` 并记录 B15 备注；运行 `localize.py promote` 重新生成对应 `jifen/Resources/*.lproj/Localizable.strings` 与附带资源。仅少量语言对 Host、Offline、Net、Serve 等既有借词保留英文同形。
- 验收（2026-12-16）：`python3 scripts/localization/localize.py validate --all --require-reviewed --check-resources` 通过（44 个生成语言 blockers=0）；`LocalizationIntegrityTests` 38 通过。
- 断点：—

### B16 本地未提交改动验收与提交 ✅
- 现状：工作区已有工具排序、开局设置记忆、斯诺克本地、跨年活动部分等本地实现，尚未提交、未验收。
- 落点：当前 `git status` 中相关源码与 `scripts/localization/catalogs/`。
- 完成条件：逐项核对行为与审计描述一致，补齐单测（工具跳转失败不计数、预设/预约/房间不被记忆覆盖），按主题拆成独立提交。
- 验收：`swift test --package-path Packages/JifenCore`、`jifen` scheme 构建与相关单测/UI 用例。
- 完成（2026-12-16）：
  - 开局记忆：补齐 `SetupChoices.swift` 与 `SetupChoicesTests.swift` 及工程引用；显式 setup（预设、预约、房间、小组默认规则）优先于本机记忆，`SportsSetupDialogView` 与 `NineBallSetupDialogView` 仅在无 `initialSetup` 时读取记忆；记忆不再保存站位、联动与名单；小组台球规则按项目记忆。
  - 工具排序：`HomeToolUsage` 仅在工具目标页实际出现时记录一次打开，跳转失败不计数；首页与工具页共用记录器。
  - 斯诺克本地：对齐 `ScoreboardCatalogTests` 初始红球合法进球与记录 operationCode 断言。
  - 跨年活动：`NewYearLifetimeOffer` 提供窗口/价格资格判断与周末活动互斥，首页在跨年窗口内不再展示周末活动；补充窗口边界、价格边界、周末占位与显式 setup 优先级单测。
  - 其余非 B16 的工作区本地改动（主题对比度、房间/投屏 UX、九球横竖屏、随机配对、VIP 社区等）未混入本批提交，保留在工作区。
- 验收（2026-12-16）：`SetupChoicesTests` 3、`WeekendMembershipTests` 6、`ScoreboardCatalogTests` 108、`NativeCueRoomTests` 10、`GroupBilliardsTests` 15、`BookingStartPersistenceTests` 13、`SportsSetupDraftTests` 36 通过；`swift test --package-path Packages/JifenCore` 496 通过；app 测试构建通过；未做 StoreKit 沙盒与真机 UI 验收。
- 断点：—

### B17 羽双 / 乒双专门引导动画（可选）✅
- 现状：iOS 有常规提示，无专门动画。
- 落点：`jifen/Features/Scoreboard/UsageHintAnimation/UsageHintAnimatedPages.swift`。
- 完成条件：补两套动画并接入现有首次提示节奏，不改变已有动画触发条件。
- 验收：模拟器首次进入对应玩法可见。
- 完成（2026-12-16）：`UsageHintAnimatedPages` 新增 `.badmintonDoubles` 与 `.pingpongDoubles` 页面并接入现有首次提示节奏；`HintAnimationModel` 增加双打换位/发球轮转/金色闪烁帧状态，`HintAnimationPlayerView` 增加 `DoublesMiniScoreboard` 渲染左右各两名队员、局分、换位姓名、金色闪光与发球行指示；新增 `hint_score_doubles`、`hint_doubles_serve`、`hint_doubles_serve_body`、`hint_badminton_flash`、`hint_badminton_flash_body` 文案并补齐 en、zh-Hans、zh-Hant 与 44 个生成语言。
- 验收（2026-12-16）：`ScoreboardUsageHintTests` 20 通过；app 构建通过；`localize.py validate --all --require-reviewed --check-resources` 通过（44 个生成语言 blockers=0）；未做模拟器人工逐页视觉检查。
- 断点：—

## 暂缓 / 不做清单（不占批次）

| 项 | 处理 |
| --- | --- |
| 斯诺克抬头限免三场 | 暂缓，避免收紧现有免费权益 |
| 九球逐杆限免三场 | 可随 B06 另定试用策略，不阻塞 B06 |
| 跨年活动自动弹窗 / 首次引导 | 保留优惠入口，慎加自动强弹；随 B16 只验收已有部分 |
| 房间取消项目搜索 | iOS 保留搜索 |
| 黑八默认抢 3、快捷档位调整 | 保留用户习惯和历史设置 |
| 应用评价邀请策略 | 保留 StoreKit 机制，不照搬触发逻辑 |
| 鸿蒙折叠屏、轻量手表适配 | 不移植 |
| 麻将相关修改 | 独立评估，不并入 3.6 |

## 执行日志

| 批次 | 日期 | 提交 | 验证结果 | 备注 |
| --- | --- | --- | --- | --- |
| B01 | 2026-12-16 | `b4cdc50c` | JifenCore 474 单测通过；NativeCueRoomTests 11 通过；ScoreboardCatalog/BookingStartPersistence/ResumeSessionLifecycle 124 通过；`localize.py validate --all --require-reviewed` 通过 | 已按批次规则单独提交；斯诺克特殊进球、九球罚分回放、不可回放时间线只读拦截、新增文案 47 语言 |
| B02 | 2026-12-16 | `4c36976e` | `CoScoringPendingJournalTests` 10 通过；`CoScoringProtocolTests`、`CoScoringS1ProtocolTests`、`LocalizationIntegrityTests`、`NativeCueRoomTests` 回归通过；`localize.py validate --all --require-reviewed` 无阻塞 | 待确认操作日志 + 三桥接幂等恢复 + 核对入口 + 4 文案 47 语言；已按批次规则单独提交 |
| B03 | 2026-12-16 | `1a2fa791` | JifenCore 475 通过；`CoScoringS1ProtocolTests` 18 通过（含台球新局/旧局 `winningScore` 夹具）；`CoScoringProtocolTests` 18、`GroupBilliardsTests` 15、`SportsSetupDraftTests` 34 通过 | 台球接入 S1 线项目协议（34/34）；新局自由计数，旧局仅有效 `winningScore`（1…99）恢复抢局并自动结束；板内邀请/房间读写/投屏/记录链路；未做真机联调 |
| B04 | 2026-12-16 | `ed40a66a` | JifenCore 476 通过（新增开球人 reducer/Codable 用例）；app 构建与 `CoScoringS1ProtocolTests` 18 通过；`localize.py validate --all --require-reviewed --check-resources` 无阻塞 | 新局规则 v2+ 进板 1.2s 弹首局开球人选择（点人/随机/沿用/点球杆再选）；续赛、小组、房间、手表联动不弹；`setOpeningBreaker` 同步更新 initialBreakerPlayer，重置后沿用；3 文案 47 语言 |
| 修复 | 2026-12-16 | `bed6d5b3` | 4 个混合 Swift 文件语法检查通过 | 修复 B02–B05 分块暂存导致的 `CoScoringSession`、`CoScoringRoomViews`、`NineBallChaseScoreboardView`、`NineBallSetupDialogView` 源码错位，并将未提交改动留在工作区 |
| B05 | 2026-12-16 | `170e6335` | JifenCore 483 通过（新增罚分规则 7 用例）；`NativeCueRoomTests` 新增罚分房间读写/黑九/记录/投屏用例；受影响 app 测试集合 360 通过；`localize.py validate --all --require-reviewed --check-resources` 无阻塞 | 罚分规则模型与设置/规则说明/计分板面板、黑九限制、四人收支守恒与撤销改判、房间标签与线格式读写、记录与投屏字段、旧记录兼容；26 文案 47 语言；未做真机/实房与模拟器手动核验 |
| B06 | 2026-12-16 | `52e8f35c` | JifenCore 488 通过（新增逐杆 5 用例）；app 构建通过；受影响 app 测试集合 306 通过；`localize.py validate --all --require-reviewed --check-resources` 无阻塞 | 逐杆模型与配置兼容、民间 4/6/9 逐杆面板、纠正/让杆/获胜/犯规衔接、撤销与时间线持久化、每局收支与逐杆详情、记录标题；30 文案 + 2 个遗漏静态键覆盖 47 语言；未做真机与模拟器手动逐杆点按核验 |
| B07 | 2026-12-16 | `a150d14a` | JifenCore 492 通过（新增 `CardSeriesTests` 4）；app 构建通过；`CardSeriesParityTests` 3 与相关 app 套件合计 107 通过；`localize.py validate --all --require-reviewed --check-resources` 无阻塞 | 共享系列赛模型/对话框、掼蛋与升级多局同记录、过A/手动计胜、撤销/续赛/重置、系列赛比分结算、投屏 `leftSets/rightSets` 与 `cardRound`、记录复盘按 `cardRounds` 分节、旧单局兼容；14 文案 47 语言；未做真机与模拟器手动多局/投屏目视核验 |
| B08 | 2026-12-16 | `90f71e4f` | JifenCore 496 通过（新增 `UnoSeriesTests` 4）；app 构建通过；`UnoSeriesParityTests` 3 与相关 app 套件合计 347 通过（含 `LocalizationIntegrityTests` 38）；`localize.py validate --all --require-reviewed --check-resources` 无阻塞 | UNO 多局系列赛：达标/手动结束面板、下一局清零保留目标分与胜局、按积分结算、撤销本局/撤销重置、续赛与旧快照兼容、`unoSeries`/`winnerPlayerIds` 记录、多局复盘分节、投屏终局与局号徽标、GameOver 系列赛标题；14 文案 47 语言；未做真机与模拟器手动多局/投屏目视核验 |
| B09 | 2026-12-16 | `9bd2c7be` | `ThreePoolTests` 6 通过；app 构建通过；`SportsSetupDraftTests` 全部通过（含三席设置往返、记录三席/规则还原）；`localize.py validate --all --require-reviewed --check-resources` 无阻塞 | 三人黑八与车轮战核心规则/流水恢复、个人本机入口与三席设置、车轮战/三人黑八计分板与操作面板、抽球与清台奖励、撤销/下一局/结束、草稿续赛、三席记录与统计适配、投屏三席快照、73 文案 47 语言；房间/小组/协同未开放，旧双人黑八不变；未做真机与模拟器手动点按/投屏目视核验 |
| B10 | 2026-12-16 | `86af5788` | `ResumeSessionLifecycleTests` 21 通过（A/B 交替续赛、49 小时不归档、改备注、损坏只读、旧摘要兼容）；`ScoreboardRecordV4Tests` 108 与 `LocalDataResetCoordinatorTests` 通过；`PersonalRecordsTransportTests`、`PersonalRecordAccessPolicyTests` 40 通过；app 构建通过；JifenCore 496 通过；`localize.py validate --all --require-reviewed --check-resources` 无阻塞 | 首页停止自动归档普通个人草稿（保留小组/Watch 过期清理）；本地草稿投影与多草稿列表、详情继续原场/结束、草稿备注覆盖层、已完赛统计排除草稿、旧云草稿与未知格式只读、向后兼容摘要字段；6 文案 47 语言；未做真机与模拟器手动点按核验 |
| B11 | 2026-12-16 | `636370f3` | `ResumeSessionLifecycleTests` 27 通过（第 10 天边界、查看/改备注不续期、隐藏后新进度重现、3 秒二次关闭同场/同进度/同操作、空白丢弃与备注/进度/损坏隐藏、跨夜两段 15+15=30 分钟）；app 构建通过 | 首页 10 天可见窗口与持久隐藏状态、隐藏/放弃分离、二次关闭校验、有效进度时钟、分段累计基础；沿用现有文案；未做真机与模拟器手动点按核验，B12 接入分段展示 |
| B12 | 2026-12-16 | `38919584` | `ResumeSessionLifecycleTests` 30 通过（跨周 106+30 分钟分段、续赛排除 1 天离场、无进度保存不延长、旧记录回退首尾相减、非法分段拒收）；`ScoreboardRecordV4Tests` 108 与 `LocalizationIntegrityTests` 38 通过；app 构建通过；`localize.py validate --all --require-reviewed --check-resources` 无阻塞 | 分段计时与续赛排除离场、保存边界统一准备时长、详情页累计实打时间与分段明细、旧记录回退；`match_session_time` 47 语言；未做真机与模拟器手动点按核验 |
| B13 | 2026-12-16 | `f258e817` | JifenCore 全量 496 通过；`NativeCueRoomTests` 13 通过；watch app 构建通过，手表模拟器 `testWatchSnookerFinalBlackOnlyOffersSevenPointFoul` 通过 | 手表末黑仅 7 分罚球、手机合法球/自由球/同杆多红/末黑罚 7 与房间版本化撤销；过期撤销拒绝并保留他端新提交；未做真机与双机实房联调 |
| B14 | 2026-12-16 | `2a19a6d6` | `BadmintonOpeningCourtTests` 17 通过；`PhoneWatchLinkServiceTests` 39 与 `SportsSetupDraftTests` 36 通过；app 构建通过 | 双打发往手表前确认站位，发往手表、手机本机与外显使用同一原始阵容与换位参数；本地确认/排除已联动、恢复、协同板、单打；未做真机与双机手动联动 |
| B15 | 2026-12-16 | `3a46f350` | `localize.py validate --all --require-reviewed --check-resources` 通过（44 个生成语言 blockers=0）；`LocalizationIntegrityTests` 38 通过 | 132 个全英文回退键在 44 个生成语言完成翻译并 promote；占位符、产品名与既有术语保持；少量语言保留 Host/Offline/Net/Serve 等既有借词同形 |
| B17 | 2026-12-16 | `571f6200` | `ScoreboardUsageHintTests` 20 通过；app 构建通过；`localize.py validate --all --require-reviewed --check-resources` 通过 | 羽双/乒双引导动画与新增 5 个文案键补齐 47 个语言；接入现有首次提示节奏且未改触发条件；未做模拟器人工逐页视觉检查 |
| B16 | 2026-12-16 | `2a05e76d`、`b7b0c729`、`c49741e1`、`55a06d5a` | `SetupChoicesTests` 3、`WeekendMembershipTests` 6、`ScoreboardCatalogTests` 108、`NativeCueRoomTests` 10、`GroupBilliardsTests` 15、`BookingStartPersistenceTests` 13、`SportsSetupDraftTests` 36；JifenCore 496；app 测试构建通过 | 工具仅在目标页出现后记数、显式 setup 覆盖记忆、斯诺克用例对齐、跨年活动与周末互斥；非 B16 本地改动未混入；未做 StoreKit 沙盒/真机 UI |
