# iOS 3.7（380）隔离回归续验

2027-01-02，HEAD e70d9b71e89331368bd766759bf4cbeecee73bcc 加工作区未提交差异。此前 1 月 1 日审计里的“每 5 分换边”和“21 分必定每 5 分换发”仅为当时观察，均已废止。此前发布门禁结果不能用于这次新构建。

原 PID 6249 的批次 20270101T163707683506Z-ios37-regression-20270102 只有中断日志，没有可核对的结果包。续验原始日志、测试包及截图在 /Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20270101T170225604280Z-ios37-resume，依项目策略会过期。仅操作隔离 SE2（475E324C）和巡检 46mm（4FBE3F68），未接管手验配对或真机。

## 规则与恢复

- 仅乒乓球 21 分制单打、双打显示“每 5 分换发”。新开局默认关，每 2 分换发。开启后每 5 分换发。20 平后均逐分换发。发球选项不触发换边，保留局间和决胜局换边。协作、战绩字段用 pingpongServeEvery5，手机与手表联动计分语义升为 3，旧规则不能继续混用。
- SE2 首轮程序 FF263824。link21default、link21help、serviceOn 为单打默认、提示及开启。two、four、fivepoints 中 2 比 0 和 4 比 0 左发，5 比 0 右发，面板未换色。undo5 回到 4 比 0 左发，resume5bar、resumed5 证实重记再退出恢复到 5 比 0 右发。tie20、after20、tie21 中 20 平左发、21 比 20 右发、21 平左发。双打 double21、doubleconfirm、double0、double2、doubleUndo 记录默认关、确认顺序、红 A 发蓝 A 接、蓝 A 发红 B 接、撤销后复原。上述文件名加 P.png。
- core.log 的 60 套件 619 项通过，含 2 和 5 两组逐分轮转。bft.log 补跑成功。promote.log 的 44 个目录均已通过生成校验，手机及 Watch 各 47 种语言均有换发标题，手机均有说明，旧开关键已移除。未逐语言人工验读或试听。
- 46mm 首次运行 openW.png 暴露旧版待同步记录反复触发 RecoveryError 3。现仅隔离不兼容的非活跃重放队列，保留原始存档，不在当前版本持续请求重放。

## 隔离配对及全量单测

- Watch 84F572BF 与 SE2 FF263824（linked-uuids.txt），WCSession 模拟器配对 C054844A。升级后原表存档未清理，fixedWatch.png、watchreadyW.png 显示正常列表。watchpointsW.png、watch21pickedW.png、watch21selectedW.png 记录非 21 分无此项、21 分默认关及开启。
- pairedSetOnP.png、pairedOfferW.png、pairedStart、pairedTwo、pairedFour、pairedFive、pairedUndo、paircheck。无后缀者各有 P.png 和 W.png。选 21 分每 5 分换发，手机计到 2 比 0、4 比 0 两端左发。手表加第 5 分两端右发，手机撤销两端恢复左发，重记后结束联动。全程红左蓝右。联动实测为单打，双打另有单端 UI、联动载荷和表端重放单测。
- watchunit.xcresult 核对 193 通过，0 败 0 跳，含旧队列保护。unit.xcresult 首轮 1810 项，1805 通过，3 败，2 跳（主动 APNs 探测、3.7 未展示的启动素材）。通过项含换发与发接指示、语音文案、指南帧、撤销、恢复、战绩、Watch 启动载荷、2～50 个槽位字号随内容回弹。可写协作用 LocalDualDeviceRoomTests 的两个独立客户端、内存房间和实际协议编解码，覆盖单双打两种间隔，未连接线上房间。
- 首败 1 项为拳击菜单原先卸载计时层，打开时视图高度从 44 降至 0。修成保留布局、菜单显示时透明并屏蔽点击与无障碍访问。另 2 项 StoreKit 报价在切换地区后持续返回美国区 USD 3.49，首轮日志含真实商品标识，与测试配置的 internalID 10001 不符。价格断言未改，未执行购买。

## SE2 界面与原审计缺口

- ui.xcresult 首轮 24 项，22 过，2 败。篮球换边后编辑、篮球／九球／乒乓双打／网球编辑位置均过。斗牛双人、三人轮转、车轮战各验横竖两向，6 项全过。麻将横屏样式控件、九球竖屏出杆控件与三四人旋转计分通过。
- [第四人大金原图](ios-3.7-se2-nine-fourth-big-gold.png) 来自 ui-shots/E5494370-47B0-430A-92ED-A73821C94C1C.png。前三人分别 −10，第四人 30、大金 1，观察四格字号一致，统计三列两行，底部黑栏与统计分离。横屏附件 D7E9E51F-A5DF-4A07-AE1D-4C1B38A37A54.png 为系统设备方向原图。
- 6 类 Setup 入口核对共用 AdaptiveSetupDialogLayout 和 SetupDialogForm。SE2 通过自定义局分、桌上足球、轮次、斯诺克输入及乒乓单双打 21／11 分显隐与间距。UNO 输入 600 改选 1000，重开输入框读到 1000，再输入 850 改选 1000，开赛徽标 1000。UNO 第 10 人、多人第 50 人均实测滚动前后中区顶部和开始键位置不动，输入 Final 后末行完整位于可见区、操作区在键盘之上。ui-shots 下 07C34849-0FD6-424F-AC44-761DE2B4F488.png、1E297909-5FA2-43F5-AA60-14B4E805BF8A.png。未逐项目或逐语言手验所有输入框。
- 旧审计 51、续跑 10 和遗漏 32 项已有通过结果沿用，不重复。微信拆出协议提醒保持未选的独立用例已过。含代勾的后续步骤不运行。两项周末会员预览缺 JIFEN_REVENUECAT_SDK_KEY，未读取私密配置或操作购买。Duo 专属记录回看需要 iPhone19,4，SE2 不适用。
- 首败为篮球样式菜单旧标识和引导选 21 分时控件不可点。测试改用 displaySettings 标识，切换单／双打后处理语音浮层。加测同一 SwiftUI 窗口内四格主分长短变化。

## 定向复验与结论

- targeted.xcresult 的 3 项手机首败单测均过。StoreKit 中国大陆和海外 14 个地区在独立进程恢复正常，未修改价格、地区或断言。首轮返回美国区的根因未确定，保留原失败包。拳击计时层稳定后 UI 仍能找到隐藏的 KO，改为保留覆盖层布局并在菜单期间移除可操作按钮。
- uifix.xcresult 的四格实渲单测通过。uifix.log 的 Shared score ink heights 分别是四格全 42、全 24、全 42 像素，末格 8 → 8888 → 8。手机主分按同级可用尺寸取最小值，斗牛候场独立。补齐本机篮球样式预览与 Watch 各类计分面的分组。协作和投屏共用计分组件或对应渲染组。真实联动见上，未逐格量取每种项目和设备。
- uifix 两项 UI 仍败，进一步定位到新开局会复用上局每 5 分选项，投屏全屏切换本机未选中且时钟被按钮遮挡。SetupChoices 后续于 2027-01-02 13:17 统一为「21 分记忆每 5 分换发、非 21 分清 nil、显式 `initialSetup`/续赛/回放优先于本地记忆」（与 HOS `SetupMemory` 对齐）。样式切换命中区移入按钮并预留底部控件区域。
- verify.xcresult 最后 5 项全部通过。含单双打历史偏好与显式恢复、拳击布局、拳击菜单与弹窗交互、样式本机与投屏往返保留 12 比 0、乒乓首次引导与菜单重开。verified/ 中 basketball-cast-style、basketball-local-full、ping21-singles、ping21-doubles-serve、ping21-deuce、boxing_menu_above_round_controls 缩略图已目检，原图由对应测试附件导出。投屏另有外接渲染、分页、发球指示、字号单测，无物理外接屏或 AirPlay 接收端实测。语音核对播报载荷、触发与文案，未做系统音频听测。
- 分批累计手机单测 1810 项中 1808 有通过结果、2 条件跳过，另加四格像素与新开局偏好 2 项通过。首批 24 项 UI 加拳击共 25 项均有通过结果。按不重复已过用例的要求，未在最后修改后再跑一轮全套。未操作手验 iPhone 17 与 Watch 42mm、未付费、未提交或发布。git diff --check 通过。每批构建和测试均通过共享 fcntl 独占锁串行执行。

## StoreKit 隔离复核（2027-01-02 02:24）

**结论**　已复现模拟商店切区时商品和地区短暂不同步，确认原测试存在取样时序缺陷。未复现首轮全程锁在美国区的现象，不能据此认定首轮完全由短暂延迟引起。未发现产品接受跨区旧报价的证据，未修改产品代码或发布 scheme。

- 首轮保留在上方 ios37-resume 的 unit.xcresult 和 unit.log（6543 行起）。大陆和海外报价分别在 3.169、40.338 秒后失败。14 个非美国地区在原有等待后仍返回 USA，USD 3.49。失败对象的商品标识为 6807102027，模拟配置 internalID 是 10001。只凭这些记录无法确定是此前初始化的连接、缓存还是测试会话未生效，也不能判断是否发生网络请求。原 targeted.xcresult 中同两项独立复测通过，耗时 0.038、0.279 秒。
- 本次仅用隔离 SE2 475E324C、临时 SKTestSession、共享 Python flock、单测试进程、并行测试关闭。外部批次 /Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20270101T181215476223Z-ios37-storekit-isolation，原始结果受保留期限限制。original.swift 和 probe.swift 分别保留原用例与诊断探针。未启动支付或使用账号。
- probe.log 和 probe.xcresult 三项探针失败。按原先先取商品再读地区的顺序，CHN 商品已为 CNY 20 时读到 DNK，CAN 商品为 CAD 4.99 时读到 PRT。另在保留美国模拟会话的情况下切到中国区，首次地区仍为 USA。探针还发现仅修改 en_US 名称不能作为其他语言的来源证据，非英语得到原引用名 Lifetime。此项探针断言失败不计为价格错误。原先等待后地区可恢复，已取出的商品却没有重新核对其来源。
- 只改 jifenTests/WeekendMembershipTests.swift。每个模拟配置的地区名称、引用名都带地区标记。最多等原有 3 秒确认当前地区后才查商品，再核对地区和标记，两者任一不符直接失败，不重试价格、不跳过、保留原价和币种断言。新增美国会话结束后切到中国区的回归用例，实测旧报价被 MembershipStoreQuote.currentProduct 与 NewYearLifetimeOffer.price 拒绝。
- fixed.xcresult 和 fixed.log 记录大陆、海外 14 区、旧报价拒绝分别 0.128、1.613、0.225 秒，3 过 0 败 0 跳。fixed.sha256 与复验代码一致。未重跑无关测试或全套前序，未验证真实商店。

## 原批次手机单测复验（2027-01-02 02:33–02:36）

**一次全量复验未复现持续串区。** 本次 jifenTests 共 1813 项，1811 通过，0 失败，2 跳过，分别为 APNs 主动探测、Watch 介绍素材条件检查，与首轮相同。大陆报价 0.033 秒、海外 14 区 1.678 秒，逐区核验模拟标记、地区、币种和价格。新增美国切中国拒绝旧报价也通过。首轮拳击覆盖层失败项本次通过。以上为本次独立单批结果，保留前文首败与定向结果。

- 原批次和本次 HEAD 均为 e70d9b71e89331368bd766759bf4cbeecee73bcc 加各自未提交差异。WeekendMembershipTests.swift 与定向修复批次 fixed.sha256 一致。两份日志第 3 行命令去掉结果路径后完全相同。均为 jifen scheme 的 test -only-testing:jifenTests，-jobs 2 仅限制构建，-parallel-testing-enabled NO，复用 Jifen37Independent。xcresult 均为 Test Scheme Action，隔离 SE2 475E324C-14F8-4707-8BF5-D378E1672ABA，arm64，iOS Simulator 27.2（24B8117）。本次独占同一 Python flock，等锁 489 秒，持锁 144.7 秒。未运行 UI 或手表测试目标。
- 比较两次日志逐条 started 与结束事件，无测试方法交错。首轮 1810 个唯一方法在新批次中全部保留且相对顺序完全相同。新序号 1387 插入四格缩放回弹，1677 插入乒乓新局偏好，1812 插入美国切中国旧报价拒绝。最后一项在原两条报价用例之后，未给它们预热。
- 大陆报价由 1799 移至 1801，仍紧随 WechatCallbackRouterTests.testUniversalLinkSDKRejectionIsNotReportedAsHandled。随后依次是元旦自动弹层、失去资格、活动窗口、地区定价、错误窗口校验、终身套餐校验、JSON 数值窗口这 7 项，海外报价由 1807 移至 1809。未发现前序调换，无法据此还原后台任务、系统缓存或服务连接的时序。单次未复现不能证明首轮持续返回美国商品的根因已经消除，未再重跑。
- 新批次 /Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20270101T182522627775Z-ios37-storekit-full 内有 unit.log、unit.xcresult、首轮和本次摘要、两份带序号的完整方法清单、compare.py 和 comparison.txt。外部证据按项目策略会过期。首轮结果包未更动。
