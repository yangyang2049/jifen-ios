# 全量审计问题清单（2026-11-29，分支 3.5 @ `0e7df492`）

**范围**：六路只读静态审计（手表端 / 数据层与计分引擎 / 手机↔手表联动链路 / 记分全生命周期 / 辅助功能全族 / 服务层与集成）+ 3 项关键发现人工复核。
**方法**：未运行构建/测试；所有条目带 file:line 证据；近 5 个修复提交（`0e7df492`/`3fbbfdb6`/`923aab00`/`faeda81f`/`e47e52b8`/`9d045022`）经逐行核对全部真实落地。

**本轮处理结果**见[二次复核](#二次复核2026-11-29)。34 项中有 16 项做了代码、清单或说明改动，5 项撤回缺陷定性，13 项本轮保留原实现。部分条目仍有待实测、政策披露或后续设计工作。

**3.5 发版口径**：本次使用包含 16 项处理结果的工作区代码作为候选，另外 18 项本次发版无需追加代码改动。多人计分门禁已在本次审计工作区通过。提审使用的候选应包含这批修改，并按发布流程记录版本、源码修订和门禁结果。App Store Connect 的公开隐私标签仍需按实际收集的数据核对和补齐（2026-12-20 已并入 `TODO.md` P1「App Store 公开隐私标签补齐」）。

**初审标记**只表示发现当时的确认程度。✅ 表示初审已通过静态代码确认，✅✅ 表示当时又经一人复核，❓ 表示仍需验证，📋 表示初审时有设计取舍。是否修复以二次复核表为准。

**给处理 agent 的注意事项**：
1. 「已撤回 / 待定」一节记录的是**已确认的设计意图**，不得再当缺陷重报。
2. `BUGS_AND_OPTIMIZATION_REPORT.md` 为历史文档，多项结论已复核不成立，不得直接引用。
3. "云同步三端未实现等后端"为过期结论：客户端已完整实现（MatchSync REST + WS 25 种消息 + 个人记录云同步引擎 + 常用名/地云同步），仅后端端点实际部署待验证。

---

## P1（1 条）

| ID | 问题 | 位置 | 状态 | 建议修法 |
|---|---|---|---|---|
| P1-2 | **红黄牌页 Duo 压灵动岛**：无条件 `.toolbar(.hidden, for: .navigationBar)` + 返回按钮仅 `.padding(.top, 4)`，Duo（iPhone19,4）内屏上返回按钮落在灵动岛区域，可能不可点/误触。`d7e86a90` 修了骰子/抛硬币/哨子/倒计时，唯独漏了本页 | `jifen/Features/Tools/RedYellowCardView.swift:42,52`；对照组 `DiceToolView.swift:67-76` | ✅✅ | 照抄 DiceToolView 模式：`.toolbar(DuoToolLayout.isDuo ? .visible : .hidden, for: .navigationBar)` + Duo 下用系统返回 |

## P2（15 条）

| ID | 模块 | 问题 | 位置 | 状态 | 建议修法 |
|---|---|---|---|---|---|
| P2-1 | 数据层 | `saveManualPayload` DispatchSemaphore 主线程同步写盘：掼蛋/斗地主等手动计分板每次 tap 阻塞主线程一次文件写+actor 往返，高频点击掉帧、连点吞响应 | `Packages/JifenCore/Sources/PersistenceCore/PersistenceCore.swift:376-391`；调用方 `GuandanScoreboardView.swift:1062`、`DoudizhuScoreboardView.swift:1294`、`MultiScoreboardView.swift:1864`、`BaseScoreboardController.swift:325`、`ShotTrainingScoreboardView.swift:946`、`ReducerScoreboardRecordPersistence.swift:330` | ✅ | 改 async/await 桥接；或保存去抖、非关键动作降频 |
| P2-2 | 手表 | 抢分板/足球**本地完赛绕过统一落库**：直接构造 `WatchScoreboardRecord`，缺 `game_end`/`.matchFinished` 动作 → 手机端 recap 分代/趋势/详情页"比赛结束"行受影响（高频：足球+全部球拍族；`recordAutoSyncEnabled` 默认开会回传）。winnerSide 缺口已由 `MatchRecordProjector.resolvedWinner` 按比分推断缓解 | `jifenWatch Watch App/Scoreboard/WatchRallyScoreView.swift:1111-1122`（`transferLocalFinishedRecordIfNeeded`）、`WatchFootballScoreView.swift:1016-1033`（`saveRecordIfNeeded`）；统一口径参照 `WatchReducerSessionStore.swift:496-531` | ✅ | 改走 `WatchReducerSessionStore.saveFinishedRecord`（其余 6 板已走通，照抄） |
| P2-3 | 生命周期 | **endTime/duration 用落库墙钟**：完赛弹窗停留/后台挂起/48h 归档时 duration 偏大（分钟级到几十小时）。真实时间戳就在 detailedActions 末条 matchFinished 动作里；undo 已在取 intent 时间戳证明可取 | 手机 6 处：`BaseScoreboardController.swift:223-224`、`ReducerScoreboardRecordPersistence.swift:251,289`、`GuandanScoreboardView.swift:1003,1026-1027`、`DoudizhuScoreboardView.swift:1234`、`MultiScoreboardView.swift:1792`、`ShotTrainingScoreboardView.swift:885`、`RallySessionStore.swift:719-720`；手表 8 处：`WatchRallyScoreView.swift:1113`、`WatchFootballScoreView.swift:1024`、`WatchTennisScoreView.swift:854`、三板球、`WatchArcheryScoreView.swift:748` | ✅ | 取 matchFinished 的 `epochMilliseconds`（照 `RallySessionStore.swift:424` undo 的现成写法） |
| P2-4 | 生命周期 | 状态机代（球拍/网球/篮球/台球三支）**杀进程有 in-flight 丢失窗口**：持久化是异步 Task 串行链，记分后立即杀 app 最后 1-N 个动作可能丢（写盘原子但排队未执行；手动代同步写无此窗口） | `jifen/Features/Scoreboard/RallySessionStore.swift:663-666`（`enqueuePersistence` 链）；onDisappear 才强制 flush `RallyScoreboardView.swift:891-903` | ✅ | 得分/完赛等关键动作同步 await 落盘；scenePhase 变化时 flush |
| P2-5 | 数据层 | **CanonicalMatchRecord 仅 v1 无前向兼容**：未来手表写 v2 → 旧手机直接 throw 拒收 → 手表 pending 重投 → 撞手表 500 条淘汰上限，链式丢数据 | `Packages/JifenCore/Sources/RecordCore/CanonicalMatchRecord.swift:23`；拒收点 `jifen/Core/Link/WatchLinkMenuSupport.swift:143-145` | ✅ | 解码宽容未知字段 + schemaVersion 向下兼容窗口期 |
| P2-6 | 数据层 | **resume 索引不对称健壮**：`schemaVersion != 1` 的快照 load 静默返回 nil 不清理 → Home 条目永久存在、每次扫描重试；孤儿快照（有快照无索引）永不回收（只清"有索引无快照"的反向孤儿）。完赛记录库无此问题（设计好：正文真相源/索引可重建/迁移有备份） | `PersistenceCore.swift:411-415,540,555`（静默 nil）；`:250-264`（`liveEntriesWithExistingSnapshots` 只清反向） | ✅ | load 失败时清索引条目；补"有快照无索引"回收 |
| P2-7 | 辅助 | **云同步使用量统计死代码**：`noteNameUsed/notePlaceUsed` 全仓零调用 → useCount/lastUsed 恒 0 → 服务端"按使用频率修剪"（BASIC/VIP trimming）拿不到真实数据；本地插入是新名插头部 → 长期用户高频常用名可能被误删 | `jifen/Features/CommonData/CommonDataCloudSyncManager.swift:266-290`；服务端修剪约定 `CommonNamesManager.swift:41-42`；插入策略 `:81,112` | ✅ | 在开局选名/记分板改名处接线这两个回调；或去掉服务端频率修剪依赖 |
| P2-8 | 辅助 | **小组同步主线程全量读所有计分记录**：`@MainActor GroupStore.sync()` 内同步 `loadAllRecords()`（每条同步 `Data(contentsOf:)+JSONDecoder`），触发于每次网络恢复/refresh/结果上传；后台版 API 已存在未用 | `jifen/Features/Groups/GroupRepository.swift:500` → `ScoreboardRecordManager.swift:568-592`；现成替代 `loadAllRecordsInBackground()` `:1157-1163` | ✅✅ | 换 `loadAllRecordsInBackground()` |
| P2-9 | 辅助 | 身份库 identity.json **每保存一条记录主线程 atomic 全量重写**，`recordLibraries` 每条历史记录占一键，无分片无压缩，随记录数线性膨胀 | `jifen/Features/Identity/ParticipantIdentityStore.swift:402-410`（写）、`:115-134`（键结构） | ✅（写路径；性能幅度 ❓） | 防抖合并写；recordLibraries 分片或迁出主文件 |
| P2-10 | 联动 | **终态帧/重试引擎是无消费者死代码（契约漂移）**：`LinkSessionEngine` 头注释宣称的 phone 接收压缩终态帧契约未实现——两端入站路由只接 `.envelope`，terminalFrame/oversize 静默丢弃；`pendingControl`/`LinkDeltaActionTracker`/`retryDue` 两侧 app 零调用。未来若启用 `engine.send(.matchFinished, compress:)` 会静默丢完赛信息 | `jifen/Core/Link/PhoneWatchLinkMessageHandling.swift:10-11`、`WatchLinkMessageHandling.swift:31`；契约声明 `LinkCore/LinkSessionEngine.swift:32-45` | ✅ | 实现或删除二选一（建议删） |
| P2-11 | 联动 | transferFile **读取失败静默丢帧**：`try? Data(contentsOf:)` 失败 → DEBUG print 后 return，watchOS 回调返回即删 incoming 文件；自愈靠手表 3s resyncRequest 重发（弱连接多等一轮） | `Packages/JifenCore/Sources/LinkCore/LinkCore.swift:2019-2028`；自愈 `WatchLinkIntentSync.swift:319-351` | ✅ | 读失败回错误帧触发对端立即重发 |
| P2-12 | 联动 | 混版本触发的"权威不可用"**锁死无自动恢复**：旧版本帧 → `markAuthorityUnavailable`，之后 `requestRecovery` 默认跳过不可用句柄、`sendPending` 直接 return、`canEditLinkedMatch=false`，直到用户手动"同步比分"（`syncLinkedScores` 传 `retryUnavailable:true`）或开新局 | `WatchLinkMessageHandling.swift:33-37`、`WatchLinkIntentSync.swift:323,513`、`WatchLinkService.swift:275`；手动恢复 `WatchLinkSession.swift:199-206` | ✅ | 收到正常版本帧时自动清 unavailable 标记 |
| P2-13 | 服务 | **隐私清单疑似漏报**：选手姓名/队名（常用名云同步）、身份别名/nameSnapshot、反馈图文、头像、计分记录均上传自有后端，但 `NSPrivacyCollectedDataTypes` 仅声明 PurchaseHistory+UserID；按苹果口径"传输离开设备即算收集" | `jifen/PrivacyInfo.xcprivacy`；上传点 `PersonalRecordsCloudSync.swift:17-38`、`CommonDataCloudSyncManager`、`FeedbackAPI.swift:33-68`、`SessionStore.swift:301` | ❓ | 补 Other User Content 类目（合规定性后） |
| P2-14 | 服务 | **Firebase 无条件收集、无遥测开关、首启隐式同意**：`FIREBASE_ANALYTICS_COLLECTION_ENABLED=true` + `collectionAllowed` 默认 `{true}`，全仓无 `setAnalyticsCollectionEnabled`/consent 调用；设置页无开关。遥测字段本身干净（37 事件 34 参数全枚举/计数，无姓名/地名/自由文本） | `Info.plist`、`AppAnalytics.swift:359-373`、隐式同意 `jifenApp.swift:430-440` | ✅ 代码 / ❓ 政策文本一致性 | 核对隐私政策文本；考虑设置页开关 |
| P2-15 | 辅助 | **弹幕页 Duo 未换系统导航（提交信息与实现不符）**：`d7e86a90` 声称"弹幕与计时类页面在 Duo 上显示系统返回与工具栏"，实际该页 `.toolbar(.hidden)` 未加 `DuoToolLayout.isDuo` 条件，仍自绘返回，只加了 +16pt 让位 | `jifen/Features/Tools/FullscreenBarrageView.swift:78,162,258`；让位 `:154,168,223,282` | ✅ | 补 Duo 系统导航分支，与提交信息对齐 |

## P3（18 条）

| ID | 模块 | 问题 | 位置 | 状态 | 备注/修法 |
|---|---|---|---|---|---|
| P3-1 | 手表 | 500 条淘汰不区分 `syncState == .pending`（按 timestamp `dropFirst(500)`；索引重建同样截断） | `WatchRecordManager.swift:313-325,342-366` | ✅ 📋 | outbox 自包含 payload 已兜底数据送达；仅 autoSync 关用户的本地历史可见性损失，淘汰无提示 |
| P3-2 | 数据层 | 篮球 resume bundle 随时钟 tick 线性膨胀：每秒 `apply(.tickClock)` 追加一条 `stateChanged` 事件，40min×4 节≈万条，每次保存全量重写序列化 | `SessionCore.swift:374`（`events +` 无界累加）+ `BasketballSessionStore.swift:313-318` | ✅ | tick 不进 undo/timeline 是对的；补事件数组剪枝/压缩 |
| P3-3 | 生命周期 | 零操作比赛（只有换边/改名等非记分操作就结束）静默无记录无提示——足球已修（`hasProgress \|\| finished`），升级/斯诺克/八球/九球未修 | `ReducerScoreboardRecordPersistence.swift:245`（`guard actionCount > 0`）；已修参照 `FootballViewModel.swift:386-392` | ✅ | 照足球模式补 `finished` 判定 |
| P3-4 | 联动 | 每场联动数据磁盘残留永不回收：手机 `seed-*/names-*/projection-*`、`operations-*` 日志归档、手表 `watch-intent-*`/retained/墓碑；仅"数据重置"清目录；`results(after:)` 宽游标回放 O(全部归档) | `PhoneLinkedIntentCoordinator.swift:326-331`、`LinkOperationJournal.swift:55-60`、`WatchLinkIntentSync.swift:842-844`、`WatchLinkReliability.swift:190-192` | ✅ | 会话结束 N 天后按场次回收 |
| P3-5 | 联动 | 手表本地 checkpoint 损坏无法自愈：load 校验失败抛 `invalidCheckpoint` → 恢复仅报错，损坏键残留、续玩入口消失（数据保留至重置；原子写已降低概率） | `WatchLinkedIntentCoordinator.swift:189-211` → `WatchLinkIntentSync.swift:831-840` → `WatchLinkReliability.swift:216-228` | ✅ | 损坏时清键+提示用户重建 |
| P3-6 | 生命周期 | `UnfinishedGameSummary` switch `default: return nil`：未来新增状态机项目会落 default → 首页报"存档损坏无法恢复"（当前项目恰好全覆盖） | `UnfinishedGameBarView.swift:54-122`；报错路径 `HomeTab.swift:860-866` | ✅ 📋 | 前瞻性：新增项目时必补分支 |
| P3-7 | 辅助 | 常用名称"选手"Tab 空态缺失：`emptyState` 仅 `.team` 分支渲染；选手 Tab 编辑/搜索无结果时列表完全空白 | `CommonNamesManagementView.swift:75-79`（条件 `:259-261`） | ✅ | 补空态视图 |
| P3-8 | 辅助 | 空态引导文案指向**不存在的入口**：写"在「设置」-「数据」-「常用名称管理」中添加"，实际入口在首页，SettingsView 无任何 CommonNames 引用 | `SportsSetupCommonNameViews.swift:40`；实际入口 `HomeTab.swift:439,442,1557,1559` | ✅ | 改文案指向首页 |
| P3-9 | 辅助 | 棋类双计时器不持久化：`BoardTimerConfig` 无 Codable/AppStorage，pop 即丢局（秒表/罚时都持久化，行为不一致；用户可能以为暂停的对局会回来） | `TimerToolStateStore.swift:64-66`（只存 stopwatch/countdown） | ✅ | 配置加 Codable 落盘 |
| P3-10 | 生命周期 | 滑屏截图分享的临时 PNG 写临时目录后永不清理（记录详情路径有 `cleanupShareFile`，此处没有） | `ScreenshotSaveCoordinator.swift:204-207`；对照 `ScoreboardRecordDetailPage.swift:1215-1218` | ✅ | 照 cleanup 模式补删除 |
| P3-11 | 辅助 | "关联为我"后同名选手名从管理列表消失且无任何"已关联"提示（名称仍在、可被开局选中；有意设计但易困惑） | `CommonNamesManagementView.swift:30-35` | ✅ 📋 | 加"已关联"角标或分区 |
| P3-12 | 辅助 | Duo 硬件判定双源：TimeoutCountdownView 复制一份 `model == "iPhone19,4"` 判定而不复用 `DuoToolLayout.isDuo`，后续机型适配会漂移 | `TimeoutCountdownView.swift:57-68` vs `ToolDefinitions.swift:3-19` | ✅ | 改用 `DuoToolLayout.isDuo` |
| P3-13 | 服务 | WS token 拼 URL query（`?token=`），rtToken/wsToken 可能进服务端/代理日志 | `MatchWebSocketManager.swift:212-213` | ✅ | 换 header 或短时一次性 token |
| P3-14 | 服务 | 语音播报与 VoiceOver 无协调：无 `isVoiceOverRunning` 检查，播报与 VoiceOver 语音并行叠加 | `SoundManager.swift:44`（audio session）区域 | ✅ | VoiceOver 激活时跳过/降级播报 |
| P3-15 | 服务 | AppAnalytics 死参数 `fromPlayer/toPlayer/currentPlayer` 已声明零填充——将来误填选手名会引入 PII | `AppAnalytics.swift:57-59` | ✅ | 删除或注释警示禁填姓名 |
| P3-16 | 手表 | 高频重渲染：10 秒挑战 `Timer 0.01s`（100Hz 整个挑战期）、抛硬币 `1/60s`（动画期）；均短时受控 | `WatchTenSecondChallengeView.swift:316`、`WatchFlipCoinView.swift:194` | ✅ | 降帧或按需驱动 |
| P3-17 | 手表 | 数字弹层死状态代码：`showsRangeHint` 只赋值不渲染；确认条 `.disabled` 使 guard 分支不可达（非行为缺陷） | `WatchNumberKeypad.swift:64,195,230-232,245` | ✅ | 清理死代码 |
| P3-18 | 生命周期 | 开局入口"合并"不彻底：setup 对话框与 LaunchView 已共享（b4f5446a），但 setup→导航的异步双跳转管线仍两份 | `ScoreboardTab.swift:58-84,153-165` vs `HomeTab.swift:333-353` | ✅ | 低优先统一导航管线 |

## 已撤回 / 待定（勿再当缺陷重报）

| ID | 内容 | 状态 |
|---|---|---|
| ~~P1-1~~ | ~~会员文案 6 项权益 vs 零门控~~ | **移除（产品决策 2026-11-29）**：6 项权益是前瞻路线图，功能门控在后续版本上线；当前全功能免费+会员=社群/徽章是有意模式。可选缓和：门控上线前对未生效权益标注"即将推出" |
| ~~D-1~~ | 48h 保留按开局时间起算，进行中比赛可被强制归档 | **设计确认撤回**：`PersistenceCore.swift:129-132` 注释写明按开局起算是为防后台自动保存（篮球每秒 tickClock 落盘）让废弃比赛永生；updatedAt 语义会让忘关的板永不过期。唯一边界=跨度超 48h 的未完赛多日赛被归档（比分保全、失去续打）；软化方案=`ResumeSessionRetentionPolicy` 已参数化，按 gameType 配长间隔 |
| ~~D-2~~ | 手表删除/清空记录不通知手机 | **设计确认撤回**：手机为归档端，手表删除只管本地 |
| ~~T-1~~ | 手表本地删除先于手机确认，已入队的新增记录仍会投递 | **产品确认 2026-11-29**。手机与手表按新增记录增量同步，删除只影响操作所在设备。已入队的新增继续投递，手机管理自己的归档。 |

## 建议处理顺序

1. **立即可修**：P1-2（红黄牌 Duo，照抄现成模式）→ P2-8（一行换后台 API）→ P3-8、P3-12（文案/复用一行改）→ P3-3（照足球现成模式）
2. **小改动高价值**：P2-3（endTime 取 matchFinished 时间戳，undo 已有现成写法）→ P2-2（手表两处完赛走统一落库）
3. **中改动**：P2-1（semaphore 异步化）→ P2-4（关键动作同步落盘）→ P2-5（CanonicalMatchRecord 前向兼容）→ P2-6（索引清理对称）→ P2-7（使用量回调接线）
4. **联动契约清理**：P2-10（删死代码）→ P2-12（自动恢复）→ P2-11 → P3-4、P3-5
5. **隐私披露**：P2-13 核对实际数据与公开披露，P2-14 按已确认的产品方案继续通过隐私政策和 App Store 披露
6. **观察项**：P2-9、P3-2、P3-16、其余 P3

---

## 二次复核（2026-11-29）

复核基线为 `3.5 @ 0e7df492`。以下结论覆盖原表全部 34 项，作为本次处理结果。上方保留初审记录，优先以本节判断执行。P1-1、D-1、D-2 维持既有产品决定，T-1 已确认按新增记录进行增量同步。

| ID | 复核结论 | 证据与处理 |
|---|---|---|
| P1-2 | 已修 | 红黄牌是普通工具页。Duo 走系统返回，其余机型延用悬浮返回。 |
| P2-1 | 实际有同步 I/O，性能影响待测 | 手动计分存档确实阻塞调用者，且掼蛋、斗地主有逐次保存调用。当前没有掉帧或吞点的运行证据。直接改成异步会改变保存结果、退出、覆盖和重开顺序。保留现有写入保证。 |
| P2-2 | 原影响范围高估，已补兜底 | 手表本地足球、球拍已由 `WatchBoardBindings` 的投影生成 `.matchFinished`。改走现有统一入库，使缺终态动作的旧日志也能补齐。球拍记录 ID 采用当前局的会话 ID，重试使用同一 ID。 |
| P2-3 | 已修可复现的延迟偏差 | 手机和手表从已有结束动作或篮球终态事件取时，多人计分固定首次终态保存时间，掼蛋自动完赛补终态动作。投篮训练在结束操作同步保存并生成时间戳，手表旧日志缺时间时仍以保存时间兜底。弃赛归档仍记录实际归档边界。 |
| P2-4 | 已缩小后台窗口 | 球拍、网球、篮球和三种台球的在途写入共享系统后台执行时间，保留各自的串行顺序。进程被强制终止时，尚未提交的操作仍可能丢失。 |
| P2-5 | 未来兼容设计 | 当前手机和手表均写 v1。JSON 解码已忽略未知字段，版本号拒收用于保护有破坏性变更的协议。未来 schema 需要先定义兼容的生产端和接收端，当前没有 v2 输入触发链。 |
| P2-6 | 边界真实，保留恢复数据 | `HomeResumeSessionScanner` 对读取失败仅重试一次，仍可显示可读的旧条目。删除索引会使未来版本能恢复的存档失去入口。先移除索引是显式丢弃的一部分，反向补建也可能复活用户已丢弃的比赛。 |
| P2-7 | 已修 | 后端 `commonDataSync.ts` 对名称和地点按次数与最近使用排序。开局、计分改名、预约及小组活动接入现有计数，限于已登录的云同步账户，保持本机列表顺序。 |
| P2-8 | 已修 | 小组补队列改用现有后台读库入口。异步读库后校验原账户和鉴权版本。 |
| P2-9 | 实际有全量写，性能影响待测 | `registerRecord` 对已登记且未更改选择的记录短路。新增记录或变更归属时全量写确实存在，写入承担账户归属的一致性。保留原子提交和现有格式。 |
| P2-10 | 已更正协议注释 | 当前完赛走 typed intent commit/checkpoint。共享库的压缩终态帧与重试组件有直接测试，保留接口，移除指导应用按未接入协议收发的过时示例。 |
| P2-11 | 可恢复的传输失败，保留重试 | WatchConnectivity 回调内确实可能读不到临时文件。现有 typed intent 恢复请求和重投承担自愈。即时报错需要两端新增兼容的帧格式，缺少实际失败频度或需缩短恢复时间的证据。 |
| P2-12 | 已修 | 版本不兼容与手机明确回复比赛不可用分别记录。重连或收到兼容消息时发恢复请求，匹配该请求的检查点验证成功才重新开放计分。 |
| P2-13 | 已补仓库隐私清单，官网语音披露已发布 | 仓库清单补了姓名、图片、语音与其他用户内容的功能用途。官网 2026.11.29 版已明确 iOS 在登录且账号支持记录云同步时会把语音笔记作为对应记录的附件上传，也说明本机录音与存储。简中、繁中和英文均已线上读回。中国大陆和美国 App Store 公开标签仍仅列购买历史、标识符和使用数据，其他数据类型的公开披露待更新。[中国大陆 App Store](https://apps.apple.com/cn/app/%E5%85%A8%E8%83%BD%E8%AE%A1%E5%88%86%E5%99%A8/id6759768784) · [美国 App Store](https://apps.apple.com/us/app/iscoreboard-sports-scoreboard/id6759768784) · [官网隐私政策](https://jifenqi.com/privacy) · [Apple 数据收集定义](https://developer.apple.com/app-store/app-privacy-details/) |
| P2-14 | 产品确认暂不加独立开关 | 2026-11-29 已确认维持当前统计配置，通过隐私政策、隐私页面和 App Store 披露。已确认官网中英文政策第 4.4 节说明 iOS Firebase Analytics 的服务提供方、数据类别与统计用途，App Store 链接该政策，公开标签的「分析」已列设备 ID 和使用数据。适用市场的同意要求仍以实际审核为准。[中文隐私政策](https://jifenqi.com/privacy) · [英文隐私政策](https://jifenqi.com/en/privacy) · [App Store 公开标签](https://apps.apple.com/us/app/iscoreboard-sports-scoreboard/id6759768784) |
| P2-15 | 撤回 | 原产品决定保留弹幕的返回逻辑并下移控件，当前实现符合该决定。`d7e86a90` 的提交描述把系统返回范围写宽了。 |
| P3-1 | 保留缓存策略 | 500 条是手表本地历史缓存上限，启用同步时耐久发送队列独立持有完整负载。关闭同步时的历史上限和告知方式是产品取舍。 |
| P3-2 | 已修 | 篮球计时仍每秒更新，普通滴答省去完整状态事件，仅保留时钟边界。档案用单独的计数保留已运行秒数和旧档行为，终场边界仍带结束时间。 |
| P3-3 | 撤回 | 升级、八球、九球、斯诺克的本地结束是一次接受的操作，都会在持久化之前增加 `actionCount`。原描述混淆了记分次数和操作次数。 |
| P3-4 | 确认长期存储增长，保留数据 | 会话日志、拒收和退役标记仍用于补偿、去重与防重放。制定回收条件需要两端确认协议和离线重放上限。当前没有容量或回放延迟的实测证据。 |
| P3-5 | 确认损坏边界，保留现场 | 检查点校验失败已有报错路径。删除损坏键可能一起移除手表未确认的操作。自动重建需要手机检查点和对未确认操作的单独处置。 |
| P3-6 | 撤回 | 现行项目均有映射。新增项目时按现有规则补齐分支。 |
| P3-7 | 已修 | 选手编辑和搜索无结果时显示空态。选手浏览保留本人和已关联区。 |
| P3-8 | 已修 | 开局选择器的空态直接提供既有的「管理常用名称」入口，去掉错误路径提示。 |
| P3-9 | 产品行为 | 棋钟当前按单局管理状态。跨页面保留运行中的局需要明确离开、后台续时、恢复入口与结束规则。 |
| P3-10 | 已修 | 分享结束清理该次 PNG，找不到展示控制器时也清理，每次分享使用独立临时文件名。 |
| P3-11 | 撤回 | `ParticipantAssociatedNamesSection` 已显示「已关联本人」区和关联项标记。关联后从普通列表移入该区。 |
| P3-12 | 已修 | 罚时倒计时复用 `DuoToolLayout.isDuo`。 |
| P3-13 | 协议依赖，日志影响待证 | 服务端当前从 query 取实时 token，应用层连接日志会脱敏。生产代理日志配置和保留期限未核实。改头部或缩短有效期需要后端契约和其他客户端验证。 |
| P3-14 | 场景待验证 | 语音报分是显式开启的场边音频，主动静音会影响依赖报分的用户。保留当前播报，VoiceOver 并发效果待实测。 |
| P3-15 | 误报部分，已清理 | 棋钟换手正在发送固定座位标识 `player_1` / `player_2`。保留这两个有调用的参数并写明用途，移除确实未用的 `currentPlayer`。 |
| P3-16 | 观察 | 十秒挑战显示百分秒，硬币计时驱动短时动画。未发现持续后台跑帧或功耗证据，维持交互精度。 |
| P3-17 | 已修 | 移除未渲染的范围状态，保留按钮禁用规则和确认前的有效值校验。 |
| P3-18 | 结构调整，撤回缺陷定性 | 开局配置已共享。首页从新比赛入口发起跨 Tab 导航，计分 Tab 维护自己的路由与恢复状态。未找到两条入口的行为故障。 |

> 2026-12-20 复核：本表「已修 / 撤回 / 维持设计 / 保留原实现」的结论仍然有效，不再逐条列为待办；仍需跟踪的实测、披露与设计事项已并入 `TODO.md`：App Store 公开隐私标签补齐（P2-13 → P1）、手机↔手表真机互联/系统挂起续写/生产云同步实测与 P2-1/P2-9 性能实测、P3-13 代理日志核实、P3-14 VoiceOver 并发实测（下次测试提醒）、P3-9 棋钟持久化与 P3-4/P3-5 联动存储回收/检查点自愈（P2）。本文件不再单独跟踪。

### 验证记录

- iPhone 18 Pro 模拟器 `jifenTests` 通过 1,121 项，含篮球精简事件后仍可归档计时进度的回归。真实 APNs 探针默认跳过，共 1 项跳过。
- Apple Watch SE 3 模拟器 `jifenWatch Watch AppTests` 通过 163 项，覆盖不兼容版本后的恢复及手机明确拒绝后的锁定。
- `swift test --package-path Packages/JifenCore` 通过 443 项。新增断言覆盖篮球逐秒状态与终场事件。
- iPhone Duo 外屏和展开内屏各通过 1 项工具回归。实际进入红黄牌并通过系统返回退出，也覆盖全屏弹幕原有的返回设置交互。
- 多人计分门禁通过 3 项。使用 3.5 (90)、`0e7df492` 加本次工作区修改，在 iPhone 18 Pro 模拟器运行。
- `git diff --check` 及 iOS 隐私清单 `plutil -lint` 通过。编译告警来自既有弃用 API、actor 隔离及可选值转换等代码。
- 本轮测试覆盖模拟器。手机与手表真机互联、系统挂起时的续写及生产云同步未实测（2026-12-20 已并入 `TODO.md`「AUDIT_FINDINGS 2026-11-29 遗留实测」）。后续已只读核对 App Store 公开标签和官网政策。
- 原始测试证据保存在托管批次内，随保留策略过期。[本次复核](/Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261129T104952639049Z-audit-2026-11-29-recheck) · [多人计分门禁](/Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261129T110710911008Z-multi-score-release)
