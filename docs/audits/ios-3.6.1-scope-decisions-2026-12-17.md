# iOS 3.6.1 安卓 / 鸿蒙对齐：本轮范围决策与不做项专项标注

2026-12-17 · iOS 分支 `3.6`（基线 `cb64addc`）· 依据安卓 `main` `14fa72df` 与鸿蒙 `3.6.1` `b6e28111`，以及本批指定提交（`f69eeb1e`、`5d03e174`、`20df282f`、`a771bb33`、`abeda542`、`f0371024`、`6b98fdec`、`c8fe09e2`）。

## 一、明确不做项（后续不再处理）

| 项目 | 结论 | 说明 |
| --- | --- | --- |
| **穿山甲（Pangle）广告** | **iOS 永不接入** | 无论安卓/鸿蒙是否接入，iOS 端都不接穿山甲 SDK。若未来做广告变现，**只考虑 AdMob**。长期约束，后续无需再逐版本核对。 |
| **#27 跨年特惠服务端报价**（安卓 `09de0cb2`） | **不做** | iOS `NewYearLifetimeOffer` 维持现有本地 StoreKit 窗口 + 价格判断，不实现服务端 `campaignId` / `originalAmountFen` 报价、续付订单与刷新流程。涉及后端字段与活动配置，后续不再处理。 |
| **#29 引导评价墙**（安卓 `c8fe09e2` / `6b98fdec`） | **本轮不做，单独标注** | iOS 不引入 `StoreReviewWall` 评价墙与评价条目滚动卡片。**iOS 以后可能单独做**，届时另行设计，不跟随安卓/鸿蒙评价墙位置与行数规则。 |
| **房间功能** | **本轮不做** | 本批安卓/鸿蒙新增的计分房间协作功能本轮不移植；`2bea5d0d`、`cb64addc` 已收口的房间能力维持现状。 |
| **黑八 / 追分** | **本轮暂缓** | 本轮新增的黑八与九球追分规则/面板改动暂缓；已对齐能力（九球罚分默认开启、逐杆「结束本场」二次确认、追分明细/复盘等）保留。九球 0 分事件继续保留 1–99 clamp（`CrossPlatformParityTests` 锁定）。 |
| **#26 权限按钮配色** | **保留 iOS 设计差异** | iOS 房间面板是深色弹窗，角色为纯文字/无底色胶囊；不按安卓改浅绿/主题绿。 |

## 二、本轮完成项（iOS 对齐 / 修复）

| # | 事项 | 上游引用 | iOS 落点与结果 |
| --- | --- | --- | --- |
| 1 | SessionStore 环境崩溃修复 | 本轮测试修复 | `SportsSetupSettingsSection.swift` 将 `@Environment(SessionStore.self)` 改为可选，读取处 `session?.isVIP ?? false`；`ScoreboardCatalogTests.testSetupDialogHeaderMetricsAndRendering` 与 `ScoreboardDisplayTests.testSetupDialogLayoutParityAndBottomClearanceOnCompactSE` 恢复通过。 |
| 2 | 篮球进攻时限到期提示 / 音效 | 安卓 `14fa72df`、鸿蒙 `b6e28111` | 新增 `basketball_shot_clock.mp3`（与 Android/HOS 资源逐字节一致）；计分板与外部投屏在开钟后进攻时限归零且未节末/完赛时显示「进攻时间到」徽标（`basketball_shot_clock_expired`），到期边沿触发重震动与专属音效（受全局震动/音效开关控制）。 |
| 3 | 双打使用说明四角布局 | 安卓 `f69eeb1e` | 复核 iOS `HintAnimationPlayerView.DoublesMiniScoreboard` 已是四角座位名、换位、发球指示锚定发球角与四角闪烁，与鸿蒙 `DoublesGuideBoard` 结构一致，无需改动。 |
| 4 | 单双打计分震动统一 | 安卓 `5d03e174` | 复核 iOS 单打/双打计分、减分、点按、编辑与撤销各路径均只触发一次轻震动（`VibrationManager`，受全局开关控制），无重复/缺失，无需改动。 |
| 5 | 导航标签选中主题色 | 安卓 `20df282f` | 复核 `MainTabView` 使用 `.tint(Theme.accentColor)`（浅色 `#4CAF50` / 深色 `#30D158`），即主题色 `Theme.primary`，未使用 `accentForeground`，已对齐。 |
| 6 | 三人台球两笔提交差异核对 | 安卓 `a771bb33` / `abeda542` | 复核 `ThreePoolSupport` / `ThreePoolScoreboardView` 已含 5 分/3 分清台奖励、花色/自由花色、清台类型、犯规/自由球/清台 UI，复赛以新 recordID 重建状态（对应复赛闪退修复），未发现明确小缺口。 |
| 7 | 牌类盘末弹窗 | 安卓 `f0371024` | 复核 `CardSeriesRoundDialog` / `UnoSeriesDialog` 已具备获胜方、等级/积分/胜局、续打提示、撤销、结束/下一局等状态；房间分享文案已带下载链接，无需改动。 |
| 8 | 引导评价位置与点击震动（iOS 适用部分） | 安卓 `6b98fdec` | 引导选项目、返回/跳过/CTA、练习记分/撤销及付费墙方案选择/购买补齐轻震动；评分展示在付费页 Hero 下方；**不引入评价墙**（见一）。 |
| 9 | 引导付费页即时关闭与窗口高度适配 | 安卓 `c8fe09e2` | 复核 step5 `MembershipView(onClose: finish("free_home"))` 可随时关闭；内容可滚动、快捷购买栏固定底部、紧凑高度隐藏 Logo、关闭按钮常驻导航栏，已满足不同窗口高度。 |
| 10 | #40 购后引导确认流 | 安卓 `76d5b5d6` | 未登录游客引导内购买成功且本机权益生效后，先弹确认框（会员已开通 / 登录并绑定会员 / 稍后绑定，先使用）；确认进入登录绑定，绑定成功或取消均完成引导；已登录购买直接完成。策略抽为 `OnboardingPurchaseFlowPolicy`。 |
| 11 | #28 App Store 评分展示 | 安卓 `09de0cb2` | iOS 单一 App Store（id `6759768784`）：`AppStoreRatingService` 优先请求公开 iTunes lookup API（按地区、3 秒超时、15 分钟缓存、失败静默），读取失败或无人评分时以发版分数 **5.0** 兜底；付费页未开通 Hero 展示分数 + 星级徽章。 |

## 三、本地化

新增 6 个 key：`basketball_shot_clock_expired`、`guest_purchase_success`、`guest_purchase_success_message`、`guest_purchase_bind`、`guest_purchase_later`、`membership_rating_accessibility`。
en / zh-Hans / zh-Hant 已提供正式文案；44 个生成语言目录与 `.lproj` 按现有惯例先写入英文兜底（`status: reviewed`，备注待本地化）。`localize.py validate --all --require-reviewed --check-resources` 无 blocker。

## 四、验证与证据边界

- `xcodebuild test`（`jifen` scheme，iPhone 18 Pro 模拟器）：目标测试类 84 项全部通过（含上述 2 个环境崩溃回归、`LocalizationIntegrityTests`、`AppStoreRatingServiceTests`、`OnboardingPurchaseFlowPolicyTests`、`ScoreboardUsageHintTests`、`CardSeriesParityTests`、`UnoSeriesParityTests`、`GuestMembershipEntitlementTests`）。
- 全量 `jifenTests` 与 iPhone SE2 真机 Debug 包安装结果见本次收尾记录；真机验收仅覆盖安装与启动，不等同于逐项 UI 手工点测。
- 自动化 UI 测试与实房联调未在本轮执行；#26 保留设计差异为产品确认结论。