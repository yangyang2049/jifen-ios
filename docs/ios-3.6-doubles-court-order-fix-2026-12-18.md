# 双打站位缺陷修复核对报告（羽毛球 / 乒乓球 / 匹克球双打）

日期：2026-12-18
范围：仅双打右侧蓝队上下站位两端相反这一项；其余缺陷由并行任务处理。
分支：`3.6`（工作区改动均保留，未 commit / stash / checkout / reset）。

## 1. 缺陷口径（产品已确认）

- 默认站位：红 A 上 / 红 B 下，蓝 A 上 / 蓝 B 下。
- 加入端（iOS 加入 Android 房间、Android 加入 iOS 房间）必须与发起端镜像一致，不得出现蓝队上下相反。
- 涉及三类：羽毛球双打、乒乓球双打、匹克球双打。

## 2. 根因

1. **房间内误用了单机板的右场区对角镜像。** 匹克球单机板右半区需要按“右区对角”翻转上下行；该镜像被带进协同房间两端。房间内两端各自重建轮换/投影时，右半区（蓝队）被多翻一次，表现为蓝 A / 蓝 B 上下与发起端相反。
2. **羽毛球开场确认的站位互换未随 wire 送达加入端。** 本机弹窗确认的红/蓝队上下互换只落在本地轮换状态；S1 `settings` 没有携带 `openingTeam0CourtOrderSwapped` / `openingTeam1CourtOrderSwapped` / `confirmedBadmintonOpeningCourt`，加入端按默认基线重建，两端站位相反。
3. **两条展示路径口径不一致。** S1 桥接板（`RallyScoreboardView`）与房间权威投影（`NativeRoomCourtRules.displayPlayers`）对匹克球右区镜像的取值需要统一为：房间内不镜像。

## 3. 改动文件（绝对路径）

### iOS —— 生产代码（工作区既有改动，本次核对确认覆盖三类）

- `/Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/CoScoreS1Protocol.swift`
  - `CoScoreS1Settings` 增加 `openingTeam0CourtOrderSwapped` / `openingTeam1CourtOrderSwapped` 可选字段。
  - 编码：badminton 轮换把两队开场上下互换标记与 `confirmedBadmintonOpeningCourt` 写入 `settings`。
  - 解码：badminton 双打在缺少 doubles 快照（对端为 Android）时，按 settings 里的红/蓝互换重建轮换；`decodeSettings` 读取互换标记。
  - `doublesPlayers(...)` 增加 `mirrorsPickleballRightCourt` 参数透传到 `RallyDoublesDisplayState.resolve`。
- `/Users/yangyang/Desktop/jifenqi/jifen-ios/Packages/JifenCore/Sources/ScoreCore/s1/DoublesRotation.swift`
  - `RallyDoublesDisplayState.resolve` 增加 `mirrorsPickleballRightCourt` 参数；匹克球右半区对角翻转仅在该参数为真时生效。
- `/Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/NativeRoomCourtRules.swift`
  - `displayPlayers(_:)` 房间权威投影传 `mirrorsPickleballRightCourt: false`（匹克球/桌式足球房间投影不做右区镜像）。
- `/Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Features/Scoreboard/Sports/Rally/RallyScoreboardView.swift`
  - 两处 `resolve` 调用传 `mirrorsPickleballRightCourt: !store.collaborativeMode`：协同房间内不镜像，单机板保留既有右区对角镜像。
- `/Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/CloudSync/DisplayStateWireCodec.swift`
- `/Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Core/Display/ScoreboardDisplayState.swift`
- `/Users/yangyang/Desktop/jifenqi/jifen-ios/jifen/Features/Display/ScoreboardExternalDisplayView.swift`
  - doubles 槽位 / 人名与外部显示状态的对齐（工作区既有改动，与本缺陷的站位行口径一致）。

### iOS —— 本次补充的测试

- `/Users/yangyang/Desktop/jifenqi/jifen-ios/jifenTests/CoScoringS1ProtocolTests.swift`
  - 新增 `testDoublesWireRoundTripKeepsHostDefaultOrderOnJoiner`：羽毛球 / 乒乓球双打编码→解码后，左半区红 A 上 / 红 B 下，右半区蓝 A 上 / 蓝 B 下。
  - 新增 `testBadmintonJoinerMirrorsConfirmedOpeningCourtOrder`：发起端确认蓝队互换后，加入端解码显示蓝 B 上 / 蓝 A 下。
  - 强化 `testPickleballRoomProjectionKeepsBothTeamsRowsAfterChangingEnds`：按人名逐槽位断言换边前后 A/B/C/D 的上下行（蓝 A=C 上、蓝 B=D 下）。
  - 新增私有辅助 `rallyDoubles(of:)`。

### Android —— 对齐实现（工作区既有改动，本次核对结论：与 iOS 口径一致，未再修改）

- `/Users/yangyang/Desktop/jifenqi/jifen-android/app/src/main/java/com/douhua/jifen/screen/score/sports/S1DoublesDisplayMapping.kt`
  - `resolveDisplayedBadmintonDoublesNames` / `resolveScreenDoublesNames` / 改名处理器增加 `roomCourtOrder` / `mirrorRight`；房间内（`coActive`）取消右半区对角镜像，badminton 互换取 `team1/team2PositionsSwapped`。
- `/Users/yangyang/Desktop/jifenqi/jifen-android/app/src/main/java/com/douhua/jifen/screen/score/sports/BadmintonDoublesPresentation.kt`
- `/Users/yangyang/Desktop/jifenqi/jifen-android/app/src/main/java/com/douhua/jifen/screen/score/sports/S1DualSideScoreRouteScreen.kt`
- `/Users/yangyang/Desktop/jifenqi/jifen-android/app/src/main/java/com/douhua/jifen/screen/score/sports/S1ProjectDisplay.kt`
- `/Users/yangyang/Desktop/jifenqi/jifen-android/app/src/main/java/com/douhua/jifen/screen/score/sports/PickleballScoreRouteScreen.kt`
- `/Users/yangyang/Desktop/jifenqi/jifen-android/app/src/main/java/com/douhua/jifen/screen/score/sports/CourtSportProjectDisplay.kt`
- `/Users/yangyang/Desktop/jifenqi/jifen-android/shared-core/src/main/java/com/douhua/jifen/scoreboard/presentation/runtime/S1CollaborativeScoring.kt`
  - 房间视图解析与预览；`S1ProjectScorePreview` 携带 settings 供站位口径使用。
- 测试：`app/src/test/java/com/douhua/jifen/screen/score/sports/BadmintonOpeningCourtRotationTest.kt`、`app/src/test/java/com/douhua/jifen/scoreboard/pickleball/PickleballDoublesDisplayTest.kt`。

## 4. 三类双打覆盖核对结论

| 项目 | 羽毛球双打 | 乒乓球双打 | 匹克球双打 |
| --- | --- | --- | --- |
| 房间内默认站位 | 红 A 上/红 B 下，蓝 A 上/蓝 B 下 | 同左 | 同左 |
| 右半区镜像 | 房间内不镜像 | 房间内不镜像（`mirrorRight=false`） | 房间内不镜像（`mirrors=false`） |
| 开场互换同步 | settings wire 编码/解码闭环 | 无上下行互换概念，只传花名册人名顺序 | partnersSwapped 由动作回放推导；换边只换左右队，不翻队内行 |
| 加入端口径 | 按发起端基线重建并镜像 | 与发起端花名册顺序一致 | 与发起端花名册顺序一致 |

## 5. 测试命令与结果

### JifenCore（本机可跑）

```bash
swift test --package-path /Users/yangyang/Desktop/jifenqi/jifen-ios/Packages/JifenCore
```

结果：**497 tests passed，0 failures**（47 suites）。

### jifenTests（使用隔离 DerivedData，避免与主线程并发构建冲突）

```bash
xcodebuild test -scheme jifen \
  -destination 'platform=iOS Simulator,id=67D38089-73B4-499E-9893-76396EAB2AFF' \
  -derivedDataPath /Users/yangyang/Library/Developer/Xcode/DerivedData/jifen-se2-device \
  -only-testing:jifenTests/CoScoringS1ProtocolTests
```

结果：**22 tests passed，0 failures**（含本次新增 2 个用例与强化后的匹克球投影用例）。

```bash
xcodebuild test -scheme jifen \
  -destination 'platform=iOS Simulator,id=67D38089-73B4-499E-9893-76396EAB2AFF' \
  -derivedDataPath /Users/yangyang/Library/Developer/Xcode/DerivedData/jifen-se2-device \
  -only-testing:jifenTests/CoScoringProtocolTests \
  -only-testing:jifenTests/SportsSetupDraftTests
```

结果：**63 tests passed，0 failures**。

### Android

本机 shell 无 Java 运行时，`./gradlew` 未能执行；`BadmintonOpeningCourtRotationTest`、`PickleballDoublesDisplayTest` 需在 Android 构建环境复验。

## 6. 仍需真机 / 人工确认的点

1. iOS 主机分别开羽毛球 / 乒乓球 / 匹克球双打房间，Android 加入端：两端蓝队均为蓝 A 上 / 蓝 B 下。
2. 羽毛球在开场弹窗确认蓝队互换（蓝 B 上 / 蓝 A 下）后，加入端显示与发起端一致。
3. 匹克球换边后两队行保持不变，发球指示跟随对应球员（不随换边错行）。
4. 回归：单机（非房间）板的匹克球右区对角镜像保持既有行为，未被房间口径影响。
5. 边缘项待产品确认：乒乓球 / 匹克球在开局弹窗手动互换站位后，加入端是否需要镜像该选择；当前该状态随 doubles 快照 / 动作回放，未新增跨端 wire 字段。
6. 未触碰 `NativeRoomProjectBridge.swift`、`CoScoringRoomViews.swift`、`CoScoringBasketballBridge.swift`；`CoScoringSession.swift` 仅有工作区既有改动，本次未再改动。

## 7. 约束遵守

- 未执行 `git commit / stash / checkout / reset`；工作区既有改动全部保留。
- 未修改其他待产品确认的展示差异；射箭、拳击、UNO/多人计分颜色顺序等并行项不在本报告范围内。
