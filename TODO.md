# 全能计分器 iOS TODO（iOS 专属执行细节）

> 2026-12-29 对照 3.7 主表，基线为 `3.6.2` 分支 `24127119` 及工作区。更新麻将、多人轮次、名单和直达。其余条目沿用 12 月 18 日核对记录。
>
> 2026-12-18 核对口径：已完成或部分完成事项保留原位不删除，在事项前标注 `〔✅ 已上线…〕` / `〔⏳ 即将上线…〕` / `〔◐ 部分已上线…〕`；未标注的事项尚未上线或未实现。
>
> **本文只保留 iOS 端的实现细节与验收。** 跨端功能范围与优先级以主表 `jifen-hos/TODO.md` 为唯一来源；冲突时以主表为准并回改本文。
>
> 各端分片：安卓 `jifen-android/TODO.md` ｜ 网站 `jifenqi-website/TODO.md` ｜ 小程序 `jifen-wechat/REVIEW_TODO.md` ｜ 后端 `jifenqi-backend/TODO.md`
>
> 维护规则：完成即删除并压成一行写入文末「归档」，注明证据（`文件:行`、测试名、接口实测日期）。**历史报告（`BUGS_AND_OPTIMIZATION_REPORT.md`、`QA_FEATURE_VALIDATION_REPORT.md`）中的条目必须先复核代码再登记，其原始结论不作为依据。**

## 待办

### 原「下一版本（3.5）」登记（3.5 已上线，未完成项顺延）

- [ ] 〔✅ 已上线（3.5；AppSharePrompt.swift / AppShareInviteOverlay.swift，558e59b9）〕**App 分享邀请闭环**：谷歌安卓已有完整实现（`jifen-android-google` `AppSharePrompt.kt` + `AppShareInviteDialog.kt`），国内安卓 / 鸿蒙 / iOS 都没有。iOS 从零新建，规则与验收见 `docs/next-version-todo-2026-11-26.md` §1。
- [ ] **麻将单机验收**。计分页已有普通麻将、血战到底，`MahjongBoard.swift` 接入房间页面和战绩。按两种玩法分别验证「新比赛」入口、开局配置持久化、首页续局、中途换人、撤销及重启、完赛记录、再来一场和旧缓存兼容。四川血战需核对已胡状态，换人后保留原分、庄家和旧流水。四席联测使用双入口调整前的包，补新版扫码、结束归档与重复进入检查。
- [x] 〔✅ 已上线（3.5；9fb617cc）〕**关于页开源许可**（2026-11-26 已完成）：iOS `jifen/Features/Me/OpenSourceLicensesView.swift` + `Resources/licenses/license-*.txt`，鸿蒙 `pages/me/OpenSourceLicensesPage.ets` + `rawfile/licenses/`；入口都在「关于」。守门用例 `jifenTests/OpenSourceLicensesTests.swift`（6 例）钉死「新增字体/背景图必须登记许可」。细节见 `docs/next-version-todo-2026-11-26.md` §3。
- [ ] **小组「发起活动」表单字段语言**：安卓与鸿蒙已统一为填充块 + 问号气泡，iOS 内部还有两套（台球用系统 `Form`，其它球类用 `GroupAlignedField`）。结论与分阶段方案见 `docs/group-activity-form-analysis-2026-11-26.md`。

### 候补（下批再做，不插入当前 B 系列批次）

### 下次测试提醒

- [ ] 民间九球已有 `timeLimitMinutes` 与 `timeFinishCurrentRack`。运行 `testNineBallFolkRewardSetupRulesAndQuickScoring`，另验限局与倒计时同一时刻触发、切后台再恢复、撤销及历史记录。

- [ ] 启动直达已改为全屏只读牌面和底部新开、继续操作栏。按钮间距调整为 36 pt，掼蛋续局和升级新开两项模拟器测试复验通过。在 iPhone 实测掼蛋、升级切换和关闭、冷启动预览原局、继续、新开、返回以及后台恢复。核对外部唤起优先和空局统计。
- [ ] 球员与队伍已完成生产迁移确认、三端隔离环境联测。用线上测试账号在 iPhone 与鸿蒙、安卓真机复验同时编辑、清空后离线设备重连、换号隔离及列表重进。

- [ ] **照片主题背景图授权核验**：乒乓球默认照片的设置页显示 KeepActive.com.au 署名和原图链接（`ScoreboardStyleEditOverlay.swift`），原图页列明 CC BY-SA 4.0；仍缺**原始作品 URI、版权声明行、「是否修改」说明**（需版权方信息，见 `docs/audits/self-check-remediation-2026-11-06.md`、`docs/audits/uncommitted-review-2026-11-06.md`）。发版前补齐并核对裁切、压暗和 App Store 分发时的授权说明。

- [ ] 〔◐ 代码已上线（3.5；8b908d8e），待用户真机验收〕**[RECORDS-STAT-ROLL] 我的记录顶部统计滚动**（2026-11-04，代码已接入、待用户真机验收）：下次测试 iOS 时主动提醒用户检查记录/项目数字首次 1.2 秒、更新 0.35 秒，覆盖几百/几千、999→1000、筛选减少/归零、快速刷新、减少动态效果及 iPad/大字号；数字最终准确且不裁切。自检补充：隔离 iOS 模拟器 7 组最终显示比对通过（首次、加一、设值、进位、减少、归零、快速改值），真机手感仍待验收。入口 `jifen/Features/Records/RollingRecordStatistic.swift`；跨端范围见 `../jifen-hos/TODO.md` 同标记。

- [ ] **微信授权真机验收**：真机走通微信登录/绑定授权往返，并覆盖取消、拒绝、超时/过期 state、未安装微信提示；当前仅本机/模拟器验证。来源 `docs/audits/scan-parity-followup-2026-10-24.md`（2026-12-20 并入）。

- [ ] **AUDIT_FINDINGS 2026-11-29 遗留实测**：手机↔手表真机互联、系统挂起时续写、生产云同步实测；VoiceOver 与语音报分并发效果（P3-14）；手动计分 `saveManualPayload` 主线程同步写盘（P2-1）与 `identity.json` 全量重写（P2-9）的性能影响；生产代理日志配置与实时 token 保留期限核实（P3-13）。见 `AUDIT_FINDINGS_2026-11-29.md`。

### P0

- [ ] **全屏竖屏内容避让状态栏 / 挖孔**〔主表 P0，2026-12-18 登记〕：计分页保持全屏沉浸，但内容需避让状态栏、刘海/灵动岛与挖孔区域。重点复核九球追分逐杆记分板顶部「第 N 局」胶囊及姓名/比分区：`NineBallShotPanelView.swift` 依赖 `NineBallChaseScoreboardView.swift` 传入的 `topSafeInset`（当前取 `max(proxy.safeAreaInsets.top, windowInsets.top)`），需确认真机竖屏下不会被灵动岛/状态栏遮挡；同时排查其他全屏计分板、全屏弹窗与顶部工具按钮的顶部避让，横屏与 iPad 保持现状。验收：真机竖屏顶部内容完整可见、不被遮挡且无过大空白，横屏与 iPad 布局不回退。
- [ ] 〔◐ 部分已上线：扫码登录代码已上线（QRLoginApprovalView，2026-09-01）；剩余真机扫码 → approve/deny 链路实测〕**账号体系对齐**〔主表 P0〕：登录、注销与登录态需与鸿蒙/安卓同一套协议。扫码登录：实现（`QRLoginApprovalView.swift`）与「我的」页入口（`AccountViews.swift` AccountProfileView toolbar，对齐安卓 Me 页顶栏 action，仅登录后显示）均已就绪；**剩余：真机扫码 → /scan → confirm approve|deny → 网页登录成功 的链路实测**。
- [ ] **比赛记录多端云同步**〔主表 P0，跨端均未实现〕：iOS/安卓/鸿蒙三端均尚未实现、非 iOS 独有缺口；届时字段名与覆盖规则须与鸿蒙/安卓共用，且对齐 BUG-1 已统一的扁平 extraData 键规范；服务端当前只有 `commonDataSync.ts`（常用名称/地点），记录同步 API 尚未存在，须等后端先行。该 API 一旦落地，跨越的正是 P1 架构级 🔴「blob↔flattened 跨端续打」（安卓记录无 `stateSnapshot` → iOS 续打/胜者失真），须同批处理。

- [ ] **多人轮次真机及跨端复验**。四人三轮中途退出，从首页续局后结算与撤销，核对未结分和累计分，另验 50 人末页、仅保存已完成轮、分享、再开。实体投屏核对轮号、本轮增量与总分，检查旧记录按自由模式读取。用同一条战绩核对鸿蒙、安卓与网页的逐轮显示和续打。共同计分当前只开放自由模式。

### P1

- [ ] 〔◐ 部分已上线：会员页 StoreKit 优惠码兑换入口已上线（2026-09-23）；剩余 App Store Connect 配置与 Sandbox 真机端到端验收〕**会员兑换码与赠卡**〔主表 P1〕：✅ 2026-09-23 已按新决策接入 Apple StoreKit 系统优惠码兑换页，会员页右上角提供“兑换”入口；不恢复自建兑换码/礼品卡输入框。兑换交易继续走 Apple JWS 验单，登录态直接上传服务端绑定账号，未登录时先保留本机权益并在登录后补验。剩余仅为 App Store Connect 配置优惠码及 Sandbox 真机端到端验收。
- [ ] 〔◐ 部分已上线：两队制纠错已上线（2026-08-31）；多人记录纠错待记录云同步同批〕**比赛记录结果纠错（iOS 侧）**〔主表 P1〕：✅ 2026-08-31 已实现两队制纠错：`ScoreboardRecordCorrection.applied`（改最终比分/局分、按 局分>当局分 层级重算胜者、平局清空胜者、首次纠错留痕 `correction`、stateSnapshot/detailedActions 不动）；详情页比分卡「纠错」入口 + sheet（`ScoreboardRecordDetailPage.swift:264-276,345-430`）；测试 `testLegacyRecordDecodesWithoutCorrectionAndCorrectionRoundTrips`、`testScoreCorrectionRewritesWinnerPreservesOriginalValuesAndReplayFields` 通过。多人（participants）记录纠错与 revision 语义仍待记录云同步同批定。
- [ ] **App Store 公开隐私标签补齐**〔P2-13 遗留，2026-11-29 审计〕：仓库 `PrivacyInfo.xcprivacy` 与官网隐私政策已补姓名、图片、语音与其他用户内容，但 App Store 公开标签仍仅列购买历史、标识符和使用数据；提审前按实际收集的数据补齐其他数据类型披露。见 `AUDIT_FINDINGS_2026-11-29.md` P2-13。
- [ ] **补一轮 iOS 跨端一致性对照审计**：**当前最大的结构性缺口**。`jifen-android/docs/2026-08-28-cross-platform-diff/` 只覆盖安卓 vs 鸿蒙两端，iOS 未纳入任何一致性基线。建议按同一方法（计分板容器 / 规则与设置 / 记录列表 / 记录详情与分享四线）做一次 iOS 对照，产出同格式差异表并入主表。
- [ ] **跨端续打 / 胜者失真（blob↔flattened，架构级 🔴）**〔与掼蛋同类，不在 BUG-1 范围，当前无需求·留作 TODO 未来做〕：iOS 续打读取已存记录的 `stateSnapshot` blob（`ReducerScoreboardRecordPersistence.loadResume` `jifen/Features/Scoreboard/Shared/ReducerScoreboardRecordPersistence.swift:182-198`，解码完整引擎 State+undo+intentTimeline+detailedActions）；安卓记录仅摊平 extraData、无 blob → `loadResume` 返回 nil，`isReliableForResume` 闸门（`ScoreboardRecordPresentation.swift:244` = `status==.finished || stateSnapshot!=nil`）对安卓 finished 记录仍放行 → 详情页点「继续比赛」→ `record_unavailable`「无法继续比赛」。`resolvedWinnerIdentity`：guandan 已在 BUG-1 补 `guandanFinalWinner` extraData 回退（✅）；**shengji 仍仅读 blob 无回退（`ScoreboardRecord.swift:479-487`）**，安卓记录胜者走 legacy/比分回退、不可靠。**当前无跨端续打需求**（记录云同步 API 三端均未实现，用户无「iOS 读安卓记录」路径），无需立即复验/立项；留作 TODO，待未来有跨端记录恢复需求时再处理，届时与记录云同步 API 同批处理。**该场景仅在云同步（P0，iOS 未实现）落地后才会真实触达用户，当前为潜伏问题。**

### P2

- [ ] **iPad 大屏导航是否切侧栏**：当前仍为底部 TabBar，安卓/鸿蒙已按宽度切 NavigationRail/侧栏；属待定设计差异，待产品确认。见 `docs/three_platform_tabs_scoreboards_audit_2026-09-15.md`。
- [ ] **棋钟跨页面持久化**：`BoardTimerConfig` 当前不落盘，离开页面即丢局；跨页面保留运行中的局需产品明确离开、后台续时、恢复入口与结束规则。见 `AUDIT_FINDINGS_2026-11-29.md` P3-9。
- [ ] **联动存储回收与手表检查点自愈**：会话日志/墓碑长期增长，回收条件需两端确认协议与离线重放上限（P3-4）；手表本地检查点校验失败只报错，自动重建需手机检查点与未确认操作的处置（P3-5）。见 `AUDIT_FINDINGS_2026-11-29.md`。
- [ ] **云队伍（独立队伍/队员）待评审事项**：PRD 状态待评审/未实施；新队伍数量/名单人数与免费权益、普通队员是否默认可记分、私人战绩与双方确认榜默认展示、是否首发支持认领身份的受控合并、篮球球员归属优先级。见 `docs/product-design/team-roster-cloud-2026-10-24/PRD.md` P13。
- [ ] **Theme 裸值收口（按优先级推进）**〔◐ 2026-12-20 进展：已加棘轮守门 `scripts/theme_tokens.py`（audit / baseline / migrate / undo）与 `scripts/theme_token_baseline.json`；首批等值迁移 Core/Components、Home、Records、Feedback、Membership、Account 共 36 文件 180 处（4→`Theme.xs` 29、8→`Theme.sm` 50、16→`Theme.padding` 73、24→`Theme.lg` 28），裸 padding 1075→895（脚本口径）；第二批等值迁移 Tools / Timer / Me / Groups / Display / Onboarding / Scan / Schedule / Activity / Identity / Core/CloudSync 共 35 文件 128 处（4→`Theme.xs` 25、8→`Theme.sm` 35、16→`Theme.padding` 50、24→`Theme.lg` 18），裸 padding 895→767（基线已刷新，模拟器构建通过）；第三轮补齐 `12→Theme.spacing` 39 文件 90 处，裸 padding 767→677；其余偏离刻度值 513 处（非计分板 349、计分板 164）按 `docs/audits/theme-offscale-padding-2026-12-20.md` 逐项判定为光学校正 / 布局常量保留，不新增非刻度 token；剩余 Scoreboard 29 文件 115 处等值刻度及静态颜色留待人工轮处理；Theme 外 `Color(hex:)` 420、`hardcoded_chrome` 11（均为遮罩/徽标/阴影/信号底色等非 chrome 用色）；iPhone SE2 真机 wrb 主题截图验证通过（2026-12-20）〕：不做一次性全量替换，参考鸿蒙/安卓做法分三步——① 主题正确性已修（chrome 圆钮已全部改用 `palette.chrome`，见归档）；② 新增/改动代码必须用 Theme token，守门脚本已落地（基线棘轮：禁止新增裸色值 / 裸 padding，存量只降不升）；③ 等值机械迁移继续按模块推进（参考鸿蒙 `apply_design_tokens.mjs` 的 dry-run / 备份 / 撤销，本仓已实现 `migrate --apply` 自动备份与 `undo`），剩余 Tools / Timer / Me 等目录及计分板非动态部分；计分板动态色板、投屏动态取色、遮罩层等有意裸值不动。`CHANGELOG.md` 拆条与补全空 bullet 已完成：空 bullet 0 条，「新比赛」条目已拆分；`[Unreleased]` 下 Added/Changed/Fixed/Removed 标题仍有重复，可顺手合并。

## 归档（不再跟踪，仅留痕）

| 事项 | 证据 |
|---|---|
| 九球民间「指定球得分」已完成（2026-12-28，对齐鸿蒙 `NineBallFolkRules.ts` / `NineFolkDialog.ets` / `NineBallShotBoard.ets`） | `Packages/JifenCore/Sources/ScoreCore/s2/{NineBallFolkRules.swift,SpecializedScoreboards.swift,NineBallChaseTransfers.swift}` + `NineBallSetupDialogView.swift` / `NineBallRulesView.swift` / `NineBallChaseDialogs.swift` / `NineBallChaseScoreboardView.swift` / `NineBallShotPanelView.swift` / `NativeRoomNineBallRules.swift` / `NineBallChaseRecordViews.swift`。配置与结束条件弹窗、规则页说明、简易计分逐球奖励（9 号随胜局自动）、逐杆进球即奖与开球开关、达结束条件提示/自动完赛、撤销、记录复盘摘要与奖励明细、房间本机限定；32 个新文案键覆盖 47 套资源与 44 语种 catalog（`localize.py validate --all --require-reviewed --check-resources` 通过）。`JifenCoreTests/NineBallFolkRulesTests.swift` 新增 27 例，`swift test --filter NineBall` 89 项通过；新增 `LocalizationIntegrityTests` 32 键校验与模拟器 UI 测试 `testNineBallFolkRewardSetupRulesAndQuickScoring`。当时依赖下载受阻。后续直达专项已构建并通过模拟器测试，九球专项界面验收仍需单独记录 |
| 普通多人轮次 A1–A9 | 2026-12-27，`MultiScoreRounds.swift`、`MultiRoundPanel.swift`、`MultiRoundScoringTests.swift`。模式切换、核对结算、撤销、重启恢复、选择性保存、明细、分享、再开及投屏兼容已实现。去重后 263 项单测、5 项模拟器 UI 测试通过。 |
| 篮球日志区分比赛时间与真实时间已完成 | 2026-08-31：`DetailedScoreAction` 新增可选 `gameTimeSeconds`（与安卓/鸿蒙状态字段同名，旧记录兼容）；篮球落库 10 处动作传入 `state.gameTimeSeconds`（`BasketballSessionStore.swift:352-377`）；JifenCore 252 测试全过 |
| 记录/预约/活动列表 loading 与空状态已补齐 | 2026-08-31：活动页补 loading（`RecentActivityPage.swift:16-20,45-51`）；记录列表（`RecordsTab.swift:310-315,679-689`）、预约（`SchedulePage.swift:18-21`）原有 |
| 扫码登录入口已接入「我的」页 | 2026-08-31：`AccountViews.swift` AccountProfileView toolbar 加 `qrcode.viewfinder` 按钮 push `QRLoginApprovalView`，对齐安卓 Me 页顶栏 action（`QrLoginTopBarAction.kt`）仅登录后显示 |
| 崩溃风险清理（`record.endTime`/`playerCount`/`timerSubscription`/`displayTimer` 强解包）已不成立 | 2026-08-31 全仓 grep 强解包零命中，历史上已修复 |
| 本地化硬编码（BoxingScoreboardView / ScoreboardRecordDetailPage）已不成立 | 2026-08-31 复核：`BoxingScoreboardView.swift:333-349` 中文均在 NSLocalizedString value 内；`ScoreboardRecordDetailPage.swift:48-57` 同 |
| Sheet 统一加 presentationDragIndicator 已完成 | `QuickStartEditView.swift:166-168`、`SettingsView.swift:90-94` 均已 `.presentationDragIndicator(.visible)`（2026-08-31） |
| ScoreboardRecordsViewModel.refreshRecords 后台线程已完成 | `ScoreboardRecordsViewModel.swift:78-110`：加载在 `DispatchQueue.global(qos:.userInitiated)`，主线程仅收 UI 更新（2026-08-31） |
| Watch 端「返回/退出」文案统一已完成 | Watch 端无「返回」字样，统一「退出」（`watch_exit`/`exit`，`WatchScoreboardComponents.swift:489`、`WatchBasketballTrainingView.swift:385`、`zh-Hans.lproj/Localizable.strings:87-88`）；2026-08-31 |
| 原报告两项「P0 Bug」已不成立 | `FlipCoinView.swift:229-232` 已在 `onDisappear` 中 `flipTimer?.invalidate()` 并置 nil；`NewGameDialogView.swift` 内已无 `asyncAfter`（`HomeTab.swift:258,696` 的 `asyncAfter` 属另一处已确认逻辑）。**`BUGS_AND_OPTIMIZATION_REPORT.md` 的优先级表不得直接引用** |
| 四项新增运动（毽球、壁球、软式网球、板式网球）iOS 已迁移 | 2026-08-09 跨端实现与分端审查完成，iOS 修复 5 项；协议字段与三端一致；按 3.0 决策不进手表入口 |
| 后端 `gameType` 白名单已覆盖 iOS | 线上 `GET /api/client-config/scoreboard`（`x-client-platform: ios`）实返 controller 33 项，含四项新运动（2026-08-30） |
| 排球与沙排每局首发规则 | `jifen-ios/docs/p0_volleyball_opening_service_rules_todo.md` 自标「已确认，按产品决定暂缓实现」，决胜局需重新掷币的差异已知但不做；不构成待办 |
| 报告类历史文档 | `BUGS_AND_OPTIMIZATION_REPORT.md` 转为历史证据，其 P0 两项本轮已复核为不成立（见上），P1/P2 项仍需在动手前逐条验证代码；`QA_FEATURE_VALIDATION_REPORT.md`（预约极端参数崩溃、提醒触发精度、批量常用名称英文名拆分）**本轮未复核**，登记为待办前先验证是否仍成立 |
| 追分记录明细与措辞对齐已完成（2026-12-17） | `ScoreboardRecordPresentation.swift` 新增 `NineBallRecordReplay`（走势图 + 按局逐杆摘要与净分）并补记录标题逐杆模式后缀（四球/六球/九球）；`ScoreboardRecordDetailPage.swift` 新增 `nineBallReplay` 渲染；`nine_ball_shot_miss` / `nine_ball_shot_summary_miss` 改为「未进换人」，47 语言与 44 目录同步；`localize.py validate --all --require-reviewed --check-resources` 通过 |
| 反馈与合规（含相机权限文案）已完成（2026-12-20） | 反馈闭环与账号删除已对齐；相机用途已覆盖：`jifen/Resources/{en,zh-Hans,zh-Hant}.lproj/InfoPlist.strings` 的 `NSCameraUsageDescription` 与 FAQ `faq_answer_11`（47 语言）均写明扫码登录与头像拍照用途；官网隐私政策 2026.12.12 版 §2.8 写明摄像头用于扫描登录二维码且画面仅本地处理，各端权限以系统弹窗和应用内说明为准；相机画面不上传，不属于 App Store 隐私标签 / Google Play Data Safety 的收集数据类别 |
| 暗色主题 chrome 圆钮收口已完成（2026-12-20） | Rally / Basketball / ShotTraining / NineBallChase / Doudizhu / MultiScoreboard / Tennis 的 chrome 圆钮写死 `Color.black.opacity(0.25/0.35)` 已统一改为 `appearance.palette.chrome`（Rally 用 `palette.chrome`，ShotTraining 用 `ScoreboardTheme.defaultTheme.palette.chrome`）；剩余 11 处 `Color.black.opacity(0.25/0.35)` 均为遮罩、徽标、阴影、信号底色等非 chrome 用途；`python3 scripts/theme_tokens.py audit` 守门 `hardcoded_chrome=11`。iPhone SE2 真机（wrb 白底主题）截图验证：返回/菜单/编辑/加号/确认圆钮均清晰可见，迁移模块页面间距正常（批次 `runs/20261220T045625648765Z-se2-theme-tokens`，UI 测试断言因真机无障碍树同步延迟失败但截图正常） |
