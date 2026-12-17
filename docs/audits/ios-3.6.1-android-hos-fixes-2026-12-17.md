# 安卓 / 鸿蒙 2026-12-16 修复项与 iOS 对齐核对

2026-12-17 · 范围：`jifen-android` `main`（`14fa72df`）与 `jifen-hos` `3.6.1`（`b6e28111`）在 2026-12-16 的全部提交及 12-17 收尾提交；iOS 取当前分支（`HEAD = 2bea5d0d`，3.6 分支，**本批改动已提交**）。

> 核对方式：逐提交读 diff + 在 iOS 源码中定位对应实现。12-17 对 #14–#25、#30、#37 做了构建与单测验证（见第五节）；未做真机/实房验证与 UI 自动化回归。下表「✅ 已对齐」指已落地并提交（`2bea5d0d`）。

## 一、昨天两端提交清单

### Android（20 笔，14 笔含代码）

| 时间 | 提交 | 类型 | 内容 |
| --- | --- | --- | --- |
| 12:13 | `76d5b5d6` | feat+fix 大合并 | 3.6 协同计分、三人台球、九球追分、棋牌多局、战绩续赛等，正文含 20+ 条小修复 |
| 12:14 | `cd942880` | docs | 归档跨端审查报告、广告规划、原型、视频素材 |
| 13:32 | `82705ac2` | chore | 删除九球确认原型 |
| 13:32 | `63910a0e` | test | 使用说明动画与掼蛋编辑 UI 用例 |
| 13:32 | `151b3b88` | feat | 双打开局站位弹窗换位/交换场地加轻震动 |
| 13:32 | `6a08bd7e` / `c968e3a6` | docs | Nova 9 真机点测记录 |
| 14:41 | `b9c569e7` | feat | 追分记录明细按鸿蒙 3.6 重做，标题补逐杆后缀 |
| 14:41 | `e946ad55` | feat | 追分罚分默认关闭 + 编辑弹窗改版（后被 `b42dcf0e` 反转） |
| 14:41 | `845b84f7` | feat | 投屏篮球暂停/停表标签；节次 Q1~Q4、加时 ET1/ET2 |
| 17:02 | `09de0cb2` | feat | 跨年特惠改读服务端报价；付费墙展示渠道评分 |
| 17:02 | `b42dcf0e` | feat | 九球罚分默认开启并强制生效，重做开赛规则与追分面板 |
| 17:02 | `b7b79a24` | docs | 3.6 计分房间与 30 项目双端实测报告 |
| 18:16 | `bd342ebf` | fix | 足球时钟仅房主可操作；记分房间创建反馈/权限配色/3D 图标 |
| 18:49 | `fada5962` | refactor | 统一确认弹窗组件，固定计分板弹窗深色主题 |
| 18:49 | `50b4851b` | refactor | 通用页面确认弹窗迁移到统一组件 |
| 18:49 | `a28f139e` | feat | 牌类与 UNO 结算改单选胜方，统一名单弹窗配色 |
| 18:49 | `b042cc09` | fix | 九球罚分支持两位数输入；补斯诺克/判罚弹窗测试 |
| 21:56 | `c8fe09e2` | fix | 引导付费页即时关闭并适配不同窗口高度 |
| 23:31 | `6b98fdec` | fix | 调整引导评价位置并补齐点击震动 |

### 鸿蒙（3 笔，`3.6.1`）

| 时间 | 提交 | 内容 |
| --- | --- | --- |
| 12:59 | `5aa32d5d` | 修复追分逐杆计分的整场结算（结束本场确认未结算、完赛后仍可操作） |
| 14:42 | `61a065e1` | 追分明细措辞对齐安卓：自由球 / 未进换人 |
| 18:16 | `0b88c8d5` | 计分房间协作同步（三人篮球 1/2/3 分步长、斗地主横屏、足球时钟检查点与仅房主可操作）、拳击弹窗崩溃、创建反馈/配色/3D 图标 |

## 二、小修复逐项对照总表

状态：`✅ 已对齐（已提交）` · `🟡 工作区已改（未提交、单测已验证）` · `❌ 未修 / 缺口` · `⚠️ 待核对 / 需确认` · `➖ 不适用 / 暂缓`

| # | 来源 | 小修复 | iOS 状态 | iOS 证据 / 说明 |
| --- | --- | --- | --- | --- |
| 1 | 安卓 `b042cc09` | 九球罚分支持两位数输入 | ✅ | `NineBallPenaltyPanelView.swift:310`、`NineBallPenaltySettingsView.swift:201` 均 `prefix(2)`，范围 1…99（B05） |
| 2 | 安卓 `a28f139e` | 牌类/UNO 结算改单选胜方（保留本局 / 计胜局） | ✅ | `CardSeriesRoundDialog`、`UnoSeriesDialog` 已是单选圆点；样式与安卓统一组件不同，行为一致（B07/B08） |
| 3 | 安卓 `bd342ebf`、鸿蒙 `0b88c8d5` | 足球/五人制协作仅房主可操作时钟 | ✅ | `CoScoringS1Bridge.canControlFootballClock = !readOnly && session.isHost`；`FootballScoreboardView` 用 `canControlClock` 控时钟/菜单（工作区又把自动蜂鸣、补时菜单纳入） |
| 4 | 鸿蒙 `0b88c8d5` | 三人篮球协作支持 3x3 1/2 分、5v5 1/2/3 分步长 | ✅ | iOS 协作走检查点意图、无 ±1 限制；`BasketballMatchEngine.scoringButtons` 3x3 `[1,2]`、5v5 `[1,2,3]` |
| 5 | 鸿蒙 `0b88c8d5` | 足球/五人制协作：初始暂停、时钟检查点提交/恢复、补时历史、开表前/停表可记分 | ✅ | `FootballRoomClock.swift`（invitation/state/apply）+ `CoScoreS1Checkpoint.footballClock/footballInjuryHistory` + `resetClock(... startsImmediately: false)`；记分仅看 `scoringLocked` |
| 6 | 鸿蒙 `0b88c8d5` | 斗地主房间展示元数据固定横屏 `board_card` | ✅ | `NativeSpecialtyRoomCatalog.display` 统一 `.landscape`；`ScoreboardDisplayLayoutKind.resolve` 中 `doudizhu → .boardCard` |
| 7 | 安卓 `bd342ebf`、鸿蒙 `0b88c8d5` | 记分房间创建 loading/防重复点击 + 失败带原因 | ✅ 基本 | `CoScoringRoomViews.createButton` 有 `ProgressView` + `disabled(busy)`；`createRoom()` 失败经 `CoScoringErrorMapper.genericMessage` 带服务端描述。差异：iOS 仅内联红字，无 toast |
| 8 | 安卓 `76d5b5d6` | 末黑犯规记录局数滞后 | ✅ | B13 `f258e817`：`SnookerReducer.adminCorrect` 补齐当前局号与双方局分归一下限 |
| 9 | 安卓 `76d5b5d6` | 九球换局/重置版本校验、斯诺克版本校验协同撤销 | ✅ | B01/B05/B13：`expectedRoundNumber`/`expectedVersion`，过期撤销直接拒绝 |
| 10 | 安卓 `76d5b5d6` | 个人战绩总数与项目数排除未完赛草稿 | ✅ | B10 `86af5788`：统计条数与项目数排除本地/旧云草稿 |
| 11 | 安卓 `76d5b5d6` | 首页关闭多草稿及重启后复现；无恢复快照草稿缺完赛入口 | ✅ | B10/B11（`86af5788`、`636370f3`）：停止首页自动归档、草稿列表与详情「继续原场/结束」、只读草稿 |
| 12 | 安卓 `76d5b5d6` | 深色模式绿底白字操作按钮对比度 | ✅ | `de857161` 对比度修复 + AGENTS 规则（实心绿按钮白字） |
| 13 | 安卓 `76d5b5d6` | 九球多人本地投屏遮挡 | ✅ 未见 | iOS 多人网格 `chaseStatsBandHeight` 已为九球 3–4 人预留追分带高度 |
| 14 | 鸿蒙 `61a065e1`、安卓 `b9c569e7` | 追分明细措辞：自由球 / 未进换人（让杆保留） | ✅ | `nine_ball_shot_miss`、`nine_ball_shot_summary_miss` 改为「未进换人」，47 语言与 44 目录同步；`nine_ball_ball_in_hand`=自由球、`nine_ball_handoff`=让杆；`TODO.md` 候补条目已归档（提交 `2bea5d0d`） |
| 15 | 安卓 `b9c569e7` | 追分记录明细重做 + 标题补逐杆模式后缀 | ✅ | `ScoreboardRecordPresentation` 新增 `NineBallRecordReplay`（Charts 走势图 + 按局展开逐杆摘要/净分），`ScoreboardRecordDetailPage` 新增 `nineBallReplay` 渲染；`ScoreboardRecord.competitionDisplayName` 补「4 球 / 6 球 / 9 球」后缀。相对安卓 `NineChaseRecordSection`（球台选点、按局状态、统计卡）为简化版复盘；提交 `2bea5d0d` |
| 16 | 安卓 `845b84f7` | 投屏篮球节次 Q1~Q4、足球加时 ET1/ET2 | ✅ | `ScoreboardExternalDisplayView` 篮球节次 `Q1~Q4`、足球加时 `ET1/ET2`（`ScoreboardExternalClockView`）；提交 `2bea5d0d` |
| 17 | 安卓 `845b84f7`、`14fa72df` | 投屏区分「暂停 / 停表」状态标签，移除红色暂停条 | ✅ | 红色暂停条已移除，改为深色文字标签（白 88%、14sp Medium、黑 70% 底、圆角 8、内边距 8/3），`Timeout / Clock stopped`（中「暂停 / 停表」）；显示条件对齐安卓最新：`clockStarted && !ended && (teamTimeout || clockStopped)`，3x3 加时按进攻时钟判断停表；`BasketballScoreboardView` 写入 `basketballTimeoutActive`；提交 `2bea5d0d` |
| 18 | 安卓 `c8fe09e2` | 引导付费页即时关闭 | ✅ | `MembershipView(onClose:)` 右上角「关闭」+ `FirstRunFlow` 传入 `finish("free_home")`；窗口高度适配已复核（可滚动、购买栏固定底部、紧凑高度隐藏 Logo、关闭按钮常驻）；渠道评分见 #28，评价墙按 #29 单独标注；提交 `2bea5d0d` |
| 19 | 安卓 `76d5b5d6`、`14fa72df` | 掼蛋/升级空第二局完赛投屏传回 2-2；UNO 房间多局 | ✅ | `NativeRoomCardRules` 新增 `RoomCardProgress` / `cardRounds` 系列赛状态：结算后保持 LIVE 并给出「继续下一局 / 结束本场」，`next_game` 保留系列赛胜局、`finish` 才置 FINISHED；`NativeRoomTrainingMulti` / `UnoSeriesSupport` / `CardSeriesSupport` 与投屏 UNO 胜局、牌类胜局头部已接入；`NativeCueRoomTests` 更新为多局语义并新增 `testCardRoomSeriesAwaitsNextGameOrFinish`（14 项全过），`CardSeriesParityTests` 3 项、`UnoSeriesParityTests` 3 项通过；提交 `2bea5d0d` |
| 20 | 安卓 `76d5b5d6` | 三人台球/九球续赛与记录边界（缺 3/4 号位比分、数值被编码成 bool） | ✅ | `ThreePoolSupport` 修复 bool→int 数值修复与解码；九球编辑入口移入操作菜单、编辑完成按钮移到右下角；提交 `2bea5d0d`。逐条现象回归仍建议补用例 |
| 21 | 安卓 `76d5b5d6` / `b042cc09` / `14fa72df` | 操作弹窗/横屏溢出、逐杆面板布局 | ✅ | `NineBallShotBoardView` 多球确认按钮固定高度 ZStack、让杆/更正标题居中，并新增完成一局操作行与结束本场确认弹窗；无专项横屏用例；提交 `2bea5d0d` |
| 22 | 安卓 `b42dcf0e`（最终态） | 九球罚分默认开启并强制生效、移除启用开关 | ✅ | `NineBallPenalties` 默认 `enabled = true`、缺省解码 true、`normalized` 强制启用；设置弹窗移除启用开关与行内开关态文案；计分板与房间规则不再按 `enabled` 隐藏罚分（仅赛事隐藏）；`NineBallPenaltyRulesTests` 7 项、`NativeCueRoomTests` 九球相关通过；提交 `2bea5d0d` |
| 23 | 安卓 `76d5b5d6` | 加入通知弹窗不再被自动关闭（iOS 新规则：自动关闭） | ✅ | 产品确认以 iOS 规则为准：三端均已 6 秒自动关闭——iOS `CoScoringSession.bannerDurationSeconds = 6`；安卓 `JOIN_NOTICE_DURATION_MS = 6_000L`（`guestJoinNoticeJob` delay 后清空）；鸿蒙 `CO_SCORING_NOTICE_DURATION_MS = 6000`（`setTimeout` 关闭）；无需改代码 |
| 24 | 安卓 `151b3b88` | 双打开局站位弹窗换位/交换场地轻震动 | ✅ | `BadmintonOpeningCourtDialog` 换位与交换场地调用 `VibrationManager.shared.vibrateLight()`（受全局震动开关控制）；`BadmintonOpeningCourtTests` 17 项通过；提交 `2bea5d0d` |
| 25 | 安卓 `bd342ebf`、鸿蒙 `0b88c8d5` | 房间顶部卡片项目名左侧 3D 项目图标 | ✅ | `CoScoringRoomViews.matchOverview` 项目名左侧按房间 wire gameType 映射 `AppCatalogIcon(gameType:size: 24)`，未知类型不显示；提交 `2bea5d0d` |
| 26 | 安卓 `bd342ebf`、鸿蒙 `0b88c8d5` | 权限按钮配色：只看比分浅绿、一起计分主题绿 | ➖ 保留设计差异 | iOS 房间面板是深色弹窗，角色为纯文字/无底色胶囊；不按安卓改色，属本端设计语言差异。后续不再处理（见 `docs/audits/ios-3.6.1-scope-decisions-2026-12-17.md`） |
| 27 | 安卓 `09de0cb2` | 跨年特惠读服务端活动报价（campaignId/originalAmountFen、续付确认、结束后不可新购与刷新） | ➖ 本轮不做（专项标注） | 产品决策不做跨年活动：iOS `NewYearLifetimeOffer` 维持本地 StoreKit 窗口+价格判断（`MembershipView.swift:35-66`），不实现服务端报价/续付订单流程；后续不再处理。见 `docs/audits/ios-3.6.1-scope-decisions-2026-12-17.md` |
| 28 | 安卓 `09de0cb2` | 付费墙按渠道展示应用商店评分 | ✅ 已对齐（本轮） | iOS 单一 App Store（id `6759768784`）：`AppStoreRatingService` 优先读公开 iTunes lookup API（按地区、短超时、缓存、失败静默），读取失败以发版分数 5.0 兜底；`MembershipView` 未开通 Hero 展示分数+星级徽章（`membership_rating_accessibility`）；不做多渠道评分徽章 |
| 29 | 安卓 `c8fe09e2` / `6b98fdec` | 引导评价墙位置/行数适配 + 引导页点击震动 | ➖ 评价墙本轮不做（单独标注）/ 点击震动已补 | **引导评价墙不引入**（iOS 无 `StoreReviewWall`；单独标注，iOS 以后可能单独做）；`6b98fdec` 中引导页点击震动已按 iOS 适用部分补齐（`FirstRunFlow` / `FirstRunPractice` / 付费墙按钮）；见 `docs/audits/ios-3.6.1-scope-decisions-2026-12-17.md` |
| 30 | 鸿蒙 `5aa32d5d`、安卓 `14fa72df` | 追分逐杆面板内「结束本场」并正确结算（二次确认） | ✅ | iOS 新增 `NineBallShotRules.completedRack`：结算后保留已完成一局（与安卓 `completedNineRack` / 鸿蒙 `isAwaitingNextShotRack` 一致），底部显示「撤销 / 结束本场 / 继续下一局」；点「结束本场」弹出确认弹窗（标题「结束本场」，展示各选手当前总分，取消 / 结算比赛），确认后才调用 `finishFromCompletedRack()` 结算（本机按自然完赛 `manualEnd = false`，对齐安卓 `settleMatch`）；新增 `nine_shot_log_finish` / `nine_shot_log_next` / `nine_shot_log_end` 三键；`NineBallShotTests` 6 项（含 `completedRackWaitsForAdvanceAfterNineSettlement`）通过；鸿蒙 `NineBallShotBoard.ets` 已有 finish sheet + `settleMatch` 确认，与安卓一致；提交 `2bea5d0d` |
| 31 | 安卓 `76d5b5d6` | 预开赛角色管理不一致 | 🟡 单测通过（本轮提交） | 已确认以安卓为准：`CoScoringRoomContent.canEditRoomDeviceRole` 不再要求 `started == true`，仅要求房主、在线且房间未结束；房间页与计分板面板共用同一判断，`managePermission` 增加在线/未结束守卫；`CoScoringProtocolTests.testRoomRoleEditingAllowsPreStartHostAndRequiresLiveConnection` 通过 |
| 32 | 安卓 `76d5b5d6` | UNO 同轮防重结算 | 🟡 单测通过（本轮提交） | `MultiRoomRules.unoRoundRevision` 以「已结算手数 + resetAtVersion + 系列赛已完成局数」作为轮次上下文；`submitSpecialty` 打开面板时固定上下文，提交入口与冲突重算 `apply` 都重新比对；冲突丢弃的结算命令通过 `roundAction` 回传 `rejectedRoundAction`，面板在上下文变化时关闭。`UnoRoomSettlementTests` 3 项通过（并发冲突不重开一轮、旧命令不串到下一局并把赢家叠分、旧轮次丢弃后续排队编辑并锁住旧决定） |
| 33 | 安卓 `76d5b5d6` | 九球逐杆：让杆确认误露黑九罚分入口、合并上一杆罚分守卫失效、让杆零分草稿丢弃 | 🟡 单测通过（本轮提交） | 核对结论：① iOS 逐杆 handoff 由 `targetSheet(handoff: true)` 直接 `onHandoff` → `applyShotHandoff` 发 `.handoff` 转移，不经过 `penaltyPlayer` / 罚分面板，无黑九入口误露；② iOS 没有安卓 `NineBallShotPanel`/`NineBallPenaltyPanel` 的「合并上一杆罚分」交互，通用罚分面板对应项不适用；③ 让杆 0 分时 `playerCounts` 递增且 `.chaseTransferred` 属于有效操作，草稿/归档不会丢。已补回归 `ResumeSessionLifecycleTests.testNineBallHandoffZeroPointDraftIsPreserved` 通过 |
| 34 | 安卓 `76d5b5d6` | 三人台球仅选花色/让杆未开打退出草稿清理、空盘进度越界 | 🟡 单测通过（本轮提交） | 新增草稿进度边界处理与用例：`ThreePoolTests.testUnplayedSuitAndHandoffDoNotCreateARackOrCountProgress`、`SportsSetupDraftTests.testThreePoolDraftProgressIgnoresSuitChoiceAndHandoffOnly` 通过；JifenCore `ThreePoolTests` 全过 |
| 35 | 安卓 `76d5b5d6` | 小组双打开场确认与席位兜底 | 🟡 单测通过（本轮提交） | 产品确认小组双打也要走站位确认：`GroupDoublesOpening` 统一羽毛球/乒乓球/匹克球双打（仅小组、非单打）的弹窗映射与 A1/A2/B1/B2 → 红A/蓝A/红B/蓝B 槽位兜底；小组详情开赛走 `SportsSetupDialogView` 弹窗，活动/训练从 `GroupMatchEditor` 直接开赛时同样先弹确认；确认结果写入 `SportsSetupResult.doublesOpeningCourt`，`BookingStartPersistence.persistRally` 建草稿时应用。`BadmintonOpeningCourtTests` 新增 2 项、`BookingStartPersistenceTests.testGroupDoublesOpeningCourtIsPersistedIntoRallyStart` 通过 |
| 36 | 安卓 `76d5b5d6` | 跨年活动/游客多周期会员权益保护、移除切档取消勾选 | 🟡 单测通过（本轮提交） | 按确认范围只做「游客多周期权益」（不是 #37 的抬头限免 3 场；跨年活动与移除切档/取消勾选不做）。iOS 游客购买本就不要求登录（StoreKit 本地验单 + 待补验 JWS），本轮把月/年/终身多笔权益合并抽为 `LocalStoreEntitlementPolicy.combined`（终身优先、否则取最晚到期），`refreshLocalEntitlement` 改用该策略；新增 `GuestMembershipEntitlementTests` 6 项通过（月/年到期保留、终身永久、多周期取最晚/终身优先、空快照与仅待补验 JWS 不授予、服务端临时失败保留本地且不降级、宽限期） |
| 37 | 安卓 `76d5b5d6` | 断帧抬头试玩态丢失、本地板转开房间重复扣减抬头限免 | ✅ | 3 场抬头限免已移植（`MatchTitleAccess` / `MatchTitleTrialViews`、房间按 `matchId:startRevision` 去重、断帧恢复 trial 态、显示端角标、47 语言 13 键）；`MatchTitleAccessTests` 7 项、`SportsSetupDraftTests` 36 项、`LocalizationIntegrityTests` 38 项、`ScoreboardDisplayTests` 18 项通过；UI 回归 `testSnookerSetupMatchTitleShowsOnScoreboard` 未跑（已加 `-UITestResetSnookerTitleQuota` 隔离额度）；提交 `2bea5d0d` |
| 38 | 鸿蒙 `0b88c8d5` | 拳击回合得分确认后 `controller.close()` TypeError 崩溃 | ➖ | ArkTS 特有问题；iOS 为 SwiftUI，无同款调用（可顺带抽查拳击确认路径） |
| 39 | 安卓 `fada5962` / `50b4851b` | 确认弹窗统一组件 + 计分板弹窗固定深色主题 | ➖ | iOS 已有 `Theme.scoreboardDialogSurface` 深色弹窗体系，实现不同，无迁移需求 |
| 40 | 安卓 `76d5b5d6` | 购后引导确认流 | ✅ 已对齐（本轮） | `OnboardingPurchaseFlowPolicy` 决策 + `FirstRunFlow` 游客购后确认弹窗（「会员已开通 / 会员功能已在本机生效。登录绑定后，换设备也能找回权益。 / 登录并绑定会员 / 稍后绑定，先使用」→ 确认进 `AccountLoginSheet`，取消/关闭直接 `finish("paid")`；已登录购买直接完成）；新增 `OnboardingPurchaseFlowPolicyTests` 3 项 |
| 41 | 安卓 `76d5b5d6` | `card_session.xml` 中文目录规范 | ➖ | Android 资源目录规范，不适用 iOS |

## 三、统计

- 可落到 iOS 的独立小修复共 **41 项**（合并两端重复后）。
- `✅ 已对齐（已提交）`：**27 项**（#1–#25、#30、#37；其中 #14–#25、#30、#37 于 12-17 收口并提交 `2bea5d0d`）。
- `🟡 已复核、单测通过（本轮提交）`：**6 项**（#31、#32、#33、#34、#35、#36）。
- `❌ 明确未修`：**4 项**（#26 权限配色、#27 跨年服务端报价、#28 付费墙渠道评分、#29 评价墙/引导震动）。
- `⚠️ 待核对 / 需确认`：**1 项**（#40）。
- `➖ 不适用 / 暂缓`：**3 项**（#38、#39、#41）。

## 四、建议

1. **本批已收口**：#14–#25、#30、#37 已提交 `2bea5d0d`，工作区未提交的 Swift / 语言资源已清零（仅剩既有 `docs/verification` 等删除未纳入本批提交）。后续按主题继续拆分提交时，建议先跑 `localize.py validate --all --require-reviewed --check-resources` 与相关单测。
2. **#23 口径已确认**：加入通知弹窗自动关闭是 iOS 新规则，安卓（`JOIN_NOTICE_DURATION_MS = 6_000L`）与鸿蒙（`CO_SCORING_NOTICE_DURATION_MS = 6000`）都已 6 秒自动关闭，三端一致，无需改代码。
3. **剩余未修项集中在商业/活动与设计差异**：跨年特惠服务端报价（#27）与付费墙渠道评分（#28）、评价墙/引导震动（#29）涉及后端字段、StoreKit 与合规审核，建议单独立项；权限按钮配色（#26）属 iOS 深色房间面板设计差异，保留本端设计不硬搬。
4. **12-17 下午补齐 #31、#32、#34、#35**：已复核并单测通过（见第五节），未做真机 / 实房验证；随后完成 #33 核对与回归、#36 游客多周期权益保护，#40 购后引导确认流仍待确认。
5. **安卓 `14fa72df` / 鸿蒙 `b6e28111` 新增项**：见第六节；英文换边提示已修，九球 0 分事件经复核保留安卓 1–99 迁移口径不改，篮球进攻时限列为独立功能待评估。

## 五、证据边界

- 12-17 对 #14–#25、#30、#37 完成构建与单测验证：`xcodebuild build-for-testing` 成功；JifenCore `NineBallPenaltyRulesTests` 7 项 + `NineBallShotTests` 6 项通过；`jifenTests` 中 `MatchTitleAccessTests` 7、`SportsSetupDraftTests` 36、`BadmintonOpeningCourtTests` 17、`GroupBilliardsTests` 15、`SetupChoicesTests` 3、`LocalizationIntegrityTests` 38、`ScoreboardDisplayTests` 18、`CardSeriesParityTests` 3、`UnoSeriesParityTests` 3、`NativeCueRoomTests` 14、`CoScoringProtocolTests` 19、`LocalScoreboardDisplayStateTests` 46、`ScoreboardRecordV4Tests` 110 全部通过；`localize.py validate --all --require-reviewed --check-resources` 无 blocker。
- `NativeCueRoomTests.testCardRoomMatchesAndroidStateAndRecordRows` 原 7 处失败源于旧单局夹具与 3.6 房间多局语义不一致（结算后保持 LIVE 等待 `next_game`/`finish`）；已按新语义更新断言并新增 `testCardRoomSeriesAwaitsNextGameOrFinish`，现 14 项全过。
- 12-17 下午对 #31、#32、#34、#35 的补充验证：`swift test --package-path Packages/JifenCore --filter ThreePoolTests` 通过；`xcodebuild build-for-testing` 成功；`jifenTests` 中 `UnoRoomSettlementTests` 3、`BadmintonOpeningCourtTests` 19、`BookingStartPersistenceTests` 11、`CoScoringPendingJournalTests` 13、`CoScoringProtocolTests` 19、`NativeCueRoomTests` 14、`SportsSetupDraftTests` 37 共 116 项全部通过（`-resultBundlePath` 在 `~/Library/Developer/jifen-ios-test-artifacts/runs/20261217T082508944311Z-uno-room-31-32-35/`）。
- 12-17 提交前二次复核验证：`swift test --package-path Packages/JifenCore` 全量 497 项通过；`xcodebuild build-for-testing` 成功；`jifenTests` 相关的 `GuestMembershipEntitlementTests` 6、`UnoRoomSettlementTests` 3、`CoScoringProtocolTests` 19、`NativeCueRoomTests` 14、`BadmintonOpeningCourtTests` 19、`BookingStartPersistenceTests` 11、`SportsSetupDraftTests` 37、`ResumeSessionLifecycleTests` 31、`LocalizationIntegrityTests` 38 共 178 项全部通过（`-resultBundlePath` 在 `~/Library/Developer/jifen-ios-test-artifacts/runs/20261217T093251125758Z-precommit-review/`）；`localize.py validate --all --require-reviewed --check-resources` 无 blocker。
- 全量 `jifenTests`（`-resultBundlePath` 在 `~/Library/Developer/jifen-ios-test-artifacts/runs/20261217T093442182343Z-precommit-full/`）共 1351 项：1347 通过、2 跳过、2 失败——`ScoreboardDisplayTests.testSetupDialogLayoutParityAndBottomClearanceOnCompactSE` 与 `ScoreboardCatalogTests.testSetupDialogHeaderMetricsAndRendering` 渲染斯诺克设置弹窗时因缺少 `SessionStore` 环境崩溃；该依赖来自已提交 `2bea5d0d` 在 `SportsSetupSettingsSection` 新增的 `@Environment(SessionStore.self)`，不是本批未提交改动引入，留待后续处理。
- 未做真机 / 实房联调与 UI 自动化回归（`testSnookerSetupMatchTitleShowsOnScoreboard` 仅加了额度隔离参数，未运行）；#15 追分记录复盘为简化版，未逐项复刻安卓球台选点与按局状态；#20、#21、#34 仍只做了代码存在性检查与单测，未逐条复现原问题；#33 已做代码核对 + 零分草稿回归。
- 安卓 `76d5b5d6` 为 365 个文件的大合并，其正文小修复按条目核对；鸿蒙 3.6.1 另有非 12-16 的改动未纳入本表。

## 六、安卓 `14fa72df` / 鸿蒙 `b6e28111` 中超出本表的新增项（待评估）

- **篮球进攻时限**：安卓新增 `BasketballShotClockExpiredNotice`、`shouldShowBasketballShotClockExpiration` 与 `basketball_shot_clock.mp3`；**已对齐（本轮）**：iOS 计分板与外部投屏在开钟后进攻时限归零且未节末/完赛时显示「进攻时间到」徽标（`basketball_shot_clock_expired`），到期边沿触发重震动与专属音效 `basketball_shot_clock.mp3`（与 Android/HOS 逐字节一致，受全局震动/音效开关控制）。
- **九球追分 0 分事件**：➖ 不移植（保留安卓口径）：鸿蒙 `b6e28111` 允许配置 0 分事件入账；iOS 与安卓现有约束为九球设置分值统一迁移到 1–99（`CrossPlatformParityTests.nineBallAndroidSetupRangeMigratesEveryPointValueToOneThroughNinetyNine` 锁定），放开 0 分会导致该测试失败并与安卓迁移行为不一致；按贴近安卓原则保留现有 clamp，不修改。
- **九球经典规则帮助**：已对齐，iOS `nine_ball_*` 帮助键（148 个）与鸿蒙 `en_US/element/nine_ball_rule_help.json` 内容一致，无需再改。
- **已顺带对齐项**：投篮训练弹窗自由模式说明（`shot_training_mode_help`）、训练计分页进入不再强制横屏（`ShotTrainingScoreboardView` 移除横屏偏好持久化）、计分房间分享文案（`scoring_room_share_text`）已在 `2bea5d0d` 中同步；换边提示英文 `change_sides` 由 "Change Ends" 统一为 "Change Sides"（中/其他语言不变，44 语言目录 source_hash 同步，validate 无 blocker）。
- **记录页**：安卓 `14fa72df` 调整 `RecordPlayTime` / `RecordSegmentOverview` / `RecordSeriesComponents` 与 UNO 时间线展示；iOS 已有分段时长、时间范围/分段展示与 UNO 复盘明细，视为已覆盖，未复刻安卓逐项布局。

## 七、2026-12-17 晚范围决策与本轮收尾

- **明确不做并专项标注（后续不再处理）**：iOS 永不接穿山甲广告（未来广告只考虑 AdMob）；#27 跨年活动；#29 引导评价墙（单独标注，iOS 以后可能单独做）；房间功能；黑八 / 追分本轮暂缓；#26 权限按钮配色保留 iOS 设计差异。详见 `docs/audits/ios-3.6.1-scope-decisions-2026-12-17.md`。
- **本轮补齐**：SessionStore 环境崩溃修复；篮球进攻时限提示/音效；双打使用说明四角布局（`f69eeb1e`）、单双打震动统一（`5d03e174`）、导航标签主题色（`20df282f`）复核已对齐；三人台球 `a771bb33` / `abeda542` 差异核对已对齐；牌类盘末弹窗 `f0371024` 复核已对齐；引导评价位置与点击震动 `6b98fdec`（iOS 适用部分）、引导付费页即时关闭与窗口高度适配 `c8fe09e2` 复核、#40 购后引导确认流、#28 App Store 评分展示（iTunes lookup API + 发版分数 5.0 兜底）。
- **本地化**：新增 6 个 key（`basketball_shot_clock_expired`、`guest_purchase_success`、`guest_purchase_success_message`、`guest_purchase_bind`、`guest_purchase_later`、`membership_rating_accessibility`），en / zh-Hans / zh-Hant 为正式文案，44 个生成语言目录与 `.lproj` 先写入英文兜底；`localize.py validate --all --require-reviewed --check-resources` 无 blocker。
