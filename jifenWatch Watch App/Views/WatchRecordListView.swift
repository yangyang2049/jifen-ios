import SwiftUI

struct WatchRecordListView: View {
    @State private var records: [WatchScoreboardRecordSummary] = []
    @State private var loading = true
    @State private var showClearConfirm = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if loading {
                    Text(NSLocalizedString("loading", comment: "Loading"))
                        .font(.system(size: 14))
                        .foregroundColor(WatchTheme.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 80)
                } else if records.isEmpty {
                    VStack(spacing: 10) {
                        WatchEmptyStateCourtIcon(size: 44)
                        Text(NSLocalizedString("no_records", comment: "No Records"))
                            .font(.system(size: 14))
                            .foregroundColor(WatchTheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, minHeight: 112)
                } else {
                    // 最多 500 条：必须懒加载，VStack 会一次性构建全部行。
                    LazyVStack(spacing: 8) {
                        ForEach(records) { record in
                            NavigationLink(value: WatchNavigationRoute.recordDetail(record.id)) {
                                recordRow(record)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !loading && !records.isEmpty {
                    clearAllButton
                        .padding(.top, 16)
                }
            }
            .padding(.horizontal, WatchLayout.pageHorizontalPadding)
            .padding(.bottom, 12)
        }
        .navigationTitle(NSLocalizedString("records", comment: "Records"))
        .navigationBarTitleDisplayMode(.inline)
        .background(WatchTheme.background)
        .onAppear {
            loadRecords()
        }
        .confirmationDialog(NSLocalizedString("clear_all_records", comment: "Clear all records"), isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button(NSLocalizedString("clear_all_records", comment: "Clear all records"), role: .destructive) {
                clearAllRecords()
            }
            Button(NSLocalizedString("cancel", comment: "Cancel"), role: .cancel) { }
        } message: {
            Text(NSLocalizedString("clear_all_records_message", comment: "Clear all records confirmation"))
        }
    }

    private var clearAllButton: some View {
        Button {
            showClearConfirm = true
        } label: {
            Text(NSLocalizedString("clear_all_records", comment: "Clear all records"))
                .font(.system(size: 14))
                .foregroundColor(WatchTheme.dangerRed)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(WatchTheme.dangerRed, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .frame(height: 40)
    }

    private func clearAllRecords() {
        guard WatchRecordManager.shared.clearAllRecords() else { return }
        loadRecords()
    }

    private func loadRecords() {
        // Keep rendered rows mounted while the index refreshes.
        WatchRecordManager.shared.loadSummaries { summaries in
            records = summaries.sorted { $0.timestamp > $1.timestamp }
            loading = false
        }
    }

    /// 圆角胶囊行：与其他主 Tab 统一为 52pt 高，圆角 30、背景 #222222。
    private func recordRow(_ record: WatchScoreboardRecordSummary) -> some View {
        let iconSize = WatchLayout.recordRowIconSize
        let rowSpacing = WatchLayout.recordRowSpacing
        let rowPadding = WatchLayout.recordRowHorizontalPadding
        return HStack(spacing: rowSpacing) {
            WatchCatalogIcon(gameType: record.gameType, size: iconSize)

            VStack(alignment: .leading, spacing: WatchLayout.recordRowLineSpacing) {
                Text(recordDisplayText(record))
                    .font(.system(size: WatchLayout.recordRowTitleFontSize, weight: .medium))
                    .foregroundColor(WatchTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .multilineTextAlignment(.leading)

                Text(formatRelativeTime(timestamp: record.timestamp))
                    .font(.system(size: WatchLayout.recordRowSubtitleFontSize))
                    .foregroundColor(WatchTheme.secondaryText)
                    .lineLimit(1)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 0)
        }
        .padding(.leading, rowPadding)
        .padding(.trailing, rowPadding)
        .frame(height: WatchMetrics.pillHeight)
        .frame(maxWidth: .infinity)
        .background(WatchTheme.listItemBackground)
        .clipShape(RoundedRectangle(cornerRadius: WatchMetrics.pillRadius, style: .continuous))
    }

    private func recordDisplayText(_ record: WatchScoreboardRecordSummary) -> String {
        record.listDisplayText
    }

    /// 行构建路径每行都会调用：formatter 复用单例，并将 .named / .numeric
    /// 拆成两个不可变实例，避免共享实例被 `.named` 污染后改变后续天的格式。
    private static let namedRelativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        formatter.dateTimeStyle = .named
        return formatter
    }()

    private static let numericRelativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        formatter.dateTimeStyle = .numeric
        return formatter
    }()

    private func formatRelativeTime(timestamp: TimeInterval) -> String {
        let date = Date(timeIntervalSince1970: timestamp)
        let secondsAgo = max(0, Int(Date().timeIntervalSince(date)))
        let minutes = secondsAgo / 60
        let hours = secondsAgo / 3_600
        let days = secondsAgo / 86_400
        if minutes == 0 {
            return Self.namedRelativeFormatter.localizedString(from: DateComponents(second: 0))
        } else if minutes < 60 {
            return Self.numericRelativeFormatter.localizedString(from: DateComponents(minute: -minutes))
        } else if hours < 24 {
            return Self.numericRelativeFormatter.localizedString(from: DateComponents(hour: -hours))
        } else if days < 7 {
            return Self.numericRelativeFormatter.localizedString(from: DateComponents(day: -days))
        }
        return date.formatted(.dateTime.month(.defaultDigits).day())
    }
}
