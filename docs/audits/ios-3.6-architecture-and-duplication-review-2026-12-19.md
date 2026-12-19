# iOS 3.6｜架构与重复实现小报告

**建议：可以继续沿用 3.6 的产品结构；在继续堆叠协同和九球规则前，优先收住两个架构问题。没有发现应直接删除的整套重复业务文件。**

## 范围与结论边界

- 只读核对 `3.5` / `origin/3.5` 基线 `50c6c2b8` 到本地 `3.6` / `origin/3.6` 的 **`7fe8b33a`**，两引用指向同一提交；区间 69 个提交。不把本地未提交修改或较晚的 worktree 混进 3.6 的新增范围。
- 共发现 233 个改动或新增的生产 Swift 文件，其中 61 个是新增文件。逐项看结构标记、关键流程并扫描跨文件同签名/同体，人工复核所列例子；不是逐行审查，也没有全平台代码去重或构建/实机验证。下文“重复”指冗余设计与维护成本，不代表语法或编译错误。

## 1. 两处需要优先收口的架构问题

### 高｜共享会话却没有单一桥接所有者

原结构是屏幕/ViewModel 使用独立状态，投屏接收端使用 `RemoteDisplaySession`。3.6 为协作新增会话，现让篮球、S1 和赛事三类桥接器都可复用同一个 `CoScoringSession.shared`。但会话的更新/冲突/拒绝/结清逻辑放在一组可写回调上，注册身份与回调绑定是两套机制。

- [CoScoringSession.swift](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/CoScoringSession.swift#L67)、[注册桥接](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/CoScoringSession.swift#L935-L948>) 和 [S1 桥](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/CoScoringS1Bridge.swift#L117-L185>)、[篮球桥](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/CoScoringBasketballBridge.swift#L112-L183>)、[赛事桥](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/NativeRoomProjectBridge.swift#L68-L79>)。新桥初始化会覆盖旧桥的回调；旧桥 `detach()` 不核对自己是否仍是当前所有者，直接清空会话回调。
- **一个静态可见的触发路径**：主房间结算后仍保留 `showBoard`，[返回房间再打开计分板](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Features/Display/CoScoringRoomViews.swift#L1213-L1220>) 会再建一个 `CoScoringActiveBoard`，原板没有经过 `projectStartRevision` 更换分支的 `detach()`。此时身份注册会换成新桥，但 `onSnapshotUpdated` 已被新桥覆盖为只弱引用新桥，旧桥的强回调反而留下。旧桥还能沿重试任务发结算或事件；当前台账检查主要约束在途恢复提交，非身份恢复路径还会直接走 [sendProjectCommit](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/CoScoringSession.swift#L989-L1030>)；旧桥还可能被新桥的结清流程当成 `drainPending` 等待。已有权限与项目代际检查是重要保护，但不能替代“一个板只有一个活动所有者”。这是根据代码路径识别的生命周期风险，未做线上复现或实房计分验证。
- **把本地逻辑收进协调层，不改协议**：由会话维护单个活动接收者（同项目同身份时幂等绑定，更新发包许可仍按桥身份和 `opId`），或由页面一个 owner 管理重建/释放。只在身份断言通过后释放，用 `weak` 引用和任务代际防迟到操作；不要继续给共享会话新增可变回调。验收包括结算→返回→重开、换项目、收回权限、切号。

### 中｜“纯规则包”与平台适配的边界未贯穿整批新增内容

原有 `ScoreCore → RecordCore → SessionCore/PersistenceCore/LinkCore/LinkSync`，iPhone 的 `Core/CloudSync` 和 SwiftUI 门面负责 UI/IO。3.6 的独立 `ThreePool` 模型、`UnoSeriesRules` 和 `CardSeriesRules` 放进 `ScoreCore` **方向正确**。问题在于同功能存在不同的实现位置和职责：

- [九球意图转换](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/NativeRoomNineBallRules.swift#L264-L316>) 在 `NativeRoomProjectBridge` 包里把网络事件转成意图后调用 `NineBallChaseReducer`，这一薄转换是有意适配；但 [NativeRoomTrainingMulti.swift#L91-L179](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/NativeRoomTrainingMulti.swift#L91-L179>) 里的 `MultiRoomRules` 本身执行计分状态变更，[CardRoomRules](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/NativeRoomCardRules.swift#L204-L350>) 同样如此。后者不是协议编解码器，而是 App 层业务 reducer；测试或离线流程不能只靠 `ScoreCore` 复用。
- [NativeRoomCueRules.swift](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/NativeRoomCueRules.swift#L42>)、[删减时间线回放](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/NativeRoomCueRules.swift#L246-L264>) 和 [Court 规则](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/NativeRoomCourtRules.swift#L329>) 把协议回放、规则和 SwiftUI 页面放在同一网络层文件。Core 与记录应只依赖 Version、参与者、动作等值，不需要认识 Socket，也不应让规则代码操纵 `ViewModel`。
- **不建议把 `ThreePool` 拆回 App，也不建议整合现有的 S1/S2 运动引擎**。车轮战不是双队 S1，八球是独立 S2；应把已有的求解、动作校验和事实投影留给纯模型，适配层负责 wire 映射、持久化/显示。进一步把 `MultiRoomRules` 与 `CardRoomRules` 的下注/局分决策移到无 UIKit/网络的规则包，再让在线与离线调用相同入口。先移动一类（如斗地主），不要一次重写所有桥。
- **影响范围**：如果只在 App 层调用规则，纯 Swift 包与离线测试不能直接覆盖这类决策。例如 [CoScoreBasketballDisplay.participants](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/CoScoringProtocol.swift#L618-L720>) 拼装只读体育展示帧，与新的房间 UI 有可复用部分；读只桥仍只是 `ScoreboardDisplayState`，没有强迫都复用同一套 UI。三条现有数据通道（本项目、协同、投屏）应共享显示 DTO 或投影，不需合成同一个网络会话。

## 2. 重复了什么；哪些不算冗余

### 优先合并的重复（同类职责、真实多份实现）

| 类别 | 新增例子 | 建议保留的所有者 |
|---|---|---|
| 提交/恢复队列的状态机被复制到三个桥 | [篮球桥](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/CoScoringBasketballBridge.swift#L168-L210>)、[S1 桥](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/CoScoringS1Bridge.swift#L256-L283>) 对 `refreshPendingCount`、恢复状态、只读迁移和台账处理各自写；[三处 `persistLiveQueue`](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/NativeRoomProjectBridge.swift#L213-L233>) 也分别组装队列。 | 台账与提交队列只留一份，运动/牌的 `apply`、编码和显示投影留在各自的适配器。**不能按签名相同直接合并**：恢复提交、重放、回包确认和 `drainPending` 已有差异，合并时用相同账本用例锁住原行为。 |
| 视图文件承载业务逻辑与持久化出口 | [九球规则回放](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/NativeRoomCueRules.swift#L201-L289>) 位于桥；[三人台球记录](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Features/Records/ThreePoolRecordDetailSection.swift#L9-L76>) 同时放状态模型、标签与统计，四个 View 共 1084 行；[PlaySegmentSupport](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Features/Records/PlaySegmentSupport.swift#L8>)（641 行）同样混分时、记录准备和手动恢复。 | 节点：模型/求解；边：编码/持久化；UI：展示与交互。文件本身也可存在，不必为了少文件而塞进 God file。 |
| 同类交互多份实现 | [`shareCode()`](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Features/Display/CoScoringRoomViews.swift#L1525-L1547>) 和 [宿主版本 2605–2630](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Features/Display/CoScoringRoomViews.swift#L2605-L2630>)；调用路径和失败提示不同。 | 一个分享 builder，返回分享/回退结果，保留各自的 toast。新板与旧板不要拆成两套服务。 |

对同一批新增源码做精确文件哈希筛查，未找到两个产品 Swift 源文件逐字节相同，也未识别出整套重复的正式业务模块或死文件。小文件如图标、规则说明、显示卡不是冗余；求体积先拆大文件不解决上述耦合。

### 难维护的巨型文件：不等于重复文件

以下都是 3.6 新文件。应切分职责，不新增一个同名“工具包”把问题挪走。

| 新文件 | 行数 | 放在一起的职责 / 建议切点 |
|---|---:|---|
| [CoScoringSession.swift](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/CoScoringSession.swift>) | 1632 | 建房/入房/恢复、实时事件、权限、桥路由、持久化、记账。先抽 room membership 与 projection journal，保留页状态薄门面。 |
| [CoScoringRoomViews.swift](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Features/Display/CoScoringRoomViews.swift>) | 3072 | 首页、房间、共享入口、宿主/访客计分、弹窗。拆成交付页、共享管理、共享房间、计分宿主壳；不要将规则拆进新 View。 |
| [NineBallShotPanelView.swift](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Features/Scoreboard/Sports/Billiards/NineBallShotPanelView.swift>) | 1665 | 多个输入/错误/撤销面板与规则 UI；先拆各自面板，磁盘解码与规则执行留给 Core。 |
| [ThreePoolScoreboardView.swift](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Features/Scoreboard/Sports/Billiards/ThreePoolScoreboardView.swift>) | 1366 | 记分路由、训练记录归档、即时写盘点、恢复、显示编排。 |
| [ThreePoolRecordDetailSection.swift](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Features/Records/ThreePoolRecordDetailSection.swift>) | 1084 | 记录模型、标签、概览、复盘、时间线；拆 UI 段，统计下沉纯模型。 |
| [CoScoreS1Protocol.swift](</Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/CoScoreS1Protocol.swift>) | 1336 | codec、显示投影、初始化工厂、参与者、双打名；wire DTO 可保薄，factory / projection 应换到明确的平台适配文件，Sport 正常默认规则指向普通 S1 即可。 |

## 3. 建议顺序（先小步，不重新设计产品）

1. **P1**：理清单一活动桥及释放条件，添加上述重开/换代际回归。不先合并复杂协议。
2. **P2**：台账、请求和状态机各一个所有者；把一次排队的在线/离线结果对齐，再消除三份重复队列。优先从新增的九球/牌类元数据抽取页面外的纯规则，每轮做一个功能并复用原测试。
3. **P3**：按稳定接缝拆巨型文件、合并分享 builder，运行规则包和聚合后双向串行化测试；不要将 `NativeRoom*Rules` 整目录倾倒进静态函数类，也不要删除测试替身或所有相似 UI。

**不用改的**：`GameType`、球队身份/屏幕左右，现有多端 codec 字段，既有 `RemoteDisplaySession` 只读边界，本地记录与投屏格式；这些不能因“代码相似”直接删。对已审阅的新增入口和主要规则用例，未发现必须撤销的新功能或独立业务路线被替换。

## 4. 二次确认与保守整改（2026-12-19）

本轮基于当前工作树核对，不改变第 1–3 节原先的已提交区间。确认会话所有权、多人计分纯规则复用及房间码分享存在具体整改空间；没有重构三套提交队列或改变房间服务端协议。

- **P1 已处理**：`CoScoringSession` 使用单个活动桥接注册项，同时管理接收回调、权限回调、结清回调及释放动作。替换桥时先使旧注册失效，再取消旧桥重试和订阅；旧桥再执行 `detach` 无法清空新桥回调。发包和待确认队列持久化受活动桥身份、房间、项目代际及已存在的授权条件约束；保留各桥原有的幂等 opId、恢复与重放语义。S1 房间结清进一步计入已恢复的待确认操作，避免只检查尚在内存里的新操作。
- **P2 小步处理**：`MultiRoomRules` 的调分、设分、改名和编辑通过已有 `MultiParticipantReducer` 完成，保留房间 wire 格式、时间线窗口和进出局流程。斗地主、掼蛋、升级已经调用各自 ScoreCore reducer，因此暂不搬动 `CardRoomRules` 的协议及记录适配。三套提交队列、巨型页面的拆分需要在覆盖恢复与冲突语义后逐步展开，本轮保留原结构。
- **P3 小步处理**：两个房间码分享入口复用 `CoScoringShareSupport.shareInvite`，保留各入口现有的失败提示口径。
- **回归**：iPhone 模拟器定向 122 项通过、0 失败。其中新增跨三类桥的同房间重开/迟到 detach 回归，以及多人调分边界和时间线压缩回归，既有账号切换、换项目、权限撤销、重连、冲突、恢复提交测试均通过。两仓 `git diff --check` 通过。
- iPhone SE 真机 Debug 首次链接因 Mac 数据卷空间不足失败（errno 28）；13:43 空间暂时恢复后重新构建通过。真实房间复验尚待完成。当前豆包仍在使用 SE/Nova 9 测试房间，未接管或覆盖安装。原始测试结果见 `~/Library/Developer/jifen-ios-test-artifacts/runs/20261219T051814668071Z-coscore-bridge-ownership-audit-repair/`。外部证据按项目保留期限管理。
