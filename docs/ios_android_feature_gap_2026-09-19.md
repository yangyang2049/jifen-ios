# iOS vs Android 功能差距报告（2026-09-19）

- **基准**：`jifen-android` 工作树 3.2（含未提交的麻将/投篮训练/会员页改动）vs `jifen-ios` main 工作树。全部结论以两端当前代码为权威来源，文档仅作线索；置信度 低/待核实 项已单独标注。
- **口径**：本报告只列「iOS 相对安卓缺失或未对齐」项 + 必要的反向差异说明。「双端都没有」的纸面功能（小组/广场、多人同场联机、远端反向控制、数据导出导入）不计入差距。

---

## 一页结论（按优先级）

| # | 优先级 | 差距 | 一句话现状 |
|---|---|---|---|
| 1 | **P0-决策** | 手表生态 | 安卓有 OPPO 手表独立 App（离线 15 运动+工具）；iOS 手表与 WatchConnectivity 已于 2026-09-14 整体清理下线，仅存"手表来源"徽标 |
| 2 | **P0** | 微信登录 | 安卓微信 SDK 登录已上线；iOS 仅枚举预留 `case wechat`，无 SDK 无端点 |
| 3 | **P0-合规** | 首启法务同意 | 安卓有首启协议+隐私双弹窗；iOS 已移除并"隐式同意"，且友盟因此首启即上报——App Store 审核风险，属产品对齐中的反向差距 |
| 4 | **P0** | 繁体中文 | 安卓 3 语言（简/繁/英 + per-app 语言）；iOS 仅 en + zh-Hans，无 zh-Hant 资源 |
| 5 | **P1** | 麻将记分板 | 安卓 3.2 全套（S4 内核+结算面板+显示态契约+记录双轨）；iOS 全仓零命中。3.2 跨端对齐重点 |
| 6 | **P1** | VIP 功能门控 | 安卓以语音笔记为唯一强校验 VIP；iOS `isVIP` 仅徽章/文案，零门控 → 语音笔记收入漏口 |
| 7 | **P1** | 兑换码/礼品卡 | 安卓会员页有 redeem-code；iOS 2026-08-31 决策删除全部入口，服务端能力共用但 iOS 不可用 |
| 8 | **P1** | 客户端配置下发 | 安卓有 `ClientConfigApiService`/`ScoreboardClientConfigStore`；iOS 无对应模块 |
| 9 | **P2** | 记录回放/审计视图 | 安卓有 `VIEW_AUDIT_LOG` 能力+事件流回放（中置信度）；iOS `replay()` 仅内部一致性校验，无用户入口 |
| 10 | **P2** | 足球判罚事件 / 独立通用倒计时 / 预约日历事件关联 | 安卓有（足球判罚为中置信度）；iOS 分别仅半场钟、倒计时挂在超时工具、预约仅本地通知 |

---

## 三层明细

### L1：游戏/计分板类型

| L2 功能 | L3 具体差距 | 安卓证据 | iOS 现状 | 优先级 | 跟进建议 |
|---|---|---|---|---|---|
| 麻将 | 独立记分板 + 结算面板（胜者/付款者/多退少补）+ 四川血战预设 + 记录链 | `s4/mahjong`、`MahjongScoreScreen.kt`（3.2 未提交） | 零命中 | P1 | 待安卓麻将 commit 冻结后移植；复用 ScoreCore S4 快照式 undo 模式，同步进投屏/云端支持集 |
| 目录规模 | 计分入口 30 vs 29（差异即麻将）；壁球/投篮训练/板式网球等其余项两端均有 | `ScoreTabScreen.kt scoreSections` | `GameCatalog.swift`（含 squash，**旧审计文档"无 squash"结论已过时**） | — | 无需动作，仅需在跨端文档更正壁球状态 |
| 棋类计时钟 | 计时模式数：安卓 3（倒数/加秒/读秒）vs iOS 4（多 delay 延迟） | `TimeMode.kt` | `BoardTimerConfig.swift` | 反向 | 安卓可反向对齐 delay 模式 |

### L1：记分板核心能力

| L2 功能 | L3 具体差距 | 安卓证据 | iOS 现状 | 优先级 | 跟进建议 |
|---|---|---|---|---|---|
| 足球判罚 | 角球/黄红牌类板内事件 | `screen/score/sports/` 足球板（中置信度） | 仅 `footballHalfLengthSeconds` 半场钟 | P2 | 先核实安卓暴露形态，再决定是否对齐 |
| 网球双打 | 逐局发/接发轮转 | 有独立网球 VM（轮转程度待核实） | 仅 `doublesFirstServerSlotInSet`+改名，无轮转规则 | P2 | 两端先各自核实，确认后作为双端同源修复项 |
| 乒乓 ITTF 判罚序列 | 黄→红1→红2→上报 | `TableTennisPenalty.kt` | `PingPongPenaltyStage` 同序列 | — | 已对齐 |
| 撤销/换边/自动换边/让分/上限分/deuce/发球权/官方中断/TTS/样式 V2/主题(各 12 套)/触摸保护/双击减分/断点续赛 | — | 内核族 S1–S4 各项 | 对应 Rally/Line/Tennis/Basketball/s2/s3/s4 族均已接线 | — | 核心记分能力两端实质对齐，无差距 |

### L1：联动与多设备

| L2 功能 | L3 具体差距 | 安卓证据 | iOS 现状 | 优先级 | 跟进建议 |
|---|---|---|---|---|---|
| 手表 | 独立手表 App：离线 15 运动记分、赛制 setup、专项（斯诺克罚分/九球追分/射箭决射/羽 3v3）、工具（抛币/随机数/10 秒/计数器）、11 页引导、设置 | `wear-oppo/` 模块（独立 applicationId） | 已整体下线（2026-09-14），仅记录来源徽标 `syncFrom=="watch"` | P0-决策 | 这是产品线决策而非纯移植：若 iOS 需手表覆盖，需立项重建 watchOS 版（历史实现可参考鸿蒙 13 运动对齐口径）；若明确不做，请在跨端文档固化该决策，避免每轮审计反复出现 |
| 云端实时分享 | 支持项目面 34 vs 33 个 gameType | `GameTypeCloudMapping.kt` | `CloudSyncGameTypes.supported` | P2 | 拉一次两端 supported 集合 diff，补齐 1 项差值（疑为麻将或 counter 类） |
| 第二屏投屏 | 原生外接屏（安卓 Presentation / iOS ExternalDisplaySceneDelegate+lease） | `CastScoreboardPresentation.kt` | 已接线 | — | 形态不同、能力对等，无需动作 |
| 本地多机联机 | 两端均未产品化：安卓仅骨架模型；iOS MCSession 引擎完整但休眠（`lanPeerSyncEnabled=false`、无 UI） | `live_collab/*` | `LocalPeerRoomManager.swift` 注释确认 dormant | — | 不计差距；若要启动，iOS 侧引擎现成、成本最低 |
| 远端反向控制（弹幕/远端改分入站） | 两端消息类型均已定义、handler 均未注册 | `WsMessageType` vs `registerWsHandlers()` | 同（云端仅单向广播） | — | 不计差距，属双端共同 backlog |

### L1：账号与数据

| L2 功能 | L3 具体差距 | 安卓证据 | iOS 现状 | 优先级 | 跟进建议 |
|---|---|---|---|---|---|
| 登录方式 | 微信登录 | `wxapi.WXEntryActivity`、wechat 源集 | 仅 `reserved = [.wechat]` 枚举 | P0 | 国内 iOS 用户登录主力入口；接微信 OpenSDK + 服务端 `/login/wechat` iOS 分支。华为登录为平台特有，不对齐 |
| 扫码登录 | 全链路 | 已上线 | 代码已接线（`QRLoginApprovalView`），真机验证仍列 TODO P0 | P1 | 排一次真机联调即可关闭 |
| 客户端配置下发 | 功能开关/目录远程下发 | `ClientConfigApiService.kt`、`ScoreboardClientConfigStore.kt` | 无模块、grep 零命中 | P1 | 补一个只读 config store，复用鸿蒙/iOS 无关的同一路 API；否则 iOS 永远无法远程开关功能 |
| 记录云同步 | — | 双端均仅本地（明确设计）；iOS 有 `RecordSyncOutbox` 骨架但零调用方、服务端无端点 | 同 | — | 不计差距；三端同步若立项则按 TODO P0 另行排期 |
| 数据导出/导入/备份 | 双端均无用户侧导出 | 明确不做（allowBackup 排除） | 仅内部容灾 json | — | 无 |

### L1：记录与统计

| L2 功能 | L3 具体差距 | 安卓证据 | iOS 现状 | 优先级 | 跟进建议 |
|---|---|---|---|---|---|
| 回放/审计视图 | 事件流重放的用户可见入口 | `SessionAuditAndReplay.kt` + `VIEW_AUDIT_LOG`（中置信度） | 内部 `replay()` 校验，无 UI | P2 | 先确认安卓是否真在记录详情暴露；若是，iOS 补入口 |
| 历史/详情/复盘/趋势/分享长图/重开一场/批量删除/常用名与场地库/预约提醒/积分表/语音笔记 | — | 各项均已实现 | 各项均已实现，且详情页多一个**比分纠错 sheet**（`adminCorrect` 留痕）为 iOS 特有 | — | 核心记录链路对齐；比分纠错可反向同步给安卓评估 |
| 跨记录聚合统计 | 胜率/赛季总览 | 双端均无（VIP 文案"高级统计"两端都未实现——文案口径问题） | 同 | P2 | 修订会员权益文案或立项统计，二选一，属产品决策 |

### L1：商业化

| L2 功能 | L3 具体差距 | 安卓证据 | iOS 现状 | 优先级 | 跟进建议 |
|---|---|---|---|---|---|
| VIP 门控口径 | 语音笔记是否锁 VIP | `VoiceRecordingEntitlement.kt` 唯一强校验 | `RecordNotesCard` 无门控，`isVIP` 仅徽章 | P1 | 统一"语音笔记=VIP"这一处口径后 iOS 补 gate（一处校验，成本低）；若安卓准备放开则同步删除门控 |
| 兑换码/礼品卡 | redeem code | `AccountMembershipScreens.kt` redeem 区块 | 已决策删除（2026-08-31） | P1 | 确认删除是否仅限"Apple 合规考虑"；实体卡/渠道赠卡是运营通用手段，建议 iOS 恢复只读兑换入口（IAP 之外不走 IAP 结算的礼品卡需按 App Store 指引设计） |
| 支付 | 微信内购 vs StoreKit | `WECHAT_PAY_*` flavor | StoreKit 2 月/年/终身 + jws 回执兑换 | — | 平台各走各的，无差距；但注意安卓仅 lifetime 主推 vs iOS 有订阅，**定价矩阵跨端口径需产品确认** |
| "无广告体验"文案 | 两端均无任何广告 SDK | — | 两端 VIP 文案都写"无广告体验" | P2 | 文案与事实不符（两端同问题），建议一并清理 |

### L1：工具类功能

工具目录 10 项（抛币/骰子/哨子/随机分队/红黄牌/积分表/弹幕/日期时间/AA/10 秒挑战）+ 秒表/魔方/棋钟/超时时钟 **两端全量对齐**。唯一小差距：

| L2 | L3 | 安卓 | iOS | 优先级 | 建议 |
|---|---|---|---|---|---|
| 倒计时 | 独立通用倒计时工具（跨页持续、崩溃恢复 coordinator） | `CountdownToolScreen.kt` | 能力挂在超时/棋钟，无独立入口（中置信度） | P2 | 低价值，可不做；做则复用超时钟 |

### L1：设置与体验

| L2 功能 | L3 具体差距 | 安卓证据 | iOS 现状 | 优先级 | 跟进建议 |
|---|---|---|---|---|---|
| 语言 | 繁体中文 | `values-zh-rTW` + `localeConfig` | 仅 en/zh-Hans 两个 lproj | P0 | 补 zh-Hant.lproj；词条可从安卓 `values-zh-rTW` 直接对照迁移，是全部差距中性价比最高的一项 |
| 首启法务 | 协议+隐私双弹窗 | `FirstLaunchLegalScreen.kt` | 刻意移除、`acceptCurrentDocuments()` 隐式同意；友盟 `initializeIfConsented` 因此首启即上报 | P0-合规 | 恢复首启弹窗并把同意门控接到 UMeng 初始化与账号上报之前；这是提审被拒的现实风险点 |
| 外观/记分板主题/样式编辑/交互开关/音效振动常亮/使用提示/FAQ/反馈/商店评分/埋点/iPad 宽屏 | — | 均已实现 | 均已实现 | — | 对齐；iOS 无应用内语言切换 UI（跟随系统），安卓 13+ 有 per-app 语言，属平台机制差异不计差距 |
| 应用内更新 | HMS 应用内更新 | `HuaweiAppUpdateBridge.kt` | 无（App Store 机制不支持） | — | 平台特有，不对齐 |
| 小组件/磁贴/厂商推送 | — | 安卓也没有 | 没有 | — | 双端空白，非差距 |

---

## 跟进建议汇总（建议按此顺序执行）

1. **产品决策先行**（本周内定，否则后续全部挂起）：
   - 手表：iOS watchOS 重建 or 正式宣告不做并固化文档口径（#1）
   - 定价与权益：语音笔记 VIP 门控统一口径、订阅 vs 终身跨端矩阵、"无广告"文案清理
2. **P0 工程项**：恢复首启法务弹窗（含友盟 consent 门控）→ 补 zh-Hant 资源 → 微信登录排期（SDK+服务端联调）
3. **P1 移植/补口**（2026-12-20 复核）：麻将记分板——未实现，已登记 `TODO.md`「麻将玩法」；客户端配置下发模块——✅ 已完成（`jifen/Core/CloudSync/ScoreboardClientConfigStore.swift`，`GET /api/client-config/scoreboard`，已接入云同步/房间）；扫码登录真机回归——仍待真机实测，见 `TODO.md` P0「账号体系对齐」；兑换码入口评估恢复——✅ 已定（客户端自建兑换码/礼品卡入口已移除，改用 StoreKit 优惠码，Sandbox 验收见 `TODO.md` P1「会员兑换码与赠卡」）。
4. **P2 收尾**：云端支持集 34 vs 33 diff 补齐；网球双打轮转两端核实；记录回放入口、足球判罚、独立倒计时按核实结果逐个关闭

## 证据与局限

- 底稿来自对两端仓库的只读代码审计（导航/内核/资源/清单交叉 grep），未执行任何构建。
- 安卓工作树含 72 文件未提交改动（麻将、投篮训练等），该项以工作树为准，commit 冻结后建议对本报告第 5、P1 麻将行复核一次。
- 标注「中置信度/待核实」的行不作为差距结论，仅供跟进时优先验证。
