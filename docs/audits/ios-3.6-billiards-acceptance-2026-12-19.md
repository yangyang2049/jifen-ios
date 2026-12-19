# iOS 3.6 台球专项验收 · 2026-12-19

基于 `8ab4ed92` 和 12 月 19 日工作区增量。真机为 iPhone SE（第 2 代）。本轮未发布、未卸载应用。原始截图、录像、测试包与日志在仓库外，按项目保留策略到期清理。

## 九球民间追分

| 核对项 | 实测结果 |
| --- | --- |
| 目标球跳出台面 | 真机打进 1 后，面板列出 2 至 9。空选有提示且无法确认。选 2、3 后加选 9，自动切换黑金。取消 9 恢复原原因，取消 2 后只保留 3。 |
| 归属与顺序 | 玩家一只打飞 3，归属标记在玩家一，玩家二得 1 分，下一杆仍先碰 2。规则测试另覆盖 2、3 同时移除后先碰 4。 |
| 罚分后继续 | 玩家二选 2、4、9 并关闭结束本局。2、4 移除，9 号复位，下一杆玩家一先碰 5。 |
| 罚分后结束 | 第 1 局玩家一黑金，单局 −1 / +1。第 2 局玩家二开球选 2、3、9，自动切换黑金九，最终 +3 / −3。明细核对球号归属、罚分去向、下一杆和「黑金 · 本局结束」。单元测试覆盖下局未实际开打时不显示虚构的下局开球人。 |
| 三人竖屏操作 | 通过菜单从横屏切至竖屏，未选、已选、含白球及局末的操作行和返回、菜单位置固定。SE 真机截图测得底栏均为 266 pt。开球进 9 并确认，结果 +8 / −4 / −4，进入第 2 局后球位复原。iPhone 17 Pro 模拟器复验底部安全区通过。 |
| 自定义规则 | 九球专项 45/45。覆盖 2、3、4 人、黑金九跟随黄金 9 给其他各家、黑金跟随普胜给下家、固定金额、不同收款方、关闭特殊规则和 9 号复位。当前工作区 JifenCore 47 套件共 499/499 通过。 |

首轮真机构建期间其他改动引入新字段，重建后消除编译错误。首次大屏测试无法定位确认键，给弹窗声明独立的辅助功能容器后，真机和模拟器均可确认并进入下一局。iPhone 18 Pro 模拟器后续触发试用次数限制，改用 17 Pro 模拟器完成复验，没有更改会员状态。

证据见[台球图册](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T133015666502Z-ios36-nine-offtable-device/index.html>)、[两人逐杆录像](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T133015666502Z-ios36-nine-offtable-device/penalty.mp4>)、[三人竖屏录像](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T133015666502Z-ios36-nine-offtable-device/se3.mp4>)、[真机测试](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T133015666502Z-ios36-nine-offtable-device/se4.log>)、[九球规则](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T133015666502Z-ios36-nine-offtable-device/nine-rules-final.log>)和[全量核心测试](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T133015666502Z-ios36-nine-offtable-device/core-final.log>)。

17 Pro 模拟器另行复测此前失败的[三人 6 球白球改罚分](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T133015666502Z-ios36-nine-offtable-device/pro5.log>)。打开改罚分后取消，比分仍为 0 / 0 / 0，白球保持已选。再次打开改为 2 分并确认，结果 −2 / +2 / 0，玩家二持杆。

## 计分面板配色

SE 真机 5/5 通过。三人特色用分组五球验证首球定组，用花色计分验证扣分选择和取消。车轮战验证局末、确认轮换上场、查记录并返回。斯诺克在浅、深色外观各打出 147 分，均可从局间确认直接结束比赛。早期脚本在分组五球中查找花色玩法的扣分弹窗，已分开两种玩法复验。

对原尺寸 PNG 取色。九球横竖屏、局末、三人特色和斯诺克常驻底栏均为 `#181818`。九球、三人特色、车轮战和斯诺克弹窗为 `#2C2C2E`，卡片和普通选项为 `#3A3A3C`。三人特色的扣分分段保留嵌套底色。斯诺克结束按钮沿用原有警示色的深色外观版本，避免浅色模式下深红文字与固定深灰底对比不足。

查看[实机面板测试](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T133015666502Z-ios36-nine-offtable-device/se5.log>)、[模拟器六项测试](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T133015666502Z-ios36-nine-offtable-device/pro4.log>)与[原图取色和底栏高度](</Users/yangyang/Library/Developer/jifen-ios-test-artifacts/runs/20261219T133015666502Z-ios36-nine-offtable-device/pixel-check.txt>)。

## 验收范围

真机九球覆盖两人判罚和三人竖屏。四人及自定义金额、收款人组合由规则测试覆盖，未做全部配置的真机逐项操作。没有改动赛事规则、开赛设置或会员流程。未发现独立的台球双打常驻工具栏。旧版 `NineBallShotBoardView` 没有查到当前入口，颜色随源码统一，未单独进入该界面。
