import SwiftUI

// MARK: - 球类 v1 更正

/// 已生效赛果的原地更正表单：只编辑总比分与逐局比分，规则、时间、阵容保持只读。
/// 复用补记赛果的 `GroupResultScoreControls` 校验与键盘行为。
struct GroupResultCorrectionSheet: View {
    let result: GroupResult
    var onSaved: (GroupResult) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var store = GroupStore.shared
    @State private var current: GroupResult
    @State private var draft: GroupResultEntryDraft
    @State private var busy = false
    @State private var error: String?

    init(result: GroupResult, onSaved: @escaping (GroupResult) -> Void) {
        self.result = result; self.onSaved = onSaved
        _current = State(initialValue: result)
        var entry = GroupResultEntryDraft()
        entry.total = .init(a: String(result.setScore.a), b: String(result.setScore.b))
        entry.sets = (result.sets ?? []).map { .init(a: String($0.a), b: String($0.b)) }
        entry.detailsExpanded = !(result.sets ?? []).isEmpty
        entry.manualExpanded = true
        _draft = State(initialValue: entry)
    }

    private var rules: GroupMatchRules? { current.rules }
    private var groupActive: Bool { store.cache.details[current.groupId]?.group.isActive == true }
    private var available: Bool {
        GroupResultCorrection.isAvailable(current, groupActive: groupActive, writable: store.enabled,
                                          authenticated: SessionStore.shared.isAuthenticated)
    }
    private var changed: Bool {
        guard let score = draft.score else { return false }
        let details = draft.details
        return score != current.setScore || details != current.sets
    }
    private var canSave: Bool {
        guard available, let rules, !busy, !store.cached else { return false }
        return changed && draft.isValid(rules)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.md) {
                    GroupSurface {
                        VStack(alignment: .leading, spacing: Theme.sm) {
                            Text(current.date.formatted(date: .abbreviated, time: .shortened))
                                .font(GroupTypography.caption).foregroundStyle(Theme.textSecondary)
                            Text("\(current.setScore.a) : \(current.setScore.b)")
                                .font(.title2.monospacedDigit())
                            Text(groupText("match_score", "Match score"))
                                .font(.system(size: Theme.fontBody2, weight: .medium))
                                .padding(.top, Theme.xs)
                            if let rules {
                                GroupResultScoreControls(draft: $draft, rules: rules)
                            }
                        }
                    }
                    if let error {
                        GroupNotice(text: error)
                        Button(groupText("reload_version", "Load latest version")) { Task { await reload() } }
                            .buttonStyle(GroupAlignedActionStyle(secondary: true)).disabled(busy)
                    }
                }
                .padding(Theme.padding).frame(maxWidth: 680).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.backgroundColor)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                GroupAlignedFooter {
                    Button(NSLocalizedString("save", value: "Save", comment: "")) { save() }
                        .buttonStyle(GroupAlignedActionStyle()).disabled(!canSave)
                        .accessibilityIdentifier("group_result_correction_save")
                }
            }
            .navigationTitle(groupText("repair_upload", "Correct result"))
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(busy)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { ModalCloseButton { dismiss() }.disabled(busy) }
            }
            .onChange(of: draft.detailsExpanded) { _, value in if value, let rules { draft.reconcileDetails(rules) } }
            .onChange(of: draft.total) { _, _ in if let rules { draft.reconcileDetails(rules) } }
            .accessibilityIdentifier("group_result_correction")
        }
    }

    private func save() {
        guard canSave, let score = draft.score else { return }
        busy = true; error = nil
        let body = GroupResultCorrection.body(score: score, sets: draft.details)
        Task {
            defer { busy = false }
            var updated: GroupResult?
            let success = await store.perform {
                updated = try await store.repository.correctResult(groupID: current.groupId, resultID: current.id,
                                                                   body: body, revision: current.revision)
            }
            if success, let updated {
                await store.resultDidChange(updated)
                onSaved(updated)
                dismiss()
            } else {
                error = store.error
            }
        }
    }

    /// 409 REVISION_CONFLICT 后取最新版本重新预填，而不是让用户带着旧 revision 反复重试。
    private func reload() async {
        guard let account = store.accountID else { return }
        let revision = store.identityRevision
        busy = true; defer { busy = false }
        do {
            let loaded: GroupResult = try await store.repository.read("/\(current.groupId)/results/\(current.id)")
            guard store.matchesIdentity(account, revision: revision) else { return }
            current = loaded
            var entry = GroupResultEntryDraft()
            entry.total = .init(a: String(loaded.setScore.a), b: String(loaded.setScore.b))
            entry.sets = (loaded.sets ?? []).map { .init(a: String($0.a), b: String($0.b)) }
            entry.detailsExpanded = !(loaded.sets ?? []).isEmpty
            entry.manualExpanded = true
            draft = entry
            error = nil
        } catch {
            if store.matchesIdentity(account, revision: revision) { self.error = groupErrorMessage(error) }
        }
    }
}

// MARK: - 台球 v2 更正

/// 台球已生效赛果更正：只改已有计分结果（逐人得分 / 已完成局数 / 是否提前结束），
/// 规则、场次、时间、阵容一律不可改；校验沿用 `GroupBilliardsResult.validate`。
struct GroupBilliardsResultCorrectionSheet: View {
    let row: GroupBilliardsRow
    var onSaved: (GroupBilliardsRow) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var store = GroupStore.shared
    @State private var current: GroupBilliardsRow
    @State private var scores: [String]
    @State private var racks: String
    @State private var early: Bool
    @State private var scoreSeat: BilliardsScoreSeat?
    @State private var busy = false
    @State private var error: String?

    init(row: GroupBilliardsRow, onSaved: @escaping (GroupBilliardsRow) -> Void) {
        self.row = row; self.onSaved = onSaved
        _current = State(initialValue: row)
        _scores = State(initialValue: Self.values(row))
        _racks = State(initialValue: String(row.result.completedRacks ?? 0))
        _early = State(initialValue: row.result.completion == "early_stop")
    }

    private static func values(_ row: GroupBilliardsRow) -> [String] {
        let ordered = row.result.scores.sorted { $0.participantId < $1.participantId }
        return (0..<max(1, row.rules.playerCount)).map { index in
            ordered.indices.contains(index) ? String(ordered[index].points) : "0"
        }
    }

    private var variant: GroupBilliardsVariant? { current.rules.knownVariant }
    private var count: Int { max(1, current.rules.playerCount) }
    private var participants: [GroupBilliardsSeat] {
        current.participants.sorted { $0.participant.position < $1.participant.position }
    }
    private var groupActive: Bool { store.cache.details[current.groupId]?.group.isActive == true }
    private var available: Bool {
        GroupResultCorrection.isAvailable(current, groupActive: groupActive, writable: store.enabled,
                                          authenticated: SessionStore.shared.isAuthenticated)
    }
    private func name(_ index: Int) -> String {
        guard participants.indices.contains(index) else { return "P\(index + 1)" }
        let stored = participants[index].displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return stored.isEmpty ? participants[index].memberId : stored
    }

    private func makeResult() throws -> GroupBilliardsResult {
        var points: [GroupBilliardsScore] = []
        for index in 0..<count {
            let text = scores.indices.contains(index) ? scores[index].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            guard !text.isEmpty, let value = Int(text) else { throw GroupBilliardsError.result }
            points.append(.init(participantId: "p\(index)", points: value))
        }
        let pair = GroupScore(a: points[0].points, b: points.count > 1 ? points[1].points : 0)
        var frames: [GroupScore]? = nil
        if variant == GroupBilliardsVariant.snooker { frames = GroupResultCorrection.frames(keeping: current.result.frames, score: pair) }
        let value = GroupBilliardsResult(resultKind: variant?.resultKind ?? current.result.resultKind,
                                         completion: early ? "early_stop" : "completed", scores: points,
                                         completedRacks: variant == GroupBilliardsVariant.tournament ? Int(racks) : nil,
                                         frames: frames)
        try value.validate(rules: current.rules)
        return value
    }

    private var hasEdits: Bool {
        scores != Self.values(current)
            || racks != String(current.result.completedRacks ?? 0)
            || early != (current.result.completion == "early_stop")
    }

    private var validationMessage: String? {
        guard hasEdits, !busy else { return nil }
        do { _ = try makeResult(); return nil }
        catch { return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
    }

    private var canSave: Bool {
        guard available, !busy, !store.cached, let value = try? makeResult() else { return false }
        return value != current.result
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.md) {
                    GroupSurface {
                        VStack(alignment: .leading, spacing: Theme.sm) {
                            Text(variant?.title ?? billiardsText("unsupported"))
                                .font(GroupTypography.body.weight(.semibold))
                            ForEach(0..<count, id: \.self) { index in
                                HStack(spacing: Theme.sm) {
                                    Text(name(index)).font(GroupTypography.body).lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    if variant == .folk { folkScoreButton(index) } else { scoreField(index) }
                                }
                            }
                            if variant == .folk {
                                Text(String(format: billiardsText("net_total"), netTotal))
                                    .font(GroupTypography.caption)
                                    .foregroundStyle(netTotal == 0 ? Theme.textSecondary : Theme.destructiveText)
                            }
                            if variant == .tournament {
                                HStack(spacing: Theme.sm) {
                                    Text(billiardsText("completed_racks")).font(GroupTypography.body)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    TextField("0", text: $racks).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                                        .font(GroupTypography.body).padding(.horizontal, Theme.sm).frame(maxWidth: 96, minHeight: 40)
                                        .billiardsControl(radius: 10)
                                        .accessibilityIdentifier("group_result_correction_racks")
                                }
                            }
                            if let variant, ![.folk, .standard].contains(variant) {
                                Toggle(billiardsText("early_stop"), isOn: $early)
                                    .font(GroupTypography.body).tint(Theme.primary)
                                    .trailingSwitchClearance()
                            }
                        }
                    }
                    if let validationMessage { GroupNotice(text: validationMessage) }
                    if let error {
                        GroupNotice(text: error)
                        Button(groupText("reload_version", "Load latest version")) { Task { await reload() } }
                            .buttonStyle(GroupAlignedActionStyle(secondary: true)).disabled(busy)
                    }
                }
                .padding(Theme.padding).frame(maxWidth: 680).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.backgroundColor)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                GroupAlignedFooter {
                    Button(NSLocalizedString("save", value: "Save", comment: "")) { save() }
                        .buttonStyle(GroupAlignedActionStyle()).disabled(!canSave)
                        .accessibilityIdentifier("group_result_correction_save")
                }
            }
            .navigationTitle(groupText("repair_upload", "Correct result"))
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(busy)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { ModalCloseButton { dismiss() }.disabled(busy) }
            }
            .sheet(item: $scoreSeat) { seat in
                BilliardsScorePanel(name: name(seat.id), score: binding(seat.id))
            }
            .accessibilityIdentifier("group_result_correction")
        }
    }

    private var netTotal: Int {
        (0..<count).reduce(0) { $0 + (scores.indices.contains($1) ? (Int(scores[$1]) ?? 0) : 0) }
    }

    private func binding(_ index: Int) -> Binding<String> {
        Binding(get: { scores.indices.contains(index) ? scores[index] : "0" },
                set: { if scores.indices.contains(index) { scores[index] = $0 } })
    }

    private func scoreField(_ index: Int) -> some View {
        TextField("0", text: binding(index)).keyboardType(.numberPad)
            .multilineTextAlignment(.trailing).font(GroupTypography.body)
            .padding(.horizontal, Theme.sm).frame(maxWidth: 96, minHeight: 40)
            .billiardsControl(radius: 10)
            .accessibilityIdentifier("group_result_correction_score_\(index)")
    }

    private func folkScoreButton(_ index: Int) -> some View {
        let value = Int(scores.indices.contains(index) ? scores[index] : "") ?? 0
        return Button { scoreSeat = .init(id: index) } label: {
            Text(scores.indices.contains(index) && scores[index].isEmpty ? "—" : (value > 0 ? "+\(value)" : "\(value)"))
                .font(GroupTypography.body.monospacedDigit())
                .padding(.horizontal, Theme.sm).frame(minWidth: 96, minHeight: 44)
                .billiardsControl()
        }.buttonStyle(.plain).disabled(busy)
            .accessibilityLabel(name(index) + " · " + billiardsText("score"))
            .accessibilityIdentifier("group_result_correction_score_\(index)")
    }

    private func save() {
        guard canSave, let value = try? makeResult() else { return }
        busy = true; error = nil
        Task {
            defer { busy = false }
            var updated: GroupBilliardsRow?
            let success = await store.perform {
                updated = try await store.repository.correctBilliardsResult(groupID: current.groupId, resultID: current.id,
                                                                           result: value, revision: current.revision)
            }
            if success, let updated {
                await store.billiardsResultDidChange(updated)
                onSaved(updated)
                dismiss()
            } else {
                error = store.error
            }
        }
    }

    private func reload() async {
        guard let account = store.accountID else { return }
        let revision = store.identityRevision
        busy = true; defer { busy = false }
        do {
            let loaded: GroupBilliardsRow = try await store.repository.read("/\(current.groupId)/results/\(current.id)")
            guard store.matchesIdentity(account, revision: revision) else { return }
            current = loaded
            scores = Self.values(loaded)
            racks = String(loaded.result.completedRacks ?? 0)
            early = loaded.result.completion == "early_stop"
            error = nil
        } catch {
            if store.matchesIdentity(account, revision: revision) { self.error = groupErrorMessage(error) }
        }
    }
}
