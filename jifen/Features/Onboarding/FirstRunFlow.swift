import LinkCore
import SwiftUI

struct FirstRunFlow: View {
    @State private var showBinding = false
    @State private var showLogin = false
    @AppStorage(FirstRunPolicy.stateKey) private var launchState = ""
    @State private var step = 1
    @State private var picked: [GameType] = []
    @State private var saving = false
    @State private var saveError = false
    @State private var entered = Date()
    private let games = FirstRunPolicy.catalog

    @Environment(PhoneWatchLinkService.self) private var link
    @Environment(SessionStore.self) private var session
    @State private var match = PracticeMatch(.badminton)
    @State private var history: [PracticeMatch] = []
    private var game: GameType { picked.first ?? .badminton }

    // Other catalogs still contain English placeholders for the four guest_purchase keys.
    private var hasGuestCopy: Bool {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        return language == "en" || language.hasPrefix("zh")
    }

    init() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITestPreviewFinalPage") {
            _step = State(initialValue: 3)
            let requested = UserDefaults.standard.string(forKey: "UITestPreviewSport")
            let selected = FirstRunPolicy.catalog.first { $0.rawValue == requested } ?? .badminton
            _picked = State(initialValue: [selected])
            _match = State(initialValue: PracticeMatch(selected))
        }
        #endif
    }

    private var watch: Bool {
        guard AppFeatureFlags.isWatchLinkSupportedOnCurrentDevice,
              AppFeatureFlags.isWatchLinkSupportedProject(game) else { return false }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITestFirstRunWatch") {
            return true
        }
        #endif
        let status = link.connectivityStatus
        return AppFeatureFlags.watchLinkEntryEnabled
            && status.isSupported && status.isActivated && status.isPaired
            && status.isWatchAppInstalled && status.isReachable
    }

    var body: some View {
        NavigationStack {
            if step == 3 {
                MembershipView(onVerifiedPurchase: purchased, onClose: { finish("skip") },
                               onboardingBoard: PracticeDevices(match: match, game: game, watch: watch),
                               onBack: { move(2, "back") })
            } else {
                VStack(spacing: 10) {
                    HStack {
                        Button {
                            VibrationManager.shared.vibrateLight()
                            move(1, "back")
                        } label: {
                            Image(systemName: "chevron.backward").frame(width: 52, height: 44)
                        }.opacity(step == 1 ? 0 : 1).disabled(step == 1).accessibilityLabel(Text("back"))
                        Spacer()
                        FirstRunProgress(step: step)
                        Spacer()
                        Button("onboarding_skip") {
                            VibrationManager.shared.vibrateLight()
                            finish("skip")
                        }.frame(minWidth: 52, minHeight: 44).accessibilityIdentifier("onboarding_skip")
                    }
                    ScrollView {
                        if step == 1 { picker }
                        else {
                            FirstRunPractice(game: game, match: $match, history: $history)
                        }
                    }.id(step)
                    Button {
                        VibrationManager.shared.vibrateLight()
                        if step == 2 && session.isVIP { finish("member") }
                        else { move(step + 1, "continue") }
                    } label: {
                        Text("continue").font(.headline).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(Theme.accentColor, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain).disabled(picked.isEmpty).opacity(picked.isEmpty ? 0.45 : 1)
                        .accessibilityIdentifier("onboarding_continue")
                }
                .padding(.horizontal, 20).padding(.bottom, Theme.sm).frame(maxWidth: 600)
                .frame(maxWidth: .infinity).background(Theme.backgroundColor)
                .onChange(of: game) { _, newGame in
                    match = PracticeMatch(newGame)
                    history = []
                }
            }
        }
        .disabled(saving)
        .task {
            track("view")
            await StoreKitPurchaseManager.shared.refreshLocalEntitlement()
        }
        .alert(Text(LocalizedStringKey(hasGuestCopy ? "guest_purchase_success" : "membership_title")), isPresented: $showBinding) {
            Button(hasGuestCopy ? "guest_purchase_bind" : "account_login_title") { showLogin = true }
            Button(hasGuestCopy ? "guest_purchase_later" : "continue", role: .cancel) { finish("paid") }
        } message: { Text(LocalizedStringKey(hasGuestCopy ? "guest_purchase_success_message" : "membership_purchase_success_signed_out")) }
        .sheet(isPresented: $showLogin, onDismiss: { finish("paid") }) { AccountLoginSheet() }
        .alert(Text("scoreboard_save_failed"), isPresented: $saveError) { Button("confirm") {} }
    }

    private func purchased() {
        switch OnboardingPurchaseFlowPolicy.decide(isAuthenticated: session.isAuthenticated,
                                                   entitlementActive: StoreKitPurchaseManager.shared.hasLocalEntitlement) {
        case .completePaid: finish("paid")
        case .promptSignInLink: showBinding = true
        }
    }

    private var picker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("onboarding_pick").font(.title.bold())
            Text("onboarding_quick_picks").font(.subheadline).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92))], spacing: 10) {
                ForEach(games, id: \.self) { game in
                    let index = picked.firstIndex(of: game)
                    Button {
                        VibrationManager.shared.vibrateLight()
                        if let index { picked.remove(at: index) } else { picked.append(game) }
                        track(index == nil ? "sport_select" : "sport_remove", game: game)
                    } label: {
                        VStack(spacing: 6) {
                            AppCatalogIcon(gameType: game, size: 46)
                            Text(game.displayName).font(.footnote.weight(.medium)).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 92)
                        .background(index == nil ? Color.secondary.opacity(0.08) : Theme.accentColor.opacity(0.15),
                                    in: RoundedRectangle(cornerRadius: 12))
                        .overlay(alignment: .topTrailing) {
                            if let index { Text("\(index + 1)").font(.caption.bold()).padding(5).foregroundStyle(Theme.accentForeground) }
                        }
                    }.buttonStyle(.plain).accessibilityAddTraits(index == nil ? [] : .isSelected)
                        .accessibilityIdentifier("onboarding_sport_" + game.rawValue)
                }
            }
        }
    }

    private func track(_ action: String, game: GameType? = nil) {
        var data: AnalyticsParameters = [.actionName: .string(action), .itemID: .string(String(step)),
            .elapsedMS: .int(Int(Date().timeIntervalSince(entered) * 1000)), .participantCount: .int(picked.count)]
        if let game { data[.gameType] = .string(game.rawValue) }
        AppAnalytics.track(.onboardingFlow, parameters: data)
    }

    private func move(_ next: Int, _ action: String) {
        track(action)
        entered = Date()
        step = next
        track("view")
    }

    private func finish(_ reason: String) {
        guard !saving else { return }
        saving = true
        Task {
            do {
                let defaults = UserDefaults.standard
                if !picked.isEmpty {
                    let quick = QuickStartConfigManager.shared
                    let slots = FirstRunPolicy.slots(for: picked, base: quick.quickStartConfig)
                    if slots.count >= 2, defaults.object(forKey: "quickStartConfig") == nil {
                        try await quick.setSports(primary: slots[0], secondary: slots[1], tertiary: slots.dropFirst(2).first)
                    }
                    defaults.set(picked.map(\.rawValue), forKey: FirstRunPolicy.sportsKey)
                }
                track(reason)
                FirstRunPolicy.finishedThisLaunch = true
                launchState = "completed"
            } catch { saving = false; saveError = true }
        }
    }
}

struct FirstRunProgress: View {
    let step: Int
    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...3, id: \.self) { n in
                Capsule().fill(n <= step ? Theme.accentColor : Color.secondary.opacity(0.2))
                    .frame(width: 23, height: 4)
            }
        }.accessibilityHidden(true)
    }
}
