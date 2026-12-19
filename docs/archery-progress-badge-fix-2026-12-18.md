# 射箭「第 N 局 · 箭数 x/6」进度徽标修复报告（2026-12-18）

## 一、缺陷与根因

确认缺陷（报告 #5）：
- iOS 计分板缺少「第 1 局 · 箭数 x/6」进度徽标，需与 Android 对齐；
- Android 退出重进房间 / 恢复快照后徽标丢失，需从快照正确恢复。

### iOS
- 上一轮工作区改动已在 `ArcheryMiddleLayer` 顶部加入徽标（`archery_progress_badge`），徽标读取 `viewModel.match`；本地、房间房主、房间加入端三条路径都通过 `installRoomMatch` 把房间快照状态写回会话状态，`ArcherySessionStore` 为 `@Observable`，徽标随箭数推进刷新（已核对代码链路）。
- 本轮补齐的缺口：徽标文案原先只有「第 N 局 · 箭数/总数」，缺「箭数 / Arrows」标签，与 Android 格式不一致；已对齐为「第 N 局 · 箭数 x/y」。

### Android
- 主计分板徽标读取本地会话 `uiState`；双轨项目快照（`archery-dual-v1`）与本地草稿 `extraData` 都已保留 `currentSet / arrowsLeftThisSet / arrowsRightThisSet / arrowsPerSet`（代码核对 + 回归测试覆盖）。
- 真正导致「重进后徽标丢失」的根因：投屏/项目帧在投影 `sportState` 时，archery_dual 白名单原先只保留 `archeryCurrentShooter`，把 `archeryArrowsLeftThisSet / archeryArrowsRightThisSet / archeryArrowsPerSet` 过滤掉了；帧在重连/重进被重新投影后，徽标所需箭数字段缺失，遂渲染为空。工作区 `DisplayState.kt` 白名单已补入这三个箭数字段（属既有未提交改动，本轮保留未回退），并补了投影回归测试锁定。

## 二、改动文件（绝对路径）

### 本轮直接修改
iOS：
- `/Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/Display/ScoreboardDisplayState.swift`
  - `ArcheryDisplayProgress.text(...)` 改为三段式本地化格式：`第 N 局 · 箭数 x/y`（抢七仍走「决胜箭 · 第 N 轮」分支）。
- `/Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Resources/en.lproj/Localizable.strings`
- `/Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Resources/zh-Hans.lproj/Localizable.strings`
- `/Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Resources/zh-Hant.lproj/Localizable.strings`
  - 新增键 `record_recap_archery_arrows_format`：en `Set %d · Arrows %d/%d`；简中 `第 %d 局 · 箭数 %d/%d`；繁中 `第 %d 局 · 箭數 %d/%d`。

Android（仅测试，生产代码改动为既有未提交基线，已保留）：
- `/Users/yangyang/Desktop/jifenqi/jifen-android/app/src/test/java/com/douhua/jifen/cloudsync/DisplayStateContractTest.kt`
  - 新增 `archery_displaySportState_preserves_progress_badge_fields`：断言投影后保留 `currentSet / archeryCurrentShooter / archeryArrowsLeftThisSet / archeryArrowsRightThisSet / archeryArrowsPerSet`，未知字段被丢弃。
- `/Users/yangyang/Desktop/jifenqi/jifen-android/shared-core/src/test/java/com/douhua/jifen/scoreboard/presentation/runtime/ArcheryBoxingCollaborativeScoringTest.kt`
  - 新增 `archery_project_snapshot_restores_progress_badge_fields_after_reentry`：构造局中状态 → 编码进项目快照 → 用全新本地会话 `restore`，断言 `currentSet / arrowsLeftThisSet / arrowsRightThisSet / arrowsPerSet` 完整恢复。

### 既有未提交基线（核对后保留，未回退）
iOS：
- `jifen/Core/CloudSync/DisplayStateWireCodec.swift`：archery_dual 白名单补入箭数字段。
- `jifen/Core/CloudSync/NativeRoomCourtRules.swift`：archery 分支 `metadata.merge(ArcheryDisplayProgress.sportState(match))`。
- `jifen/Features/Display/ScoreboardExternalDisplayView.swift`：archery_dual 顶部标题返回进度文本。
- `jifen/Features/Scoreboard/Sports/Archery/ArcheryScoreboardView.swift`：徽标挂载 + `syncSportStateProvider` 用 `ArcheryDisplayProgress.sportState`。
- `jifenTests/CoScoringS1ProtocolTests.swift`：`testArcheryRoomProgressSurvivesTwoArrowsAndDisplayWire`。

Android：
- `app/src/main/java/com/douhua/jifen/display/model/DisplayState.kt`：archery_dual 白名单补入 `archeryArrowsLeftThisSet / archeryArrowsRightThisSet / archeryArrowsPerSet`。
- `shared-core/src/main/java/com/douhua/jifen/scoreboard/presentation/runtime/ArcheryBoxingCollaborativeScoring.kt` 等并行改动未触碰。

## 三、测试命令与结果

环境：本机无系统 Java，Android Gradle 使用 Android Studio 自带 JBR：
`export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"`，`export ANDROID_HOME="/Users/yangyang/Library/Android/sdk"`。

| 测试 | 命令 | 结果 |
| --- | --- | --- |
| JifenCore | `swift test --package-path Packages/JifenCore`（在 `jifen-ios/Packages/JifenCore`） | 497 tests / 47 suites，全部通过 |
| iOS jifenTests（archery 协议类） | `xcodebuild test -project jifen.xcodeproj -scheme jifen -destination "id=67D38089-73B4-499E-9893-76396EAB2AFF" -derivedDataPath /Users/yangyang/Library/Developer/Xcode/DerivedData/jifen-btwtyulgjunvbdbximmrguxuofcx -only-testing:jifenTests/CoScoringS1ProtocolTests` | 22 tests，0 失败；`testArcheryRoomProgressSurvivesTwoArrowsAndDisplayWire` = Passed |
| Android shared-core | `./gradlew :shared-core:testDebugUnitTest` | 264 tests，0 失败；archery 协同 4 例通过（含新增恢复回归） |
| Android app 投影契约 | `./gradlew :app:testOfficialDebugUnitTest --tests "com.douhua.jifen.cloudsync.DisplayStateContractTest"` | 57 tests，0 失败；含新增 archery 投影测试 |
| Android app 射箭引擎 | `./gradlew :app:testOfficialDebugUnitTest --tests "com.douhua.jifen.scoreboard.archery.ArcheryMatchEngineTest"` | 8 tests，0 失败 |

备注：score-engine 模块内没有 archery 单测；射箭引擎测试位于 app 模块。`plutil -lint` 校验 en/zh-Hans/zh-Hant 三份 Localizable.strings 均通过。

## 四、仍需真机 / 真实房间验证点

1. **房间协作房主 + 加入端实时同步**：记几箭、推进到第 2 局后，加入方徽标局号 / 箭数实时跟随；退出房间再加入，徽标按快照正确恢复（房间内实时同步属 P0 专项，由并行流程处理）。
2. **本地草稿重进**：退出计分板再从比赛记录进入，徽标箭数 / 局数从草稿 `extraData` 正确恢复。
3. **投屏 / 外部显示板**：重连房间后投屏板徽标仍显示「第 N 局 · 箭数 x/y」，箭数不被投影过滤。
4. **抢七（5:5）**：徽标切换为决胜箭轮次，不显示普通箭数进度。
5. **多语言**：新增「箭数 / Arrows」标签在 en / 简中 / 繁中正常；其余语种当前回退英文格式，需按 `scripts/localization` 流程补目录后再生成。

## 五、约束遵守

- 未执行 git commit / stash / checkout / reset；既有未提交改动全部保留。
- 未修改被并行占用的文件（NativeRoomProjectBridge.swift、CoScoringRoomViews.swift、CoScoringBasketballBridge.swift、CoScoreS1Protocol.swift、DoublesRotation.swift 等）。
- 未改动其他待产品确认的展示差异；拳击底部回合小分按确认不处理。
