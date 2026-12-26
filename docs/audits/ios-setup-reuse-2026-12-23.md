# iOS 计分设置与组件复用检查 · 2026-12-23

检查基于 9f7af3a0e 的本地工作区，包含并行开发中的改动。全局检查使用 `python3 scripts/theme_tokens.py audit`，人工检查集中在斗牛、台球和脚本标出的部分页面。未逐屏做视觉验收。

## 本次已处理

- 斗牛参考安卓 `DouniuSetupDialog.kt` 的布局与模式切换。车轮战保留前三个输入框，在列表末尾添加第四人，第四行提供移除按钮。切换模式时保留名单、自定义分数，普通预设切回对应模式默认分。
- `DouniuSetupSection` 只管模式和球员。姓名使用 `InlineCommonNameTextField`，与黑八共用 `playerNamePicker`。追分还需要处理小组成员身份和重复选择过滤，因此保留原有选择逻辑。
- 斗牛目标分接入羽毛球单打的 `customNumberChipGrid`，复用数字键盘、选中态和滚动定位。顶部玩法与分值使用原生分段控件。移除底部摘要和多余标题。
- 斗牛日志、结果、确认、改名和规则五个面板共用 `douniuPanel`。保留各自宽度和日志面板的内边距。

## 仍可简化的地方

| 位置 | 观察与建议 |
|---|---|
| `Features/Display/PoolDoublesProjectionView.swift` 第 89、261、377 行附近 | 队色和当前选手高亮与 `PairDoublesPalette` 一致，八种球色与 `ThreePoolPalette.ballColor` 重复。可共用色值，保留投屏自己的字号和描边。已检查调用点，当前只传入有效球号或其负值。 |
| `Features/Home/Components/SportsSetupSettingsSection.swift` 的 `shouldShowSettings` 和 `buildSettingsSection` | 新增一个项目要分别维护可见列表和内容分支。可合并为一次按项目分派，回归无设置项目的纵向留白。 |
| `Features/Home/Components/NineBallSetupDialogView.swift` 第 221 行附近 | 顶部玩法仍是自绘按钮。若统一原生分段控件，要保留各玩法人数记忆、动态选项和辅助功能标识。 |
| `Features/Membership/LifetimeMemberViews.swift` | 检出 26 处直接写入的间距。先迁移与 Theme 刻度相同的值，保留 18、20 等需独立确认的间距。 |
| `Features/Scoreboard/Sports/Football/FootballShootingTrainingScoreboardView.swift` 第 596、615 行附近 | 两处半透明黑色背景用于球场上方的内容。需对照球场背景确认可读性，再决定是否共用遮罩。 |

## 主题检查

本轮第一次扫描到复查，直接写入的 padding 从 816 处降至 794 处。十六进制色值 496 处，固定遮罩 14 处。复查仍有 42 项文件与指标组合超过仓库基线。未重写基线。该脚本也统计球色和光学校正间距，数量不能直接当作视觉缺陷数。间距判定沿用 [现有刻度说明](theme-offscale-padding-2026-12-20.md)。
