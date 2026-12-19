# iOS 3.6（100）全球跨年终身买断

2026-12-20。苹果价格排期已更新，客户端改动仅在本地。未上传、提审或发布客户端，未发起购买。本文取代[12 月 19 日仅中国大陆优惠的计划](ios-3.6-new-year-pricing-2026-12-19.md)。

## 正式排期

[App Store Connect 终身会员](https://appstoreconnect.apple.com/apps/6759768784/distribution/iaps/6807102027) 为非消耗型商品 `iscoreboard_lifetime_vip`。活动日期为 2026 年 12 月 25 日至 2027 年 1 月 3 日，1 月 4 日恢复原价。只修改这件商品的临时价格，保留中国大陆为基准区，其他商店在结束后恢复自动定价。月费和年费未变更。

| 商店 | 原价 | 活动价 |
| --- | ---: | ---: |
| 中国大陆 | CNY 48 | CNY 20 |
| 中国台湾 | TWD 220 | TWD 99 |
| 日本 | JPY 1,100 | JPY 500 |
| 韩国 | KRW 11,000 | KRW 5,000 |
| 美国 | USD 6.99 | USD 3.49 |
| 德国、法国、西班牙、葡萄牙 | EUR 7.99 | EUR 3.99 |
| 墨西哥 | MXN 149 | MXN 74 |
| 巴西 | BRL 49.90 | BRL 24.90 |
| 丹麦 | DKK 59 | DKK 29 |
| 俄罗斯 | RUB 599 | RUB 299 |
| 沙特阿拉伯 | SAR 29.99 | SAR 14.99 |

除中国大陆、台湾、日本和韩国外，逐区选择不高于原价一半的最高可选价格点。写入前再次确认上次排期未变更，提交一次，返回 HTTP 201。回读 175 区、525 条时段，逐项核对商店、币种、日期、价格、价格点和自动定价状态，无差异。App 在 173 区可售，阿富汗和摩洛哥的 App 内容状态为 `CANNOT_SELL_CONTESTS`。本次没有改动销售范围。[排期回执](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-20-newyear-2027-global/排期核验.md>)和[各区明细](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-20-newyear-2027-global/全球终身买断价格.csv>)保存在正式发布资料中。

## 客户端与验收

- [核价表](../../jifen/Resources/NewYear2027Prices.json)取自排期回读，仅用来验证活动价、确定时段和提供原价。首页、设置、会员页、弹窗和开通按钮使用当前商店的 StoreKit 商品显示价。划线原价用该商品的价格格式显示。商店切换、回到前台和活动边界重新读取。商店、币种、金额或商品不符时不展示跨年优惠，购买前再次核价。
- 各地的[苹果生效时刻](https://developer.apple.com/help/app-store-connect/reference/pricing-and-availability/app-store-pricing-and-availability-start-times-by-country-or-region/)用两个排期日的 UTC 04:00 加各区小时偏移计算。苹果表中玻利维亚写作 BO，按 BOL 处理。尼日利亚一行标为 NER，尼日尔与尼日利亚均按该行的 -4 小时处理，仍以 StoreKit 实际降价为展示前提。
- App 语言决定文案，商店决定价格。祝福语支持简繁中文、英语、日语、韩语、法语、德语、西语、葡语、阿拉伯语、俄语和丹麦语，其他语言的海报用英语。阿拉伯语祝福从右向左阅读，计分牌数字保持左 20 右 27。弹窗、活动标签、购买操作和倒计时覆盖 47 种语言。
- 启用会员免打扰、首页空闲时仅自动弹出一次、关闭后显示横幅及与周末活动互斥。未登录时，两份协议中间使用相应语言的连接词。优惠页面保留恢复购买和协议勾选操作。
- 上线前仍须验证实际候选构建。12 月 25 日及 1 月 4 日分别从各区核对 StoreKit 实时报价、优惠入口、购买按钮与苹果系统确认页。线上调价对旧版也生效，新的弹窗需要安装包含本次修改的版本。

## 本地复验

- iOS 3.6（100），基线 `540e7191226cdeb879b06e944a62e67826002bfb` 加当前工作区修改。[1,277 个构建与验证输入](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T172136439132Z-global-newyear-2027/latest-before.sha256>)的清单 SHA-256 为 `a9ccdcbf253e4891f035de694af648a034c00886a75119b3582786548b0a58e8`。
- iPhone 18 Pro 模拟器，iOS 27.2，[会员和账号测试 69/69 通过](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T172136439132Z-global-newyear-2027/unit-4.xcresult>)，零跳过。覆盖活动边界、175 区价格校验、会员免打扰策略、弹窗和横幅展示顺序、账号隔离、商店切换。测试中的小数使用整数换算，避免 Swift 浮点字面量引入误差。本地 SKTestSession 按排期创建商品，在 [15 个商店](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-20-newyear-2027-global/StoreKit-local-quotes.json>)验证币种、活动价、原价格式与购买前二次报价。实际 App 运行方案未设置模拟商店。
- 本地化工具校验 44 份生成资源，阻塞项为零。额外回读构建产物中的 47 套文案，逐一验证 7 个活动键和左右两侧祝福语。英语海报复用会产生与英语原文相同的提示。
- [12 种语言对照图](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-20-newyear-2027-global/跨年弹窗-12种语言.png>)和 [15 份完整截图](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-20-newyear-2027-global/弹窗预览>)来自独立模拟器预览包，使用 App 的首页、跨年展示逻辑、弹窗及打包资源。注入活动窗口、未登录非会员展示状态和当地 StoreKit 测试报价，禁用实际购买及恢复，未改动设备时钟。阿拉伯语、俄语、丹麦语在最后一轮单独重拍，其余截图使用同一份界面实现。补查 iPhone SE 二代德语、西语、韩语、越南语，iPad Pro 法语与巴西葡语，深色外观、简体中文搭配美元、英文搭配日元及阿拉伯语从右向左的排版。
- 外部测试批次中的原始证据按项目规则过期，发布资料中的排期回执和选定截图独立保留。
- 使用 iPhone 18 Pro 运行 `python3 scripts/verify_multi_score_release.py --simulator 67D38089-73B4-499E-9893-76396EAB2AFF`，复用既有 DerivedData。[多人计分 3/3](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T174242096006Z-multi-score-release/MultiScore.xcresult>) 通过，零失败、跳过及预期失败。最终测试前后输入清单一致。较早一轮三项测试也通过，但清理工具扫描另一场构建的临时文件时遇到文件消失。以最后一轮为准。

- 会员测试批次已解除活动标记。首次清理时其他构建中的临时文件消失，随后最终多人计分脚本完成同一目录的清理，返回码为 0，两个批次均已结束。
