import SwiftUI

struct GroupPreviewReportView: View {
    var groupNo: String
    var body: some View { GroupEvidenceReportSheet(groupNo: groupNo) }
}

struct GroupExistingUploadResultView: View {
    var upload: GroupPendingUpload
    @State private var matches: [GroupResult] = []
    @State private var error: String?
    @State private var loaded = false
    var body: some View {
        List {
            if !matches.isEmpty {
                Section { ForEach(matches) { GroupResultLink(result: $0, showDisclosure: false) } }
            }
            if let error {
                GroupNotice(text: error)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if !loaded {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if loaded && matches.isEmpty && error == nil {
                Text(groupText("no_results", "No matching results yet."))
                    .foregroundStyle(Theme.textSecondary)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }.expandedPhonePageContent(existingHorizontalInset: Theme.padding).background(Theme.backgroundColor).navigationTitle(groupText("match_detail", "Match details")).groupAccountBoundary().task {
            let store = GroupStore.shared; let revision = store.identityRevision
            let canApply = { !Task.isCancelled && store.matchesIdentity(upload.accountID, revision: revision) }
            defer { if canApply() { loaded = true } }
            do {
                if let id = upload.existingResultID {
                    let row: GroupResult = try await store.repository.read("/\(upload.groupID)/results/\(id)")
                    if canApply() { matches = [row] }
                    return
                }
                let rows: [GroupResult] = try await store.repository.allPages("/\(upload.groupID)/results")
                if canApply() { matches = rows.filter { $0.gameId == upload.body.gameId || $0.id == upload.existingResultID } }
            } catch { if canApply() { self.error = groupErrorMessage(error) } }
        }
    }
}
