import Charts
import CoreImage.CIFilterBuiltins
import RecordCore
import ScoreCore
import SwiftUI

struct ScoreboardRecordDetailPage: View {
    let recordId: String
    private let cloudRecord: PersonalRecordEnvelope?
    private let decodedCloudRecord: ScoreboardRecord?

    init(recordId: String) {
        self.recordId = recordId
        cloudRecord = nil; decodedCloudRecord = nil
    }

    init(cloudRecord: PersonalRecordEnvelope, decodedRecord: ScoreboardRecord) {
        recordId = cloudRecord.recordKey
        self.cloudRecord = cloudRecord; decodedCloudRecord = decodedRecord
        _record = State(initialValue: decodedRecord)
    }
    @Environment(\.dismiss) private var dismiss
    @State private var recordIdentity = ParticipantIdentityStore.shared
    @State private var privateRecords = PersonalRecordsCloudSync.shared

    private var canAccessRecord: Bool {
        if let cloudRecord {
            return PersonalRecordAccessPolicy.allowsCloudRecord(cloudRecord, identity: recordIdentity, cloud: privateRecords)
        }
        return PersonalRecordAccessPolicy.allowsNativeRecord(recordId, identity: recordIdentity, cloud: privateRecords)
    }

    private enum DetailMode: String, CaseIterable {
        case recap
        case timeline
    }

    private struct LaunchRequest: Identifiable, Hashable {
        let id = UUID()
        let gameType: GameType
        let setup: SportsSetupResult?
        var resumeSessionId: String? = nil
        var exactScoreCoreGameType: ScoreCore.GameType? = nil
    }

    /// 「再来一场」Setup 请求：与首页/计分 Tab 一致，用居中 Setup Dialog 呈现。
    private struct ReplaySetupRequest: Identifiable {
        let id = UUID()
        let record: ScoreboardRecord
    }

    @State private var record: ScoreboardRecord?
    @State private var draftSessionId: UUID?
    @State private var roundLedger: MultiScoreLedger?
    @State private var isReadOnlyDraft = false
    @State private var mode: DetailMode = .recap
    @State private var showingDeleteConfirm = false
    @State private var showingMatchEndDialog = false
    @State private var replaySetupRequest: ReplaySetupRequest?
    @State private var launchRequest: LaunchRequest?
    @State private var explanation: String?
    @StateObject private var shareController = RecordShareController()
    @State private var shareErrorMessage: String?
    @State private var shareAnchorRect: CGRect = .zero
    @State private var shareImpression = RecordShareImpression()
    @State private var didTrackRecordView = false
    @State private var selectedTrendTabID: String?
    @State private var selectedDetailSectionID: String?
    @State private var noteSheetMode: RecordNoteSheetMode = .none
    @State private var recordNoteToast: String?
    @State private var showingScoreCorrection = false
    @State private var showingPlaySegments = false
    @State private var correctionTeam1Text = ""
    @State private var correctionTeam2Text = ""
    @State private var correctionSet1Text = ""
    @State private var correctionSet2Text = ""
    @State private var correctionError: String?

    var body: some View {
        ZStack {
            if let record, canAccessRecord {
                recordContent(record)
                    .appAnalyticsScreen(record.gameType == .multiScoreboard ? .multiscoreRecordDetail : .sportsRecordDetail)
            } else {
                ContentUnavailableView(
                    NSLocalizedString("record_not_found", value: "记录不存在", comment: ""),
                    systemImage: "doc.questionmark",
                    description: Text(NSLocalizedString("record_may_deleted", value: "记录可能已被删除", comment: ""))
                )
            }
            if shareController.isSharing {
                Theme.Chrome.badge.ignoresSafeArea()
                    .overlay {
                        HStack(spacing: 8) {
                            ProgressView().tint(.white)
                            Text(RecordShareStrings.generating)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white)
                        }
                    }
                    .accessibilityIdentifier("record_share_loading")
            }
        }
        .background(Theme.backgroundColor)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let record, canAccessRecord, record.status != .draft {
                    Menu {
                        Button(role: .destructive) { showingDeleteConfirm = true } label: {
                            // Menu 只染文字不染图标，图标会跟 App 绿色 tint；预先烘焙红色保证与文字一致。
                            Label {
                                Text(NSLocalizedString("delete", comment: ""))
                            } icon: {
                                Image(uiImage: Theme.redTrashIcon)
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel(NSLocalizedString("more", value: "更多", comment: ""))
                }
            }
        }
        .onAppear(perform: loadRecord)
        .onChange(of: recordIdentity.state.activeLibraryId) { _, _ in loadRecord() }
        .onChange(of: recordIdentity.state.archivedLibraries) { _, _ in loadRecord() }
        .onChange(of: privateRecords.phase) { _, _ in if !canAccessRecord { loadRecord() } }
        .onChange(of: cloudRecord?.revision) { _, _ in loadRecord() }
        .alert(NSLocalizedString("confirm_delete", comment: ""), isPresented: $showingDeleteConfirm) {
            Button(NSLocalizedString("cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("delete", comment: ""), role: .destructive, action: deleteRecord)
        } message: { Text(NSLocalizedString("confirm_delete_record_message", comment: "")) }
        .alert(NSLocalizedString("record_unavailable", value: "无法继续", comment: ""), isPresented: Binding(get: { explanation != nil }, set: { if !$0 { explanation = nil } })) {
            Button(NSLocalizedString("confirm", value: "确定", comment: ""), role: .cancel) {}
        } message: { Text(explanation ?? "") }
        .alert(
            NSLocalizedString("share", value: "分享", comment: ""),
            isPresented: Binding(get: { shareErrorMessage != nil }, set: { if !$0 { shareErrorMessage = nil } })
        ) {
            Button(NSLocalizedString("retry", value: "重试", comment: "")) { prepareShare() }
            Button(NSLocalizedString("cancel", comment: ""), role: .cancel) { shareErrorMessage = nil }
        } message: {
            Text(shareErrorMessage ?? "")
        }
        .sheet(isPresented: $showingScoreCorrection) {
            if let record, canAccessRecord { scoreCorrectionSheet(record) }
        }
        .sheet(isPresented: $showingPlaySegments) {
            if let record, canAccessRecord { playSegmentsSheet(record) }
        }
        .matchEndDialog(
            isPresented: $showingMatchEndDialog,
            kind: roundLedger?.hasPendingRound == true ? .round : (record.map { MatchEndSession.kind(for: $0) } ?? .target),
            hasProgress: true,
            canPause: false,
            canDiscard: true,
            canSaveCompleted: roundLedger?.hasPendingRound == true && roundLedger?.rounds?.isEmpty == false,
            completedRounds: roundLedger?.rounds?.count
        ) { choice in
            applyDraftMatchEndChoice(choice)
        }
        .overlay {
            // 与首页同款：多人计分贴底，其他项目保留原有居中布局。
            if canAccessRecord { CenteredSetupDialogPresenter(
                item: $replaySetupRequest,
                alignment: replaySetupRequest?.record.gameType == .multiScoreboard ? .bottom : .center
            ) { request, dismiss, maxDialogHeight in
                replaySetupDialog(
                    for: request.record,
                    maxDialogHeight: maxDialogHeight,
                    onCancel: dismiss
                )
            } }
        }
        .navigationDestination(item: $launchRequest) { request in
            ScoreboardLaunchView(
                gameType: request.gameType,
                setupResult: request.setup,
                initialResumeSessionId: request.resumeSessionId,
                exactScoreCoreGameType: request.exactScoreCoreGameType,
                automaticallyShowsUsageHint: request.resumeSessionId == nil,
                analyticsEntryPoint: .recordReplay,
                onBack: { launchRequest = nil }
            )
            .toolbar(.hidden, for: .tabBar)
        }
    }

    private func recordContent(_ record: ScoreboardRecord) -> some View {
        let presentation = ScoreboardRecordPresentation(record: record)
        let nineBallRecap = NineBallRecordReplay(record)
        let nineBallView = NineBallChaseRecordViewData.build(record)
        let threePoolModel = ThreePoolRecordModel(record: record)
        let pairDoublesModel = PoolDoublesRecordModel(record: record)
        let rabbitModel = PoolRabbitRecordModel(record: record)
        let douniuModel = DouniuSession.recordModel(from: record)
        return ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(spacing: 16) {
                overviewCard(record)
                FootballRecordReport(record: record, share: false)
                if record.gameType == .snooker { snookerDoublesSummary(record) }
                if let douniuModel {
                    DouniuRecordOverviewSection(model: douniuModel)
                } else if let threePoolModel {
                    ThreePoolRecordOverviewSection(model: threePoolModel)
                }
                playSessionTimeButton(record)
                if let cloudRecord {
                    CloudRecordNotesCard(record: cloudRecord)
                } else if isReadOnlyDraft {
                    if let note = record.note, !note.isEmpty {
                        readOnlyNoteCard(note)
                    }
                } else { RecordNotesSectionView(
                    recordId: record.id,
                    note: record.note,
                    voiceNote: record.voiceNote,
                    sheetMode: $noteSheetMode,
                    onNotesChanged: { loadRecord() },
                    onToast: { recordNoteToast = $0 }
                ) }
                if !record.displayParticipants.isEmpty { rankingCard(record, three: threePoolModel?.three) }
                if rabbitModel != nil || pairDoublesModel != nil || douniuModel != nil || threePoolModel != nil || cloudRecord == nil || !record.actions.isEmpty || !(record.detailedActions ?? []).isEmpty || !(record.setResults ?? []).isEmpty {
                    switch presentation.detailLayout {
                    case .standard:
                        if let rabbitModel {
                            PoolRabbitRecordDetailSection(model: rabbitModel)
                        } else if let pairDoublesModel {
                            detailModePicker
                            if mode == .recap {
                                PoolDoublesRecordRecapSection(model: pairDoublesModel)
                            } else {
                                PoolDoublesRecordTimelineSection(model: pairDoublesModel)
                            }
                        } else if let douniuModel {
                            detailModePicker
                            DouniuRecordDetailSection(model: douniuModel, recap: mode == .recap)
                        } else if let threePoolModel {
                            detailModePicker
                            if mode == .recap {
                                ThreePoolRecordRecapSection(model: threePoolModel)
                            } else {
                                ThreePoolRecordTimelineSection(model: threePoolModel)
                            }
                        } else {
                                if presentation.canShowTrend, nineBallRecap == nil, nineBallView == nil {
                                trendCard(record: record, tabs: presentation.trendTabs)
                            }
                            detailModePicker
                                if let nineBallView, !nineBallView.racks.isEmpty || !nineBallView.timeline.isEmpty {
                                    NineBallChaseRecordSectionView(
                                        record: record,
                                        viewData: nineBallView,
                                        recap: mode == .recap,
                                        onOpenTimeline: { mode = .timeline }
                                    )
                                } else if mode == .recap, let replay = nineBallRecap {
                                nineBallReplay(replay)
                            } else {
                                recordSectionPicker(presentation.recap)
                                if mode == .recap {
                                    threePoolStatistics(record)
                                    recapCard(record: record, sections: visibleRecordSections(presentation.recap))
                                } else {
                                    timelineCard(record: record, sections: visibleRecordSections(presentation.timelineSections))
                                }
                            }
                        }
                    case .multiScoreTimeline:
                        if let mahjong = MahjongRecap(record: record) {
                            detailModePicker
                            MahjongRecapSection(model: mahjong, recap: mode == .recap, onOpenTimeline: { hand in
                                mode = .timeline
                                DispatchQueue.main.async {
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        scrollProxy.scrollTo("mahjong_timeline_hand_\(hand)", anchor: .top)
                                    }
                                }
                            })
                        } else {
                            if let rounds = roundLedger?.rounds, !rounds.isEmpty {
                                MultiRoundHistoryView(results: rounds)
                            }
                            multiScoreTimelineCard(
                                record: record,
                                rows: presentation.multiScoreTimelineRows
                            )
                        }
                    }
                } else {
                    Text(NSLocalizedString("no_actions_recorded", value: "未记录任何操作", comment: ""))
                        .foregroundStyle(Theme.textSecondary).frame(maxWidth: .infinity).padding(Theme.lg)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .padding()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            }
        }
        // 笔记 sheet 挂详情页顶层：没有笔记卡片时"笔记"按钮也要能弹出菜单。
        .sheet(isPresented: Binding(
            get: { noteSheetMode != .none },
            set: { if !$0 { noteSheetMode = .none } }
        )) {
            RecordNoteSheet(
                recordId: record.id,
                note: record.note,
                sheetMode: $noteSheetMode,
                onNotesChanged: { loadRecord() },
                onToast: { recordNoteToast = $0 }
            )
        }
        .overlay(alignment: .bottom) {
            if let recordNoteToast {
                Text(recordNoteToast)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.padding)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.75), in: Capsule())
                    .padding(.bottom, Theme.lg)
                    .task {
                        try? await Task.sleep(nanoseconds: 1_800_000_000)
                        self.recordNoteToast = nil
                    }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            primaryActions(record, presentation: presentation)
                .padding(.horizontal, Theme.padding)
                .padding(.top, Theme.spacing)
                .padding(.bottom, Theme.padding)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .background(Theme.backgroundColor)
                .overlay(alignment: .top) { Divider() }
        }
    }

    private func overviewCard(_ record: ScoreboardRecord) -> some View {
        overviewContent(record)
            .padding(18)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func readOnlyNoteCard(_ note: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Theme.primary)
                    .frame(width: 3, height: 16)
                Text(NSLocalizedString("record_note_title", value: "笔记", comment: ""))
                    .font(.subheadline.weight(.medium))
                Spacer()
            }
            Text(note)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .padding(Theme.padding)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// 概览卡内容（与安卓 GameInfoCard 对齐），详情页与分享卡共用同一份视图。
    private func overviewContent(_ record: ScoreboardRecord, forShare: Bool = false) -> some View {
        let suppressDouniu = record.gameType == .douniu && DouniuSession.recordModel(from: record) != nil
        return RecordOverviewContentView(
            record: record,
            forShare: forShare,
            suppressParticipantScores: suppressDouniu,
            showTimeDivider: !forShare
        )
    }

    @ViewBuilder
    private func playSessionTimeButton(_ record: ScoreboardRecord) -> some View {
        let segments = PlaySessionTimeline.validSegments(in: record)
        if segments.count > 1 || PlaySessionTimeline.spansMultipleDays(segments) {
            Button {
                showingPlaySegments = true
            } label: {
                HStack(spacing: 6) {
                    Text(playSessionTimeLabel(segments))
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.accentColor)
                .padding(.horizontal, Theme.spacing)
                .frame(minHeight: ScoreboardConstants.minimumTouchTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("record_play_session_time")
        }
    }

    private func playSessionTimeLabel(_ segments: [PlaySegment]) -> String {
        guard let first = segments.first, let last = segments.last else { return "" }
        let firstDay = sessionDayText(first.startedAt)
        let lastDay = sessionDayText(last.endedAt)
        let dayRange = firstDay == lastDay ? firstDay : "\(firstDay) – \(lastDay)"
        let total = formatScoreboardDuration(
            TimeInterval(PlaySessionTimeline.totalActiveMs(segments)) / 1_000
        )
        return "\(dayRange) · \(NSLocalizedString("match_session_time", value: "累计实打时间", comment: "")) \(total)"
    }

    private func playSegmentsSheet(_ record: ScoreboardRecord) -> some View {
        let segments = PlaySessionTimeline.validSegments(in: record)
        let total = formatScoreboardDuration(
            TimeInterval(PlaySessionTimeline.totalActiveMs(segments)) / 1_000
        )
        return NavigationStack {
            List {
                Section {
                    ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(sessionDateTimeText(segment.startedAt)) – \(sessionDateTimeText(segment.endedAt))")
                                .font(.subheadline)
                            Text(formatScoreboardDuration(TimeInterval(segment.activeMs) / 1_000))
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
                Section {
                    HStack {
                        Text(NSLocalizedString("match_session_time", value: "累计实打时间", comment: ""))
                        Spacer()
                        Text(total).font(.headline.monospacedDigit())
                    }
                }
            }
            .navigationTitle(NSLocalizedString("match_session_time", value: "累计实打时间", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("close", comment: "")) { showingPlaySegments = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func sessionDayText(_ milliseconds: Int64) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: Date(timeIntervalSince1970: Double(milliseconds) / 1_000))
    }

    private func sessionDateTimeText(_ milliseconds: Int64) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: Date(timeIntervalSince1970: Double(milliseconds) / 1_000))
    }

    @ViewBuilder
    private func primaryActions(_ record: ScoreboardRecord, presentation: ScoreboardRecordPresentation) -> some View {
        if record.status == .draft {
            if cloudRecord == nil, !isReadOnlyDraft {
                HStack(spacing: 12) {
                    Button { noteSheetMode = .menu } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(Theme.accentForeground)
                            .frame(width: 48, height: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(NSLocalizedString("record_note_action", value: "笔记", comment: ""))
                    shareActionButton(record: record)
                    Button(action: { launchDraft(record) }) {
                        Label(
                            NSLocalizedString("record_draft_continue", value: "继续原场", comment: ""),
                            systemImage: "play.fill"
                        )
                        .font(.system(size: 17, weight: .semibold))
                        .imageScale(.medium)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.primary)
                    .foregroundStyle(Theme.textOnPrimary)
                    Button(action: { showingMatchEndDialog = true }) {
                        Text(NSLocalizedString("record_draft_finish", value: "结束", comment: ""))
                            .font(.system(size: 17, weight: .semibold))
                            .frame(minHeight: 48)
                            .padding(.horizontal, 6)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.bordered)
                    .tint(Theme.accentForeground)
                }
            } else {
                Text(NSLocalizedString(
                    "record_draft_readonly_hint",
                    value: "该草稿来自旧版本或云端，仅可查看。",
                    comment: ""
                ))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 48)
            }
        } else {
            HStack(spacing: 12) {
                if cloudRecord == nil {
                    Button { noteSheetMode = .menu } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(Theme.accentForeground)
                            .frame(width: 48, height: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(NSLocalizedString("record_note_action", value: "笔记", comment: ""))
                }
                shareActionButton(record: record)
                if cloudRecord == nil || (cloudRecord?.origin.platform == "ios" && record.groupMatchContext == nil) {
                    Button { handleReplay(record, presentation: presentation) } label: {
                        Label(
                            NSLocalizedString("play_again", value: "再来一场", comment: ""),
                            systemImage: "arrow.clockwise"
                        )
                        .font(.system(size: 17, weight: .semibold))
                        .imageScale(.medium)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderedProminent).tint(Theme.primary).foregroundStyle(Theme.textOnPrimary)
                } else { Spacer() }
            }
        }
    }

    @ViewBuilder
    private func shareActionButton(record: ScoreboardRecord) -> some View {
        Button(action: prepareShare) {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Theme.accentForeground)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(shareController.isSharing)
        .accessibilityLabel(NSLocalizedString("share", comment: ""))
        .accessibilityIdentifier("record_detail_share_button")
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: RecordShareAnchorKey.self, value: proxy.frame(in: .global))
            }
        )
        .onPreferenceChange(RecordShareAnchorKey.self) { shareAnchorRect = $0 }
        .onAppear {
            shareImpression.visible(source: .recordDetail, gameType: record.gameType)
        }
    }

    private func launchDraft(_ record: ScoreboardRecord) {
        guard canAccessRecord, !isReadOnlyDraft, let draftSessionId else { return }
        launchRequest = LaunchRequest(
            gameType: record.gameType,
            setup: nil,
            resumeSessionId: draftSessionId.uuidString,
            exactScoreCoreGameType: record.resolvedScoreCoreGameType
        )
    }

    /// 记录页草稿结束：选择提前结束并保存（正式归档，目标型不判胜者）或结束并丢弃（清草稿）。
    private func applyDraftMatchEndChoice(_ choice: MatchEndChoice) {
        guard canAccessRecord, !isReadOnlyDraft, let draftSessionId,
              record?.status == .draft else {
            loadRecord()
            return
        }
        switch choice {
        case .save, .saveCompleted:
            Task { @MainActor in
                do {
                    guard let draft = ResumeDraftRecordLoader.load(recordID: recordId) else {
                        throw ResumeSessionLifecycleError.missingEnvelope(draftSessionId)
                    }
                    let selected = try MultiScoreLedger.draftForSaving(draft.record, completedOnly: choice == .saveCompleted)
                    let formal = MatchEndSession.formalizedDraftRecord(selected)
                    let coordinator = FinishedSessionCommitCoordinator()
                    let commit = try coordinator.commitRecord(formal, sessionId: draftSessionId)
                    let result = await coordinator.cleanupResume(after: commit)
                    if let cleanupError = result.cleanupError {
                        ScoreboardPersistenceFailureReporter.report(
                            cleanupError,
                            context: "Failed to clean finished draft resume \(draftSessionId.uuidString)"
                        )
                    }
                    ScoreboardRecordsViewModel.shared.refreshRecordsImmediately()
                    loadRecord()
                } catch {
                    explanation = UserFacingError.message(for: error)
                    loadRecord()
                }
            }
        case .discard:
            Task { @MainActor in
                do {
                    try await MatchEndSession.discard(sessionID: draftSessionId)
                    ScoreboardRecordsViewModel.shared.refreshRecordsImmediately()
                    dismiss()
                } catch {
                    explanation = UserFacingError.message(for: error)
                    loadRecord()
                }
            }
        case .pause:
            break
        }
    }

    private func openScoreCorrection(_ record: ScoreboardRecord) {
        correctionTeam1Text = "\(record.team1FinalScore)"
        correctionTeam2Text = "\(record.team2FinalScore)"
        correctionSet1Text = record.team1SetScore.map(String.init) ?? ""
        correctionSet2Text = record.team2SetScore.map(String.init) ?? ""
        correctionError = nil
        showingScoreCorrection = true
    }

    private var correctionTeam1Value: Int? { Int(correctionTeam1Text.trimmingCharacters(in: .whitespaces)) }
    private var correctionTeam2Value: Int? { Int(correctionTeam2Text.trimmingCharacters(in: .whitespaces)) }
    private var correctionSet1Value: Int? { Int(correctionSet1Text.trimmingCharacters(in: .whitespaces)) }
    private var correctionSet2Value: Int? { Int(correctionSet2Text.trimmingCharacters(in: .whitespaces)) }

    private func scoreCorrectionSheet(_ record: ScoreboardRecord) -> some View {
        NavigationStack {
            Form {
                if record.team1SetScore != nil || record.team2SetScore != nil {
                    Section(NSLocalizedString("record_correction_set_score", value: "局分 / 盘分", comment: "")) {
                        TextField(record.team1Name, text: $correctionSet1Text)
                            .keyboardType(.numberPad)
                        TextField(record.team2Name, text: $correctionSet2Text)
                            .keyboardType(.numberPad)
                    }
                }
                Section {
                    TextField(record.team1Name, text: $correctionTeam1Text)
                        .keyboardType(.numberPad)
                    TextField(record.team2Name, text: $correctionTeam2Text)
                        .keyboardType(.numberPad)
                } header: {
                    Text(NSLocalizedString("record_correction_final_score", value: "当局分 / 总分", comment: ""))
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(NSLocalizedString(
                            "record_correction_hint",
                            value: "保存后胜者将按新比分重算；原始比分保留在记录中，不影响回放。",
                            comment: ""
                        ))
                        if let correctionError {
                            Text(correctionError).foregroundStyle(Theme.destructiveText)
                        }
                    }
                    .font(.footnote)
                }
            }
            .navigationTitle(NSLocalizedString("record_score_correction", value: "纠错", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ModalCloseButton { showingScoreCorrection = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(NSLocalizedString("save", value: "保存", comment: "")) { submitScoreCorrection(record) }
                        .disabled(correctionTeam1Value == nil || correctionTeam2Value == nil)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func submitScoreCorrection(_ record: ScoreboardRecord) {
        guard canAccessRecord, cloudRecord == nil else { loadRecord(); return }
        guard let team1 = correctionTeam1Value, let team2 = correctionTeam2Value else { return }
        let hasSetScores = record.team1SetScore != nil || record.team2SetScore != nil
        let set1 = hasSetScores ? correctionSet1Value : nil
        let set2 = hasSetScores ? correctionSet2Value : nil
        if hasSetScores && (set1 == nil || set2 == nil) {
            correctionError = NSLocalizedString(
                "record_correction_set_mismatch",
                value: "局分需要两侧同时填写",
                comment: ""
            )
            return
        }
        do {
            try ScoreboardRecordManager.shared.updateRecordFinalScores(
                id: record.id,
                team1FinalScore: team1,
                team2FinalScore: team2,
                team1SetScore: set1,
                team2SetScore: set2
            )
            showingScoreCorrection = false
            loadRecord()
        } catch {
            correctionError = UserFacingError.message(for: error)
        }
    }

    private func rankingCard(_ record: ScoreboardRecord, three: ThreeEightMatch?) -> some View {
        let standings = RecordStandings.standings(for: record)
        let isFinishedResult = record.status == .finished && !record.endedEarly && !record.winnerSuppressed
        let topLeaders = standings.filter { $0.rank == 1 }
        let singleWinnerSeat: Int? = {
            guard isFinishedResult else { return nil }
            if topLeaders.count == 1 { return topLeaders[0].seatIndex }
            if let identity = record.resolvedWinnerIdentity, case .participant(let index) = identity { return index }
            return nil
        }()
        let threeTiedLeaders = (try? three?.leaders()) ?? []
        return VStack(alignment: .leading, spacing: 10) {
            Label(NSLocalizedString("record_final_ranking", value: "最终排名", comment: ""), systemImage: "list.number").font(.headline)
            ForEach(standings, id: \.seatIndex) { entry in
                let isWinner = singleWinnerSeat == entry.seatIndex
                let place = (threeTiedLeaders.count > 1 && threeTiedLeaders.contains(entry.seatIndex)) ? 1 : entry.rank
                HStack {
                    Text("\(place)").font(.headline).frame(width: 28)
                        .accessibilityIdentifier("record_place_\(entry.seatIndex)")
                    Text(entry.name)
                    if isWinner {
                        Image(systemName: "trophy.fill")
                            .accessibilityLabel(NSLocalizedString("winner", value: "赢家", comment: ""))
                    }
                    Spacer()
                    Text("\(entry.finalScore)").font(.headline.monospacedDigit())
                }
                .foregroundStyle(isWinner ? Theme.positiveText : Theme.textPrimary)
                .padding(.vertical, Theme.xs)
            }
        }
        .padding(Theme.padding).background(Theme.surface).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func trendCard(
        record: ScoreboardRecord,
        tabs: [ScoreboardRecordTrendTab]
    ) -> some View {
        let selectedTab = tabs.first { $0.id == selectedTrendTabID } ?? tabs.first
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Theme.primary)
                        .frame(width: 3, height: 16)
                    Text(NSLocalizedString("score_trend", value: "比分趋势", comment: ""))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                }
                Spacer()
                if tabs.count > 1, let selectedTab {
                    Picker(
                        "",
                        selection: Binding(
                            get: { selectedTab.id },
                            set: { selectedTrendTabID = $0 }
                        )
                    ) {
                        ForEach(tabs) { tab in
                            Text(tab.title).tag(tab.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(Theme.accentForeground)
                    .accessibilityIdentifier("score_trend_tab_picker")
                }
            }
            if let selectedTab {
                let competitionFormat = record.mergedProjectConfiguration["competitionFormat"]?.value as? String
                ScoreTrendChart(
                    tab: selectedTab,
                    leftName: record.team1Name,
                    rightName: record.team2Name,
                    leftLines: RecordDetailLayoutHelper.segmentNameLines(
                        gameType: record.gameType,
                        scoreCoreGameType: record.resolvedScoreCoreGameType,
                        name: record.team1Name,
                        competitionFormat: competitionFormat
                    ),
                    rightLines: RecordDetailLayoutHelper.segmentNameLines(
                        gameType: record.gameType,
                        scoreCoreGameType: record.resolvedScoreCoreGameType,
                        name: record.team2Name,
                        competitionFormat: competitionFormat
                    )
                )
                .frame(height: 190)
                .accessibilityIdentifier("score_trend_chart_\(selectedTab.id)")
                .accessibilityValue("\(selectedTab.title), \(selectedTab.points.count)")
            }
        }
        .onAppear {
            if !tabs.contains(where: { $0.id == selectedTrendTabID }) {
                selectedTrendTabID = tabs.first?.id
            }
        }
        .padding(Theme.padding).background(Theme.surface).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var detailModePicker: some View {
        Picker("", selection: $mode) {
            Text(NSLocalizedString("record_recap", value: "复盘", comment: "")).tag(DetailMode.recap)
            Text(NSLocalizedString("record_details", value: "明细", comment: "")).tag(DetailMode.timeline)
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder
    private func recordSectionPicker(_ sections: [ScoreboardRecordRecapSection]) -> some View {
        if sections.count > 1 {
            if Theme.usesPadLayout {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 112, maximum: 180), spacing: 8)],
                    alignment: .leading,
                    spacing: 8
                ) {
                    recordSectionButtons(sections)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        recordSectionButtons(sections)
                    }
                    .padding(.horizontal, 1)
                }
            }
        }
    }

    @ViewBuilder
    private func recordSectionButtons(_ sections: [ScoreboardRecordRecapSection]) -> some View {
        recordSectionButton(
            title: NSLocalizedString("record_recap_full_match", value: "全场", comment: ""),
            sectionID: nil
        )
        ForEach(sections) { section in
            recordSectionButton(title: section.title, sectionID: section.id)
        }
    }

    private func recordSectionButton(title: String, sectionID: String?) -> some View {
        let selected = selectedDetailSectionID == sectionID
        return Button {
            selectedDetailSectionID = sectionID
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: Theme.usesPadLayout ? .infinity : nil)
                .padding(.horizontal, 14)
                .frame(minHeight: ScoreboardConstants.minimumTouchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(selected ? Theme.textOnPrimary : Theme.textPrimary)
        .background(selected ? Theme.accentColor : Theme.surface)
        .clipShape(Capsule())
        .accessibilityIdentifier(
            sectionID.map { "record_detail_section_\($0)" } ?? "record_detail_section_all"
        )
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func visibleRecordSections(
        _ sections: [ScoreboardRecordRecapSection]
    ) -> [ScoreboardRecordRecapSection] {
        guard let selectedDetailSectionID else { return sections }
        return sections.filter { $0.id == selectedDetailSectionID }
    }

    private func recapCard(
        record: ScoreboardRecord,
        sections: [ScoreboardRecordRecapSection]
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if sections.isEmpty {
                unavailableDetail
            } else {
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(section.title).font(.headline)
                        if let outcome = section.outcomeText {
                            Text(outcome)
                                .font(.subheadline)
                                .foregroundStyle(
                                    record.gameType == .uno && section.result?.winner != nil
                                        ? Theme.positiveText
                                        : Theme.textSecondary
                                )
                        }
                        if record.gameType == .uno {
                            let rows = unoRecapRows(record: record, section: section)
                            if !rows.isEmpty {
                                VStack(spacing: 6) {
                                    ForEach(rows) { row in
                                        unoPlayerScoreRow(
                                            name: row.name,
                                            score: row.score,
                                            highlighted: row.highlighted
                                        )
                                    }
                                }
                            } else if section.actions.isEmpty {
                                unavailableDetail
                            }
                        } else {
                            if let result = section.result, !result.scores.isEmpty {
                                recapResultRow(result, scoreText: section.resultScoreText, record: record)
                            }
                            ForEach(Array(section.actions.enumerated()), id: \.element.id) { index, action in
                                actionRow(action, index: index, record: record)
                            }
                            if section.actions.isEmpty && section.result == nil {
                                unavailableDetail
                            }
                        }
                    }
                    if section.id != sections.last?.id { Divider() }
                }
            }
        }
        .padding(Theme.padding).background(Theme.surface).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func nineBallReplay(_ replay: NineBallRecordReplay) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Chart {
                ForEach(replay.names.indices, id: \.self) { seat in
                    ForEach(replay.racks) { rack in
                        if let scores = rack.actions.last?.scores, scores.indices.contains(seat) {
                            let score = scores[seat]
                            LineMark(x: .value("Rack", rack.number), y: .value("Score", score),
                                     series: .value("Seat", seat))
                                .foregroundStyle(by: .value("Player", replay.names[seat]))
                                .symbol(.circle)
                        }
                    }
                }
            }
            .frame(height: 130)
            ForEach(replay.racks) { rack in
                DisclosureGroup {
                    ForEach(rack.actions) { action in
                        VStack(alignment: .leading, spacing: 3) {
                            if let shot = NineBallShot.decode(fromPayload: action.operationPayload) {
                                Text("\(replay.name(shot.player)) · \(NineBallShotStrings.summary(shot, name: replay.name))")
                            } else {
                                Text(action.summary ?? actionTitle(action, record: replay.record))
                            }
                            let deltas = NineBallRecordReplay.deltas(action)
                            if deltas.contains(where: { $0 != 0 }) {
                                let changes = deltas.enumerated().compactMap { seat, delta in
                                    delta == 0 ? nil : "\(replay.name(seat)) \(delta > 0 ? "+" : "")\(delta)"
                                }
                                Text(changes.joined(separator: " · "))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                        .font(.subheadline)
                        .padding(.vertical, 3)
                    }
                } label: {
                    HStack {
                        Text(String.localizedStringWithFormat(
                            NSLocalizedString("nine_ball_shot_rack_format", comment: ""), rack.number))
                        Spacer()
                        Text(rack.actions.last?.scores.map(String.init).joined(separator: " : ") ?? "")
                            .monospacedDigit()
                    }
                }
            }
        }
        .padding(Theme.padding)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private func threePoolStatistics(_ record: ScoreboardRecord) -> some View {
        if let statistics = ThreePoolRecordStatistics(record) {
            VStack(alignment: .leading, spacing: 10) {
                Text(NSLocalizedString("three_pool_record_personal_stats", comment: "")).font(.headline)
                ForEach(statistics.names.indices, id: \.self) { index in
                    HStack {
                        Text(statistics.names[index])
                        Spacer()
                        Text(statistics.personalLine(index)).monospacedDigit()
                    }
                }
                if let rotation = statistics.rotation {
                    Divider()
                    Text(NSLocalizedString("three_pool_record_head_to_head", comment: "")).font(.headline)
                    ForEach(0..<2) { left in
                        ForEach((left + 1)..<3) { right in
                            let pair = rotation.racks.filter {
                                ($0.winner == left && $0.loser == right) || ($0.winner == right && $0.loser == left)
                            }
                            HStack {
                                Text(statistics.names[left]).frame(maxWidth: .infinity, alignment: .leading)
                                Text("\(pair.filter { $0.winner == left }.count) : \(pair.filter { $0.winner == right }.count)")
                                    .monospacedDigit()
                                Text(statistics.names[right]).frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }
                    }
                }
            }
            .padding(Theme.padding)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }

    private func recapResultRow(_ result: RecordSetResult, scoreText: String? = nil, record: ScoreboardRecord) -> some View {
        HStack {
            Spacer()
            Text(
                scoreText ?? (
                    record.gameType == .doudizhu
                        ? DoudizhuRecordDetailPolicy.scoreLine(scores: result.scores)
                            ?? result.scores.map(String.init).joined(separator: " : ")
                        : CardRecordRankDisplay.line(result.scores, in: record)
                            ?? result.scores.map(String.init).joined(separator: " : ")
                )
            )
                .font(.subheadline.bold().monospacedDigit())
                .foregroundStyle(Theme.accentForeground)
        }
        .padding(.vertical, 2)
    }

    private struct UnoScoreDisplayRow: Identifiable {
        let id: Int
        let name: String
        let score: String
        let highlighted: Bool
    }

    /// UNO 每盘/每局成绩统一左对齐名字、右对齐分数，避免多玩家成绩挤在一行。
    private func unoPlayerScoreRow(name: String, score: String, highlighted: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name)
                .font(.subheadline)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(score)
                .font(.subheadline.weight(highlighted ? .bold : .medium).monospacedDigit())
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, 2)
    }

    private func unoRecapRows(
        record: ScoreboardRecord,
        section: ScoreboardRecordRecapSection
    ) -> [UnoScoreDisplayRow] {
        if let series = UnoSeriesRecordCodec.decodeExtra(record.extraData?["unoSeries"]),
           let number = section.number,
           series.games.indices.contains(number - 1) {
            let game = series.games[number - 1]
            return game.scores.enumerated().map { index, player in
                UnoScoreDisplayRow(
                    id: index,
                    name: player.name,
                    score: "\(player.finalScore)",
                    highlighted: player.playerId == game.winnerId
                )
            }
        }
        let participants = record.displayParticipants
        if let result = section.result, !result.scores.isEmpty {
            let winnerIndex = result.winner.flatMap { RecordTeam.allCases.firstIndex(of: $0) }
            return result.scores.enumerated().map { index, score in
                let name = participants.indices.contains(index)
                    ? participants[index].name
                    : "\(NSLocalizedString("player", value: "选手", comment: "")) \(index + 1)"
                return UnoScoreDisplayRow(
                    id: index,
                    name: name,
                    score: "\(score)",
                    highlighted: index == winnerIndex
                )
            }
        }
        if let last = section.actions.last(where: {
            !$0.participants.isEmpty && $0.type != .matchStarted && $0.type != .matchFinished
        }) {
            return last.participants.enumerated().map { index, participant in
                UnoScoreDisplayRow(
                    id: index,
                    name: participant.name,
                    score: "\(participant.score)",
                    highlighted: false
                )
            }
        }
        return []
    }

    private func unoActionRow(
        _ action: DetailedScoreAction,
        index: Int,
        actions: [DetailedScoreAction],
        record: ScoreboardRecord
    ) -> some View {
        let rows = unoTimelineRows(action, record: record)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Text(actionTime(action, index: index, start: record.startTime, record: record))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 42, alignment: .leading)
                Text(unoActionDescription(action, index: index, actions: actions, record: record))
                    .font(.subheadline)
                Spacer(minLength: 0)
            }
            if !rows.isEmpty {
                VStack(spacing: 4) {
                    ForEach(rows) { row in
                        unoPlayerScoreRow(name: row.name, score: row.score, highlighted: row.highlighted)
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func unoActionDescription(
        _ action: DetailedScoreAction,
        index: Int,
        actions: [DetailedScoreAction],
        record: ScoreboardRecord
    ) -> String {
        if isUnoScoringAction(action) {
            let round = actions.prefix(index + 1).filter(isUnoScoringAction).count
            if round > 0 {
                return String(
                    format: NSLocalizedString("uno_series_round_format", value: "第 %d 局", comment: ""),
                    round
                )
            }
        }
        return actionTitle(action, record: record)
    }

    private func isUnoScoringAction(_ action: DetailedScoreAction) -> Bool {
        guard action.type != .matchStarted,
              action.type != .matchFinished,
              action.type != .reset,
              action.type != .undo else { return false }
        return (action.scoreChange ?? 0) != 0
            || (action.type == .roundFinished && action.winner != nil)
    }

    private func unoTimelineRows(
        _ action: DetailedScoreAction,
        record: ScoreboardRecord
    ) -> [UnoScoreDisplayRow] {
        guard action.type != .matchStarted else { return [] }
        let scorerIndex: Int? = {
            guard action.type == .scoreChanged || action.type == .roundFinished else { return nil }
            if let winner = action.winner, let index = RecordTeam.allCases.firstIndex(of: winner) {
                return index
            }
            if let team = action.team, let index = RecordTeam.allCases.firstIndex(of: team) {
                return index
            }
            return nil
        }()
        let participants = record.displayParticipants
        let source: [(name: String, score: Int)]
        if !action.participants.isEmpty {
            source = action.participants.sorted { left, right in
                let leftIndex = Int(left.id) ?? Int.max
                let rightIndex = Int(right.id) ?? Int.max
                if leftIndex != rightIndex { return leftIndex < rightIndex }
                return left.name < right.name
            }.map { ($0.name, $0.score) }
        } else if !participants.isEmpty, action.scores.count >= participants.count {
            source = participants.enumerated().map { index, participant in
                (participant.name, action.scores[index])
            }
        } else {
            return []
        }
        let delta = action.scoreChange.flatMap { $0 != 0 ? $0 : nil }
        return source.enumerated().map { index, item in
            let isScorer = scorerIndex == index
            let signedDelta: String = if isScorer, let delta {
                delta > 0 ? " (+\(delta))" : " (\(delta))"
            } else {
                ""
            }
            return UnoScoreDisplayRow(
                id: index,
                name: item.name,
                score: "\(item.score)\(signedDelta)",
                highlighted: isScorer
            )
        }
    }

    private func timelineCard(
        record: ScoreboardRecord,
        sections: [ScoreboardRecordRecapSection]
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if sections.isEmpty {
                unavailableDetail
            } else {
                ForEach(sections) { section in
                    if section.number != nil || sections.count > 1 {
                        Text(section.title)
                            .font(.headline)
                            .padding(.vertical, 6)
                    }
                    if section.actions.isEmpty {
                        unavailableDetail
                    } else {
                        ForEach(Array(section.actions.enumerated()), id: \.element.id) { index, action in
                            if record.gameType == .uno {
                                unoActionRow(
                                    action,
                                    index: index,
                                    actions: section.actions,
                                    record: record
                                )
                            } else {
                                actionRow(action, index: index, record: record)
                            }
                            if index != section.actions.count - 1 {
                                Divider().padding(.leading, 48)
                            }
                        }
                    }
                    if section.id != sections.last?.id { Divider() }
                }
            }
        }
        .padding(Theme.padding).background(Theme.surface).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func multiScoreTimelineCard(
        record: ScoreboardRecord,
        rows: [MultiScoreRecordDetailRow]
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "list.bullet.rectangle")
                Text(NSLocalizedString("multi_score_record_actions", value: "分数变化记录", comment: ""))
                    .accessibilityIdentifier("multi_score_record_actions")
            }
            .font(.headline)
            .padding(.bottom, 6)

            if rows.isEmpty {
                Text(NSLocalizedString(
                    "multi_score_record_no_actions",
                    value: "暂无分数变化记录",
                    comment: ""
                ))
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Theme.sm)
                .accessibilityIdentifier("multi_score_record_no_actions")
            } else {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    multiScoreTimelineRow(row, index: index, record: record)
                    if index != rows.count - 1 {
                        Divider().padding(.leading, 48)
                    }
                }
            }
        }
        .padding(Theme.padding)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func multiScoreTimelineRow(
        _ row: MultiScoreRecordDetailRow,
        index: Int,
        record: ScoreboardRecord
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(relativeActionTime(
                epochMilliseconds: row.epochMilliseconds,
                index: index,
                start: record.startTime
            ))
            .font(.caption.monospacedDigit())
            .foregroundStyle(Theme.textSecondary)
            .frame(width: 42, alignment: .leading)

            Text(multiScoreActionTitle(row.event))
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
    }

    private func multiScoreActionTitle(_ event: MultiScoreRecordDetailEvent) -> String {
        switch event {
        case .scoreAdjustment(let participantName, let delta):
            guard let participantName, let delta else {
                return NSLocalizedString("record_score_changed", value: "比分变化", comment: "")
            }
            let signedDelta = delta > 0 ? "+\(delta)" : "\(delta)"
            return String(
                format: NSLocalizedString(
                    "multi_score_record_adjustment_format",
                    value: "%@ %@",
                    comment: ""
                ),
                participantName,
                signedDelta
            )
        case .matchStarted:
            return NSLocalizedString("game_started", comment: "")
        case .matchFinished:
            return NSLocalizedString("game_ended", comment: "")
        case .reset:
            return NSLocalizedString("reset", value: "重置", comment: "")
        case .undo:
            return NSLocalizedString("undo", value: "撤销", comment: "")
        case .stateChanged:
            return NSLocalizedString("record_state_changed", value: "状态变化", comment: "")
        }
    }

    private var unavailableDetail: some View {
        Text(NSLocalizedString("record_detail_legacy_unavailable", value: "旧记录缺少可靠的分局或时间信息，已降级显示比赛总览。", comment: ""))
            .font(.subheadline).foregroundStyle(Theme.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func actionRow(_ action: DetailedScoreAction, index: Int, record: ScoreboardRecord) -> some View {
        let doudizhuDetails = DoudizhuRecordDetailPolicy.scoreDetails(for: action, record: record)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Text(actionTime(action, index: index, start: record.startTime, record: record))
                    .font(.caption.monospacedDigit()).foregroundStyle(Theme.textSecondary).frame(width: 42, alignment: .leading)
                Text(actionTitle(action, record: record)).font(.subheadline)
                Spacer()
                if let scoreText = actionScoreText(action, record: record) {
                    Text(scoreText).font(.subheadline.bold().monospacedDigit()).foregroundStyle(Theme.accentForeground)
                }
            }
            if !doudizhuDetails.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(doudizhuDetails.enumerated()), id: \.offset) { _, detail in
                        HStack(spacing: 8) {
                            Text(doudizhuPlayerRoleText(detail))
                            Spacer()
                            if let change = detail.scoreChange {
                                Text(DoudizhuRecordDetailPolicy.signedScore(change))
                                    .font(.subheadline.bold().monospacedDigit())
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(detail.isWinner ? Theme.positiveText : Theme.textSecondary)
                    }
                }
                .padding(.leading, 52)
            }
        }
        .padding(.vertical, 6)
    }

    private func actionScoreText(_ action: DetailedScoreAction, record: ScoreboardRecord) -> String? {
        if record.gameType == .doudizhu {
            return DoudizhuRecordDetailPolicy.scoreLine(for: action)
        }
        guard action.scores.count >= 2 else { return nil }
        if let ranks = CardRecordRankDisplay.actionLine(action, in: record) { return ranks }
        return "\(action.scores[0]) : \(action.scores[1])"
    }

    private func doudizhuPlayerRoleText(_ detail: DoudizhuRecordScoreDetail) -> String {
        let role: String?
        switch detail.role {
        case .landlord:
            role = NSLocalizedString("doudizhu_role_landlord", value: "地主", comment: "")
        case .farmer:
            role = NSLocalizedString("doudizhu_role_farmer", value: "农民", comment: "")
        case nil:
            role = nil
        }
        guard let role else { return detail.playerName }
        return String.localizedStringWithFormat(
            NSLocalizedString("doudizhu_player_role_format", value: "%@（%@）", comment: ""),
            detail.playerName,
            role
        )
    }

    @ViewBuilder
    private func snookerDoublesSummary(_ record: ScoreboardRecord) -> some View {
        if let stats = SnookerDoublesRecordStats(record) {
            let high = NSLocalizedString("snooker_high_break", comment: "")
            VStack(alignment: .leading, spacing: 10) {
                ForEach(0..<2, id: \.self) { side in
                    if side == 1 { Divider() }
                    HStack {
                        Text(side == 0 ? record.team1Name : record.team2Name)
                            .lineLimit(1).fontWeight(.semibold)
                        Spacer()
                        if let best = stats.teamHighBreaks?[side] {
                            Text("\(high) \(best)").monospacedDigit()
                                .accessibilityIdentifier("snooker_team_high_\(side)")
                        }
                    }.font(.subheadline)
                    ForEach(0..<2, id: \.self) { index in
                        let seat = side * 2 + index
                        HStack {
                            Text((side == 0 ? "A" : "B") + String(index + 1)).foregroundStyle(.secondary)
                            Text(stats.names[seat]).lineLimit(1)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(NSLocalizedString("multi_score_edit_score_label", comment: "")) \(stats.points[seat])")
                                if let best = stats.personalHighBreaks?[seat] {
                                    Text("\(high) \(best)").font(.caption).foregroundStyle(.secondary)
                                        .accessibilityIdentifier("snooker_player_high_\(seat)")
                                }
                            }.monospacedDigit()
                        }
                    }
                }
            }
            .padding()
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func actionTitle(_ action: DetailedScoreAction, record: ScoreboardRecord) -> String {
        if action.footballEvent != nil {
            return FootballText.line(action, names: [record.team1Name, record.team2Name])
        }
        if record.gameType == .snooker, let actor = action.participants.first, actor.role == "striker",
           let seat = Int(actor.id.split(separator: "_").last ?? "") {
            let name = (seat < 2 ? "A" : "B") + String(seat % 2 + 1) + " · " + actor.name
            switch action.type {
            case .foul: return name + " " + NSLocalizedString("snooker_foul_button", comment: "") + " +\(action.scoreChange ?? 0)"
            case .scoreChanged: return name + " +\(action.scoreChange ?? 0)"
            case .serveChanged: return name + " " + NSLocalizedString("snooker_handover", comment: "")
            default: break
            }
        }
        if record.gameType == .nineBall,
           let transferTitle = ScoreboardRecordActionTitlePolicy.nineBallOperationTitle(
               operationCode: action.operationCode,
               summary: action.summary,
               payload: action.operationPayload
           ) {
            return transferTitle
        }
        if record.gameType == .doudizhu {
            let winnerNames = DoudizhuRecordDetailPolicy.winnerNames(for: action, record: record)
            if !winnerNames.isEmpty {
                let separator = NSLocalizedString("doudizhu_winner_separator", value: "、", comment: "")
                return String.localizedStringWithFormat(
                    NSLocalizedString("winner_named_format", value: "%@ 获胜", comment: ""),
                    winnerNames.joined(separator: separator)
                )
            }
        }
        let sideName: String? = {
            switch action.team { case .team1: return record.team1Name; case .team2: return record.team2Name; default: return nil }
        }()
        if record.gameType == .basketballTraining,
           let trainingTitle = ScoreboardRecordActionTitlePolicy.shotTrainingTitle(operationCode: action.operationCode) {
            return trainingTitle
        }
        if record.gameType == .footballShootingTraining,
           let shootingTitle = ScoreboardRecordActionTitlePolicy.footballShootingTitle(operationCode: action.operationCode) {
            return shootingTitle
        }
        if let title = ScoreboardRecordActionTitlePolicy.tableTennisAdministrativeTitle(
            operationCode: action.operationCode,
            teamName: sideName
        ) {
            return title
        }
        if record.gameType == .guandan,
           let title = ScoreboardRecordActionTitlePolicy.guandanOperationTitle(
               operationCode: action.operationCode,
               teamName: sideName,
               scoreChange: action.scoreChange,
               payload: action.operationPayload
           ) {
            return title
        }
        switch action.type {
        case .matchStarted: return NSLocalizedString("game_started", comment: "")
        case .matchFinished: return NSLocalizedString("game_ended", comment: "")
        case .scoreChanged:
            if let sideName, let delta = action.scoreChange { return "\(sideName) \(delta >= 0 ? "+" : "")\(delta)" }
            return NSLocalizedString("record_score_changed", value: "比分变化", comment: "")
        case .setFinished: return NSLocalizedString("record_set_finished", value: "本局结束", comment: "")
        case .roundFinished: return NSLocalizedString("record_round_finished", value: "本回合结束", comment: "")
        case .periodFinished: return NSLocalizedString("record_period_finished", value: "本节结束", comment: "")
        case .undo: return NSLocalizedString("undo", value: "撤销", comment: "")
        case .reset: return NSLocalizedString("reset", value: "重置", comment: "")
        case .sideChanged: return NSLocalizedString("change_sides", value: "换边", comment: "")
        case .serveChanged: return NSLocalizedString("record_serve_changed", value: "交换发球", comment: "")
        case .foul: return NSLocalizedString("foul", value: "犯规", comment: "")
        case .timeout: return NSLocalizedString("timeout", value: "暂停", comment: "")
        case .stateChanged: return NSLocalizedString("record_state_changed", value: "状态变化", comment: "")
        }
    }

    private func actionTime(
        _ action: DetailedScoreAction,
        index: Int,
        start: Date,
        record: ScoreboardRecord
    ) -> String {
        if let minute = footballGoalMinute(action, record: record) {
            return minute
        }
        return relativeActionTime(
            epochMilliseconds: action.epochMilliseconds,
            index: index,
            start: start
        )
    }

    /// Football goals show the match minute ("53′" / "45+2′") like Android and
    /// HarmonyOS; everything else keeps the relative timestamp.
    private func footballGoalMinute(
        _ action: DetailedScoreAction,
        record: ScoreboardRecord
    ) -> String? {
        guard record.gameType == .football || record.gameType == .football5v5,
              action.type == .scoreChanged || action.footballEvent != nil,
              action.footballElapsedSeconds != nil else {
            return nil
        }
        return FootballGoalMinute.label(
            isFiveAside: record.gameType == .football5v5,
            halfLengthSeconds: footballHalfLengthSeconds(record),
            period: action.footballPeriod,
            elapsedSeconds: action.footballElapsedSeconds
        )
    }

    private func footballHalfLengthSeconds(_ record: ScoreboardRecord) -> Int? {
        guard let raw = record.mergedProjectConfiguration["footballHalfLengthSeconds"]?.value else {
            return nil
        }
        if let value = raw as? Int { return value }
        if let value = raw as? Double { return Int(value) }
        if let value = raw as? String { return Int(value) }
        return nil
    }

    private func relativeActionTime(
        epochMilliseconds: Int64?,
        index: Int,
        start: Date
    ) -> String {
        guard let milliseconds = epochMilliseconds else { return "#\(index + 1)" }
        let elapsed = max(0, Double(milliseconds) / 1_000 - start.timeIntervalSince1970)
        return String(format: "%02d:%02d", Int(elapsed) / 60, Int(elapsed) % 60)
    }

    @ViewBuilder
    private func replaySetupDialog(
        for record: ScoreboardRecord,
        maxDialogHeight: CGFloat,
        onCancel: @escaping () -> Void
    ) -> some View {
        let setup = cloudRecord.flatMap { PersonalCloudRecordDecoder.replaySetup(record, envelope: $0, identity: recordIdentity) }
            ?? ScoreboardRecordConfiguration.setup(from: record)
        Group {
            if record.gameType == .basketballTraining {
                ShotTrainingSetupDialogView(
                    maxDialogHeight: maxDialogHeight,
                    initialMode: ShotTrainingMode(rawValue: setup.basketballTrainingScoringMode ?? "") ?? .fixed1,
                    allowsStartOnWatch: true,
                    onConfirm: startReplay,
                    onCancel: onCancel
                )
            } else if record.gameType == .footballShootingTraining {
                FootballShootingSetupDialogView(
                    maxDialogHeight: maxDialogHeight,
                    initialMode: FootballShootingMode(rawValue: setup.footballShootingTrainingScoringMode ?? "") ?? .penalty,
                    onConfirm: startReplay,
                    onCancel: onCancel
                )
            } else if record.gameType == .nineBall {
                NineBallSetupDialogView(
                    initialSetup: setup,
                    maxDialogHeight: maxDialogHeight,
                    onConfirm: startReplay,
                    onCancel: onCancel
                )
            } else if [.multiScoreboard, .doudizhu, .uno, .guandan, .shengji, .simpleScore].contains(record.gameType) {
                MultiScoreSetupDialogView(
                    gameType: record.gameType,
                    defaultPlayerCount: setup.playerCount ?? 4,
                    initialPlayerNames: setup.playerNames ?? [],
                    defaultTeam1Name: setup.team1Name,
                    defaultTeam2Name: setup.team2Name,
                    initialTargetScore: setup.targetScore ?? 500,
                    initialSetup: setup,
                    titleEmoji: record.gameType.icon,
                    titleKey: localizationKey(for: record.gameType),
                    titleFallback: record.gameType.displayName,
                    maxDialogHeight: maxDialogHeight,
                    onConfirm: startReplay,
                    onCancel: onCancel
                )
            } else {
                SportsSetupDialogView(
                    gameType: record.gameType,
                    defaultTeam1Name: setup.team1Name,
                    defaultTeam2Name: setup.team2Name,
                    initialMaxSets: setup.maxSets,
                    initialPointsPerSet: setup.pointsPerSet,
                    initialTieBreakPoints: setup.tieBreakPoints,
                    initialSetup: setup,
                    maxDialogHeight: maxDialogHeight,
                    onConfirm: startReplay,
                    onCancel: onCancel
                )
            }
        }
    }

    private func handleReplay(_ record: ScoreboardRecord, presentation: ScoreboardRecordPresentation) {
        guard canAccessRecord else { loadRecord(); return }
        AppAnalytics.track(.scoreboardAction, parameters: [
            .gameType: .string(record.gameType.analyticsIdentifier),
            .actionName: .string("play_again"),
            .entryPoint: .string(AnalyticsEntryPoint.recordReplay.rawValue)
        ])
        replaySetupRequest = ReplaySetupRequest(record: record)
    }

    private func startReplay(_ setup: SportsSetupResult) {
        guard let record, canAccessRecord else { return }
        replaySetupRequest = nil
        DispatchQueue.main.async {
            guard canAccessRecord else { return }
            launchRequest = LaunchRequest(
                gameType: record.gameType,
                setup: setup
            )
        }
    }

    private func localizationKey(for gameType: GameType) -> String {
        switch gameType {
        case .doudizhu: return "game_doudizhu"
        case .uno: return "game_uno"
        case .guandan: return "game_guandan"
        case .shengji: return "game_shengji"
        case .simpleScore: return "game_simple_score"
        default: return "game_multi_scoreboard"
        }
    }

    private func loadRecord() {
        selectedTrendTabID = nil
        selectedDetailSectionID = nil
        draftSessionId = nil
        roundLedger = nil
        isReadOnlyDraft = false
        showingMatchEndDialog = false
        guard canAccessRecord else {
            record = nil; replaySetupRequest = nil; launchRequest = nil
            showingScoreCorrection = false; showingDeleteConfirm = false
            noteSheetMode = .none; shareErrorMessage = nil
            return
        }
        if let cloudRecord {
            record = decodedCloudRecord
        } else if let historical = ScoreboardRecordManager.shared.getRecordById(recordId) {
            record = historical
        } else if let draft = ResumeDraftRecordLoader.load(recordID: recordId) {
            record = draft.record
            draftSessionId = draft.sessionId
            isReadOnlyDraft = draft.readOnly
        } else {
            record = nil
        }
        roundLedger = record.flatMap { MultiScoreRecordDetailBuilder.roundLedger(record: $0) }
        guard let record, !didTrackRecordView else { return }
        didTrackRecordView = true
        AppAnalytics.track(.recordAction, parameters: [
            .actionName: .string("view"),
            .recordType: .string(record.gameType == .multiScoreboard ? "multiscore" : "scoreboard"),
            .gameType: .string(record.gameType.analyticsIdentifier),
            .sourceSurface: .string(record.isSyncedFromWatch ? AnalyticsSourceSurface.watch.rawValue : AnalyticsSourceSurface.phone.rawValue)
        ])
    }

    private func deleteRecord() {
        guard canAccessRecord else { loadRecord(); return }
        if let cloudRecord {
            privateRecords.markDeleted(recordKey: cloudRecord.recordKey, libraryId: cloudRecord.libraryId)
            dismiss()
            return
        }
        guard ScoreboardRecordManager.shared.deleteRecord(recordId) else { return }
        ScoreboardRecordsViewModel.shared.refreshRecords()
        dismiss()
    }

    private func prepareShare() {
        guard let record, canAccessRecord, !shareController.isSharing else { return }
        shareErrorMessage = nil
        shareController.share(
            recordID: record.id,
            record: record,
            gameType: record.gameType,
            source: .recordDetail,
            anchorRect: shareAnchorRect
        ) { outcome, message in
            if outcome == .failed || outcome == .recordNotReady {
                shareErrorMessage = message
            }
        }
    }
}

private struct ScoreTrendChart: View {
    let tab: ScoreboardRecordTrendTab
    let leftName: String
    let rightName: String
    var leftLines: [String] = []
    var rightLines: [String] = []

    // Mirrors Android RecordTrendChart colors: home=red, away=blue.
    // 蓝色直接取 systemBlue（浅 #007AFF / 深 #0A84FF），与安卓双值一致，无需手写分支。
    private var trendRed: Color { Color(red: 1, green: 0x3B / 255, blue: 0x30 / 255) }
    private var trendBlue: Color { Color(uiColor: .systemBlue) }

    var body: some View {
        VStack(spacing: 8) {
            Canvas { context, size in
                let points = tab.points
                let maxScore = max(1, points.flatMap { [$0.left, $0.right] }.max() ?? 1)
                let xAxisHeight: CGFloat = 16
                let plotHeight = max(1, size.height - xAxisHeight)
                let plotSize = CGSize(width: size.width, height: plotHeight)
                draw(team: \.left, color: trendRed, maxScore: maxScore, context: &context, size: plotSize)
                draw(team: \.right, color: trendBlue, maxScore: maxScore, context: &context, size: plotSize)
                let xPositions = ScoreboardTrendChartGeometry.xPositions(
                    pointCount: points.count,
                    width: size.width
                )
                let labelY = plotHeight + xAxisHeight / 2
                for index in ScoreboardTrendChartGeometry.xAxisLabelIndices(pointCount: points.count)
                where xPositions.indices.contains(index) {
                    let label = Text("\(index)")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                    context.draw(label, at: CGPoint(x: xPositions[index], y: labelY), anchor: .center)
                }
            }
            HStack(spacing: 12) {
                legendItem(lines: leftLines.isEmpty ? [leftName] : leftLines, color: trendRed)
                legendItem(lines: rightLines.isEmpty ? [rightName] : rightLines, color: trendBlue)
            }
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Theme.textPrimary.opacity(0.05),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
        }
    }

    private func legendItem(lines: [String], color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "circle.fill")
                .font(.system(size: 8))
                .foregroundStyle(color)
            if lines.count == 2 {
                Text(lines[0]).lineLimit(1).truncationMode(.tail)
                Text("/").foregroundStyle(Theme.textSecondary)
                Text(lines[1]).lineLimit(1).truncationMode(.tail)
            } else {
                Text(lines.first ?? "").lineLimit(1).truncationMode(.tail)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func draw(team: KeyPath<ScoreboardRecordTrendPoint, Int>, color: Color, maxScore: Int, context: inout GraphicsContext, size: CGSize) {
        let points = tab.points
        let xPositions = ScoreboardTrendChartGeometry.xPositions(
            pointCount: points.count,
            width: size.width
        )
        guard points.count >= 2, xPositions.count == points.count else { return }

        var previous: CGPoint?
        for (index, point) in points.enumerated() {
            let score = max(0, min(point[keyPath: team], maxScore))
            let plotted = CGPoint(
                x: xPositions[index],
                y: ScoreboardTrendChartGeometry.yPosition(
                    score: score,
                    maxScore: maxScore,
                    plotHeight: size.height
                )
            )
            if let previous {
                // 对齐安卓 drawSeries：逐段 drawLine + 圆头，保证直线段与斜线段粗细一致。
                var segment = Path()
                segment.move(to: previous)
                segment.addLine(to: plotted)
                context.stroke(segment, with: .color(color), style: .init(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            previous = plotted
        }
    }
}

#if DEBUG
/// Captures the production trend chart with the same record and translated labels.
struct MarketingTrendScreenshotFixtureView: View {
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Theme.backgroundColor
                if let record = ScoreboardRecordManager.shared.getRecordById("ui-fixture-pingpong"),
                   let tab = ScoreboardRecordPresentation(record: record).trendTabs.first {
                    VStack(spacing: 12) {
                        HStack {
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 2).fill(Theme.primary).frame(width: 3, height: 12)
                                Text(NSLocalizedString("score_trend", value: "Score Trend", comment: ""))
                                    .font(.subheadline.weight(.medium))
                            }
                            Spacer()
                            Text(tab.title).font(.subheadline).foregroundStyle(Theme.accentForeground)
                        }
                        ScoreTrendChart(tab: tab, leftName: record.team1Name, rightName: record.team2Name)
                            .frame(height: 190)
                    }
                    .padding(Theme.padding)
                    .frame(width: geometry.size.width - 32, height: 260)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .ignoresSafeArea()
    }
}
#endif
