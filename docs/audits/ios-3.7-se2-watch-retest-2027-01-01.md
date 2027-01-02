# iOS 3.7（380）机测修复与回归

更新于 2027-01-01 23:46:16，北京时间。HEAD e70d9b71 及工作区改动。未提交、上传或送审。下面单列真实 SE2、模拟器和模拟传输结果。

## 交还及剩余风险

- 最后装机版本 3.7（380），工作区 HEAD e70d9b71e89331368bd766759bf4cbeecee73bcc 加未提交变更。iPhone D670AD4C，Watch A4CA2FE0。23:41 停止操作手验配对，设备和入口见“九球四人竖屏黑栏和交还”。证据目录 /Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20270101T125133954385Z-ios37-followup。当次 Swift 已追踪文件差异校验值见 fourbar-input.txt，另含新文件 Packages/JifenCore/Sources/ScoreCore/ScoreboardPanelColor.swift。
- 下列 51、10、32 项分批逐项对照，属于多个构建的交叉复验，未声称最终二进制全套通过。实际 SE2 仍保留原记录，不接管、不重装。未测真实 Watch 硬件、完整断网、线上身份与正式付费。原始结果及截图在外部批次，有保留期限。

## 发布前多人计分专项

- 2027-01-01 23:46，3.7（380），源码 e70d9b71e89331368bd766759bf4cbeecee73bcc 加本工作区未提交变更，程序 UUID D670AD4C-8DEE-3BA2-ADE4-1519E9988A02。执行 python3 scripts/verify_multi_score_release.py --simulator 475E324C-14F8-4707-8BF5-D378E1672ABA --derived-data ~/Library/Developer/Xcode/DerivedData/Jifen37Independent。复验双击返回、首触、分页 3 过 0 败 0 跳，xcresulttool 已核对，结果包 /Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20270101T154221348950Z-multi-score-release/MultiScore.xcresult。此结果仅适用于这次候选，首败见后文，未提交或送审。

## 范围

- 真机 UI 首轮结束 252 项，190 通过、51 失败、11 跳过。续跑选择 22 项，12 通过、10 失败。合并 274/306，202 通过、61 失败、11 跳过，另 32 未跑。306 为真机测试二进制扣除 scheme 排除项的估计，首轮和续跑结果包均未封口，按逐条日志去重。跳过涉及 Duo 设备、采集前置和 iPad，不能计通过。17:17 的首轮程序早于当晚双打调整。未操作真机，不以模拟器绿灯覆盖真机首败。
- 首批 51 项模拟器复验为 51 通过，0 失败，0 跳过，0 未完成。新增 10 项为 10 通过，0 失败，0 跳过，0 未完成。真机漏测 32 项在模拟器上为 28 通过，0 失败，1 跳过，3 未完成。失败可能是主断言之前的准备步骤，详见逐次日志。未完成含仍在跑、尚未跑或只做过诊断。仍需逐项手验，真机覆盖及本次未执行项不能用模拟器结果替代。
- 手机用专用隔离 SE2 模拟器，早期 diag 使用专用 iPhone 17。配对用“计分器 3.7 手验 iPhone 17”和“计分器 3.7 手验 Watch 42mm”。无手表真机。未使用 WB37 设备或构建，未改 HTML。

## 关键复核

- 首场白屏在模拟夹具和普通小组页面路径重现。活动编辑页原先在一次更新内退出并推入同级计分页。GroupForms.swift 改为保留当前导航条目，按已保存的场次恢复计分，未改变其他开赛入口。corefix 验首场得分、返回和再入，fixbuild 验第二场从场次详情开赛计分。正式路径共享此代码，未使用线上小组，未验证服务器并发。
- 小组删除与退出菜单使用系统 destructive 角色。检查普通项、取消及返回，未删除数据。登录相关三项通过调试夹具模拟认证完成，保留协议未选与提醒校验，没有代勾、代点同意或使用真实凭据，不能证明真实登录及系统自动填充。
- #15、16 在可见区域校准输入、键盘与固定底栏后均通过。#21 说明层内滚动通过，#47 自定义回合等待键盘布局稳定后通过。#20 与 #50 已在 finalguide 通过，首败为菜单遮住时无障碍仍可找到控件，未证明误触会记分。#20 的第一轮复测还被元旦活动挡住，iso1 去除该前置后重现菜单问题。#50 仅再来一场出现旧球台按钮，首局弹层正常。
- #30、41 在隔离测试中重现夹具不可读，31 份文件和索引仍在旧访客库，当前模拟小组账号可读为 0。真机只见 8 种未完成比赛与此吻合，未读取真机私有库。AppTestRuntime 限定测试分区，战绩、身份、同步元数据和偏好一同隔离，正式权限未改。iso1 双向单元测试使用实际访客接管、切账号和退出后新访客规则，核对重开后 31 项、篮球 11 比 8、异账号列表与详情访问策略、切回及防重复归档。#41 备注增改取消已过。#30 为 31 类逐一详情及重启核验，旧用例名含 28，现已更名。#35 更名反映说明在随机开球之前。
- 晚间双打在 fixbuild 中 29 项单元及 iso1 改名 UI 通过。九球叠分没有联动按钮，民间追分和比赛积分有。iso1 入口切换及 v3 规则、名单、开球方载荷通过，未据鸿蒙入口改 iOS 业务。
- 乒乓球 21 分引导错误。对照鸿蒙单打、双打、手表和 iOS RallyMatch、DoublesRotation 后，常规 21 分每 5 分换发，其他每 2 分，20 平或 10 平后每分换发。修正引导动画与文案、双打轮转、平分和胜负示例。44 个生成目录复核通过，简中、繁中、英文手写资源按同一规则调整。独立审查首轮恰在资源生成期间读到 ur 缺 4 个占位符，guided 与 recheck 修改完成后均已复验通过。F43FB602 的模拟器界面截图 g-21-deuceP.png 另暴露标题仍写 10 平，已一并改用当前平分比分，标题修后版本另列。

## 复验中的新发现

- #14 的扫码路径按号码进入预览，短时还在导航动画中。现在先核对扫描号码和预览状态，再点查看小组。guided 已过。
- #20 同源修复经独立 recheck 验证通过。guided 在滑动目录阶段越过拳击卡片，未进入菜单。已改为有重叠范围的分段滚动，finalguide 已再次通过原菜单断言。
- #43 guided 已进入双打说明，原用例还在等站位确认。RallyScoreboardView 的 entryOpeningPopupsAllowed 要求先完成说明。新断言验证引导期间站位按钮不可见，读完后必须可确认。finalguide 已过。
- #50 guided 仅加 accessibilityHidden 未能阻止旧球台的按钮出现在查询里。现改为战绩覆盖和比赛结束时直接移除计分操作区，finalguide 已过。
- 续跑新增 #2 在确实完成关联后遇到横屏标签栏找不到，新增 #3 已能读出战绩，首页最近记录被非主滚动区及浮层影响。测试改为每轮独立的姓名关联资料库、系统标签和主页面定位。finalguide 已过。
- 真机遗漏中，微信协议勾选脚本与不代点协议的要求冲突，不运行。两项周末预览需要外部订阅 SDK 密钥，未读取真实凭据。其他未完成项按下表追踪。

## 独立界面复核

- 手机 FF4F6F15-73FA-3B40-AF97-C21694042E9D，finalguide 共 8 项。下列原图均在 /Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20270101T125133954385Z-ios37-followup，未修改 WorkBuddy 的记录。此构建早于周期换边、配色和布局调整。
- 原手验 42、43 对照。单打 21 分 guide-21-settings.png、guide-21-score.png、guide-21-deuce.png、guide-21-resumed.png、guide-21-resumed-score.png、guide-21-resumed-deuce.png。1 比 0 退出再继续，引导仍为每 5 分换发，20 平后逐分。11 分对照 guide-11-settings.png、guide-11-score-held.png、guide-11-deuce-held.png。
- 双打引导演示的 11 分图前缀 guide-double11-，依次 settings、before、after、deuce、order。21 分图前缀 guide-21d-，依次 pre、before、at4、after、deuce、order。均为 PNG。11 分制演示第 2 分换发，21 分制第 5 分换发，平分后每分换发，读完确认发接发顺序。
- 羽毛球 WB-BM-02 选单局自定义 5 分，2 平后 A 再得 1 分。guide-bm22tie.png、guide-bm22rest.png、guide-bm22rest2.png、guide-bm22continue.png、guide-bm22next.png。双方换边，休息计时从 58 到 56 秒，点继续后 B 再得一分到 3 平。原图 22 和新图均为 2622×1206，卡片 (891,343) 大小 840×520，左右纯色区都为不透明 #202124，见 bm22-pixels.txt。原 iOS 代码在 49b83aa7 已与鸿蒙 scoreboardDialogTheme.ts 的颜色相同，未改面板、遮罩或换边行为。
- 复验时新增 #22 抽球时序和 #45 自定义输入框换行两处异常。flow1 第一个失败视频中 22.5 秒仍在抽球，菜单在动画结束前被点击，改为先验进球键可用。第二个失败视频核对数字 999 正确，输入框与 11 分按钮中心高度却为 210 和 158，相差一行。保留 44 点选项和 64 点输入框，仅压缩可容纳单行时的间隙，过窄时仍自动换行。

## 本次编辑模式核对范围

- 共享模板与双侧脚手架覆盖简单计分、足球和五人制、拳击、射箭、台球、黑八抢局、斯诺克、升级和掼蛋。编辑时姓名与主副分成组居中，保留照片标题与斯诺克标题、双打名单入口所需的实际高度。
- Rally 与网球系列覆盖乒乓球、羽毛球、匹克球、网球、软网、板式网球、排球、气排球、沙排、桌上足球、毽球、壁球和相应双打。双打双姓名不再与下方计分控件分开定位。保留乒乓球标题、排球底栏以及网球局分和盘分。
- 独立布局含篮球、三人篮球、斗地主与九球。仅在触控区域相交时对发生碰撞的分数行局部避让（篮球犯规行向上移），右下角保留完成键。普通计分态的编辑入口位置不变。
- 黑八多人、双打和追分等单独改名弹窗，以及斗牛、多人计分独立编辑弹窗使用弹窗内确认操作。麻将、UNO、投篮与射门练习等无同类全屏姓名及比分编辑层，不套用右下角布局。以上为源码路径核对，界面实测另列。

## 模拟器配对与单元边界

- 42 毫米 watchteam 通过排球、气排球、足球、五人制足球展开名单与开始按钮的末行检查，watchunit 188 项全过。fixbuild 46 项 PhoneWatchLinkService 用模拟传输验证离线、去重和恢复。两组为新引导和迟到确认修改之前的构建。修改后 watchfixed 全部 190 项通过，含逐分、撤销和延迟 33 秒截止时间。guided 手机单元 25 项通过。
- WCSession 实际配对使用手机 F6ECF3DC、手表 7B27C10F。首次在高负载下从发送到手表收包约 33 秒，手机 20 秒超时，手表迟到仍展示确认，未自动开赛。保留 pair4 至 pair7 及 pair-设备ID.log。后续确认在 5.3 秒内完成。修复手表倒计时按手机发出时间计算，修改后由单元覆盖迟到，正常配对实测另列，未在人为重负载下再次制造 33 秒延迟。
- pair11 至 pair16 双端从 0 比 0 到 1 比 1、3 比 1、3 比 2，第五分换发，撤销后两端回到 3 比 1。pair17 至 pair24 对照 20 平、21 比 20、21 平、撤销、22 比 20 赢局换边，手表点继续，两端进入第二局。pair25 至 pair31 仅退出专用手表应用，手机计两分，手表重启点继续后恢复 2 比 0，再由手表计分回写手机至 2 比 1。存在短时传播延迟，未模拟物理断网。
- pair32 至 pair40 联动中重开要求先结束当前场。手机手动结束后双端均显示选手 A 局分 1 比 0，手机详情标记手表记录已同步。pair-records.json 见两端各 1 份同 ID 记录，52 条明细逐项相同且 ID 唯一，47 次计分减 2 撤销对应 22 比 20 及次局 A 比 B 为 1 比 2。没有观察到重复或丢失。未使用线上数据。
- pair42 至 pair44 手表记录列表、胜者详情与事件时间线可见，pair45 至 pair46 取消删除，唯一记录保留。pair48 至 pair56 手表独立 11 分制开局，两分换发，长按重开取消保持 1 比 1，确认清为 0 比 0。

## 补充机测与证据索引

本节的文件均位于独立证据目录。机测原图未经裁切。命名 P 表示 iPhone 17 模拟器，W 表示对应手表。截图与日志按项目保留政策可能过期。未代填 WorkBuddy 清单。

### 首批及续跑

- #22 黑八分组五球。仅等按钮可点击仍在动画中，见 edits 的第一条失败视频约 22.6 秒。动画期间禁用对应操作，再断言可见、可点击且已启用，复测通过。#45 紧凑行已通过。#48 前序测试留下分组五球模式，当前无抢局数字，切回抢局再检查七个项目的数字按钮几何，ed2 三项 UI 均通过。
- 第一批 51 项结果为多个构建按用例最后一次有效结果汇总。第一轮真实设备失败与跳过不改写，尚未在最终候选执行全量回归。
- 新增 #1 真机日志中网球双打按钮已有 sports_setup_start，文字从“开始”改为“下一步”。模拟器又重现整页滑过斗牛，见 more 的第一条视频。改用分段滚动、稳定标识与站位确认。#4 足球有进球确认层，见 more-1--1.jpg。确认进球后才打开菜单撤销。#5 麻将已改为原生面板检查，撤销至空流水后无有效成绩可保存，补打一次再检查保存。#6 与 #9 收起已启用语音时打开的选项层，走对应单双打入口，more 均通过。#10 先前已处理语音浮层，本次视频 more-3-10.png 另证实继承 21 分制，10 比 0 还没有局点，16 秒后出现的容器也不能替代徽标文本。显式设置 11 分并核对比分及繁体术语。
- 32 项缺口中，gaps 原始 28 个用例有 24 过、1 项 Duo 设备条件跳过、3 项失败，其中网页用例包含三条同源失败断言。网球换位进入姓名列表，见 gaps-0-18.png，中心点击模拟对照 guide-tennis-swap-pre.png、guide-tennis-swap-post.png。完赛分享开赛时已被播报气泡遮挡，见 gaps-1-16.png。网页离线模拟中实际可见 Retry，见 gaps-2-11.png，父层标识覆盖子控件标识。各次结果按表保留。

### 计分板编辑和篮球开赛演示

- iPhone 17，B176FB6E 横屏羽毛球 1 比 0、局内 0 平见 guide-edit-badminton-17.png。单层台球见 guide-edit-pool-17.png。双打多位数、长名和保存分别见 guide-ed-bmd2.png、guide-edit-bmd-long-17.png、guide-ed-bmd-saved.png。
- D0694CDF 真正发生碰撞的 SE2 篮球底行对称上移。guide-edit-basket-se2-score.png、guide-edit-basket-se2-saved.png 已核对增减、犯规、暂停和保存。中栏按原有 BasketballScoreboardView 第 157 行在编辑时置黑，退出即恢复时钟。竖屏民间追分四人布局见 guide-edit-nine-portrait.png 和 guide-edit-nine-score.png。加分后合计非零点保存触发原有校验，见 guide-edit-nine-saved.png，此处不可把校验当成已成功保存。
- iPhone 17，D0694CDF 的篮球和三人篮球首看、六页切换、播放暂停、重置秒数演示、菜单重看。guide-b5intro.png、guide-b5p6b.png、guide-b5reopen.png、guide-b5board.png 和 guide-b3intro.png、guide-b3p6.png、guide-b3reopen.png、guide-b3board.png。普通节次贴顶带箭头及分隔的 14/24，三人固定 3x3 和整宽 12，未改实板和时钟规则。

### 乒乓球开关和配对

D0694CDF 的实测为调整设置行位置之前，开关图及原始结果保留，独立手机单局 21 分。下表前缀后接 32.png、55.png、105.png。11 分隐藏见 guide-matrix-11.png。guide-matrix-01- 组在零时长点按时并未打开系统开关，已留存，未计作打开。实际打开用 only5-on 组，另以 0.12 秒点按核实双打开关可切换。单打实际换发均为 B、A、B。单双打规则、重叠事件计数、旧配置、撤销、模拟传输由 ed2 单元测试覆盖。

|自动|每 5 分|3 比 2|5 比 5|决胜局 10 比 5|截图前缀|设置图后缀|
|---|---|---|---|---|---|---|
|关|关|不换|不换|提示手动|guide-matrix-00-|setup.png|
|开|关|不换|不换|换一次|guide-matrix-10-|setup.png|
|关|开|提示手动|提示手动|提示手动一次|guide-matrix-only5-|on.png|
|开|开|换一次|换一次|换一次|guide-matrix-11-|setup.png|

- 10 比 5 退出再继续、撤销到 9 比 5 和重新得分，guide-matrix-resumed.png、guide-matrix-undo.png、guide-matrix-rescore.png。原局比分、站位及发球人均符合规则。
- iPhone D0694CDF 与 Watch 0CF94DD1，独立 watchcolors 192 项单元通过。WCSession 确认后手机计 4 分，手表计第 5 分自动换边，手机撤销恢复、重得、结束。palette4、palette5、paletteUndo、paletteRedo、paletteEnded 文件名后接 P.png 或 W.png。各一份同 ID 的战绩，10 条事件相同且 ID 唯一，详见 palette-records.json。首局 0 比 0 按原 WatchRallyScoreView 设计不显示局分。周期换边由手机联动下发，未新增手表独立选项。
- panel-verified.txt 为左右区域常见颜色转 sRGB 后的像素频数。手机红 #C62828、蓝 #007AFF，手表原 #E53935、#1E88E5，本次改用公共色源。手机色值、球色、其他主题及反馈色不变。配色验证不涉及物理屏幕差异。

### 九球联动

- 手机叠分 v1 的独立设置原有条件排除手表，联动启动器生成 v3。Watch 兼容旧状态 chaseEvent 不代表具备 v1 完整开赛能力。鸿蒙本地 a70abf20 工作区只读检查，linkedScoreboardSetupHelper.ts 第 67 和 242 行仅传 v1 二至四人设置，手表按单端事件计分，linkedDualScoreSemantics.ts 第 1810 行拒绝新版规则的这类事件。没有测试鸿蒙设备或改动鸿蒙。
- D0694CDF 与 0CF94DD1 配对。比赛积分一局玩家二开球，手表普通胜后两端均显示 0 比 4，见 nine-board、nine-options、nine-win。民间追分玩家四开球记大金，见 nine4-board、nine4-score、nine4-finish，均以后缀 P.png 或 W.png 区分设备。修前底色与字号采样见 nine-four-srgb.txt。手机外列原先扣除横向安全区后逐列适配，三个 −10 高度 165、238、238 像素。第三、四玩家映射正确，手机 #3DA447、#9B6B43 与旧手表 #43A047、#8E24AA 存在差异。

- iPhone 8BC58D16、Watch A4CA2FE0，WCSession 重新开四人追分，第四位大金。n9v2-scoreP.png 和 n9v2-scoreW.png 同场 −10、−10、−10、30。n9v2-score-srgb.txt 的白字高度均为手机 183 像素，首三位负号完整，四块背景两端同为 #C62828、#007AFF、#3DA447、#9B6B43。四人竖屏 n9v2-portraitP.png，叠分与支持联动的入口对照 guide-n9v2-hidden.png、guide-n9v2-restored.png。polish 覆盖二至四人三模式切换、共享字号上限和联动战绩配置回读。三人横屏 guide-three-v2-stable.png 为 20、−10、−10。旋转后另发现三人竖屏首位姓名被居中局次遮挡，见 guide-three-v2-portrait.png，改为把局次高度扣除后再均分剩余行高。
- 23:09 的 paletteW 启动未连接到 XCTest。第 300 秒超时，测试未开始，保留日志及结果包。并非用例断言失败。

### 乒乓球设置布局复核

- 8BC58D16 的每局分数、周期换边、通用设置顺序见 guide-setup-v2-initial.png。单打切换 11 再回 21 见 guide-setup-v2-11.png、guide-setup-v2-21back.png。双打 guide-setup-v2-d21.png、guide-setup-v2-d21on.png、guide-setup-v2-d11.png、guide-setup-v2-dback.png。单打双打的开关保持。SE2 初版部分比赛功能需向上滚动，guide-se-set21.png 与 guide-se-scrolled.png。
- 按 Nova 14 反馈在 21 分选项增加独立问号和气泡。简体、繁体与英文手写，44 个生成目录均经 localize.py 的 validate_locale(require_reviewed=True) 校验，见 hint-validation.txt。未逐一目视非中文语言。

- compact 的 3AD6D19D 通过 14 项单元、九球入口与网页重试。单打问号两态均能关闭且保持开关。SE2 模拟器双打的自动换边卡片底边在第 586 点，底部开始键自第 575 点起。滚动区将卡片裁短，见 compact-0--1.png。本次保留几何断言，在小屏缩减间距和空白，维持触控热区。
- 7BD2B25C（3.7，380）与 A4CA2FE0，revisitFinal-ios.txt、revisitFinal-watch.txt 记录成品 UUID。revisit 在 SE2 模拟器通过单双打 21、11、21 分切换、开关独立、打开和关闭气泡、间距和底栏几何。iPhone 17 原图前缀 guide-nova14-v4-，单打 single-off、single-off-help、single-on-help、single-on-close、s11、srestore，双打 doff、doff-help、don、don-help、don-close、d11again、dback，各加 .png。开关开与关均不受问号干扰，切回 21 保留。
- 同版九球修复局次挤压首位姓名。guide-9v4-three-landscape.png 和 guide-9v4-three-portrait.png。SE2 模拟器三、四人切换横竖、进操作面板、叠分本地开赛均通过。v1 无联动按钮与 v3 可联动见 guide-nv4classic.png、guide-nv4folk2.png。
- 配对第四位开球，Watch 点击大金回写手机。nv4askW.png、nv4openP.png、nv4optsW.png、nv4-cohortP.png、nv4-cohortW.png、guide-nv4-completedportrait.png、nv4doneP.png、nv4doneW.png。nv4-pixels.txt 的 iPhone 17 计分字高三人横竖分别全为 275、104 像素，四人全为 183、240 像素。表端第三、四块计分背景为 #3DA447、#9B6B43。邀请和结果页的小色条保留原色。nv4-verified.json 确认两端各存一份同 ID 记录，计分、结束两条事件逐项一致且 ID 唯一。规则版本 3、开球方和得分者下标 3，四位分数均为 −10、−10、−10、30，胜者玩家四。

### 七项首轮待查的复核分类

下表按现有证据收敛。首轮逐项表的分类保留当时口径，原断言与首败录像编号见首轮报告；模拟器判定不等于重跑真机。

|序号|复核归类|现象、判断和复验依据|
|---|---|---|
|15|脚本触点时序，真机原因推断|选人按钮随键盘移动，原触摸未进选人页。隔离重跑未稳定重现，稳定输入状态后检查选人及回到阵容，iso1 与 recheck 通过。|
|16|脚本定位|逐局分数框接近固定提交栏，且开局总分框并非该入口的逐局框。滚到可见区域，检查独立选人、逐局输入和校验，未提交。|
|20|产品的辅助功能隔离|拳击操作菜单前景时仍能查到底下的终结控件；模板隐藏被遮挡层后 finalguide 通过。无触摸穿透证据。|
|21|脚本手势区域|说明窗确实已开，系统指令在裁切的滚动视图报无可见区域。仅在与窗口相交的区域拖动，末行断言通过。|
|41|测试身份及数据|篮球详情找不到记录发生在备注前。夹具库与小组测试身份混用，隔离后核实备注保存与取消，双向身份测试另列。|
|47|脚本等待时序|自定义回合已经输入 6，键盘动画期间点 3 未切换。等待布局稳定后检查预设、失焦和键盘收回，fixbuild、recheck 均通过。|
|50|产品的重开状态隔离|斯诺克双打重开时仍有旧桌面球键。战绩与终局遮挡时移除旧球台操作，保留重开和原配置回读断言，finalguide 通过。|

### 建议手验路径

- 小组使用专用测试身份，新建活动第一场点击快速开赛，记一分，返回后重进，核对进度，再开后续场次。检查小组菜单的删除、退出为红色，普通项颜色正常，取消不执行。
- 手机计分进入乒乓球，选择单打或双打、21 分。打开问号后关闭，状态应不变。周期与自动均开时核对 3 比 2、5 平与决胜局 10 比 5；改手动后检查每个条件仅提示一次。撤销重得、回到未完局、换发归属各核一次。
- 表端前台保持计分页，手机从所支持的单打设置点手表图标，在时限内确认。两端各加分、撤销、结束，比较两端详情。九球四人选择民间追分、第四位开球，表上选择大金，核对三负一正、姓名、局次和颜色。叠分仅可本地开赛。
- 手表独立计分长按重开，先取消后确认。排球、气排球、足球与五人制展开名单并滑到底，检查末位与开始按钮。手机横屏编辑长姓名及多位分数后点右下勾，查看保存值。首轮白屏、真机系统浮层、未验证的登录及付费前置应单独复查。

### 续跑收尾与门禁

- 7BD2B25C 的 revisit 共 9 项通过。含小众项目开赛、足球进球确认后撤销、麻将面板重新记分后保存、繁中局点、网球双打改名、乒乓球 5 局 3 胜自然完赛。比赛实际点按 33 次，经两次局间休息。开分享面板不外发，关闭后进详情再返回，离开比赛后战绩只增加一份。
- 该版 SE2 小屏原图 guide-se-v4-21.png、guide-se-v4-21help.png、guide-se-v4-double21.png、guide-se-v4-doublehelp.png、guide-se-v4-doubleback.png、guide-se-v4-double11.png。双打自动换边与语音播报卡片完整，底栏可见。机测九球三、四人竖屏见 nv4-SE/manifest.json。
- 手表 23:32 结束专用模拟器已完成比赛后手动启动的前台进程，再用同一 scheme 测 A4CA2FE0，paletteRetry 192 项全过，含默认色源。保留 paletteW 启动异常，无法证明前台状态是唯一原因。coreLatest.log 包含 JifenCore 的 XCTest 66 和 Swift Testing 619 项全过。

- 3.7 (380) e70d9b71e8 加工作区 7BD2B25C，项目脚本 verify_multi_score_release.py 在隔离 SE2 首次跑完为 2 过 1 败。首触和分页通过，双击退出后未直接找到多人计分卡。日志与结果包目录 /Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20270101T153345550115Z-multi-score-release。原片最后一帧 gate1-0--0.15.png 已回计分目录，底部只露出“通用计分”标题，LazyVGrid 未加载下方卡片。现先验目录卡和旧板消失，再向下查找，原卡片仍须存在且可点击。

### 九球四人竖屏黑栏和交还

- D670AD4C-8DEE-3BA2-ADE4-1519E9988A02，Watch A4CA2FE0。横屏、2 或 3 人、其他项目与计分逻辑未因本次黑栏调整而变化。斗牛 DouniuBoardView 的 duel 竖屏窄窗口以 72 点划分操作栏、48 点触控，顶部保留座位颜色。九球四人竖屏非编辑态把底栏从玩家触控区域独立出来，72 点操作栏下方继续铺黑到屏幕底部。逐杆面板保留球台与操作行。比赛积分设置仅 2 人，不增加四人模式。
- 手机原图 fourbar-portraitP.png 与同场 fourbar-landP.png，表端 fourbar-landW.png。民间追分玩家四开球，大金后 −10、−10、−10、30。iPhone 17 顶部红蓝色贯穿，底部从 y=2304 起 318 像素纯黑背景（72 点加安全区 34 点）。主分字高横屏 183、竖屏 240 像素均等，见 fourbar-pixels.txt。各区大金、小金、黄金九、普通胜、让杆、犯规均完整可见。guide-fourbar-backonce.png 显示一次返回保留并提示，guide-fourbar-menu.png 菜单可点，guide-fourbar-ended.png 和 fourbar-finishW.png 双端结算一致。
- 叠分四人本地原图 guide-bar-classic-hid.png、guide-bar-classic-land.png、fourbar-classicP.png，保留原“自由球”。双按返回目录见 guide-bar-classic-back.png。未在真实设备、iPad、线上房间或全部语言复验。
- 23:41 交还配对设备，handoff37P.png、handoff37W.png 记录可点击入口。安装 UUID 见 handoff-finalIDs.txt。模拟器“计分器 3.7 手验 iPhone 17”与“计分器 3.7 手验 Watch 42mm”已打开计分列表，未再自动操作。独立运行使用模拟测试身份并跳过已测的计分引导，不代替正式登录、用户授权或正式环境数据。手表没有真机等待项。
- fourbar 1 项字号单元、3 项 UI 全过。独立 SE2 模拟器四人普通竖屏 fourbar-SE/3396A40F-E33A-491E-9C12-5EA090C55716.png，底部 144 像素为黑底栏，等于 72 点。四人逐杆 fourbar-SE/469034EF-D284-4A7F-84CF-902E118D9938.png，球台、操作区和导航区有明确间隔。三人竖屏对照 fourbar-SE/44D5450F-B0EA-4096-989E-E34C952C9F70.png，保留彩色底和角按钮，三行主分等大但小屏字号偏小。此次四人底栏没有扩大到三人。

## 证据

- 首败详表 /Users/yangyang/Desktop/jifenqi/jifen-ios/docs/audits/ios-3.7-se2-first-51-2027-01-01.md，原始路径索引 /Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20270101T123925402369Z-ios37-independent-preflight/first51-index.json。
- 续跑日志 /Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20270101T124414896310Z-se2-device-ui-remaining/se2-ui-remaining.log，录像按序在 /Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20270101T125133954385Z-ios37-followup/continuation-media.json。范围清单为 /Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20270101T125133954385Z-ios37-followup/se2-accounting.json。
- 下表每个短名对应 /Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20270101T125133954385Z-ios37-followup/短名.log 与同名 .xcresult，L 为日志行号。recheck 例外，位于 /Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20270101T135357312569Z-se2-audit-recheck/recheck.log。未封口日志仅引用已结束条目。独立诊断 diag 与 groups1 发生过中断。截图文件前缀 pair 后缀 P 为手机，W 为手表。外部证据按项目保留策略可能过期。
- corefix UUID E3B7579E、fixbuild C936A38A、iso1 F6ECF3DC。模拟机测试数据均隔离。不把测试夹具中的错误推断成用户战绩已丢失。

## 首轮 51 项逐项复验

|编号|功能|原用例|真机首败|模拟器历次结果|
|---|---|---|---|---|
|1|头像来源|testAvatarBadgeAndSourceDialog|脚本 L1287|过 iso1 L2511|
|2|临时成员报名|testActivityAndLineupPagesKeepRegistrationSheet|脚本 L2990|败 groups1 L1832 → 过 iso1 L2710|
|3|批量添加临时成员|testMemberAndReportSheetsAndProfilePage|脚本 L3323|过 groups1 L2011|
|4|活动首场快速计分|testActivityQuickStartEntersLiveScoring|产品 L6093|败 diag L22452 → 过 corefix L154 → 过 recheck L1814|
|5|第 2 场记赛果|testActivitySessionEditAndRecordStayOnTheSelectedMatch|脚本 L6803|过 iso1 L3125|
|6|匹克球 13 封顶和发球得分|testPickleballRuleSummaryFollowsScoringMode|脚本 L8634|过 iso1 L3273|
|7|训练排期入口|testCoachingScheduleFixedDoublesSeatsAndAbsenceNotice|脚本 L9309|过 iso1 L3341|
|8|小组危险菜单|testDestructiveManagementMenuItemsRenderRedForOwnerAndMember|产品 L9547|败 diag L22496 → 过 corefix L241 → 过 fixbuild L3280 → 过 recheck L2067|
|9|历史待删除提示|testDissolutionCooldownHasNoFooterAndBlocksTransfer|脚本 L9686|过 iso1 L3390|
|10|举报读取重试|testFailedReportReadBlocksSubmissionUntilRetry|脚本 L10423|过 iso1 L3485|
|11|访客登录后刷新邀请|testGuestInvitationRefreshesAvailabilityAfterLogin|环境 L11185|过 fixbuild L3385|
|12|审批留言保留|testGuestLoginPreservesApprovalMessageAndRequiresConfirmation|环境 L11613|过 fixbuild L3544|
|13|访客登录后返回小组|testGuestLoginReturnsToGroupWithoutAutomaticallyJoining|环境 L12008|过 fixbuild L3684|
|14|首页扫码已有成员|testHomeScannerExistingMemberOpensGroupWithoutTabBar|脚本 L12408|败 iso1 L3529 → 过 guided L8699|
|15|阵容临时成员导入|testIncompleteRosterUsesOriginalMemberAndBatchFlowWithoutLosingMatchSetup|待查 L12947|过 diag L22629 → 过 iso1 L3681 → 过 recheck L2218|
|16|手动逐局比分|testIndependentSeatSelectionAndManualResultValidationWithoutSubmitting|待查 L13681|败 diag L22801 → 过 iso1 L4080 → 过 recheck L2617|
|17|单成员邀请位置|testOverviewInviteOnlyBeforeSecondMember|脚本 L14495|过 iso1 L4118|
|18|补记规则选项|testRuleOptionsUseSelectableChips|脚本 L15656|过 iso1 L4199|
|19|羽毛球改单打|testBadmintonOpeningCourtSimplifiedChineseAndSingles|脚本 L19434|过 flow1 L183|
|20|拳击菜单遮挡|testBoxingRoundControlsStayBelowOperationMenuAndDialogs|待查 L21574|败 diag L22906 → 败 fixbuild L3792 → 败 iso1 L4325 → 过 recheck L2849 → 败 guided L8817 → 过 finalguide L2780|
|21|多人自定义计分说明|testCustomAdjustHelpScrollsWithinWindow|待查 L22521|败 diag L23011 → 过 fixbuild L3901 → 过 recheck L2956|
|22|黑八三人分组五球编辑|testEditPlacementEightBallTrio|脚本 L26519|败 flow1 L308 → 败 edits L8886 → 过 ed2 L1865|
|23|板式网球编辑|testEditPlacementPadel|脚本 L28435|过 flow1 L424|
|24|软式网球单打编辑|testEditPlacementSoftTennis|脚本 L30374|过 flow1 L536|
|25|软式网球双打编辑|testEditPlacementSoftTennisDoubles|脚本 L30502|过 flow1 L661|
|26|网球双打编辑|testEditPlacementTennisDoubles|脚本 L30998|过 flow1 L786|
|27|黑八抢局帮助|testEightBallRaceHelpStaysBesideCenteredLabel|脚本 L31470|过 flow1 L886|
|28|英文球局提醒帮助|testEnglishBookingReminderHelpOpensReadableSheet|脚本 L31973|过 flow1 L983|
|29|英文记录本地化|testEnglishLocalizationSmokeHasNoChineseOrRawKeys|脚本 L32375|过 flow1 L3176|
|30|全部战绩夹具|testGameCatalogRecordDetailFixturesCoverAll28PublicEntries|脚本 L43880|过 recheck L3525|
|31|首页分享邀请|testHomeShareInviteCanBeDismissed|环境 L45335|过 flow1 L3209|
|32|血战默认与首胡|testMahjongBloodBattleLocalDefaultsAndFirstWin|脚本 L45898|过 flow1 L3347|
|33|麻将横屏样式|testMahjongLandscapeStyleControlsRemainVisible|脚本 L46058|过 flow1 L3510|
|34|普通麻将菜单|testMahjongPhoneBoardAndMenu|脚本 L46210|过 flow1 L3850|
|35|民间九球首局顺序|testNineBallFirstUseRandomBreakerPrecedesUsageGuide|脚本 L49924|过 flow1 L4019|
|36|乒乓双打换边改名|testPingPongDoublesRenameAfterChangingEnds|脚本 L58101|过 flow1 L4256|
|37|乒乓双打四人显示|testPingPongDoublesSetupShowsAllPlayersOnScoreboard|脚本 L58206|过 flow1 L4342|
|38|乒乓单打改名和手势|testPingPongSinglesNameEditAndScoringGestures|脚本 L59018|过 flow1 L4555|
|39|深色打满制|testPlayAllSetupInDarkMode|脚本 L59137|过 flow1 L4666|
|40|打满制偶数和自定义|testPlayAllSetupSupportsEvenAndCustomSetCounts|脚本 L59255|过 flow1 L4777|
|41|篮球战绩备注|testRecordNoteSheetsHaveCloseControlsAndKeepSavedTextOnCancel|待查 L61277|败 fixbuild L3944 → 过 iso1 L4833 → 过 recheck L3673|
|42|横屏返回键|testScoreboardShowsBottomLeftBackButton|脚本 L62559|过 flow1 L4834|
|43|使用说明重开|testScoreboardUsageHintSupportsFirstEntryAndMenuReopen|脚本 L63187|败 guided L9209 → 过 finalguide L3241|
|44|希伯来语计分标签|testScoreTabShowsLocalizedRacketSportsTitle|脚本 L63328|过 flow1 L4959|
|45|自定义局数和分数|testSetupCompactCustomSetsAndPointsEditInline|脚本 L63452|败 flow1 L5108 → 过 ed2 L2014|
|46|自定义分数焦点|testSetupCustomPointsFocusesOnFirstTapAndSurvivesClearing|脚本 L63863|过 flow1 L5188|
|47|拳击自定义回合|testSetupCustomRoundsFocusesOnFirstTap|待查 L64079|过 fixbuild L4077 → 过 recheck L3805|
|48|数字方形选项|testSetupNumberChoicesUseCompactSquares|脚本 L64886|败 flow1 L5686 → 过 ed2 L2630|
|49|斯诺克双打犯规|testSnookerDoublesAlternateShotsAndHandover|脚本 L65897|过 flow1 L6036|
|50|斯诺克双打再来一场|testSnookerDoublesRecordShowsBreakAndRestoresSetup|待查 L66552|败 fixbuild L4509 → 败 recheck L4218 → 败 guided L9619 → 过 finalguide L3690|
|51|开另一场免确认|testStartingAnotherMatchOpensScoreboardWithoutConfirmation|脚本 L68154|过 flow1 L6176|

## 续跑 10 项

|录像|功能和初步归因|用例|模拟器历次结果|
|---|---|---|---|
|1|小众项目开赛 · 开赛键文案与球场站位步骤变化|MinorSportsFlowUITests/testMissingProjectsOpenSetupAndScoreboard|败 more L158 → 过 revisit L2950|
|2|关联历史 · 夹具库与小组账号混用，后续还遇到关联资料残留|ParticipantIdentityUITests/testLinkedHistoryUsesSharedRowsInMyRecords|败 guided L9690 → 过 finalguide L3777|
|3|记录行布局 · 夹具战绩受身份隔离及主页滚动区域影响|ParticipantIdentityUITests/testRecordListLayoutKeepsNamesScoresAndDurationsVisible|败 guided L9804 → 过 finalguide L3870|
|4|足球撤销 · 进球确认浮层挡住菜单|RemodelFocusUITests/testConservativeArchitectureScoreboardsScoreUndoAndExit|败 more L509 → 过 revisit L3884|
|5|麻将入口与面板 · 旧 WebKit 查询，改用原生控件|RemodelFocusUITests/testMahjongCatalogAndPanels|败 more L694 → 过 revisit L4287|
|6|乒乓双打映射 · 语音浮层与四名球员显示|RemodelFocusUITests/testPingPongDoublesStillMapsFourPlayers|过 more L785|
|7|记录详情次级页 · 只有未完局，复查战绩分区|RemodelFocusUITests/testRecordDetailIsSecondaryPageAndHidesTabBar|过 guided L9850|
|8|复盘 · 乒乓球详情夹具不可读，复查战绩分区|RemodelFocusUITests/testRemodeledRecordFixturesOpen|过 guided L9928|
|9|返回控制 · 浮层拦截与开赛页定位|RemodelFocusUITests/testRemodeledScoreboardsOpenAndShowBackControl|过 more L1229|
|10|繁中关键分 · 语音浮层与继承 21 分设置|ZhHantSmokeUITests/testTableTennisKeyPointBadgeUsesTraditionalTerm|败 more L1397 → 过 revisit L4474|

## 真机遗漏 32 项

|用例|模拟器历次结果|
|---|---|
|MainFlowUITests/testTennisDoublesCommitsNamesOnDone|败 gaps L150 → 过 revisit L2588|
|MainFlowUITests/testThreeBasketballKeepsBothScoresForCorrectionWhenBothWouldWin|过 gaps L437|
|MainFlowUITests/testThreeBasketballScoringUndoAndShotClock|过 gaps L564|
|MainFlowUITests/testThreePoolFirstPotOffersAllGroupsAndCommitsOnlyOnce|过 gaps L712|
|MainFlowUITests/testThreePoolLandscapeEditNamesKeepsFocusOnFirstTap|过 gaps L926|
|MainFlowUITests/testThreePoolSuitFoulDeductionCanBeCancelled|过 gaps L1056|
|MainFlowUITests/testUnoRoundCancelClearsDraftAndNextRoundScoresTappedPlayer|过 gaps L1273|
|MainFlowUITests/testVoiceMediaVolumeHintOnEntryAndNoHintWhenDisabled|过 gaps L1388|
|MainFlowUITests/testVolleyballPointPosition|过 gaps L2329|
|MainFlowUITests/testVolleyballTimeoutControlsAndUndo|过 gaps L2673|
|MainFlowUITests/testVolleyballWhistleIsBesideMoreDuringPlay|过 gaps L2766|
|MainFlowUITests/testWatchStartOpensDoublesCourt|过 iso1 L5086|
|MainFlowUITests/testWhistleMediaVolumeHintAndControls|过 gaps L2809|
|MainFlowUITests/testWhiteBallPenaltyEditCanCancelWithoutScoring|过 gaps L3006|
|RecordRecapUITests/testCloudMultiplayerUsesRankingAndScoreChangeCards|过 gaps L3031|
|RecordRecapUITests/testCloudTableTennisUsesFullRecapTrendAndTimeline|过 gaps L3064|
|RecordRecapUITests/testDuoCanReopenPreviewedRecordFromRecords|跳过 gaps L3070|
|RecordRecapUITests/testFullMatchAndGroupedRecapSwitchInChineseAndEnglish|过 gaps L3261|
|RecordRecapUITests/testMultiScoreUsesRankingAndScoreChangesWithoutRecapSwitch|过 gaps L3314|
|RecordRecapUITests/testPreviewedRecordUsesSystemBackToRecords|过 gaps L3340|
|RecordShareFlowUITests/testPingPongNaturalFinishHighlightsShareAndSurvivesRoundTrips|败 gaps L3443 → 过 revisit L3484|
|RecordShareFlowUITests/testRecordDetailShareCardPresentsSystemSheetAndKeepsPage|过 gaps L3583|
|WatchLinkIntroUITests/testIntroSkipsUnsupportedAppLanguage|过 gaps L3614|
|WatchLinkIntroUITests/testLocalizedIntroOpensWatchLinkSettings|过 gaps L3728|
|WatchLinkIntroUITests/testWatchLinkIntroTakesPriorityAndIsShownOnlyOnce|过 gaps L3780|
|WebViewResilienceUITests/testWebLoadFailurePanelAndRetryButton|败 gaps L3863 → 过 compact L3569|
|WechatBindingPromptUITests/testBindingButtonInSignedOutPreviewOpensLoginAfterPromptCloses|过 gaps L3895|
|WechatBindingPromptUITests/testCenteredPromptAndDismissalInSimplifiedAndTraditionalChinese|过 gaps L3958|
|WechatLoginEntryUITests/testAgreementReminderDoesNotAcceptTermsOrAutomaticallyStartLogin|未完成|
|WechatLoginEntryUITests/testWechatEntryRemainsVisibleWithoutInstallationAndFailsImmediately|过 gaps L4013|
|WeekendMembershipPreviewUITests/testAutomaticPreviewOnlyShowsForReturningSimplifiedChineseUsersOncePerWeekend|未完成|
|WeekendMembershipPreviewUITests/testPreviewRequiresTapAndShowsNativePaywall|未完成|
