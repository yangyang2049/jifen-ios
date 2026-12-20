import LinkCore
import SwiftUI

struct WatchLinkSettingsView: View {
    @Environment(PhoneWatchLinkService.self) private var watchLinkService
    @State private var isRefreshing = false
    @State private var selectedUsageTab: WatchLinkUsageTab = .liveScoring

    private enum WatchLinkUsageTab: String, CaseIterable, Identifiable {
        case liveScoring
        case commonNames
        case watchRecords

        var id: String { rawValue }

        var title: String {
            switch self {
            case .liveScoring:
                return NSLocalizedString("watch_sync_usage_tab_live_scoring", value: "双端计分", comment: "")
            case .commonNames:
                return NSLocalizedString("watch_sync_usage_tab_common_names", value: "常用名称", comment: "")
            case .watchRecords:
                return NSLocalizedString("watch_sync_usage_tab_watch_records", value: "手表记录", comment: "")
            }
        }

        var steps: [String] {
            switch self {
            case .liveScoring:
                return [
                    NSLocalizedString("watch_sync_usage_step_1", value: "在手机选择支持的计分项目，例如投篮训练。", comment: ""),
                    NSLocalizedString("watch_sync_shared_usage_step_2", value: "Send the match to your watch. Once accepted, you can score on either device.", comment: ""),
                    NSLocalizedString("watch_sync_shared_usage_step_3", value: "Scores update on both devices. The phone saves the record when you finish.", comment: "")
                ]
            case .commonNames:
                return [
                    NSLocalizedString("watch_sync_common_names_step_1", value: "在手机维护常用名称。", comment: ""),
                    NSLocalizedString("watch_sync_common_names_step_2", value: "手机自动同步到手表，无需手动操作。", comment: ""),
                    NSLocalizedString("watch_sync_common_names_step_3", value: "手表开局时可直接选用已同步名称。", comment: "")
                ]
            case .watchRecords:
                return [
                    NSLocalizedString("watch_sync_watch_records_step_1", value: "开启手表的自动同步记录后，比赛和投篮训练结束时，记录会自动回传到手机。", comment: ""),
                    NSLocalizedString("watch_sync_watch_records_step_2", value: "手机记录页可查看，并标示来自手表。", comment: ""),
                    NSLocalizedString("watch_sync_watch_records_step_3", value: "手机与手表保持配对即可，无需手动同步。", comment: "")
                ]
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                heroCard
                usageCard
            }
            .frame(maxWidth: Theme.meTabContentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.pageHorizontalInset)
            .padding(.vertical, Theme.lg)
        }
        .background(Theme.backgroundColor)
        .navigationTitle(NSLocalizedString("watch_link_title", value: "手表联动", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .appAnalyticsScreen(.watchLinkPage)
        // 进页即刷新，避免首屏展示上一次会话残留的陈旧状态（对齐鸿蒙 WatchSyncPage）。
        .onAppear {
            watchLinkService.refreshConnectivity()
        }
    }

    // MARK: - Hero

    private var heroCard: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Theme.primary)
                    .frame(width: 116, height: 116)
                Image(systemName: "applewatch")
                    .font(.system(size: 48, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(height: 132)

            Text(NSLocalizedString("watch_sync_hero_title", value: "手表联动", comment: ""))
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Theme.textPrimary)

            Text(NSLocalizedString(
                "watch_sync_hero_description",
                value: "手机与手表同步计分、同步常用名称，手表上的比赛和投篮训练结束后自动回传记录。",
                comment: ""
            ))
            .font(.system(size: 13))
            .foregroundStyle(Theme.textSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)

            Divider().overlay(Theme.divider)

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(NSLocalizedString("watch_sync_device_apple_watch", value: "Apple Watch", comment: ""))
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if let installStatusText {
                        Text(installStatusText)
                            .font(.system(size: 13))
                            .foregroundStyle(installStatusColor)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(connectionStatusText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(connectionStatusColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.controlBackground)
                    .clipShape(Capsule())
            }

            Button {
                refreshConnection()
            } label: {
                HStack(spacing: 8) {
                    if isRefreshing {
                        ProgressView()
                    }
                    Text(NSLocalizedString("watch_sync_action_refresh", value: "刷新连接", comment: ""))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(Theme.controlBackground)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isRefreshing)

            if let troubleshootingText {
                Text(troubleshootingText)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 2)
                    .accessibilityIdentifier("watch_sync_troubleshooting")
            }
        }
        .padding(Theme.md)
        .frame(maxWidth: .infinity)
        .background(Theme.appCardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Usage

    private var usageCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(NSLocalizedString("watch_sync_usage_title", value: "使用说明", comment: ""))
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Theme.textPrimary)

            Text(NSLocalizedString(
                "watch_sync_usage_prerequisite",
                value: "使用前请确认手机和手表均已安装全能计分器，并保持配对连接。",
                comment: ""
            ))
            .font(.system(size: 13))
            .foregroundStyle(Theme.textSecondary)

            usageTabs

            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(selectedUsageTab.steps.enumerated()), id: \.offset) { index, step in
                    usageStepRow(index: index + 1, text: step)
                }
            }
        }
        .padding(Theme.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.appCardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var usageTabs: some View {
        HStack(spacing: 4) {
            ForEach(WatchLinkUsageTab.allCases) { tab in
                Button {
                    selectedUsageTab = tab
                } label: {
                    Text(tab.title)
                        .font(.system(size: 13, weight: selectedUsageTab == tab ? .medium : .regular))
                        .foregroundStyle(selectedUsageTab == tab ? Theme.textOnPrimary : Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background(selectedUsageTab == tab ? Theme.primary : Color.clear)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(Theme.xs)
        .background(Theme.controlBackground)
        .clipShape(Capsule())
    }

    private func usageStepRow(index: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(index)")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.accentForeground)
                .frame(width: 22, height: 22)
                .background(Theme.controlBackground)
                .clipShape(Circle())
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Helpers

    /// 联动不可用时给出下一步该做什么（对齐鸿蒙 WatchSyncPage 的失败帮助弹层）。
    /// 文案复用已有键，不新增未翻译词条。
    private var troubleshootingText: String? {
        let status = watchLinkService.connectivityStatus
        guard status.isActivated else { return nil }
        if !status.isPaired {
            return NSLocalizedString(
                "watch_sync_usage_prerequisite",
                value: "使用前请确认手机和手表均已安装全能计分器，并保持配对连接。",
                comment: ""
            )
        }
        if !status.isWatchAppInstalled {
            return NSLocalizedString(
                "watch_sync_usage_prerequisite",
                value: "使用前请确认手机和手表均已安装全能计分器，并保持配对连接。",
                comment: ""
            )
        }
        if !status.isReachable {
            return NSLocalizedString(
                "linked_score_watch_not_foreground_message",
                value: "请先在 Apple Watch 上打开「全能计分器」，保持应用在前台，然后再试一次。",
                comment: ""
            )
        }
        return nil
    }

    private var installStatusText: String? {
        let status = watchLinkService.connectivityStatus
        guard status.isActivated else { return nil }
        if !status.isPaired {
            return NSLocalizedString("watch_sync_install_not_paired", value: "尚未配对 Apple Watch", comment: "")
        }
        if !status.isWatchAppInstalled {
            return NSLocalizedString("watch_sync_install_missing", value: "手表未安装全能计分器", comment: "")
        }
        if status.isReachable {
            return NSLocalizedString("watch_sync_install_ready", value: "手表应用已安装且可达", comment: "")
        }
        return NSLocalizedString("watch_sync_install_not_reachable", value: "手表应用已安装，当前不可达", comment: "")
    }

    private var installStatusColor: Color {
        let status = watchLinkService.connectivityStatus
        if status.isPaired && status.isWatchAppInstalled && status.isReachable {
            return Theme.primary
        }
        if status.isPaired && status.isWatchAppInstalled {
            return Theme.warningText
        }
        return Theme.textSecondary
    }

    private var connectionStatusText: String {
        let status = watchLinkService.connectivityStatus
        if status.canStartInteractiveSession {
            return NSLocalizedString("watch_sync_status_ready", value: "可同步", comment: "")
        }
        if status.isPaired && status.isWatchAppInstalled {
            return NSLocalizedString("watch_sync_status_wait_reply", value: "等待手表在线", comment: "")
        }
        if !status.isActivated || !status.isPaired {
            return NSLocalizedString("watch_sync_status_no_connection", value: "未连接", comment: "")
        }
        return NSLocalizedString("watch_sync_status_app_not_installed", value: "未安装应用", comment: "")
    }

    private var connectionStatusColor: Color {
        let status = watchLinkService.connectivityStatus
        if status.canStartInteractiveSession {
            return Theme.primary
        }
        if status.isPaired && status.isWatchAppInstalled {
            return Theme.warningText
        }
        return Theme.textSecondary
    }

    private func refreshConnection() {
        isRefreshing = true
        watchLinkService.refreshConnectivity()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            isRefreshing = false
        }
    }
}
