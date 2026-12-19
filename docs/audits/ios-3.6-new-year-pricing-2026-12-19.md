# iOS 3.6（100）会员促销与报价检查

> 下文保留最初的中国大陆方案与历史验证。12 月 20 日已改为[全球排期与多语言弹窗](ios-3.6-new-year-global-2026-12-20.md)，请按新排期验收。

2026 年 12 月 19 日至 20 日，北京时间。App Store Connect 已保存价格排期，客户端修复在本地，TestFlight 仍为 3.6（99）。没有发布新构建、改动个人权益或修改 RevenueCat 投放。

## App Store Connect

终身非消耗型内购 [iscoreboard_lifetime_vip](https://appstoreconnect.apple.com/apps/6759768784/distribution/iaps/6807102027) 的中国大陆价格点中不含 ¥20.27。按确认的 ¥20 提交一次，响应 HTTP 201。回读 175 个地区、525 条时段记录，逐项核对币种、价格、价格点及自动定价状态。包月 ¥3、包年 ¥18 均保持原价。

| 生效日期 | 中国大陆终身买断 | 其他 174 个商店 |
| --- | ---: | --- |
| 2026-12-24 及之前 | ¥48 | 自动定价 |
| 2026-12-25 至 2027-01-03 | ¥20 | 固定为各自原价格点 |
| 2027-01-04 起 | ¥48 | 恢复自动定价 |

中国大陆为基准区。[Apple 临时调价规则](https://developer.apple.com/help/app-store-connect/manage-in-app-purchases/schedule-price-changes-for-in-app-purchases/)会在活动期间暂停自动调价。此价格对已上线版本生效。[正式排期核验与回执](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-19-newyear-2027-china/排期核验.md>)单独保留。

## 99 的表现与本地修复

- 99 归档源码只排除终身用户，已登录的年费会员也可能收到周末弹窗。100 统一使用账号 VIP 角色、套餐、活跃会员详情和本机 StoreKit 权益。登录、恢复中、离线恢复失败或无法重新核实账号时不弹。会员状态变更或切换账号时关闭已打开的促销。显式调试预览单独保留。
- 旧版只拿到 VIP 标记，或普通会员缺少到期日时，可能把有效期显示为永久。现在仅对确认的终身权益显示永久。
- 只读检查 RevenueCat 正式投放，周末单品为终身买断。通过兼容格式读取的模板使用 `{{ product.price }}`。[RevenueCat 的 TestFlight 说明](https://www.revenuecat.com/docs/test-and-launch/sandbox/apple-app-store)记录过美元商品元数据。没有用户设备当时的原始报价，无法确定该次返回的商店或币种。
- 简体中文周末自动弹窗只在中国大陆商店和人民币报价同时满足时出现。跨年入口沿用北京时间和语言条件，还要求商店为 CHN、商品为终身、金额为 CNY 20。活动期间仍与周末弹窗互斥。所有金额使用 StoreKit 返回的显示价。其他地区仍能主动打开会员页查看当地价格。
- 会员页在前台恢复、商店切换和活动起止时间点重新读取报价。清理旧报价，异常时允许重试。购买前再次校验最新商品金额和币种，发生变化时中止这次购买。

## 本地验证

- iPhone 18 Pro 模拟器，iOS 27.2。3.6（100）以 `8ab4ed928070f8cbed912a8a2ad5de244bb676db` 加当时工作区变更为准。[输入文件清单](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T153830602256Z-ios36-newyear-china/member-input.sha256>)覆盖 1,271 个文件，清单 SHA-256 为 `9c006b5162a1782e75110bb64bf591e2f51c53943ddd07751a8cc510839c3f24`。
- [65 项测试](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T153830602256Z-ios36-newyear-china/member-final.xcresult>)全部通过，零跳过。覆盖会员、登录会话、账号合并隔离、游客权益、临时登录失败、周末频率、不同商店和币种的组合、异常报价及跨年边界。
- 首次禁用模拟器签名时，测试用商店没有按配置生效，读到沙盒 USA、USD 6.99，保留[失败记录](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T153830602256Z-ios36-newyear-china/store-1.xcresult>)。用 Xcode 默认模拟器签名重测和合并复测均通过。通过 Apple [SKTestSession](https://developer.apple.com/documentation/storekittest/sktestsession) 在本地创建商品，StoreKit 两次查询得到一致的 CHN、CNY 和 **¥20.00**。配置只在测试中生成，未挂到 App 运行方案。
- 尚未覆盖用户那台手机的 TestFlight 报价、活动开始及恢复当天的线上商品和真实付款页。12 月 25 日及 1 月 4 日应分别核验中国大陆商店的实时报价、首页、设置、会员页与系统确认页，分别预期 ¥20、¥48。本轮未发起购买。
- 同一份 3.6（100）源码用 `python3 scripts/verify_multi_score_release.py --simulator 67D38089-73B4-499E-9893-76396EAB2AFF` 并复用 DerivedData 验证，[多人计分 3/3 通过](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T160232042251Z-multi-score-release/MultiScore.xcresult>)。首触、翻页和双击退出均通过，零失败、跳过或预期失败。检查前后输入清单一致。
- 测试原始证据位于仓库外，按项目保留规则会过期。线上排期凭证单独保留。

## 12 月 20 日补验 · 跨年底部弹窗

正式代码在北京时间 2026-12-25 至 2027-01-03 使用独立的跨年底部弹窗。条件包括简体中文、中国大陆商店、有效的 CNY 20 终身商品报价、非会员、没有待确认交易、首页空闲。活动窗口内不回退到周末促销。保留会员页与「我的」入口，首页不再直接打开完整方案页。

| 操作 | 预期与验收 |
| --- | --- |
| 首次符合条件 | [先自动弹出，横幅不可见](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T160818419838Z-ios36-se2-promo-preview/shots/01-auto.png>)。每次安装在本次活动中只自动展示一次 |
| 关闭或拖动顶部拖动条下滑 | [首页顶部出现横幅](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T160818419838Z-ios36-se2-promo-preview/shots/02-banner.png>)。冷启保留横幅，不再自动弹 |
| 点击横幅 | [重开同一张跨年优惠页](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T160818419838Z-ios36-se2-promo-preview/shots/03-reopen.png>) |
| 未勾选协议 | 拦截开通并提示。勾选后可继续 |
| 模拟购买成功 | [弹窗关闭，横幅隐藏](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T160818419838Z-ios36-se2-promo-preview/shots/04-preview-success.png>) |
| 模拟已是会员或拿不到报价 | 无弹窗、无横幅 |

- iPhone SE 第二代，iOS 27.2.1，750 × 1334。独立调试包「跨年预览」复用正式弹窗、展示逻辑与横幅。首轮系统材质使首页颜色透入，改为不透明底色并收紧底部留白。通用下滑手势首次没有关闭，改从系统拖动条向下拖，完整流程已[通过](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T160818419838Z-ios36-se2-promo-preview/phone-4.xcresult>)。[真机最终效果](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T160818419838Z-ios36-se2-promo-preview/shots/05-se-ready.png>)。
- [隔离测试替换项](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T160818419838Z-ios36-se2-promo-preview/preview-fixtures.diff>)包括活动日期、会员资格、商品报价和本地回调，预览包中禁用真实购买与恢复。未调整手机时钟、修改账号、下单或上传 100。未覆盖线上生效、真实扣款、跨设备续订或退款。用户原有 App 和预览包标识不同。
- 静态对照 Android 的 `NewYear2027CampaignPolicy.kt` 与 `NewYear2027MembershipSheet.kt`，以及鸿蒙的 `Index.ets`、`weekendMembershipPolicy.ts` 与 `WeekendMembershipSheet.ets`。两端均提供单次自动弹出的跨年活动。Android 可向月费会员提示升级，鸿蒙也允许符合条件的订阅会员升级。iOS 保留有效会员免打扰，横幅等待自动弹窗关闭后再显示。只读核对两端，复用鸿蒙项目中的计分牌素材。
- 3.6（100）本地基线 `3cc6bac956c601007d6e4d35f29ec1ea8e10bec7` 加工作区改动。[1,280 项输入清单](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T160818419838Z-ios36-se2-promo-preview/release.sha256>) SHA-256 为 `5ab37ee288de0e1bf4d13453a7dfdbbd4db075d90d625b997b61c9ad02077d75`。iPhone 18 Pro 模拟器 iOS 27.2 [会员与账号测试 67/67](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T160818419838Z-ios36-se2-promo-preview/newyear-3.xcresult>) 通过，零失败、零跳过。测试原始证据在仓库外，按项目规则会过期。
- 同一份源码运行 `python3 scripts/verify_multi_score_release.py --simulator 67D38089-73B4-499E-9893-76396EAB2AFF` 并复用 DerivedData。[多人计分 3/3](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T162804625041Z-multi-score-release/MultiScore.xcresult>) 通过，零失败、零跳过或预期失败。
