# 全能计分器 iOS 3.6（100）发版前检查

2026-12-19 · Xcode 27.3（27C47）· iPhone、iPad 和 Apple Watch。仅检查本地候选，没有上传、提交审核或发布。

## 候选与分支

- 基线为 `3.6` 与 `origin/3.6` 的 `8ab4ed928070f8cbed912a8a2ad5de244bb676db`。本轮纳入当前工作区的产品、测试及脚本改动。手机和 Watch 的 Debug、Release 均从 96 改为 100，版本保持 3.6。
- 候选 Git tree 为 `41e5061bfe0942378ce94445175f030ee736f588`。在独立临时索引从 HEAD 还原 [工作区补丁](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-19-3.6-100-preflight/working.diff>) 并核对，含 186 个跟踪文件和 1 个新增源码。包含动画依赖的 [ClockHintBoards.swift](../../jifen/Features/Scoreboard/UsageHintAnimation/ClockHintBoards.swift)，该文件仍未跟踪。直接检出远端分支会漏掉工作区改动。
- [1,498 个构建及验证输入的 SHA-256 清单](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-19-3.6-100-preflight/build-inputs.sha256>) 摘要为 `3dafc142ed54fa8e8f6c1607d03deacded6c0e7bc52aa09cf72f8718f595c9b6`。提交、推送、合并、清理分支和修改原暂存区均未执行。
- 两个 worktree 中，主目录有上述改动，另一个为 3.5（95）归档的干净分离检出 `4e630495`，其提交已在 3.6 历史中。
- 通过远端实时引用、祖先关系和补丁等价性核对 [12 个本地及 16 个远端分支](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-19-3.6-100-preflight/branches.tsv>)。仅下表两条功能分支有独立改动，符合原定延期范围。`main`、本地 `3.5` 超出远端的 5 个提交以及其余分支均已包含。
- 两条 12 月 6 日的 stash 内容相同。投屏全屏展示、防下拉退出和吹哨停表已在 `046a30eb` 合入。后续 `3e44c313` 调整了吹哨条件，未重新套用旧补丁。

| 暂不合入的分支 | 3.6 未包含的提交 | 内容 |
| --- | --- | --- |
| `codex/participant-avatars` | `30a581de` | 恢复参赛者头像与图片同步，3.6 已明确通过 `af07b6cd` 移出 |
| `feat/mahjong-ios` 及同名远端 | `0c0b7f2a`、`586794d4`、`4b4dafb1`、`09179397` | 麻将引擎、接线、投屏及防误触，远端与本地同一分支头 |

## 验证范围

- 核心引擎 47 个套件，499/499 通过。Apple Watch 46 mm 模拟器单测 170/170 通过。
- iPhone 18 Pro 模拟器 1,398 项，1,396 通过、0 失败、2 跳过。真实 APNs 沙盒探测需显式开启，3.6 不展示 Watch 启动介绍。手机单测启动后仅 Watch 文案、生成脚本和说明变化，手机源码与手机测试输入保持一致。
- 兼容性复验用实际送审的 `4e630495` 编译 3.5 核心库并生成合成数据，当前 3.6 读取成功。覆盖 35 种记录和摘要、掼蛋及 UNO 快照与两份手动草稿、九球、斯诺克和升级的撤销重记及重存。使用实际序列化字段抽取的本地测试，未执行真机覆盖升级。
- Watch 初验发现 92 处手机和手表共用文案不同。通过 `localize.py sync-watch --all` 按已审校目录更新 44 种语言的追分及联动名称，简繁中文和英文同步换边，英文统一 How to Use。二次生成零变更。47 套 Watch 资源、397 个词条通过 `watch_coverage.py --check`。手机和 Watch 的 296 个 strings / stringsdict 文件通过语法检查。
- 本地化脚本测试 55 项中 54 项通过，跨仓一致性检查仍有 1 项失败。Android 的 `GroupUi.kt` 缺少 `ACCOUNT_MERGE_INVALID`，iOS 的 [GroupErrorMessage.swift](../../jifen/Features/Groups/GroupErrorMessage.swift#L69) 和鸿蒙已有映射。按用户指定保留 Android 缺口，未修改其他仓库或放宽断言。
- 多人计分门禁在上述 3.6（100）快照上通过。iPhone 18 Pro 模拟器、iOS 27.2，运行 `python3 scripts/verify_multi_score_release.py --simulator 67D38089-73B4-499E-9893-76396EAB2AFF` 并指定复用的 DerivedData。首触、翻页、双击退出 **3/3 通过，零失败、跳过或预期失败**。[原始结果](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T142805556895Z-multi-score-release/MultiScore.xcresult>) 按保留期清理。更换候选源码需重跑。
- iPad Pro 11 英寸模拟器 2/2 通过，覆盖首次保持自然方向、一次性选择和当前计分板切换横屏。
- 44 个生成语言目录和打包资源检查零阻塞，语音词表校验通过。全量仍有 19,540 条与原文相同及 135 条长度提示，本次增改的 23 个英文键没有这两类提示。未对全部语言进行人工走查。
- Python 通用脚本 67 项，66 通过、1 个未跟踪的历史截图工具模块跳过。iPhone 单测有 4 条 SwiftUI 状态访问、5 条音频会话主线程警告，Watch 单测、iPad 专项和多人计分检查没有运行时警告。
- iPhone 18 Pro 七项 UI 最终 7/7。掼蛋过 A、九球横屏弹窗、车轮战、三人黑八首球与花色扣分取消、UNO 自定义目标分均首轮通过。乒乓球首次提示用例初次停在上次记住的双打站位页，原测试仍假设单打和单页提示。按当前交互明确选择单双打、翻至最后一页、检查重启不再展示、菜单重看及双打先确认发球顺序，复验通过。
- 归档后只有上述 UI 测试文件更新，补丁在 [usage-hint-ui-test.diff](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-19-3.6-100-preflight/usage-hint-ui-test.diff>)。测试修订后的 Git tree 为 `5022dfdc11935035a29a6c8eb92ce537b3d5cd75`，多人计分 [再次 3/3 通过](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T144056556470Z-multi-score-release/MultiScore.xcresult>)，0 失败、0 跳过、0 预期失败。
- [Release 归档](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-19-3.6-100-preflight/jifen-3.6-100.xcarchive>) 成功。逐项核验包标识、伴侣绑定、iPhone/iPad/Watch 设备族、3.6（100）及两端 47 套 Localizable 文案。归档使用开发签名，签名完整性检查通过。本机缺少分发证书，100 未导出分发包、未上传。按用户后续选择改用独立的 99 进行 TestFlight 验证。
- 编译仍有并发隔离、异步上下文锁、旧接口及未使用变量警告。此前清单中的实际外屏、声音震动、实体 Watch、支付、全量跨平台异常路径没有在本轮完成专项签收。

## 九球按钮真机复验

iPhone SE 第二代，iOS 27.2.1，3.6（100）Debug。实际计分板由 NineBallChaseScoreboardView 调用 NineBallPenaltyPanelView 和 NineBallShotPanelView，未找到旧 NineBallShotBoardView 的实例化入口。犯规及结束本场两侧按钮显式使用 15 pt 半粗体，保留单局结算原有样式。保留颜色、禁用态、布局、两按钮二次确认。

[原始真机结果](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T141658558603Z-ios36-release-preflight/se2.xcresult>) 2/2 通过，0 失败、跳过或运行时警告。两人横屏出界、选 9 号、切换本局结算和明细，三人竖屏确认黄金九、取消结束本场再下一局均通过。四张真机截图中左右按钮字重一致，长文案完整，确认按钮保持白字。此处复核的是简体中文、默认字号，未逐种语言或动态字号验收。旧 SE 模拟器的逐杆试用已耗尽，未能开赛，该批次没有计作通过。

[确认罚分](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T141658558603Z-ios36-release-preflight/screenshots/nine-02-multi.png>) · [罚分后结束本局](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T141658558603Z-ios36-release-preflight/screenshots/nine-03-gold.png>) · [单局结算](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T141658558603Z-ios36-release-preflight/screenshots/nine-portrait-confirm.png>) · [结束本场](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T141658558603Z-ios36-release-preflight/screenshots/nine-portrait-finish.png>)

[原始验证批次](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T141658558603Z-ios36-release-preflight>) 含本机结果、兼容性复现和选图。原始证据按项目保留策略到期清理。正式归档和源码补丁单独保管。

## 追加复验 · UNO 结算标题

2026-12-19，iOS 3.6（100）本地 Debug。此修复晚于上面的 100 归档及已上传的 TestFlight 99。**没有重新归档或上传 100**。基线 `8ab4ed928070f8cbed912a8a2ad5de244bb676db` 加工作区补丁，[1,498 个输入的清单](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T152349832899Z-ios36-build100-se-uno-room-title/inputs.sha256>) SHA-256 为 `dce82e9757e36a606aaaf502e79b285f5fa00103491edef6261ab37a19fc68de`。与 99 的输入清单比较，仅构建号、`CoScoringRoomViews.swift`、`MultiScoreboardView.swift` 不同。

- 华为 nova 9 房主，iPhone SE 第二代（iOS 27.2.1）以「一起计分」身份加入。双人 UNO，目标 300，简体中文、横屏、默认字号。SE 恢复房间后点玩家，结算面板出现期间移除上层房间控件，关闭后恢复。标题、分值及底部按钮完整。
- 初版只隐藏浮层，辅助功能树仍能查到入口。最终版在弹窗期间移除浮层，原位置点击不打开房间面板，关闭后同一位置正常打开面板。9 处[控件检查](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T152349832899Z-ios36-build100-se-uno-room-title/controls.jsonl>)全部通过。20 分取消后双端均为 0∶0，20 加 50 确认后双端均为 0∶70，点遮罩关闭不改分。
- [真机测试](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T152349832899Z-ios36-build100-se-uno-room-title/phone-verify2.xcresult>) 23 项协同协议测试及 1 个操作驱动通过，截图和控件另行验收。已结束本轮测试房间，SE 恢复测试前 99 调试包。未覆盖其他设备尺寸、语言、大字号或完整 VoiceOver 朗读。Android 终局重进问题未在本次修复范围内。
- 最终源码在 iPhone 18 Pro 模拟器执行 `python3 scripts/verify_multi_score_release.py --simulator 67D38089-73B4-499E-9893-76396EAB2AFF` 并复用 DerivedData，首触、翻页、双击退出 [3/3 通过](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T153204592210Z-multi-score-release/MultiScore.xcresult>)，0 失败、跳过或预期失败。

[修复前](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T152349832899Z-ios36-build100-se-uno-room-title/screenshots/00-before-99.png>) · [修复后](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T152349832899Z-ios36-build100-se-uno-room-title/screenshots/01-open-100.png>) · [录入 70 分](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T152349832899Z-ios36-build100-se-uno-room-title/screenshots/02-points-100.png>) · [取消](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T152349832899Z-ios36-build100-se-uno-room-title/screenshots/03-cancel-100.png>) · [确认后](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T152349832899Z-ios36-build100-se-uno-room-title/screenshots/04-confirm-100.png>) · [房主同步](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T152349832899Z-ios36-build100-se-uno-room-title/screenshots/05-host.png>)。真机截图及原始结果按项目策略到期清理。

## 12 月 20 日补验 · 会员促销

3.6（100）本地，基线 `8ab4ed928070f8cbed912a8a2ad5de244bb676db` 加工作区改动，输入清单 SHA-256 为 `9c006b5162a1782e75110bb64bf591e2f51c53943ddd07751a8cc510839c3f24`。iPhone 18 Pro 模拟器 iOS 27.2 的会员与账号回归 65/65、多人计分门禁 3/3，均无失败或跳过。[排期、客户端修复、证据与未覆盖项](ios-3.6-new-year-pricing-2026-12-19.md)。App Store Connect 已保存中国大陆终身 ¥20 的临时排期。100 未重新归档或上传，99 不含本轮客户端修复。测试原始证据会按保留规则过期。

## 12 月 20 日补验 · 跨年自动弹窗

3.6（100）本地基线 `3cc6bac956c601007d6e4d35f29ec1ea8e10bec7` 加工作区变更，1,280 项输入清单 SHA-256 为 `5ab37ee288de0e1bf4d13453a7dfdbbd4db075d90d625b997b61c9ad02077d75`。iPhone 18 Pro 模拟器 iOS 27.2 会员与账号测试 67/67、多人计分门禁 3/3，均无失败或跳过。iPhone SE 二代 iOS 27.2.1 独立预览包的首页弹窗、关闭后横幅、重开和模拟开通通过。[真机截图与测试范围](ios-3.6-new-year-pricing-2026-12-19.md#12-月-20-日补验--跨年底部弹窗)。证据会过期。未真实付款，未上传构建。

## 12 月 20 日补验 · 全球跨年活动

- [x] 3.6（100）基于 `540e7191226cdeb879b06e944a62e67826002bfb` 加本地工作区修改，1,277 项输入清单 SHA-256 为 `a9ccdcbf253e4891f035de694af648a034c00886a75119b3582786548b0a58e8`。iPhone 18 Pro 模拟器的多人计分 3/3、会员及账号 69/69 通过，无失败或跳过。前后输入相同。[正式排期、15 区 StoreKit 测试、截图与验证范围](ios-3.6-new-year-global-2026-12-20.md)。原始测试证据按保留规则过期。
- [ ] 正式调价已排期，客户端未上传。生效和恢复当天核对线上报价与系统支付页。后续上传或提审前按实际候选版本重新验收。
