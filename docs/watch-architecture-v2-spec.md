# Apple Watch 端数据层与双端协作层 v2 架构重塑规范（M1–M5 实施手册）

> **文档性质**：面向 DeepSeek Harness (`dsh`) 分阶段实现与 Codex 独立审查的工程级架构与落地规范。
>
> **适用仓库**：`jifen-ios`（主工程 `jifen`、手表端 `jifenWatch Watch App`、共享本地 Swift Package `Packages/JifenCore`）。
>
> **基准提交 / 分支**：M1 从 `72a0b19e` 开始。M1（`483f5c37`）和 M2（`c44479f5`）已验收。M3 从包含本规范修订的 M2 基线开始。

---

## §1 背景、目标与已锁定决策

### 1.1 背景与一次性窗口
- 产品已确认，本次 Watch 版本及手机↔手表联动协议此前从未面向用户发布。Watch 首发从空数据开始，用户没有已发布的 Watch 续玩草稿。Watch 本地数据和双端联动会话、传输队列、退役场次均按首发格式实现，无需迁移开发版数据或支持旧联动协议。
- iPhone 主端已经发布。兼容原有比赛记录、独立续玩草稿、手机个人记录、业务 `RecordSyncOutbox` 及云端和安卓/鸿蒙跨端记录格式。
- 本次重塑利用 Watch 重新上线前的窗口，一次做透四个模块（**A + B + C + D**），按 **5 个独立可编译、可测试、可提交的里程碑（M1–M5）** 推进。

### 1.2 核心目标
1. **更精简**：消灭伪历史兼容/迁移债、多轨模型翻译税、冗余单主控权移交状态机与双端镜像复制代码。
2. **更高效**：重型业务数据全面迁离 `UserDefaults`、引入 `index.json` + 单记录原子文件、引入 `WCSession.transferFile` 与增量动作同步、消除 `receive()` 10+ 次盲解 JSON 与主线程同步编码。
3. **更具扩展性**：开放式能力协商（不再被 `==` 锁死升级）、单一事实来源运动能力注册表、全部 19 项联动运动 100% Reducer 化、Phone 定序 Intent 并发同步 + Watch 乐观重放、代码层存储容器抽象（平滑预留未来 App Group / WidgetKit / HealthKit）。

### 1.3 已拍板锁定的产品与架构决策

| 编号 | 决策项 | 最终拍板口径 |
|---|---|---|
| **D-1** | 双端协作模式 | **纯 `.shared`（双端均可随时计分）**。彻底删除旧单主控权移交协议与 UI（`takeoverByPhone`、`forceTakeover`、`reclaimRequest`/`Accepted`/`Denied`、`watchBackgrounded`、`resumeDiscarded`、`authorityEpoch` 三阶段提交）；**保留双向手动「同步积分」（`resyncRequest`）** 作为弱网/丢包逃生门。Watch 离线可继续计分并提交结束请求，结束后显示「待同步确认」。联动完赛由手机定序确认，两端以同一比赛 ID 幂等落库。手机若已先确认完赛，Watch 对齐该结果并显示未纳入的离线操作笔数。Watch 独立开局可直接保存。 |
| **D-2** | 实施范围 | **A + B + C + D 全做**，其中 **D2 采用彻底版**：为足球（11 人制/5 人制）与投篮训练补齐纯 `ScoreCore` `DomainReducer`，并实现 Phone Host 定序的 Intent/Op 并发同步 + Watch 乐观重放与冲突回滚。 |
| **D-3** | D3 能力预留边界 | **仅做代码层 `WatchStorageContainer` 目录抽象**（默认落地沙盒 `Application Support/jifen-watch-v1/`）。**本次首发严禁新增任何 `.entitlements`、App Group 或 HealthKit 能力**，避免触碰 Watch Provisioning Profile 与提审证书。 |
| **D-4** | 手表本地记录上限 | 维持 **500 条**，改用 `index.json` + 单条原子文件存储，列表只读轻量索引，记录详情与正文按单条读取。 |
| **D-5** | 已发布数据的兼容边界 | 保持 iPhone 的 `ScoreboardRecord`（schema v5）、`RecordCore.DetailedScoreAction`、独立续玩草稿及 `RecordSyncOutbox` / `CloudSync` 的存储和编码兼容。Watch 联动与独立记录摄取到手机后仍适配现有 `ScoreboardRecord`。Watch 旧开发版数据和双端旧联动协议、联动续赛、联动终态队列及退役场次均无需兼容。 |
| **D-6** | 分阶段与门禁 | 拆为 M1→M2→M3→M4→M5 五个里程碑；**每个里程碑结束必须保证 `JifenCore`、手表端、手机端全量构建与单测通过**才进入下一里程碑。 |
| **D-7** | 首次公开联动 | Watch 联动在 M5 通过并发与恢复验收后首次启用。如 iPhone 提前发布，以正式候选独立验收，保持 Watch 联动未公开。 |
| **D-8** | 后三阶段安排 | M3 移除接管并统一联动恢复来源，M4 统一 Reducer 与 Store，M5 按最终 Op 协议一次抽取引擎并新增 `LinkSync`。保留现有存储容器、运动注册表和类型化 Intent。 |

---

## §2 全局红线与工程约束（DeepSeek & Codex 审查基准）

任何里程碑在编码和 Review 时都必须逐条满足以下红线：

1. **证书 / Entitlements 零改动红线**
   - 严禁修改 `/Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Config/JifenAppStore.entitlements` 或 `/Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Config/JifenDebug.entitlements`。
   - 严禁在 `/Users/yangyang/Desktop/jifenqi/jifen-ios/jifenWatch Watch App/` 下新建 `.entitlements` 文件或向 `project.pbxproj` 的 Watch target 注入 App Groups / HealthKit capability。
2. **手机存量数据与跨端兼容红线**
   - 不得破坏 `jifen/Features/Records/ScoreboardRecord.swift` 的现有 JSON `CodingKeys`、schema v5 读取及 `ScoreboardRecordFileStore` 存储路径。
   - 不得破坏 `RecordCore.DetailedScoreAction` 现有可序列化字段名（安卓/鸿蒙跨端与手机历史档案依赖这些字段）。
   - 手机业务 `RecordSyncOutbox` 与 Watch 联动终态队列用途不同。保留前者的既有存储和读取行为；后者、`PhoneLinkResumeContext` 及联动退役场次从本次格式起算。首发格式仍须保障同版本的持久化、重启恢复、迟到完赛、业务 ACK 和幂等。
3. **WCSession 工程红线**
   - **文件接收同步读取**：`WCSessionDelegate.session(_:didReceive file: WCSessionFile)` 返回后 watchOS/iOS 会立即删除临时文件，必须在回调返回前**同步**将 `file.fileURL` 读入 `Data` 或 `FileManager.default.moveItem` / `copyItem` 到持久化暂存目录后再异步派发。
   - **压缩帧前置探测**：`receive(_ data:)` / `handleIncoming(_ data:)` 路由分发时，必须先检测 `LinkFinishedEncoding` 的 3 字节魔数 `[0x4A, 0x46, 0x01]`（LZFSE 压缩的 `matchFinished` 帧无法被 `LinkEnvelopeHead` 直接 JSON 解码），先走 `LinkFinishedEncoding.decode(data)`，非压缩帧再一次性解码 `LinkEnvelopeHead` 并按 `head.kind` `switch` 路由。
   - **65,536 字节硬防线**：所有走 `sendMessageData`、`sendMessage`、`transferUserInfo`、`updateApplicationContext` 的调用都必须经过字节上限检查（交互/实时消息 ≤ `60_000` 字节；`applicationContext` 常用名分区独立预算 ≤ `24_000` 字节），杜绝 `WCSession` 原生 Objective-C 异常崩溃。
4. **DomainReducer 纯净性红线（M4/M5）**
   - `ScoreCore` 内所有 `DomainReducer.reduce(state:intent:at:)` 必须**纯函数化、确定性**：严禁在 reducer 内部调用 `Date()`、`DispatchTime.now()`、`UUID()`，所有时间/随机值必须由调用方通过 `epochMilliseconds` 或 `Intent` 参数显式传入。
5. **Xcode 工程与构建脚本红线**
   - `jifen`、`jifenWatch Watch App`、`jifenWatch Watch AppTests`、`jifenWatch Watch AppUITests` 均在 `jifen.xcodeproj/project.pbxproj` 中使用 `PBXFileSystemSynchronizedRootGroup`，增删文件自动生效；**`jifenTests` 未使用同步目录组**，在 `jifenTests/` 下新增/删除测试文件时必须同步更新 `jifen.xcodeproj/project.pbxproj`。
   - 构建/测试手表目标时，**严禁同时传递 `-sdk watchsimulator` 和 `-destination`**（会触发本机 Xcode linker filelist 路径错配），必须只传 `-destination`（见 §5）。
   - 遵守 `AGENTS.md`：实底绿色 Save/Confirm 按钮必须显式 `.foregroundStyle(.white)`；若运行产生 `.xcresult` / 截图产物，必须放到 `python3 scripts/test_artifacts.py new-run <label> --active` 托管目录并在完成后 `finish`。

---

## §3 目标分层架构与数据流图

### 3.1 分层总览

```text
┌──────────────────────────────────────────────────────────────────────────────┐
│                     Packages/JifenCore (共享单一事实来源)                      │
├──────────────────────────────────────────────────────────────────────────────┤
│ 1. ScoreCore       : GameType / TeamID / ShotTrainingState / Reducers        │
│                      (含新增 FootballMatchReducer & ShotTrainingReducer)     │
│ 2. SessionCore     : ScoreSessionMachine (同步值类型内核)                     │
│                      + ScoreSessionCore (actor 包装，保持手机侧完全兼容)       │
│ 3. RecordCore      : ScoreboardWinnerIdentity / RecordGameKind               │
│                      + CanonicalMatchRecord / DetailedScoreAction            │
│                      + 共享 ScoreActionProjector & MatchRecordProjector       │
│ 4. PersistenceCore : AtomicJSONFileStore 与通用存储原语                       │
│ 5. LinkCore        : Envelope / LinkCapability / WatchSportRegistry          │
│                      + 会话上下文、outbox、FileLinkDataStore 与三通道抽象      │
│                      + M5 LinkSessionEngine（会话生命周期与路由）              │
│ 6. LinkSync（M5）  : 类型化 Intent/Op、Phone 定序、Watch 重放、stateHash       │
└──────────────────────────────────┬───────────────────────────┬───────────────┘
                                   │                           │
                ┌──────────────────▼────────────┐  ┌───────────▼───────────────┐
                │        jifen (iPhone App)     │  │   jifenWatch Watch App    │
                │ - PhoneWatchLinkService       │  │ - WatchLinkService        │
                │   (薄 @Observable 外观)        │  │   (薄 @Observable 外观)    │
                │ - PhoneHostSequencer (.shared)│  │ - WatchStorageContainer   │
                │ - Canonical -> ScoreboardRecord│ │ - WatchReducerSessionStore│
                │   v5 薄摄取适配层              │  │ - 8 块极薄计分板 View     │
                └───────────────────────────────┘  └───────────────────────────┘
```

`LinkSync` 依赖 `LinkCore`、`SessionCore`、`ScoreCore`。两端服务按 `LinkCore` 的消息种类解码 `LinkSync` payload。定序与重放接收状态、操作和注入的时间并返回结果，连接状态、I/O 和发包由服务负责。Watch 存储仍从现有容器注入 `rootURL`，运动注册表继续映射项目与规则家族。

### 3.2 WCSession 三通道分层（替代“64KB 硬塞 + 砍动作”）

| 通道 | WCSession API | 承载内容 | 字节预算 | 离线/大包策略 |
|---|---|---|---|---|
| **① 实时交互通道** | `sendMessageData` | 握手（`setupRequest`/`Accepted`/`Rejected`）、`intentSubmit`（M5 <300B）、`intentCommit`（M5 <500B）、增量 `stateSnapshot`（M1–M4）、`resyncRequest`、`connectivityProbe`、`sessionLeft` | ≤ 60,000 B（正常 < 4KB） | 仅前台可达使用；仅带**未 ACK 增量动作** |
| **② 最新状态兜底** | `updateApplicationContext` | M1–M4 使用轻量快照，M5 只发布手机权威检查点（含比赛身份与确认版本）+ `commonNames` 轻量快照 | 总字典 < 60KB（其中常用名预算 ≤ 24KB） | 各自写入前强制预算校验，防止互相挤爆 |
| **③ 离线可靠大包** | `transferUserInfo` + **`transferFile`** | 联动完赛 `matchFinished`、手表独立完赛记录 `CanonicalWatchRecordTransfer`、常用名变更批次 `CommonNameMutationBatch` | `≤ 32KB` 走 `transferUserInfo`；`> 32KB`（或 LZFSE 压缩后仍超 60KB）走 `transferFile` | 应用队列保留完整记录，按接收端落库回执出队 |

### 3.3 M5（D2-彻底）Phone 定序与 Watch 乐观重放时序

1. Watch 先持久化本场待确认操作，再乐观重放并刷新界面。联网后按 `clientSeq` 送出。
2. 手机本地操作与 Watch 补发经同一入口。手机校验场次、顺序与幂等键，确定生效时间并执行 Reducer。
3. 手机先持久化操作处理结果，再更新确认快照及必要的完赛记录，最后发送 commit 或业务 ACK。
4. Watch 校验场次、版本及哈希，用生效时间重放或安装手机权威检查点。保存确认状态和队列进度后重放其余待确认操作。发现跳号或哈希漂移时向手机请求修复。

---

## §4 五阶段实施手册（M1 ～ M5）

> **执行规则**：每个里程碑必须严格按顺序完成，跑通本阶段适用的验收命令并独立提交后，再开始下一阶段。M3 与 M4 的纯 `.shared` 联动用于开发验收，公开启用须等 M5 验证并发计分与完赛一致性。

---

### Milestone 1 (M1)：首发存储底座、协议前向兼容与 WCSession 三通道重构
- **对应原方案**：模块 A + 模块 D3（纯代码存储容器抽象）
- **阶段目标**：消除协议未来升级锁死隐患、将 Watch 重型状态全部迁离 `UserDefaults`、引入 `WCSession.transferFile` 与增量动作传输、清零所有伪历史迁移债。

#### 1. 精确 Swift 契约与类型设计

1. **`Packages/JifenCore/Sources/LinkCore/LinkCore.swift`**
   - 将 `LinkCapability` 从封闭 `enum` 改为开放式 `RawRepresentable` struct（未知字符串值解码不失败）：
     ```swift
     public struct LinkCapability: RawRepresentable, Codable, Hashable, Sendable {
         public let rawValue: String
         public init(rawValue: String) { self.rawValue = rawValue }

         public static let independentMatches = Self(rawValue: "independentMatches")
         public static let authorityEpoch = Self(rawValue: "authorityEpoch") // M1 仍保留主控协议，M3 删除
         public static let correlatedRequests = Self(rawValue: "correlatedRequests")
         public static let durableTerminalQueue = Self(rawValue: "durableTerminalQueue")
         public static let latestSnapshotContext = Self(rawValue: "latestSnapshotContext")
         // 新增能力（M1/M5 使用）
         public static let compressedFinish = Self(rawValue: "compressedFinish")
         public static let deltaActions = Self(rawValue: "deltaActions")
         public static let fileTransfer = Self(rawValue: "fileTransfer")
         public static let sharedIntentSync = Self(rawValue: "sharedIntentSync")
     }
     ```
   - 协议版本与能力集合改为子集协商：
     ```swift
     public enum LinkProtocol {
         public static let currentVersion = 1
         public static let minimumSupportedVersion = 1
         public static let requiredCapabilities: Set<LinkCapability> = [
             .independentMatches,
             .authorityEpoch, // M1 仍运行现有主控协议
             .correlatedRequests,
             .durableTerminalQueue
         ]
         public static let capabilities: Set<LinkCapability> = [
             .independentMatches,
             .authorityEpoch,
             .correlatedRequests,
             .durableTerminalQueue,
             .latestSnapshotContext,
             .compressedFinish,
             .deltaActions,
             .fileTransfer
         ]
     }
     ```
   - 能力以 JSON 字符串表示。握手校验已支持的协议版本范围，核对信封与 setup 声明，保存双方已知能力的交集。只有双方协商通过后才启用对应的新能力。此机制用于本次首发及后续扩展，开发版协议与队列无需双读、回退或互通。
   - 拒绝原因枚举与 payload：
     ```swift
     public enum LinkSetupRejectionReason: String, Codable, Equatable, Sendable {
         case userDeclined = "user_declined"
         case unsupportedSport = "unsupported_sport"
         case incompatibleProtocol = "incompatible_protocol"
         case malformedSetup = "malformed_setup"
     }

     public struct LinkSetupRejectedPayload: Codable, Equatable, Sendable {
         public let reason: LinkSetupRejectionReason
         public let detail: String?
         public init(reason: LinkSetupRejectionReason = .userDeclined, detail: String? = nil) {
             self.reason = reason
             self.detail = detail
         }
     }
     ```
     `PhoneWatchLinkMessageHandling.handleSetupResponse` 使用 `LinkEnvelope<LinkSetupRejectedPayload>` 处理拒绝响应，双端夹具使用本次协议格式。
   - 新增增量动作差集标记：`LinkedScoreboardSetup` 增加可选字段 `public var isDeltaActions: Bool?`（`nil` 用于不声明动作差集的快照，`true` 用于追加型动作增量。撤销、重置用 `false` 和明确的 `removedActionIDs` 表示动作删除，并重置增量确认状态。接收端按 ID 保留未被撤销的并发动作，已删除 ID 在场次内持久化以过滤旧帧）。
   - `WatchLinkTransport` & `WatchConnectivityTransport` 扩展文件传输与常量：
     ```swift
     public enum WatchTransferFileKind: String, Codable, Sendable {
         case watchRecord = "watch_record"
         case matchFinished = "match_finished"
     }
     ```
     在 `WatchLinkTransport` 增加：
     - `var onReceivedFile: (@Sendable (Data, [String: Any]) -> Void)? { get set }`
     - `func transferFileData(_ data: Data, metadata: [String: Any]) throws`
     在 `WatchConnectivityTransport` 实现：
     - `transferFileData(_ data: Data, metadata: [String: Any]) throws`：将 `data` 写入 `FileManager.default.temporaryDirectory` 下唯一临时文件（后缀 `.jifenlink`），调用 `session.transferFile(fileURL, metadata: metadata)`；并在 `session(_:didFinish fileTransfer:error:)` 中清理临时发送文件。传输完成回调只用于管理暂存文件，应用内完整载荷保留到收到接收端的落库 ACK。
     - `session(_ session: WCSession, didReceive file: WCSessionFile)`：**同步**读取 `let data = try? Data(contentsOf: file.fileURL)`（或同步移动/拷贝）后立刻传给 `onReceivedFile?(data, file.metadata ?? [:])`。
     - 按最终合并后的字典校验 `updateApplicationContext` 字节预算，并给保留的常用名传输与回执补齐预算校验（抛出 `WatchConnectivityTransportError.payloadTooLarge`）。

2. **`Packages/JifenCore/Sources/LinkCore/WatchSideChannelSync.swift`**
   - 下沉双端统一预制名称库 `PresetCommonNames`（合并 `WatchCommonNamesStore.presetNameKeys` 与 `CommonNamesManager.presetNameKeys`，含简繁体及英文预设词）。
   - 为 `CommonNamesSyncSnapshot` 增加 `budgetConstrainedData(maxBytes: Int = 24_000) -> CommonNamesSyncSnapshot`：在超出 `applicationContext` 常用名分区 24KB 预算时按队名/人名尾部裁剪并保留最新条目，防止挤爆 `WCSession.applicationContext` 的 65KB 总限额。
   - **删除** `CommonNameUsagePayload`（以及 `WatchLinkTransport.transferCommonNameUsage`、`onCommonNameUsageData`、`commonNameUsageUserInfoKey`、`pendingCommonNameUsageKey`）——统一走 `CommonNameMutation`（`.add`）单通道，彻底消灭双通道重复发送。

3. **文件存储实现与容器抽象**
   - 在 `LinkCore` 中与 `LinkDataStore` 放在同一个目标里，新增线程安全文件实现 `FileLinkDataStore: @unchecked Sendable, LinkDataStore`：
     ```swift
     public final class FileLinkDataStore: @unchecked Sendable, LinkDataStore {
         private let directoryURL: URL
         private let lock = NSLock()
         public init(directoryURL: URL) { ... }
         public func data(forKey key: String) -> Data?
         public func set(_ data: Data, forKey key: String)
         public func removeObject(forKey key: String)
     }
     ```
     内部将 `key` 做安全文件名映射（如字母数字下划线连字符保留，或 SHA256/Base64URL），使用 `Data.write(to: url, options: .atomic)` 落盘，替代双端联动服务默认的 `UserDefaultsLinkDataStore.standard`。完赛队列和清理等需要验证落盘的路径使用可返回错误的写入和删除接口。
   - `PersistenceCore` 内的存储根目录抽象协议 `AppStorageContainer: Sendable`：
     ```swift
     public protocol AppStorageContainer: Sendable {
         var rootURL: URL { get }
         func subdirectory(_ name: String) -> URL
     }
     ```

4. **`jifenWatch Watch App` 侧本地存储重构**
   - **[新增] `jifenWatch Watch App/Managers/WatchStorageContainer.swift`**：
     - 默认实现指向 `FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("jifen-watch-v1", isDirectory: true)`。
     - 显式注释：未来切换 App Group 只需将 `FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ...)` 注入此唯一入口，上层零改动。
     - 统一划分子目录：`records/`、`resume/`、`link/`、`common-names/`、`outbox/`。
   - **`jifenWatch Watch App/Managers/WatchRecordManager.swift`**：
     - 改造成与手机端 `ScoreboardRecordFileStore` 同构的 **索引 + 单记录原子文件** 存储：
       - `records/index.json` 存储 `[WatchScoreboardRecordIndexEntry]`（含 `WatchScoreboardRecordSummary` 的列表展示字段 + `syncState: WatchRecordSyncState?`，无需单独维护 `UserDefaults` 中的 `watch_record_sync_states` 字典）。
       - `records/<safe-id>.record.json` 存放完整记录（含 `actions`）。
       - 上限保持 `500` 条，淘汰超出条数时同步清理对应单记录文件。
       - 索引丢失或损坏时扫描单记录文件重建，依据持久化的同步信息恢复待发送和已同步状态。索引保存单记录文件标识。正常打开列表只读取索引和文件元数据；索引更新中断后只重读发生变更的记录正文，删除或淘汰的记录不会复现。
     - 彻底移除 `legacyRecordsKey`（`"watch_scoreboard_records"`）迁移代码与 `UserDefaults` 同步状态读写。
   - **`jifenWatch Watch App/Models/WatchScoreboardRecord.swift`**：
     - 修复 `WatchScoreboardRecordSummary.init(from:)` 每次实例化 `DateFormatter()` 的问题：改为静态缓存 formatter（注意线程安全：Swift 仅在固定 locale 下或主线程使用/加锁 `NSLock`，或使用 `Date.FormatStyle` 值类型）。
   - **`jifenWatch Watch App/Models/WatchResumeSession.swift`**：
     - 从 `UserDefaults` 迁到 `WatchStorageContainer` 下的 `resume/current.json` 与 `resume/pending-finished.json`（使用 `AtomicJSONFileStore` 或串行队列原子文件）。
     - **防抖优化**：`scheduleWrite` 改为防抖整个 `JSONEncoder().encode(session)` + 后台写盘任务，主线程只保存轻量的内存 `WatchResumeSession` 引用，彻底消除每次得分在主线程同步编码全量 `undoFrames` + `actionLog`。清理与写盘使用同一串行边界，取消或隔离已排队的旧写入，避免清空后恢复已删草稿。
     - **清零伪迁移债**：删除 `legacyCleanupMarkerKey`、删除 `watch_resume_session_v1` / `jifen-v2` / `jifen/resume` 清理分支、删除 `schemaVersion == 2` 射箭 `normalizedFromLegacyPhysicalSideSwap` 迁移逻辑（当前直接起算干净的 `schemaVersion = 1` 或保留当前干净版本）。
   - **`jifenWatch Watch App/Managers/WatchCommonNamesStore.swift`**：
     - 从 `UserDefaults` 的 7 个零散 key 迁到 `WatchStorageContainer` 下的 `common-names/store.json` 单一原子文件；改用 `LinkCore.PresetCommonNames` 判断预制词。
   - **双端 `LinkService` 文件存储 & 去嵌套**：
     - `WatchLinkService` 默认 `contextStore` / `outboxStore` 改为 `WatchStorageContainer.shared.linkDataStore`；`pendingWatchRecords` 迁入 `outbox/` 文件存储。
     - `PhoneWatchLinkService` 默认 `contextStore` / `outboxStore` 使用手机端 `Application Support/<bundleId>/WatchLink/` 目录的 `FileLinkDataStore`。联动续赛、待发送完赛和退役场次直接按新格式写入与恢复，无需读取开发版旧键。同步更新 `LocalDataResetComposition.swift`，保持只清手机侧的现有语义。
     - 消除 `WatchLinkResumeContext` / `PhoneLinkResumeContext` 的双份 `detailedActions` 与 `setup.detailedActions` 冗余：在 `persistContext()` 与 `WatchResumeSession.link` 构造时，`setup.detailedActions` 置空数组 `[]`，仅由外层 `detailedActions` 持有唯一权威动作列表。
     - 移除 Watch 和双端联动的开发版旧键、旧路径和版本迁移分支。删除 `WatchGameType.basketball` / `.threeBasketball` 及 `WatchSetupModels` 中未发版过的旧档位兼容回退。

5. **WCSession 通道重构（增量动作 + 离线大包 `transferFile`）**
   - **增量动作跟踪**：在 `WatchLinkService` 与 `PhoneWatchLinkService` 中维护 `lastAcknowledgedActionIDs: Set<UUID>` 与 `inFlightMessageActions: [UUID: [UUID]]`（记录某条 `messageId` 发出的动作 id）。发送实时 `stateSnapshot` 时：
     - 过滤 `mergedDetailedActions` 中不在 `lastAcknowledgedActionIDs` 的增量动作（按时间保序）；设置 `setup.isDeltaActions = true`。
     - 每条实时帧最多 60 KB，以最终编码中实际包含的动作登记待确认 ID。`applicationContext` 检查点剥离动作并分配独立的消息 ID。
     - 收到与当前待发帧的比赛、权限和版本匹配的回执后，仅确认该帧实际承载的新增或删除 ID。还有待发历史变更时，在相同比分版本下立即发送下一批；断连时保留待发帧，恢复可达后自动重试。
     - 已确认的动作 ID 在该场生命周期内保留。手动 `resyncRequest` 和换场时重置台账。
   - **压缩与文件传输降级**：
     - `publishMatchFinished` / `notifyMatchFinished` 先生成并保存完整完赛载荷。路由判断使用未裁剪的 JSON 或双方支持的无损压缩结果。现有 `LinkFinishedEncoding.encode` 可能在返回前已裁剪动作，选择通道前不得调用该回退路径。实时预算 ≤60 KB，后台字典预算 ≤32 KB。超出当前可用通道预算时，使用已协商的 `transferFile`；对端暂不支持时保留完整待发送载荷。文件通道解码使用独立且有界的预算。
     - 独立记录回传 `WatchLinkSideChannels.transferFinishedRecord` 改为：保存后立刻按大小选择传输——编码后 `<= 32_000` 字节直接调用 `transport.transferWatchRecord(data)`（系统 `transferUserInfo` 后台排队），`> 32_000` 字节调用 `transport.transferFileData(data, metadata: ["kind": "watch_record"])`；若当前 `isReachable == true` 同时通过 `sendPendingWatchRecords` 快路径加速首屏到达（仍以 `clearPendingWatchRecords` ACK 为出队依据，保证幂等）。
   - **收包路由升级**：`WatchLinkMessageHandling.receive(_:)` 和 `PhoneWatchLinkMessageHandling.handleIncoming(_:)` 改为：
     1. 先探测 `LinkFinishedEncoding` 压缩魔数 `[0x4A, 0x46, 0x01]` → 直接进入完赛处理；
     2. 否则解码一次 `LinkEnvelopeHead` → `switch head.kind` 精确派发到对应 handler；
     3. 解码失败且 `head.kind == .setupRequest` 时回发 `LinkSetupRejectedPayload(reason: .malformedSetup)`；
     4. `handleSetupRequest` 仅为支持范围内的协议版本建立会话。已知基础能力采用子集校验，扩展能力取交集并在握手响应中确认。
   - **常用名管理**：`CommonNamesManager.swift` 改用 `PresetCommonNames.isPreset(...)`，并在 `pushCommonNamesToWatch()` 使用 `.budgetConstrainedData()`。

#### 2. 涉及文件清单
- **修改（JifenCore）**：`LinkCore.swift`、`WatchSideChannelSync.swift`、`PersistenceCore.swift`、`LinkFinishedEncoding.swift`（暴露魔数检测辅助 `isCompressedFrame(_ data: Data) -> Bool`）
- **新增（Watch）**：`jifenWatch Watch App/Managers/WatchStorageContainer.swift`
- **修改（Watch）**：`WatchRecordManager.swift`、`WatchScoreboardRecord.swift`、`WatchResumeSession.swift`、`WatchCommonNamesStore.swift`、`WatchPreferences.swift`、`WatchGameType.swift`、`WatchSetupModels.swift`、`WatchLinkService.swift`、`WatchLinkSession.swift`、`WatchLinkMessageHandling.swift`、`WatchLinkReliability.swift`、`WatchLinkSideChannels.swift`、`WatchRootView.swift`、`WatchRecordListView.swift`、`WatchRecordDetailView.swift`、`WatchSportsSetupView.swift`
- **修改（Phone）**：`PhoneWatchLinkService.swift`、`PhoneWatchLinkSession.swift`、`PhoneWatchLinkMessageHandling.swift`、`PhoneWatchLinkReliability.swift`、`PhoneWatchLinkSideChannels.swift`、`CommonNamesManager.swift`、`LocalDataResetComposition.swift`
- **修改（Tests）**：`WatchLinkServiceTests.swift`、`WatchRecordCacheTests.swift`、`WatchStartupOptimizationTests.swift`、`WatchCommonNamesStoreTests.swift`、`WatchSportsSetupTests.swift`、`PhoneWatchLinkServiceTests.swift`、`LocalDataResetCoordinatorTests.swift`、`ScoreboardDisplayTests.swift`、`LinkPayloadSafetyTests.swift`（以及 `JifenCoreTests` 新增 `FileLinkDataStore` / `LinkCapability` 协商测试）

#### 3. 避坑要点
- 握手与会话内帧使用同一 wire epoch 校验。兼容性扩展保留 epoch 1，并通过能力协商启用。新增 wire epoch 时，须同时实现所接受 epoch 的编解码和会话内发送选择。开局请求的 epoch、必要能力或计分语义不匹配时，回复 `.setupRejected(reason: .incompatibleProtocol)`。
- `scoreSemantics:<version>` 约束联动 reducer 与状态哈希。缺省按 1 处理。计分语义变更时递增 `LinkProtocol.scoreSemanticsVersion`，并明确迁移或结束旧联动。手机权威种子和手表重放检查点保存该版本，阻止旧操作被新语义静默解释。
- 双方协商 `setupCommit` 后，手表先保存用户确认，收到手机持久化后发出的关联 `.setupCommitted` 才进入计分板。双方协商 `sessionEndReceipt` 后，手机保留已发出的结束请求，直到手表持久化退役并回复关联回执。
- 测试替身 `WatchLinkTestTransport`（`WatchLinkServiceTests.swift`）与 `FakeWatchLinkTransport`（`PhoneWatchLinkServiceTests.swift`）和 `ScoreboardDisplayTests` 若引用同一协议，需同步实现新增的 `transferFileData` 与 `onReceivedFile` 并移除已删除的 `transferCommonNameUsage` / `onCommonNameUsageData`。
- `WatchRecordManager` 可从内存索引读取 `syncState(for:)`。单记录正文、索引和同步状态之间的部分写入或删除须可恢复。持久化失败应反馈给调用方，业务 ACK 以成功落盘为准。

#### 4. M1 验收清单与标准
- **新增/更新测试**：
  - `JifenCoreTests`：开放式 `LinkCapability` 未知值编解码兼容、子集协商放行新增未知能力、缺少必需能力拒绝；`FileLinkDataStore` 并发原子读写删除；`CommonNamesSyncSnapshot.budgetConstrainedData` ≤ 24KB 约束；`LinkFinishedEncoding.isCompressedFrame`。
  - `WatchLinkServiceTests` & `WatchRecordCacheTests`：增量动作差集发送与 ACK 后不再重复携带；完赛超 60KB 自动降级 `transferFileData` 且不丢任何动作；独立记录 ≤32KB 走 `transferUserInfo`、>32KB 走 `transferFileData`；`WatchRecordManager` 索引重建（删掉 `index.json` 后可从单文件目录全量恢复）；`WatchStartupOptimizationTests` 验证清理掉旧清理逻辑后的干净初始化。
  - 双端联动与存储额外验收：超出支持范围的协议版本被拒绝；未知能力可解码但不会被启用；完整动作包经收包路由往返，写入失败时发送端保留载荷；同协议内上一场完赛在换场、重启、跨通道重复投递后仍只落一条并可回执；清理与待写任务竞态后已清理的数据不会复现。
  - `PhoneWatchLinkServiceTests`：`didReceiveFile` 注入后手机持久化大记录并发送 `clearPendingWatchRecords`。M1 使用模拟器与测试替身验证代码路径，并记录真机验证状态。发布候选按 §5.5 用配对真机验证后台传输、重连、落库和 ACK。
- **验收标准**：按 §5 跑共享包、Watch 与 iPhone 编译和完整单测，M1 涉及的测试须全部通过；`UserDefaults.standard` 不再存任何记录/续玩/Outbox/常用名大 blob。
- **Commit 建议**：`refactor(watch-data): M1 storage container, open capabilities, delta sync & file transfer`

---

### Milestone 2 (M2)：共享数据模型、统一投影器与运动能力注册表
- **对应原方案**：模块 B
- **阶段目标**：彻底消灭 `WatchScoreAction`、`WatchScoreActionProjector`、3 套投篮训练模型、4 份重复记录投影以及 10+ 处分散的运动支持白名单；手表记录采用类型安全的 `ScoreboardWinnerIdentity` 与 `DetailedScoreAction`。

#### 1. 精确 Swift 契约与类型设计

1. **`Packages/JifenCore/Sources/RecordCore/`**
   - **上移 `ScoreboardWinnerIdentity`**（从 `jifen/Features/Records/ScoreboardRecord.swift:28-113` 原样迁至 `RecordCore/RecordCore.swift` 为 `public enum ScoreboardWinnerIdentity: Codable, Equatable, Sendable`，`jifen` 端直接复用不再重复定义，JSON 编码格式 100% 不变）。
   - **清理死模型**：删除 `SharedTwoSideMatchRecord.swift` 及 `RecordCore.ScoreRecordV2`（先确认并清理 `JifenCoreTests` 中仅针对 `ScoreRecordV2` 与 `toSharedRecord()` 的过期断言）。
   - **定义统一游戏标识与规范记录 `[新增] Packages/JifenCore/Sources/RecordCore/CanonicalMatchRecord.swift`**：
     ```swift
     public enum RecordGameKind: Codable, Equatable, Hashable, Sendable {
         case sport(ScoreCore.GameType)
         case counter
     }

     public struct RecordParticipantScore: Codable, Equatable, Sendable {
         public let name: String
         public let score: Int
         public init(name: String, score: Int) { ... }
     }

     public struct CanonicalMatchRecord: Codable, Equatable, Identifiable, Sendable {
         public static let currentSchemaVersion = 1
         public let schemaVersion: Int
         public let id: String
         public let kind: RecordGameKind
         public let source: RecordSource
         public let startEpochMilliseconds: Int64
         public let endEpochMilliseconds: Int64
         public let durationSeconds: Double
         public let team1Name: String
         public let team2Name: String
         public let team1FinalScore: Int
         public let team2FinalScore: Int
         public let team1SetScore: Int?
         public let team2SetScore: Int?
         public let winnerIdentity: ScoreboardWinnerIdentity?
         public let detailedActions: [DetailedScoreAction]
         public let totalScoreChanges: Int
         public let participants: [RecordParticipantScore]?
         public let projectConfiguration: [String: String]
         public let basketballTraining: ShotTrainingState?
     }
     ```
   - **共享投影器 `[新增] Packages/JifenCore/Sources/RecordCore/MatchRecordProjector.swift` & `ScoreActionProjector.swift`**：
     - 将 `WatchScoreActionProjector`（Rally / Tennis / Archery / EightBall / NineBall / Snooker + M4 后扩到 Football / ShotTraining）重命名并下沉为 `RecordCore.ScoreActionProjector`，直接产出 `[DetailedScoreAction]`。
     - 在 `RecordCore` 提供 `MatchRecordProjector.project(from: SnapshotInput, ...)`（`SnapshotInput` 在 M2 可先用协议或枚举桥接 `LinkCore.LinkedScoreboardSnapshot` 与本地快照，建议由 `LinkCore` 提供 `LinkedScoreboardSnapshot.toCanonicalRecord(...)` 调用 `RecordCore` 原子构建器，避免循环依赖：`LinkCore` 已依赖 `ScoreCore`、`SessionCore`、`RecordCore`）。

2. **统一投篮训练与射箭状态（`Packages/JifenCore/Sources/ScoreCore/`）**
   - 将 `LinkedShotTrainingState.swift` 中的核心模型 `ShotTrainingMode`、`ShotTrainingShot`、`ShotTrainingCounts`、`ShotTrainingState`（保留 `packedShots` 2,048 压缩与 `earlierCounts`）**下沉到 `ScoreCore`**（`LinkCore` 中 `typealias LinkedShotTrainingState = ShotTrainingState` 等保持平滑过渡）。
   - 手表删除 `WatchBasketballTrainingMode`、`WatchBasketballTrainingShot`、`WatchBasketballTrainingDetails`；手机端 `ShotTrainingScoreboardView.swift` / `ShotTrainingSetupDialogView.swift` 改用 `ScoreCore` 类型（注意手机已有本地磁盘存量 `ShotTrainingResumeState` 的 JSON 键名兼容！保留旧键名解码或用 `CodingKeys` 对齐）。
   - **消除 `LinkedArcheryState` 字段漂移**：优先让 `LinkedScoreboardSnapshot.archery(ArcheryMatchState)` 直接使用 `ScoreCore.ArcheryMatchState`。若为缩减首发联动载荷而保留独立表示，补齐字段映射和同协议往返测试。开发版联动草稿与完赛包无需兼容。

3. **单一事实来源注册表 `[新增] Packages/JifenCore/Sources/LinkCore/WatchSportRegistry.swift`**
   - 收口当前分散在 10+ 处的所有运动配置：
     ```swift
     public enum WatchSetupFamily: String, Codable, Sendable {
         case rally, tennis, archery, eightBall, nineBall, snooker, football, basketballTraining
     }

     public struct WatchSportDescriptor: Equatable, Sendable {
         public let gameType: ScoreCore.GameType
         public let baseKind: RecordGameKind
         public let setupFamily: WatchSetupFamily
         public let supportsWatchLocalSetup: Bool
         public let supportsPhoneWatchLink: Bool
         public let isDoubles: Bool
         public let defaultMaxSets: Int?
         public let defaultFootballHalfLengthSeconds: Int?
     }

     public enum WatchSportRegistry {
         public static let allLinkedGameTypes: Set<ScoreCore.GameType> = ... // 全部 19 项
         public static func descriptor(for gameType: ScoreCore.GameType) -> WatchSportDescriptor?
         public static func supportsPhoneWatchLink(_ gameType: ScoreCore.GameType, playerCount: Int?, competitionFormat: CompetitionFormat?) -> Bool
         public static func isValidLinkedSetup(_ setup: LinkedScoreboardSetup) -> Bool
     }
     ```
   - 手机端 `AppFeatureFlags.isWatchLinkSupportedProject`、`PhoneWatchLinkService.phoneInteractiveStartSupported`、手表端 `WatchLinkSession.isValidLinkedSetup`、`WatchScoreboardRoute(linkedSetup:)` 全部委派给 `WatchSportRegistry`。

4. **彻底删除 `WatchScoreAction` & 简化 Watch 本地记录层**
   - 删除 `WatchScoreAction`、`WatchScoreActionType`；`WatchScoreActionLog` 直接存储 `[DetailedScoreAction]`，并**修复** `merge(detailedActions:)` 为真正按 `action.id` 去重求并集 + 排序（不再全量覆写！）。
   - `WatchScoreboardRecord` 改为 `typealias WatchScoreboardRecord = CanonicalMatchRecord`（或极薄包装带 UI 计算属性 extension）；`WatchRecordTransferPayload` 直接携带 `CanonicalMatchRecord`（消除了 20 个手动拷贝字段）。
   - 手表 9 个计分板/工具页（含 `WatchCounterView`）全部调用共享投影器构建 `CanonicalMatchRecord` 传给 `WatchResumeSessionStore.saveFinishedRecord(...)`；`WatchRecordDetailView` 直接使用 `record.winnerIdentity`（彻底修掉同名队高亮 bug）与 `record.detailedActions` 渲染。
   - 手机端 `WatchStandaloneRecordIngestor` 与 `LinkedMatchRecordIngestor` 合并为一个统一的 `WatchCanonicalRecordAdapter.toScoreboardRecord(_ record: CanonicalMatchRecord, linkedSessionId: UUID?) -> ScoreboardRecord`（输出与现有 schema v5 `ScoreboardRecord` 完全一致）。

#### 2. 涉及文件清单
- **新增**：`Packages/JifenCore/Sources/RecordCore/CanonicalMatchRecord.swift`、`Packages/JifenCore/Sources/RecordCore/MatchRecordProjector.swift`、`Packages/JifenCore/Sources/RecordCore/ScoreActionProjector.swift`、`Packages/JifenCore/Sources/ScoreCore/s2/ShotTraining.swift`、`Packages/JifenCore/Sources/LinkCore/WatchSportRegistry.swift`
- **删除**：`Packages/JifenCore/Sources/RecordCore/SharedTwoSideMatchRecord.swift`、`Packages/JifenCore/Sources/LinkCore/LinkedShotTrainingState.swift`（或改为兼容 re-export）
- **修改**：`RecordCore.swift`、`LinkCore.swift`、`WatchSideChannelSync.swift`、`ScoreboardRecord.swift`、`AppFeatureFlags.swift`、`PhoneWatchLinkSession.swift`、`WatchLinkMenuSupport.swift`、`ShotTrainingScoreboardView.swift`、`ShotTrainingSetupDialogView.swift`、`WatchGameType.swift`、`WatchScoreboardRecord.swift`、`WatchScoreAction.swift`、`WatchScoreboardRoute.swift`、`WatchSetupModels.swift`、`WatchRecordManager.swift`、`WatchLinkService.swift`、`WatchLinkSession.swift`、`WatchRecordListView.swift`、`WatchRecordDetailView.swift`、`WatchRootView.swift` 及 8 块手表计分板 + `WatchCounterView.swift`
- **更新测试**：`RecordCoreV4Tests.swift`、`WatchSportsSetupTests.swift`、`WatchRecordCacheTests.swift`、`WatchLinkServiceTests.swift`、`PhoneWatchLinkServiceTests.swift`（更新原 `toSharedRecord` / `WatchScoreboardRecord` / 白名单对齐断言）

#### 3. 避坑要点
- **手机端存量兼容检查**：`ShotTrainingResumeState` 在手机磁盘可能存有老用户草稿；将底层类型收口到 `ScoreCore.ShotTrainingMode` 时务必确认 `rawValue` 字符串（`"fixed_1"`, `"fixed_2"`, `"fixed_3"`, `"free"`）或提供兼容解码器，绝不让手机存量草稿解码失败！
- **`WatchScoreActionLog.scoreChangeCount` 口径**：原口径精准排除了 `basketball_` 前缀犯规与 0 分调整（见 `WatchScoreAction.swift:269-289`），下沉到 `RecordCore` 时必须完整保留该统计口径并通过单测验证。
- **`WatchScoreboardRecordSummary` 展示分值规则**：网球 `tiebreak_only`、双打 4 人拼名、九球多玩家 `·` 分隔展示必须在新扩展中保持 100% UI 一致，不破坏 UI Tests。

#### 4. M2 验收清单与标准
- **新增/更新测试**：
  - `JifenCoreTests`：`WatchSportRegistry` 19 项全覆盖校验 & `setup` 合法性矩阵测试；`ScoreActionProjector` & `MatchRecordProjector` 全运动投影单测；`ShotTrainingState` `packedShots` > 2048 溢出聚合测试；`ScoreboardWinnerIdentity` 编解码与兼容 token 测试。
  - `WatchSportsSetupTests` / `WatchRecordCacheTests`：同名队伍记录详情胜者高亮测试（验证 `winnerIdentity` 修复）；`WatchScoreActionLog.merge` 并集合并保留本地离线动作测试。
  - `PhoneWatchLinkServiceTests`：`WatchCanonicalRecordAdapter` 映射到 `ScoreboardRecord` v5 字段完整性验证（含足球无局分、`setResults`、九球 `players`、投篮 `extraData`）。
- **验收标准**：`swift test` + Watch target 编译与单测 + `PhoneWatchLinkServiceTests` + `WatchDialogConsistencyUITests` 全绿。
- **Commit 建议**：`refactor(models): M2 canonical match record, shared projectors & WatchSportRegistry`

---

### Milestone 3 (M3)：纯 `.shared` 协作与联动恢复存储收口
- **对应原方案**：模块 C。双端均可计分，移除单主控移交。
- **阶段目标**：删除接管、强制接管、取回控制及其 UI、定时器、协议和持久化字段。联动恢复使用服务持久化的上下文。完整 `LinkSessionEngine` 合并放到 M5。

#### 1. 协议与行为

- 删除 `takeoverByPhone`、`forceTakeover`、`reclaimRequest` / `reclaimAccepted` / `reclaimDenied`、`watchBackgrounded`、`resumeDiscarded`、`authorityEpoch` 及对应握手、回执、重试和权限分支。联动角色统一为 `.shared`，或省去恒定的内部角色字段。
- 保留开局协商、比分和动作同步、双向「同步积分」、业务 ACK、完赛、回首页和结束联动、连通性及常用名通道。主动丢弃联动草稿仍发送 `sessionLeft`；保留 `peerFinishedSharedMatch` 或等价完赛护栏。活跃菜单保留「同步积分」和「结束联动」，休息遮罩仍可继续、撤销、退出。
- M3–M4 沿用奇偶 revision、快照与增量动作通道。会话状态机统一判定 `LinkedMatchHandle`、revision、迟到消息和换场，移除重叠的版本判定。保持动作按 ID 合并和显式撤销、重连补发与同场幂等落库。
- 两端仍使用各自服务和上下文类型。接口已稳定的小工具（如重试调度）可复用。共享引擎及 Op 协议在 M5 实现。清理与接管绑定的只读和锁定分支，保留独立计分、续玩及完赛逻辑。

#### 2. 每端联动会话只从权威上下文恢复

- 本节只处理本次首发格式运行后新生成的续玩状态。下文的过时草稿指同版本内落盘较早、或仍引用上一场的新格式草稿。手机已有的独立续玩草稿继续兼容。
- Watch 的会话身份、generation、revision、最新权威快照及动作同步进度从 `link/` 下的联动上下文恢复。`resume/current.json` 只保留续玩所需的本地状态和动作，以及可选的 `LinkedMatchHandle` 引用。引用仅用于匹配同一场次，旧草稿不能重建或覆盖服务状态。
- 恢复时校验完整 handle 和项目，联动草稿只与同场有效上下文组合。以联动上下文中已接受的比分和 revision 为准，合并未同步本地动作并应用显式删除。上下文缺失、损坏、已终止或不匹配时，不以草稿复活联动或把草稿误当成独立比赛。
- 终态 outbox 独立持久化并按 handle 隔离。写入中断后从已持久化队列恢复待发送状态。活动上下文清空、重启或换场仍可送达旧场未回执完赛，同协议内迟到完赛仍可落库及回执。
- 手机联动以自己的持久化上下文恢复。手机已发布的独立草稿、记录、云同步及 `RecordSyncOutbox` 沿用现有格式。复用 M1 容器与原子写入能力。

#### 3. 文件与验收

- 工作范围包括 `LinkCore.swift`，双端 LinkService、Session、MessageHandling、Reliability，`WatchResumeSession.swift`、`WatchRootView.swift`、`WatchLinkMenuSupport.swift`、`UnfinishedGameBarView.swift`、休息遮罩、计分入口、接管相关本地化和现有测试文件。
- 源码与协议测试中无接管、`isFollower` 或权限移交的有效路径。验证双端计分、双向手动同步、仅历史增量和显式撤销、断连补发、换场、结束联动、同时完赛幂等及迟到完赛回执。
- 故障测试覆盖过时草稿、上下文更新快于草稿、上下文缺失或损坏、换场后旧引用残留、完赛 outbox 与上下文写入前后中断。确认比分不回退、旧联动不复活、待确认完赛不丢失。
- 执行 §5.1–§5.4（核心、Watch 全量单测、iPhone 全量单测、Watch 两组 UI 冒烟），记录可选探针跳过原因。M3 为开发验收，公开发布仍须 §5.5。
- **Commit 建议**：`refactor(link): remove authority transfer and unify linked resume storage`

---

### Milestone 4 (M4)：补齐足球/投篮 Reducer 与通用 `WatchReducerSessionStore`
- **对应原方案**：模块 D1 + D2 前置基础
- **阶段目标**：让手表支持的全部 19 项联动运动在 `ScoreCore` 中 100% 拥有纯确定性 `DomainReducer`；抽出同步值类型 `ScoreSessionMachine`，并在手表端用单一通用 `WatchReducerSessionStore` 替代 3 种风格并存的状态管理（顺手彻底根治 `WatchBasketballTrainingView` 完赛失败锁死 P2 问题）。

#### 1. 精确 Swift 契约与类型设计

1. **新增纯确定性足球 Reducer `[新增] Packages/JifenCore/Sources/ScoreCore/s1/FootballMatch.swift`**
   - 直接复用现有 `ScoreCore.FootballTimerStateV2`（见 `OfflineScoreboardTypes.swift:302`），补全纯值类型状态、意图与事件：
     ```swift
     public struct FootballMatchState: Codable, Equatable, Sendable {
         public var leftName: String
         public var rightName: String
         public var leftScore: Int
         public var rightScore: Int
         public var timer: FootballTimerStateV2
         public var stoppageHistory: [Int]
         public var isFiveAside: Bool
         public var kickedOff: Bool
         public var sidesSwapped: Bool
         public var finished: Bool
         // 构造器与校验
     }

     public enum FootballMatchIntent: Codable, Equatable, Sendable {
         case goal(side: MatchSide)
         case subtractGoal(side: MatchSide)
         case kickOff
         case toggleClock
         case startClock
         case pauseClock
         case addStoppage(seconds: Int)
         case undoLastStoppage
         case advanceStage
         case setNames(left: String, right: String)
         case exchangeSides
         case finish
         case reset(halfLengthSeconds: Int? = nil)
     }

     public enum FootballMatchEvent: Codable, Equatable, Sendable {
         case goalScored(side: MatchSide, leftScore: Int, rightScore: Int, period: Int, elapsedSeconds: Int)
         case goalSubtracted(side: MatchSide, leftScore: Int, rightScore: Int, period: Int, elapsedSeconds: Int)
         case kickedOff
         case clockToggled(isRunning: Bool, period: Int)
         case stoppageAdded(seconds: Int, period: Int)
         case stoppageUndone(seconds: Int, period: Int)
         case stageAdvanced(newStage: Int)
         case namesChanged
         case sidesExchanged
         case matchFinished(winner: MatchSide?)
         case matchReset
     }

     public struct FootballMatchReducer: DomainReducer { ... }
     ```
   - **纯函数时钟结算规则（核心难点与红线）**：
     - 严禁在 `reduce` 内部调用 `Date()`！必须使用传入的 `at epochMilliseconds: Int64` 与 `state.timer.savedWallClockMilliseconds` 计算流逝秒数：`let deltaSec = state.timer.isRunning && state.timer.savedWallClockMilliseconds > 0 ? max(0, Int((epochMilliseconds - state.timer.savedWallClockMilliseconds) / 1_000)) : 0`，并钳制在当前半场 `targetSeconds` 上限内，同时更新 `savedWallClockMilliseconds = epochMilliseconds`（若流逝超过 `targetSeconds`，自动 `isRunning = false`）。
     - **重要细节**：为了保证未操作时 UI 每秒跳表不污染 undo 栈、也不产生网络流量，View 层仍用 1 秒本地只读定时器 + `FootballMatchReducer.displayElapsedSeconds(state:at:)`（纯静态计算方法，不改状态、不入 undo 栈）渲染实时秒数；只有发生真实动作（进球、启停表、加补时、切半场、完赛）时才触发 `Intent` 并精确结算锚点！

2. **新增纯确定性投篮训练 Reducer `[新增] Packages/JifenCore/Sources/ScoreCore/s2/ShotTrainingReducer.swift`**
   - 与 M2 下沉到 `ScoreCore` 的 `ShotTrainingState` 配合：
     ```swift
     public enum ShotTrainingIntent: Codable, Equatable, Sendable {
         case recordShot(points: Int, made: Bool)
         case undoLastShot
         case finish
         case reset
     }

     public enum ShotTrainingEvent: Codable, Equatable, Sendable {
         case shotRecorded(points: Int, made: Bool, counts: ShotTrainingCounts)
         case shotUndone(counts: ShotTrainingCounts)
         case finished(counts: ShotTrainingCounts)
         case reset
     }

     public struct ShotTrainingReducer: DomainReducer { ... }
     ```
   - 保持 `ShotTrainingState.maxDetailedShots = 2_048` 上限与 `earlierCounts` 溢出折叠逻辑；`recordShot` 使用传入的 `at epochMilliseconds: Int64` 构造时间戳，不在 reducer 内调 `Date()`。

3. **更新注册表与工厂（`ScoreboardKernelRegistry.swift` & `ScoreboardSessionFactory.swift`）**
   - `ScoreboardKernelRegistry.descriptor(for: .football/.football5v5)` 可升级为专用 `.football` kind（或保持 `ScoreboardKernelKind` 兼容 `LineScoreReducer` 给 `.billiards`/`.simpleScore`，新增 `case football` 给 `.football`/`.football5v5`）。注意同步检查 `ScoreboardSessionFactoryCoverageTests.swift`！
   - `ScoreboardSessionFactory` 新增 `football(...)` 与 `shotTraining(...)` 工厂方法，让 `ScoreboardSessionFactoryCoverageTests` 中 `GameType.allCases` 实现 **100% 全部由 Reducer 驱动（无需再排除 `.basketballTraining`）**。
   - **LinkCore 统一快照模型**：让 `LinkedScoreboardSnapshot.football(FootballMatchState)`、`.basketballTraining(ShotTrainingState)`、`.archery(ArcheryMatchState)` 直接携带 `ScoreCore` Reducer State。手机独立草稿继续保留历史格式读取。

4. **抽出同步值类型 `ScoreSessionMachine` (`Packages/JifenCore/Sources/SessionCore/SessionCore.swift`)**
   - 手机端继续使用 `public actor ScoreSessionCore<Reducer: DomainReducer>` 零破坏。
   - 将 `ScoreSessionCore` 内部全部核心逻辑（`replaySeed`、`currentSession`、`undoStack`、`timeline`、`dispatch`、`dispatchNonUndoable`、`undo`、`rebase`、`resumeBundle`）下沉到值类型 `public struct ScoreSessionMachine<Reducer: DomainReducer>: Sendable`，`ScoreSessionCore` actor 直接持有并转发给该 `var machine`。
   - 好处：手表端直接在 `@MainActor` 上同步操作 `ScoreSessionMachine`，**彻底消除目前 `WatchRallySessionStore` / `WatchTennisSessionStore` 每次点击开一个 `Task {}` 异步调度带来的延迟与连点状态竞态**！

5. **手表通用状态宿主 `[新增] jifenWatch Watch App/Scoreboard/WatchReducerSessionStore.swift`**
   - 统一封装全部 8 块手表计分板：
     ```swift
     @MainActor
     @Observable
     final class WatchReducerSessionStore<R: DomainReducer> {
         private var machine: ScoreSessionMachine<R>
         var state: R.State { machine.currentSession.state }
         private(set) var actionLog: WatchScoreActionLog
         // 统一提供：
         // - dispatch(_ intent: R.Intent, at nowMs: Int64 = ...)
         // - dispatchNonUndoable(...)
         // - undo() -> Bool
         // - rebase(to state: R.State, status: SessionStatus, detailedActions: [DetailedScoreAction], ...)
         // - resumeBundle() -> ScoreSessionResumeBundle<R.State, R.Event, R.Intent>
         // - persistResumeSession(...) / finish(...)
     }
     ```
   - 将 `WatchResumePayload` 统一为各运动直接持久化标准 `ScoreSessionResumeBundle<State, Event, Intent>`（统一 1 种模式），不再各存各的散装 `undoStates` 数组。
   - 改造全部 8 块手表计分板接入 `WatchReducerSessionStore`（删除 `WatchArcherySessionStore.swift`、`WatchFootballState.swift`、以及 `WatchRallyScoreView` / `WatchTennisScoreView` 中的私有 Store）；改造 `WatchBasketballTrainingView` 用 `savedRecordID == nil` 唯一门闩，彻底消除取消保存失败 alert 后棋盘锁死的 P2 Bug。

#### 2. 涉及文件清单
- **新增（JifenCore）**：`Packages/JifenCore/Sources/ScoreCore/s1/FootballMatch.swift`、`Packages/JifenCore/Sources/ScoreCore/s2/ShotTrainingReducer.swift`
- **修改（JifenCore）**：`ScoreboardKernelRegistry.swift`、`ScoreboardSessionFactory.swift`、`SessionCore.swift`、`LinkCore.swift`、`ScoreActionProjector.swift`、`MatchRecordProjector.swift`
- **新增（Watch）**：`jifenWatch Watch App/Scoreboard/WatchReducerSessionStore.swift`
- **删除（Watch）**：`jifenWatch Watch App/Scoreboard/WatchArcherySessionStore.swift`、`jifenWatch Watch App/Models/WatchFootballState.swift`
- **修改（Watch）**：`WatchResumeSession.swift`、`WatchRootView.swift`、`WatchScoreboardRoute.swift`、`WatchRallyScoreView.swift`、`WatchTennisScoreView.swift`、`WatchArcheryScoreView.swift`、`WatchEightBallScoreView.swift`、`WatchNineBallScoreView.swift`、`WatchSnookerScoreView.swift`、`WatchFootballScoreView.swift`、`WatchBasketballTrainingView.swift`
- **修改（Phone）**：`FootballViewModel.swift` / `FootballScoreboardView.swift` / `ShotTrainingScoreboardView.swift` / `SportsSetupWatchSessionLauncher.swift` / `UnfinishedGameBarView.swift`（适配 `LinkedScoreboardSnapshot` 原生使用 `FootballMatchState` / `ShotTrainingState` / `ArcheryMatchState`）
- **更新/新增测试**：`ScoreboardSessionFactoryCoverageTests.swift`、`CrossPlatformParityTests.swift`、`JifenCoreTests` 新增 `FootballMatchReducerTests.swift` & `ShotTrainingReducerTests.swift`；更新手表和手机 Link/Flow 单测。

#### 3. 避坑要点
- **足球/投篮手机端本地历史档案兼容**：手机本地旧存档的 `FootballResumeStateV2`（内嵌 `LineScoreResumeState` + `FootballTimerStateV2`）与 `ShotTrainingResumeState` 必须仍能被手机本地恢复逻辑读取；**仅联动快照与 Watch 端切到 `FootballMatchState` / `ShotTrainingState`**，切勿破坏手机老草稿恢复！
- **Watch 足球双击减分定时器**：`WatchFootballScoreView` 的 260ms 单/双击消抖仍在 UI 层完成，判定完成后再向 `WatchReducerSessionStore` 发送 `.goal(side)` 或 `.subtractGoal(side)`。
- **Watch 完赛 `undoFinish` 边界**：在完赛后 5 秒撤销窗内点击撤销，通过 `WatchReducerSessionStore` 恢复状态，且若已经写了本地记录要同步回滚或把写库延后到倒计时结束/退出（建议统一遵循当前“倒计时结束或点退出才最终落库”，避免写后删的竞态）。

#### 4. M4 验收清单与标准
- **新增/更新测试**：
  - `FootballMatchReducerTests`：11v11 与 5v5 开球、启停表、时钟注入结算、补时加减与撤回、半场/加时推进、完赛冻结时钟、重置、换边；与旧 `FootballMatchClockSession` 行为等价性验证。
  - `ShotTrainingReducerTests`：1/2/3 分与自由模式、命中/未中计数、撤销、>2048 溢出 `earlierCounts` 折叠与撤销边界、完赛、重置。
  - `ScoreboardSessionFactoryCoverageTests`：`GameType.allCases` 100% 全部走工厂创建，无需豁免 `.basketballTraining`。
  - `WatchBasketballTrainingUITests` / `WatchScoreboardFlowTests`：验证保存失败点击取消后棋盘不锁死、可继续记分或重试。
- **验收标准**：`swift test` + Watch & iPhone 构建 + `jifenWatch Watch AppTests` + `jifenTests` 相关用例全绿。
- **Commit 建议**：`feat(scorecore,watch): M4 Football/ShotTraining reducers & unified WatchReducerSessionStore`

---

### Milestone 5 (M5)：D2-彻底 — Phone 定序 Intent/Op 并发同步与乐观重放
- **对应原方案**：模块 D2（彻底版）
- **阶段目标**：将 `.shared` 双端协作从“奇偶版号整包快照覆盖（LWW 会吞掉并发加分）”升级为 **Phone Host 定序的 Intent/Op 增量同步 + Watch 本地零延迟乐观重放 + StateHash 校验与冲突自动回滚**。

#### 1. 精确 Swift 契约与类型设计

1. **统一联动 Intent 与 Op 协议（`[新增] Packages/JifenCore/Sources/LinkSync/LinkedIntentSync.swift`）**
   - 覆盖全部 8 类 Reducer 的可序列化 Intent 外加会话控制动作：
     ```swift
     public enum LinkedScoreboardIntent: Codable, Equatable, Sendable {
         case rally(RallyMatchIntent)
         case tennis(TennisMatchIntent)
         case archery(ArcheryMatchIntent)
         case eightBall(EightBallIntent)
         case nineBall(NineBallChaseIntent)
         case snooker(SnookerIntent)
         case football(FootballMatchIntent)
         case shotTraining(ShotTrainingIntent)
         case undo(targetOpId: UUID?) // 指定撤销某次操作或最近一次有效操作
         case finish // 联动会话中的手动结束请求，由手机定序确认
         case nextMatch(matchId: UUID, matchGeneration: UInt64)
     }

     public struct LinkOperation: Codable, Equatable, Identifiable, Sendable {
         public let opId: UUID
         public let handle: LinkedMatchHandle
         public let origin: LinkPeer
         public let clientSeq: UInt64
         public let baseRevision: UInt64
         public let createdAtEpochMilliseconds: Int64
         public let intent: LinkedScoreboardIntent
         public var id: UUID { opId }
     }

     public enum LinkOperationOutcome: String, Codable, Equatable, Sendable {
         case accepted
         case rejected
     }

     public struct LinkOperationCommitPayload: Codable, Equatable, Sendable {
         public let committedRevision: UInt64
         public let op: LinkOperation
         public let outcome: LinkOperationOutcome
         public let effectiveEpochMilliseconds: Int64
         public let timeWasClamped: Bool
         public let rejectionReason: String?
         public let stateHash: UInt64
         /// 每 N=10 个 commit、或 undo/rejected/nextMatch 时携带，平时为 nil 保持帧 < 500B
         public let authoritativeSnapshot: LinkedScoreboardSnapshot?
         public let deltaActions: [DetailedScoreAction]
     }
     ```
   - `LinkMessageKind` 新增 `.intentSubmit`（Watch → Phone 携带 `LinkOperation`）与 `.intentCommit`（Phone → Watch 携带 `LinkOperationCommitPayload`）。
   - 在 `LinkProtocol.capabilities` 中正式加入 `.sharedIntentSync`。
   - **确定性 `StateHash`**：在 `LinkedScoreboardSnapshot` 上实现跨进程稳定的 FNV-1a 64-bit 哈希（**严禁使用 `Swift.Hasher`**，因为 Swift `Hasher` 每次进程重启随机化种子！必须基于 `JSONEncoder` 配合 `[.sortedKeys]` 对 Snapshot 规范编码后计算 FNV-1a 64 位整数），用于两端比对是否完全一致。

2. **M5 一次抽取共享引擎**
   - 在确定 Op、检查点和存储接口后，将共享生命周期、消息路由、重试和可靠发送抽入 `LinkCore.LinkSessionEngine`。Op payload 交由两端服务接入 `LinkSync`。
   - `LinkSync` 定义类型化 Intent/Op、`PhoneHostSequencer`、`WatchOptimisticReplayEngine` 与哈希。应用服务接入原有独立存储、记录、云同步和投屏。
   - 删除奇偶 revision、双方可发的比分整包覆盖分支及旧计分回退。手机权威检查点负责跳号、哈希漂移及恢复。Watch 发起同步时请求手机状态并补发待确认操作；手机可请求 Watch 补发并回传处理结果或检查点。

#### 2. 四条实现契约

1. **先持久化处理结果，再更新投影并确认**
   - 手机按场次串行处理，校验完整 handle、来源和 `clientSeq`，按 `opId` 去重。每个首次处理的合法身份操作分配一个 commit revision，拒绝结果推进结果版本且不改比分。重投复用原结果和版本。低的 `baseRevision` 本身不拒绝同场可合并的加分；撤销、结束、换场按当前状态校验。
   - 先追加操作日志（输入、已采用时间、revision、处理结果及投影必需数据），再更新快照和必要的完赛记录，最后发 commit 或业务 ACK。日志失败时不推进已确认状态。日志成功后中断时，恢复补齐投影及回执，不再执行一次计分。完赛以 `matchId` 幂等写入，首个确认结果固定。
   - 裁剪日志前持久化检查点与去重进度，并保证未确认结果可补发。最近 1,000 个 `opId` 只用作内存缓存；跨重启、日志压缩和旧场重投按持久 ID 或场次与来源的持久序号去重。
   - Watch 先持久化待发操作再乐观显示。收到 commit 先校验场次、版本和哈希，用生效时间重放或校验并安装手机检查点。原子更新确认版本、状态与队列进度后重放余项。跳号或哈希不符时保留待确认操作并请求修复。检查点携带必要的处理结果，区分已纳入、已拒绝和仍待送的操作。

2. **生效时间与时钟偏移**
   - `createdAtEpochMilliseconds` 是原始输入。手机确定并持久化 `effectiveEpochMilliseconds` 及钳制标记，并在 commit 回传；确认态重放使用生效时间。
   - 手机维护可注入的非回退时间基准。下界为该场上一确认时间或初始时钟锚点，上界为 `max(下界, phoneClockReference + futureTolerance)`。钳制远端时间后执行 Reducer。容差以 2 秒作为初始测试值，发布参数以真机校验为准。系统时间倒拨不得让锚点回退。离线批次按 `clientSeq` 排序，原始时间保留供诊断。
   - 哈希采用版本化规范编码，只覆盖双方可确定性复现的权威状态；实时显示时间由本地显示层推导。

3. **会话和完赛隔离**
   - 同一配对关系只允许一个活跃联动会话。Watch 待确认时不能主动开启下一联动场。手机可能在 Watch 断连期间进入下一场，所有操作与终态结果须按 `sessionId`、`matchId`、`matchGeneration` 隔离，晚到旧场只取得旧场结果或明确拒绝。
   - Watch 离线结束排在同场计分之后并持久化，重启可恢复「待同步确认」。双端经手机定序确认，以同一比赛 ID 落库。手机先结束时，Watch 对齐结果并提示因比赛已结束而未纳入的唯一计分操作数量。重复回执及结束请求不增加笔数。Watch 独立开局可直接保存。

4. **待确认队列上限与诊断**
   - 首轮以每场 500 条、最长 7 天待确认作为测试阈值，为结束请求和协议控制数据预留空间。超限时暂停接收新增待确认计分并提示重连。已有操作保留至手机给出处理结果，超龄不会静默删除。
   - 开发诊断显示场次、确认 revision、stateHash、队列深度及最近 20 条操作的 outcome。诊断不记录队伍或用户姓名等无关内容。

#### 3. 双端接入

- Watch 的 `WatchReducerSessionStore` 统一提交联动 Intent。确认态及显示态由同步结果和剩余操作推导。手机八个计分板的联动操作统一进入手机定序器。独立计分、已发布的手机续玩与业务记录保持原有入口及兼容。
- 只撤销未发送的本地操作时，待发序号保持连续或显式登记取消。已发送操作经定序器撤销；指定目标不再可撤销时明确拒绝，避免误撤另一端较新得分。
- 手机重同步可携带检查点及未确认结果。超预算时沿用 §3.2 可靠通道，不能丢失恢复必需信息。

#### 4. 涉及文件清单
- **新增（LinkSync）**：`Packages/JifenCore/Sources/LinkSync/LinkedIntentSync.swift`、`PhoneHostSequencer.swift`、`WatchOptimisticReplayEngine.swift` 与确定性哈希；修改 `Packages/JifenCore/Package.swift` 和双端产品依赖。
- **新增（LinkCore）**：`Packages/JifenCore/Sources/LinkCore/LinkSessionEngine.swift`；修改 `LinkCore.swift`。
- **修改（Watch）**：`WatchReducerSessionStore.swift`、`WatchLinkService.swift`、`WatchLinkSession.swift`、`WatchLinkMessageHandling.swift`、`WatchLinkReliability.swift`（计分板显示「待同步确认」及未纳入的离线操作笔数）
- **修改（Phone）**：`PhoneWatchLinkService.swift`、`PhoneWatchLinkSession.swift`、`PhoneWatchLinkMessageHandling.swift`、手机端 6 个 Store / ViewModel（`RallySessionStore`、`TennisSessionStore`、`ArcherySessionStore`、`BilliardsSessionStore`、`FootballViewModel`、`ShotTrainingScoreboardView`）及对应 ScoreboardView 接入 `submitLocalIntent`
- **新增/更新测试**：`Packages/JifenCore/Tests/JifenCoreTests/SharedIntentSyncTests.swift`（[新增]）、`WatchLinkServiceTests.swift`、`PhoneWatchLinkServiceTests.swift`（记得把 `jifenTests/` 新测试文件加入 `project.pbxproj`）

#### 5. M5 验收清单与标准
- **必须覆盖的 7 类并发边界单测（在 `SharedIntentSyncTests` 与双端 LinkTests 中强制断言）**：
  1. **并发各加一分合并**：Phone 与 Watch 在同一 `baseRevision = 0` 下各自加 1 分（左+1、右+1），定序后最终比分 **必须为 `1:1`**（彻底解决原 LWW 覆盖丢分问题），且双端 `stateHash` 一致。
  2. **重复 `opId` 幂等**：同一 `.intentSubmit` 重发 3 次，Phone 只推进 1 次 revision，比分只加 1 分。
  3. **乱序 / 跳号自愈**：模拟丢掉 `committedRevision = 2` 直接收到 `3`，Watch 拒绝推进并自动发出 `.resyncRequest`，随后收到权威快照对齐。
  4. **完赛与离线恢复**
     - Watch 断连后连续计分并点结束。重启后仍显示「待同步确认」。手机尚未完赛时，重连后先处理计分，再确认结束。两端各保存一条比赛 ID 相同、比分一致的记录。
     - Phone 已先确认完赛。Watch 重连补发两笔离线计分和结束请求后，对齐 Phone 的完赛结果，显示「有 2 笔离线操作未纳入本场成绩」。重复投递后仍为 2 笔，两端各保留一条该场记录。
     - 两端同时发起结束请求，最终共享一个完赛结果和比赛 ID。另验证 Watch 独立开局在断连时可直接保存。
  5. **撤销竞态**：Watch 本地快速连打 2 分后立刻本地撤销第 2 分（若尚未送出直接本地消除；若已送出由 Phone 返回 `.undo` + 权威快照），最终双端一致。
  6. **Watch 离线连续 10 笔与 50 笔后重连**：覆盖重启、与 Phone 计分合并、补发及晚到旧场。操作按 `clientSeq` 有序，确认、拒绝及未纳入笔数可复现。
  7. **足球时钟单调定序**：覆盖 Watch 时间落后、快 3 分钟及手机系统时间倒拨。双端生效时间、时钟锚点、进球分钟和 `stateHash` 一致。
- **故障注入**：在日志前、日志后投影前、投影后 ACK 前中断。重启后比分不重复，同一 `matchId` 经重投、重启和换场后每端仍只有一条记录。覆盖 Watch 确认与队列进度恢复、队列超限及结束保留位。
- **结构验收**：删除旧双向比分整包覆盖、奇偶版号和旧计分回退路径。确认态只接受手机权威检查点或定序结果，Watch 乐观态由待确认操作重放。 `LinkSync` 的纯同步测试可独立运行。
- **验收标准**：`swift test` + Watch & iPhone 构建 + `jifenWatch Watch AppTests` + `jifenTests` + `WatchDialogConsistencyUITests` + 多人计分发布门禁全部通过。
- **Commit 建议**：`feat(link): M5 phone-sequenced intent sync & watch optimistic replay`

---

## §5 统一验收命令与测试门禁

> **重要提醒**：
> 1. 根据仓库约定，运行测试生成的 `.xcresult` 与临时截图不得留在源码目录，需通过 `python3 scripts/test_artifacts.py new-run <label> --active` 创建受管目录，测试完运行 `python3 scripts/test_artifacts.py finish <batch-path>`（失败加 `--failed`）。
> 2. **Watch 目标严禁将 `-sdk watchsimulator` 与 `-destination` 同传**，请严格使用下方命令模板（DerivedData 固定复用，避免每次全量重编）。

### 5.1 核心包测试（所有阶段必跑）
```bash
swift test --package-path Packages/JifenCore
```

### 5.2 Apple Watch 编译与单元测试（所有阶段必跑）
查询本机可用 Watch 模拟器（当前已确认存在 `Apple Watch Ultra 4 (49mm)` / `Apple Watch SE 3 (44mm)`）：
```bash
xcrun simctl list devices available | grep "Apple Watch"
```
构建与运行全部手表单元测试（替换 `<WATCH_UDID>`）：
```bash
BATCH=$(python3 scripts/test_artifacts.py new-run watch-v2-verify --active | tail -n 1)

xcodebuild test \
  -project jifen.xcodeproj \
  -scheme "jifenWatch Watch App" \
  -destination "platform=watchOS Simulator,id=<WATCH_UDID>" \
  -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/jifen-watch-v2" \
  -resultBundlePath "$BATCH/WatchAppTests.xcresult" \
  -only-testing:'jifenWatch Watch AppTests'
```

### 5.3 Apple Watch UI 冒烟测试（M2/M3/M4/M5 必跑）
> **注意**：只指定具体的 UI 测试套件（勿直接全量跑 `jifenWatch Watch AppUITests`，其中含营销捕获套件）。遇到无配对手机的独立模拟器弹系统 `WCSession` 错窗时留意区分测试环境与产品缺陷。
```bash
xcodebuild test \
  -project jifen.xcodeproj \
  -scheme "jifenWatchUITests" \
  -destination "platform=watchOS Simulator,id=<WATCH_UDID>" \
  -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/jifen-watch-v2" \
  -resultBundlePath "$BATCH/WatchDialogConsistency.xcresult" \
  -only-testing:'jifenWatch Watch AppUITests/WatchDialogConsistencyUITests' \
  -only-testing:'jifenWatch Watch AppUITests/WatchBasketballTrainingUITests'
```

### 5.4 iPhone 编译与单元测试（所有阶段必跑）
调试时可选跑相关套件，阶段验收使用整个 `jifenTests` target，并记录已有的按需探针跳过项。
```bash
xcodebuild test \
  -project jifen.xcodeproj \
  -scheme "jifen" \
  -destination "platform=iOS Simulator,name=iPhone 17 Pro" \
  -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/jifen-phone-check" \
  -resultBundlePath "$BATCH/PhoneWatchTests.xcresult" \
  -only-testing:'jifenTests'
```

### 5.5 发布门禁与产物收尾
每个送审或发布候选均须从候选 checkout 运行多人计分发布门禁，在发布清单记录版本、源码修订和通过结果。失败、跳过或缺少结果均阻止送审与发布。后台联动传输在候选上须有配对真机证据。
```bash
python3 scripts/verify_multi_score_release.py --simulator <IPHONE_UDID>
```

每阶段完成测试后关闭自己的产物批次。有待解决的测试失败时加 `--failed`。

```bash
python3 scripts/test_artifacts.py finish "$BATCH"
```

---

## §6 DeepSeek Harness (`dsh`) 执行 Prompt 模板 & Codex 审查清单

### 6.1 喂给 DeepSeek Harness (`dsh`) 的分阶段 Prompt 模板

每次只执行 **1 个里程碑**。在独立 worktree 从已提交的基线开展，带入本规范，保留原工作区的 Watch 设置和数字键盘改动。首次交接把下方 `Milestone X (MX)` 替换为 `Milestone 1 (M1)`。执行者交付 diff、测试结果和未验证事项，Codex 核验后再进入下一阶段。

```text
请先完整阅读仓库中的 `AGENTS.md` 和 `docs/watch-architecture-v2-spec.md` 的 §1、§2、§3 以及 §4 中的【Milestone X (MX)】章节（不要提前实现后续 Milestone 的内容）。

执行要求：
1. 严格遵守 §2 的全部红线。保留已发布的手机本地和云同步数据兼容。Watch 与双端联动按首发格式起算，无需开发版迁移、旧联动协议解码或双端版本混用支持。禁止修改 entitlements、增加 App Group/HealthKit，或在 DomainReducer 内调用 Date()/UUID()。
2. 仅完成【Milestone X】列的契约、文件改动与测试更新；若发现现有文件中涉及 `jifenTests` 新增 Swift 文件，记得同步登记到 `jifen.xcodeproj/project.pbxproj`。
3. 完成后严格按 §5 运行 `swift test --package-path Packages/JifenCore`、Watch 端测试和 iPhone 相关测试（Watch 构建勿传 `-sdk watchsimulator`，只传 `-destination`；使用 `scripts/test_artifacts.py` 管理 xcresult）。
4. 在最终回复中写明基线提交、变更文件、各命令的实测通过/失败/跳过数和规范偏差。配对真机测试尚无证据时明确标注。完成当前阶段后交给 Codex 独立复核。
```

### 6.2 给 Codex 的 Spec 复核 / 代码 Review 检查清单

- **Spec 复核重点（动手前）**：
  1. 核对 M1 的 Watch 目录划分和清理行为，以及已发布手机数据的兼容边界。检查双端联动是否只处理首发格式，并保留同协议下重启、补发、去重和迟到完赛。
  2. 核对 M2 中 `ShotTrainingMode` 与 `ScoreboardRecord` v5 的向后兼容（手机本地存量草稿/记录解码零回归）。
  3. 核对 M3 删除接管后仍保留双向手动同步、完赛护栏和休息遮罩退出。检查联动恢复只读权威上下文，旧草稿不能回退 revision、复活旧场或丢掉旧场待确认完赛。完整引擎留在 M5。
  4. 核对 M4 `FootballMatchReducer` 的时钟锚点结算是否 100% 纯函数、且 1 秒 UI 刷新不触发不必要持久化/网络帧。
  5. 核对 M5 `LinkSync` 依赖方向、哈希确定性、生效时间、落盘和确认顺序、场次隔离、队列上限、唯一权威快照与行为门禁。
- **代码 Review 重点（每阶段执行后）**：
  1. `git diff` 核查 `.entitlements` 和 Watch `Info.plist` 无未授权能力新增。
  2. 核查 `WCSessionDelegate.session(_:didReceive file:)` 是否在回调返回前同步读取/拷贝了文件。
  3. 核查 `receive(_ data:)` 是否先检查 `[0x4A, 0x46, 0x01]` 压缩帧再解 `LinkEnvelopeHead`。
  4. 核查所有实底绿色 Save/Confirm 按钮仍显式设置 `.foregroundStyle(.white)`。
  5. 核查所有 §5 测试命令实际执行并 0 failures。
