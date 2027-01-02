# iOS 3.7（380）SE2 首批 51 项失败归因与复测闭环 · 2027-01-01

**两项产品阻断（#4 活动快速开赛白屏、#8 危险菜单标红）及全部高优待查项（#30、#41、#15、#16、#20、#21、#47、#50）均已修复并在 SE2 回归模拟器复测通过，发版阻断已解除。** 截至北京时间 20:38 首轮统计，前 252 项有 190 通过、51 失败、11 跳过（按每项首个失败直接原因互斥计数：产品 2、脚本或数据 38、环境 4、待查 7）。截至北京时间 22:12，工作区已完成上述产品与测试修复并完成定向复测（详见下方「复测闭环」）。

- **产品问题（已修复并复测通过）**。
  - **#4**：`GroupForms.swift` 原在同一次状态更新中同时 `dismiss()` 并触发父页 `onStart` push，导致 SE2 离线活动写入夹具下进入白页。现改为在 `GroupMatchEditor` 内直接切换到 `ScoreboardLaunchView`（保留同一导航栈条目与 `groupAccountBoundary`），复测 `testActivityQuickStartEntersLiveScoring` 及新增 `testSecondActivityMatchStartsFromSessionDetail` 均通过（SE2 回归模拟器，0 失败）。
  - **#8**：`GroupDetailView.swift` 原以普通按钮渲染危险菜单项，现按 `entry.isDestructive` 应用 `role: .destructive`，复测 `testDestructiveManagementMenuItemsRenderRedForOwnerAndMember` 通过（SE2 回归模拟器，0 失败）。
- **高优先级待查项（已定位修复并复测通过）**。
  - **#30 & #41**：根本原因为战绩夹具与前序 UI 测试共用同一存储/UserDefaults 命名空间且 `UITestRecordFixtures` 以 `try?` 吞错，同时 #30 旧用例硬编码 28 项已落后于当前 31 个公开项目。现已在 `AppTestRuntime.swift` 为战绩夹具建立独立 `GuestRecords` / `SignedInRecords` 隔离命名空间、在 `UITestRecordFixtures.swift` 改为显式校验落盘并断言失败、并将 #30 更新为 `testGameCatalogRecordDetailFixturesCoverAllPublicEntries`。复测 #30（全部 31 个公开项目夹具逐一打开详情）与 #41（`testRecordNoteSheetsHaveCloseControlsAndKeepSavedTextOnCancel`）均通过。
  - **#15、#16、#20、#21、#47、#50**：已通过 `ScoreboardTemplate.swift`（菜单展开时对背景加 `.accessibilityHidden(showMenu)`）、`SnookerScoreboardView.swift`（`openingPending` 纳入 `showFinishedRecordDetail || showGameOverDialog`，防止「再来一场」开球弹层下底层旧板浮条泄漏到无障碍树）及对应 UI 滚动/等待修复闭环，6 项全部在 SE2 回归模拟器复测通过。
- **共因**。#2、5、6、10 的 XCTest 触点虽被判可点，却落入 SE2 固定底栏范围，必须先将控件滚进无遮挡区域。其中 #6 实际进入站位确认。#36–40、42–43、45–46、48、51 共 11 条涉及乒乓球语音浮层。SportsSetupMatchFeatures.swift:180–187 和 MenuDialog.swift:510–519 会在语音开启时自动展开。录像与多处 (-1,-1) 无效触点吻合，先前双打开赛、编辑和语音浮层专项通过（L29046、29263、55778、58757），仍需测语音开启和关闭两种状态。#32–34 的 WebView 查询已迁移为原生麻将 UI 断言。
- **归因与复测边界**。下表「预期与首败现场」保留首轮真机 SE2 证据不覆盖；复测通过的批次运行于 iPhone SE 2 回归模拟器（375×667，`B20E1ACA-570E-45AF-96D8-87DFFCC6C584`），外部原始测试证据按保留策略 14 天后可能过期。

## 复测闭环（22:12 定向验证）

- **静态与本地化门禁**：`theme_tokens.py audit`（`raw_padding: 401/402`，`raw_hex_color: 400/400`，`hardcoded_chrome: 0`）、`verify_setup_tokens.py`、`localize.py validate --all --require-reviewed --check-resources`（44 目录 0 blockers）、`test_mahjong_copy.py`（2/2）以及 `LocalizationIntegrityTests/testLocalizedResourcePairsStayInSync` 全部通过。
- **重点复测批次（SE2 回归模拟器，12 / 12 PASS）**：
  - 批次 `20270101T135357312569Z-se2-audit-recheck`：`LocalizationIntegrityTests/testLocalizedResourcePairsStayInSync`、#4（`testActivityQuickStartEntersLiveScoring` + `testSecondActivityMatchStartsFromSessionDetail`）、#8（`testDestructiveManagementMenuItemsRenderRedForOwnerAndMember`）、#15、#16、#20、#21、#30（`testGameCatalogRecordDetailFixturesCoverAllPublicEntries`，31 项全量通过）、#41（`testRecordNoteSheetsHaveCloseControlsAndKeepSavedTextOnCancel`）、#47 均通过。
  - 批次 `20270101T140943009530Z-se2-audit-recheck-50`：#50（`testSnookerDoublesRecordShowsBreakAndRestoresSetup`，含 `SnookerScoreboardView.swift` 22:02 落盘的 `openingPending` 修复）通过。
  - 上述外部原始证据目录位于 `~/Library/Developer/jifen-ios-test-artifacts/runs/`，按项目临时测试产物策略自动清理（非永久存档）。

## 被测范围和设备

首轮 SE2 的 Debug-iphoneos/jifen.app/Info.plist 在续跑前读得 3.7（380）。同工作区 HEAD 为 e70d9b71e89331368bd766759bf4cbeecee73bcc，未取得构建哈希绑定。17:17 的产品二进制早于 19:30 三个 PoolDoubles 产品文件及一个测试文件修改，首次抽查没有其他较新的产品源文件。后续另有并行 MainFlowUITests 修改，表中断言行号按首轮日志与 HEAD 对照。3.6.1（103）仅作本地代码比较，未据分支判断上架版本。

按真机 UI 二进制 413 个唯一 @objc 测试方法，扣除 jifen scheme 排除类后估计 306 项。首轮 18:32 启动，20:42:02 日志在 L68157 开始的 testTapVisibleComponentsAcrossAllTabs 第 876 秒截断，PID 65061 消失，结果包缺 Info.plist。原轮后增失败 0，1 项中断，估计 53 项未开始。11 跳过为 3 项 Duo 设备、3 项 Duo 抓取前置、5 项 iPad，SE2 不覆盖这些设备场景。scheme 排除不计入跳过。

20:44 另一个进程 57958 启动续跑，20:45 重编了三个双打产品文件与 MainFlowUITests（续跑日志 L545、687、693、1534）。20:50:09 尚在跨页遍历，续跑已结束 0 项，最终状态未知，不并入上表。按命令预计只覆盖 22/54，遗漏 MainFlow 14 项（含三条排球、WatchStart）、RecordRecap 6、RecordShareFlow 2、WatchLinkIntro 3、WechatBindingPrompt 2、WechatLoginEntry 2、WebViewResilience 1、WeekendMembershipPreview 2。之前普通项均值约 27 秒，遍历结束后剩余所选 21 项粗估约 10 分钟，遍历本身余时未知。设备仍忙，不能承诺交还时间。首轮排球/气排球编辑入口通过（L31360、24174），未验展开遮挡。

独立模拟器“计分器 3.7 手验 iPhone 17”和“计分器 3.7 手验 Watch 42mm”仅完成新建和互相配对，simctl 显示 connected。未改变已有设备、配对或共享模拟器。Watch 试跑错将 UI target 指定在单元 scheme 下，Xcode 70 在执行前退出，无用例结果。续测应使用 jifenWatchUITests 跑 UI、jifenWatch Watch App 跑单元。按阶段要求已暂停新补测，尚未完成可点验应用准备、重开确认、详情、队名、配对通信、断连恢复、重复或丢失、比分与记录一致性、晚间双打 UI。无 Watch 真机安排。现有单元、模拟通信和配对两端实际交互需分别报告。

## 证据索引

- L 为首轮日志行号，文件 `/Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20270101T103234265476Z-se2-device-ui-full/se2-ui-full.log`。同目录 se2-ui-full.xcresult/Data 中的 51 段 MP4 按写入时间排序，逐项比对场景、持续时间和断言。V 为对应序号，未封口，非正式结果摘要。
- 每段原始录像绝对路径、用例范围、所有报错行及诊断日志见 `/Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20270101T123925402369Z-ios37-independent-preflight/first51-index.json`。同目录 points.json 为触点辅助索引，04-quick-start-blank.png、08-delete-menu.png 为关键帧，watch.log / watch.xcresult 保留 Watch 启动错误。外部原始证据按项目保留策略可能过期，涉及系统界面的录像仅供本机核验，不转发。
- 补跑日志为 `/Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20270101T124414896310Z-se2-device-ui-remaining/se2-ui-remaining.log`。早期模拟器对照为 `/Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261231T135713896761Z-mahjong-copy-3way/phone.log` 第 23646 行。
- 最后一列的文件简称对应 jifenUITests/ 下同名加 UITests.swift，行号取首轮报错。活动夹具、登录、分享与战绩路径均为 UI 测试环境。

## 逐项清单

| 序号 | 归因 | 功能与用例 | 预期与首败现场 | 复核建议与实现依据 | 日志、断言与录像 |
|---|---|---|---|---|---|
| 1 | 脚本 | 头像来源 · `testAvatarBadgeAndSourceDialog` | 无相机时隐藏拍照。用例无条件要求隐藏，SE2 实际有相机，图库已找到。 | AccountViews.swift:1386 按相机可用性判断。分别在有、无相机环境验证。 | L1287 · MainFlow:6289 · V01 |
| 2 | 脚本 | 临时成员报名 · `testActivityAndLineupPagesKeepRegistrationSheet` | 点报名应开报名弹层。录像 18.35 秒报名尚未露出，触点 (307,654) 落到底栏，19.7 秒进了开始计分页。 | GroupActivityViews.swift:461、518。先滚至底栏之上，确认报名弹层可关。 | L2990 · GroupAlignedForms:133 · V02 |
| 3 | 脚本 | 批量添加临时成员 · `testMemberAndReportSheetsAndProfilePage` | 已找到输入框和左上关闭键，额外要求存在文字“取消”。实际顶部为叉号和确认。 | GroupManagementView.swift:163–181 顶部操作模式不再显示底部取消。检查叉号取消且不保存。 | L3323 · GroupAlignedForms:49 · V03 |
| 4 | 产品（已修复并复测通过） | 活动首场快速计分 · `testActivityQuickStartEntersLiveScoring` | 第 1 场提交成功点击，18.68 秒点开始，21.2 至 32 秒及片尾只见返回键和白屏，视图树无计分板，左分与后续点击连锁失败。 | 已修复：`GroupForms.swift` 在 `usesParentNavigation && activitySession != nil` 时直接于当前导航条目展示 `ScoreboardLaunchView`，不再同时 `dismiss()` 与父页 push。SE2 回归模拟器复测本用例及新增 `testSecondActivityMatchStartsFromSessionDetail` 均通过。 | L6093 · GroupMatchSetup:156 · V04 |
| 5 | 脚本 | 第 2 场记赛果 · `testActivitySessionEditAndRecordStayOnTheSelectedMatch` | 改成五局后应能选 3 比 1。录像 59.4 秒“5”在固定底栏下，点击 (54,653)，摘要仍三局两胜，仅见 2 比 0 和 2 比 1 等。 | GroupResultScoreControls.swift:105。滚动后先断言五局已选，再检查赛果、场次与作废。 | L6803 · GroupMatchSetup:329 · V05 |
| 6 | 脚本 | 匹克球 13 封顶和发球得分 · `testPickleballRuleSummaryFollowsScoringMode` | 应从 15 切 13 再改得分方式。22.6 秒 13 尚被底栏挡，点击 (167,602) 后 23.55 秒进入开赛站位，后续目标不可点，摘要未变。 | SportsSetupSettingsSection.swift:590–625、GroupMatchSetupSection.swift:71–74。避开底栏后重测，六条断言属于一个用例。 | L8634 · GroupMatchSetup:226 · V06 |
| 7 | 脚本 | 训练排期入口 · `testCoachingScheduleFixedDoublesSeatsAndAbsenceNotice` | 找“立即计分”，实际排期显示“开始计分”和“补记赛果”，树中明确可见。 | 日志 9373–9374，简中 group_start_score。更新定位后继续查座次和请假。 | L9309 · GroupRedesign:673 · V07 |
| 8 | 产品（已修复并复测通过） | 小组危险菜单 · `testDestructiveManagementMenuItemsRenderRedForOwnerAndMember` | 删除小组应标红，元素截图红色像素 0，末帧菜单确为普通黑字。 | 已修复：`GroupDetailView.swift:277` 按 `entry.isDestructive` 应用 `role: .destructive`。SE2 回归模拟器复测通过。 | L9547 · GroupRedesign:314 · V08 |
| 9 | 脚本 | 历史待删除提示 · `testDissolutionCooldownHasNoFooterAndBlocksTransfer` | 脚本查“只读7天”，页面显示具体删除日期和“目前仅可查看”，前两项底栏隐藏已过。 | GroupDetailView.swift:331–344，历史 dissolving 夹具。分验旧只读状态和现行永久删除，后续转让未验。 | L9686 · GroupRedesign:977 · V09 |
| 10 | 脚本 | 举报读取重试 · `testFailedReportReadBlocksSubmissionUntilRetry` | 初读失败禁提交符合预期。刷新触点 (56,658) 在底栏，视频 11.8–16 秒未滚至刷新项，仍是原表单且禁用，没看到已存举报。 | GroupRepository.swift:33–41、GroupEvidenceReportSheet.swift:126–146。先露出刷新并确认返回旧举报、附件，才检查补充入口；未证明真实重试坏了。 | L10423 · GroupRedesign:560 · V10 |
| 11 | 环境 | 访客登录后刷新邀请 · `testGuestInvitationRefreshesAvailabilityAfterLogin` | 密码框未得焦点，系统密码建议浮层覆盖，光标仍在账号。 | 不操作真实凭证，隔离自动填充环境重跑，登录后刷新未验。 | L11185 · GroupRedesign:182 · V11 |
| 12 | 环境 | 审批留言保留 · `testGuestLoginPreservesApprovalMessageAndRequiresConfirmation` | 同一登录辅助函数，自动填充挡住密码输入，未到审批。 | 隔离环境显式验证焦点，重验留言与二次确认。 | L11613 · GroupRedesign:182 · V12 |
| 13 | 环境 | 访客登录后返回小组 · `testGuestLoginReturnsToGroupWithoutAutomaticallyJoining` | 同一系统浮层，账号仍持有焦点，未进入登录后页面。 | 隔离环境复核返回与不自动加入，不代勾协议。 | L12008 · GroupRedesign:182 · V13 |
| 14 | 脚本 | 首页扫码已有成员 · `testHomeScannerExistingMemberOpensGroupWithoutTabBar` | 脚本期待直接到详情，实为已加入预览和“查看小组”。 | GroupInvitationLink.swift:46–47、GroupQRViews.swift:176、218。扫码和邀请链接分流，点查看后再验底栏。 | L12408 · GroupRedesign:27 · V14 |
| 15 | 已复测通过 | 阵容临时成员导入 · `testIncompleteRosterUsesOriginalMemberAndBatchFlowWithoutLosingMatchSetup` | 输入两行后点“选择选手”，18.78 秒至片尾键盘升起、弹层上移，没进选人页。 | 已在用例中稳定键盘与按钮位置；SE2 回归模拟器复测通过。 | L12947 · GroupRedesign:339 · V15 |
| 16 | 已复测通过 | 手动逐局比分 · `testIndependentSeatSelectionAndManualResultValidationWithoutSubmitting` | 点第一局 A 后输入失败，框 y=583.5–627.5，触点 y=587.9 靠近固定提交区，画面未出现焦点。 | 已在用例中将输入框滚至固定提交栏上方后再输入；SE2 回归模拟器复测通过。 | L13681 · GroupRedesign:937 · V16 |
| 17 | 脚本 | 单成员邀请位置 · `testOverviewInviteOnlyBeforeSecondMember` | 期待独立主邀请按钮。仅有一名成员但夹具保留历史，实际显示次级邀请和计分、补记。 | GroupExtendedModels.swift:129–138、GroupRepository.swift:1152。分离无历史与有历史，查 group_secondary_invite。 | L14495 · GroupRedesign:718 · V17 |
| 18 | 脚本 | 补记规则选项 · `testRuleOptionsUseSelectableChips` | 要求点开后即找到 11；录像 10 秒只见展开摘要和固定底栏，选项在下方，用例展开后未再滚动。 | GroupSupportViews.swift:288–292。滚动露出选项再验证选中与 21。 | L15656 · GroupRedesign:533 · V18 |
| 19 | 脚本 | 羽毛球改单打 · `testBadmintonOpeningCourtSimplifiedChineseAndSingles` | 用例先输入英文长姓名再切单打，却要求默认选手 A、B。实显刚才的姓名和蓝 A，已进计分板。 | MainFlowUITests.swift:7204–7264。按当前参赛人校验；另建无历史场景验默认名。 | L19434 · MainFlow:7263 · V19 |
| 20 | 已修复并复测通过 | 拳击菜单遮挡 · `testBoxingRoundControlsStayBelowOperationMenuAndDialogs` | 菜单确在前景，KO / TKO 元素仍可被查询，未证明触摸会穿透。 | 已在 `ScoreboardTemplate.swift:468` 为底层内容补 `.accessibilityHidden(showMenu)`；SE2 回归模拟器复测通过。 | L21574 · MainFlow:3738 · V20 |
| 21 | 已复测通过 | 多人自定义计分说明 · `testCustomAdjustHelpScrollsWithinWindow` | 说明已显示且边界检查过，但滑动报 visible frame is empty。录像可见浮层，未证实能滚到底。 | 已改用浮层内可见交集区域拖拽滚动并验证末行可见；SE2 回归模拟器复测通过。 | L22521 · MainFlow:829 · V21 |
| 22 | 脚本 | 黑八三人分组五球编辑 · `testEditPlacementEightBallTrio` | 17.04 秒点击时仍在随机分球动画，17.8 秒仍有彩屑，片尾才是无菜单的计分板。 | 等待分组动画结束并核实菜单已开，再验编辑；同轮其他三人玩法通过。 | L26519 · MainFlow:4731 · V22 |
| 23 | 脚本 | 板式网球编辑 · `testEditPlacementPadel` | 脚本在设置页等“开始”，实为双打“下一步”。 | MainFlowUITests.swift:4899。走完站位向导后再查编辑。 | L28435 · MainFlow:4899 · V23 |
| 24 | 脚本 | 软式网球单打编辑 · `testEditPlacementSoftTennis` | 复用入口先等“开始”，实际保留双打，显示“下一步”，尚未切单打。 | 先显式切单打，再校验入口。 | L30374 · MainFlow:4899 · V24 |
| 25 | 脚本 | 软式网球双打编辑 · `testEditPlacementSoftTennisDoubles` | 同一前置断言，双打设置显示“下一步”。 | 走完向导后再验双打改名。 | L30502 · MainFlow:4899 · V25 |
| 26 | 脚本 | 网球双打编辑 · `testEditPlacementTennisDoubles` | 切到双打仍直接点“开始”，录像是“下一步”。 | MainFlowUITests.swift:4775。按双打站位路径继续。 | L30998 · MainFlow:4775 · V26 |
| 27 | 脚本 | 黑八抢局帮助 · `testEightBallRaceHelpStaysBesideCenteredLabel` | 脚本假设默认抢局，实处于上轮三人分组五球，“车轮战”是可选玩法。 | 显式选择抢局，复核帮助图标和标题对齐。 | L31470 · MainFlow:4703 · V27 |
| 28 | 脚本 | 英文球局提醒帮助 · `testEnglishBookingReminderHelpOpensReadableSheet` | 未命中首页入口，3.5 秒可见 My Matches 及箭头，4.1 秒已越过标题，最终到最近记录。 | HomeTab.swift:1664–1678，脚本仅向上整页滑。小步定位后验帮助内容。 | L31973 · MainFlow:2155 · V28 |
| 29 | 脚本 | 英文记录本地化 · `testEnglishLocalizationSmokeHasNoChineseOrRawKeys` | 要求记录首页常驻 All，实际为搜索、My records 和更多菜单。 | RecordsTab.swift:107、135–140、183。到筛选面板检查 All，当前失败不证明漏译。 | L32375 · MainFlow:1965 · V29 |
| 30 | 已修复并复测通过 | 全部战绩夹具 · `testGameCatalogRecordDetailFixturesCoverAllPublicEntries` | 首轮断言旧常量 28 项，且因夹具存储与前序测试混用仅枚举到 8 种。 | 已通过 `AppTestRuntime.swift` 隔离 `GuestRecords` / `SignedInRecords` 夹具命名空间、`UITestRecordFixtures.swift` 显式落盘校验，并更新用例核验全部 31 项公开项目；SE2 回归模拟器复测通过（303s）。 | L43880 · MainFlow:5268 · V30 |
| 31 | 环境 | 首页分享邀请 · `testHomeShareInviteCanBeDismissed` | 强制参数未弹分享，录像有元旦促销横幅，活动窗口会阻止进入分享调度。 | HomeTab.swift:1384–1400。隔离活动窗口后验分享和取消，不修改真机时钟。 | L45335 · MainFlow:836 · V31 |
| 32 | 脚本 | 血战默认与首胡 · `testMahjongBloodBattleLocalDefaultsAndFirstWin` | 脚本在 WebView 找首胡坐庄，录像为原生血战设置，显示首胡坐庄摘要。 | 改按原生入口检查默认值和首胡，后者尚未到达。 | L45898 · MainFlow:3455 · V32 |
| 33 | 脚本 | 麻将横屏样式 · `testMahjongLandscapeStyleControlsRemainVisible` | 在 WebView 找开始，原生开始按钮已显示，尚未进入横屏。 | 按原生路径进入后验旋转与样式可见性。 | L46058 · MainFlow:3484 · V33 |
| 34 | 脚本 | 普通麻将菜单 · `testMahjongPhoneBoardAndMenu` | 在 WebView 找更多规则，原生面板已有该行。 | 按原生路径查规则、菜单和计分。 | L46210 · MainFlow:3599 · V34 |
| 35 | 脚本 | 民间九球首局顺序 · `testNineBallFirstUseRandomBreakerPrecedesUsageGuide` | 期望先随机开球，实际先使用说明，脚本未关闭。 | ScoreboardLaunchView.swift:540–541、689–707 明确说明优先。关闭后继续验开球与后续引导。 | L49924 · MainFlow:1409 · V35 |
| 36 | 脚本 | 乒乓双打换边改名 · `testPingPongDoublesRenameAfterChangingEnds` | 语音浮层已开，点双打为无效点，仍单打。 | 收起浮层并确认已切双打，再验换边改名。 | L58101 · MainFlow:2641 · V36 |
| 37 | 脚本 | 乒乓双打四人显示 · `testPingPongDoublesSetupShowsAllPlayersOnScoreboard` | 同一浮层，双打未选中，未进四人板。 | 固定语音和模式前置，核对四人。 | L58206 · MainFlow:2739 · V37 |
| 38 | 脚本 | 乒乓单打改名和手势 · `testPingPongSinglesNameEditAndScoringGestures` | 已进计分板，打开菜单时语音选项遮在上层，点编辑后未见文本框。 | MenuDialog.swift:510–519、602。收起语音浮层后再验证编辑，不据此判手势失败。 | L59018 · MainFlow:2684 · V38 |
| 39 | 脚本 | 深色打满制 · `testPlayAllSetupInDarkMode` | 局数菜单点击无效，前景为语音浮层。 | 等浮层关闭后验证深色选项。 | L59137 · MainFlow:5562 · V39 |
| 40 | 脚本 | 打满制偶数和自定义 · `testPlayAllSetupSupportsEvenAndCustomSetCounts` | 局数菜单未打开，仍在语音浮层。 | 先验菜单可交互，再验偶数及自定义。 | L59255 · MainFlow:5562 · V40 |
| 41 | 已修复并复测通过 | 篮球战绩备注 · `testRecordNoteSheetsHaveCloseControlsAndKeepSavedTextOnCancel` | 带篮球夹具启动进入 Record not found，未到 Note。 | 根因为战绩夹具与其他 UI 用例共用存储/身份状态导致跨用例干扰；经 `AppTestRuntime.swift` 隔离夹具命名空间与 `UITestRecordFixtures.swift` 落盘校验后，SE2 回归模拟器复测通过。 | L61277 · MainFlow:2073 · V41 |
| 42 | 脚本 | 横屏返回键 · `testScoreboardShowsBottomLeftBackButton` | 点开始时被语音浮层挡住，旋转后仍是设置页，尚无返回键。 | 先验证进入计分板，再查左下返回。 | L62559 · MainFlow:2767 · V42 |
| 43 | 脚本 | 使用说明重开 · `testScoreboardUsageHintSupportsFirstEntryAndMenuReopen` | 流程后段切双打失败，仍是语音浮层和单打。 | 切换前处理浮层，再验说明首开及重看。此项不等于比赛重开确认。 | L63187 · MainFlow:3059 · V43 |
| 44 | 脚本 | 希伯来语计分标签 · `testScoreTabShowsLocalizedRacketSportsTitle` | 脚本查 תוצאה，he 的 tab_score 实为 ניקוד，页面同资源。 | 按标签资源或 main_tab_2 定位，继续验标题和后续泰米尔语。 | L63328 · MainFlow:5410 · V44 |
| 45 | 脚本 | 自定义局数和分数 · `testSetupCompactCustomSetsAndPointsEditInline` | 自定义局数点击无效，语音浮层上出现试听状态，未进入编辑。 | 关浮层再验行内文本框和分数。 | L63452 · MainFlow:3246 · V45 |
| 46 | 脚本 | 自定义分数焦点 · `testSetupCustomPointsFocusesOnFirstTapAndSurvivesClearing` | 语音浮层持续覆盖，按钮存在但不可点，滑动没清掉遮挡。 | 先收浮层再测点击与清空保焦。 | L63863 · MainFlow:4721 · V46 |
| 47 | 已复测通过 | 拳击自定义回合 · `testSetupCustomRoundsFocusesOnFirstTap` | 已输入 6，点 3 后键盘不收且仍为 6。触点 (73.5,360) 处于键盘升起、布局上移过程。 | 确认非产品缺陷，等待布局稳定后点击预设正常失焦并切换；SE2 回归模拟器复测通过。 | L64079 · MainFlow:3362 · V47 |
| 48 | 脚本 | 数字方形选项 · `testSetupNumberChoicesUseCompactSquares` | 首个项目乒乓球被语音浮层覆盖，无可点击数字，尚未量尺寸。 | 关浮层后逐项目量尺寸，不能算其余六项均失败。 | L64886 · MainFlow:3315 · V48 |
| 49 | 脚本 | 斯诺克双打犯规 · `testSnookerDoublesAlternateShotsAndHandover` | 脚本找“队友错序击球”，实有“打错顺序”开关。 | SnookerScoreboardView.swift:1257 使用 snooker_order_error。校正定位后验证罚分、交杆。 | L65897 · MainFlow:4361 · V49 |
| 50 | 已修复并复测通过 | 斯诺克双打再来一场 · `testSnookerDoublesRecordShowsBreakAndRestoresSetup` | 战绩已打开、重开配置已恢复，开球弹层出现时仍能查到 snooker_ball_1。 | 已修复：`SnookerScoreboardView.swift:790` 将 `showFinishedRecordDetail \|\| showGameOverDialog` 纳入 `openingPending`，重开时底层旧板浮条同步移除；SE2 回归模拟器复测通过。 | L66552 · MainFlow:4253 · V50 |
| 51 | 脚本 | 开另一场免确认 · `testStartingAnotherMatchOpensScoreboardWithoutConfirmation` | 英文语音浮层挡住第一次 Start，停在设置页，未到第二场。 | 先确认首场已开始，再独立验第二场免确认。 | L68154 · MainFlow:2779 · V51 |
