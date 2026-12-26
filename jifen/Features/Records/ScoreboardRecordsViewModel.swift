import Foundation
import Observation
import OSLog
import PersistenceCore
import SwiftUI

@Observable
final class ScoreboardRecordsViewModel {
    static let shared = ScoreboardRecordsViewModel()

    typealias SummaryLoader = () -> [ScoreboardRecordSummary]
    typealias DraftLoader = () -> [ScoreboardRecordSummary]

    /// Finished rows: statistics and Home recent activity use only this list.
    var records: [ScoreboardRecordSummary] = []
    /// History list rows: finished records plus every live local draft.
    private(set) var listRecords: [ScoreboardRecordSummary] = []
    private(set) var groupedRecords: [ScoreboardRecordGroup] = []
    private(set) var isLoading: Bool = false
    private(set) var hasLoaded: Bool = false

    private static let startupLog = OSLog(
        subsystem: "com.douhua.jifen.ios",
        category: "Startup"
    )
    private let summaryLoader: SummaryLoader
    private let draftLoader: DraftLoader
    private let notificationCenter: NotificationCenter
    private var recordsChangedObserver: NSObjectProtocol?
    private var resumeChangedObserver: NSObjectProtocol?
    private var lastRefreshTime: TimeInterval = 0
    private let refreshDebounceTime: TimeInterval = 1.0 // 1秒防抖
    private var refreshAfterCurrentLoad = false

    /// The default loader reads the one lightweight summary index; it never
    /// opens, decodes or stats individual record files.
    init(
        summaryLoader: @escaping SummaryLoader = {
            ScoreboardRecordManager.shared.getAllRecordSummaries()
        },
        draftLoader: @escaping DraftLoader = {
            ResumeDraftRecordLoader.summaries()
        },
        notificationCenter: NotificationCenter = .default
    ) {
        self.summaryLoader = summaryLoader
        self.draftLoader = draftLoader
        self.notificationCenter = notificationCenter
        recordsChangedObserver = notificationCenter.addObserver(
            forName: .scoreboardRecordsDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshRecordsImmediately()
            }
        }
        resumeChangedObserver = notificationCenter.addObserver(
            forName: ResumeSessionRepository.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshRecordsImmediately()
            }
        }
    }

    deinit {
        if let recordsChangedObserver {
            notificationCenter.removeObserver(recordsChangedObserver)
        }
        if let resumeChangedObserver {
            notificationCenter.removeObserver(resumeChangedObserver)
        }
    }

    // MARK: - Refresh Records

    /// Loads the shared record summary exactly once for startup consumers.
    /// Explicit mutations continue to use the refresh methods below.
    func ensureLoaded() {
        guard !hasLoaded, !isLoading else { return }
        requestLoad()
    }

    /// Read just the finished index if a poster opens before history is ready.
    func finishedSummariesForPoster() async -> [ScoreboardRecordSummary] {
        if hasLoaded && !isLoading { return records }
        let loader = summaryLoader
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: loader())
            }
        }
    }

    func refreshRecords() {
        let now = Date().timeIntervalSince1970

        // 防抖：如果距离上次刷新小于1秒，则跳过
        if now - lastRefreshTime < refreshDebounceTime {
            return
        }

        lastRefreshTime = now
        requestLoad()
    }

    func refreshRecordsImmediately() {
        requestLoad()
    }

    private func requestLoad() {
        guard !isLoading else {
            refreshAfterCurrentLoad = true
            return
        }
        isLoading = true
        let loader = summaryLoader
        let loadDrafts = draftLoader
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            os_signpost(
                .begin,
                log: Self.startupLog,
                name: "ScoreboardRecordSummaryLoad"
            )
            let summaries = loader()
            let drafts = loadDrafts()
            let listSummaries = ScoreboardDraftList.merge(
                finished: summaries,
                drafts: drafts
            )
            let grouped = Self.groupRecordsByDate(summaries)
            os_signpost(
                .end,
                log: Self.startupLog,
                name: "ScoreboardRecordSummaryLoad",
                "count=%{public}d",
                summaries.count
            )
            DispatchQueue.main.async {
                if self.refreshAfterCurrentLoad {
                    self.refreshAfterCurrentLoad = false
                    self.isLoading = false
                    self.requestLoad()
                    return
                }
                self.records = summaries
                self.listRecords = listSummaries
                self.groupedRecords = grouped
                self.isLoading = false
                self.hasLoaded = true
            }
        }
    }

    // MARK: - Delete Record

    func deleteRecord(_ id: String) -> Bool {
        let success = ScoreboardRecordManager.shared.deleteRecord(id)
        if success {
            refreshRecordsImmediately()
        }
        return success
    }
    
    // MARK: - Group Records
    
    private static func groupRecordsByDate(
        _ records: [ScoreboardRecordSummary]
    ) -> [ScoreboardRecordGroup] {
        var groups: [String: [ScoreboardRecordSummary]] = [:]
        
        for record in records {
            groups[record.date, default: []].append(record)
        }
        
        var result: [ScoreboardRecordGroup] = []
        let sortedDates = groups.keys.sorted(by: >) // Newest first
        
        for date in sortedDates {
            guard let recordsForDate = groups[date]?.sorted(by: { $0.timestamp > $1.timestamp }) else {
                continue // Skip if somehow the group doesn't exist
            }
            let displayDate = formatDisplayDate(date)
            result.append(ScoreboardRecordGroup(
                id: date,
                date: date,
                displayDate: displayDate,
                records: recordsForDate
            ))
        }
        
        return result
    }
}
