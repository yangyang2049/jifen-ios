# 鸿蒙 3.6 与 iOS 3.6 同步审计

2026-12-16 · 建议先解决跨端记错分和续赛中断风险，再安排新玩法。未改产品代码。分批执行与进度跟踪见 [分批执行总览](ios-3.6-hos-parity-batches-2026-12-16.md)。

## 范围与判定

- 鸿蒙按本地 3.5 `bf44a35b` 到 3.6（360）`4d6d9048` 的最终文件树核对。3.6 与合入后的本地 main 同树。排除 3.6.1 的篮球投屏、其余本地修改及长期 TODO。3.6 发布说明限定手机，手表仅核对这段历史中影响联动的源码。
- iOS 与 watchOS 按 3.6（96）本地 `00ac72bf` 及本次检查时的工作区核对。该提交领先本地记录的 origin/3.6 三笔。开始时已有 231 个已跟踪文件改动和 5 个未跟踪路径条目。本地成果单列，不能从提交号还原。其他工作树和独立分支不算当前版本。
- 24 笔提交按终态去重为 759 个文件，新增 290、修改 462、删除 7，净差异统计为增加 84,704 行、删除 9,502 行。entry 中有 449 个生产源码文件、123 个资源、12 个测试或依赖文件。另有 shared 18、wearable 27、脚本 113、文档 13、根目录及版本配置 4。七处删除是六个旧连接入口相关文件及旧休息胶囊，均有替代方案。
- 全量核对提交与路径清单，以用户行为和协议为单位合并重复改动，重点追踪入口、规则、存储、记录回放及显示。下表的“已覆盖”仅指对应行为有源码依据，不代表每种玩法、语言或真机路径均已验收。未逐行审译或逐像素比对。界面和交互差异按实际影响判断。

## 第一阶段　已有与缺口

### 1. 计分房间、投屏和恢复

按两端允许协同写入的项目标识去重，鸿蒙 **34**，iOS **33**，交集 **33**，仅鸿蒙有 `billiards`。单打和双打分开计，黑八、普通台球和九球各自独立。此数只衡量支持清单，不能换算为功能完成率。

| 项目族 | 双方都有的标识 | 鸿蒙独有 |
| --- | --- | --- |
| 双边基础项目 | simple_score、badminton、badminton_doubles、pingpong、pingpong_doubles、volleyball、air_volleyball、beach_volleyball、football、football_5v5、shuttlecock、squash | billiards |
| 球场 | tennis、tennis_doubles、padel、soft_tennis、pickleball、pickleball_doubles、foosball、foosball_doubles | — |
| 专项 | boxing、archery_dual、eight_ball、nine_ball、snooker、basketball_training | — |
| 牌类和多人 | multi_scoreboard、uno、doudizhu、guandan、shengji | — |
| 篮球 | basketball、three_basketball | — |

清单取自鸿蒙 `supportsCoScoringProject` 及其引用的四组常量，与 iOS [项目总表](../../jifen/Core/CloudSync/CoScoringProtocol.swift#L182)、[双边项目](../../jifen/Core/CloudSync/CoScoreS1Protocol.swift#L26)、[网球族](../../jifen/Core/CloudSync/TennisRoomProject.swift#L25)、[专项项目](../../jifen/Core/CloudSync/NativeSpecialtyRoomCatalog.swift#L55) 比对。前端目录还会受语言、模式和单双打选择影响。

| 状态 | 行为与依据 |
| --- | --- |
| 已覆盖 | 首页投屏和房间双入口、建房未开赛即高亮、板内邀请、短码创建或加入、分享、设备角色和读写权限、原生板、记录与外显。见 [首页](../../jifen/Features/Home/Components/HomeFeatureShortcuts.swift#L19)、[设备与原生路由](../../jifen/Features/Display/CoScoringRoomViews.swift#L1707)、[房间记录](../../jifen/Core/CloudSync/CoScoringRoomRecord.swift#L30)。没有把文档提到的扫码或每个入口均算作已验收。 |
| 已覆盖 | 按账号恢复、延迟结果失效、终态清理、网络超时和 5xx 保留、撤权清队列、换项目隔离、已确认快照与本地预览。见 [错误分流](../../jifen/Core/CloudSync/CoScoringAPI.swift#L281)、[恢复](../../jifen/Core/CloudSync/CoScoringSession.swift#L940)、[待确认项重算](../../jifen/Core/CloudSync/NativeRoomProjectBridge.swift#L74)。 |
| 部分 | 鸿蒙 `CoScoreJournal` 持久化待确认操作，恢复时校验账号、房间、角色、席位、协议和项目版本。iOS [恢复数据](../../jifen/Core/CloudSync/CoScoringSession.swift#L24) 有已确认比分等信息，篮球、S1、专项的待确认项分别存在内存中。进程终止后可能找回房间却找不回最后一次未送达的计分。 |
| 未覆盖 | 普通台球 iOS 已有本地自由计分，未接入房间。鸿蒙 `SportsSetupResultRules:652` 新开局不设目标，`S1CoScoringProject:406` 只对旧数据中的有效 winningScore 恢复抢局。不能把旧 maxScore 上限解释成获胜条件。 |
| 部分 | 鸿蒙斯诺克房间可按操作版本撤销。iOS [斯诺克菜单](../../jifen/Features/Scoreboard/Sports/Billiards/SnookerScoreboardView.swift#L439) 在房间关闭撤销。两端九球房间都限制本机撤销，不能把普通撤销直接开放给协同用户。 |
| 本地部分 | iOS 已有连接、外显空闲页和机械翻页钟。本地增加 [投屏插图](../../jifen/Features/Display/CastConnectionView.swift#L63)、房间插图和最近项目去重。鸿蒙取消房间搜索并列出不可选项，iOS [只列支持项](../../jifen/Features/Display/CoScoringRoomViews.swift#L703) 且保留搜索。 |
| 待实测 | 跨端房主与来宾互换、断线后重复确认、旧投屏和新房间互斥、低版本客户端、篮球双时钟漂移、只读按钮收起和结束后的停留状态。能进入同名计分板不足以证明这些组合等价。 |

### 2. 未完赛、记录与云端

| 状态 | 鸿蒙 3.6 | iOS 当前行为 |
| --- | --- | --- |
| 部分，优先处理 | 最近一次有效进度起 10 天内首页显示最近一场，满期仅隐藏。其他草稿仍可从记录继续 | [保留策略](../../Packages/JifenCore/Sources/PersistenceCore/PersistenceCore.swift#L131) 从开赛起算，超过 48 小时进入归档流程。[首页扫描](../../jifen/Features/Home/HomeTab.swift#L113) 选好一场后还会处理更早的普通会话，未满 48 小时也可能归档。活跃小组有额外保护。 |
| 部分 | 隐藏和放弃分开，3 秒内复核同一场、同一进度、同一操作，新增进度可重新显示 | [首页操作](../../jifen/Features/Home/HomeTab.swift#L979) 已有二次放弃，未见独立隐藏和完整进度校验。[归档](../../jifen/Features/Records/ResumeSessionLifecycle.swift#L98) 对有进度者先写历史再移除恢复数据，无进度者可直接清理。归档会失去续赛能力，不能等同于比赛记录被删除。 |
| 未覆盖 | 本地完整草稿有标记，可从详情继续原场或结束。已完赛统计排除草稿，旧云草稿和未知格式只读 | iOS 有草稿模型和会话仓库，但 [历史列表](../../jifen/Features/Records/ScoreboardRecordManager.swift#L1151) 筛选历史状态，[详情](../../jifen/Features/Records/ScoreboardRecordDetailPage.swift#L406) 的“再来一场”是新比赛。未见相同的多草稿列表和详情入口。 |
| 部分 | 按实际打球时间分段累计，续赛排除离场时长 | iOS 的 [局分概览](../../jifen/Features/Records/RecordSegmentOverview.swift#L17) 展示比分。时长仍可按首尾时间相减，例如 [球类](../../jifen/Features/Scoreboard/Sports/Rally/RallySessionStore.swift#L826)、[多人](../../jifen/Features/Scoreboard/MultiScore/MultiScoreboardView.swift#L1967)、[归档](../../jifen/Features/Records/ResumeSessionLifecycle.swift#L634)。 |
| 已有基础 | 账号隔离、稳定 ID、旧记录兼容、同场恢复、过滤无进度、避免已结束比赛复活 | iOS 有用户记录库、提交后清理、恢复 ID 和进度判断。加入多草稿后需复核访客切号、云端冲突、仅确认站位、撤销至空、Watch 联动与小组来源。 |
| 已覆盖主体 | 旧局分复盘、各局/节比分、射箭加赛、记录筛选、分享概览和时间线 | iOS 已有 [详情概览](../../jifen/Features/Records/ScoreboardRecordDetailPage.swift#L351) 和 [筛选](../../jifen/Features/Records/RecordsTab.swift#L373)。专用九球账本、三人及牌类系列赛仍缺。鸿蒙摘要重复键和资源拼接修复需按 iOS 实际显示验收。 |

### 3. 台球、双打与棋牌

| 状态 | 核对结果 |
| --- | --- |
| 已覆盖，默认值不同 | 双人黑八抢局、让局和达标结算已经存在。鸿蒙手机默认抢 3，快捷项 1/3/5/7/9。iPhone [默认抢 5](../../jifen/Features/Home/Models/SportsSetupDraft.swift#L627)，快捷项 3/5/7/13。Apple Watch 默认抢 3。鸿蒙目录为普通台球、黑八、九球、斯诺克，iOS [斯诺克排第二](../../jifen/Features/Shared/GameCatalog.swift#L128)。 |
| 未覆盖 | 三人车轮战和三人黑八，包括抽签、花色或号码分配、犯规与奖分、开球音效、专用台面、投屏、草稿、个人战绩与两两交手。鸿蒙 `BilliardsSetupMode:21–43` 明确只从本机黑八进入，房间和小组不开放。三人九球及随机配对不能代替它。 |
| 部分 | 九球经典、民间、比赛规则、付款人、交杆、金球连开、胜方或顺序开球、旧规则标记已有实现。[分数转移](../../Packages/JifenCore/Sources/ScoreCore/s2/NineBallChaseTransfers.swift#L42) 依据结算玩家计算下局开球。改判后重算整条链路仍需回归。 |
| 未覆盖 | 鸿蒙个人新局规则版本至少为 2 时进板选择首局开球人，可点人、随机、沿用或点球杆再选。iOS 有 [一次性球杆说明和手动菜单](../../jifen/Features/Scoreboard/Sports/Billiards/NineBallChaseScoreboardView.swift#L1128)，缺少上述流程。工作区的九球横竖屏调整不解决该缺口。 |
| 未覆盖 | 九球民间逐杆 4/6/9 球、球号和每杆动作、纠正与撤销、每局收支及逐杆详情。iOS [事件标题](../../jifen/Features/Records/ScoreboardRecordDetailPage.swift#L892) 能解释部分转分，不能还原每杆。鸿蒙另有每安装 3 场体验。 |
| 未覆盖，有协议风险 | 九球黑九、自定义罚分名称、金额、上一家/下一家/所有人/对家。iOS 能设置一般犯规分，未见指定收款方规则及房间回放支持。详情见第二阶段。 |
| 本地部分 | [斯诺克核心](../../Packages/JifenCore/Sources/ScoreCore/s2/SnookerScoreboard.swift#L95) 和手机已增加合法进球、自由球、同杆多红、最后黑球罚 7、平分重摆并清单杆。房间特殊进球解码仍有缺口。[手表罚分按钮](../../jifenWatch%20Watch%20App/Scoreboard/WatchSnookerScoreView.swift#L395) 仍列 4–7，和手机只留 7 不一致。 |
| 部分，涉及权益 | iOS 已有斯诺克抬头编辑、房间传递和投屏。未见鸿蒙 `MatchTitleAccess` 按设备限免 3 场、同场不重复扣次、房间确认后扣次和剩余次数角标。 |
| 已覆盖本机，联动有差异 | 羽毛球、乒乓球、匹克球双打已有浅色球场、换边换人、长名查看、发接提示和 [乒乓球下一局接发推导](../../Packages/JifenCore/Sources/ScoreCore/s1/DoublesRotation.swift#L239)。鸿蒙在提交开赛或发往手表前确认，iOS [进入本机计分板后确认](../../jifen/Features/Scoreboard/Sports/Rally/RallyScoreboardView.swift#L473)，排除已联动、恢复和协同板。传表前可选站位未对齐。 |
| 说明有出入 | 鸿蒙说明写四类双打，`SportsSetupDialog.needsOpeningCourt:2181` 只选羽、乒、匹。网球另有发接轮转，不能据此要求 iOS 增加同一张网球站位弹窗。 |
| 部分 | 掼蛋、升级已有每手结算与升降级，UNO 有目标分和每手积分，多人积分有轮次。鸿蒙 `cardSeries`、`unoSeries` 还允许同场接着开下一大局、统计胜局、区分达标/约定/未结、续赛及投屏复盘。iOS 未见同层级的系列赛模型。 |
| 不随本版引入 | 鸿蒙麻将改动依赖已有麻将玩法，包括记忆设置、草稿、换座和结算体验。iOS 3.6 主工作区未接入麻将，另有独立分支。 |

### 4. 其他计分、首页、小组与平台

| 状态 | 行为与取舍依据 |
| --- | --- |
| 已覆盖 | 五人制足球[手机](../../jifen/Features/Scoreboard/Sports/Football/FootballViewModel.swift#L112)和[外显](../../jifen/Features/Display/ScoreboardExternalDisplayView.swift#L3365)十分秒，足球哨声、蜂鸣及开球控制。篮球[吹哨先停钟](../../jifen/Features/Scoreboard/Sports/Basketball/BasketballScoreboardView.swift#L771)、3 对 3 和五人制犯规显示上限 10/5、节次与进攻钟。鸿蒙 3.6.1 的停表和球队暂停投屏标签单列到后续版本。 |
| 已覆盖 | 排球、气排、沙排[独立哨声与菜单去重](../../jifen/Features/Scoreboard/Sports/Rally/RallyScoreboardView.swift#L2181)，[交互端居中休息卡](../../jifen/Features/Scoreboard/Shared/ScoreboardAppearance.swift#L2066)与[显示端时间条](../../jifen/Features/Display/ScoreboardExternalDisplayView.swift#L3590)。 |
| 已覆盖主体 | 棋钟、魔方、秒表和倒计时有连续时钟或截止时间恢复逻辑。多人积分有分页、找人、轮次结算。鸿蒙小折叠外屏、横屏建议、退出转场与设备菜单不能直接套用，仍应查 iPhone 小屏和 iPad 窄窗误触。 |
| 已覆盖主体 | 小组场次明细、单场编辑带 [editingSessionId 和版本](../../jifen/Features/Groups/GroupScheduleEditor.swift#L453)、冻结场次、阵容不完整、权限、更正和异地计分提示、[双打与原规则](../../jifen/Features/Groups/GroupForms.swift#L251)、赛果确认或待确认提示、七色默认小组头像。小组台球按项目记忆规则是[本地修改](../../jifen/Features/Groups/GroupBilliardsPersistence.swift#L87)。 |
| 已覆盖主体 | 常用数据同步有 [429 与 Retry-After 退避](../../jifen/Features/CommonData/CommonDataCloudSyncManager.swift#L79)。首次推荐和练习、紧凑首页、预约、[随机和固定一侧配对](../../jifen/Features/Tools/RandomTeamPairing.swift#L32)、翻页钟和投屏等待页均有对应实现。 |
| 本地部分 | [工具排序](../../jifen/Features/Tools/HomeToolUsage.swift#L5) 按次数和最近打开排名，进程内稳定。iOS 在点击回调返回后记数，未确认页面成功显示。鸿蒙仅成功打开才记。开局 [SetupChoices](../../jifen/Features/Home/Models/SetupChoices.swift#L23) 已剔除名单、抬头和联动标识，接入首页、计分页、小组部分路径。仍须验证预设、预约和房间不会被记忆覆盖。 |
| 部分 | iOS 已有首次引导和 [动态操作演示](../../jifen/Features/Scoreboard/UsageHintAnimation/UsageHintAnimatedPages.swift#L13)，覆盖篮球、羽毛球、乒乓球、足球、普通台球和黑八。鸿蒙新增的羽双和乒双专门动画在 iOS 只有常规提示。 |
| 本地部分 | 跨年活动窗口均为北京时间 2026-12-25 至 2027-01-04 零点前。iOS [报价条件](../../jifen/Features/Membership/MembershipView.swift#L35) 为简中、终身商品、人民币且价格大于 0 小于 48，已有首页和设置入口、置顶套餐与划线价。未见同款首次引导促销和独立跨年自动弹窗计次，周末活动仍有独立入口。 |
| 平台处理 | 会员协议勾选、恢复购买、会员状态与社区入口已有对应实现。游客终身权益、价格变化、绑定账号和到期回退应按 StoreKit 实测。鸿蒙评价按有效完赛和冷却触发，iOS [默认第 5 次冷启动尝试一次](../../jifen/Core/AppReviewPrompt.swift#L5)。登录页微信跳转、清除数据提示、弹窗栏、英文标题、深浅色、无障碍、绿色操作按钮白字按本端组件检查。 |
| 部分 | 截至本工作区，按 `scoring_room_`、`co_score_`、`random_team_`、`court_`、`badminton_opening_` 五组前缀检查，分别有 60、41、10、10、10 个键在 44 个生成语言中全部等于英文。合计 131 个需复核，包含房间恢复和发接球提示。英文相同是筛查信号，专名需人工判断。 |
| 平台处理 | 鸿蒙轻量表机型、Wear Engine、前台路由、最低版本、手表入口及训练页适配不迁移。保留联动语义复核，尤其是匹克球第二发与换发不加分、左右换场后发球人、斯诺克完赛和撤销。Apple Watch 黑八缺 13 局快捷项，斯诺克选项也不同，见 [手表设置](../../jifenWatch%20Watch%20App/Models/WatchSetupModels.swift#L255)。 |

## 第二阶段　未同步项如何处理

### 优先处理，直接影响比分或续赛

1. **先补两种跨端房间回放。** 这是从源码推导的风险，尚未在实房复现。
   - 斯诺克。鸿蒙 `SnookerScoreboard:1850` 发送带 special 的 pot_ball，`SpecialtyCoScoringProject:325` 转为 PotBall。iOS [解码](../../jifen/Core/CloudSync/NativeRoomCueRules.swift#L390) 仅在 PotBallAsSide 读取 special。普通红球后同杆再进一红，第二颗可能被判为当前应打彩球而拒绝。自由球也可能被误当实球扣减。应兼容两种写法，校验普通进球、自由球、同杆多红后紧接彩球。
   - 九球。鸿蒙 `NineBallRoomBinder:15–24` 携带 penaltyAmount、penaltyReceiver、blackNine、penaltyName。iOS [回放](../../jifen/Core/CloudSync/NativeRoomNineBallRules.swift#L198) 未取这些字段，[犯规](../../Packages/JifenCore/Sources/ScoreCore/s2/NineBallChaseTransfers.swift#L51) 固定付给下一位。用四人局 A 犯规、每人收 4 验证，账本应为 **−12、+4、+4、+4**，下一杆仍按规则轮转。优先支持读、重放和保留字段。无法解释的事件应提示并限制写入。
   - 这两类问题可能只在历史明细或长局出现。iOS [回放失败会中断后续明细，超过 256 条会推进回放起点](../../jifen/Core/CloudSync/NativeRoomCueRules.swift#L7)。验收需同时比较实时快照、完赛明细和第 257 次操作，不能只看当下比分。
2. **补房间待确认操作的持久化和幂等恢复。** 先统一三种计分桥接层的恢复约定。分别模拟“服务端未收到”和“已收到但确认丢失”，杀进程重进后只计一次。切号、换项目、撤权、换席及终局均不得重发旧操作。无法判断是否已提交时保留核对入口。
3. **统一个人未完赛生命周期。** 首先停止首页扫描自动处置其他有效个人会话，再补记录列表和详情，最后切换首页 10 天可见规则与分段计时。只改 48 小时常量仍会丢掉第二场。验收用 A、B 两场交替续赛，49 小时、第 10 天、改备注、隐藏后再记分、同场进度变化后二次放弃、跨夜两段各 15 分钟共 30 分钟。小组和 Watch 的归属、结算与冲突保护单独保留。
4. **收尾斯诺克手机与手表。** 先确认本地共享核心随构建交付，Apple Watch 末黑只展示 7 分，校验实罚、平分重摆、单杆清零、下一局、撤销、旧存档和手机互控。房间撤销需以服务端版本为准，避免撤销另一人刚提交的新球。

### 建议同步，分功能验收

| 顺序 | 范围 | 完成条件 |
| --- | --- | --- |
| 1 | 普通台球房间 | 接通选择项目、板内邀请、只读、恢复、投屏和记录。新局自由计数，兼容有明确目标的旧局，黑八维持独立。 |
| 2 | 九球本地首局选人、自定义罚分和账本 | 仅新局触发一次，续赛、小组、房间、联动不重复选择。支持更正、撤销、多人收支守恒、下一局开球和投屏一致。 |
| 3 | 双打发往手表前确认站位 | 让手机、手表和外显使用同一原始阵容与换位参数，覆盖右队先发、两侧换人、换场、只确认未得分和恢复。 |
| 4 | 补译和本地改动验收 | 优先房间、双打和配对文案。通过翻译目录生成。核对新增 Swift 文件、插图及工程引用可以随同一修订构建，验证工具跳转失败不计数。 |
| 5 | 九球逐杆、棋牌系列赛、三人台球分别立项 | 建议先逐杆，再棋牌，再三人台球。每项独立覆盖规则、撤销、草稿、旧记录、复盘和投屏。三人台球先限个人本机，补齐三席身份和统计，暂不承诺协同。 |

### 有选择地吸收或暂缓

- **保留现有免费权益，单独决定商业规则。** 斯诺克抬头当前可用，直接套用三场限免会收紧原有功能。九球逐杆属于新能力，可另定试用策略。若启用，恢复、清空和同场改名不得重复扣次，房间等成功确认后再扣。
- **活动与评价以本端实际资格为准。** 跨年与周末优惠做互斥，核对原价、最新商品报价、已有终身权益和活动结束回退。首页横幅可保留，首次启动和自动强弹建议暂缓。评价可借鉴有效完赛门槛，保留系统请求机制。
- **保留搜索，按可发现性调整排序。** 普通台球补齐后，房间内无须为目录一致性增加大量禁用项。黑八默认档、手表快捷项、台球排序、引导演示节奏和视觉样式按端选择，已存偏好和旧规则优先。新手演示优先补容易混淆的双打发接。
- **不移植平台实现。** 华为支付与评价接口、轻量表白名单、折叠外屏代码、ArkUI 资源对象和组件替换、鸿蒙包配置与脚本本身不进 iOS。复用其验收场景。麻将、参赛者头像与 3.6.1 后续改动另行评估。

## 提交覆盖索引与验证边界

| 鸿蒙提交 | 核对范围 |
| --- | --- |
| `f1839b09`、`ac95dd1b` | 英文标题、引用、弹窗栏和登录选项 |
| `07a67446`、`d0342fca`、`82a297b5`、`521a9605` | 五人制、外屏、首页、计分与抢局，按最终开局规则去重 |
| `a97b9bb0`、`3d224ac8`、`fca7b55f`、`0bc51568`、`3578d0dd`、`f57c60d2`、`071661e5` | 球场、信号、休息卡、综合改动、合并和旧记录 |
| `83c19dff`、`c08f5b3a`、`b4d25436`、`613e3016` | 双打开场与合并、玩法、续赛、房间、显示、工具排序 |
| `1ac5f9bd`、`c6242af2`、`7a99bd61` | 斯诺克、联动和回归脚本、测试记录及原型 |
| `eb979def`、`133dbded`、`609a85eb`、`4d6d9048` | 房间、抬头、站位、九球首局、原生板、复盘、引导和跨年 |

本次执行 Git 范围、终态文件统计、生产源码与调用链检查、房间标识集合比对和 44 个生成语言的指定键比对。未运行构建、设备测试、交易或实房联调。本次只新增报告。以往 [iOS 提交复核](ios-3.6-committed-review-2026-12-13.md) 的验证结果只覆盖当时修订，不能替代当前工作区的验证。
