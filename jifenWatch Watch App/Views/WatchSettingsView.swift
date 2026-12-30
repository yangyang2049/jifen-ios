import SwiftUI

struct WatchSettingsView: View {
    @Environment(\.locale) private var locale
    @AppStorage("watch_vibration_enabled") private var vibrationEnabled: Bool = true
    @AppStorage("watch_sound_enabled") private var soundEnabled: Bool = true
    @AppStorage("watch_set_break_enabled") private var setBreakEnabled: Bool = true
    @AppStorage(WatchPreferences.scoreboardKeepScreenOnKey) private var scoreboardKeepScreenOn: Bool = true
    @AppStorage("watch_record_auto_sync_enabled") private var recordAutoSyncEnabled: Bool = true
    @State private var scoreboardLayout: String = "horizontal"
    @State private var showUsageAlert: Bool = false

    /// 从 Info.plist 读取 `CFBundleShortVersionString`（手表 target 由
    /// `MARKETING_VERSION` 注入，与手机端使用同一个版本号）。此前这里硬编码
    /// "v2.0.0"，发版后与实际包版本脱节，排障与客服核对会失真。
    /// 前缀口径与手机端 AboutUsView 保持一致：缺 "v" 时补上。
    /// 中文环境才显示微信群入口（对齐鸿蒙 WatchSettingsTab 的 isChineseLocale 门控）。
    private var isChineseLocale: Bool {
        WatchSupportLink.showsWeChatGroup(locale: locale)
    }

    private var appVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        guard !short.isEmpty else { return "" }
        return short.hasPrefix("v") ? short : "v" + short
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                navigationRow(
                    title: NSLocalizedString("watch_common_names_title", value: "常用名称", comment: ""),
                    destination: .commonNames
                )
                navigationRow(
                    title: NSLocalizedString("watch_phone_link_title", tableName: "WatchLinkSettings", value: "Phone Link", comment: ""),
                    destination: .phoneLink
                )
                settingRow(title: NSLocalizedString("vibration", comment: "Vibration"), isOn: $vibrationEnabled)
                settingRow(title: NSLocalizedString("sound", comment: "Sound"), isOn: $soundEnabled)
                settingRow(
                    title: NSLocalizedString(
                        "watch_scoreboard_keep_screen_on",
                        value: "计分时常亮",
                        comment: ""
                    ),
                    isOn: $scoreboardKeepScreenOn
                )
                settingRow(
                    title: NSLocalizedString("watch_rest_between_sets", value: "局间休息", comment: ""),
                    isOn: $setBreakEnabled
                )
                settingRow(
                    title: NSLocalizedString(
                        "watch_settings_auto_sync_records",
                        value: "自动同步记录",
                        comment: ""
                    ),
                    isOn: $recordAutoSyncEnabled
                )
                layoutRow()
                usageGuideRow()
                navigationRow(
                    title: NSLocalizedString("watch_feedback", value: "意见反馈", comment: ""),
                    destination: .feedback
                )
                navigationRow(
                    title: NSLocalizedString("watch_contact_us", value: "联系我们", comment: ""),
                    destination: .contact
                )
                // 对齐鸿蒙 WatchSettingsTab：中文环境才给微信群入口。
                if isChineseLocale {
                    navigationRow(
                        title: NSLocalizedString("watch_wechat_group_title", value: "用户微信群", comment: ""),
                        destination: .wechatGroup
                    )
                }
                navigationRow(
                    title: NSLocalizedString("watch_about_us", value: "关于我们", comment: ""),
                    destination: .about
                )

                Spacer(minLength: 16)

                VStack(spacing: 6) {
                    Text(appVersion)
                        .font(.system(size: 12))
                        .foregroundColor(WatchTheme.secondaryText)
                    Text(NSLocalizedString("company_name", comment: "Company name"))
                        .font(.system(size: 11))
                        .foregroundColor(WatchTheme.secondaryText.opacity(0.9))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .padding(.horizontal, WatchLayout.pageHorizontalPadding)
            .padding(.bottom, 12)
        }
        .background(WatchTheme.background)
        .navigationTitle(NSLocalizedString("setup", comment: "Settings"))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: vibrationEnabled) { _, newValue in
            WatchPreferences.shared.vibrationEnabled = newValue
        }
        .onChange(of: soundEnabled) { _, newValue in
            WatchPreferences.shared.soundEnabled = newValue
        }
        .onChange(of: setBreakEnabled) { _, newValue in
            WatchPreferences.shared.setBreakEnabled = newValue
        }
        .onChange(of: scoreboardKeepScreenOn) { _, newValue in
            WatchPreferences.shared.scoreboardKeepScreenOn = newValue
        }
        .onChange(of: recordAutoSyncEnabled) { _, newValue in
            WatchPreferences.shared.recordAutoSyncEnabled = newValue
        }
        .onAppear {
            scoreboardLayout = WatchPreferences.shared.scoreboardLayout
            setBreakEnabled = WatchPreferences.shared.setBreakEnabled
            scoreboardKeepScreenOn = WatchPreferences.shared.scoreboardKeepScreenOn
            recordAutoSyncEnabled = WatchPreferences.shared.recordAutoSyncEnabled
        }
        .onReceive(NotificationCenter.default.publisher(for: .watchScoreboardLayoutDidChange)) { _ in
            scoreboardLayout = WatchPreferences.shared.scoreboardLayout
        }
        .alert(NSLocalizedString("usage_guide", comment: "Usage Guide"), isPresented: $showUsageAlert) {
            Button(NSLocalizedString("got_it", comment: "Got it"), role: .cancel) { }
        } message: {
            Text(NSLocalizedString("usage_prompt_message", comment: "Usage prompt message"))
        }
    }

    private func navigationRow(
        title: String,
        destination: WatchNavigationRoute.SettingsDestination
    ) -> some View {
        NavigationLink(value: WatchNavigationRoute.settings(destination)) {
            HStack {
                Text(title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(WatchTheme.primaryText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WatchTheme.secondaryText)
            }
            .padding(.horizontal, WatchLayout.pillRowHorizontalPadding)
            .frame(height: WatchMetrics.pillHeight)
            .background(WatchTheme.listItemBackground)
            .clipShape(RoundedRectangle(cornerRadius: WatchMetrics.pillRadius, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func usageGuideRow() -> some View {
        Button {
            showUsageAlert = true
        } label: {
            HStack {
                Text(NSLocalizedString("usage_guide", comment: "Usage Guide"))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(WatchTheme.primaryText)
                Spacer()
                Image(systemName: "info.circle")
                    .font(.system(size: 16))
                    .foregroundColor(WatchTheme.secondaryText)
            }
            .padding(.horizontal, WatchLayout.pillRowHorizontalPadding)
            .frame(height: WatchMetrics.pillHeight)
            .background(WatchTheme.listItemBackground)
            .clipShape(RoundedRectangle(cornerRadius: WatchMetrics.pillRadius, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func layoutRow() -> some View {
        Button {
            let nextLayout = scoreboardLayout == "horizontal" ? "vertical" : "horizontal"
            WatchPreferences.shared.scoreboardLayout = nextLayout
            scoreboardLayout = WatchPreferences.shared.scoreboardLayout
        } label: {
            HStack {
                Text(NSLocalizedString("watch_settings_layout_title", comment: "Scoreboard layout"))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(WatchTheme.primaryText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Spacer()
                Text(scoreboardLayout == "horizontal"
                     ? NSLocalizedString("watch_layout_horizontal", comment: "Horizontal")
                     : NSLocalizedString("watch_layout_vertical", comment: "Vertical"))
                    .font(.system(size: 14))
                    .foregroundColor(WatchTheme.secondaryText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, WatchLayout.pillRowHorizontalPadding)
            .frame(height: WatchMetrics.pillHeight)
            .background(WatchTheme.listItemBackground)
            .clipShape(RoundedRectangle(cornerRadius: WatchMetrics.pillRadius, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func settingRow(title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(WatchTheme.primaryText)
                .lineLimit(2)
                .minimumScaleFactor(0.72)
                .layoutPriority(1)
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(WatchTheme.accent)
                .fixedSize()
        }
        .padding(.horizontal, WatchLayout.pillRowHorizontalPadding)
        .frame(height: WatchMetrics.pillHeight)
        .background(WatchTheme.listItemBackground)
        .clipShape(RoundedRectangle(cornerRadius: WatchMetrics.pillRadius, style: .continuous))
    }
}
