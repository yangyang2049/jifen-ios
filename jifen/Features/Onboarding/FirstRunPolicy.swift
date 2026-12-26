import Foundation
import SwiftUI

enum FirstRunPolicy {
    @MainActor static var finishedThisLaunch = false
    static let stateKey = "onboarding_v4_state"
    static let sportsKey = "onboarding_preferred_sports"
    static let welcomeKey = "onboarding_member_welcome"
    static let pendingPurchaseKey = "onboarding_apple_purchase"

    static func prepare(defaults: UserDefaults = .standard) {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITestFirstRun") {
            return defaults.set("pending", forKey: stateKey)
        }
        guard AppTestRuntime.mode == .application else { return }
        #endif
        guard defaults.string(forKey: stateKey) == nil else { return }
        // Called before startup writes this version's consent and launch counters.
        let used = defaults.object(forKey: LegalConsent.acceptedVersionKey) != nil
            || defaults.object(forKey: "quickStartConfig") != nil
            || defaults.integer(forKey: "app_review_launch_count") > 0
        defaults.set(used ? "completed" : "pending", forKey: stateKey)
    }

    static var catalog: [GameType] {
        orderedGames(GameCatalog.newGameDialogGameTypes, localization: Bundle.main.preferredLocalizations.first ?? "en")
    }

    static func orderedGames(_ available: [GameType], localization: String) -> [GameType] {
        let visible = available.filter { $0 != .basketballTraining }
        guard Locale(identifier: localization).language.languageCode?.identifier == "zh" else { return visible }
        let featured: [GameType] = [
            .pingpong, .badminton, .basketball,
            .tennis, .pickleball, .football,
            .volleyball, .eightBall, .nineBall, .billiards
        ]
        let later: [GameType] = [.shuttlecock, .squash, .softTennis, .padel]
        var ordered = featured.filter(visible.contains) + visible.filter { !featured.contains($0) && !later.contains($0) }
        let insertion = ordered.firstIndex(of: .multiScoreboard).map { $0 + 1 } ?? ordered.endIndex
        ordered.insert(contentsOf: later.filter(visible.contains), at: insertion)
        return ordered
    }

    static func slots(for selected: [GameType], base: QuickStartConfig) -> [GameType] {
        let defaults = [base.primarySport, base.secondarySport, base.tertiarySport]
        var result: [GameType] = []
        for game in selected + defaults where result.count < 2 && !result.contains(game) { result.append(game) }
        if let third = ([base.tertiarySport] + defaults).first(where: { !result.contains($0) }) {
            result.append(third)
        }
        return result
    }

    struct PendingPurchase: Codable {
        var owner: String
        var productID: String
        var started: Date
    }
    struct MemberWelcome: Codable, Equatable {
        var owner: String
        var opened: Date
        var firstMatchID: String?
    }

    static func startPurchase(_ productID: String) {
        let pending = PendingPurchase(owner: SessionStore.shared.user?.id.mapAccountOwner ?? "guest", productID: productID, started: Date())
        UserDefaults.standard.set(try? JSONEncoder().encode(pending), forKey: pendingPurchaseKey)
    }

    static func confirmPurchase(productID: String, date: Date, now: Date = Date(), defaults: UserDefaults = .standard) {
        guard let data = defaults.data(forKey: pendingPurchaseKey),
              let pending = try? JSONDecoder().decode(PendingPurchase.self, from: data),
              pending.productID == productID, date >= pending.started.addingTimeInterval(-2) else { return }
        let welcome = MemberWelcome(owner: pending.owner, opened: now)
        defaults.set(try? JSONEncoder().encode(welcome), forKey: welcomeKey)
        defaults.removeObject(forKey: pendingPurchaseKey)
    }
}

private extension String {
    var mapAccountOwner: String { "account:" + self }
}

struct FirstRunRoot<Content: View>: View {
    @AppStorage(FirstRunPolicy.stateKey) private var state = ""
    @State private var checked = false
    @State private var deepLink: URL?
    @ViewBuilder var content: () -> Content

    var body: some View {
        if state == "pending" && deepLink == nil && (AppTestRuntime.mode == .application || ProcessInfo.processInfo.arguments.contains("-UITestFirstRun")) {
            Group {
                if checked { FirstRunFlow() }
                else { ProgressView().task {
                    if AppTestRuntime.mode == .application, await AuthTokenStore.shared.authToken() != nil || !ScoreboardRecordManager.shared.getAllRecordSummaries().isEmpty {
                        state = "completed"
                    }
                    checked = true
                } }
            }
            .onOpenURL { route($0) }
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { if let url = $0.webpageURL { route(url) } }
        } else {
            content().environment(\.firstRunInvitationURL, deepLink)
        }
    }

    private func route(_ url: URL) {
        if ProductionWechatAuthProvider.shared.handle(url: url) { return }
        if GroupInvitationLink.groupNumber(from: url, capabilities: GroupStore.shared.capabilities) != nil { deepLink = url }
    }
}

extension EnvironmentValues {
    @Entry var firstRunInvitationURL: URL? = nil
}

struct FirstRunMemberWelcome: View {
    let records: [ScoreboardRecordSummary]
    @Environment(SessionStore.self) private var session
    @AppStorage(FirstRunPolicy.welcomeKey) private var data: Data?
    private var welcome: FirstRunPolicy.MemberWelcome? {
        data.flatMap { try? JSONDecoder().decode(FirstRunPolicy.MemberWelcome.self, from: $0) }
    }
    var body: some View {
        if let welcome {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let expired = context.date.timeIntervalSince(welcome.opened) >= 7 * 86400
                let ownerMatches = welcome.owner == "guest" ? StoreKitPurchaseManager.shared.hasLocalEntitlement :
                    welcome.owner == session.user?.id.mapAccountOwner
                if expired {
                    Color.clear.frame(height: 0).task { if self.welcome == welcome { data = nil } }
                } else if ownerMatches {
                    HStack(spacing: 12) {
                        Image(systemName: "crown.fill").foregroundStyle(Theme.accentForeground)
                        Text("membership_thanks").font(.headline)
                        Spacer()
                        Button { data = nil } label: { Image(systemName: "xmark").frame(width: 36, height: 44) }
                            .accessibilityLabel(Text("close"))
                    }
                    .padding(.horizontal).padding(.vertical, Theme.xs)
                    .background(Theme.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                    .padding(.bottom, Theme.sectionSpacing)
                    .accessibilityIdentifier("onboarding_member_welcome")
                    .onChange(of: records, initial: true) { _, records in
                        guard self.welcome == welcome else { return }
                        let fresh = records.filter { $0.timestamp >= welcome.opened.timeIntervalSince1970 }.map(\.id)
                        let ids = Set(fresh + [welcome.firstMatchID].compactMap { $0 })
                        if ids.count >= 2 { data = nil }
                        else if let first = ids.first, welcome.firstMatchID == nil {
                            var updated = welcome
                            updated.firstMatchID = first
                            data = try? JSONEncoder().encode(updated)
                        }
                    }
                }
            }
        }
    }
}
