import SwiftUI

struct FirstRunFlow: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(FirstRunPolicy.stateKey) private var launchState = ""
    @State private var manager = StoreKitPurchaseManager.shared
    @State private var step = 1
    @State private var picked: [GameType] = []
    @State private var saving = false
    @State private var saveError = false
    @State private var benefitCount = 0
    @State private var entered = Date()
    @State private var showGuestBindingPrompt = false
    @State private var showOnboardingLoginSheet = false
    private let games = FirstRunPolicy.catalog

    private var hasOffer: Bool {
        AppFeatureFlags.accountFeaturesEnabled && !session.isVIP && !manager.products.isEmpty
    }

    var body: some View {
        NavigationStack {
            if step == 5 {
                MembershipView(onVerifiedPurchase: { handleVerifiedPurchase() }, onClose: { finish("free_home") })
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                VibrationManager.shared.vibrateLight()
                                move(4, "back")
                            } label: { Image(systemName: "chevron.backward") }
                                .accessibilityLabel(Text("back"))
                                .disabled(purchaseBusy)
                        }
                    }
            } else {
                VStack(spacing: 14) {
                    HStack {
                        Button {
                            VibrationManager.shared.vibrateLight()
                            move(step - 1, "back")
                        } label: {
                            Image(systemName: "chevron.backward").frame(width: 42, height: 44)
                        }.opacity(step > 1 ? 1 : 0).disabled(step == 1).accessibilityLabel(Text("back"))
                        HStack(spacing: 4) {
                            ForEach(1...4, id: \.self) { segment in
                                Capsule().fill(segment <= step ? Theme.accentColor : Color.secondary.opacity(0.2))
                                    .frame(maxWidth: 34, maxHeight: 4)
                            }
                        }.accessibilityHidden(true)
                        Spacer()
                        Button("onboarding_skip") {
                            VibrationManager.shared.vibrateLight()
                            hasOffer ? move(5, "skip") : finish("skip")
                        }
                            .accessibilityIdentifier("onboarding_skip")
                    }
                    ScrollView {
                        VStack(spacing: 20) {
                            switch step {
                            case 1: welcome
                            case 2: picker
                            case 3: FirstRunPractice(game: picked.first ?? .badminton)
                            default: ready
                            }
                        }.frame(maxWidth: .infinity).padding(.vertical, 16)
                    }
                    Button {
                        VibrationManager.shared.vibrateLight()
                        if step < 4 { move(step + 1, "continue") }
                        else if hasOffer { move(5, "view_plans") }
                        else { finish("free_home") }
                    } label: {
                        Text(step == 1 ? "start" : step == 4 ? (hasOffer ? "membership_title" : "tab_home") : "continue")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(.white)
                            .background(Theme.accentColor, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain).disabled(step == 2 && picked.isEmpty)
                        .opacity(step == 2 && picked.isEmpty ? 0.45 : 1)
                        .accessibilityIdentifier("onboarding_continue")
                }
                .padding(.horizontal, 20).padding(.bottom, 8).frame(maxWidth: 600)
                .frame(maxWidth: .infinity).background(Theme.backgroundColor)
            }
        }
        .disabled(saving)
        .task {
            track("view")
            guard AppFeatureFlags.accountFeaturesEnabled, !session.isVIP else { return }
            await manager.refreshLocalEntitlement()
            guard !session.isVIP else { return }
            await manager.loadProducts()
            AppAnalytics.track(.onboardingOffer, parameters: [.actionName: .string("offer_check"), .result: .string(hasOffer ? "available" : "unavailable")])
        }
        .alert(Text("scoreboard_save_failed"), isPresented: $saveError) { Button("confirm") {} }
        .overlay {
            if showGuestBindingPrompt {
                CustomConfirmDialog(
                    title: NSLocalizedString("guest_purchase_success", value: "会员已开通", comment: ""),
                    message: NSLocalizedString(
                        "guest_purchase_success_message",
                        value: "会员功能已在本机生效。登录绑定后，换设备也能找回权益。",
                        comment: ""
                    ),
                    confirmText: NSLocalizedString("guest_purchase_bind", value: "登录并绑定", comment: ""),
                    cancelText: NSLocalizedString("guest_purchase_later", value: "稍后绑定", comment: ""),
                    confirmColor: Theme.primary,
                    confirmForeground: Theme.textOnPrimary,
                    stacksActionsVertically: true,
                    onConfirm: {
                        showGuestBindingPrompt = false
                        showOnboardingLoginSheet = true
                    },
                    onCancel: {
                        showGuestBindingPrompt = false
                        finish("paid")
                    },
                    onDismiss: {
                        showGuestBindingPrompt = false
                        finish("paid")
                    }
                )
            }
        }
        .sheet(isPresented: $showOnboardingLoginSheet, onDismiss: { finish("paid") }) {
            AccountLoginSheet()
        }
        .onChange(of: session.isAuthenticated) { _, authenticated in
            if authenticated { finish("paid") }
        }
    }

    private func handleVerifiedPurchase() {
        let outcome = OnboardingPurchaseFlowPolicy.decide(
            isAuthenticated: session.isAuthenticated,
            entitlementActive: manager.hasLocalEntitlement
        )
        switch outcome {
        case .completePaid:
            finish("paid")
        case .promptSignInLink:
            showGuestBindingPrompt = true
        }
    }

    private var purchaseBusy: Bool { if case .purchasing = manager.state { return true }; return false }

    private var welcome: some View {
        VStack(spacing: 22) {
            Image("AppLogo").resizable().scaledToFit().frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 22))
            Text("app_name").font(.largeTitle.bold())
            Text("onboarding_intro").foregroundStyle(.secondary).multilineTextAlignment(.center)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 12) {
                ForEach(Array(games.prefix(12)), id: \.self) { game in
                    VStack(spacing: 6) { AppCatalogIcon(gameType: game, size: 32); Text(game.displayName).font(.caption) }
                        .frame(maxWidth: .infinity, minHeight: 58)
                }
            }
        }
    }

    private var picker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("onboarding_pick").font(.title.bold())
            Text("onboarding_quick_picks").font(.subheadline).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 10) {
                ForEach(games, id: \.self) { game in
                    let index = picked.firstIndex(of: game)
                    Button {
                        VibrationManager.shared.vibrateLight()
                        if let index { picked.remove(at: index) } else { picked.append(game) }
                        track(index == nil ? "sport_select" : "sport_remove", game: game)
                    } label: {
                        VStack(spacing: 6) {
                            AppCatalogIcon(gameType: game, size: 30)
                            Text(game.displayName).font(.footnote.weight(.medium)).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 66)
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

    private let benefits = [("tv", "display_connection_tab_cast"), ("person.2", "co_score_home_entry"),
                            ("chart.bar", "vip_feature_stats"), ("eye.slash", "vip_feature_no_ads"),
                            ("paintpalette", "vip_feature_themes"), ("icloud", "vip_feature_cloud")]
    private var ready: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("onboarding_ready").font(.title.bold())
            Text(picked.map(\.displayName).joined(separator: " · ")).foregroundStyle(.secondary)
            ForEach(benefits.indices, id: \.self) { index in
                Label(LocalizedStringKey(benefits[index].1), systemImage: benefits[index].0)
                    .font(.headline).padding().frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                    .opacity(index < benefitCount ? 1 : 0).offset(y: index < benefitCount ? 0 : 12)
            }
        }
        .task {
            if reduceMotion { benefitCount = benefits.count; return }
            benefitCount = 0
            for index in benefits.indices {
                if index > 0 { try? await Task.sleep(for: .milliseconds(140)) }
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.35)) { benefitCount = index + 1 }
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
                launchState = "completed"
            } catch { saving = false; saveError = true }
        }
    }
}
