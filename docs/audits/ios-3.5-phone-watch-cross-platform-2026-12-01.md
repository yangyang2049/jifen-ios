# 全能计分器 3.5 手机、手表与联动检查

检查从 2026-12-01 开始，时间均为北京时间。iOS 和 watchOS 使用版本 3.5（90），源码为 `c39d9286`。安卓国内版对照提交为 `4e8e080c`，与 3.5 分支 `efa1cf27` 的文件树相同，手机和 OPPO 手表版本均为 3.5（350）。鸿蒙以 `a25ec2a3` 为基线，实际检查的工作区含未提交修改，包配置为 3.5（351），无线真表上的已安装包为 3.5（350）。各端版本号独立。

## 已定位的用户可见问题

| 优先级 | 现象和影响 | 复核依据与处理建议 |
| --- | --- | --- |
| P2 | **Watch 联动网球记录在 iPhone 逐分回放中用了另一套比分。** 标准局的球场显示 15 比 0、15 比 15、30 比 30、40 比 30。打开同一场 Watch 联动记录，逐分回放和结束行显示 1 比 0、1 比 1、2 比 2、3 比 2。五个得分事件都在。 | 记录投影保存的是得分次数，详情直接拼接两个整数。建议按该分所属的普通局或抢七局格式化，覆盖平分、占先和局末。保留原始事件供旧记录使用。[记录投影](../../Packages/JifenCore/Sources/RecordCore/ScoreActionProjector.swift#L136) · [详情比分](../../jifen/Features/Records/ScoreboardRecordDetailPage.swift#L847) |
| P2 | **iPhone 法语界面的常用球员名称页混入英语。** 从首页打开法语的名称管理，标题和新增按钮已翻译，同屏的个人标识、设备状态和关联入口却显示 “Me”、“On this device”、“Link names I have used”。 | 运行界面和编译后的语言包都已复核。参与者身份表有 62 个英文键，仅随英语、简中和繁中打包。建议将此表纳入现有生成与验收流程，并在法语界面复测。[取词函数](../../jifen/Features/Identity/ParticipantIdentityStore.swift#L414) · [关联入口](../../jifen/Features/Identity/ParticipantIdentityViews.swift#L94) |
| P2 | **Apple Watch 十秒挑战按下停止时可能少计时间。** 它将最近一次 10 毫秒定时器回调的值保存为成绩。主线程延后处理定时器时，结果依赖最后一次刷新。 | 已对照三处实现。iPhone 用单调时钟在停止时重算，鸿蒙手表同样在停止处理里重新取时。建议 Apple Watch 在停止动作内计算最终耗时。此次未在真表量化误差。[Apple Watch](../../jifenWatch%20Watch%20App/Tools/WatchTenSecondChallengeView.swift#L316) · [iPhone](../../jifen/Features/Tools/TenSecondChallengeView.swift#L275) · [鸿蒙手表](../../../jifen-hos/wearable/src/main/ets/pages/tools/WatchTenSecondChallenge.ets#L176) |

## iPhone

计分目录共有 29 个顶层入口。小球 7 项，足球 2 项，篮球 3 项，排球 3 项，台球 4 项，其他运动 4 项，牌类 4 项，通用计分 2 项。单打和双打等多个玩法共用一个设置入口。iPhone 17 上还逐一打开了七种计时工具。围棋、象棋、国际象棋、国际跳棋显示各自的棋钟设置，魔方、秒表及倒计时进入各自操作界面。29 种玩法均从普通目录实际开局进入计分界面，专业规则另由各专项覆盖。[手机目录](../../jifen/Features/Shared/GameCatalog.swift) · [设置与导航](../../jifen/Features/Scoreboard/ScoreboardTab.swift)

| 范围 | 本轮证据 |
| --- | --- |
| 比赛规则、进度和记录 | 执行共享 Swift 包、手机单元测试、手机常规 UI、紧凑屏专项和多人计分专项。联动网球另走完整开局、得分、恢复、收局、回看。对当前生成的 29 个记录项目，在普通记录列表滚动找到全部 29 项，并逐条打开对应详情夹具，全部显示“再来一场”。多人计分另有最终排名和操作明细。 |
| 首页、工具、资料及历史 | 复核首页和计分导航、常用名称及历史详情。编译产物检查覆盖手机与手表全部 47 个本地化目录。主词表各语言键集齐全，手机 2,720 项、手表 387 项。 |
| 多语言 | 44 个生成语言的严格校验为零阻断，另有 6,593 条警告。编译产物的 ParticipantIdentity、QRScan、WechatBinding、VIPCommunity、WatchLinkIntro 等独立词表只有三种语言。在法语 iPhone 模拟器上已复现上表的参与者名称问题。WatchLinkIntro 本身设置了显示语言条件，其余词表的触达范围需按各入口判断。 |
| 群组、赛程、通知 | 常规测试涉及报名和临时成员、编排、权限、入群、举报、结果及订正。通知导航检查通过，批量通知的 8 项生产方法回归通过。本地 WebSocket 场景验证了拒绝握手后按约 1、2、4、8、16 秒重连。测试反馈与业务影响见下文。 |
| 账号、订阅、推送和投屏 | 覆盖本地实现、测试夹具、APNs 的 Debug/Release entitlement 和跨端展示契约。没有使用正式账号购买、发起生产推送，或在外接屏上完整播放一场比赛。真实 APNs 注册探针为选择运行的测试，本轮跳过。 |

## Apple Watch 与 iPhone 联动

Apple Watch 的注册表有 22 个可联动项目标识，含多个双打变体。独立手表首页、手表得分视图和手机发起开局的能力分别核对。SE 3 的 40 毫米屏幕运行常规与跨项目 UI。Ultra 4 的 49 毫米屏幕用于配对会话和记录验证。计数器记录按现有实现保存在手表本地。[Watch 项目表](../../Packages/JifenCore/Sources/LinkCore/WatchSportRegistry.swift#L48) · [手表入口](../../jifenWatch%20Watch%20App/WatchRootView.swift) · [本地计数记录](../../jifenWatch%20Watch%20App/Managers/WatchRecordManager.swift#L176)

在配对的 iPhone 17 与 Apple Watch Ultra 4 模拟器上使用应用正式的 WatchConnectivity 收发路径，测试记录写入独立夹具目录。两端均为 27.2 系统。

| 操作 | 两端观察 |
| --- | --- |
| 手机选择标准网球并在手表开始，手表确认 | 两端进入同一场比赛。手表需要在确认倒计时内响应，重试后成功。 |
| 手表给左方加一分，再由手机给右方加一分 | 手机收到 15 比 0，随后两端都显示 15 比 15。 |
| 手机给左方、手表同时段给右方加分 | 两端收敛至 30 比 30，两次操作都进入记录。 |
| 终止手表进程，手机再为左方得分，重开手表并点继续 | 手表恢复为 40 比 30。已恢复的比赛仍可正常结束。 |
| 结束并检查手机与手表本地记录 | 两端各一条。同一比赛 ID，6 个明细事件 ID 逐项相等，包含 5 次得分和 1 次结束。手表记录状态为 sent。手机能打开这条记录。 |

该配对验证覆盖实际的系统消息通路、进程重启和最终落盘。本轮没有可用的实体 iPhone 和 Apple Watch 配对，因此真表锁屏、抬腕唤醒、无线离线后跨较长时间回补等条件仍待设备验收。其余联动项目通过注册表、共享规则、单元测试及界面专项核对。

另在 49 毫米手表上独立开了一场羽毛球。单点左方得 1 分，长按打开比赛菜单，两次确认结束。手表随后自动回传，手机和手表各有一条相同 ID 的羽毛球记录，比分为 1 比 0，事件 ID 逐项一致，手表同步状态为 sent。

## 鸿蒙和安卓对照

| 比较项 | 结果 |
| --- | --- |
| 项目标识与大屏展示 | 跨端项目脚本按 35 个计分标识及 4 个棋钟标识比对，覆盖共同契约中的 39 项。另一脚本验证了 iOS、鸿蒙、安卓国内版及安卓 Google 版的 12 组展示约定。Google 版仅参与此项源码对照。不同端将双打、计时器和工具拆分的方式不同，39 与手机首页按钮数量不可直接相减。[项目映射](../../../jifen-hos/scripts/test_cross_platform_game_type_parity.mjs) · [展示协议](../../../jifen-hos/scripts/test_cross_device_protocol_parity.mjs) |
| 手机和手表共同记分 | Apple 平台完成上述一场配对实测。鸿蒙当前工作区列出 21 个联动标识，这 21 个均在 Apple 注册表中，Apple 另有桌上足球双打。Apple 和鸿蒙手表的篮球联动只列投篮训练。鸿蒙两端正式业务逻辑的收发、重连和补发通过主机脚本，传输使用模拟 WearEngine 通道。另在鸿蒙真表打开已安装应用，布局显示现有主队 3、客队 1，保留了原对局。鸿蒙手机本轮离线，无法核验实体双端收发。[鸿蒙能力表](../../../jifen-hos/shared/src/main/ets/linkedScoreboardSync/linkedScoreboardCapability.ts) · [鸿蒙往返测试](../../../jifen-hos/scripts/test_linked_dual_score_roundtrip.cjs) |
| 安卓手表 | 国内工程的 OPPO 手表是独立应用，有 21 个运动入口，模块的 65 项测试通过。本轮额外用独立包名在实体 OPPO OWW221（API 30，378 × 496）走完羽毛球开局、加分、长按、结束、列表和详情。界面显示红方 1 比 0，独立测试库仅有一条已结束记录、一次得分。验收后卸载临时包并验证手表恢复 USB 充电与息屏。篮球入口对应投篮训练。当前工程还没有手机手表配对、实时比分或记录回传通道，此处为平台能力差异。[OPPO 手表](../../../jifen-android/wear-oppo/src/main/java/com/douhua/jifen/oppowatch/ui/WearApp.kt) · [安卓联动立项说明](../../../jifen-android/docs/android-watch-link-todo-2026-11-26.md) |
| 九球 | 安卓个人九球新增可直接选用的旧规则 Classic。iPhone 和鸿蒙当前新开局的主选项仍为民间和赛事两类。民间玩法里的经典分值预设与旧版完整规则不同。此差异只涉及新开个人局。[iPhone 九球设置](../../jifen/Features/Home/Components/NineBallSetupDialogView.swift) · [安卓旧规则入口](../../../jifen-android/app/src/main/java/com/douhua/jifen/screen/score/NineBallSetupDraft.kt) |
| 英文目录、群组标识 | iOS 英文界面保留气排球，安卓国内英文目录仍隐藏该入口。iOS 同处的注释还说英文隐藏气排球。iOS 群组页保留 Beta 提示，鸿蒙基线已经移除。这两项宜按产品既定范围判断。[iOS 英文过滤](../../jifen/Features/Shared/GameCatalog.swift#L205) · [iOS 群组标识](../../jifen/Features/Groups/GroupViews.swift#L60) |

## 回归执行

| 对象 | 通过 | 失败 | 跳过 | 执行范围 |
| --- | ---: | ---: | ---: | --- |
| JifenCore | 480 | 0 | 0 | 17 个 XCTest 和 463 个 Swift Testing，用本地 Swift 包独立执行 |
| iPhone 单元测试 | 1,141 | 0 | 1 | iPhone 18 Pro。真实 APNs 注册探针需显式开启 |
| Apple Watch 单元测试 | 167 | 0 | 0 | 配对的 Ultra 4 |
| Apple Watch 界面 | 30 | 11 | 0 | SE 3 40 毫米，含 23 项跨项目操作用例，排除两套宣传采集 |
| iPhone 紧凑屏计分专项 | 6 | 2 | 0 | 篮球犯规长按、拳击和补时、掼蛋、升级、乒乓球局末、多人非法人数通过。综合编辑面和斯诺克用例失败 |
| iPhone SE 键盘专项 | 1 | 0 | 0 | 从键盘输入的计分板退出后，实际恢复竖屏标签栏 |
| iPhone Duo 全屏工具和倒计时 | 2 | 1 | 0 | 倒计时系统返回、工具栏和弹幕返回通过。魔方退出判定另行复测 |
| iPhone 多人计分门槛 | 3 | 0 | 0 | 紧凑屏 iPhone，实际执行仓库发布门槛脚本，验证首次触碰、翻页和双击退出 |
| 安卓手机单元测试 | 2,518 | 2 | 0 | 国内 officialDebug，强制重新执行 |
| 安卓手表和共享模块 | 324 | 0 | 0 | OPPO 手表 65、计分引擎 62、shared-core 197。shared-model 本身没有测试源 |
| 安卓多人计分门槛 | 4 | 0 | 0 | 独立 Android 16 模拟器，官方变体的测试包 |
| 鸿蒙主机检查 | 22 | 0 | 0 | Node 24 下重新运行的 22 个脚本，含两端状态运行时、记录、项目目录、群组、篮球时钟与投屏 |

## 失败复核及用户影响

- **群组界面回归。** 报名页测试期望取消时再弹一次确认，当前实现直接关闭，这与安卓和鸿蒙的关闭处理一致。临时成员表单的操作已移入顶栏，早期断言仍查找第二处底部取消键。解散菜单项的像素断言测得零个红色像素。iOS 和安卓当前一级菜单都采用普通文字样式，iOS 的最终确认按钮才带破坏性动作角色，旧回归仍要求一级菜单为红色。未执行真实解散。在紧凑屏上用相同扫码夹具实际进入审批制小组预览，显示正确的八位组号，滚动可见审批留言和“申请加入”。举报页代码仍要求资料已加载才开放提交，本轮测试报错发生在查找错误文案时。[报名页](../../jifen/Features/Groups/GroupRegistrationEditor.swift#L151) · [临时成员操作](../../jifen/Features/Groups/GroupManagementView.swift#L60) · [举报提交条件](../../jifen/Features/Groups/GroupEvidenceReportSheet.swift#L45) · [iOS 菜单](../../jifen/Features/Groups/GroupDetailView.swift#L254) · [安卓菜单](../../../jifen-android/app/src/main/java/com/douhua/jifen/screen/group/detail/GroupDetailScreen.kt#L476)
- **记录目录断言已经落后于产品目录。** 当前实现按整个 GameCatalog 生成 29 个不同项目的记录，旧 UI 测试仍要求 28 个，并且本次滑动只收集到 20 个。独立走查用普通滚动找到了全部 29 项，每条详情也能打开。建议让测试从当前目录取得预期集合，按项目标识核对列表与详情。[夹具生成](../../jifen/Features/Records/UITestRecordFixtures.swift#L20) · [旧断言](../../jifenUITests/MainFlowUITests.swift#L2445)
- **常规 scheme 带入了采集测试。** 三个群组采集用例均因缺少专用源快照或哈希失败。默认 scheme 仅排除了三套其他采集类。单独提供快照的采集入口和普通回归需各自在相应 scheme 执行。[默认 scheme](../../jifen.xcodeproj/xcshareddata/xcschemes/jifen.xcscheme#L87)
- **手表 UI 的 11 项失败。** 包括训练与恢复入口文字、射箭滚动、羽毛球长按、计数器、黑八与九球入口、乒乓球进程终止、毽球等多项目导航、十秒挑战入口，以及两个九球选手操作。40 毫米九球双人用例的原始截图显示玩家 1 在上、玩家 2 在下，两张标作“开球人”和“对方”的操作截图实际都打开了玩家 2。测试对两人使用同一高度、左右不同的坐标。计数器有独立的保存和归零用例通过，羽毛球长按也已在 49 毫米手表复现成功。40 毫米上未复核的命中与滚动仍需逐项验证。[九球选手点击](../../jifenWatch%20Watch%20AppUITests/WatchNineBallUITests.swift#L141) · [九球资格规则](../../jifenWatch%20Watch%20App/Scoreboard/WatchNineBallScoreView.swift#L22)
- **紧凑屏的计分专项。** 综合编辑面测试报找不到计分入口。通过普通界面在 iPhone 17 逐一滚动点开了全部 29 个设置页，均匹配项目名称、提供开始操作并可取消。斯诺克专项未能按指定标识找到当前局的 1 分和下一局的 0 分。另走正常界面，三局制手动击入一颗红球得 1 分，手工结算后进入第 2 局、局分 1 比 0、台面分清零。局末旧画面停留的精确时长没有通过这条界面断言。[斯诺克手工结算](../../jifen/Features/Scoreboard/Sports/Billiards/SnookerScoreboardView.swift#L1091)
- **安卓壁球契约样例。** 生成测试用几何左右各连续加 11 分，重复到第五局。直接调用本轮编译的计分引擎复核，第 11、22、33 分后都是球员 A 赢局，第 33 分以 3 比 0 结束，第 34 分被拒绝，原因为 Already finished。用例的输入没有补偿局间自动换边，不能作为五局交替取胜的样例。[契约输入](../../../jifen-android/app/src/test/java/com/douhua/jifen/scoreboard/contracts/ContractFixtureGeneratorTest.kt#L80) · [壁球默认规则](../../../jifen-android/score-engine/src/main/java/com/douhua/jifen/scoreboard/score_core/s1/RallyDualSideSpec.kt#L130)
- **安卓群组编排夹具。** 用例期望可编辑场次改早后排到冻结场次之前，实际排序未变。夹具使用 1970 年的开始时间，当前规则在截止后仅允许修复缺人或空编排。本例已有席位且没有待修复标识，更新首先受编辑资格限制。当前失败无法单独验证仍在可编辑时间内的排序行为。[示例时间](../../../jifen-android/app/src/test/java/com/douhua/jifen/screen/group/activity/GroupActivityLineupTest.kt#L154) · [时间条件](../../../jifen-android/app/src/main/java/com/douhua/jifen/screen/group/activity/GroupActivityFormPolicy.kt#L33) · [更新入口](../../../jifen-android/app/src/main/java/com/douhua/jifen/screen/group/activity/GroupActivityLineupViewModel.kt#L246)

手机另外复核了两项普通回归失败。iPhone 17 从篮球球场返回首页后，继续入口能重新打开同一场 20 分钟篮球。乒乓球设置中的发球方播报开关从 1 变为 0，选项面板仍然可见。这两条路径在该机型上均可操作。

Duo 魔方的两次自动化点击发生在测试时间 139.53 秒和 142.79 秒，间隔超过应用的 2 秒退出窗口。在相同的 466 × 678 点折叠窗口上，实际以 0.38 秒间隔连按两次，成功返回计时目录。[魔方退出处理](../../jifen/Features/Timer/CubeTimerView.swift#L407)
