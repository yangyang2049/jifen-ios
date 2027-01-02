# 全能计分器 iOS 3.6.2 发版后测试体系（P0/P1/P2）

- 版本：3.6.2（Build 362）
- 仓库：`jifen-ios`
- 基线修订：`9f7af3a0e`（`git status` 有 3.7 进行中、测试恢复及本轮新增修改，未提交、未回滚、未推送、未发布）
- 执行设备：iPhone 模拟器 `iPhone 18 Pro Max / iOS 27.2`（`iOS 361 Integration`，UDID `D249CFF9-CE64-4C32-BE37-08F7FAA68BBF`）；真机 `iPhone SE 2`（`iPhone12,8`，UDID `00008030-000E548E21F9802E`）完成 Debug 构建、覆盖安装（保留数据）并启动停留首页，**未在真机执行自动 UI 导航测试**；Apple Watch/真实后端/真实账号未执行。
- 机读结果：`docs/test-results-362.json`（第 3 轮主导出，旧字段口径；新 `summarize` 重算为 `subsetPassed=true`、`releaseGatePassed=false`）、`docs/test-results-multiplayer-gate-362.json`（新增多人计分发布门禁步骤，3/3 通过）、`docs/test-results-room-362.json`（独立房间入口）、`docs/test-results-visual-362.json`（视觉抽检与截图缓存复用）
- 证据批次（仓库外，按 AGENTS.md 保留 14 天，过期后路径不再保证可读）：
  - 接管并收尾：`~/Library/Developer/jifen-ios-test-artifacts/runs/20261224T052001712652Z-ios-qa-matrix`
  - 本轮验收首跑：`~/Library/Developer/jifen-ios-test-artifacts/runs/20261224T080732473117Z-ios-362-acceptance-r3`（8 步中 6 步通过；`ui_smoke`、`ui_language_orientation` 因模拟器启动卡滞失败）
  - 失败定向重跑并合并：`~/Library/Developer/jifen-ios-test-artifacts/runs/20261224T081804465854Z-ios-acceptance`（重启隔离模拟器后 2/2 通过，合并到同一份 `docs/test-results-362.json`）
  - 视觉抽检：`~/Library/Developer/jifen-ios-test-artifacts/runs/20261224T082339625015Z-ios-362-visual-r3`（首跑 99.5s），缓存命中批次 `~/Library/Developer/jifen-ios-test-artifacts/runs/20261224T082615935442Z-ios-362-visual-cache-r3`（0.0s，`reused=true`）
  - 本地房间入口：`~/Library/Developer/jifen-ios-test-artifacts/runs/20261224T082529584542Z-ios-room-local`
  - 新增多人计分发布门禁：外层批次 `~/Library/Developer/jifen-ios-test-artifacts/runs/20261224T083403391969Z-ios-multiplayer-gate-362`，内层 `.../20261224T083403440380Z-multi-score-release`（3/3 通过，221.5s）

## 0. 一句话结论

- **P0**：对照 HEAD 逐条复核了被清理/合并的测试方法，原 14 个协作+记录分享场景全部有落点（10 个保留或增强、4 个等价合并，无独有业务断言丢失）；`RecordShareFlowUITests` 两条分享测试复跑 2/2 通过并完成批次 `finish`。
- **P1**：接入 `scripts/fixtures/rally-v1.tsv` 550 条逐条驱动真实 `RallyMatchReducer`，发现并修复 `setWinner` 在双方过 11/21 分后由右方净胜 2 分仍误判左方的真实缺陷，并已补最小反例 `minimalRightWinCounterexampleAtDeuceAfterTarget`（乒乓 11:11 后 `RR` 至 11:13，24 拍，右胜；镜像 13:11 左胜）定向通过；补齐固定种子压力、撤销/恢复、结束保护、放弃、延迟写入、异常中断；建立 36 项计分项目 L1–L6 覆盖矩阵。第 3 轮又补足球/射箭固定种子压力与 JSON 恢复、本地房间乒乓球双打轮转/重启/终局保护，以及斗牛、网球双打、羽毛球双打、桌上足球双打 4 个原缺口项目的 UI 冒烟流程。当前源码 XCTest+Swift Testing 共 2,741 条（HEAD 2,696，+45）。
- **P2**：新增 `scripts/test_acceptance.py`（分层/夜间/完整验收、安全并行、同场景截图缓存、失败定向重跑、耗时与机读汇总）与 `scripts/run_room_integration.py`（独立双设备本地房间）。实际执行第 3 轮验收计划 8 个选中步骤：**978 条测试 + 1 次构建全部通过，0 失败/0 跳过**；首跑 2 个 UI 步骤因模拟器启动卡滞失败，重启模拟器后用 `--rerun-failed` 定向重跑 2/2 通过并合并，子集门禁通过。本轮补齐门禁：`summarize` 拒绝空计划、`selected_ids` 缺失结果、重复结果/重复选中、必测未执行或零通过，明确区分 `subsetPassed` 与 `releaseGatePassed`；`nightly` 精简为 6 个去重本地步骤、`full` 为 7 步并纳入项目多人计分发布门禁 `multi_player_release`（实测 3/3 通过）；反向自测 11/11 通过。视觉抽检 1 条通过并验证同场景缓存复用；真机仅完成构建/覆盖安装/启动，未纳入自动测试门禁，缺口明确列于第 5 节。

## 1. 交接批次收尾（20261224T052001712652Z-ios-qa-matrix）

- 批次内 `share.log`：`RecordShareFlowUITests` 2 个场景通过。
- `share.xcresult` 摘要：`totalTestCount=2`、`passedTests=2`、`failedTests=0`、`skippedTests=0`、`result=Passed`；单测耗时：
  - `testPingPongNaturalFinishHighlightsShareAndSurvivesRoundTrips()` 93.795s
  - `testRecordDetailShareCardPresentsSystemSheetAndKeepsPage()` 41.653s
- 两条测试分别覆盖：记录详情重复调起/取消分享并停留；乒乓自然完赛结算框突出「分享战绩/看记录」、分享取消与看记录往返后结算仍在、退出后记录数恰好 +1。
- 已按 `scripts/test_artifacts.py finish <batch>` 收尾（通过，无 `.keep`、无 `.active`）。批次原始 `CoScoring*.swift / RecordShareFlowUITests.swift / restore.py` 仅作历史取证未再改动。

## 2. P0：清理前测试方法与断言场景（HEAD → 当前工作区）

### 2.1 对比口径

- 对比 `git show HEAD:<file>` 与当前工作区全部测试目标（`jifenTests`、`jifenUITests`、Watch 测试、`Packages/JifenCore/Tests`）。
- P0 盘点时工作区共 19 个测试/工程文件有改动（17 个修改 + 2 个新增，另含 `project.pbxproj` 一处测试文件引用）；第 3 轮另新增 `ScoreEngineRobustnessTests.swift`、`MinorSportsFlowUITests.swift` 并扩展 `LocalDualDeviceRoomTests.swift` / `docs` / `scripts/test_acceptance.py`；**没有删除任何测试文件**；方法级删除/合并集中在协作 UI 与 MainFlow；其余单测多为净增用例或断言强化；纯 `attach(...)`/截图取证与长睡代码被移除，业务断言保留或加强。
- 清理相关变化（全部在 HEAD 中存在、在工作区被删除/改名/迁移类归属的测试方法）：
  - `CoScoringHostFlowTests.swift`：移除 `CoScoringParityCaptureTests.testParityHostStates`、`CoScoringParityGuestTests.testParityGuestStates`、`CoScoringParityDisplayTests.testParityDisplayStates` 及其空的 parity 类；`testGuestFollowsChangedProjectWithPermission` 迁入 `CoScoringProjectSwitchTests`；新增 `CoScoringSetupTests.testSetupCancellationPreservesWaitingRoom`（承接 parity host）、`CoScoringDisplayPanelTests.testDisplayCancelAndRoomCode`（承接 parity display）；保留 `CoScoringRecentProjectTests.testSecondRoomShowsRecentProjectBar`；`testNativeEndConfirmationKeepsRoomOnCancel` 名称与断言保持。
  - `CoScoringGuestFlowTests.swift`：移除 `CoScoringDisplayFlowTests` 类及其唯一方法 `testDisplayJoinLiveRoom`。
  - `MainFlowUITests.swift`：删除 `testWatchPracticeKeepsPhoneAndWatchInSync`；新增 9 个首启练习/手表入口用例（7 个练习计分 + `testUnsupportedPracticeSportOmitsWatchEvenWhenConnected`、`testWatchAppearsOnlyOnMembershipPage`）。
  - `RecordShareFlowUITests.swift`：未删除测试方法，移除 `attach` 辅助函数与 6 处 `attach(...)` 截图附件；最终记录数断言由 `if tabAfter.waitForExistence` 包裹升级为强制等待并 `XCTNSPredicateExpectation` 等待恰好 +1。
  - 协作 UI 公共入口：删除 `E2E_BASE_URL ?? "http://127.0.0.1:13067/13120"` 与空账号默认值，改为 `roomTestApplication(role:)` 强制 `JIFEN_ROOM_INTEGRATION=1` + `http://127.0.0.1:<port>` + 角色凭据，否则 `XCTSkip`，避免误连本机服务或空账号运行。

### 2.2 原 14 个场景逐条落点

| # | 清理前场景（HEAD） | 当前定位（工作区） | 复核结论 |
|---|---|---|---|
| 1 | `CoScoringHostFlowTests.testBoardInvitationAndRestartKeepTheRoomCode` | 同名保留 | 保留；6 位房号、继续当前局、重开清零、同房号断言完整 |
| 2 | `testHostRoomLifecycle` | 同名保留 | 保留；设备加入、授权/撤销、结束确认、二次建房断言完整 |
| 3 | `CoScoringHostFlowTests.testNativeEndConfirmationKeepsRoomOnCancel` | 同名保留 | 保留未改名；取消保留房间、确认结束才离开 |
| 4 | `CoScoringParityCaptureTests.testParityHostStates` | `CoScoringSetupTests.testSetupCancellationPreservesWaitingRoom` | 等价合并；去掉长睡与 9 张取证截图，保留加入表单取消、同房号、项目搜索、篮球 Setup 取消、NBA 规则、同步面板开合断言 |
| 5 | `CoScoringParityGuestTests.testGuestFollowsChangedProjectWithPermission` | `CoScoringProjectSwitchTests.testGuestFollowsChangedProjectWithPermission` | 保留并迁移类；授权后计分、房主切换项目免重进、旧项目消失、新板可计分 |
| 6 | `CoScoringParityGuestTests.testParityGuestStates` | `CoScoringGuestFlowTests.testGuestJoinReadOnlyThenWrite` + `testWaitingGuestConfirmsCloseFromHeader` | 等价合并；等待房、自动进入只读板、面板关闭、退房确认均有更强断言；原用例无额外业务断言 |
| 7 | `CoScoringParityDisplayTests.testParityDisplayStates` | `CoScoringDisplayPanelTests.testDisplayCancelAndRoomCode` | 等价合并；只读显示加入、隐藏/唤出控制、返回确认、只读面板房号与邀请码一致（新增断言）；仅删取证截图与长睡 |
| 8 | `testSecondRoomShowsRecentProjectBar` | `CoScoringRecentProjectTests.testSecondRoomShowsRecentProjectBar` | 保留；二次建房、上次项目横条、直达 Setup、结束面板断言完整 |
| 9 | `CoScoringGuestFlowTests.testGuestJoinReadOnlyThenWrite` | 同名保留 | 保留；等待→只读板→面板「只看比分」→授权后计分→撤销回只读→离开 |
| 10 | `testWaitingGuestConfirmsCloseFromHeader` | 同名保留 | 保留；等待房关闭弹窗取消/确认、退出提示、等待态消失 |
| 11 | `CoScoringDisplayFlowTests.testDisplayJoinLiveRoom` | `CoScoringDisplayPanelTests.testDisplayCancelAndRoomCode` + `CoScoringCrossOSDisplayTests.testJoinExternalRoomAsDisplay` | 等价合并；原用例只做加入 + 截图等待，无额外业务断言；live→结束错误由跨端显示用例覆盖 |
| 12 | `CoScoringCrossOSDisplayTests.testJoinExternalRoomAsDisplay` | 同名保留 | 保留；外部房间只读显示 live→结束错误 |
| 13 | `RecordShareFlowUITests.testRecordDetailShareCardPresentsSystemSheetAndKeepsPage` | 同名保留 | 保留；删截图附件，分享面板调起/取消/再调起与停留断言不变；本轮复跑通过 |
| 14 | `testPingPongNaturalFinishHighlightsShareAndSurvivesRoundTrips` | 同名保留 | 保留并强化记录数 +1 断言；本轮复跑通过 |

补充（MainFlow）：`testWatchPracticeKeepsPhoneAndWatchInSync` 对应旧版首启引导页直接切换手表练习的流程，已被产品改为「手表入口只在会员页出现」；删除后由 `testWatchAppearsOnlyOnMembershipPage`、`testUnsupportedPracticeSportOmitsWatchEvenWhenConnected` 与 `OnboardingPurchaseFlowPolicyTests.testOnboardingWatchSupportMatchesLinkedSports` 覆盖新语义，原「手表练习与手机分数一致」断言由 `OnboardingPurchaseFlowPolicyTests.testPracticeBoardSpecificScoring` 等练习计分用例承接。

### 2.3 默认套件隔离与重叠复核

- `jifen.xcscheme` 的 `SkippedTests` 已列出全部 12 个专项类：5 个截图/视觉类（`FullAppScreenshotUITests`、`LocalizationVisualAuditUITests`、`SupplementalScreenshotUITests`、`GroupCrossPlatformCaptureUITests`、`QA37AGroupAUITests`）+ 7 个协作类（`CoScoringHostFlowTests`、`CoScoringSetupTests`、`CoScoringProjectSwitchTests`、`CoScoringDisplayPanelTests`、`CoScoringRecentProjectTests`、`CoScoringGuestFlowTests`、`CoScoringCrossOSDisplayTests`）。
- `RecordShareFlowUITests` 未被默认套件跳过，本轮默认 `jifen` scheme 实测 2/2 通过；即记录分享回归留在长期套件。
- `VisualAudit.xcscheme` 仅含 `jifenUITests` 测试包且无 `SkippedTests`，截图巡检基建保留未改；本轮未改系统清理任务或 LaunchAgent。
- `MainFlowUITests` 与其它 UI 文件做全量 `func test*` 重名校验：**0 个重名**；原 101 个场景中移除 1 个、新增 9 个（7 个首启练习 + 2 个手表入口），现 109 个。
- `pbxproj` 复核：新增 `LocalDualDeviceRoomTests.swift` 已加入 `jifenTests` target（PBXBuildFile/PBXFileReference/Group/Sources 四处），默认单测可执行且不依赖网络；现有 3.7 进行中改动保持原样未回滚。
- 其它测试文件差异（按方法/行数核对）：`DouniuSessionTests` +3 用例、`PoolDoublesRecordSupportTests` +10、`OnboardingPurchaseFlowPolicyTests` +5、`NativeCueRoomTests` +1、`ScoreboardMenuConfirmStateTests` +1、`SportsSetupDraftTests` +1、`WeekendMembershipTests` +1、`QA37AGroupAUITests` +2；`Packages/JifenCore/Tests/JifenCoreTests/JifenCoreTests.swift` +2 个 Swift Testing 用例（斯诺克犯规红球计数回放与旧 JSON 兼容）；`RecordShareTests` +13 行断言强化（无新增方法）；`FullAppScreenshotUITests` +53 行（3.7/截图辅助，无新增方法）；`ScoreboardCatalogTests` 仅 2 行分类顺序断言调整（3.7 WIP）；未发现其它被删除的业务断言。

## 3. P1：36 项覆盖矩阵、补充测试与修复

### 3.1 fixture 550 条驱动真实引擎（未修改期望）

- 新增 `Packages/JifenCore/Tests/JifenCoreTests/RallyFixtureRegressionTests.swift`：
  - 读取仓库 `scripts/fixtures/rally-v1.tsv`（550 条：pingpong 274、badminton 276），逐行用 `RallyMatchReducer` 从初始态回放；不换边（`sidesSwapped == false`），`L/R` 固定绑定逻辑左右，`-` 表示未结束；断言最终左右比分、finished、winner、终局后不再接受得分，并要求 fixture 动作数恰好等于引擎接受点数。
  - 规则契约显式断言：乒乓 11 分净胜 2、`pointCap == nil`；羽毛球 21 分净胜 2、`pointCap == 30`。
  - 独立参考模型二次校验每行动作计数与终局，防止夹具或断言被静默改写。
- **发现的真实缺陷**：`RallyMatchReducer.setWinner` 在双方都达到 target 后（如 11:13、21:23）按 `leftPoints >= target → .left` 先判，导致 6/550 行（`pingpong-008/012/140/145/270`、`badminton-008`）右方净胜 2 分却判左方胜。修复为：通过 winByTwo 净胜检查后，先确认 `max(左,右) >= target`，再按比分高者判胜（平分返回 nil）；封顶分支保持原逻辑。
- **最小反例**：`RallyFixtureRegressionTests.minimalRightWinCounterexampleAtDeuceAfterTarget`，动作 `RL×11 + RR` 共 24 拍得到 11:13，真实 `RallyMatchReducer` 返回 `setCompleted(右, 11:13)`、`matchFinished(右)`、右方 sets 1；镜像 `RL×11 + LL` 得 13:11 判左方胜。定向 `swift test --filter minimalRightWinCounterexampleAtDeuceAfterTarget` 1/1 通过。
- **`setWinner` 实际调用范围**：私有 `RallyMatchReducer.setWinner(in:setNumber:)` 仅由 `finalizePointResult` 调用；后者的三个入口为普通 `pointWon`、`pickleballTraditionalPointWon`、`pickleballRallyPointWon`。`RallyMatchReducer` 由 `ScoreboardSessionFactory.rally` 装配，在 `ScoreboardKernelRegistry` 中对应 `.rally` 的 13 个 `GameType`：`pingpong`、`pingpongDoubles`、`badminton`、`badmintonDoubles`、`pickleball`、`pickleballDoubles`、`shuttlecock`、`squash`、`volleyball`、`airVolleyball`、`beachVolleyball`、`foosball`、`foosballDoubles`；相关桥接/房间/会话/界面入口包括 `ScoreboardSessionFactory.swift`、`CoScoreS1Protocol.swift`、`CoScoringS1Bridge.swift`、`NativeRoomCourtRules.swift`、`RallyScoreboardView.swift`、`RallySessionStore.swift`、`LinkedReducerAdapter.swift`、`KeyPointStatus.swift`。网球 4 项走 `TennisMatchReducer` 的独立 `TennisMatch.setWinner`，line/basketball/card 等不经过此函数。
- 修复后 550/550 行比分、胜负、未结束全部通过；fixture 未改一行。

### 3.2 新增稳定性/恢复测试

- `RallyFixtureRegressionTests`（6 个 Swift Testing 用例）：
  - 规则契约；550 条引擎逐行；550 条独立参考核对；
  - 固定种子 SplitMix64 随机压力：乒乓/羽毛球各 200 局（最多 400 拍/局），逐拍对比参考模型、封顶/净胜 2 行为、到终局即停、结束后 `pointWon` 与 `adjustPoints` 全部被拒绝且状态冻结；
  - 异常中断恢复：28 拍（15:13 终局）乒乓对局在每个切点（0…28）JSON 编码/解码后继续，终态与不中断重放完全一致；
  - 撤销/放弃：按回放基线验证撤销最后一分；乒乓黄牌→红牌→红牌（report）→放弃判负、终局保护；羽毛球取消资格判负、终局后再判罚被拒。
- `Packages/JifenCore/Tests/JifenCoreTests/ScoreEngineRobustnessTests.swift`（2 个 Swift Testing 用例，第 3 轮新增）：
  - 足球固定种子压力：2,400 步随机进球/减球/计时/补时/撤销补时/阶段推进/换边，逐断言比分与预期模型一致、拒绝动作不改状态、非负、每 23 步 JSON 往返一致；结束后进球/减球/补时/换边全部被拒且计时冻结，`reset` 清空比分并保留 120 秒半场配置。
  - 射箭固定种子压力：2,000 步随机箭值/脱靶/局末结算，覆盖局点与加赛最近心判定，每 31 步 JSON 往返一致；必须自然完赛且至少结算 3 局，终局后射箭/结算/改局分/重赛全部被拒，`reset` 清空局分与箭分。
- `jifenTests/LocalDualDeviceRoomTests.swift`（3 个 XCTest，第 1 轮 2 个，第 3 轮 +1）：

  - 本地内存房间 broker + 两个互不共享可变状态的设备副本（host/guest），提交/广播复用真实 `CoScoreS1WireCodec`、`CoScoringS1Bridge.apply` 与真实 reducer；无网络、无账号。
  - 覆盖：6 位房号、未授权只读拒绝、授权后跨设备计分、撤销权限拒绝、重复 opId 延迟 ack 幂等、断线重连补齐、JSON 序列化“重启”恢复、合作端切换到完成后状态、终局后拒绝写入、结束房间拒绝加入/写入、旧 revision 并发写入拒绝；并回归验证乒乓 11:13 右方胜缺陷。
  - 第 3 轮新增乒乓球双打：设置 `isSingles=false` 经真实检查点工厂落到 `.pingpongDoubles`，4 名选手按槽位 `[甲一, 乙一, 甲二, 乙二]`；两端各得 1 分后（0:0→2:0）双打发球槽位与接发槽位轮转并跨设备同步；中间快照 JSON 序列化重启后轮转状态不丢；继续完赛至 1:0 后双方一致且拒绝终局后得分。
- `jifenUITests/MinorSportsFlowUITests.swift`（1 个 UI 冒烟用例，第 3 轮新增并加入 `jifenUITests` target）：
  - 单会话依次覆盖此前无独立 UI 用例的 4 个项目：斗牛（目录→设置→计分板 `douniu_menu`）、网球双打（`网球` 卡片选 `双打`→计分板）、羽毛球双打（`羽毛球` 卡片选 `双打`→开赛站位确认→计分板）、桌上足球双打（`桌上足球` 卡片选 `2V2`→计分板）。
  - 每项校验目录卡片可点、设置页项目名与开始按钮、双打模式文案、计分板锚点出现且设置页「开始」消失，再点返回按钮回到目录，继续下一项；不依赖测试账号、网络或外部服务。
- 扩展集成单测步骤（实际执行通过，302 条）：`ResumeSessionLifecycleTests`、`ScoreboardRecordV4Tests`（记录 v3→v4 迁移/备份/失败重试）、`LocalizationIntegrityTests`、`RecordShareTests`、`PhoneWatchLinkServiceTests`（双端合并/离线分/重启恢复/压缩结束等）、`AccountDeletionRenewalTests`、`APIClientSessionIsolationTests`（会员 offer 门控/跨端排除）、`GuestMembershipEntitlementTests`、`WeekendMembershipTests`。
- 其它已有可运行入口对应关系：
  - 开局→记录分享返回/分享取消：`RecordShareFlowUITests`（本轮 `ui_smoke` 实测 2/2）；记录数据与分享卡：`RecordShareTests`。
  - 字体/语言/横竖屏：`ui_language_orientation` 实测 `ZhHantSmokeUITests`（3）+ `GroupRedesignUITests.testLandscapeOverviewAndQR`；视觉抽检 `visual_smoke` 实测 `FullAppScreenshotUITests.testPingPongTerminalScoreHoldsBeforeNextSet`（终局保持与下一局）；`LocalizationIntegrityTests` 通过。**注意**：仓库 HEAD 与当前工作区中 `LocalizationVisualAuditUITests.swift`、`SupplementalScreenshotUITests.swift` 虽被 `jifen.xcscheme` 的 `SkippedTests` 列出，但未纳入 `jifenUITests` target 的 pbxproj Sources（HEAD 即如此，非本轮删除），因此 `VisualAudit` 当前实际编译的是 `FullAppScreenshotUITests`、`QA37AGroupAUITests` 等已引用文件；未擅自改动 3.7 工程结构，补纳目标列入缺口。
  - 升级迁移/异常中断：`ScoreboardRecordV4Tests`、`ResumeSessionLifecycleTests`、fixture JSON 切点恢复与本地房间重启恢复。
  - 手表/协作：`PhoneWatchLinkServiceTests` 全量通过（模拟器单测）；协作双机 UI 入口 `CoScoring*` 7 个类 + `scripts/run_room_integration.py --mode room-ui`（需隔离 loopback 服务、双模拟器与测试账号，本轮未执行）；本地双设备房间 XCTest 已通过。
  - 会员/广告门控：`APIClientSessionIsolationTests`、`AccountDeletionRenewalTests`、`GuestMembershipEntitlementTests`、`WeekendMembershipTests` 通过；真实后端会员购买/广告展示未执行。

### 3.3 36 个计分项目 L1–L6 覆盖矩阵

图例：L1 规则/引擎；L2 状态/数据/迁移；L3 功能流程（UI）；L4 视觉适配（截图/语言/横竖屏）；L5 真机/集成；L6 稳定性/恢复。所有 36 项均在 `ScoreboardSessionFactoryCoverageTests` 中构造并与 `GameType.allCases` 对齐；`ScoreboardCatalogTests`、`LocalScoreboardDisplayStateTests`、`RecordCoreV4Tests` 等覆盖目录/显示/记录层（测试文件名与 Swift Testing 顶层用例不总存在同名类型）；“—”表示当前缺口。L5 中 `PhoneWatchLink` 指通用手表链路单测（含 supported scoreboards 白名单），不代表真机手表；真实后端/真机未跑时在各行缺口注明。

| 项目 | L1 规则 | L2 状态/数据 | L3 功能流程 | L4 视觉 | L5 集成/真机 | L6 稳定性 | 主要缺口 |
|---|---|---|---|---|---|---|---|
| football | FootballMatchReducer、FootballShootingTrainingReducer | LinkedFootballSnapshot、FootballClockFeedback | MainFlow、FullAppScreenshot、RemodelFocus | FullAppScreenshot/VisualAudit | PhoneWatchLink/Link 单测；无真机 | 通用恢复/撤销 + `ScoreEngineRobustnessTests` 固定种子 2400 步/JSON 恢复/终局保护 | 真机/投屏/后端未跑 |
| football5v5 | LinkedReducerAdapter、OfflineScoreboard | MatchEndBallSports、BookingStartPersistence | FullAppScreenshot | FullAppScreenshot | 模拟器单测 | 通用 | 无独立 UI 场景 |
| basketball | BasketballCustomTiming、CrossPlatformParity | BookingBasketballTiming、LocalScoreboardDisplayState | MainFlow、CoScoringHost/Guest | FullAppScreenshot | 模拟器 CoScoringHost/Guest/Setup；LocalDualDeviceRoom 未用篮球建模；外部双机未跑 | 通用 + CoScoring 协议 | 真实后端协作未跑 |
| basketballTraining | ShotTrainingReducer、ScoreboardSessionFactory | MatchEndBallSports、ResumeSessionLifecycle | MainFlow、QA37AGroupAUI | FullAppScreenshot | PhoneWatchLink | 通用 | 真机手表未跑 |
| footballShootingTraining | FootballShootingTrainingReducer | OnboardingPurchaseFlowPolicy、AppAnalytics | QA37AGroupAUI | VisualAudit 通用 | 无 | 通用 | 流程/UI 覆盖薄 |
| threeBasketball | JifenCoreTests、ScoreboardSessionFactory | MatchEndBallSports、ResumeSessionLifecycle | MainFlow、FullAppScreenshot | FullAppScreenshot | PhoneWatchLink | 通用 | 真机手表未跑 |
| douniu | ScoreboardSessionFactory、CrossPlatformParity | DouniuSessionTests（+3 恢复/损坏/重开） | `MinorSportsFlowUITests`（目录→设置→计分板→返回） | VisualAudit 通用 | 无真机 | DouniuSessionTests 恢复/损坏 | 完整对局/记录/分享 UI 未覆盖；无真机 |
| volleyball | JifenCoreTests、CrossPlatformParity | CoScoringS1Protocol、BookingStartPersistence | MainFlow、FullAppScreenshot | FullAppScreenshot | 模拟器单测 | 通用 | 真机/投屏未跑 |
| airVolleyball | JifenCoreTests、LocalizedVoiceAnnouncement | BookingStartPersistence、LocalDataResetCoordinator | MainFlow、FullAppScreenshot | FullAppScreenshot | 模拟器单测 | 通用 | 真机/投屏未跑 |
| beachVolleyball | JifenCoreTests、LocalizedVoiceAnnouncement | BadmintonOpeningCourt、BookingStartPersistence | FullAppScreenshot | FullAppScreenshot | PhoneWatchLink | 通用 | 无独立 UI 场景 |
| pingpong | BadmintonMisconduct(PingPong 判罚)、CrossPlatformParity | PingPongDoublesReceiverIndicator、RallySessionStore | RecordShareFlow、MainFlow、GroupMatchSetup | FullAppScreenshot（LocalizationVisualAudit 源码待纳 target） | **LocalDualDeviceRoom**、PhoneWatchLink | **rally-v1 274 条+固定种子压力+JSON 切点+撤销/放弃/结束保护** | 真实后端双机/真机未跑 |
| pingpongDoubles | PingPongDoublesReceiverIndicator、EditScoreGuard | BadmintonOpeningCourt、RallySessionStore | MainFlow、RemodelFocus | FullAppScreenshot | 模拟器；**LocalDualDeviceRoom 双打发球轮转/重启/终局** | 通用；fixture 仅单打 | 真实后端双机/真机未跑 |
| tennis | TennisVoiceAnnouncementMapper、EditScoreGuard | LocalScoreboardDisplayState、RallySessionStore | MainFlow、RecordRecap、GroupMatchSetup | FullAppScreenshot | PhoneWatchLink | 通用 | 真机/投屏未跑 |
| tennisDoubles | TennisVoiceAnnouncementMapper、M2Projector | LocalScoreboardDisplayState、CoScoringS1Protocol | `MinorSportsFlowUITests`（网球卡片选双打→计分板→返回） | VisualAudit 通用 | 模拟器单测 | 通用 | 完整对局/记录 UI 未覆盖；双打本地房间未建模 |
| badminton | BadmintonMisconduct、CrossPlatformParity | BadmintonOpeningCourt、RallySessionStore | MainFlow、ZhHantSmoke、GroupMatchSetup | **本轮语言/横屏 UI**；FullAppScreenshot | **LocalDualDeviceRoom**、PhoneWatchLink | **rally-v1 276 条+压力+中断恢复+取消资格/结束保护** | 真实后端双机/真机未跑 |
| badmintonDoubles | BadmintonMisconduct、RallyVoiceAnnouncementMapper | BadmintonOpeningCourt、RallySessionStore | `MinorSportsFlowUITests`（羽毛球卡片选双打→开赛确认→计分板→返回） | VisualAudit 通用 | 模拟器；双打本地房间未单独建模 | 通用；fixture 仅单打 | 完整对局/记录 UI 未覆盖；双打本地房间缺 |
| shuttlecock | LocalizedVoiceAnnouncement、OfflineScoreboard | BadmintonOpeningCourt、MatchEndBallSports | MainFlow、FullAppScreenshot | FullAppScreenshot | PhoneWatchLink | 通用 | 真机/投屏未跑 |
| squash | LocalizedVoiceAnnouncement、OfficialResultVoiceAnnouncement | LocalizationIntegrity、LocalScoreboardDisplayState | FullAppScreenshot | FullAppScreenshot | PhoneWatchLink | 通用 | 无独立 UI 流程 |
| softTennis | TennisVoiceAnnouncementMapper、CrossPlatformParity | LocalizationIntegrity、LocalScoreboardDisplayState | FullAppScreenshot | FullAppScreenshot | PhoneWatchLink | 通用 | 无独立 UI 流程 |
| padel | TennisVoiceAnnouncementMapper、CrossPlatformParity | LocalizationIntegrity、LocalScoreboardDisplayState | FullAppScreenshot | FullAppScreenshot | PhoneWatchLink | 通用 | 无独立 UI 流程 |
| pickleball | EditScoreGuard、PickleballTargetScore | BadmintonOpeningCourt、CoScoringS1Protocol | MainFlow、GroupMatchSetup、GroupAlignedForms | FullAppScreenshot | PhoneWatchLink | 通用 + 目标分归一化边界 | 真机/投屏未跑 |
| pickleballDoubles | PickleballTargetScore、JifenCoreTests | BadmintonOpeningCourt、CoScoringS1Protocol | MainFlow | FullAppScreenshot | 模拟器单测 | 通用 | UI 覆盖薄；双打本地房间缺 |
| archeryDual | JifenCoreTests、LinkedReducerAdapter | CoScoringS1Protocol、PhoneWatchLink | FullAppScreenshot、RemodelFocus | FullAppScreenshot | PhoneWatchLink | 通用 + `ScoreEngineRobustnessTests` 固定种子 2000 步/JSON 恢复/终局保护 | 无独立 UI 流程 |
| boxing | EditScoreGuard、CrossPlatformParity | NativeCueRoom、MatchEndBallSports | MainFlow、FullAppScreenshot | FullAppScreenshot | 模拟器单测 | 通用 | 真机/投屏未跑 |
| billiards | ThreePoolTests、CrossPlatformParity | BookingStartPersistence、CoScoringProtocol | GroupBilliards、FullAppScreenshot | FullAppScreenshot | 模拟器单测 | 通用 + 三人追分单测 | 真机/投屏未跑 |
| eightBall | EditScoreGuard、CrossPlatformParity | PoolDoublesRecordSupport（+10）、CoScoringS1Protocol | GroupBilliards、MainFlow | FullAppScreenshot | 模拟器单测 | PoolDoubles 恢复/终局撤销/陈旧快照 + 通用 | 真机/投屏未跑 |
| nineBall | NineBall14710/Shot/PenaltyParity/Tournament | NineBall*、ResumeSessionLifecycle | GroupBilliards、MainFlow | FullAppScreenshot | PhoneWatchLink | NineBall 规则/撤销/恢复单测 | 无逐局固定种子压力 |
| snooker | JifenCoreTests、NineBallPenaltyParity | NativeCueRoom（+1 foul red count）、CoScoringS1Protocol | GroupBilliards、MainFlow | FullAppScreenshot | PhoneWatchLink | 通用 + NativeCueRoom 线协议回环 | 无逐局固定种子压力 |
| guandan | CardSeries、CrossPlatformParity | CardResumeAndWinnerIdentity、CardSeriesParity | MainFlow、RemodelFocus | FullAppScreenshot（LocalizationVisualAudit 源码待纳 target） | 模拟器单测 | 通用恢复/名次编辑 | 真机/投屏未跑 |
| shengji | CrossPlatformParity、ScoreboardSessionFactory | CardResumeAndWinnerIdentity、CardSeriesParity | FullAppScreenshot | FullAppScreenshot | 模拟器单测 | 通用 | 无独立 UI 流程 |
| uno | UnoSeries、MultiParticipantReducer | CardResumeAndWinnerIdentity、LocalScoreboardDisplayState | MainFlow、FullAppScreenshot | FullAppScreenshot | 模拟器单测 | 通用 | 真机/投屏未跑 |
| doudizhu | RecordCoreV4、ScoreboardSessionFactory | CardResumeAndWinnerIdentity、RecordCoreV4 | MainFlow、FullAppScreenshot、RemodelFocus | FullAppScreenshot | 模拟器单测 | 通用 | 无逐局固定种子压力 |
| foosball | EditScoreGuard、JifenCoreTests | LocalScoreboardDisplayState、CoScoringS1Protocol | MainFlow、FullAppScreenshot | FullAppScreenshot | 模拟器单测 | 通用 | 无逐局固定种子压力 |
| foosballDoubles | JifenCoreTests、ScoreboardSessionFactory | LocalScoreboardDisplayState、CoScoringS1Protocol | `MinorSportsFlowUITests`（桌上足球卡片选 2V2→计分板→返回） | VisualAudit 通用 | 模拟器；双打本地房间未建模 | 通用 | 完整对局/记录 UI 未覆盖；双打本地房间缺 |
| simpleScore | ScoreSessionMachine、JifenCoreTests | CoScoringProtocol、CoScoringS1Protocol | FullAppScreenshot、RemodelFocus | FullAppScreenshot | 模拟器单测；本地房间复用 S1 编解码/bridge | 通用 | 真机/投屏未跑 |
| multiScoreboard | JifenCoreTests、ScoreboardSessionFactory | CardResumeAndWinnerIdentity、RecordShareTests | MainFlow、RecordRecap、FullAppScreenshot | FullAppScreenshot | 模拟器单测 | 通用 | 真机/投屏未跑 |

> 说明：矩阵基于当前仓库实际测试文件与 `GameType.allCases`（36 项）扫描 + 本轮实测结果；L4 通用项指 `VisualAudit` 方案与截图巡检代码仍保留可执行，但除语言/横屏抽检外，本轮未跑全量视觉巡检（见缺口）。

## 4. P2：分层 / 夜间 / 完整验收入口与实测结果

### 4.1 入口与能力

- `python3 scripts/test_acceptance.py --plan quick|acceptance|nightly|full|visual|room`
  - 也支持 `--steps <id,id>` 指定步骤。
  - 当前 STEPS 共 13 个：`core`、`build`、`unit_critical`、`unit_extended`、`ui_language_orientation`、`integration_local`、`ui_smoke`、`ui_minor_sports`、`unit_app`、`ui_full`、`visual_smoke`、`visual_full`、`ui_room_external`（原 `multi_player_release` 已并入 `ui_full` 的 `MultiScoreRegressionUITests`）。
  - `--jobs N`：基于 `fcntl` 资源锁安全并行；`swiftpm`（JifenCore 包）与 `xcode`（共享 DerivedData/模拟器）互斥键不同，本轮 `--jobs 2` 实测安全并行。
  - 每个 xcodebuild 步骤使用独立 managed batch（`scripts/test_artifacts.py new-run <label> --active`）、独立 log 与 `.xcresult`，结束时自动 `finish`；失败批次自动 `.keep`（已解决后已清理）。
  - `visual_smoke/visual_full` 支持同场景截图结果缓存：key = scheme + only-testing + 仓库内容指纹(head+status+diff，排除 `docs/` 下未跟踪的报告与机读输出以免自失效) + 模拟器 UDID，命中时复用已通过报告并记录 `reused=true`；`--no-screenshot-cache` 可关闭。
  - `--rerun-failed <result.json>`：只重跑上次 `status=failed` 的步骤并合并回完整机读结果；本轮真实演练：首跑 `ui_smoke`/`ui_language_orientation` 因模拟器启动卡滞失败，重启隔离模拟器后重跑 2/2 通过并合并，门禁转通过；此前也已用“标记 core 失败”与“缺外部环境”夹具验证成功合并（exit 0）和仍失败门禁（exit 1）。
  - 范围与强制门禁：汇总 `planned/passed/failed/skipped/notRun` 只统计本次计划选中的步骤（未选步骤保留在 `steps` 中并标 `not_in_plan`，不计入未执行）；xcodebuild 必须存在可读 `.xcresult`、`totalTestCount>0`、`passed>0`、`failed==0`、`skipped==0`、期望用例全部出现、进程 exit 0；build 必须 `BUILD SUCCEEDED`；swift test 必须 exit 0、0 失败/0 跳过且通过数 ≥ min_tests；`summarize` 对空计划（`empty_plan`）、`selected_ids` 缺失整条结果（`missing_result`）、重复结果/重复选中（`duplicate_result`/`duplicate_selected`）、必测未 passed（`required_not_passed`）、必测未执行（`required_not_executed`）、零通过（`zero_passed`）及声称 passed 但 `gate.ok!=true` 一律拒绝；**任何选中必需步骤未 passed（含 `missing_env` 的 `not_run`）都会令 `gatePassed=false` 且退出码 1**（本轮 `--steps ui_room_external` 缺环境复测：planned=1、notRun=1、`gatePassed=false`、EXIT=1）。
  - **范围区分**：`gatePassed`/`subsetPassed` 表示本次选中步骤通过；`releaseGatePassed` 仅当 `scope=full_release`、选齐 `PLAN_STEPS["full"]` 全部 6 步、无多余/缺失/重复且 `gatePassed=true` 时为 true；`nightly` 的 scope 为 `nightly_local`，其它计划与 `--steps` 强制 `subset`，均不能冒充完整发版通过。旧 `docs/test-results-362.json` 按新字段重算：8/8 通过、`subsetPassed=true`、`releaseGatePassed=false`（原因 `scope_not_full_release:subset`）。
  - **计划去重并纳入多人门禁**：`unit_critical`/`unit_extended`/`integration_local` 已被 `unit_app`（`jifenTests` 全量）覆盖；`ui_smoke`/`ui_language_orientation`/`ui_minor_sports` 已被 `ui_full`（默认 `jifen` scheme 的 `jifenUITests`）覆盖；`visual_smoke` 已被 `visual_full`（`VisualAudit` scheme 全量）覆盖。因此 `nightly` = `core, build, unit_app, ui_full, visual_full`（5 步本地）；`full` = 上述 5 步 + `ui_room_external`（6 步）。多人计分首触、翻页、双击退出 3 条用例已移到默认 `jifen` scheme 不跳过的 `MultiScoreRegressionUITests`（`jifenUITests/MultiScoreRegressionUITests.swift`），随 `ui_full` 全量 UI 测试一起执行，不再使用独立的 `multi_player_release` 步骤或 `verify_multi_score_release.py` 脚本。
  - **不安装任何定时服务/LaunchAgent**；`nightly` 只是可手动或由外部 CI 调用的本地入口；`full` 含需隔离后端的 `ui_room_external`（缺环境即门禁失败，因此无隔离后端时只能得到 `subsetPassed`，不能得到 `releaseGatePassed`）。
- `python3 scripts/run_room_integration.py --mode local`：独立双设备本地房间入口，底层调用 `test_acceptance.py --plan room`（仅 `LocalDualDeviceRoomTests` 3 条，含乒乓球双打轮转），无网络/账号；已实测通过，结果在 `docs/test-results-room-362.json`（planned 1 / passed 1 / notRun 0，38.1s）。
- `python3 scripts/run_room_integration.py --mode room-ui --host-device <UDID1> --guest-device <UDID2>`：可选真实 loopback 服务 + 双模拟器模式；强制校验 `JIFEN_ROOM_INTEGRATION=1`、`E2E_BASE_URL=http://127.0.0.1:<port>`、`ROOM_CODE`、`HOST_*`、`GUEST_*`，两台模拟器并行运行 Host/Guest/Display 套件并按 `.xcresult` 门禁；两角色使用各自隔离的 DerivedData 子目录避免并发数据库冲突。本轮无隔离后端与账号，未执行。
- 真机辅助流程（不进入自动门禁）：`xcodebuild -project jifen.xcodeproj -scheme jifen -destination 'platform=iOS,id=00008030-000E548E21F9802E' -derivedDataPath ~/Library/Developer/Xcode/DerivedData/jifen-egwftqixeblfcjgeickwopmwemnl build` **BUILD SUCCEEDED**；`xcrun devicectl device install app --device 00008030-000E548E21F9802E .../Debug-iphoneos/jifen.app` 覆盖安装成功（保留数据）；`xcrun devicectl device process launch --device 00008030-000E548E21F9802E com.douhua.jifen.ios` 启动并停留首页。未在真机导航或改数据，未覆盖个人安装/未触碰签名凭证。

### 4.2 本轮实际执行（`--plan acceptance --jobs 2`）

- 命令：`python3 scripts/test_acceptance.py --plan acceptance --jobs 2 --label ios-362-acceptance-r3 --output docs/test-results-362.json`
- 首跑汇总：planned 8 / passed 6 / failed 2；`ui_smoke`（`Failed to get background assertion for target app`）与 `ui_language_orientation`（1 条同因、1 条应用无进程 ID）因模拟器启动卡滞失败。随后 `xcrun simctl shutdown/boot D249CFF9-CE64-4C32-BE37-08F7FAA68BBF` 重启隔离模拟器，执行 `python3 scripts/test_acceptance.py --rerun-failed docs/test-results-362.json --jobs 2`：2/2 通过并合并。
- 最终汇总（`docs/test-results-362.json`，selectedSteps 8）：**planned 8 / passed 8 / failed 0 / skipped 0 / notRun 0，`gatePassed=true`**；测试 **978 条**（去重去掉 `integration_local` 与 `unit_critical` 重复的 3 条后约 975 条唯一用例）+ 1 次构建；步骤耗时合计 814.4s；首跑墙钟 546.5s，重跑墙钟 256.9s。
- 机读字段：版本 3.6.2/362；HEAD `9f7af3a0e`；dirty=true（311 个未提交文件，含 3.7 进行中、前两轮恢复与本轮新增）；模拟器 `D249CFF9-CE64-4C32-BE37-08F7FAA68BBF / iOS 27-2`；源码指纹 `25de18ada6cdaa0c`；原始首跑批次 `20261224T080732473117Z-ios-362-acceptance-r3`，重跑批次 `20261224T081804465854Z-ios-acceptance`。
- 以下 5 步未纳入 acceptance 计划，机器结果中保留为 `not_run`、gate 原因 `not_in_plan`，**不计入上表 summary**：`unit_app`、`ui_full`、`visual_smoke`（已由独立 `--plan visual` 执行通过，见下）、`visual_full`、`ui_room_external`。

| 步骤 | 层级 | 状态 | 计划/通过/失败/跳过 | 耗时(s) | 证据（批次内） |
|---|---|---|---|---|---|
| core (`swift test --package-path Packages/JifenCore`) | L1/L2/L6 | passed | 549/549/0/0 | 8.2 | `20261224T080732.../core.log` |
| build (`xcodebuild build -scheme jifen`) | L3 | passed | 1/1/0/0 | 21.9 | 同批次 `build.log` |
| unit_critical（3 条 LocalDualDeviceRoom + RallySessionStore + CoScoring 协议/日志） | L2/L5 | passed | 117/117/0/0 | 42.8 | 同批次 `unit_critical.xcresult` |
| unit_extended（迁移/本地化/分享/手表/会员/API 隔离） | L3/L5 | passed | 302/302/0/0 | 78.6 | 同批次 `unit_extended.xcresult` |
| integration_local（本地双设备房间 3 条） | L5 | passed | 3/3/0/0 | 67.3 | 同批次 `integration_local.xcresult` |
| ui_smoke（RecordShareFlowUITests 2 条） | L3/L4 | passed（重跑） | 2/2/0/0 | 256.9 | `20261224T081804465854Z-ios-acceptance/ui_smoke.xcresult` |
| ui_language_orientation（繁中烟测 + 横屏总览/二维码） | L3/L4 | passed（重跑） | 4/4/0/0 | 99.5 | 重跑批次 `ui_language_orientation.xcresult` |
| ui_minor_sports（斗牛/网球双打/羽毛球双打/桌上足球双打 UI 冒烟） | L3/L4 | passed | 1/1/0/0 | 239.3 | 首跑批次 `ui_minor_sports.xcresult` |
| visual_smoke（独立 `--plan visual`：乒乓球终局保持/下一局） | L4 | passed | 1/1/0/0 | 首跑 99.5；缓存命中 0.0 | `docs/test-results-visual-362.json`；`...082339625015Z-ios-362-visual-r3/visual_smoke.xcresult`；缓存批次 `...082615935442Z-ios-362-visual-cache-r3` (`reused=true`) |
| `--mode local` 房间入口（独立重跑） | L5 | passed | 1/1/0/0 | 38.1 | `docs/test-results-room-362.json`；批次 `...20261224T082529584542Z-ios-room-local` |

- 构建与自动测试均运行在模拟器；真机仅做构建/覆盖安装/启动，未把模拟器结果冒充真机。`--rerun-failed` 的真实失败重跑已在本轮落地验证；重启隔离模拟器是本次启动卡滞的恢复手段（未改断言或测试数据）。

### 4.3 本轮门禁补办与定向实测（不重复同口径完整验收）

- 反向自测：`python3 scripts/test_test_acceptance.py -v` → **11/11 通过**，覆盖空计划、缺失结果、重复结果（含范围外重复）、重复选中、必测未执行/未运行/零通过、声称 passed 但 gate 失败、子集通过但发版不通过、`nightly` 不算发版、缺 `ui_room_external`/`multi_player_release` 不算完整发版、`--steps` 强制 subset、`nightly`/`full` 无重复子集且均含多人门禁。
- CLI 反向门禁：`python3 scripts/test_acceptance.py --steps ui_room_external --no-artifact-batch --output /tmp/room_external_negative.json` → 缺 6 个隔离环境变量，`not_run`、`gatePassed=false`、`subsetPassed=false`、`releaseGatePassed=false`、EXIT=1；未生成伪造通过。
- 新门禁步骤：`python3 scripts/test_acceptance.py --steps multi_player_release --device D249CFF9-CE64-4C32-BE37-08F7FAA68BBF --label ios-multiplayer-gate-362 --output docs/test-results-multiplayer-gate-362.json` → **planned 1 / passed 1 / failed 0 / notRun 0，步骤内 3/3 用例通过，221.5s，gatePassed=true，scope=subset，releaseGatePassed=false**（结果正确标明只是子集通过，不代表完整发版通过）。
- `setWinner` 最小反例：`swift test --package-path Packages/JifenCore --filter minimalRightWinCounterexampleAtDeuceAfterTarget` → 1/1 通过；不重复运行 JifenCore 全量。
- 未重复执行第 3 轮已同口径完成的 8 步验收、`visual`、`room local`；也未伪造 `full`/`releaseGatePassed` 结果。`docs/test-results-362.json` 保持第 3 轮原始机读结果，其新口径判定见上文重算说明。

## 5. 缺口、阻塞项与未执行项（单列）

1. **真机 / Apple Watch / 投屏**：iPhone SE 2 真机已通过 Debug 构建、覆盖安装（保留数据）并启动首页，但按用户真机操作偏好未在真机自动导航或跑 UI/单元测试；Apple Watch 实时配对、双机真实投屏、真机性能/稳定性未执行。模拟器与本地内存房间结果不冒充真机。
2. **真实后端协作双机 UI**：`CoScoring*` 7 个类需要隔离 loopback 服务、`ROOM_CODE` 与三角色测试账号；当前无隔离后端服务（仓库外 `api-server` 指向共享开发库，未使用以免污染数据/账号），因此 `ui_room_external` 与 `--mode room-ui` 未执行；已提供入口与门禁，本地 XCTest 房间已替代验证协议/权限/恢复/延迟写入/终局保护/乒乓球双打轮转。
3. **全量重型套件未跑**：`jifenTests` 全量 1,589 方法、默认方案全量 UI 约 380 方法（当前已编译 316，含 `MinorSportsFlowUITests`）、`VisualAudit` 全量（当前已编译的 `FullAppScreenshotUITests` 等）未执行；本轮执行 978 条 + 视觉抽检 1 条（约 36–37% 已编译用例规模），仍未采集 line/branch 代码覆盖率（`xccov`）。
4. **视觉巡检**：`visual_smoke` 已实际通过（1/1，99.5s）并验证同场景缓存复用（0.0s、`reused=true`）；`visual_full` 未执行。`LocalizationVisualAuditUITests.swift`（54 个 locale 场景）与 `SupplementalScreenshotUITests.swift` 源码保留，但 `pbxproj` 仍未将其纳入 `jifenUITests` target（HEAD 即如此），未擅自改动 3.7 工程结构。
5. **会员/广告**：会员权益、会员 offer 门控、续费/删除、周末会员等单测通过；真实后端会员购买、广告加载/展示与个人数据外发未执行（按约束不真实付款/外发）。
6. **逐项目稳定性**：固定种子压力现覆盖乒乓/羽毛球（fixture + 各 200 局）、足球（2,400 步）、射箭（2,000 步），其余 32 项有通用恢复/撤销/持久化单测但无逐项目固定种子压力；本地双设备房间已覆盖羽毛球、乒乓球单打、乒乓球双打，其余双打项目未建模。
7. **双打/冷门项目 UI**：原 4 个无独立 UI 用例的项目（`douniu`、`tennisDoubles`、`badmintonDoubles`、`foosballDoubles`）已补目录→设置→计分板→返回 UI 冒烟；完整计分/撤销/终局/记录/分享链路仍未分别覆盖。`pickleballDoubles` 等双打本地房间、跨端投屏未建模。
8. **3.7 进行中修改与送审归档**：均未触碰/未提交；本轮新增测试、脚本步骤、报告与本地房间/压测改动均未修改产品规则（除第 1 轮已知 `RallyMatch.swift` 缺陷修复）。

## 6. 新增/修改文件清单

- `Packages/JifenCore/Sources/ScoreCore/s1/RallyMatch.swift`：第 1 轮修复 `setWinner` 双方过 target 后胜方判断。
- `Packages/JifenCore/Tests/JifenCoreTests/RallyFixtureRegressionTests.swift`：550 条 fixture、固定种子压力、切点恢复、撤销/放弃/结束保护、`setWinner` 最小反例及镜像对照。
- `Packages/JifenCore/Tests/JifenCoreTests/ScoreEngineRobustnessTests.swift`（本轮新增）：足球/射箭固定种子压力、JSON 恢复、终局保护。
- `jifenTests/LocalDualDeviceRoomTests.swift`（本轮 +1 双打用例）：本地双设备房间 XCTest。
- `jifenUITests/MinorSportsFlowUITests.swift`（本轮新增）：斗牛、网球双打、羽毛球双打、桌上足球双打 UI 冒烟；`jifen.xcodeproj/project.pbxproj` 新增对应 4 处 target 引用（`E36200000000000000000005/06`），保留 3.7 WIP。
- `scripts/test_acceptance.py`：分层/夜间/完整验收、安全并行、截图缓存、失败重跑、门禁、机读结果、managed batch；新增 `ui_minor_sports` 与 `multi_player_release` 步骤；`nightly/full` 去除已被 `unit_app`/`ui_full`/`visual_full` 覆盖的重复子集；`summarize` 严格区分 `subsetPassed` 与 `releaseGatePassed` 并拒绝缺结果/重复/空计划/必测未执行。
- `scripts/test_test_acceptance.py`（本轮新增）：`summarize` 与计划去重的 11 条反向门禁测试。
- `scripts/run_room_integration.py`：独立双设备本地房间入口（local / room-ui）。
- `docs/test-coverage-362.md`、`docs/test-results-362.json`、`docs/test-results-multiplayer-gate-362.json`、`docs/test-results-room-362.json`、`docs/test-results-visual-362.json`：本报告与机读结果。
