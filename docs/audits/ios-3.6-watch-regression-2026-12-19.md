# iOS 3.6（96）Apple Watch 完整自动化复验

2026-12-19 · 候选源码 `8ab4ed928070f8cbed912a8a2ad5de244bb676db`，实际 3.5（95）送审基线 `4e630495`。

本轮在独立检出的已提交候选源码上进行，并行开发中的工作区增量未纳入该构建。测试仅使用 iPhone 18 Pro、Apple Watch Ultra 4（49mm）、已配对的 46mm Watch 及补测用 Apple Watch SE（40mm）模拟器，未操作实体 iPhone 或 Apple Watch。

## 一、验收结果

| 测试 | 最终结果 | 内容 |
| --- | --- | --- |
| JifenCore 全量 | **497/497 通过**，47 套件 | 计分规则、记录投影、开局数据、联动协议、离线队列、恢复与幂等 |
| Apple Watch 全量单测 | **170/170 通过**，0 跳过 | 包含 Watch 计分设置 84 项、联动服务 23 项、记录缓存 18 项、计分流程 13 项等 |
| Apple Watch UI 全量回归 | **41/41 最终通过** | 首轮 32 通过、9 失败，修正用例夹具后分批复跑全部通过。含各运动、工具、设置、记录、2/3/4 人追分、斯诺克、键盘输入 |
| iPhone 联动专项单测 | **163/163 通过**，0 跳过 | PhoneWatchLinkServiceTests 39、BadmintonOpeningCourtTests 19、ScoreboardCatalogTests 100、WatchLinkIntroPresentationTests 5 |
| iPhone 开场站位 UI | **4/4 最终通过** | 既有 3 个用例及新增 Watch 开局入口用例。覆盖羽毛球、乒乓球、匹克球双打、简中单打及发往手表前的开场确认 |
| 配对模拟器实际通信 | **通过** | 初次 WatchConnectivity 探测 8 秒无应答；重启配对模拟器并重新装载应用后实际连接探测成功 |
| 配对模拟器实际联动计分与续赛 | **通过** | 发起羽双、手表接受、两端重启后续赛、手机加分到 1:0、手表加分到 1:1、双方即时同步 |
| 配对模拟器联动结算与记录 | **通过** | 手表结束，手机和 Watch 保存同一比赛 ID、比分 1:1、3 条动作（双方各加 1 分及结束）；手机记录详情实际打开，两个加分动作可见 |
| 匹克球 Watch 记录专项 | **通过** | 实际打分生成两条 `second_server`，记录包含蓝 A、红 A 的姓名，重启后从 Watch 记录详情核对正确文案 |

Apple Watch UI 的两个纯宣传/启动介绍图片捕获类 `WatchPromoVideoCaptureUITests`、`WatchIntroArtworkCaptureUITests` 属于素材制作任务，本轮从常规回归中排除。41 个常规 UI 用例全部执行。重复运行的同一用例按最终结果去重统计。

### 首轮失败及复验

| 用例 | 核实及处理 | 复验 |
| --- | --- | --- |
| `testMatrixArcherySecondSetFinish` | 远距离滚动到射箭入口的模拟器手势问题 | 通过 |
| `testMatrixBadmintonSinglesFullPath` | 原用例在 6 分局中休息触发后仍继续点击，无法打开菜单。调整为 5:5 撤销成 5:4，再触发 6 分局中休息、完成一局及结算 | 通过 |
| `testMatrixCounterIncrementOnly` | 对应计数器实际按钮标识验证 0 → 3 | 通过 |
| `testMatrixEightBallFullPath` | Watch 端实际入口为「八球」 | 通过 |
| `testMatrixPingpongSinglesFullPath` | 原用例用五局三胜要求 2:1 完赛，修正为明确选择三局两胜、每局 7 分后正常完赛 | 通过 |
| `testMatrixShuttlecockSquashPickleballBoards` | 测试连续完成三个独立项目时存在退出、滚动定位干扰，保留计分与撤销并加强断言，项目之间独立启动，以受控慢速滚动定位入口 | 通过 |
| `testMatrixToolTenSecond` | 工具实际名称为「掐秒挑战」 | 通过 |
| `testThreePlayerBreakerAndPayerFlows` | 原固定触点假设横屏，矩阵前序用例留下上下布局偏好。专项显式使用横向布局，验证开球人、大小金、付分人、修正及记录 | 通过 |
| `testTwoPlayerSmallGoldUnavailableForBreaker` | 同上，触点原来选中了非开球人；明确横向测试布局后验证开球人小金置灰 | 通过 |

复验批次为 `watch-ui-retry1`（2 通过/2 失败）、`watch-ui-retry2`（3 通过/1 失败）、`watch-ui-retry3`（3 通过/1 失败）、`watch-ui-retry4`（0 通过/1 失败）、`watch-ui-retry5`（1 通过/0 失败），最终合并为 41/41。完整结果逐用例保存在 `watch-ui-combined-result.json`。其中 Watch 单机跨项目退出手势曾发生模拟器导航干扰，真表仍建议确认。

iPhone 简中羽毛球用例曾因比分控件标识未暴露而失败，实机尺寸的模拟器截图及 UI 层级确认已正常进入单打；修正为验证菜单、双方单打姓名、初始比分及无开场站位弹窗后通过。新增 Watch 开局入口 UI 用例覆盖三项双打的站位调换和取消；业务代码未改动。改动的测试文件为 `jifenUITests/MainFlowUITests.swift`、`jifenWatch Watch AppUITests/WatchFullMatrixUITests.swift` 和 `jifenWatch Watch AppUITests/WatchNineBallUITests.swift`。实际配对/记录探测附加脚本只在本轮独立测试检出中执行。

## 二、3.6 改动专项核对

| 变更 | 已验证 |
| --- | --- |
| Watch 斯诺克末黑 7 分 | `testWatchSnookerFinalBlackOnlyOffersSevenPointFoul` 通过，验证末黑只出现 7 分选项的生产规则、即使请求 4 分也归一为 7 分并形成结局状态。斯诺克普通菜单、合法球、犯规和结算 UI 回归通过 |
| 追分名称与计分 | 2/3/4 人 UI、首局开球人标记、开球人的大小金可用性、普通胜、付分人、撤销及结算流程通过。首轮上下布局截图与复验横向布局截图均保留 |
| 匹克球双打记录 | 真实生成 `side_out` 与 `second_server` 动作，最终比赛 1:1；记录中正确显示蓝 A 获得发球权、红 A 获得发球权，未出现内部动作代码 |
| 双打发往 Watch 前确认 | 手机三种双打实际从「在手表开始」进入确认，交换站位、返回均通过；单测覆盖左右先发、换场、阵容、传给 Watch 的初始状态 |
| 联动实际计分与恢复 | 在已配对的模拟器实际发起羽球双打，Watch 确认接受。两端退出进程后均有原比赛续赛卡片，从 0:0 恢复。手机红方 +1，Watch 蓝方 +1，两端同为 1:1 |
| 联动结算 / 落库 | Watch 结束 1:1 的联动比赛，成功出现完赛遮罩。两端存储的记录使用同一个 ID，手机为已结束记录，双端分数和 3 条动作一致。手机记录详情显示双方各 +1，以及 1:1 的结果 |

真实配对探测首轮未在 8 秒收到应答。两端模拟器重启并重新装载应用后连接成功，实际发起、续赛、双向计分、结算均通过。第一次联动计分附加 UI 用例早于转屏结束读取坐标而失败；由同一场比赛恢复后成功完成双向计分。相关失败及通过证据均保存。

## 三、无实体 Apple Watch 时的模拟器补充验收

在同一候选源码上，使用 40mm 小表盘和 46mm 配对模拟器补测。

| 场景 | 实际结果 |
| --- | --- |
| 40mm 斯诺克末黑 | **通过**。UI 连续打完 15 颗红球及清台彩球，末黑面板只有 7 分罚球，判罚后出现局末状态，实际比分 65:7。 |
| 40mm 追分上下布局 | **通过**。2、3、4 人逐一进入计分板，核对开球人/非开球人的大小金按钮及小屏姓名、布局。 |
| 46mm Watch 独立比赛 | **通过**。上轮 1:0 记录延迟到达，重连后 Watch 收到确认。新打的羽球单打 2:1 自动回传，手机显示「手表记录已同步」，比分、双方姓名、5 条动作逐条一致。 |
| 乒乓球双打 | **通过**。手机右侧先发并交换双方队员，蓝 B 发、红 B 接。Watch 核对阵容并接受。手机红方得 1 分、Watch 蓝方得 1 分，Watch 结束比赛。两端 1:1，3 条动作一致，手机复盘确认。 |
| 匹克球双打与手机后台 | **通过**。每球得分制，右侧先发并交换双方队员，蓝 A 发、红 A 接。手机红方得分后退到桌面，Watch 蓝方得分，回到手机两端同为 1:1。Watch 结束，双方记录均为 5 条动作，含两次交换发球。 |
| 系统后台状态 | **通过**。iPhone 模拟器的系统日志记录 21:38:23.271 切到后台，21:38:38.637 回到前台。双方记录中蓝方得分时间为 21:38:29.105，落在后台区间内。两端截图同时记录手机桌面和手表 1:1。 |

小屏两项附加 UI 2/2 通过。截图见[斯诺克末黑](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T124926736947Z-ios36-watch-simulator-supplement/screenshots/small-watch-ui/testSupplementSnookerFinalBlackFoulUI/003-shot_snooker_final_black_foul_options.png>)、[四人追分](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T124926736947Z-ios36-watch-simulator-supplement/screenshots/small-watch-ui/testSupplementChaseVerticalAtSmallSize/009-shot_small_4_vertical.png>)、[独立羽球结算](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T124926736947Z-ios36-watch-simulator-supplement/screenshots/watch-independent/testSupplementIndependentWatchRecord/003-shot_standalone_watch_finished.png>)。

### 通信异常定位与复验

2026-12-19 在同一对模拟器上先启动 iPhone 应用，再启动 Watch 应用，等两端 WCSession 完成激活并变为可达，随后让两端 UI 测试接管已启动的应用。保留原配对及原有数据。计分、通信和存储使用候选源码 `8ab4ed92`，本次只在临时检出中调整测试脚本。

| 核对项 | 从 Watch 调用 WCSession 到 iPhone WCSession 处理的单向时间 |
| --- | --- |
| 上轮连接测试 | 消息 `D92E68D6`，21:13:49.956 发出，21:16:25.620 才交给手机，约 155.66 秒。应用等待上限为 8 秒。 |
| 本轮连接测试 | 消息 `6D33DB3C`，21:28:41.939 发出，21:28:42.250 交给手机，约 0.31 秒，界面显示「已连接」。 |
| 上轮独立记录 | 消息 `18C9D4DB`，21:14:53.249 发出，21:16:25.620 交给手机，约 92.37 秒。1:0 记录于 21:16:26.108 落库。|
| 本轮独立记录 | 消息 `BE618E19`，21:27:51.037 发出，21:27:52.081 交给手机，约 1.04 秒。手表于 21:27:52.364 收到回执。 |

上轮首次报「未安装」时，Watch 模拟器的系统通信进程 `wcd` 在 20:57:52 对本应用报告 `iOS app installed: NO`。稍后的独立探测与记录出现系统延迟投递，手表发送端已返回成功，手机系统通信进程直到 21:16:25 才集中向应用交付消息。证据指向模拟器 WatchConnectivity 安装状态及消息交付延迟。现有日志无法进一步确定系统服务内部延迟原因。复测未发现计分、回传或存储逻辑错误。

本轮 9 个附加 UI 用例最终全部通过。首轮脚本误用可选比赛标题、将「平局」预期为「比赛平局」、在换位界面尚未稳定时点击及过早读取后台状态。复测以实际详情页及动作、双方站位、系统桌面和进程日志核对。两次乒双、两次匹双和两条独立比赛共 6 个比赛 ID，每个 ID 在两端各一条，逐条详细动作一致，手表均为 `sent`，手机均为 `finished`。上轮 1:0 记录在重连时多次补发，同一 ID 只保留一条。

本轮最终通过用例保存 58 张截图，另有 30 张双端同步截帧。以下原始资料位于项目外，按保留策略到期清理。

- [双端对照图册，29 张精选截图](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T132434186052Z-ios36-watch-pair-recovery/index.html>) · [用例截图](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T132434186052Z-ios36-watch-pair-recovery/screenshots>) · [同一时刻的双端画面](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T132434186052Z-ios36-watch-pair-recovery/paired-frames>)
- [系统消息时间对照](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T132434186052Z-ios36-watch-pair-recovery/transport-timing.log>) · [手机前后台切换日志](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T132434186052Z-ios36-watch-pair-recovery/background.log>) · [六场比赛双端核对](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T132434186052Z-ios36-watch-pair-recovery/final-records-checks.json>)

后续按截图反馈精简了手机比赛详情的手表同步提示。基于同一候选加上这次界面修改，重新打开上述 2:1 记录，确认绿色标记可见、重复小字已移除，复盘仍显示完整动作。专项 UI 1/1 通过，图册最后一组为本次复验结果。[详情页截图](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T134532671877Z-ios36-watch-record-caption/screenshots/confirm/testRecordBadminton/002-match-overview.png>)

### 当前暂缓的实体设备验收

用户只有 iPhone，暂无 Apple Watch。这次无需用户亲自操作手表，以下实体条件暂记为未验证，后续具备设备时可补测。

- 实际腕上震动强度、节奏、声音以及全局开关的实际体感。
- 佩戴时抬腕、息屏、锁屏、表冠和手指操作，以及实体小表盘的触达体验。
- 真实蓝牙/无线链路中断、远离手机、实际系统后台调度、长时间运行及耗电。模拟器上的进程重启续赛已经通过。

## 四、截图与证据

原始测试批次为 `~/Library/Developer/jifen-ios-test-artifacts/runs/20261219T114522063052Z-ios36-watch-full-regression/`，根据项目策略到期清理。另导出 **310 张界面测试截图**，按测试批次、用例和页面名称组织。

- [截图索引（重点截图与批次）](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T114522063052Z-ios36-watch-full-regression/screenshots/README.md>) · [完整截图目录](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T114522063052Z-ios36-watch-full-regression/screenshots>)
- [Watch UI 合并结果](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T114522063052Z-ios36-watch-full-regression/watch-ui-combined-result.json>)
- [手机 Watch 开场站位截图](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T114522063052Z-ios36-watch-full-regression/screenshots/phone-watch-final-ui/testWatchStartOpensDoublesCourt>)
- [配对模拟器实际计分手机截图](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T114522063052Z-ios36-watch-full-regression/screenshots/real-pair-resume-phone/testQA36PairedPhoneResumeAndScore/001-real-pair-phone-both-scored-1-1.png>) · [Watch 截图](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T114522063052Z-ios36-watch-full-regression/screenshots/real-pair-resume-watch/testQA36PairedWatchResumeAndScore/001-shot_qa36_pair_watch_both_scores.png>)
- [匹克球第二发球人记录](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T114522063052Z-ios36-watch-full-regression/screenshots/watch-pair-record-final/testQA36SavedPickleballRecordDisplay/004-shot_qa36_blue_second_server.png>) · [手表联动结算](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T114522063052Z-ios36-watch-full-regression/screenshots/real-pair-finish-watch/testQA36PairedWatchFinishAndReturn/001-shot_qa36_pair_watch_finish_result.png>) · [手机记录详情](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T114522063052Z-ios36-watch-full-regression/screenshots/real-pair-finish-phone-retry/testQA36PairedPhoneFinishedRecordVisible/001-real-pair-phone-finished-record-detail.png>)
- 联动双方保存的同场记录摘要位于 `paired-finish-new-records-summary.json`，匹克球第二发球人记录专项为 `watch-pickleball-record-events.json`。
- [模拟器补测截图目录](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T124926736947Z-ios36-watch-simulator-supplement/screenshots>)，另有 [独立比赛记录持久化摘要](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T124926736947Z-ios36-watch-simulator-supplement/independent-record-summary.json>)。该批次记录了通信超时时的中间结果，后续验收结果见第三节。

本轮签收 Watch 候选的自动化与配对模拟器场景，最终归档仍需按项目要求复核候选源码及多人计分发布门禁。
