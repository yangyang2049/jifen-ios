# iOS 与鸿蒙（3.7 / 3.7.1）剩余差异审计 & 接手 Agent 执行手册

> 仓库外的测试录像、截图和 xcresult 等原始产物可能过期。保留最近 14 天有活动的批次、最新两批和带 `.active` 或 `.keep` 标记的批次。链接失效时，请先核对源码和测试版本，再按对应步骤复验。

> **本文档用途（2027-01-02 14:10 更新）**：既是剩余差异证据档案，也是**直接交给另一个 Agent 执行修改的交接文档**。
> - 第「零」节是**先读这里的执行总表、边界与标准作业流程（SOP）**；第「一」至「四」节是逐项双端证据；第「五」节是**分批执行步骤与完成定义（DoD）**。
> - **本版明确不做、顺延到下一版（3.7.1 或 3.8）TODO 的两项**（用户 2027-01-02 拍板，产品口径：**「当成所有用户都会自动升级」**）：
>   1. **A3（聊天表 #8）手机–手表 `scoreSemantics` 硬门禁混配问题**；
>   2. **F1（聊天表 #12）手表常规篮球（`basketball` / `three_basketball`）本地入口与整套手表篮球计分范围**。
>   这两项已在下方总表与各自正文中直接标记，接手 Agent **不要在本版改它们的代码**。

---

## 零、接手 Agent 先读这里（执行范围、状态总表与硬约束）

### 0.1 核查基线（当时实测，执行前请重新跑 `git status --short` 确认）

- 核查时间：2027-01-02 约 13:35–14:00（Asia/Shanghai）；交接补充核实约 14:05。
- iOS `jifen-ios`（路径 `/Users/yangyang/Desktop/jifenqi/jifen-ios`）：分支 `3.6.2`，HEAD `e70d9b71`，`git status --short` **326** 条（含大量并行会话未提交改动、47 语言 `.strings`、44 个 catalog jsonl，以及未跟踪的根目录 `IOS37-*.md`）。
- 鸿蒙 `jifen-hos`（路径 `/Users/yangyang/Desktop/jifenqi/jifen-hos`）：分支 `3.7.1`，HEAD `a70abf20`（`main` 与 `v3.7` tag `3d0b44ed` 的 merge，`v3.7` versionCode **380**），`git status --short` **218** 条。鸿蒙 3.7.1 在研内容大部分还在其未提交工作区。
- 鸿蒙字符串分散在 `entry/src/main/resources/<locale>/element/*.json`（`string.json`、`record_recap.json` 等），不能只搜 `string.json`。
- 审计轮纪律：审计本身**未修改任何生产/测试代码，未 commit/push，未跑构建**。下面执行手册是给**接手的执行 Agent** 的指令。

### 0.2 执行总表（含状态、批次与落点）

> 聊天中的编号对照：聊天表 #6 = A1，#7 = A2，#8 = A3，#9 = C1–C3，#10 = D，#11 = E，#12 = F1，#13 = G1–G3，#1–#5 = B1–B5。

| 编号 | 差异点 | 本版状态（用户已拍板） | 建议批次 | 主要修改文件（均在 iOS `jifen-ios` 内） | 测试落点（已注册/可自动发现） |
|---|---|---|---|---|---|
| **B1** | 多人计分非分享详情顶卡无比分 | **本版修** | 批次 1 | `jifen/Features/Records/RecordShareSupport.swift`（`scoreBlock` `:234-310`） | `jifenTests/RecordShareTests.swift` |
| **B2** | 多人分享卡头名形态 + 并列/同分指定胜者标签（缺 3 个 key） | **本版修** | 批次 1 | `RecordShareSupport.swift`（`scoreBlock`、`RecordOverviewContentView`）；本地化 3 个新 key（见 0.5） | `RecordShareTests.swift`、`LocalizationIntegrityTests.swift` |
| **B3** | 麻将分享/详情顶卡并列第一、全员平局、无有效名单回退 | **本版修** | 批次 1 | `RecordShareSupport.swift`（`scoreBlock` `:237-250` 及 meta `:219-230`） | `RecordShareTests.swift` |
| **B4** | 顶卡比分统一缩放、超窄上下排列、`scoreBlock` 名字拆两行 | **本版修** | 批次 1 | `jifen/Features/Records/RecordStandings.swift`（`RecordDetailLayoutHelper`）加纯函数；`RecordShareSupport.swift`（`scoreBlock` / `scoreSide`） | `jifenTests/RecordSegmentPhase2Tests.swift`（纯函数测试） |
| **B5** | 提前结束判定漏 `douniu.endReason == "early"`；详情页斗牛比分卡重复 | **本版修** | 批次 1 | `jifen/Features/Records/ScoreboardRecord.swift`（`readEndedEarly` 或新增统一状态）；`ScoreboardRecordDetailPage.swift:344-349,371-373`（`overviewContent`）；各 `endedEarly` 读点 | `jifenTests/ScoreboardRecordV4Tests.swift`、`RecordShareTests.swift` |
| **A2** | 协同房间记录解码不认 `EDIT_SCORE`、`SCORE_SUBTRACT` 正数未还原负号 | **本版修（只改解码，不改线上编码 actionType）** | 批次 2 | `jifen/Core/CloudSync/CoScoringRoomRecord.swift:136-161`（`detailedAction`） | `jifenTests/CoScoringProtocolTests.swift` 或 `ScoreboardRecordV4Tests.swift` |
| **A1** | `RallyMatch.adjustPoints` 负向只支持 `-1` | **本版修** | 批次 2 | **唯一源文件**：`Packages/JifenCore/Sources/ScoreCore/s1/RallyMatch.swift:1334-1345`（注意 `jifen/Features/...` 下**不存在**另一份 `RallyMatch.swift`，不要找错） | `Packages/JifenCore/Tests/JifenCoreTests/EditScoreGuardTests.swift`（SwiftPM `@Test` 自动发现） |
| **C1** | 列表 meta 行麻将完赛不显示「N 局」，且 `HStack` 不换行 | **本版修** | 批次 2 | `jifen/Features/Records/ScoreboardRecordPresentation.swift:35-72`；`jifen/Features/Home/Components/RecentRecordsSectionView.swift`（`RecordListRow` meta） | 新建纯函数属性断言放 `ScoreboardRecordV4Tests.swift` |
| **C2** | 列表对阵标题硬编码 `" vs "` | **本版修** | 批次 2 | `RecentRecordsSectionView.swift:114-143`（`RecordMatchupTitle:124`）；`ScoreboardRecordPresentation.swift:78,81-86` | 查 iOS 现有 `vs` 本地化 key 并单测 `matchupPair`/拼接逻辑 |
| **C3** | 列表右侧比分长文本无自适应缩放 | **本版修** | 批次 2 | `RecentRecordsSectionView.swift`（`recordScore` 加 `.minimumScaleFactor(0.75)` 左右） | 视觉/代码审查 + 既有列表测试回归 |
| **D** | 趋势图缺 X 轴标签/上下留白/图例底色，最高点球贴 `y=0` | **本版修（轻量方案，不强行加 Y 网格）** | 批次 3 | `jifen/Features/Records/ScoreboardRecordDetailPage.swift` 内 `private struct ScoreTrendChart`（调用处 `.frame(height: 190)`） | 坐标计算抽纯函数后放 `RecordSegmentPhase2Tests.swift` |
| **E** | 九球四人竖屏矮面板统计条高/字号预算（56/68/85） | **本版修** | 批次 3 | `jifen/Features/Scoreboard/Sports/Billiards/NineBallChaseScoreboardView.swift:1053-1250`（`chaseStatRow` 等） | `jifenTests/ScoreboardCatalogTests.swift:3234` 的 `NineBallFourPortraitLayoutTests` |
| **G1** | 站位弹窗 `nextGame` 换边钮透明仍占位；场地高度微差 | **本版修 G1（`if !nextGame` 移出布局 + 场地高对齐 140 可选）** | 批次 3 | `jifen/Features/Scoreboard/Sports/Badminton/BadmintonOpeningCourtDialog.swift`（`headerRow` 内换边钮、`body:62-63`） | 编译 + 相关既有测试回归 |
| **G2** | 九球开球选人弹窗无内部滚动与高度上限 | **本版修** | 批次 3 | `jifen/Features/Scoreboard/Sports/Billiards/Shared/BilliardsOpeningBreakerDialog.swift:32-69` | 编译 + 布局检查 |
| **G3** | 麻将非普通胡缺「请填含牌型的总番数」提示 | **本版修** | 批次 3（可与批次 1 的 key 一起加） | `jifen/.../MahjongFormState.swift`（`mahjongEffectText`）；新增 1 个 key（见 0.5） | `LocalizationIntegrityTests.swift` + 既有麻将表单测试 |
| G4 | 弹窗固定 `maxHeight` 680 vs 视口 `88%` | **仅观察，本版不改**（iOS 已有 `AdaptiveSetupDialogLayout` + 内容滚动） | — | 不改 | — |
| **A3** | **手机–手表 `scoreSemantics` 硬门禁（新旧版本混配拒连）**（聊天 #8） | ⏭️ **下一版 TODO（3.7.1 或 3.8），本版不处理**。用户决定：**「当成所有用户都会自动升级」**，本版不放宽门禁、不写旧版 codec、不加提示 UI、不改 `LinkCore.swift` | 下一版 | 本版**不改**（涉及 `Packages/JifenCore/Sources/LinkCore/LinkCore.swift`） | 本版不加 |
| **F1** | **手表少 5v5 篮球 `basketball` 与 3x3 篮球 `three_basketball` 本地入口**（聊天 #12） | ⏭️ **下一版 TODO（3.7.1 或 3.8），本版不处理**。用户决定：**「当成所有用户都会自动升级」**，整套手表篮球本地视图/联动范围与入口留到下一版一起做；原建议顺手改的 `WatchHomeTabView.swift:6` 过期注释也并入下一版，本版不动 | 下一版 | 本版**不改**（涉及 `jifenWatch Watch App`） | 本版不加 |

### 0.3 边界与工程纪律（必须严格遵守）

1. **仓库范围**：本批任务**只改 `jifen-ios`**。`jifen-hos`、`jifen-android` 只读参考；**绝不改 `jifen-android-google`**。
2. **Git 纪律**：**不要执行 `git commit` / `git push` / `git checkout --` / `git reset` / `git clean`**，除非用户在本轮明确指令。不要清理根目录未跟踪的 `IOS37-*.md`（那是别的任务的产物）。
3. **并行会话防覆盖（本仓当前最大风险）**：
   - 工作区有多个并行 Agent 在同时改代码、本地化 catalog、测试文件和 `project.pbxproj`。**修改任何文件前先 Read 最新内容**，用小编辑块改，**禁止用整文件覆盖去回退你不理解的他人改动**。
   - 跑测试前发现 `pgrep -fl xcodebuild` 有其他任务正在构建：换模拟器 UDID 或等其结束，**绝不强杀其他进程的构建**，也**绝不占用**隔离模拟器 `475E324C-14F8-4707-8BF5-D378E1672ABA`。
4. **`SetupChoices` 专项风险（详见第四节）**：
   - 用户已拍板口径：**21 分记忆「每 5 分换发」开关、非 21 分清 nil、显式 `initialSetup`/重赛优先于记忆**。当前磁盘（13:17 版本）符合该口径，但**合并后的 10 个 `SetupChoicesTests` 测试函数还没重跑过**。
   - 接手 Agent 第 0 步要**重读** `jifen/Features/Home/Models/SetupChoices.swift` 与 `jifenTests/SetupChoicesTests.swift`：如果仍是 21 分记忆口径，直接补跑测试即可；如果又被并行任务改成「一律清 nil」，**不要静默改回或覆盖**，先记录证据并在最终汇报中明确提示用户（或经用户确认后恢复）。
   - `docs/audits/ios-3.7-resume-2027-01-02.md:33` 还写着旧的「新开局清除 5 分选项」，如该文件当前无其他进程写入，可在汇报中提示用户或顺手修正该句描述与代码一致。
5. **测试代码纪律（来自 `AGENTS.md`）**：
   - 不要通读测试目录来“理解模块”，先读生产代码；只有改动触及测试断言时才打开对应区域。
   - **行为变更若改变了既有测试断言，在同一批修改里更新该断言**；禁止为了让构建通过而删测试或注释断言。
6. **Target 与测试文件注册规则（已核实 `project.pbxproj`）**：
   - `jifen`（主 App）和 `jifenWatch Watch App` 是 **`PBXFileSystemSynchronizedRootGroup`（文件夹同步组）**：在 `jifen/` 下新建 `.swift` 生产文件（如新的 View）**自动进 target**，不用改 `pbxproj`。
   - **`jifenTests` 不是文件夹同步组**：新建独立测试 `.swift` 文件**不会自动编译执行**（之前有人因此跑出 0 个用例），而且手改 `pbxproj` 极易与并行任务冲突。**所以新测试方法一律追加到下面已核实在 `pbxproj` 中注册的宿主文件/类里**：
     - `jifenTests/RecordShareTests.swift` → `final class RecordShareTests`（B1/B2/B3/B4/B5 分享与顶卡逻辑；可给 `RecordOverviewContentView` 或抽出的纯 helper 写断言）
     - `jifenTests/RecordSegmentPhase2Tests.swift` → `final class RecordSegmentPhase2Tests`（B4 `fitRecordScores`/`segmentNameWidth` 纯函数、B5 状态、D 趋势图坐标纯函数）
     - `jifenTests/ScoreboardRecordV4Tests.swift` → `final class ScoreboardRecordV4Tests`（B5 `ScoreboardRecord` 解码/`resultStatus`、C1 列表展示纯数据、A2 `CoScoringRoomRecord` 解码）
     - `jifenTests/CoScoringProtocolTests.swift` → `final class CoScoringProtocolTests`（A2 `CoScoringRoomRecord` / `CoScoringBoardActionRows` 编解码 round-trip）
     - `jifenTests/ScoreboardCatalogTests.swift` → 已含 `final class NineBallFourPortraitLayoutTests`（`:3234` 附近），E 的新测试加进这个类
     - `jifenTests/LocalizationIntegrityTests.swift` → 新增 key 后跑它做回归
     - `Packages/JifenCore/Tests/JifenCoreTests/EditScoreGuardTests.swift` → `@Suite("Edit score guards") struct EditScoreGuardTests`（Swift Testing，用 `@Test func ...`）；A1 测试写这里。**SwiftPM target 目录下新文件也会自动发现**，但放这个已存在文件最省事。
   - ⚠️ **孤儿文件陷阱**：`jifenTests/RecordStandingsAndAlignmentTests.swift` 在磁盘上存在，但**未在 `project.pbxproj` 注册**（实测 grep 0 命中）。**不要把任何测试写进这个文件**，写了也不会跑。
7. **测试产物与 DerivedData 纪律（来自 `AGENTS.md`）**：
   - 临时测试产物（`.xcresult`、截图、导出日志）放仓库外，用 `python3 scripts/test_artifacts.py new-run <label> --active` 建批次（在 `~/Library/Developer/jifen-ios-test-artifacts/runs/` 下），**显式传 `-resultBundlePath`**。
   - **复用既有 DerivedData**：`/Users/yangyang/Library/Developer/jifen-ios-test-artifacts/DerivedData`（全量新建约 8GB，当前磁盘可用约 27GiB，不要每个命令新建一个 DerivedData）。
   - 测完确认有用证据后清理中间重复文件并收尾：
     - 通过：`python3 scripts/test_artifacts.py finish <batch-path>`
     - 未解决失败：`python3 scripts/test_artifacts.py finish <batch-path> --failed`（保留 `.keep`）
     - 绝不删其他任务的 `.active` 标记。
8. **构建/测试命令模板（实测环境经验）**：
   - 外层沙箱嵌套时 Swift 宏插件可能报 `swift-plugin-server malformed response`，`xcodebuild` 加 `OTHER_SWIFT_FLAGS="-Xfrontend -disable-sandbox"`；`swift test` 加 `--disable-sandbox`。
   - 查构建占用：`pgrep -fl xcodebuild`（若 Bash 沙箱拒绝 `pgrep`/`ps` 系统查询，重试时带 `dangerouslyDisableSandbox: true`）。
   - 选非隔离模拟器：`xcrun simctl list devices available`，挑一台已 Booted 或可用的 iPhone（避开 `475E324C-14F8-4707-8BF5-D378E1672ABA`，也先确认没被别的测试占用）。已知非隔离候选 UDID 示例 `B20E1ACA-570E-45AF-96D8-87DFFCC6C584`（执行前用 `simctl` 复查是否仍存在/可用）。
   - 手机单测模板（`jifen` scheme 跑 `jifenTests`）：
     ```bash
     BATCH=$(python3 scripts/test_artifacts.py new-run align-fix-b1 --active | tail -n 1)
     xcodebuild -project jifen.xcodeproj -scheme jifen \
       -destination 'platform=iOS Simulator,id=<SIM_UDID>' \
       -derivedDataPath /Users/yangyang/Library/Developer/jifen-ios-test-artifacts/DerivedData \
       -only-testing:jifenTests/RecordShareTests \
       -only-testing:jifenTests/RecordSegmentPhase2Tests \
       -only-testing:jifenTests/ScoreboardRecordV4Tests \
       -resultBundlePath "$BATCH/test.xcresult" \
       OTHER_SWIFT_FLAGS="-Xfrontend -disable-sandbox" test
     python3 scripts/test_artifacts.py finish "$BATCH"   # 失败加 --failed
     ```
     （若 `test_artifacts.py new-run` stdout 有多行非路径信息，按该脚本实际输出格式解析 batch 目录路径，不要盲取错行。）
   - JifenCore 包测试模板（A1）：
     ```bash
     swift test --package-path Packages/JifenCore --disable-sandbox --filter EditScoreGuardTests
     ```
     跑包测试前同样检查 `pgrep -fl 'xcodebuild|swift-build'`，避免与别人同时争抢同一 `.build` 或 CPU。若默认 `.build` 锁冲突，可传 `--scratch-path` 指向 `test_artifacts` 批次目录下的临时目录。

### 0.4 本地化标准作业流程（SOP，务必照做）

iOS 资源路径：`jifen/Resources/<locale>.lproj/Localizable.strings`，catalog 在 `scripts/localization/catalogs/<locale>.jsonl`。
- **手写维护的只有 3 个 locale**：`en`、`zh-Hans`、`zh-Hant`。这 3 个直接编辑 `.strings` 文件。
- **其余 44 个 locale 由 catalog 生成**：**绝不手改完 44 个 `.strings` 却不同步 catalog**（会导致 `validate` 报 stale/source_hash 不匹配），也**绝不改 key 名后只改英文**。
- `source_hash` 精确算法（`scripts/localization/localize.py:133-135`）：
  `hashlib.sha256(f"Localizable\0{key}\0{english_value}".encode("utf-8")).hexdigest()[:16]`（注意 `english_value` 是**未转义换行的原始字符串**，如含 `\n` 用真实换行符算）。
- catalog JSONL 单行完整字段模板（参考 `ja.jsonl` 中 `record_tied_first` 行）：
  ```json
  {"table":"Localizable","key":"<KEY>","source_hash":"<16hex>","azure":null,"google_web":null,"google":null,"final":"<该语言译文>","status":"reviewed","flags":[],"note":"iOS 3.7 record summary parity","issues":[]}
  ```
- **推荐落盘方式（最小 diff、不覆盖并行改动）——不要直接跑批量 `promote`！**
  - 原因：`localize.py promote --locale <id>`（`localize.py:1465-1494`）会**先用 `render_strings` 按 catalog 全量重写该 locale 的 `Localizable.strings`、`InfoPlist.strings` 和 `.stringsdict`**。如果并行会话刚往某个生成语言的 `.strings` 里加了行但还没写进 catalog，`promote` 会把别人的行**整文件冲掉**。
  - **推荐做法**：
    1. 手改 `en`、`zh-Hans`、`zh-Hant` 三个 `.strings`（加 key = value）。
    2. 往 44 个 `scripts/localization/catalogs/<locale>.jsonl` **追加**上述 JSONL 行（先检查 key 是否已存在，已存在则更新而不是重复追加；写完后每个文件重新按行 `json.loads` 校验无坏行，可用 Python 读取全部行后规范化写回或仅 append 新行）。
    3. 用 Python 往 44 个生成语言的 `jifen/Resources/<locale>.lproj/Localizable.strings` 对应位置（如相邻记录 key 后）**插入新行**（若 key 已存在则只替换该行），**不动文件其他行**。
    4. 校验：
       - `python3 scripts/localization/localize.py validate --all --require-reviewed --check-resources`（必须 0 blocker；若 `--check-resources` 对并行会话未同步的**其他** key 报错，区分是否本次新增 key 引起：本次新增的 key 绝不能有 stale/missing）。
       - 对全部 47 个 `jifen/Resources/*.lproj/Localizable.strings` 跑 `plutil -lint`（可 Python 循环调用）。
       - 跑 `-only-testing:jifenTests/LocalizationIntegrityTests`。
- **Swift 中使用新 key**：数字占位符用 `%1$d`（iOS 现有 `record_tied_first` 就是 `%1$d`，例：`String(format: NSLocalizedString("record_tied_players", comment: ""), leaders.count)`；纯文本标签用 `NSLocalizedString("key", comment: "")` 或 SwiftUI `Text("key")` 按周边代码风格保持一致）。

**本版需要新增的 key（一次把 4 个都加好，避免反复跑 44 语言流程）**：

| key | `en` value | `zh-Hans` value | `zh-Hant` value | 用途 |
|---|---|---|---|---|
| `record_tied_players` | `%1$d players tied` | `并列 %1$d 人` | `並列 %1$d 人` | B2/B3 多人并列头名（HOS 同 key 值 `并列 %1$d 人` / `N players tied`） |
| `record_decided_winner` | `Winner by tiebreak` | `同分指定胜者` | `同分指定勝者` | B2/B3 同分由 `winnerIds` 指定胜者的标签 |
| `rabbit_tied_first` | `Tied for 1st` | `并列第一` | `並列第一` | B2/B3 并列第一标签（**注意不是**已有的 `record_tied_first` = `%1$d 人并列第一`） |
| `mahjong_total_fan_hint` | `Include hand bonuses in the total fan.` | `请填含牌型的总番数` | `請填含牌型的總番數` | G3 麻将非普通胡提示 |

- 普通冠军/第一名标签：**iOS 没有 HOS 的 `multi_score_champion` key**（实测 `.strings` 0 命中）。不要为它再造新 key，普通单人冠军标签可复用现有 `"winner"`（`赢家` / `Winner`），或者只在「非默认冠军」时显示特殊标签（`并列第一` / `同分指定胜者`）、普通唯一冠军不额外加副标签（更简洁，推荐后者，减少视觉噪音；若要严格对齐 HOS 显示文案，用现有 `winner` 即可）。
- 其余状态文案**已有 key，直接复用，不要新增**：
  - `game_over_draw` = `平局` / `Draw`
  - `record_unfinished` = `未完成` / `Unfinished`
  - `record_list_unfinished_label` = `未完赛`
  - `match_end_early_label` 或 `douniu_result_early` = `提前结束`（用前先看周边代码已用哪个，保持一致）
- 44 语言译文要求：`record_decided_winner`、`rabbit_tied_first`、`record_tied_players` 参考各 locale `ja.jsonl` 等文件中已有的 `record_tied_first` 译法（去掉数字部分）保证用词一致；`mahjong_total_fan_hint` 翻译「含牌型的总番数」。不要跑在线翻译接口（`translate`/`google-web` 被项目策略禁用）。

### 0.5 架构与复用提示（已核实的代码事实，直接拿来用）

- **顶卡视图结构**：
  - `jifen/Features/Records/RecordShareSupport.swift` 中 `struct RecordOverviewContentView: View`（成员 `record: ScoreboardRecord`、`forShare: Bool`、`showTimeDivider: Bool`、`suppressParticipantScores: Bool = false` 等，见 `:78-84` 附近）。
  - 主体在 `:164` `if !suppressParticipantScores { ... scoreBlock ... }`。
  - meta 行在 `:219-230`（`HStack` 放日期 `Label` + `Spacer` + 时长 `Label`）。
  - `scoreBlock` 在 `:234` 起；`scoreSide` 在 `:312-330` 附近（固定字号 42/34 + `minimumScaleFactor(0.5)`）。
  - 分享卡入口调用 `RecordOverviewContentView` 在 `RecordShareSupport.swift:518`（已传 `suppressParticipantScores: douniuModel != nil`）。
  - 详情页入口：`ScoreboardRecordDetailPage.swift` 的 `recordContent`（`:202` `overviewCard(record)`）、`overviewCard`（`:344-349`）、`overviewContent`（`:371-373` 构造 `RecordOverviewContentView(record: record, forShare: forShare, showTimeDivider: !forShare)`）。详情页在 `overviewCard` 下方 `:205-206` 另有 `DouniuRecordOverviewSection(model: douniuModel)`。
- **已有可复用的 helper / 模型**（全部已实现，别重写）：
  - `RecordDetailLayoutHelper.segmentNameLines(gameType:scoreCoreGameType:name:competitionFormat:)`：定义在 `jifen/Features/Records/RecordStandings.swift` 的 `enum RecordDetailLayoutHelper`。调用方式参考 `RecordShareSupport.swift:199-210`（`scoreCoreGameType: record.resolvedScoreCoreGameType`，`competitionFormat: record.mergedProjectConfiguration["competitionFormat"]?.value as? String`）。
  - `RecordStandings.standings(for: record)` 与 `rankRecordPlayers`（`RecordStandings.swift`）：返回带 `rank`（同分共享名次）和 `decided`（同分靠 `winnerIds` 打破并列）的列表；非完赛时内部已传 `winnerIds=[]`。**B2 取头名直接 `standings.filter { $0.rank == 1 }`，判断是否「同分指定胜者」：检查是否存在 `score`（积分值）等于头名 `score` 但 `rank != 1`（或因 `decided` 被挤到 `rank > 1`）的选手——先读一下 `RecordStandings.swift` 里 `decided` 的具体字段语义再用**，不要靠猜。
  - `RecordStandings.mahjongHandsPlayed(...)`：已实现读取 iOS 原生 `mahjongHands` / 鸿蒙 `mahjongDraft` / `mahjongLedger` 计算已打局数（先打开 `RecordStandings.swift` 确认函数签名与入参），B3 的 meta 局数回退和 C1 列表局数都直接复用它。
  - `ScoreboardRecordPresentation`（`jifen/Features/Records/ScoreboardRecordPresentation.swift`）：列表标题/比分纯数据模型，`RecordsTab` 与首页 `RecentRecordsSectionView` 共用，改这里一处同时生效于两个列表。

---

## 一、结论摘要

1. **主计分规则与开局核心链路已经高度对齐**。第五轮决定的 5 项（21 分 5 球开关记忆、HOS 弹窗样式行固定底钮上方、网球家族房间首接三端接上、多人分页公共字号上限、九球四人竖屏底栏/短标签/顶部胶囊）在两端代码中均存在。
2. **本版剩余要修的真实差异集中在「战绩详情/分享顶卡、战绩列表细节、趋势图、九球四人竖屏统计格内部尺寸预算、协同房间记录解码与减分修正、开局/开球弹窗细节」**。最明确的是 iOS 顶卡 `scoreBlock` 对非分享多人计分三个分支均不命中（详情页顶卡不显示比分）、多人并列/同分指定胜者文案缺失、超窄长比分不上下堆叠。
3. **已拍板顺延到下一版（3.7.1 或 3.8）TODO、本版不做的两项**：A3（`scoreSemantics` 新旧手机/手表硬门禁混配）与 F1（手表 5v5 / 3x3 篮球本地入口及整套篮球计分范围）。产品口径：**当成所有用户都会自动升级**。
4. **鸿蒙未提交改动中有很大一批是反向追 iOS**：`ScoreboardEntryGate`（注释明写对齐 iOS `openingPopupsAllowed`）、`recordStandings` 同分共享名次与 `segmentNameLines`、云解码麻将 `playerCount` 保护、战绩列表麻将标题/比分 5 个 key、提前结束写 `douniu/rabbit.winnerPlayerIds` 清空、`GroupScoreText` 实测字号上限、`ThreeTotalsTable` 拆表等，iOS 已具备，**不能误报为 iOS 缺口、更不能反向改回去**。

---

## 二、确认的剩余差异明细（含双端证据、触发场景与建议）

### A. 计分修正与协同/联动协议

#### A1. `adjustPoints` 负向减分仅支持 `-1`，不支持 `delta < -1`（本版修，批次 2）
- iOS：`Packages/JifenCore/Sources/ScoreCore/s1/RallyMatch.swift:1288` `private func adjustPoints(side: MatchSide, delta: Int, state: RallyMatchState)`（**已核实全仓只有这一份源文件**，`ScoreCore` 是 `Packages/JifenCore` 的 target）：
  - 正 delta（`:1291-1328`）支持任意正整数：受 `maxEditablePointsBeforeSetWin` 防直接改出赢局保护约束，追加 `delta` 个 `.pointWon` 后调 `replayCurrentSet` 重放推进发球/双打轮转，重放失败再回退仅改分；非 2 倍数 delta 对 pickleball 还会翻搭档交换。
  - 负 delta（`:1334-1345` 起）：`guard delta == -1 else { return .rejected(state: state, reason: "Only single-point decrements are supported") }`；随后取 `availableReplay = state.currentSetReplay ?? legacyPingPongReplay(from: state)`，找最后一个 `.pointWon(let scorer)` 满足 `scorer == side` 的下标 `remove(at:)`（找不到则 rejected `"Rotation correction required"`），后续走 `replayCurrentSet` 重放。
- HOS：`rallyDualSideReducer.ts` 未提交新增 `rallySideChangeForCorrection`，`linkedDualScoreSemantics.ts` 新增 `correctPingPongSlots`（`adjust_points` 按 service turns 差旋转发/接席位，跨决胜局中点时先转前半段、换接发搭档、翻画面边再转后半段），支持任意有符号整数修正。
- 触发场景：本机 UI 点一次减 1 分**不受影响**；影响协同房间/外部 `adjust_points` 指令一次减 N（N≥2）分、批量分数编辑。
- 已排除关联误报与既有测试核查：
  - **减 1 分跨换发/跨中点换边 iOS 不是缺口**，`replayCurrentSet`（`:1404` 起）重放 `.sidesExchanged` 自动重算换边；HOS `PingPongScoreViewModel` 靠累计 `sides_exchange_reminder` 奇偶对齐。
  - 已 grep `Packages/JifenCore/Tests` 与 `jifenTests`：**没有任何测试断言 `adjustPoints` 的 `delta: -2` 应被拒绝**（搜到的 `delta: -2` 都是别的 reducer 或 `scoreAdjustment` 流水字段）。`EditScoreGuardTests` 只测了正 delta 不能改出直接赢局（`:10-23`）。
- 具体改法建议：
  1. 把 `guard delta == -1` 改为 `guard delta < 0`（或 `delta <= -1`）。
  2. 在 `availableReplay` 的 `replay.actions` 中统计该方 `.pointWon` 总数 `available`；若 `-delta > available`，建议返回 `.rejected(state: state, reason: "Rotation correction required")`（不改状态、不部分执行，与单点找不到时行为一致）。
  3. 用循环执行 `-delta` 次“找最后一个该方 `.pointWon` 并 `remove(at:)`”，然后走原有的 `replayCurrentSet` 重放逻辑（与 `delta == -1` 完全共用后半段代码，不要另写一套改分逻辑），返回 `.pointsAdjusted(side:delta:leftPoints:rightPoints:)` 事件（保持单个事件携带总 `delta`，与正 delta 分支一致）。
  4. 保留负分不能减到小于 0 的既有校验（若后半段有 floor 检查，确认对 N 个移除同样生效）。
- 测试用例（加在 `EditScoreGuardTests.swift`）：乒乓 21 分（分别开/关 `pingPongServeEveryFive`）下构造双方交替得分超过换发边界和 20 平后逐分换发边界的状态，对比「连续点 N 次 `delta: -1`」与「一次 `delta: -N`」最终 `leftPoints/rightPoints/servingSide/sidesSwapped/doubles` 席位完全一致；补 `-delta` 超过本方已得分数时被 reject 且 `state` 不变的用例。

#### A2. 协同房间动作分类与 `scoreChange` 符号口径（`EDIT_SCORE` / `SCORE_SUBTRACT`）（本版修，批次 2，只改解码）
- iOS 编码：`jifen/Core/CloudSync/CoScoringBoardActionRows.swift:14-35` 把非乒乓球/羽毛球事件的 `scoreChanged` 按 `(scoreChange ?? 0) < 0` 写成 `"SCORE_SUBTRACT"` 或 `"SCORE_ADD"`，且 `scoreChange` 在 `SCORE_SUBTRACT` 时写 `Int(delta.magnitude)`（正绝对值）。`CoScoringS1Bridge.swift:335` 同样写 `delta > 0 ? "SCORE_ADD" : "SCORE_SUBTRACT"`。
- iOS 房间记录解码：`jifen/Core/CloudSync/CoScoringRoomRecord.swift:136-161`（`private static func detailedAction(_ row: CoScoreJSON) -> DetailedScoreAction?`）：
  - `:143` `case "SCORE_ADD", "SCORE_SUBTRACT", "SCORE_CHANGE": .scoreChanged`；
  - `:153` `scoreChange: row["scoreChange"]?.intValue`——直接把正 abs 值放进 `scoreChange`；
  - **没有 `EDIT_SCORE` 分支**，落入 `default: .stateChanged`。
- **本轮补充查实的 HOS 消费事实（重要，影响改法决策）**：
  - HOS 消费端**原生认 `SCORE_ADD` / `SCORE_SUBTRACT`**：`scoreActionStats.ts:11-18` 统计这三类动作；`FoosballScoreViewModel.ts:217-224` 明确写 `if (action.actionType === ScoreActionType.SCORE_SUBTRACT && scoreDelta > 0) { scoreDelta = -scoreDelta; }`（HOS 自己也是 `SCORE_SUBTRACT` + 正 abs 写法，`FootballEvents.ts:66`、`scoreActionStats` 都把它当减分处理）。
  - 所以 **iOS 编码侧写 `SCORE_SUBTRACT` + 正 abs 在 HOS 端是能被正确识别为减分的，不要去改 `CoScoringBoardActionRows` 的线上 `actionType` 编码**（乱改成 `EDIT_SCORE` 反而可能影响房间统计逻辑）。
  - iOS 私人云记录解码 `jifen/Features/Identity/PersonalRecordAdapter.swift:306` 认得 `"EDIT_SCORE"` 且足球单独处理 `SCORE_SUBTRACT`；**问题只在 `CoScoringRoomRecord`（房间战绩回放/详情数据源）**。
- 最小安全改法（只改 `CoScoringRoomRecord.detailedAction`）：
  1. `switch raw` 增加 `case "EDIT_SCORE":` 归入 `.scoreChanged`（可写成 `case "SCORE_ADD", "SCORE_SUBTRACT", "SCORE_CHANGE", "EDIT_SCORE": .scoreChanged`）。
  2. `scoreChange` 归一：先取 `let rawDelta = row["scoreChange"]?.intValue`；当 `raw == "SCORE_SUBTRACT"` 且 `rawDelta > 0` 时传 `-rawDelta`，其余（`EDIT_SCORE` 自带符号值、`SCORE_ADD`）原样传入。
  3. 确认 `totalScoreChanges`（`:132` 按 `$0.type == .scoreChanged` 计数）因 `EDIT_SCORE` 映射后自动把改分计入，符合预期。
  4. 并行审计在 A4 提到的一个待验证点：若上游某 `DetailedScoreAction` 类型已是 `.scoreChanged` 但 `scoreChange` 被存成了正 abs（减分记录丢了负号），`CoScoringBoardActionRows.swift:18` 会重建成 `SCORE_ADD`。先 grep `DetailedScoreAction(` 的构造方确认 `scoreChange` 是否保证带符号：若上游都保证带符号则无需改编码侧；若发现正 abs 减分来源，用单测复现后再最小修。
- 测试用例（放 `CoScoringProtocolTests.swift` 或 `ScoreboardRecordV4Tests.swift`）：构造含 `SCORE_SUBTRACT`（`scoreChange = 3`）、`SCORE_ADD`（`scoreChange = 2`）、`EDIT_SCORE`（`scoreChange = -4`）、`EDIT_SCORE`（`scoreChange = 5`）的房间 `rows` JSON，走 `CoScoringRoomRecord` 的记录构造入口，断言输出的 `detailedActions` 中这四条 `type` 均为 `.scoreChanged`，`scoreChange` 分别为 `-3`、`2`、`-4`、`5`。

#### A3. `scoreSemantics` 版本协商为严格全等 —— ⏭️ 下一版 TODO（3.7.1 或 3.8），本版不处理

> **状态（2027-01-02 用户拍板）：本版不处理，直接顺延为下一版（3.7.1 或 3.8）TODO。**
> - 用户原话口径：**「这就 mark 一下，不处理了……就当成所有用户都会自动升级。这个作为下一版的 todo 吧，3.7.1 或者 3.8。」**
> - 接手 Agent 本版**禁止**修改 `Packages/JifenCore/Sources/LinkCore/LinkCore.swift` 的 `supportsScoreSemantics` / `negotiate`，不写旧版 codec，不加版本不一致提示 UI，不改 `PhoneLinkedIntentCoordinator` / `WatchLinkedIntentCoordinator` 的 epoch 校验。
> - 下一版（3.7.1 / 3.8）若产品仍要求新旧混配兼容，再按下方原始分析补 codec；若届时确认“全部自动升级”仍是长期策略，可在下一版把此项关闭归档。

- 原始核查证据（备查，不执行）：
  - iOS：`Packages/JifenCore/Sources/LinkCore/LinkCore.swift:14` `scoreSemanticsVersion = 3`；`:26-30` 要求对端 capability 严格等于 `Set([scoreSemantics])`（无 token 视为 1）；`negotiate`（`:59`）为 false 时直接返回 nil。
  - HOS：全仓 `.ts` 搜索 `scoreSemantics` 0 命中。
  - 影响面：Apple Watch 只与 iPhone 配对，不影响 iOS↔鸿蒙跨平台，仅影响新旧版本 iOS 手机/手表混配。当前设计选择依赖用户全量自动升级，本版接受该前提。

#### A4. 交叉印证的协议线索（来自并行审计记录，本轮未逐行重跑验证）
项目日志（12:45 复核条目）另记录：`CoScore` 解码残留 `sideSwitchEveryTotalPoints` 兼容字段处理差异；`CoScoringBoardActionRows.swift:18` 对已经带正 abs 的减分记录会重建为 `SCORE_ADD`（当上游把减分写入正 `scoreChange` 时）。按 A2 步骤 4 在批次 2 用单测验证即可，不要无证据扩大改动面。

---

### B. 战绩详情顶卡与分享卡（剩余差异最集中，全部批次 1）

#### B1. iOS 多人计分（`multiScoreboard`）非分享详情顶卡不显示任何比分（本版修）
- iOS：`jifen/Features/Records/ScoreboardRecordDetailPage.swift` 的 `recordContent`（`:202`）无条件先放 `overviewCard(record)`（`:344-349` 调 `overviewContent` → `:371-373` 构造 `RecordOverviewContentView(record: record, forShare: false, ...)`，`suppressParticipantScores` 默认 false）。
- `RecordShareSupport.swift:234-310` `scoreBlock`（`players = record.displayParticipants`）：
  1. `usesGrid`（`:246-250`）：`!players.isEmpty && (gameType == .mahjong || (forShare && (gameType == .multiScoreboard || (gameType == .uno && players.count > 2))) || (!forShare && gameType != .multiScoreboard && players.count >= 4))` → 非分享 `.multiScoreboard` 恒 false；
  2. 第二个分支（`:272` 附近）条件含 `record.gameType != .multiScoreboard, !players.isEmpty` → false；
  3. 第三个分支（`:286` 附近）条件 `record.gameType != .multiScoreboard || record.displayParticipants.isEmpty` → `players` 非空时也是 false。
  → 非分享且 `players` 非空时 `scoreBlock` 落入空分支，**顶卡只有标题/格式/日期时长，没有任何比分数字**。
- HOS：`RecordSummaryCard` 正常渲染 `scoreItems`（`if (this.scoreItems.length > 0) this.buildScoreBoard()`）。
- 建议改法：在 `scoreBlock` 为 `multiScoreboard` 增加明确分支（非分享时也可复用 grid，如 `players.count <= 4` 两列、否则三列，或直接放开 `usesGrid` 里对 `multiScoreboard` 的 `forShare` 限制为非分享也走 grid）。注意 `scoreBlock` 改造要与 B2/B3/B4 一起整体设计，**不要先把非分享 `multiScoreboard` 简单塞进旧的 `usesGrid`（那里只按 `resolvedWinnerIdentity` 单人染绿），直接和 B2 的新头名/多人摘要结构统一处理**。如果产品希望非分享详情顶卡看到全员比分（HOS `RecordSummaryCard` 非分享也画 `scoreItems`），则非分享走「全员 grid + 头名并列正确染色」，分享走 B2 的「头名英雄位」或共用同一布局——**推荐详情非分享和分享统一用「头名大比分 + 并列标签」或「全员 grid + 共享名次染色」，但详情顶卡绝不能为空**。建议与 HOS 非分享对齐：非分享详情画全员分数摘要（grid/row），分享卡按 B2 画头名英雄位；这样改动最小且不破坏 iOS 详情用户习惯。

#### B2. 多人计分分享卡形态、并列与同分指定胜者标签不同（缺 key）（本版修，批次 1）
- HOS 未提交 `entry/src/main/ets/pages/scoreboard/recordDetail/ScoreboardRecordShareCard.ets`：
  - `buildMultiSummary()` 用 `multiRecordStandings(...).filter { $0.rank === 1 }`：只突出头名大比分（48pt 绿色加粗）。
  - 头名文案：1 人显示名字；多人并列显示 `record_tied_players`（`并列 %1$d 人`）。
  - 下方标签：并列第一显示 `rabbit_tied_first`（`并列第一`）；仅当同分靠 `winnerIds` 指定唯一胜者（`decided`）时显示 `record_decided_winner`（`同分指定胜者`）；普通冠军显示 HOS 的 `multi_score_champion`（**iOS 无此 key**，处理见 0.4：普通唯一冠军可不显示副标签或用现有 `winner`）。
  - 非完赛（`recordResultStatus(...) !== 'finished'`）时不画头名大比分，改画「未完赛」或「提前结束」标签（iOS 复用 `record_unfinished` / `record_list_unfinished_label` 与 `match_end_early_label` / `douniu_result_early`）。
  - `winnerLine` 胜者多于 1 人时后缀用 `rabbit_tied_first` 替代 `wins`。
- iOS 现状（`RecordShareSupport.swift`）：
  - 分享卡 `usesGrid` 包含 `forShare && record.gameType == .multiScoreboard`（`:248`），画 2/3 列全员分数网格，只靠 `record.resolvedWinnerIdentity`（单一胜者）把对应分数染绿；`winnerPlayerIds` 多人并列或 `decided` 场景不体现。
  - `RecordOverviewContentView` 比分块下方**没有 winner/status 文本行**。
  - `.strings` 实测计数为 **0** 的 3 个 key：`record_tied_players`、`record_decided_winner`、`rabbit_tied_first`（0.4 已给出中英文与 catalog 做法）。
  - `RecordStandings.standings(for:)`（`RecordStandings.swift:74,81-86`）非完赛已传 `winnerIds=[]`；**先读 `RecordStandings.swift` 确认 `decided` 标志和 `winnerPlayerIds` 数据在 `RecordStandings.Entry` 上的字段名**，再判断「唯一头名但同分 `decided`」→ 显示 `record_decided_winner`；「多头名 `leaders.count > 1`」→ 标题显示 `record_tied_players` 格式化字符串（`leaders.count`），副标签 `rabbit_tied_first`；「普通唯一冠军」→ 显示冠军名（+ 可选 `winner` 标签）；「非完赛」→ 显示提前结束/未完赛状态文本，不显示冠军名。
- 建议：把“从 `RecordStandings.standings(for:)` 计算头名摘要（标题文本 + 副标签 key 或 nil + 是否高亮）”抽成纯函数（如 `RecordOverviewSummaryModel` 或 `RecordShareSupport` 静态方法），方便在 `RecordShareTests` 里脱离 UI 直接单测并列 2 人、3 人并列 2 个头名、`decided` 唯一胜者、非完赛 4 种场景。

#### B3. 麻将分享/详情顶卡：并列第一、全员平局、无有效名单回退（本版修，批次 1）
- HOS `ScoreboardRecordShareCard.ets`：
  - `getPlayers()` 麻将走 `mahjongRecordPlayers`（校验人数与席位完整性）。
  - 麻将全员同分时 `winnerIds` 强制 `[]`，`cardStatus` 显示 `game_over_draw`；2 人并列第一（未全员平）时 `winnerLine = "A、B 并列第一"`。
  - `missingMahjong`（麻将且无有效玩家名单）时：`scoreItems = []` 不画比分、`hasWinner = false`；`totalRounds` 缺失时回退 `mahjongHandsPlayed` 写进 meta 行局数。
- iOS 现状（`RecordShareSupport.swift`）：
  - `mahjongWinnerSeat`（`:237-245`）只有 `leaders.count == 1` 才返回座位号。**2 人并列第一（未全员平）时没有任何绿色高亮也没有文字提示**；全员同分也没有「平局」文本（顶卡标题仍是项目名「麻将」）。
  - `players.isEmpty` 时 `scoreBlock` 落入 `:286` 的 `primaryScore` 分支，把 `team1Name/team2Name` 摘要当双边比分画出；HOS 不画比分。
  - meta 区（`:219-230`）只有日期和时长，没有「麻将局数回退 `mahjongHandsPlayed`」。
- 建议改法：
  - 麻将分支：用 `RecordStandings.standings(for: record)` 的 `rank == 1` 列表驱动——`leaders.isEmpty`（无有效名单或平无头名，结合全员同分判断）且为平局时显示 `game_over_draw`；`leaders.count >= 2` 时副标题显示 `String(format: NSLocalizedString("record_tied_first", comment: ""), leaders.count)`（或 HOS 的 `A、B 并列第一`，两者 key 都现成，`record_tied_first` 零新增成本）并对并列头名的分数格染绿；`leaders.count == 1` 时正常高亮该席。**全员同分时不要显示某一人冠军**。
  - 在 `scoreBlock` 中给麻将 `players.isEmpty` 显式 `EmptyView()`（不落入 `primaryScore` 分支）；同时保证 `RecordStandings` 与 `mahjongWinnerSeat` 使用统一的完赛判定（接 B5 的统一 `resultStatus`）。
  - meta 区：当 `record.gameType == .mahjong` 且 `totalRounds`/局数缺失时，调 `RecordStandings.mahjongHandsPlayed`（先读 `RecordStandings.swift` 确认入参）拿到局数 `> 0` 时在 `:219-230` 的 `HStack`（建议改为可换行或加紧凑 `Text`）展示「N 局」（看 iOS 是否已有「局」单位 key，有则复用，没有再单独评估——若只有 `record_rounds` 之类复数格式 key 也可复用，不必为它新造 44 语言 key）。

#### B4. 顶卡比分数字实测缩放与超窄上下排列、`scoreBlock` 姓名未拆两行（本版修，批次 1）
- HOS `RecordDetailLayout.ts` + `RecordSummaryCard.ets`：
  - `fitRecordScores(width, count, dash, preferred, widest)`：`measureText` 实测最宽比分宽度，收紧 `gap`（dash 2 项初始 40、>2 项 20，最小 14）到 `(width - (widest+3)*count)/(count-1)`，计算 `fitted = floor(preferred * min(1, available/widest))`（下限 12）；**`dash && count == 2 && fitted < 20` 时 `stacked = true` 改为上下两行**。
  - `segmentNameWidth(columns)`：≤3 列 44%、4 列 40%、5 列 35%、6 列 30%、≥7 列 27%；名字用 `segmentNameLines` 拆两行，末组不满一行补齐占位，去掉固定 `gridHeight`。
- iOS 现状（`RecordShareSupport.swift:273-327`）：
  - `scoreSide` 固定 42/34pt + `.minimumScaleFactor(0.5)`（各自独立缩，列间字号不齐）；间距固定 12，不收紧 `-`；超窄不上下堆叠。
  - `scoreBlock` 直接传 `record.team1Name` / `players[index].name` 给 `scoreSide`，**没调已有的 `segmentNameLines`**。
- 建议改法（以纯函数为核心，便于单测）：
  1. 在 `jifen/Features/Records/RecordStandings.swift` 的 `enum RecordDetailLayoutHelper` 中新增两个纯静态方法（同文件修改不用动 `pbxproj`）：
     - `static func segmentNameWidth(columns: Int) -> CGFloat`（按上面 44/40/35/30/27% 返回比例或宽度值，返回比例更易测）。
     - `static func fitRecordScores(availableWidth: CGFloat, count: Int, dash: Bool, preferred: CGFloat, widestMeasured: CGFloat) -> (fontSize: CGFloat, gap: CGFloat, stacked: Bool)`，严格按 HOS 公式实现（`count <= 1` 时直接返回 `preferred, 0, false` 防除零）。
     - 可选 `static func measuredTextWidth(_ text: String, fontSize: CGFloat, weight: UIFont.Weight = .bold) -> CGFloat`（用 `UIFont.systemFont(ofSize:weight:)` + `size(withAttributes:)` 实测），SwiftUI 层通过 `GeometryReader` 拿卡片可用宽调用。
  2. `scoreBlock` 的非 grid `dash` 分支用 `fitRecordScores` 返回的统一 `fontSize` 应用到所有列（不再各自 `minimumScaleFactor(0.5)`），`stacked == true` 时渲染 `VStack` 上下两组「名字 + 比分」（或两行各放比分、名在上/比分在下按 HOS 结构——HOS 是把两组「名+比分」上下排，即 `VStack` 里两个小组，保持小组内部名+数字横排或竖排一致即可）。
  3. `scoreSide` 的名字文本改为 `Text(RecordDetailLayoutHelper.segmentNameLines(...).joined(separator: "\n"))`（或 `VStack` 两行），确保双打名字固定两行对齐，`.lineLimit(2)`。
  4. Grid 分支的 `scoreSide` 也可接受外部传入的统一字号或保留适度缩放，但名字同样接 `segmentNameLines`。
- 单测（`RecordSegmentPhase2Tests.swift`）：验证 `segmentNameWidth` 各档比例、`fitRecordScores` 在正常宽时不缩、中等宽统一缩字号、极窄 `dash` 两项缩放后 `<20` 返回 `stacked = true`、`count = 1` 不崩。

#### B5. 提前结束状态判定少认 `douniu.endReason == "early"`；详情页斗牛比分卡重复（本版修，批次 1）
- HOS `recordResultStatus(status, extra, douniuEndedEarly = false)`（`recordListDrafts.ts:14-21`）：
  - `status === 'draft'` → `'draft'`；
  - `extra?.endedEarly === true || extra?.douniu?.endReason === 'early' || douniuEndedEarly` → `'early'`；
  - **抓兔子（rabbit）的 `endedReason` 只表示一局结算方式，不算整场提前结束**。
  统一驱动列表标签/状态、排名过滤与分享卡清胜者。
- iOS 现状：
  - `ScoreboardRecord.readEndedEarly`（`jifen/Features/Records/ScoreboardRecord.swift`）只读 `readBoolFlag(extraData, key: MatchEndSession.endedEarlyKey)`，不看 `douniu.endReason`。
  - 本机新生成记录没问题（`MatchEndSession.applyingEarlyFinish` 在 `jifen/Features/Scoreboard/Shared/MatchEndSession.swift:137-159` 已同时写 `endedEarlyKey = true`、清 `winner`/`winnerIdentity`、`douniu.endReason = "early"`、`winnerPlayerIds` 清空——HOS 本轮是反向追 iOS）。
  - **风险在旧记录/外部导入记录**：只有 `douniu.endReason == "early"` 而缺 `endedEarly` 时，`record.endedEarly == false` → 详情/分享卡不显示「提前结束」，排名/列表仍算胜者。
  - **详情页斗牛比分重复**：分享卡 `RecordShareSupport.swift:518` 传了 `suppressParticipantScores: douniuModel != nil`，而详情页 `ScoreboardRecordDetailPage.swift:371-373` `overviewContent` 没传，导致 `:164` `if !suppressParticipantScores` 画出通用参与者比分行，随后 `:205-206` 又画 `DouniuRecordOverviewSection`。
- 建议改法（保守、改动面可控）：
  1. 在 `ScoreboardRecord` 增加计算属性，如：
     ```swift
     /// 整场是否提前结束（含外部/旧记录仅写 douniu.endReason = "early" 的情况；不含 rabbit 单局结算标记）
     var effectivelyEndedEarly: Bool { endedEarly || douniuEarlyEndFlag }
     ```
     其中 `douniuEarlyEndFlag` 从 `extraData["douniu"]`（先看 `ScoreboardRecord` 现有读取 `extraData` 字典/JSON 的工具方法，跟 `readEndedEarly` 用同一套解析方式，确认 `douniu` 是字典还是 JSON 字符串）取 `endReason == "early"`。也可直接改 `readEndedEarly` 让它返回 `endedEarlyFlag || douniuEarly`——**先 grep 全仓 `\.endedEarly` 和 `readEndedEarly` 调用点**：如果所有读点都期望「整场提前结束」语义（含列表状态、分享卡徽标、`RecordStandings`、`scoreBlock` 的 `mahjongWinnerSeat`），直接增强 `endedEarly` 的读取是最小且最一致的改法；若有写回 `extraData` 的地方把 `endedEarly` 当原始存储字段用，则保留 `endedEarly` 存储语义、新增 `effectivelyEndedEarly` 并替换展示/排名读点。
  2. 详情页 `overviewContent` / `overviewCard` 增加参数传递：`RecordOverviewContentView(..., suppressParticipantScores: DouniuSession.recordModel(from: record) != nil)`（注意 `overviewContent` 也被分享路径调用时确认不破坏 `forShare: true` 分支，可在 `overviewCard` 单独传）。改完后详情页斗牛只显示专属 `DouniuRecordOverviewSection`。
- 单测（`ScoreboardRecordV4Tests.swift`）：构造 `extraData` 只有 `douniu: ["endReason": "early"]` 而无 `endedEarly` 的记录，断言提前结束属性为 true、`RecordStandings.standings` 不产生胜者；构造 rabbit 某局 `endedReason` 但无整场 `endedEarly` 的记录，断言**不**判为整场提前结束（防止误伤兔子）。

---

### C. 战绩列表（`RecordsTab` / 首页最近记录共用 `RecordListRow`）（本版修 C1–C3，批次 2）

iOS 列表行组件：`jifen/Features/Home/Components/RecentRecordsSectionView.swift` 的 `RecordListRow`（`jifen/Features/Records/RecordsTab.swift` 也调用它，修一处两端列表同时生效）。

1. **C1：麻将完赛有领先者时，meta 行少显示「已打 N 局」，且 meta 不换行**
   - HOS `RecordsTab.ets`：`Flex(wrap: FlexWrap.Wrap)` meta 行里，当 `gameType === MAHJONG && mahjongLeaders.length > 0 && mahjongCountLabel.length > 0` 时，在时间后额外渲染局数（如「3 局」）。
   - iOS：`RecordListPresentation`（`ScoreboardRecordPresentation.swift:35-72`）有领先者时 `score` 只写 `record_mahjong_score`（`%1$@ 分`），`mahjongHandsPlayed` 只在 `leaders.isEmpty` 分支用（`:62-66`）；`RecordListRow` meta `HStack(spacing: 8)` 只有 `time / duration / project`。
   - 已对齐部分（勿动）：麻将列表标题 4 分支与右侧比分 `record_mahjong_score` iOS 已全有（`:43-59`），HOS 是反向追 iOS。
   - 改法：`RecordListPresentation` 增加 `mahjongHandsText: String?`（复用 `mahjongHandsPlayed` 与 iOS 现有「N 局」格式 key；先 grep `"局"` 在 `zh-Hans.lproj` 里找现成的局数格式 key），`RecordListRow` meta 非空时显示，并把 `HStack(spacing: 8)` 改为支持换行的流式布局（SwiftUI 可用 `Layout` 自定义简单 FlowLayout 或 `ViewThatFits` 两行兜底；若项目已有现成 FlowLayout 组件先 grep `FlowLayout` / `WrappingHStack` 复用）。
2. **C2：对阵标题分隔符硬编码英文 `" vs "`**
   - iOS `RecordMatchupTitle`（`RecentRecordsSectionView.swift:114-143`）是 `private`，`:124` 写死 `Text("\(left) vs \(right)")`；`ScoreboardRecordPresentation.swift:78,81-86` 拼接 `names` 也写死 `" vs "`。判宽用 `ViewThatFits(in: .horizontal)`。
   - HOS 用 `getRecordVsSeparator()`（本地化 vs 分隔符）+ `measureText` 判宽；两端省略方向（首两字相同 `.head`/`START`，否则 `.middle`/`CENTER`）已一致。
   - 改法：先 grep `jifen/Resources/zh-Hans.lproj/Localizable.strings` 里现有的 `" vs "` 或 `" vs "` 对应 key（搜 `"vs"` 或含 ` vs ` 的 value），找到 iOS 现成的本地化分隔符 key（若有多个语言无空格/有不同写法的那种）复用之；不要为一个已有等价 key 的符号再新造 key。把 `RecordMatchupTitle` 与 `ScoreboardRecordPresentation` 两处拼接统一改成同一 helper。判宽可保持 `ViewThatFits`（SwiftUI 原生等效，不必强行引入 `UIFont` 测宽）。
3. **C3：右侧比分长文本自适应缩放**
   - HOS 列表比分加了最小 caption / 最大 body1 自适应缩放。
   - iOS `recordScore` 固定 `Theme.fontBody1` + `.lineLimit(1)`，无 `minimumScaleFactor`。
   - 改法：给 `recordScore` 加 `.minimumScaleFactor(0.7)`（保留 `.lineLimit(1)`），并让右侧比分 `fixedSize(horizontal: false, vertical: true)` 或在窄屏布局中不被左边长名字挤出屏幕。

---

### D. 比分走势趋势图（`ScoreTrendChart` vs HOS `RecordTrendChart`）（本版修轻量版，批次 3）

- iOS：`ScoreboardRecordDetailPage.swift` 内 `private struct ScoreTrendChart`（调用处 `.frame(height: 190)`）：
  - `VStack(spacing: 8)`：上方 `Canvas` 只画两条折线（`y = size.height - size.height * score / maxScore` 最高点顶到 `y=0`，`xPositions` 左右各留 8pt）；下方 `HStack(spacing: 12)` 放两个 `legendItem`。
  - **没有 X 轴局/盘标签、没有上下留白**，图例无背景卡片。
  - iOS `Canvas` 每次随 size 重绘，不存在 HOS 那个 `@Builder` key 缓存 bug（HOS 本轮改 key 是修它自己的 bug，iOS 不用跟）。
- HOS `RecordTrendChart.ets`：总高 232，含网格/刻度；X 轴标签 `translate({x:'-50%'})` 居中；图例 34 高底色卡片，双打两段各限 `calc(50% - 12vp)` 独立省略。
- 本版建议改法（轻量、不盲目抄网格）：
  - 绘图区上下各留 ~8pt padding（把 `y` 映射改成在 `plotHeight = size.height - bottomLabelHeight` 内上下留边，`maxScore` 为 0 时防除零），避免折线/最高点贴顶。
  - 在 `Canvas` 底部绘制 X 轴标签（复用 `ScoreboardTrendChartGeometry` 的 x 位置或标签数据——先读该 geometry 结构体看是否已有标签位置），用 `context.draw(Text(label).font(...), at: CGPoint(x: x, y: labelY))` 水平居中。
  - 图例行加浅色圆角背景（如 `Theme.surfaceSecondary` 或 `Theme.textPrimary.opacity(0.05)`）与上下 padding，文字色 `.foregroundStyle(Theme.textSecondary)`。
  - **网格线与 Y 轴刻度**：iOS 文件注释写明 `Mirrors Android RecordTrendChart colors`，安卓（`/Users/yangyang/Desktop/jifenqi/jifen-android`，只读 grep）若没有网格线，就**不加网格线**，保持 iOS/Android 一致；若用户后续明确要求三端加网格再单开任务。
  - 坐标 y 映射抽成纯函数（如 `ScoreboardTrendChartGeometry.yPosition(score:maxScore:plotHeight:padding:)`），在 `RecordSegmentPhase2Tests.swift` 测 `maxScore = 0` 和极值边界不越界、最高分给顶部留白。

---

### E. 九球四人竖屏面板内部紧凑参数（F2/F3/F4 之外的增量）（本版修，批次 3）

- **已统一、无需再改**：底栏总高公式 `48 + 12 + max(12, bottomInset)`；四人竖屏底部不重复叠安全区；5 个统计格短标签 `NineBallChaseKind.gridTitle`；四人竖屏顶部胶囊高 24、15 medium、仅 folk limit 非编辑态显示、`overlayTopInset + 4` 与首行 `topSafeInset + 28` 预留。
- **仍不同：统计条高度与字号随 `panelHeight` 的预算**
  - HOS `NineBallPlayerPanel.ets`（`@Param fourPortrait`）：
    - `useSingleRowPlayerChalkBar()` = `compactPortrait && !fourPortrait`（四人竖屏强制两行）；
    - `getPlayerChalkBarHeight()`：fourPortrait 且 `panelHeight < 260` 时，`panelHeight < 220 ? 56 : 68`；否则 `85`（两行高固定，不被内容固有高度撑大）；
    - 双行 label `maxFontSize(panelHeight < 220 ? 10 : 13)`（min 8），value 在 `panelHeight < 220` 时 **13**（否则 16）；
    - `getChaseNameTopPadding()`：fourPortrait 且 `panelHeight < 220` 时 `nameSafeTop + 2`；
    - 主分高度上限 `max(24, floor(available * 0.9))` 扩到四人竖屏。
  - iOS `jifen/Features/Scoreboard/Sports/Billiards/NineBallChaseScoreboardView.swift:1053-1250`：
    - `compact = usableHeight < 340 || width < 230`；label 固定 13、value 16；cell `minHeight: compact ? 33 : 40` 外再叠 vertical padding（3/5），两行外高约 **78~100**，无 56/68/85 总高封顶档；
    - 名字顶距无 `panelHeight < 220` 时 `topSafeInset + 2` 特判；
    - 主分按 `scoreArea.size.height * 0.85` 自适应。
- 建议改法：
  - 在 iOS 侧抽一个纯函数配置（放在 `BilliardsTokens.swift` 或 `NineBallChaseScoreboardView` 静态 helper，返回 `(barHeight: CGFloat, labelFont: CGFloat, valueFont: CGFloat, rowVerticalPadding: CGFloat, nameTopExtra: CGFloat)`）：
    - `panelHeight < 220` → 总高 56、label 10（`minimumScaleFactor` 最小到 8）、value 13、行 vertical padding 压小（使 `2*(内容高 + 2*padding)` 不超出 56，必要时 cell `minHeight` 设为 nil/固定值并收紧 padding）、名字顶部额外间距用 2；
    - `220 <= panelHeight < 260` → 总高 68、label 13、value 16（HOS 该档 label max 13、value 16）；
    - `panelHeight >= 260` → 总高 85、label 13、value 16。
  - 把 `chaseStatRow` 的 cell `minHeight` / `.padding(.vertical, ...)` 改为按此配置计算，使两行总外高尽量贴合 56/68/85（SwiftUI 里可用 `.frame(height: ...)` 或固定总 `VStack` 高度约束，别只改 `minHeight` 又被内容撑超）。确认 `panelHeight` 参数在四人竖屏 cell 处能拿到（用半区 `GeometryReader` 的 height）。
- 测试：在 `ScoreboardCatalogTests.swift` 末尾已有的 `NineBallFourPortraitLayoutTests` 类中补纯函数断言（`panelHeight = 200 / 240 / 300` 三档的总高 56/68/85 与字号档），并在模拟器上跑通该类全部用例。

---

### F. 手表本地入口与联动项目范围

1. **F1：手表首页少 5v5 常规篮球与 3x3 篮球两个本地入口 —— ⏭️ 下一版 TODO（3.7.1 或 3.8），本版不处理**

   > **状态（2027-01-02 用户拍板）：本版不处理，作为下一版（3.7.1 或 3.8）TODO 整体顺延。**
   > - 用户原话口径：**「这就 mark 一下，不处理了……就当成所有用户都会自动升级。这个作为下一版的 todo 吧，3.7.1 或者 3.8。」**
   > - 接手 Agent 本版**禁止**修改 `jifenWatch Watch App` 的 `WatchHomeItem`、路由、`WatchBoardBindings`、`WatchSportRegistry` 或新增手表篮球视图；也**不用**单独去改 `WatchHomeTabView.swift:6` 的注释（避免下一版做篮球时产生无意义冲突，注释随下一版整套功能一起更新）。
   > - 下一版（3.7.1 / 3.8）若决定做手表常规篮球，需要一次做完整套（不是只加首页图标）：5v5 与 3x3 篮球本地计分视图、本地 Setup 路由（含 3x3 规则）、快照/持久化、以及是否支持手机→手表篮球联动的范围决策，并同步修正 `WatchHomeTabView.swift:6` 过期注释与 `docs/watch-sport-support-matrix.md`。

   - 原始核查证据（备查，不执行）：
     - HOS `wearable/src/main/ets/pages/home/WatchHomeTab.ets:27` 共 **25 项**（含 `basketball`、`three_basketball`），有本地 `WatchBasketballScore.ets` 与 `WatchDualSportSetupPage` 路由（`:411-414`）。
     - iOS `WatchHomeItem` 共 **23 项**，恰好只少这两项；其余 23 项完全一致。iOS 路由/`WatchSportRegistry.swift:46-69` 只有 `basketballTraining`（投篮训练），无常规篮球。
2. **已确认一致的手表项（排除误报）**
   - iOS 手表本地 21 分「每 5 分换发」开关**存在**：`jifenWatch Watch App/Views/WatchSportsSetupView.swift` 有 `if draft.pointsPerSet == 21 { Toggle(NSLocalizedString("ping_pong_serve_every_five"), isOn: $draft.pingPongServeEveryFive) }`；`WatchSetupModels.swift` 也做了 `pointsPerSet == 21` 归一。与 HOS `WatchDualSportSetupPage.ets` 一致。（早先 grep `Every5` 漏了 iOS 的 `EveryFive` 命名。）
   - 手表台球此前的 P1/P2 差异（联动九球误判 v1、让杆翻倍、斯诺克 `maxFrames`/`maxSets`、手表黑八减局/换边）**已由并行会话修复**并跑通测试（工作日志：`JifenCore` 621/621、Watch 196/196、手机端相关套件通过）。本轮未重跑，**不要按旧报告重做或“修复”已修好的代码**。

---

### G. 开局与工具弹窗细节、麻将提示文案（G1–G3 本版修，G4 仅观察）

1. **G1：网球/羽毛球站位确认弹窗两处小差异**（本版修，批次 3；iOS `jifen/Features/Scoreboard/Sports/Badminton/BadmintonOpeningCourtDialog.swift`）
   - `nextGame` 时顶部「换边」按钮：iOS 在 `headerRow` 的 `if !tennis` 分支内用 `.disabled(nextGame).opacity(nextGame ? 0 : 1)`，透明但仍占 HStack 宽度。HOS 用 `Visibility.None` 彻底移出布局。
     - **改法**：把顶部换边按钮外层条件从 `if !tennis` 改为 `if !tennis && !nextGame`（与 iOS 底部「上一步」按钮 `:345` 附近已有的 `if !nextGame` 写法一致）。改后确认 `headerRow` 在 `nextGame` 下提示文本自动占满且不挤压。
   - 场地高度：iOS `body`（`:62-63`）`compact = proxy.size.height < 380`、`courtHeight = compact ? 108 : 138`；HOS 改为固定 **140**。差值很小。
     - **改法**：常规高度可直接对齐 140（`compact ? 108 : 140` 或保持 138 也可——优先把差异极小且不影响测试断言的 `courtHeight` 对齐为 140；若已有布局测试断言 138 则同步评估），外层已有 `ViewThatFits(in: .vertical)` 回退 `ScrollView`（`:78-85`）防溢出，保留不动。
   - 已对齐、勿动：网球高亮公式、`tennis_opening_hint`、红 0/2 蓝 1/3 槽位、网球隐藏换边按钮、图标与底图、`doublesOpeningSport` 映射。
2. **G2：九球首局开球选人弹窗无内部滚动与高度上限**（本版修，批次 3）
   - iOS `jifen/Features/Scoreboard/Sports/Billiards/Shared/BilliardsOpeningBreakerDialog.swift`：`body`（`:32-65`）直接把 `choicesContent` 放进固定 `maxWidth: showTeams ? 380 : 340` 卡片，无 `ScrollView`/`maxHeight`。
   - HOS `NineBallOpeningBreakerDialog`：`buildChoices` 包内部 `Scroll`（`flexShrink(1)`），结果页外层不套 `Scroll`。
   - 改法：参考 iOS 其他 Setup 弹窗做法——只给选人分支 `choicesContent` 套 `ScrollView`（结果页不要整个套 `ScrollView`，避免按钮跟着滚走或双重滚动），并用 `AdaptiveSetupDialogLayout` 或 `.frame(maxHeight: ...)`（相对视口高度上限，如 `min(520, proxy.size.height * 0.85)`，可参考同目录其他弹窗已有的高度写法保持风格一致）约束卡片最大高度，保证底部确认按钮固定可见。注意外层 `ScrollView` 不要给内层按钮手势带来滚动冲突（按钮点击在 `ScrollView` 内正常）。
3. **G3：麻将非普通胡番数提示 `mahjong_total_fan_hint`**（本版修，批次 1/3 均可，key 在 0.4 统一加）
   - HOS `MahjongFormState.mahjongEffect`：`if (f.winKind !== MahjongWinKind.NORMAL) items.push(mahjongText('mahjong_total_fan_hint'))`（`请填含牌型的总番数`）。
   - iOS：`MahjongFormState.swift` 的 `mahjongEffectText` 在 `winKind != .normal` 时只展示胡牌方式标签，没有这条提示。先读 `mahjongEffectText`（约 `:354-435`）中 `winKind` 分支拼接 items 的位置，用同一套 `NSLocalizedString`/本地化 helper 在 `winKind != .normal` 分支 append `mahjong_total_fan_hint`。
   - 注意排除假差异：HOS 短 key（`mahjong_stale_table_error` 等）与 `mahjong_discard_win` 的文案 iOS 已等价（「同时退还上一笔补杠分」「点炮胡」），**不要改**这些 key。
4. **G4：弹窗 `maxHeight` 口径（仅观察，本版不改）**
   - HOS 多个 Setup 弹窗改「中间 `Scroll` + 固定底钮 + `maxHeight: '88%'`」；iOS 已用 `AdaptiveSetupDialogLayout(maxHeight:)` + 内容滚动（如 `ShotTrainingSetupDialogView.swift:52-58`），默认上限 `SetupTokens.maxHeight = 680`（`SetupTokens.swift:127`）。本版不动，仅后续在 iPad 竖屏实测时留意最大高度观感。
   - HOS `MultiScoreboardStyleDialog` / `NineFolkDialog` 本轮是撤销自己的宽屏紧凑特判（回归 iOS 常规样式），`CasualGameSetupDialog` 合并嵌套滚动 + 样式行固定底钮上方是第五轮已对齐项——**iOS 一律不用跟着改**。

---

## 三、已对齐 / 鸿蒙反向追 iOS / 有意差异清单（防止重复返工）

| 项目 | 结论与证据 |
|---|---|
| 乒乓 21 分「每 5 分换发」规则与记忆 | 统一 `target == 21 && every5 ? 5 : 2`、20 平后每分换发；跨端 wire key `pingpongServeEvery5`。iOS `SetupChoices.swift:25-27,57-59` 当前为 21 分记忆、非 21 分清 nil，`memoryChoice` 在 `initialSetup != nil` 时优先显式设置；小组 5 分开关限制已放开。手表两端也均有 21 分 Toggle。 |
| 减 1 分跨换边与红黄牌判罚 | iOS 用本局 replay 重放自动重算换边/轮转；乒乓判罚 `pingPongPenaltyStage` 与红牌罚分循环 `pointWon(opposite)` 自然累计多次换边事件，与 HOS `sides_exchange_reminder` 奇偶口径一致。剩余差异仅 `delta < -1`（A1）。 |
| 开局弹窗门控与使用说明延后 | iOS `ScoreboardEntryPresentation.openingPopupsAllowed` 覆盖 `RallyScoreboardView`（含桌上足球 `needsFoosballEnds` 换边确认）、`NineBallChaseScoreboardView`、`SnookerScoreboardView`、`PoolDoublesScoreboardView`、`PoolRabbitScoreboardView`，使用说明在 `waitForEntryTransitionToFinish()` 后再弹、关闭后才放行开局弹窗。HOS `ScoreboardEntryGate.ts` 是反向对齐 iOS。HOS `scoreboardEntryGate` 是全局单例（多板并存有重置隐患），iOS 环境注入实例更安全。 |
| 主分字号上限与实测收敛 | iOS `ScoreboardLayoutMetrics.swift:712-726` `scoreCeiling` 只取纵向约束，`ScoreSizeGroup`/`SharedScoreLabel` 同组实测取最小并挂在 10 处根视图；多人分页已有全名单公共上限 `pagedCommonScoreCeiling`。HOS `GroupScoreText`/`ScoreFitGroup` 等是追赶同一思路。唯一可选观察项：真机并排拉字号倍率滑杆抽查一次分组粒度差异。 |
| 战绩排名 `rank` 与三人台球拆表 | iOS `RecordStandings.rankRecordPlayers`（共享 1,1,3、`winnerIds` 打破头名并列标 `decided`）与 HOS 一致。`ThreeTotalsTable` 双端都在 `isRanked`（`five && playForSecond`）时拆 `places` + `shots` 两表且 `shots` 均 3 列自洽（仅表头用词 `trio_*_label` vs `record_pool_*`、字号 13 vs 14 微差，不必为这点改 44 语言文案）。 |
| 双打记录与 PairLog | iOS 已有 `A1/A2/B1/B2` 席位码、`nextSeat` 推断、`pair_correct`/`record_pool_opponent_breaks`；`segmentNameLines` 范围与 HOS 兼容。 |
| 提前结束写入字段 | iOS `MatchEndSession.applyingEarlyFinish` 已写全字段；手机/手表联动 `.finish manualEnd: true` 双端均按主动结束保存、不写 `endedEarly`，一致。剩余仅旧/外部记录读取兜底（B5）。 |
| 麻将云端 `playerCount` | iOS `PersonalRecordAdapter.swift` 早已写 `if game != .mahjong { extra["playerCount"] = players.count }` 并对麻将做 `seats` 回退；HOS 本轮反向对齐。 |
| 小组（Group Match）支持 | iOS 不强行做完整小组体系；iOS 工作区小组 5 分开关支持不列为强制对齐缺口。 |

### 有意平台差异（建议保持）
- iOS 麻将走原生实现（旧“WKWebView 唯一实现”结论已废止）。
- 手机–手表硬件绑定各自生态内配对，不存在 iPhone 配 HOS 手表。
- 各语言文案 key 命名体系不同，只要译文等价就不强行改 key 名。
- 九球 `chaseTitle` 与 `gridTitle` 分离，保留 `chaseTitle` 不动以免污染 44 语言 `source_hash`。
- 默认用户会自动升级到新版本（本次 A3、F1 顺延下一版的决策前提）。

---

## 四、并行协作与验证风险（接手 Agent 必须知悉）

1. **`SetupChoices` 口径被反复回写，当前版本未重跑测试**
   - 13:09 曾被改为“新局一律清 nil”，13:17 恢复为用户决定的“21 分记忆、非 21 分清 nil”。13:35 复核 `SetupChoices.swift` mtime `13:17:02`（`:25`、`:57` 条件正确）、`SetupChoicesTests.swift` mtime `13:17:07`（共 **10** 个 `func test`）。**这 10 个用例合并后尚未编译运行验证**。
   - 冲突文档：`docs/audits/ios-3.7-resume-2027-01-02.md:33` 仍写“新开局清除 5 分选项”。需要把文档口径统一为“21 分记忆、显式 `initialSetup` 优先”，避免后续并行任务再次按旧文档改回去。
2. **双端工作区巨大且并行写入频繁**：iOS 326 条、HOS 218 条状态，基线随时漂移。新增代码注释/测试方法时先 Read 文件尾部与目标类最新内容，避免把别人刚追加的测试函数覆盖掉。
3. **已知未注册测试孤儿文件**：`jifenTests/RecordStandingsAndAlignmentTests.swift` 不在 `project.pbxproj` 中（同理若看到其他磁盘上有但未注册的新测试文件，先 `grep <FileName>.swift jifen.xcodeproj/project.pbxproj` 再决定往哪写测试）。

---

## 五、接手 Agent 分步执行手册（按顺序执行，完成一批验证一批）

### Step 0：基线与 `SetupChoices` 检查（先做，预计 5–15 分钟）
1. `cd /Users/yangyang/Desktop/jifenqi/jifen-ios`；执行 `git branch --show-current && git status --short | wc -l` 记录起始状态（**不要做任何 git 写操作**）。
2. 重读 `SetupChoices.swift:18-65` 与 `SetupChoicesTests.swift`：
   - 若是「21 分记忆」口径：无需改生产代码，直接按 0.3 命令模板跑 `-only-testing:jifenTests/SetupChoicesTests`（10 个用例）并记录结果。
   - 若又被并行任务改成「新局清 nil」：不擅自覆盖，记录 `mtime` 和代码片段，继续执行下面 UI/协议批次，并在最终汇报中第一行提醒用户。
3. 跑测试前检查 `pgrep -fl xcodebuild`、选非隔离模拟器（避开 `475E324C-14F8-4707-8BF5-D378E1672ABA`）、复用指定 DerivedData、用 `test_artifacts.py` 管理批次并 `finish`。
4. **先把本地化 4 个新 key 一次性加好**（0.4 表格里的 `record_tied_players`、`record_decided_winner`、`rabbit_tied_first`、`mahjong_total_fan_hint`），跑通 `validate --all --require-reviewed` 和 47 个 `.strings` 的 `plutil -lint`。这样后续 B2/B3/G3 直接 `NSLocalizedString` 用即可，不用中途反复改 44 个文件。

### 批次 1：战绩顶卡与分享卡（B1、B2、B3、B4、B5）——纯 UI + 本地状态，无计分风险
1. **先改纯逻辑与模型层**：
   - B5：处理 `ScoreboardRecord` 的提前结束判定（含 `douniu.endReason == "early"`、不误判 rabbit 单局），修详情页 `overviewContent`/`overviewCard` 传 `suppressParticipantScores` 抑制斗牛重复比分。
   - B4：在 `RecordStandings.swift` 的 `RecordDetailLayoutHelper` 加 `fitRecordScores` 与 `segmentNameWidth` 纯函数。
   - B1/B2/B3：在 `RecordShareSupport.swift` 把顶卡头名/麻将摘要抽成可单测的纯数据模型（输入 `ScoreboardRecord` + `forShare`，输出名字文本/行数、头名标签文案、副标签文案、是否高亮、是否显示比分项），`scoreBlock` 按该模型渲染：
     - B1 非分享 `multiScoreboard` 不再空（画全员分数摘要或头名+全员列表，保证详情顶卡有比分）；
     - B2 分享多人按 HOS 头名卡逻辑（并列 N 人、`并列第一`/`同分指定胜者`、非完赛状态文本）；
     - B3 麻将 `players.isEmpty` 不画通用比分、2 人并列/全员平有对应文本（`record_tied_first`/`game_over_draw`）、meta 补 `mahjongHandsPlayed` 局数回退；
     - B4 `scoreBlock` 接入统一字号、`fitRecordScores` 极窄 `stacked` 分支、`segmentNameLines` 名字拆两行。
2. **补单测**：加到 `RecordShareTests.swift`、`RecordSegmentPhase2Tests.swift`、`ScoreboardRecordV4Tests.swift`（已在 `pbxproj` 注册的类里追加 `func test...`）。
   - 覆盖：非分享多人 `scoreBlock` 模型非空且含比分项；2 人并列、同分指定胜者 `decided`、非完赛三态文案 key；麻将 `players.isEmpty` 不产出比分项、全员平文案、meta 局数；`fitRecordScores` 正常/收缩/极窄 stacked；`douniu.endReason` 提前结束与 rabbit 不误判。
3. **验证**：跑 `-only-testing:jifenTests/RecordShareTests -only-testing:jifenTests/RecordSegmentPhase2Tests -only-testing:jifenTests/ScoreboardRecordV4Tests -only-testing:jifenTests/LocalizationIntegrityTests`。
4. **完成定义（DoD）**：上述测试全绿；`plutil -lint` 通过；未改 `LinkCore.swift` / Watch 篮球相关文件。

### 批次 2：协议与战绩列表（A1、A2、C1、C2、C3）
1. **A1**：改 `Packages/JifenCore/Sources/ScoreCore/s1/RallyMatch.swift` `adjustPoints` 负分支循环移除 `N` 个该方 `.pointWon` 后重放；在 `EditScoreGuardTests.swift` 加 `delta = -2/-5` 跨换发/20 平边界测试并与连续 `-1` 结果做 parity 断言。
   - 运行：`swift test --package-path Packages/JifenCore --disable-sandbox --filter EditScoreGuardTests`（建议随后不带 `--filter` 跑一遍 ScoreCore 相关全量或全包测试，确认其他 `adjustPoints` 测试未受影响）。
2. **A2**：只改 `CoScoringRoomRecord.swift:136-161` 的 `detailedAction`：补 `EDIT_SCORE` → `.scoreChanged`、`SCORE_SUBTRACT` 正 `scoreChange` 取负。**不改 `CoScoringBoardActionRows` 的线上 `actionType`**（除非按 A2 步骤 4 用单测复现出上游正 abs 丢负号问题并最小修）。测试放 `CoScoringProtocolTests.swift` 或 `ScoreboardRecordV4Tests.swift`。
3. **C1–C3**：改 `ScoreboardRecordPresentation.swift` 与 `RecentRecordsSectionView.swift`（`RecordListRow` meta 加麻将局数并支持换行、对阵分隔符改本地化 key、右侧比分加 `minimumScaleFactor`）。注意这两个列表被记录 Tab 和首页共用，检查 `RecordsTab` 调用处不用额外改动即可生效。
4. **验证**：跑 `jifenTests` 中 `CoScoringProtocolTests`、`ScoreboardRecordV4Tests` 及相关列表/展示测试（若 `ScoreboardCatalogTests` 中有引用 `ScoreboardRecordPresentation` 的断言，先搜索受影响测试类一起跑）。

### 批次 3：视觉参数与弹窗细节（D、E、G1、G2、G3）
1. **D**：`ScoreboardRecordDetailPage.swift` 的 `ScoreTrendChart` 补 X 轴居中标签、绘图区上下留白与图例底色卡片；先只读查 `jifen-android` 的 `RecordTrendChart` 确认是否有网格再决定是否画网格（默认不加）。坐标纯函数测试放 `RecordSegmentPhase2Tests.swift`。
2. **E**：`NineBallChaseScoreboardView.swift` 接 56/68/85 统计条高度档与矮面板字号档（`panelHeight < 220` label 10/value 13/名字顶距 +2），在 `ScoreboardCatalogTests.swift` 的 `NineBallFourPortraitLayoutTests` 补纯函数测试并跑该类全量。
3. **G1**：`BadmintonOpeningCourtDialog.swift` 顶部换边钮条件改 `if !tennis && !nextGame`；`courtHeight` 非 compact 档对齐 140（如无测试断言冲突）。
4. **G2**：`BilliardsOpeningBreakerDialog.swift` 的选人分支 `choicesContent` 套内层 `ScrollView` 并限制弹窗 `maxHeight`（结果页不套）。
5. **G3**：`MahjongFormState.swift` 的 `mahjongEffectText` 在 `winKind != .normal` 分支追加 `mahjong_total_fan_hint`；跑麻将表单既有测试（先按 `AGENTS.md` 用 Grep 定位测 `mahjongEffectText` 的测试类再定点读取/运行）。

### 收尾验收与汇报要求（给用户看的结论格式）
1. **全量复跑本轮触及的单测套件 + `LocalizationIntegrityTests`**；跑一次 `python3 scripts/localization/localize.py validate --all --require-reviewed`（记录是否有非本次 key 的并行 blocker，本次新增 key 必须 0 blocker）。所有 `test_artifacts.py` 批次正常 `finish`（失败的用 `--failed`）。
2. **自检未越界**：
   - `git diff --stat` 确认没有改到 `Packages/JifenCore/Sources/LinkCore/LinkCore.swift`（A3）和 `jifenWatch Watch App` 篮球相关文件（F1）；
   - 没有 `git commit` / `git push`（除非用户另行明确指示）；
   - 没有覆盖并行会话在 `SetupChoices.swift`、`pbxproj`、`.strings` 中的无关改动。
3. **最终回复用户格式**（符合用户偏好：结论先行 → 结果表 → 风险）：
   - 一句话结论：本版计划项修了几项、测试通过多少；A3（`scoreSemantics`）与 F1（手表篮球入口）已按要求标为下一版 3.7.1/3.8 TODO 未动。
   - 一张 Markdown 表：逐项列出「编号 / 改动内容 / 修改文件 / 测试类与通过数 / 状态」。
   - 单独列出未解决/需用户决定的风险（如 `SetupChoices` 若再被并行覆盖、A2 编码侧是否需跟安卓对齐、D 网格是否三端后续统一等）。

---

## 六、接手成果复核与 iPhone SE 2 验证记录（2027-01-02 14:10–14:22，独立验收）

- **复核范围与边界**：接手 Agent 已于 13:57–14:09 落盘本版 A1、A2、B1–B5、C1–C3、D、E、G1–G3 的全部生产代码与新增测试（均写入已注册测试文件/SwiftPM 测试文件）。顺延项 **A3（`LinkCore.swift`）未改动**（mtime 仍为 01:10）、**F1（Watch 常规篮球入口）未改动**（`WatchHomeTabView.swift` 未变）。`SetupChoices.swift` 仍为 13:17 的「21 分记忆」正确口径，未被再次覆盖。
- **复核新发现并顺手修复 1 处缺陷**：`RecordListPresentation.vsSeparator` 直接返回 `vs_separator`，但该 key 在 `en`/`zh-Hans` 值带空格而 44 个生成语言值不带空格（`fr="c."`、`ja="vs"`、`de="vs."`），直接拼接会生成 `红队c.蓝队` / `AvsB`。已在 `ScoreboardRecordPresentation.swift` 对 `vsSeparator` 做去首尾空白后统一补两侧单空格（空值兜底 `" vs "`），并在 `ScoreboardRecordV4Tests` 的既有用例补两条空格断言。
- **其他只读质量核验**：47 个 `.lproj/Localizable.strings` `plutil -lint` 全部通过；`localize.py validate --all --require-reviewed --check-resources` **44 个语言 blockers 总数为 0**（含 4 个新 key 与顺带用到的 `vs_separator`/`record_mahjong_hands`）；`readDouniuEndedEarly` 与 `extraData["douniu"]` 的字典存储格式匹配，rabbit 单局 `endedReason` 不误伤；`seatIndex` 与 `displayParticipants` 下标一致；HOS `SCORE_SUBTRACT` 线上编码未改，只补了 iOS 解码归一。
- **本机 SwiftPM 测试（A1）**：`swift test --package-path Packages/JifenCore --disable-sandbox --filter EditScoreGuardTests` → **9/9 通过**（含新增多点减分跨换发/20 平重放一致性、溢出拒绝不变更状态测试）。
- **iPhone SE 2 验证环境**：实体 iPhone SE（`<SE2_UDID>`）当时处于**离线**状态；隔离 SE2 模拟器（`475E324C`）属于另一并行任务，未触碰。选用非隔离的 iPhone SE 二代模拟器 **`iPhone SE 2 回归`（`B20E1ACA-570E-45AF-96D8-87DFFCC6C584`，iOS 27.2）**。
  - 首轮全量编译测试：8 套件 258 用例 0 失败。
  - 按用户要求做**关机重启 + 卸载 `com.douhua.jifen.ios` / 测试 App 后干净重装重跑**：`TEST SUCCEEDED`，**258 个用例、0 失败**（23.7s 执行时间，总耗时约 101s）。各套件：`CoScoringProtocolTests` 26、`LocalizationIntegrityTests` 42、`MahjongNativeTests` 19、`NineBallFourPortraitLayoutTests` 3、`RecordSegmentPhase2Tests` 23、`RecordShareTests` 14、`ScoreboardRecordV4Tests` 123、`SetupChoicesTests` 8（另 2 个 `testMahjongNativeSetup...` 属于同文件 `SetupTokenTests` 类，非本类用例）。所有新增测试方法逐一确认执行并通过；`SetupChoices` 的 21 分 5 球记忆与脏值清理测试通过。
  - 测试批次目录：`~/Library/Developer/jifen-ios-test-artifacts/runs/20270102T061456759873Z-se2-align-review`、`.../20270102T062004291375Z-se2-clean-rerun`（两个批次均已 `test_artifacts.py finish` 正常收尾，按保留策略保留）。跑完后模拟器停在干净主屏幕，App 为最新重装版本。
  - 备注：用户原先看到停在「多人计分（4人）」弹窗的是**另一台隔离 SE2（`475E324C`）**——其全量 `unit_r3` 已于 14:16 跑完通过（1850 用例 0 失败），随后被另一并行任务的交互式自动化脚本接管并停在弹窗等指令，与本次改动无关，本次未干预该并行进程。

### 实体 iPhone SE 2 真机补测结果（2027-01-02 14:23–14:33）

- 真机：实体 `iPhone SE`（`iPhone12,8`，iOS **27.2.1**，UDID `<SE2_UDID>`，有线连接，开发者模式已开、`passcodeRequired=false` 已解锁）。
- 预检：`xcodebuild build-for-testing`（team `X9VDZZL3C3` / `Apple Development` 自动签名）**BUILD SUCCEEDED**（3m13s），签名与 `.xctestrun` 产物正常，未污染真机。
- 按用户授权在真机上卸载旧版 `iScoreboard 3.7 (380)` 与旧 `xctrunner`，再执行 `test-without-building` 全新安装并运行：
  - 首次直接跑 8 套件时，`LocalizationIntegrityTests` 的源码资源表检查（`:709`/`:726` 读源码目录 `relativePath` 强解包）因真机沙箱没有 Mac 源码路径而 Fatal error 崩溃两次、中断测试进程；`ScoreboardRecordV4Tests` 的既有测试 `testCompletedMatchChineseResourcesUsePlayAnotherMatchWording`（`:2417`）同样因读 Mac 本地 `.strings` 路径而 `XCTUnwrap` 失败。**这两处均为测试读取宿主机源码路径的固有限制，非产品逻辑错误；按 AGENTS.md 未删改这些测试**（`LocalizationIntegrityTests` 42/42 已在 SE 2 模拟器验证通过，`testCompletedMatchChineseResourcesUsePlayAnotherMatchWording` 亦在模拟器 123/123 中通过）。
  - 随后跳过上述 43 个纯源码文件检查用例，在真机上对其余全部 7 个套件 + 相关用例重跑：`TEST EXECUTE SUCCEEDED`，**215/215 通过、0 失败**（`CoScoringProtocolTests` 26、`MahjongNativeTests` 19、`NineBallFourPortraitLayoutTests` 3、`RecordSegmentPhase2Tests` 23、`RecordShareTests` 14、`ScoreboardRecordV4Tests` 122、`SetupChoicesTests` 8）。
  - 测试批次：`~/Library/Developer/jifen-ios-test-artifacts/runs/20270102T062316897199Z-se2-physical-device`（已 `test_artifacts.py finish` 收尾）。真机上现在保留的是本次新编译安装的 Debug 包。

### 实体 iPhone SE 2 真机全量 UI 测试与失败复核（2027-01-02 14:52–19:00）

- **首轮全量 UI**（批次 `20270102T065217556686Z-se2-device-ui-full-2`，已 `finish`）：
  - 口径：`xcodebuild test -scheme jifen -destination platform=iOS,id=<SE2_UDID> -only-testing:jifenUITests`（自动应用 scheme 内 12 个截图/审计类 `SkippedTests`）。首次触发因未开 UI 自动化超时（需用户在真机手动输锁屏密码开启一次），开启后于 14:57 自动开跑、17:48 结束。
  - 结果：**Executed 322 tests，17 skipped，43 failures（262 通过）**。重点回归套件表现良好：`MultiScoreRegressionUITests` 3/3、`GroupMatchSetupUITests` 11/11、`GroupBilliardsUITests` 5/5、`RecordShareFlowUITests` 2/2、`RecordRecapUITests` 5/6（1 跳过）。
  - 失败分布：`GroupRedesignUITests` 28 个、`MainFlowUITests` 13 个、`RemodelFocusUITests` 1 个、`ZhHantSmokeUITests` 1 个。对照并行模拟器同口径全量（24 失败）：14 个两端共同失败；29 个真机独有主要是首次相机权限 TCC 弹窗（`kTCCServiceCamera-alert`）未被自动点击允许引发的连环点击失败，以及首次开启自动化后的偶发元素查询问题。
  - 自动化改进：在 `GroupRedesignUITests.setUpWithError` 挂载 `installSystemPermissionAllowMonitor()`（`addUIInterruptionMonitor` 匹配「允许/Allow/好/OK」并点击），避免权限弹窗拦截后续点击、无需响铃或人工值守；`jifenUITests/jifenUITests.swift` 不在 `jifenUITests` target 编译成员内（仅主 App target 使用文件夹同步），临时加入的 extension 已完全还原。
  - 后续收窄（23:06）：仅在游客小组打开扫码器至关闭期间，识别系统相机请求 `kTCCServiceCamera-alert` 和精确的「允许」或「Allow」。下文真机复跑记录对应收窄前的代码。
  - 并行小需求（Onboarding 手机模型挖孔贴边）：定位 `jifen/Features/Onboarding/FirstRunPractice.swift` 手机外框胶囊左边缘原在外框左起 `4pt`，比 `.padding(5)` 的内屏左边缘还靠外 `1pt` 压在中框上；已对齐安卓 `OnboardingScoreboard` 与鸿蒙 `FirstRunGuide.PhoneNotch` 改为 `Capsule().fill(.black).frame(width: 4, height: 22).offset(x: 5, y: 6)`。未中途打断测试，已随后续重跑构建装入真机。
- **43 个失败补跑（v2）**（批次 `20270102T095224088884Z-se2-device-ui-retry43-v2`，已 `finish`）：
  - 结果：**Executed 43 tests，32 通过、11 失败**。恢复的 32 个含：全部 28 个小组用例中的 24 个、网页容器 `in_app_web_page`、3 个九球布局用例、左下返回键、设置数字方块浅色/深色、推送遮罩手势等。这证实大部分首轮失败是相机弹窗连锁或源码并行改动中途编译导致的瞬时问题。
  - 仍失败的 11 个逐一根因核查（基于 xcresult 录屏末帧、UI hierarchy `.txt` dump 与日志逐步操作核对）：
    1. **7 个乒乓 Setup 用例同一根因**（`testPingpongServeOptionsFloatAndReopenWithoutResizingSetup`、`testPingPongSinglesNameEditAndScoringGestures`、`testScoreboardUsageHintSupportsFirstEntryAndMenuReopen`、`testStartingAnotherMatchOpensScoreboardWithoutConfirmation`、`testVoiceMediaVolumeHintOnEntryAndNoHintWhenDisabled`、`testRemodeledScoreboardsOpenAndShowBackControl`、`testTableTennisKeyPointBadgeUsesTraditionalTerm`）：失败时截图均显示「播报发球方 / Announce server」`.popover` 弹着且语音播报为 ON；该模态气泡把背景 `sports_setup_start` 屏蔽出无障碍树（肉眼可见按钮但 `exists=false`），或直接令 `!setup_announce_server_toggle.exists` 断言失败。触发链：并行 Agent `VOICE-FIRST`（17:27）只删了 `.onAppear` 自动弹窗，漏了 `.onChange(of: draft.voiceAnnouncement)` 中的 `showServePopup = true`；本批补跑 **17:52 开始编译**吃到旧版，进入 Setup 恢复语音记忆或双打切单打 `restoreMode` 恢复单/双偏好时产生 `voiceAnnouncement` 的 `false→true` 跳变从而自动弹出。并行 Agent `VOICE-R2`（**17:57** 落盘，`SportsSetupMatchFeatures.swift:183-186` 改为仅 `!enabled` 时收起、`toggle()` 主动开启才弹出）已修复该触发源，补跑编译时尚未包含。
    2. **3 个 `testHomeScanner...` 返回首页找不到 `main_tab_0`**：UI hierarchy dump 显示底部 `TabBar` 实际已恢复显示、`首页` 按钮存在且 `Selected`、`home_scan_button` 存在；只是 iOS 27 下 `MainTabView` 的 `.tabItem { Label(...).accessibilityIdentifier("main_tab_0") }` 标识未继承到系统 `UITabBarButton`。且小组页截图证实 TabBar 确实隐藏（产品行为正确）。原 `GroupRedesignUITests.assertMainTabBarHidden` 仅查 `main_tab_` 前缀存在「空转恒过」盲区；已在测试侧修复：隐藏断言同时校验系统 `app.tabBars.buttons` 无可点击项，`returnFromScannedGroupToHome` 优先查 `app.tabBars.buttons["首页"]` 并回退 `main_tab_0`。
    3. **1 个 `testGuestLoginReturnsToGroupWithoutAutomaticallyJoining`**：录屏末帧显示已正常进入「账号密码登录」半屏页，点击密码输入框时 XCUITest 内部报 `Failed to determine whether continuity display is enabled` 并产生 Spindump 挂起约 95 秒后超时，属测试守护进程/系统服务异常而非业务断言失败，单独重跑复核。
- **11 个剩余失败最终真机复核（全过）**（批次 `20270102T102234796874Z-se2-device-ui-retry11-v3`，已 `finish`）：
  - 基于包含 `VOICE-R2` 的最新源码增量编译（`TEST SUCCEEDED`）并运行上述全部 11 个用例（含我们修正后的 `GroupRedesignUITests` 3 个扫码 + 1 个游客登录）：**Executed 11 tests, with 0 failures（11/11 通过，耗时 510.9s）**，批次已 `test_artifacts.py finish` 正常收尾。
  - 至此首轮全量 UI 的 **43 个失败全部闭环清零**（43 个全部在真机复测通过）：其中相机权限自动允许监控 + 重跑消除了绝大部分连锁失败；并行 Agent 的 `VOICE-R2` 生产修复消除了语音播报浮层非主动弹出导致的首点拦截/按钮屏蔽（建议后续在下次全量回归中保留观察）；测试侧修正了 `in_app_web_page` 容器查询（并行 Agent）和 `GroupRedesignUITests` 的 TabBar 按钮查询与隐藏校验。所有测试批次未 `commit`、未 `push`，当前真机内安装的 Debug 包已包含 VOICE-R2 与 Onboarding 挖孔 `offset(x: 5, y: 6)` 修正。
