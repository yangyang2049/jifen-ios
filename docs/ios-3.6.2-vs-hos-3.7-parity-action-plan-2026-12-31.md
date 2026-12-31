# iOS 3.6.2 → 鸿蒙 3.7 对齐检查与 Action Plan

2026-12-31 · 全能计分器

- 核对对象：iOS `3.6.2` 分支 HEAD `56f03088` + 工作区 15 个文件未提交改动（+260/−116）；鸿蒙 `3.7` tag `v3.7`（`3d0b44ed`，提审 versionCode 380，自 3.6.2 检查点 `9b94a35a` 起共 47 个提交，2026-12-24 至 12-31）。
- 核对方式：两端 `git log/show/diff` + 源码 grep + 资源键比对（鸿蒙手机 `base/zh_CN string.json` 3.7 新增 736 键、手表 `wearable` 新增 59 键，对照 iOS `jifen/Resources/zh-Hans.lproj/Localizable.strings` 4232 键、`jifenWatch Watch App/Resources/zh-Hans.lproj/Localizable.strings` 419 键）。**仅静态核对，未构建、未跑单测、未真机。**
- 状态口径：✅ 已实现（提交或工作区代码已确认）｜🟡 工作区已写入、未提交未验证｜❌ 缺失｜🔍 待真机/回归/逐条核对。

## 结论

iOS 3.6.2 已通过 `34fb04be`、`ef593e08`、`56f03088`、`70270d19`、`bddd7f7f`、`bd8e10e5` 等提交把鸿蒙 3.7 的大部分计分规则与平台能力跟进：九球民间指定球 / 时间限制、乒乓开局播报、黑八清台积分制（1/3/2）与让球、斯诺克 2V2 基础赛制、抓兔子本机玩法、掼蛋三A 回退/判负、射箭 1V1/2V2/3V3 与投屏进度、拳击 KO、麻将房间与复盘（WKWebView 方案）、球员队伍拆分与 CSV、斗牛/射门训练（含手表）、本机草稿统一、启动直达基础、小组永久删除、排球暂停到点提示、10 分钟后台扣除等。

真正还没跟进的缺口：

1. **斯诺克 2V2 完整流程（P0）**——只有基础赛制与提示；缺鸿蒙 `98943f12` 的局间双列结算与「下一局开球 + 双方首位」两步选择、打错顺序按搭档实际犯规、校正击球人不罚分、现位/原位重打、僵局重摆确认、认输/人工判胜、争黑先选队再选人、团队单杆/个人最高、局末比分与 `snooker_record_*` 记录文案。新键 49 个缺 44 个。
2. **麻将（P0/P1）**——iOS 是 WKWebView（`mahjong-room.html`，仅中简/中繁/英 3 份），已有创建/加入/座位/房间同步/撤销/流局/本桌结算/血战到底/普通麻将/底分封顶/投屏/样式，但缺鸿蒙 3.7 原生房间的「我的房间」「房间信息 / 房间码复制」「重连与同步状态」「账号变更提示」「20 桌归档」「跨天空闲（H187）」，且多语言只覆盖 3 种。
3. **语音低音量提示与试听收口（P1）**——iOS 只有 `voice_preview` / `media_volume_hint`；缺 `voice_volume_low`（播报音量较低，按音量加调高）、`voice_preview_stop`、`voice_preview_retry` 与语言菜单优化。
4. **掼蛋三A 终场文案与启动直达续局预览（P1）**——缺 `guandan_triple_a_lose_final_single/series`、`guandan_triple_a_help`；启动直达只有开关（`rank_open_at_launch`/`rank_disable_launch`），缺鸿蒙 13 键的续局预览（继续上局 / 新开一局）、切换与关闭确认。
5. **UI 一致性收口（工作区 🟡）**——官方休息卡深灰面板、休息卡避让、菜单响应布局、双打居中、表单圆角/占位色、选名「我」胶囊、悬浮按钮 Token 等；官方休息卡与部分避让已在工作区（未提交），其余未动。
6. **手表端**——iOS 手表已有 21 项运动（含斗牛、射门训练、射箭、斯诺克、黑八让球徽标），但 3.7 手表新增 59 键仅 5 个同名覆盖（iOS 用自有命名），需逐项核对；另缺「手表端 3.7 以下拒绝新开局规则联动」的提示键 `linked_score_watch_opening_upgrade`、`snooker_linked_doubles_limit`。
7. **真机与回归（P1）**——iOS `TODO.md` 自认待办：多人轮次真机复验、九球限时测试提醒、启动直达真机、球员队伍复验、全屏竖屏避让（九球逐杆）、H139 短滑误记等。

资源键缺口分布（鸿蒙 3.7 新增 736 键 / iOS 同名缺失 545 键）：`mahjong` 365（WebView 内部文案，非 1:1）、`rabbit` 76、`snooker` 44、`eight` 14、`rank` 13、`boxing` 7、`archery` 9、`guandan` 3、`voice` 3、`nine` 3、其余零散。手表端 59 键同名覆盖 5 个。

## 按大功能分组

表头口径：**Action sheet** = 功能检查项；**鸿蒙 3.7 依据** = 提交 / 键；**iOS 3.6.2 现状**；**Actions** = iOS 还需要做的事；**Action plan** = P0 本版必须，P1 本版收口/回归，P2 可选/体验。

### 1. 斯诺克 2V2 ❌（核心缺口）

| Action sheet | 鸿蒙 3.7 依据 | iOS 3.6.2 现状 | Actions | Action plan |
| --- | --- | --- | --- | --- |
| 2V2 赛制：一人一杆 / 一人一击、仅本机 | `98943f12`、`snooker_doubles_by_visit*` | ✅ `SnookerDoubles.swift`、`snooker_by_visit`/`snooker_by_shot`/`snooker_doubles_hint`、`SportsSetupParticipantSection` 规则选择 | 无 | — |
| 局间双列结算：队名/本局得分/胜方 + 单列总局分，左「结束比赛」右「下一局」 | `98943f12`、`snooker_frame_result_score` | ❌ `SnookerScoreboardView.snookerFrameResultOverlay` 单按钮「下一局」直接 `confirmPendingFrame()` | 重做局末 overlay；补齐 `snooker_frame_result_score` 与局分展示 | **P0** |
| 选定「下一局」后才选下一局开球与双方首位；返回只清暂选；区分整场首局与当分开球方 | `98943f12`、`snooker_next_frame_starters`/`opens`/`starter_label` | ❌ 无此两步流程；`SnookerPlayerOverlay` 只有 `choosingOpeners`/`choosingBlack` | 新增下一局开球/首位选择步骤与状态机；补 3 键 | **P0** |
| 打错顺序按搭档实际犯规记入（对方获罚分、搭档失去机会、重打仍由实际犯规人） | `snooker_order_error*` | 🟡 有 `snooker_wrong_order` 文案，无实际击球人判罚模型 | 模型/Reducer 改为按实际击球人判罚；记录 `snooker_record_foul_order` | **P0** |
| 校正击球人不罚分 | `snooker_correct_players`/`striker`/`next`/`hint` | ❌ 菜单有 `correctShooter`，未见不罚分校正流程与键 | 校正交互 + 记录 `snooker_record_player_correction` | **P0** |
| 请求重打：现位 / 原位 | `snooker_replay_current`/`replay_original`/`replay_hint` | ❌ `SnookerDoublesCommand.foul` 只有 `originalPosition`/`wrongOrder` 字段，无二选交互 | 重打选项面板 + 状态 | **P0** |
| 僵局重摆确认；保留局分、清本局分与单杆、恢复原开球人与顺序 | `snooker_rerack_confirm`/`hint` | 🟡 有 `snooker_rerack` 与 `doublesMenu` 重摆入口，无确认文案与完整复位语义 | 确认弹窗 + 复位字段 + 记录 `snooker_record_rerack` | P1 |
| 认输 / 人工判胜 | `snooker_concede_manual` | ❌ | 菜单入口 + 结束方式 | P1 |
| 争黑：先选先打队，再选该队队员 | `snooker_deciding_black*`/`pick_team`/`pick_player` | 🟡 有 `snooker_black_draw`（直接选先打球员） | 增加选队一步与提示文案 | P1 |
| 团队单杆 / 个人最高 / 当前击球 / 下一位 | `snooker_team_break`/`byvisit_personal_team_high`/`byshot_player_points`/`at_table`/`next_player` | ❌ 只有 `snooker_frame_break_format` 个人单杆 | 双打数据条与文案 | P1 |
| 落袋红球增减 | `snooker_red_less`/`red_more` | 🔍 有 `snooker_foul_reds` | 核对是否已有增减控件 | P2 |
| 记录文案 | `snooker_record_pot_player`/`foul_player`/`foul_order`/`handover_player`/`deciding_black`/`player_correction`/`rerack` | ❌ 缺 | 与流程同批补 | **P0** |
| 房间/联动限制文案 | `snooker_room_doubles_limit`/`snooker_linked_doubles_limit` | 🟡 `snooker_doubles_hint` 一句话覆盖 | 拆成房间/手表两条提示 | P1 |
| 投屏/手表端斯诺克 2V2 支持 | `98943f12`、`8f7a707f` | 🟡 `DisplayTwoSideProjection` 有 `snookerRoster`；手表仅单打 | 真机核对四格姓名栏与局分 | P1 |

### 2. 麻将（WKWebView 四人房）🟡

| Action sheet | 鸿蒙 3.7 依据 | iOS 3.6.2 现状 | Actions | Action plan |
| --- | --- | --- | --- | --- |
| 单机计分（普通/血战到底、底分/封顶、连庄、流局、番数、撤销、流水） | `7a1f20d4`、`mahjong_*` 365 键 | ✅ `mahjong-room.html`（∈3 语种，`\uXXXX` 编码）+ `MahjongBoard` 桥接 + `MahjongEntry` | 无 | — |
| 四人房间：创建/加入、6 位房间码、扫码、座位、房主、退出释放座位、本桌结算、结束整场 | 同上 | ✅ HTML 内有「创建房间/加入麻将房间/我的座位/房主/房间码/扫码加入/退出并释放座位」；`APIClient.mahjongRoom` POST `/api/mahjong/rooms` | 无（须真机联测） | P1 |
| 我的房间列表 + 重入 | `mahjong_my_rooms`/`mahjong_resume_scoring`/`mahjong_room_info`/`view_room_details` | ❌ HTML 无「我的房间/房间信息」 | 在 WebView 或原生外层补房间列表与重入 | P1 |
| 房间码复制 / 重连 / 同步中 / 账号变更 / 房间失效等状态提示 | `mahjong_room_code_copied`、`reconnecting`、`syncing`、`account_changed_*`、`room_missing_or_expired` 等 | ❌ HTML 只有「房间暂不可用」「网络未连接」 | 补齐状态机与提示 | P1 |
| 20 桌归档、跨天空闲时长（H187） | `8f7a707f` 本地分段统计；组织 20 桌归档 | 🟡 `MahjongArchive.save` 每个 table 存一条 `ScoreboardRecord`，`start=ledger.first.at`、`end=item.at`，未扣跨天空闲 | duration 改为有效时长；核对归档上限 | P1 |
| 记录复盘（逐手/统计分节/四席净分） | `45544c3b`、`8f7a707f` | ✅ `MahjongRecap`/`MahjongRecapSection`/`MahjongLedgerStatEvent`（胡/自摸/点炮/净分）；但「本场统计/排名 / 玩家」页签文案不在 HTML | 真机核对页签 | P2 |
| 投屏四格 + 印章 + 字号 | `45544c3b` | ✅ `DisplayMultiGridSurface`（`mahjongHandNumber`、胡/自摸印章）+ `MahjongDisplayFrame`；🔍 字号草稿读取未接 | 核对投屏预览字号 | P2 |
| 多语言 | 47 locale 文案 | ❌ 仅 `mahjong-room.html`（简中）/`-zh-Hant`/`-en`，其余语言回落英文 | 至少补齐常用语种或标注限制 | P1 |
| 多人样式面板、换人操作 ID 追加 ledger 长度（防同毫秒重复拦截） | `19c78754`/`54b6655b` | 🔍 HTML 内部实现 | 真机复验换人 | P2 |

### 3. 台球：抓兔子 / 黑八 / 九球 / 三人 🟡

| Action sheet | 鸿蒙 3.7 依据 | iOS 3.6.2 现状 | Actions | Action plan |
| --- | --- | --- | --- | --- |
| 抓兔子 3/4/5 人本机玩法（目标球/暗号、明暗看牌、犯规、打错球、清完即胜/抓兔） | `22013f9c`、`30446e42` | ✅ `PoolRabbit.swift`（1530 行）+ `PoolRabbitScoreboardView`/`Panels`/`Support`/`SetupSection`/`RecordDetailSection`；125/201 同名键，旧命名 `claim_*`/`reset_*`/`view_*` 等已覆盖 | 无（真机复验） | P1 |
| 抓兔子 3.7 新流程/新文案（点暗球查看：`rabbit_view_*` 13 键；重设暗号双人验证新流程：`rabbit_reset_*` 10 键；隐私遮盖 `rabbit_cover_*`；提前结算确认 `rabbit_finish_confirm_*`；逐杆日志 `rabbit_log_*`；帮助分节 `rabbit_help_*`；终局累计/并列 `rabbit_result_hint_*`/`tied_first`；统计 `rabbit_log_stats_full`） | `22013f9c`、`30446e42`、`7a1f20d4` 后 | 🟡 旧版等价逻辑部分存在（`privacy_cover_*`、`reset_*`、`result_tied`、`history_*`），但 76 键无同名对应，流程细节未逐条对表 | 逐键映射：能复用改文案，缺的补 UI；重点核对「查看我的球」三步（`claim_start/ack/next`）与重设暗号双人验证 | P1 |
| 抓兔子房间/小组/投屏 | `b629cc6d` 仍为本机独立玩法（鸿蒙 `entry` 无 rabbit 房间/投屏引用） | ✅ 同样仅本机 | 无 | — |
| 黑八让球（前让/后让/前一后一、谁挑球 1–3 颗、让局与让球并用、帮助） | `30446e42`、`three` | ✅ `EightBallBallHandicap.swift`（基线 `79dee803`）+ 29 键 `eight_ball_ball_handicap_*` + `eight_ball_handicap_help`/`eight_handicap_help`；让局记录 `billiards_group_eight_rules` | 核对「让局与让球方向相反」提示、记录「A 让 B N 局」（`eight_ball_record_racks_one/many`）、房间限制文案（`eight_ball_ball_handicap_room_limit`）、帮助长文案（`pool_help_ball_handicap`） | P2 |
| 黑八清台积分制：普胜 1 / 炸清 3 / 接清 2，旧数据兼容 | `45544c3b`、`8f7a707f` | ✅ `SportsSetupDraft.defaultPairNormalWinPoints=1/breakRun=3/tableRun=2`、`PoolDoubles.normalWinPoints`/`clearanceBonusEnabled`/`clearanceEligible` | 核对 `pair_clearance_stat` 记录文案 | P2 |
| 黑八简易双打余球估算/手动修正/撤销 | `9e557783` | ✅ `PoolDoubles`/`RallyDoublesPanel` | 无 | — |
| 黑八抢局逐杆让球、拿球流程 | `22013f9c`、`30446e42` | 🔍 | 真机复验 | P1 |
| 九球民间时间限制（倒计时、到时结束或本局结束、限局设置、记录） | `d6eb9f53` | ✅ `NineBallFolkRules.timeLimitMinutes/timeFinishCurrentRack/timeExpired`、`NineBallFolkRulesTests` 27 例、`CHANGELOG`；`Parity37ClockTests` 覆盖小数秒续局 | 真机测试提醒（TODO 已记） | P1 |
| 九球指定球奖励（默认关、3/6 各 2 分、上家/全员付、开球计分、撤销记录） | `369fcb86`、`70270d19` | ✅ | 无 | — |
| 九球逐杆/三人车轮战布局、添加/删除第三四人 | `458020ec`、`nine_ball_add_third_player`/`add_fourth_player`/`remove_player` | 🟡 逐杆/车轮战已对齐；❌ 3 键缺失，`Billiards` 视图无同款添加入口 | 补添加/删除选手按钮与文案 | P2 |
| 三人黑八犯规扣 0/1/2、五人九球同杆多选 | 3.6.2 批 | ✅ | 无 | — |
| 民间九球补记赛果开球规则文案崩溃 | `87ae2a45` | 🟡 `GroupBilliardsEntryViews` 有 `openingBreaker`/`billiardsText("breaker")`/`nine_ball_next_seat_breaks` | 真机点一遍补记赛果 | P2 |

### 4. 掼蛋 / 升级 / 斗地主 / UNO 🟡

| Action sheet | 鸿蒙 3.7 依据 | iOS 3.6.2 现状 | Actions | Action plan |
| --- | --- | --- | --- | --- |
| 三A 第 3 次未过回退级牌或判负 | `2350f6a1`、`guandan_pass_a_help` | ✅ `GuandanScoreboard.tripleAFailAction`/`passACondition`/`finishReason` + setup 选项 | 补 `guandan_triple_a_help` 帮助说明（三次机会、退回或判负） | P1 |
| 终场判负文案（含最终级牌） | `875d67e0`、`guandan_triple_a_lose_final_single/series` | ❌ 两键缺失（有 `guandan_triple_a_lose_headline`/`record_guandan_triple_a_lose`） | 补终场标题/系列赛级牌展示 | P1 |
| 判负流水去重（`gd_pass_a_fail_triple` + `gd_triple_a_lose`） | `875d67e0` | 🔍 | 回归三A判负流水条数 | P1 |
| 掼蛋/升级互斥启动直达、只读牌面续局预览、切换/关闭确认 | `6025d6e7`、`rank_start_*`/`rank_switch_*`/`rank_resume_*` 13 键 | 🟡 `rank_open_at_launch`/`rank_disable_launch`/`rank_start_hint` 3 键；无续局预览与确认弹窗 | 补「继续上次 / 新开一局」入口与互斥确认 | P1 |
| 斗地主/UNO 选常用名用「牌友」称呼 | `edd66189` | ✅ `useCardPlayerLabel`（`SportsSetupCommonNameViews`） | 无 | — |
| 斗地主分列姓名栏宽度边界 | `6a5d4ada` | 🔍 | 视觉核对 | P2 |

### 5. 射箭 / 拳击 / 篮球 / 足球 / 排球 / 乒乓 · 羽毛球 / 桌上足球 🟡

| Action sheet | 鸿蒙 3.7 依据 | iOS 3.6.2 现状 | Actions | Action plan |
| --- | --- | --- | --- | --- |
| 射箭 1V1 / 混双 2V2 / 团体 3V3：轮转射手、等待席、决胜箭、投屏每局箭数进度 | `7cbc5f54`/`4f40fcee`/`8faa1447`/`954cd25a` | ✅ `ArcheryMatch`（`.mixedDoubles`/`.team`、4/6 箭、5 分）、`SportsSetupParticipantSection.archery_format_picker`、`ArcheryScoreboardView` 记录名单、`ArcheryDisplayProgress`、`record_recap_archery_arrows_format` | 补赛制规则说明与顺序标签：`archery_mode_singles/mixed_doubles/team` + `_rule`、`archery_order_seat`、`sports_setup_first_set_shooter`、`archery_status_normal/shoot_off` | P1 |
| 拳击 KO / TKO：胜方 + 方式、回合、撤销/换边/重置、记录、投屏、结果弹窗 | `45544c3b`、`3834cd27` | ✅ `BoxingMethod`、`BoxingScoreboardView` KO 对话框、记录 `boxing_stop\|side\|ko/tko\|round`、`ScoreboardRecordRecapBuilder` 取 summary、`DisplayTwoSideProjection`/`ScoreboardExternalDisplayView` KO 投影 | 记录详情补齐「第 N 回合 X KO 获胜」文案（`record_boxing_ko_win`）；7 个 `boxing_ko_*` 键为命名差异需逐条对表；核对换边后撤销按队伍恢复得分与胜回合 | P1 |
| 篮球节次/加时文案本地化、记录写入节次 | `45544c3b` | 🔍 | 核对节次记录与多语言 | P2 |
| 足球/五人制进球人、助攻、乌龙、红黄牌、减员、战报、换边后事件归属、投屏布局 | 3.6.2 批 + `8f7a707f` | ✅ 事件/战报/换边已有；🔍 投屏布局与换边后统计归属 | 真机+投屏核对 | P1 |
| 排球每局暂停到点重震 + 提示音 + toast | 3.6.2 批 | ✅ `VolleyballTimeoutCard`、`timeout.mp3`、`volleyball_timeout_expired` | 无 | — |
| 排球/乒羽/网球窄屏与休息卡避让、判罚牌避让 | `8f7a707f`、`19c78754` | 🟡 工作区 `RallyScoreboardView` 已接 `OfficialBreakPanel.inset`（休息卡避让）；窄屏判罚牌/关键分避让未核 | 完成 19c78754 对应项并真机比对各宽度 | P1 |
| 乒乓开局播报发球方与换发（英文关闭发球方时只报比分） | `12e4d58c` | ✅ `SportsVoiceSupport` | 无 | — |
| 桌上足球 2V2/换边等 | 3.6.2 批 | ✅ | 无 | — |
| 斗牛车轮战按进球事件播放换人动画、撤销/离页取消 | `8f7a707f` | 🔍 `DouniuScoreboardView`/`DouniuDisplayProjection` | 视觉核对 | P2 |

### 6. 球员队伍 / 常用数据 🔍

| Action sheet | 鸿蒙 3.7 依据 | iOS 3.6.2 现状 | Actions | Action plan |
| --- | --- | --- | --- | --- |
| 球员 / 队伍管理拆分、背号、角色、CSV 导入导出、冲突提示、队内名单同步 | `b62eea25` | ✅ `TeamRosterCore.swift`（448 行）、`TeamRosterView.swift`（437 行）、`TeamRosterSyncTests` | 真机复验（TODO 已记） | P1 |
| 名单保存并发版本保护与失败回滚、`Roster changed` 仅限 TEAM | `45544c3b` | 🔍 | 回归并发保存 | P2 |
| 常用选手/地点/名册悬浮主按钮统一前景色/图标/阴影 Token/触摸穿透；批量编辑态去重复底部安全区；选名弹窗「我」中性灰胶囊 + 个人行分割线；表单圆角/占位色/光标色；抓兔子/追分/九球添加选手间距与筹码背景 | `f3f4cf92` | ❌/🔍 未在工作区或提交中看到对应改动 | 按清单逐项做设计 Token 收口 | P1 |

### 7. 草稿 · 续局 · 计时 · 记录 🟡

| Action sheet | 鸿蒙 3.7 依据 | iOS 3.6.2 现状 | Actions | Action plan |
| --- | --- | --- | --- | --- |
| 本机草稿统一（计分与训练）、斗牛/抓兔子终局撤销 | `b629cc6d` | ✅ `ResumeSessionLifecycle`（工作区补 `snookerInitialReds`）、斗牛/抓兔子结算撤销 | 无 | — |
| 斗牛与射门训练（含手表、完赛、联动、战绩补传） | `7126985a` | ✅ `WatchCourtPracticeView`、`DouniuRecordDetailSection`、`bd8e10e5` 补拉回执 | 无 | — |
| 切后台 >10 分钟扣除、分段有效时长、跨天、重新续赛 | `8f7a707f`、H187 | ✅ `bddd7f7f` + `Parity37ClockTests`；🔍 麻将跨天（`MahjongArchive` 用首末时间差） | 麻将记录时长改有效时长 | P1 |
| 续赛后按最新记录版本刷新摘要与黑八双打逐局明细 | `8f7a707f` | ❌/🔍 未见版本刷新逻辑 | 补记录版本比对刷新 | P1 |
| 九球限时续局恢复计时与离开计分板边界 | `8f7a707f` | ✅ `Parity37ClockTests` | 无 | — |
| 放弃未保存变更确认 | `scoreboard_discard_unsaved_changes` | ❌ 键缺失 | 设置页返回确认 | P2 |
| 拳击换边后撤销按队伍恢复得分和胜回合 | `8f7a707f` | 🔍 | 单测覆盖 | P1 |

### 8. 语音 / 音效 / 全局 UI 🟡

| Action sheet | 鸿蒙 3.7 依据 | iOS 3.6.2 现状 | Actions | Action plan |
| --- | --- | --- | --- | --- |
| 语音试听 | `0614ebec` | ✅ `SoundManager.playPreview`、`VoicePreviewPhase`、`voice_preview`、`MediaVolumeHint` | 无 | — |
| 低音量提示、试听停止/重试、外放音量与语言菜单 | `0614ebec`、`voice_volume_low`/`voice_preview_stop`/`voice_preview_retry` | ❌ 3 键缺失 | 加低音量时提示「播报时按音量加调高」；试听停止/失败重试；语言菜单优化 | P1 |
| 音效帮助文案更新 | 3.6.2 批 | 🔍 | 对表 | P2 |
| 二级弹窗标题/间距/按钮样式统一 | `cb3d90c8`、`54b6655b` | 🟡 工作区 `TableTennisPauseDialog` 等已改一部分 | 全量巡检 | P1 |
| 手机端操作按钮原生胶囊、加减控件 SVG 图标 | `8c3e3eb7`、`f6150cc9` | 🟡 工作区 `OfficialBreakOverlay` 注释「1:1 对齐安卓 OfficialBreakCard」（深灰 #202124、进度条 #30D158 0.85、白倒计时、深灰胶囊撤销）；加减 SVG 未核 | 继续巡检 | P1 |
| 官方休息卡避让（排球/乒单双/羽单双/匹克球单双/网单双）、网球双打缩放 | `19c78754` | 🟡 工作区 `RallyScoreboardView`/`RallyAdministrativeMarkers`/`TennisScoreboardView` 已动 | 补测试并真机比对多宽度 | P1 |
| 计分板菜单响应布局（旋转/分屏后不保留旧度量） | `19c78754` | ❌/🔍 `ScoreboardChromeModifiers` | SwiftUI 无分屏，改为旋转后重算布局并加 UI 回归 | P1 |
| 双打比分居中、局分上限、网球双打等比缩放 | `19c78754` | 🟡 `RallyDoublesPanel` 工作区改动 | 核对 | P1 |
| 斯诺克多局进度文案统一 `{0}/{1}`，手表传 maxSets | `19c78754` | ❌/🔍 | 统一 | P2 |
| 计分板入场过渡、竖屏安全区（H134） | `8f7a707f` | 🟡 九球 `topSafeInset` 已接（TODO P0 真机） | 全屏竖屏各项目真机核对 | P1 |
| 投屏预览读取字号草稿，保存后同步 | `8f7a707f` | 🔍 | 核对 | P2 |

### 9. 手表端 🟡

| Action sheet | 鸿蒙 3.7 依据 | iOS 3.6.2 现状 | Actions | Action plan |
| --- | --- | --- | --- | --- |
| 手表计分控件 SVG 图标、按钮设计变量与字号规格、滚动步长、开局选项 | `100d6a4c`/`0eb633f0`/`40851f72`/`3834cd27` | 🔍 未见对应提交 | 统一手表按钮图标与规格 | P1 |
| 手表斗牛/射门训练、完赛页、网球每盘局数、投篮训练防误触、网球提前结束按盘局分展示 | `7126985a`/`8f7a707f` | ✅ `WatchCourtPracticeView`、`WatchHomeTabView`、`7e133ba7`、`a8215819` | 无 | — |
| 手表斯诺克局分/目标、黑八让球徽标、双打仅单打限制、射箭完赛与「再来一局」优先撤销 | `19c78754`/`954cd25a`/`watch_snooker_progress`/`target`/`watch_eight_ball_ball_handicap_*` | 🟡 iOS 用 `eight_ball_ball_handicap_detail_*`、自有 `watch_action_snooker_*`；59 新键仅 5 同名；射箭/射门/斗牛专属键全缺 | 逐项核对并补：局分进度 `{0}/{1}`、目标局数、让球徽标、射门/斗牛模式标签（目标分/计分制/进球/未进/点球/任意球…）、完赛页 | P1 |
| 手表端 3.7 以下拒绝新规则联动、斯诺克 2V2 仅本机 | `linked_score_watch_opening_upgrade`、`snooker_linked_doubles_limit` | ❌ 键缺失 | 联动握手加版本门禁 | **P0** |
| 手表拳击 KO 记录文案 | `3834cd27`、`record_boxing_ko_win` | ❌ iOS 手表 `WatchGameType` 无拳击 | 确认是否立项；不立项则在联动层明确拒绝 | P2 |

### 10. 小组 · 投屏 · 记录 · 其他 🟡

| Action sheet | 鸿蒙 3.7 依据 | iOS 3.6.2 现状 | Actions | Action plan |
| --- | --- | --- | --- | --- |
| 小组永久删除、保留只读个人战绩、版本冲突校验 | `c1e7ec42` | ✅ `56f03088` | 无 | — |
| 投屏：麻将四格/印章、射箭进度、拳击 KO、足球/五人制布局、双打投屏 | `45544c3b`/`8f7a707f`/`98943f12` | ✅ 大部分已有 | 真机投屏回归 | P1 |
| 记录：换边后动作重排与分段、牌类/麻将/篮球周期分节、记录详情删除小组战绩弹窗 | `45544c3b`/`19c78754` | 🔍 | 回归 | P2 |
| 首页数据卡片自适应宽度与横滑、SVG 图标 | `45544c3b` | 🔍 | 视觉核对 | P2 |
| 首页分类排序（中文斗地主优先、其他 UNO 置顶） | 3.6.2 批 | 🔍 | 核对 | P2 |

### 11. 真机与回归（iOS `TODO.md` 自认，🔍）

| Action sheet | 现状 | Actions | Action plan |
| --- | --- | --- | --- |
| 多人轮次 A1–A9 真机复验；H139 第 9 格误记/短滑阈值（`playerTapDistanceTolerance=8`、`playerSwipeScoreThreshold=45`、分页 `minimumDistance=50`） | 🔍 | 真机跑 20 人/分页/短滑 | P1 |
| H144 折叠连续性、H134 竖屏安全区、H187 麻将跨天 | 🔍 | 真机 | P1 |
| 九球限时测试提醒、启动直达、球员队伍真机复验、全屏竖屏避让 | 🔍 | 按 TODO 执行 | P1 |
| 账号对齐、记录云同步、会员兑换码、App Store 隐私标签、iPad 导航、棋钟持久化、Theme 收口 | 🔍 | 见 `TODO.md` 剩余项，不在本次 3.7 对齐范围 | P2 |

## 建议执行顺序

**P0（本版必须，按依赖排序）**

1. **斯诺克 2V2 全流程**：先改模型（`SnookerDoubles.swift`：实际击球人判罚、校正击球人、现位/原位重打、下一局开球/首位状态、重摆复位、认输判胜、争黑选队选人），再改 `SnookerScoreboardView`（局末双列结算 → 下一局两步选择，返回只清暂选），最后补 44 键文案与 `snooker_record_*` 记录、补 `SnookerDoublesTests`。涉及文件：`Packages/JifenCore/Sources/ScoreCore/s2/SnookerDoubles.swift`、`jifen/Features/Scoreboard/Sports/Snooker`（`SnookerScoreboardView.swift`、`SnookerPlayerOverlay`）、`jifen/Resources/zh-Hans.lproj/Localizable.strings` + zh-Hant + 目录脚本 `scripts/localization/`。
2. **联动版本门禁文案**：`linked_score_watch_opening_upgrade`、`snooker_linked_doubles_limit`、`snooker_room_doubles_limit`，并在手表联动握手处判断版本。
3. **工作区收口**：把已写的 15 文件（官方休息卡面板、休息卡避让、网球每盘局数、`ResumeSessionLifecycle.snookerInitialReds`、`RallyDoublesPanel`）构建 + 跑 `jifenTests`/`JifenCore` 单测 + 真机截图，然后提交。

**P1（本版收口与回归）**

4. **麻将**：补「我的房间 / 房间信息 / 房间码复制 / 重连与同步状态 / 账号变更」；`MahjongArchive` 时长改有效时长；核对 20 桌归档上限；补多语言（至少补齐已有语种或明确回落策略）。
5. **语音**：`voice_volume_low` 低音量提示、`voice_preview_stop`/`voice_preview_retry`、语言菜单优化。
6. **掼蛋/直达**：`guandan_triple_a_lose_final_single/series`、`guandan_triple_a_help`、判负流水去重回归；启动直达续局预览（13 键）与互斥/关闭确认。
7. **抓兔子/射箭/拳击/九球文案对表**：`rabbit_view_*`/`reset_*`/`cover_*`/`log_*`/`help_*` 映射；`archery_mode_*`/`status_*`/`order_seat`；`record_boxing_ko_win`；`nine_ball_add_third_player/fourth/remove_player`。
8. **UI 一致性收口**：表单/选名胶囊/悬浮按钮 Token/添加选手间距、计分板菜单响应布局、窄屏判罚牌避让、斯诺克多局进度统一、投屏预览字号草稿。
9. **记录与计时**：续赛按记录版本刷新摘要与黑八双打逐局明细；拳击换边撤销单测；麻将跨天。
10. **手表**：图标与按钮规格、斯诺克进度/目标、网球每盘局数、斗牛/射门训练文案与完赛页；射箭优先撤销。
11. **真机/回归**：`TODO.md` 全部 P0/P1；投屏与手表联调；麻将四席联测；`VisualAudit` 方案跑截图比对。

**P2（体验与低优先）**

12. 黑八让球记录文案与提示补全、射箭/落袋红球增减、麻将复盘页签、篮球节次文案、首页数据卡片、记录分节、手表拳击立项评估、Theme 收口。

## 版本备注

- iOS 基线：分支 `3.6.2`，HEAD `56f03088`，工作区 15 文件未提交（含 `OfficialBreakOverlay`/`DisplayClockOverlays`/`Rally*`/`TennisScoreboardView`/`SportsSetupSettingsSection`/`ResumeSessionLifecycle`/`LocalScoreboardDisplayStateTests`/`ResumeSessionLifecycleTests`/`ScoreboardMenuConfirmStateTests`/`project.pbxproj`/2 条本地化）。
- 鸿蒙对照：tag `v3.7`（`3d0b44ed`），`git log 9b94a35a..3d0b44ed` 47 个提交；本地 `main` 已合并到 `3.7.1`（`a70abf20`），后续提交未纳入本次对比。
- 本次仅静态核对：**未构建、未跑单测、未真机**；`jifen` 方案与 `JifenCore` 测试未执行，所有 🟡 项需先构建验证再提交。
- 资源键比对脚本口径：鸿蒙 `entry/src/main/resources/base/element/string.json`（3.7 新增 736 键，缺失值按 `zh_CN` 显示）+ `wearable/.../base/element/string.json`（新增 59 键）；iOS 仅比对 `zh-Hans.lproj/Localizable.strings`（4232 键）与手表 zh-Hans（419 键），不考虑多语言覆盖差异；麻将 365 键在 iOS 由 `mahjong-room*.html` 内嵌文案承担，非同口径。

## 二次确认与已落地修复（2026-12-31）

经逐文件核查源码，原静态键名比对存在部分误报，同时已直接修复 3 项确认缺口：

### 已核实为误报 / 平台架构差异的项（无需重复开发）
1. **斯诺克 2V2 核心模型与交互**：`SnookerDoubles.swift`、`SnookerScoreboard.swift` 与 `SnookerScoreboardView.swift` 已完整实现打错顺序按实际击球人判罚（`wrongOrder`）、原位/现位重打（`restorePosition`）、校正击球人不罚分（`.correct(seat)`）、僵局重摆确认与复位（`.rerack`）、争黑选人（`.chooseBlack`）、落袋红球增减（`redStep`）、团队单杆/个人最高（`teamHighBreaks`/`highestBreak`）、局末双按钮弹层（`下一局` + `结束比赛` + `撤销`）以及选下一局后选双方首位（`choosingOpeners`）和投屏状态清理（`SnookerDisplayRoster`）。
2. **语音低音量提示与试听停止/重试**：`MediaVolumeHint.swift` 已实现 `AnnouncementVolumeReminder`（音量 `< 0.3` 且 30 秒冷却提示）及 `VoiceOptionsHeader`（加载取消、播放停止、失败重试），仅复用了既有 `media_volume_hint` / `stop` / `retry` 键。
3. **手表联动版本门禁 `linked_score_watch_opening_upgrade`**：鸿蒙手机与手表为独立应用包需跨版本门禁；iOS 手表 App 随主包同版发布，不存在跨版本不兼容。斯诺克 2V2 仅本机限制已在 `SnookerScoreboardView` 的联动与房间入口硬拦截（`state.doubles == nil`）。
4. **掼蛋三 A 判负流水去重与终场提示**：`GuandanScoreboardView.swift` 已在 `failAttempt >= 3 && tripleAFailAction == .lose` 时只写单条 `gd_triple_a_lose`，局末弹窗已有 `guandan_triple_a_lose_headline` 与 Toast，摘要级牌固定展示败方 `A3` 与胜方真实级牌。

### 本轮已直接修复并验证的 3 项真实缺口
1. **手表射箭提前结束比分显示**（对齐鸿蒙 `954cd25a`）：`jifenWatch Watch App/Models/WatchScoreboardRecord.swift` 的 `watchRecordUsesPointScore` 补入 `.archery`，首局未产生局分即提前结束时，列表与详情回退展示环数而非 `0 - 0`。
2. **斯诺克 2V2 手动结算两步局间流程**（对齐鸿蒙 `98943f12`）：`SnookerScoreboard.swift` 的 `settle(state:winner:)` 在双打多局未终局时改为进入 `frameCompletePending = true`（单打保持直接进下一局），`SnookerScoreboardView.swift` 在 `frameCompletePending` 时跳过 `terminalFrameHold` 直接展示局末成绩页，同步更新 `SnookerDoublesTests.swift`。
3. **麻将归档跨天空闲时长扣除**（对齐鸿蒙 `8f7a707f` / H187）：`MahjongBoard.swift` 新增 `MahjongArchive.activeDuration` 分段累计有效时长，自动扣除相邻操作超过 10 分钟（600 秒）的后台/跨天空闲时段。

### 第二轮复核与补充修复（2026-12-31）
1. **启动直达续局预览（已确认误报）**：`RankCardLaunch.swift` 已完整实现掼蛋/升级互斥启动直达开关（`RankCardLaunchToggle`）、横屏只读牌面续局预览与「继续上局 / 新开一局 / 返回」（`RankCardPreview`）及菜单关闭入口（`RankCardLaunch.disableItem`）。
2. **麻将 WebView 房间能力（已核实并补齐 2 项真实缺口）**：
   - `mahjong-room*.html` 已内置「我的房间」（`op: "mine"`）、20 桌归档上限（`slice(0, 20)`）、房间信息与二维码弹窗（`r === "invite"`）以及重连退避提示。
   - **房间码点击复制**：在 `MahjongBoard.swift` 的 `MahjongSetupTheme.script` 注入 `.code` 6 位房间码点击事件，通过原生桥接写入 `UIPasteboard`、触发轻震动并展示 `scoring_room_copied` 底部胶囊提示。
   - **账号变更检测**：在 `MahjongPage.Coordinator` 记录进入房间时的 `APIClient.shared.authSessionRevision()`，在房间内操作（`poll`/`play`/`undo`/`end`/`leave`）请求前后检测到会话版本变更时主动返回 `403 / UNAUTHORIZED` 并提示 `mahjong_account_changed_reopen_the_room`（已补齐简中/繁中/英文三语键），引导重置并重新打开房间。

### 第三轮 P1 全量对齐与回归（2026-12-31）
1. **休息卡与双打布局**（鸿蒙 `19c78754`）：`OfficialBreakPanel` 统一深灰面板与 `breakInset`；排球休息卡沿用 `VolleyballTimeoutCard` 的同一避让路径；`ScoreboardLayoutMetrics.doublesSecondaryFontLimit` 按行高约束双打局分字号，`RallyDoublesPanel` 接入；`TennisScoreRow.doublesStatsScale` 让网球双打局分/盘分框等比缩放，主分最小缩到 12pt。
2. **斯诺克多局进度**（鸿蒙 `19c78754`）：`PhoneWatchLinkSession.maxSets(for:)` 补 `.snooker` 返回 `maxFrames`；手表 `WatchSnookerScoreView` 在 `maxFrames > 1` 时显示 `watch_snooker_progress`（`%d/%d`，三语键已补）。
3. **常用数据 UI 收口**（鸿蒙 `f3f4cf92`）：新增 `Theme.floatingActionShadow` 统一悬浮按钮投影；选名弹窗与身份区「我」改为中性灰 `PersonalIdentityTag` 胶囊并保留行分割线；常用选手/地点/名册表单统一 `Theme.accentColor` 聚焦色、圆角与占位色；名册批量栏改 overlay + 透明安全区，去除双份底部安全区。
4. **篮球计时面板矮屏一致性**（鸿蒙 `f3f4cf92`）：`BasketballCenterPanel` 在高度 `< 480` 时复位键铺满底部整宽、比分两键平分并 1pt 分隔、字号 20，period 顶部 chip 仅底部圆角并取消顶部大间距。
5. **单测与回归**：`JifenCore` 614 项全部通过（`SnookerInitialRedsTests` 同步双打两步局间流程）；`ScoreboardMenuConfirmStateTests` 新增双打局分上限与网球 `doublesStatsScale` 断言并通过；iPhone SE 2 模拟器（iOS 27.2，`B20E1ACA-570E-45AF-96D8-87DFFCC6C584`）安装启动回归通过。
6. **麻将 HTML 结论**：`mahjong-room.html`（含 `-zh-Hant` / `-en`）是 iOS 麻将计分/房间/投屏的唯一实现，由 `MahjongBoard.swift` 的 WKWebView 承载，**不可删除**；本轮仅维护，不做移除。
