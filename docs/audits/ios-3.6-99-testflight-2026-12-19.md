# 全能计分器 iOS 3.6（99）TestFlight 检查清单

2026-12-19 · 目标为 iOS 内部试装。保留主工作区 3.6（100），本次仅使用独立的 99。未提审或发布到 App Store。

## 版本和验证

- [x] iPhone、iPad 和 Watch 的候选为 **3.6（99）**。基线 `8ab4ed928070f8cbed912a8a2ad5de244bb676db` 加 [工作区补丁](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-19-3.6-99-testflight/working.diff>)，独立 Git tree 为 `3c4bc86064b69e04329f255470656ed61a38cf0d`。[输入清单](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-19-3.6-99-testflight/build-inputs.sha256>) 的 SHA-256 为 `22b3e0ff07e3d77903878d41089dcd91961a156910a1e459801ef722dfbd0627`。
- [x] 与 100 的最终验证树 `5022dfdc11935035a29a6c8eb92ce537b3d5cd75` 比较，差异仅为主应用和 Watch 的四处构建号。包括九球弹窗字重和计分房间恢复修复。补丁包含本地尚未提交的业务更改和新增文件，单独检出基线不能复原本包。
- [x] 在 99 独立目录重跑 `python3 scripts/verify_multi_score_release.py --simulator 67D38089-73B4-499E-9893-76396EAB2AFF`，指定复用 DerivedData。iPhone 18 Pro 模拟器，iOS 27.2。多人计分首触、翻页、双击退出 **3/3 通过，0 失败、0 跳过、0 预期失败**。[原始结果](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T144827468140Z-multi-score-release/MultiScore.xcresult>)。第一次依赖解析失败，复用锁定的本地依赖后完整重跑。
- [x] iPhone SE 第三代模拟器 iOS 27.2 的 99 小屏九球专项 [2/2 通过](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T141658558603Z-ios36-release-preflight/compact99.xcresult>)，覆盖出界、特殊犯规和竖屏三人逐杆操作。
- 引擎、iPhone、Watch 全量单测和真机九球截图见 [100 检查报告](</Users/yangyang/Desktop/jifenqi/jifen-ios/docs/audits/ios-3.6-100-preflight-2026-12-19.md>)。这些结果基于对应的 100 源码，没有在 99 上重复全部套件。

## TestFlight 交付

- [x] [正式归档](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-19-3.6-99-testflight/jifen-3.6-99.xcarchive>) 已签名。验证手机及 Watch 的包标识、伴侣关系、设备族和 3.6（99）版本号。两端各 47 套 Localizable 文案与冻结源码一致。分发签名禁用调试，具有 TestFlight 权限，手机 APNs 为 production。见 [分发包核对](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-19-3.6-99-testflight/distribution-check.json>)。
- [x] 使用 App Store Connect API 密钥交付 `com.douhua.jifen.ios`，上传工具返回成功，分片连接重试后已完成。Apple 交付记录时间为北京时间 2026-12-19 23:00:25。[最终交付状态](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-19-3.6-99-testflight/upload-state.json>) 为 `COMPLETE`，0 错误、0 警告。上传文件 SHA-256 为 `87cf5fafd0bd728f4e0994c4dc60d76a89fccafbef116b1a4dfc726b742be33d`。见 [交付回执](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-19-3.6-99-testflight/receipt.json>)。
- [x] [TestFlight 3.6（99）](https://appstoreconnect.apple.com/apps/6759768784/testflight/ios/85cb7d9f-f74d-4cb7-9420-23f62238a96d) 已处理完成，状态为 `VALID`、`IN_BETA_TESTING`，未过期。经现有内部组的构建列表反查，1 个内部组已包含此构建。未更改测试人员或分组，未提交外部测试或 App Store 审核。见 [API 复核结果](</Users/yangyang/Library/Developer/jifen-ios-releases/2026-12-19-3.6-99-testflight/testflight-status.json>)。
- [ ] 用户通过 TestFlight 安装后的体验验收待完成。以下真机运行的是同源调试版，未用商店分发包覆盖设备。

## 反向协同计分真机复验

[双机对照截图](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T144830730632Z-ios36-99-nova-host-se2/evidence.html>) · [真机测试结果](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T144830730632Z-ios36-99-nova-host-se2/phone-2.xcresult>) · [修复相关文件校验](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T144830730632Z-ios36-99-nova-host-se2/verified.sha256>)

华为 nova 9（NAM-AL00），Huawei Release 3.6（360）为房主，base.apk SHA-256 为 `5106f2959f73b416d31b94192775a69dd60656a0d064fb3ee217f031e79174a6`。iPhone SE 第二代，iOS 27.2.1，Debug 3.6（99）加入，房主授权「一起计分」。两端 12 个相关文件与上轮修复的记录一致。系统时钟相差约四分钟，未调时。没有使用 Apple Watch。

在 99 的独立副本加入真机操作驱动，仅更改 UI 测试目标配置并新增驱动文件。验证构建输入与 99 的差异后，23 项协同协议测试通过，1 个 XCUITest 操作驱动执行成功。驱动只负责操作和截图，以下按实际画面判定。

| 项目 | 结果 | 双机观察 |
| --- | --- | --- |
| 篮球 FIBA | 通过 | 真实 0∶0、两端分别加到 5∶3，双端强退、冷启、继续房间均正确。协同端没有编辑按钮，符合约定。 |
| 房主立即强停 | 通过 | nova 9 加 2 后立即强停，房主待确认卡不显示旧分或时间。SE 已收到 7∶3。重连后均为 7∶3，未重复。 |
| 离线与重新同步 | 通过 | SE 加 2 后立即终止，首次已确认 7∶5。SE 停在离线卡，房主加到 7∶8。SE 保留 7∶5，重进同步至 7∶8，再冷启双方为 7∶8。 |
| 加入方立即强停 | 通过 | 首次提前终止时双方停留 7∶8，没有计作待确认覆盖。重新进入后 SE 加 1，在确认前终止。房主已收到 7∶9，SE 冷启隐藏旧分和时间，仍能继续。重进、再次冷启双方均为 7∶9。 |
| 四人民间追分 | 通过 | 切项目后归零。房主记玩家二小金，SE 记玩家三向玩家四罚 3。按座次为 −7、7、−3、3。恢复卡与重进一致。 |
| 掼蛋 | 通过 | 第一盘红方过 A，第二盘局中冷启均为 2∶4，胜盘保留 1∶0。保留未完成盘进度、不计胜盘后，两张终局卡及重进结果为 1∶0。 |
| UNO | 局中与终局卡通过，Android 重进失败 | 两人目标 300。玩家 1 赢首盘，玩家 2 第二盘得 70，双方恢复 0∶70。再加 230，SE 结束系列赛。双方即时结果及终局卡为 1∶1。重进后 SE 仍为 1∶1，nova 9 计分板显示第 3 局 0∶300。 |
| 结束房间 | 房间卡通过 | 仅结束本轮自建房间，SE 收到结束提示。冷启后双方计分房间均无残卡。Android 首页仍有与本轮四人追分相同的独立续赛条，未清除个人记录。 |

## 发布前未解决事项

1. **Android 房主的 UNO 终局重进**。双端冷启、仅房主冷启、回房间概览再点继续计分均复现。Android [终局重进](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T144830730632Z-ios36-99-nova-host-se2/uno-final-restored-android.png>)、[再次复现](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T144830730632Z-ios36-99-nova-host-se2/uno-host-retry-android.png>) 与 [SE 对照](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T144830730632Z-ios36-99-nova-host-se2/uno-final-restored-ios.png>)。房间概览仍为 1∶1。Android 本地源码 `MultiScoreScreen.kt` 的房间结果依赖 `showGameEndedDialog`，无结果时显示局内分和已完成局数加一。建议排查 `MultiScoreSessionViewModel.applyProjectScoreSnapshot` 终局恢复路径。尚未在该 APK 内定位根因，未改 Android。
2. **SE 横屏 UNO 结算标题部分遮挡**。[两次打开均可见](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T144830730632Z-ios36-99-nova-host-se2/uno-confirm-entry-ios.png>)。左上角房间状态按钮与标题重叠。选择赢家、录入、确认可用。涉及 `CoScoringRoomViews.swift` 的房间浮层和 `MultiScoreboardView.swift` 的结算面板。此次交接范围为真机测试，未修改此交互。
3. **Android 账号合并提示**。跨端映射检查仍缺 `ACCOUNT_MERGE_INVALID`，按用户要求只记录。未改 Android、未跳过断言。另需复核 Android 首页 [个人续赛条](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T144830730632Z-ios36-99-nova-host-se2/room-home-android.png>) 的保留是否符合预期。
4. 其他未覆盖范围包括真表、真实外屏、实际音效震动、支付及手工全语言走查。未合入头像和麻将分支。主工作区保留未提交改动。99 的内测通过状态只表示 Apple 已接受内测构建。

真机及模拟器原始证据位于独立受管批次，含未解决问题的批次保留至问题解除。原始结果和截图在解除保留后按项目策略到期清理，正式归档、回执与构建清单单独保存。
