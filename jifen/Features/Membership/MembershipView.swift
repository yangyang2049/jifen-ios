import StoreKit
import SwiftUI

// 未开通时权益列表可滚动，方案卡和购买操作固定在底部。
// 已开通时只展示会员摘要和已解锁权益。
nonisolated enum MembershipSummarySource: Equatable, Sendable {
    case server
    case localStore
    case legacyServer
}

nonisolated enum MembershipSummarySourcePolicy {
    static func resolve(
        hasActiveServerMembership: Bool,
        hasLocalEntitlement: Bool
    ) -> MembershipSummarySource {
        if hasActiveServerMembership {
            return .server
        }
        if hasLocalEntitlement {
            return .localStore
        }
        return .legacyServer
    }
}

/// The settings row links to the regular plans page regardless of the Home prompt.
struct NewYearSettingsEntry<Fallback: View>: View {
    @ViewBuilder let fallback: () -> Fallback
    @Environment(SessionStore.self) private var session
    @State private var price: NewYearOfferPrice?

    var body: some View {
        Group {
            if let price, session.canReceiveMembershipOffer {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    if price.window.contains(context.date) {
                        NewYearMembershipLabel(home: false, price: price, date: context.date)
                    } else { fallback() }
                }
            } else { fallback() }
        }
        .modifier(MembershipQuoteRefresh(enabled: session.canReceiveMembershipOffer) { store in
            price = nil
            let quote = await NewYearLifetimeOffer.loadQuote(storefront: store)
            guard !Task.isCancelled else { return }
            price = quote?.price
        })
    }
}

struct NewYearMembershipLabel: View {
    let home: Bool
    let price: NewYearOfferPrice
    let date: Date
    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 10) {
            if home {
                HStack(spacing: 0) {
                    Text(verbatim: "20").frame(width: 24, height: 34).background(NewYearLifetimeOffer.red)
                    Text(verbatim: "27").frame(width: 24, height: 34).background(Color.blue)
                }.font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .environment(\.layoutDirection, .leftToRight)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(NSLocalizedString("new_year_offer", comment: ""))
                    .font(.system(size: home ? 14 : 16, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Text(NSLocalizedString("membership_lifetime_badge", comment: "") + " · " + price.remaining(at: date, locale: locale))
                    .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if home {
                Text(verbatim: price.current).font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
                    .padding(.horizontal, Theme.spacing).frame(minHeight: 40).background(NewYearLifetimeOffer.red, in: Capsule())
            } else {
                Text(verbatim: price.current).font(.system(size: 18, weight: .bold)).foregroundStyle(scheme == .dark ? Color.red : NewYearLifetimeOffer.red)
                    .lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
                Image(systemName: "chevron.right").foregroundStyle(Theme.textSecondary).font(.system(size: 14))
            }
        }
        .frame(minHeight: home ? 68 : 76).padding(.horizontal, Theme.padding)
        .background(NewYearLifetimeOffer.red.opacity(scheme == .dark ? 0.16 : 0.09))
        .contentShape(Rectangle())
    }
}

struct MembershipView: View {
    var onVerifiedPurchase: (() -> Void)? = nil
    /// 新手引导方案页的关闭入口；传入后在导航栏右上角固定显示“跳过”，无需等待即可退出。
    var onClose: (() -> Void)? = nil
    var onboardingBoard: PracticeDevices? = nil
    var onBack: (() -> Void)? = nil
    @Environment(SessionStore.self) private var session
    @State private var manager = StoreKitPurchaseManager.shared
    @State private var acceptedTerms = false
    @State private var agreementHint = false
    @State private var selectedProductID = StoreKitPurchaseManager.lifetimeProductID
    @State private var showLoginSheet = false
    @State private var showOfferCodeRedemption = false
    @State private var communityRequest = 0
    /// 只有刚在本页购买成功后才允许自动弹出会员群邀请，对齐安卓 32b733ce。
    @State private var communityPromptAfterPurchase = false
    @State private var agreementPage: MembershipAgreementPage?
    @State private var receipt: LifetimeOverlayRequest?
    @State private var restoringOnboarding = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealStep = 0
    @State private var retriedEmptyQuote = false

    private var plansStep: Int { 4 + Self.benefits.count }

    var body: some View {
        GeometryReader { viewport in
            // Measure before the purchase inset so loading products cannot toggle the logo.
            if let onboardingBoard {
                onboardingContent(onboardingBoard)
            } else {
                membershipScrollContent(showLogo: viewport.size.height >= 700)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    // 商品读取完成后再显示开通栏，避免 Loading 期间出现不可用的购买按钮。
                    if !isVIP && !manager.products.isEmpty {
                        if viewport.size.height < 460 {
                            ScrollView { purchaseBottomBar }
                                .frame(maxHeight: viewport.size.height * 0.75)
                                .background(Theme.backgroundColor)
                        } else {
                            purchaseBottomBar
                        }
                    }
                }
            }
        }
        .background(Theme.backgroundColor.ignoresSafeArea())
        .navigationTitle(onboardingBoard != nil ? "" : (showsLifetimePanel ? NSLocalizedString("lifetime_member_center_title", value: "会员中心", comment: "") : NSLocalizedString("membership_title", value: "会员", comment: "")))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let onBack {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        VibrationManager.shared.vibrateLight()
                        onBack()
                    } label: { Image(systemName: "chevron.backward") }
                    .accessibilityLabel(Text("back")).disabled(isPurchasing)
                }
                ToolbarItem(placement: .principal) { FirstRunProgress(step: 3) }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if onboardingBoard == nil {
                Button {
                    manager.offerCodeRedemptionWillPresent()
                    showOfferCodeRedemption = true
                } label: {
                    Text(NSLocalizedString("membership_redeem_offer_code", value: "兑换", comment: ""))
                }
                .disabled(isBusy)
                .accessibilityIdentifier("membership_redeem_offer_code")

                }
                if let onClose {
                    Button { VibrationManager.shared.vibrateLight(); onClose() } label: {
                        Text("onboarding_skip")
                            .fontWeight(.semibold)
                    }
                    .disabled(isPurchasing)
                    .accessibilityIdentifier("onboarding_continue_free")
                }
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .appAnalyticsScreen(.vipPage)
        .modifier(
            MembershipOfferCodeRedemptionPresenter(
                isPresented: $showOfferCodeRedemption,
                manager: manager
            )
        )
        .modifier(MembershipQuoteRefresh(enabled: !isVIP) { _ in
            await manager.loadProducts()
        })
        .task {
            await session.reloadProfile()
        }
        .navigationDestination(item: $agreementPage) { page in
            MembershipAgreementWebPage(page: page)
        }
        .sheet(isPresented: $showLoginSheet) {
            AccountLoginSheet()
        }
        .fullScreenCover(item: $receipt, onDismiss: finishSuccessfulPurchase) { item in
            LifetimeOverlayContent(request: item, onClose: { receipt = nil })
        }
        .vipCommunityInvitation(active: !isBusy && !showLoginSheet && !showOfferCodeRedemption && agreementPage == nil,
                                manualRequest: communityRequest,
                                autoPrompt: communityPromptAfterPurchase,
                                onAutoPromptHandled: { communityPromptAfterPurchase = false })
    }

    private func onboardingContent(_ board: PracticeDevices) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                board.membershipPreview(showWatch: revealStep >= 2)
                    .opacity(revealStep >= 1 ? 1 : 0)
                    .scaleEffect(revealStep >= 1 ? 1 : 0.89)
                    .offset(y: revealStep >= 1 ? 0 : 14)
                Text("vip_features_title").font(.title2.bold()).multilineTextAlignment(.center)
                    .opacity(revealStep >= 3 ? 1 : 0)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 12)], spacing: 10) {
                    ForEach(Self.benefits.indices, id: \.self) { index in
                        let key = Self.benefits[index].0
                        let revealed = revealStep >= 4 + index
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: "checkmark").foregroundStyle(Theme.accentForeground)
                            Text(LocalizedStringKey(key)).fixedSize(horizontal: false, vertical: true)
                        }.font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                            .opacity(revealed ? 1 : 0)
                            .offset(y: revealed ? 0 : 8)
                            .accessibilityHidden(!revealed)
                    }
                }.padding(.vertical, 4)
                if !isVIP && revealStep >= plansStep {
                    if manager.products.isEmpty { storeStatus }
                    ForEach(manager.products) { product in
                        onboardingPlan(product)
                    }
                    if let offer = selectedProduct.flatMap({ NewYearLifetimeOffer.price(for: $0, storefront: manager.productStorefront) }) {
                        Text(offer.remaining(at: Date(), locale: .current)).font(.caption).foregroundStyle(NewYearLifetimeOffer.red)
                    }
                    if let message = manager.message,
                       !manager.products.isEmpty || message != NSLocalizedString("membership_store_unavailable", comment: "") {
                        Text(message).font(.footnote).foregroundStyle(messageColor)
                    }
                    if !manager.products.isEmpty {
                        purchaseButton
                        agreementRow
                    }
                    Button("membership_restore") {
                        restoringOnboarding = true
                    }.disabled(isBusy).font(.footnote).frame(minHeight: 44)
                        .accessibilityIdentifier("onboarding_restore")
                }
            }.padding(.horizontal, 20).padding(.vertical, 8)
                .frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: manager.products.isEmpty)
        .task(id: revealStep >= plansStep) {
            guard revealStep >= plansStep, !retriedEmptyQuote, !isVIP, !restoringOnboarding,
                  manager.didLoadProducts, manager.products.isEmpty, manager.state == .idle else { return }
            retriedEmptyQuote = true
            await manager.loadProducts()
        }
        .task(id: reduceMotion) {
            guard !reduceMotion else { revealStep = plansStep; return }
            guard revealStep < plansStep else { return }
            for step in (revealStep + 1)...plansStep {
                let delay: Int
                switch step {
                case 1: delay = 90
                case 2: delay = board.watch ? 430 : 0
                case 3: delay = 330
                case plansStep: delay = 260
                default: delay = 135
                }
                do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                guard !Task.isCancelled else { return }
                withAnimation(step <= 2 ? .spring(duration: 0.46, bounce: 0.15) : .easeOut(duration: 0.27)) {
                    revealStep = step
                }
            }
        }
        .task(id: restoringOnboarding) {
            guard restoringOnboarding else { return }
            defer { restoringOnboarding = false }
            await manager.restorePurchases()
            guard !Task.isCancelled, manager.state == .succeeded,
                  OnboardingPurchaseFlowPolicy.restoreOutcome(
                      isAuthenticated: session.isAuthenticated,
                      entitlementActive: isVIP
                  ) != nil else { return }
            // 恢复出的权益与购买成功走同一条去向：游客先提示登录绑定，已登录直接完成引导。
            onVerifiedPurchase?()
        }
        .onChange(of: isVIP, initial: true) { _, active in
            if active && !restoringOnboarding && !isBusy && manager.state != .succeeded { onClose?() }
        }
    }

    private func onboardingPlan(_ product: Product) -> some View {
        let selected = selectedProduct?.id == product.id
        let lifetime = product.id == StoreKitPurchaseManager.lifetimeProductID
        let offer = NewYearLifetimeOffer.price(for: product, storefront: manager.productStorefront)
        let accent = offer == nil ? Theme.accentColor : NewYearLifetimeOffer.red
        let shape = RoundedRectangle(cornerRadius: 16)
        return Button {
            guard !selected else { return }
            VibrationManager.shared.vibrateLight()
            agreementHint = false
            selectedProductID = product.id
        } label: {
            HStack(spacing: 9) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? accent : Theme.textSecondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: product.displayName).font(.subheadline.bold())
                    Text(lifetime ? "vip_one_time_purchase" : "membership_monthly_subtitle")
                        .font(.caption).foregroundStyle(Theme.textSecondary)
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    if let offer {
                        Text(verbatim: offer.regular).font(.caption).strikethrough().foregroundStyle(Theme.textSecondary)
                    }
                    Text(verbatim: product.displayPrice).font(.title3.bold())
                        .foregroundStyle(offer == nil ? Theme.textPrimary : NewYearLifetimeOffer.red)
                }.lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
            }
            .multilineTextAlignment(.leading).foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 12).padding(.bottom, 10).padding(.top, lifetime ? 21 : 10)
            .background(selected ? accent.opacity(0.08) : Theme.appCardBackground, in: shape)
            .overlay(shape.strokeBorder(selected ? accent : Theme.divider, lineWidth: selected ? 2 : 1))
            .overlay(alignment: .topTrailing) {
                if lifetime {
                    HStack(spacing: 4) {
                        if offer != nil { Text("new_year_offer") }
                        Text("membership_recommended_badge")
                    }.font(.caption2.bold()).lineLimit(1).minimumScaleFactor(0.65)
                        .padding(.horizontal, 10).frame(height: 19).foregroundStyle(.white)
                        .background(accent, in: Capsule())
                }
            }
        }.buttonStyle(.plain).disabled(isBusy)
            .accessibilityIdentifier("membership_plan_\(product.id)")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func membershipScrollContent(showLogo: Bool) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                if isVIP {
                    if showsLifetimePanel {
                        LifetimeMemberPanel(code: membershipCode)
                            .padding(.bottom, Theme.sm)
                    } else {
                        activeMembershipCard
                            .padding(.bottom, Theme.lg)
                    }
                    activeBenefitsSection
                } else {
                    heroHeader(showLogo: showLogo)
                        .padding(.bottom, showLogo ? 18 : Theme.spacing)
                    sectionTitle(
                        NSLocalizedString("vip_features_title", value: "会员专属权益", comment: "")
                    )
                    .padding(.bottom, Theme.sm)
                    featureList(compact: !showLogo)
                    if manager.products.isEmpty { storeStatus }
                }

                #if STAGING
                Text(NSLocalizedString("membership_staging_note", value: "当前为 Staging：本地 StoreKit 交易通过隔离测试接口授予测试会员，不代表 App Store 正式链路成功。", comment: ""))
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, Theme.padding)
                #endif
                if VipCommunityAvailability.supportedLanguage && VipCommunityAvailability.shared.enabled {
                    VipCommunityEntryBanner(enabled: !isBusy && !showLoginSheet && !showOfferCodeRedemption && agreementPage == nil, locked: !isVIP) {
                        if isVIP { communityRequest += 1 }
                    }
                    .padding(.top, 20)
                    .accessibilityIdentifier("vip_community_entry")
                }
            }
            .padding(.horizontal, Theme.pageHorizontalInset)
            .padding(.top, Theme.sm)
            .padding(.bottom, isVIP ? 24 : 36)
            .frame(maxWidth: Theme.meTabContentMaxWidth)
            .expandedPhonePageContent(existingHorizontalInset: Theme.pageHorizontalInset)
            .frame(maxWidth: .infinity)
        }
    }

    private var isVIP: Bool { session.isVIP }

    private var isLifetimeVip: Bool {
        if activeServerMembership?.isLifetime == true { return true }
        return manager.hasLocalEntitlement && manager.localEntitlementExpirationDate == nil
    }

    private var showsLifetimePanel: Bool {
        isLifetimeVip && LifetimeMemberCampaign.presentationEnabled()
    }

    private var membershipCode: String {
        activeServerMembership?.displayCode.nilIfBlank ?? activeServerMembership?.memberNo.nilIfBlank ?? ""
    }

    private var promotion: Product? {
        manager.products.first { NewYearLifetimeOffer.price(for: $0, storefront: manager.productStorefront) != nil }
    }

    private var selectedProduct: Product? {
        manager.products.first { $0.id == selectedProductID } ?? manager.products.first
    }

    /// 仅月卡需要自动续订协议。
    private var isSubscriptionSelected: Bool {
        selectedProduct?.id == StoreKitPurchaseManager.monthlyProductID
    }

    // MARK: - Hero（对齐安卓 MembershipHeroHeader）

    private func heroHeader(showLogo: Bool) -> some View {
        VStack(spacing: 0) {
            if showLogo {
                AppLogoImage(size: 50)
            }
            Text(NSLocalizedString("vip_title", value: "全能计分器 VIP", comment: ""))
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(Theme.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.top, showLogo ? 8 : 0)
        }
    }

    // MARK: - 已开通会员摘要

    private var activeMembershipCard: some View {
        let membership = activeServerMembership
        let membershipCode = membership?.displayCode.nilIfBlank
            ?? membership?.memberNo.nilIfBlank
        return VStack(spacing: 0) {
            HStack(spacing: 14) {
                AppLogoImage(size: 48)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(activeMembershipTitle)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(Theme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        activeStatusBadge
                    }
                    Text(NSLocalizedString("vip_title", value: "全能计分器 VIP", comment: ""))
                        .font(.system(size: 13))
                        .foregroundColor(Theme.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(spacing: 10) {
                if let activeValidUntilText {
                    identityRow(
                        label: NSLocalizedString("membership_valid_until", value: "有效期至", comment: ""),
                        value: activeValidUntilText,
                        valueColor: Theme.textPrimary,
                        valueSize: 13
                    )
                }
                if let code = membershipCode {
                    identityRow(
                        label: NSLocalizedString("me_profile_membership_number_label", value: "会员编号", comment: ""),
                        value: code,
                        valueColor: Theme.textPrimary,
                        valueSize: 13
                    )
                }
            }
            .padding(.top, 13)
            .overlay(alignment: .top) {
                Theme.divider.frame(height: 1)
            }
            .padding(.top, 15)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.appCardBackground))
    }

    private var activeStatusBadge: some View {
        HStack(spacing: 3) {
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .bold))
            Text(NSLocalizedString("membership_status_active", value: "已开通", comment: ""))
                .font(.system(size: 11, weight: .semibold))
        }
        .foregroundColor(Theme.accentForeground)
        .padding(.horizontal, Theme.sm)
        .padding(.vertical, Theme.xs)
        .background(Capsule().fill(Theme.accentColor.opacity(0.12)))
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    private var activeMembershipSource: MembershipSummarySource {
        MembershipSummarySourcePolicy.resolve(
            hasActiveServerMembership: activeServerMembership != nil,
            hasLocalEntitlement: manager.hasLocalEntitlement
        )
    }

    private var activeServerMembership: AppMembership? {
        guard let membership = session.user?.membership,
              membership.isActive else {
            return nil
        }
        return membership
    }

    private var activeMembershipTitle: String {
        switch activeMembershipSource {
        case .server:
            return activeServerMembership?.localizedTitle()
                ?? NSLocalizedString("me_profile_vip_badge", value: "VIP 会员", comment: "")
        case .localStore:
            if manager.localEntitlementExpirationDate == nil {
                return NSLocalizedString("membership_lifetime_plan_title", value: "终身会员", comment: "")
            }
            return NSLocalizedString("me_profile_vip_badge", value: "VIP 会员", comment: "")
        case .legacyServer:
            return NSLocalizedString("me_profile_vip_badge", value: "VIP 会员", comment: "")
        }
    }

    private var activeValidUntilText: String? {
        switch activeMembershipSource {
        case .server:
            guard let membership = activeServerMembership else { return nil }
            return validUntilText(for: membership)
        case .localStore:
            return localValidUntilText
        case .legacyServer:
            return nil
        }
    }

    private var localValidUntilText: String {
        guard let expiration = manager.localEntitlementExpirationDate else {
            return NSLocalizedString("membership_expires_forever", value: "永久有效", comment: "")
        }
        return DateFormatter.localizedString(from: expiration, dateStyle: .medium, timeStyle: .none)
    }

    private func identityRow(label: String, value: String, valueColor: Color, valueSize: CGFloat) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: valueSize, weight: .medium))
                .foregroundColor(valueColor)
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private func validUntilText(for membership: AppMembership) -> String? {
        if let expiresAt = membership.expiresAt?.nilIfBlank {
            if let date = APIDateParser.date(from: expiresAt) {
                return DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .none)
            }
            if expiresAt.count >= 10 {
                return String(expiresAt.prefix(10))
            }
            return expiresAt
        }
        guard membership.isLifetime else { return nil }
        return NSLocalizedString("membership_expires_forever", value: "永久有效", comment: "")
    }

    // MARK: - 权益标题 / 列表（对齐安卓 MembershipSectionTitle / MembershipFeatureList）

    private func sectionTitle(_ title: String) -> some View {
        HStack(spacing: 0) {
            Rectangle().fill(Theme.divider).frame(height: 1)
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: true, vertical: true)
                .layoutPriority(1)
                .padding(.horizontal, 10)
            Rectangle().fill(Theme.divider).frame(height: 1)
        }
    }

    static let benefits: [(String, String, String)] = [
        ("vip_feature_stats", "高级统计", "chart.bar.xaxis"),
        ("vip_feature_themes", "专属主题", "paintpalette"),
        ("vip_feature_cloud", "云端同步", "icloud.and.arrow.up"),
        ("vip_feature_no_ads", "无广告体验", "rectangle.badge.xmark"),
        ("vip_feature_early_access", "优先体验", "sparkles"),
        ("vip_feature_cast", "专业投屏体验", "play.tv")
    ]

    private func featureList(compact: Bool) -> some View {
        let maxWidth: CGFloat = Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true ? 170 : 250
        return HStack {
            VStack(spacing: 0) {
                ForEach(Self.benefits, id: \.0) { key, fallback, symbol in
                    HStack(spacing: 10) {
                        Image(systemName: symbol)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(Theme.accentForeground)
                            .frame(width: 20, height: 20)
                            .accessibilityHidden(true)
                        Text(NSLocalizedString(key, value: fallback, comment: ""))
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(Theme.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, compact ? Theme.xs : 6)
                }
            }
            .frame(maxWidth: maxWidth)
        }
        .frame(maxWidth: .infinity)
    }

    private var activeBenefitsSection: some View {
        VStack(spacing: 10) {
            HStack {
                Text(NSLocalizedString("vip_features_title", value: "会员专属权益", comment: ""))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.textPrimary)
                Spacer()
                Text(NSLocalizedString("membership_all_unlocked", value: "已全部解锁", comment: ""))
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
            }
            .padding(.horizontal, 2)

            VStack(spacing: 0) {
                ForEach(Self.benefits.indices, id: \.self) { index in
                    let benefit = Self.benefits[index]
                    HStack(spacing: 12) {
                        Image(systemName: benefit.2)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Theme.accentForeground)
                            .frame(width: 28, height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Theme.accentColor.opacity(0.12))
                            )
                            .accessibilityHidden(true)
                        Text(NSLocalizedString(benefit.0, value: benefit.1, comment: ""))
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(Theme.textPrimary)
                        Spacer(minLength: 12)
                        Text(NSLocalizedString("membership_feature_unlocked", value: "已解锁", comment: ""))
                            .font(.system(size: 12))
                            .foregroundColor(Theme.textSecondary)
                    }
                    .frame(minHeight: 56)
                    .padding(.horizontal, Theme.padding)

                    if index < Self.benefits.count - 1 {
                        Theme.divider
                            .frame(height: 1)
                            .padding(.leading, 56)
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 20).fill(Theme.appCardBackground))

            Text(NSLocalizedString("membership_thanks", value: "感谢支持全能计分器", comment: ""))
                .font(.system(size: 12))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.top, Theme.xs)
        }
    }

    // 商品尚未就绪时，重试入口随权益列表滚动。
    private var storeStatus: some View {
        VStack(spacing: Theme.spacing) {
            if manager.didLoadProducts {
                Text(NSLocalizedString("membership_store_unavailable", value: "Apple 内购暂不可用", comment: ""))
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
                Button(NSLocalizedString("retry", value: "重试", comment: "")) {
                    Task { await manager.loadProducts() }
                }
                .disabled(isBusy)
            } else {
                ProgressView().controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.lg)
    }

    private var planCards: some View {
        let promo = promotion
        return HStack(alignment: .top, spacing: Theme.sm) {
            ForEach(manager.products) { product in
                planCard(product, hasPromotion: promo != nil)
            }
        }
        .padding(.top, 10)
    }

    private func planCard(_ product: Product, hasPromotion: Bool) -> some View {
        let selected = selectedProduct?.id == product.id
        let lifetime = product.id == StoreKitPurchaseManager.lifetimeProductID
        let offer = NewYearLifetimeOffer.price(for: product, storefront: manager.productStorefront)
        let accent = offer == nil ? Theme.accentColor : NewYearLifetimeOffer.red
        let detail = lifetime
            ? NSLocalizedString("vip_one_time_purchase", value: "一次购买，终身有效", comment: "")
            : NSLocalizedString("membership_monthly_subtitle", value: "自动续订，可随时取消", comment: "")
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button {
            guard !selected else { return }
            VibrationManager.shared.vibrateLight()
            agreementHint = false
            withAnimation(.easeInOut(duration: 0.15)) { selectedProductID = product.id }
        } label: {
            VStack(spacing: 3) {
                Text(verbatim: product.displayName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.72)
                Text(verbatim: product.displayPrice)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(offer != nil ? NewYearLifetimeOffer.red : (selected ? Theme.accentForeground : Theme.textPrimary))
                    .lineLimit(1).minimumScaleFactor(0.58)
                if hasPromotion {
                    Text(verbatim: offer?.regular ?? " ")
                        .font(.system(size: 11)).strikethrough()
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .accessibilityHidden(offer == nil)
                }
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2, reservesSpace: true)
                    .minimumScaleFactor(0.85)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, Theme.sm)
            .padding(.top, 14)
            .padding(.bottom, Theme.sm)
            .frame(maxWidth: .infinity)
            .background(selected ? accent.opacity(0.10) : Theme.appCardBackground, in: shape)
            .overlay(shape.strokeBorder(selected ? accent : Theme.divider, lineWidth: selected ? 2 : 1))
            .overlay(alignment: .top) {
                if lifetime && (offer != nil || manager.products.count > 1) {
                    Text(offer == nil
                         ? NSLocalizedString("membership_recommended_badge", value: "推荐", comment: "")
                         : NSLocalizedString("new_year_offer", comment: ""))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal, 10)
                        .frame(height: 18)
                        .background(accent, in: Capsule())
                        .offset(y: -9)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityIdentifier("membership_plan_\(product.id)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - 底部购买栏（对齐安卓 MembershipPurchaseBottomBar）

    private var purchaseBottomBar: some View {
        VStack(spacing: 0) {
            if let message = manager.message {
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(messageColor)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, Theme.sm)
            }

            planCards
                .padding(.bottom, Theme.spacing)

            purchaseButton

            agreementRow
                .padding(.top, 10)

            // 登录完全可选（Guideline 5.1.1(v)）：只说明登录带来的跨设备同步能力，不阻断购买。
            if !session.isAuthenticated {
                Button {
                    showLoginSheet = true
                } label: {
                    Text(signInHint)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                        .padding(.top, Theme.sm)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("membership_sign_in")
            }

            Button {
                Task { await manager.restorePurchases() }
            } label: {
                Text(NSLocalizedString("membership_restore", value: "恢复购买", comment: ""))
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textSecondary)
                    .underline()
            }
            .disabled(isBusy)
            .padding(.top, 6)
        }
        .padding(.horizontal, Theme.lg)
        .padding(.top, 10)
        .padding(.bottom, Theme.sm)
        .frame(maxWidth: Theme.meTabContentMaxWidth)
        .expandedPhonePageContent(existingHorizontalInset: 24)
        .frame(maxWidth: .infinity)
        .background(
            Theme.backgroundColor.ignoresSafeArea(edges: .bottom)
        )
        .overlay(alignment: .top) {
            LinearGradient(
                colors: [Theme.backgroundColor.opacity(0), Theme.backgroundColor],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 28)
            .offset(y: -28)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private var signInHint: AttributedString {
        // Mark the action in the translated sentence, including languages where it comes last.
        let hint = NSLocalizedString("vip_optional_sign_in_hint", value: "**登录**后可在你的其他设备上同步会员权益",
                                     comment: "Emphasize the sign-in action with ** in its natural position.")
        guard var text = try? AttributedString(markdown: hint, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else {
            return AttributedString(hint.replacingOccurrences(of: "**", with: ""))
        }
        for run in text.runs where run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
            text[run.range].foregroundColor = Theme.accentForeground
        }
        return text
    }

    private var purchaseButton: some View {
        Button {
            VibrationManager.shared.vibrateLight()
            Task { await startPurchase() }
        } label: {
            HStack(spacing: 8) {
                if isBusy {
                    ProgressView().tint(.white)
                    Text(NSLocalizedString("vip_purchasing", value: "购买中...", comment: ""))
                } else {
                    if let product = selectedProduct, let price = NewYearLifetimeOffer.price(for: product, storefront: manager.productStorefront) {
                        Text(verbatim: price.buyLabel).minimumScaleFactor(0.75)
                    } else {
                        if onboardingBoard != nil, let product = selectedProduct {
                            Text(verbatim: product.displayName + " · " + product.displayPrice).minimumScaleFactor(0.65)
                        } else {
                            Text(NSLocalizedString("vip_buy_now", value: "立即开通", comment: ""))
                        }
                    }
                }
            }
            .font(.system(size: 16, weight: .bold))
            .foregroundColor(Theme.textOnPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(Capsule().fill((promotion?.id == selectedProductID ? NewYearLifetimeOffer.red : Theme.accentColor).opacity(canStartPurchase ? 1 : 0.48)))
        }
        .disabled(!canStartPurchase)
    }

    /// 协议行（对齐安卓/鸿蒙 VipPage）：
    /// 月卡 → 已阅读并同意《自动续费服务条款》《会员协议》；终身 → 已阅读并同意《会员协议》。
    /// 安卓未登录购买会强制登录、并在登录页同意《用户协议》；iOS 未登录可直接购买（Guideline 5.1.1(v)），
    /// 故未登录时在最前面补充《用户协议》勾选项。
    private var agreementRow: some View {
        let autoRenewURL = LegalDocuments.autoRenewalTermsURL
        let membershipURL = LegalDocuments.membershipAgreementURL
        let linkFont = Font.system(size: 13, weight: .medium)

        var text = AttributedString(
            NSLocalizedString("vip_agreement_plain_prefix", value: "已阅读并同意", comment: "")
        )
        text.foregroundColor = Theme.textSecondary
        text.font = Font.system(size: 13)

        var links: [AttributedString] = []

        if requiresUserAgreement {
            var userLink = AttributedString(
                NSLocalizedString("vip_user_agreement_link", value: "《用户协议》", comment: "")
            )
            userLink.link = LegalDocuments.termsURL
            userLink.foregroundColor = Theme.accentForeground
            userLink.font = linkFont
            links.append(userLink)
        }

        if isSubscriptionSelected {
            var renewLink = AttributedString(
                NSLocalizedString("vip_auto_renew_terms_link", value: "《自动续费服务条款》", comment: "")
            )
            renewLink.link = autoRenewURL
            renewLink.foregroundColor = Theme.accentForeground
            renewLink.font = linkFont
            links.append(renewLink)
        }

        var membershipLink = AttributedString(
            NSLocalizedString("vip_membership_agreement_link", value: "《会员协议》", comment: "")
        )
        membershipLink.link = membershipURL
        membershipLink.foregroundColor = Theme.accentForeground
        membershipLink.font = linkFont
        links.append(membershipLink)

        // 中文靠《》书名号分隔（空串）；英文多个链接用 ", " 连接、末尾用 " and "。
        for (index, link) in links.enumerated() {
            if index > 0 {
                let isLast = index == links.count - 1
                var separator = AttributedString(
                    NSLocalizedString(
                        isLast ? "vip_agreement_link_separator" : "vip_agreement_link_middle_separator",
                        value: isLast ? " and " : ", ",
                        comment: ""
                    )
                )
                separator.foregroundColor = Theme.textSecondary
                separator.font = Font.system(size: 13)
                text += separator
            }
            text += link
        }

        return HStack(alignment: .center, spacing: 2) {
            Button {
                acceptedTerms.toggle()
                if acceptedTerms { agreementHint = false }
            } label: {
                Image(systemName: acceptedTerms ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(acceptedTerms ? Theme.accentForeground : Theme.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // 单行时纵向居中、与左侧勾选圈对齐（对齐安卓 AgreementRow CenterVertically）。
            Text(text)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .environment(\.openURL, OpenURLAction { url in
                    if url == LegalDocuments.termsURL {
                        agreementPage = MembershipAgreementPage(kind: .user)
                        return .handled
                    }
                    if url == autoRenewURL {
                        agreementPage = MembershipAgreementPage(kind: .autoRenewal)
                        return .handled
                    }
                    if url == membershipURL {
                        agreementPage = MembershipAgreementPage(kind: .membership)
                        return .handled
                    }
                    return .systemAction
                })
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if agreementHint {
                Text(agreementHintText)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.destructiveText)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var agreementHintText: String {
        switch (requiresUserAgreement, isSubscriptionSelected) {
        case (true, true):
            return NSLocalizedString(
                "vip_agreement_subscription_hint_signed_out",
                value: "请阅读并同意用户协议、自动续费服务条款和会员协议",
                comment: ""
            )
        case (true, false):
            return NSLocalizedString(
                "vip_agreement_hint_signed_out",
                value: "请阅读并同意用户协议和会员协议",
                comment: ""
            )
        case (false, true):
            return NSLocalizedString("vip_agreement_subscription_hint", value: "请阅读并同意自动续费服务条款和会员协议", comment: "")
        case (false, false):
            return NSLocalizedString("vip_agreement_hint", value: "请阅读并同意会员协议", comment: "")
        }
    }

    /// 安卓未登录购买会强制登录、并在登录页同意《用户协议》；iOS 未登录可直接购买（Guideline 5.1.1(v)），
    /// 因此未登录时协议行需一并勾选《用户协议》。
    private var requiresUserAgreement: Bool {
        !session.isAuthenticated
    }

    private func startPurchase() async {
        guard canStartPurchase, let product = selectedProduct else { return }
        // Guideline 5.1.1(v)：登录不作为购买前提，未登录时由 StoreKit 直接授予权益。
        guard acceptedTerms else {
            agreementHint = true
            return
        }
        agreementHint = false
        if onVerifiedPurchase != nil { FirstRunPolicy.startPurchase(product.id) }
        let productID = product.id
        let displayedPrice = product.displayPrice
        let wasVIP = isVIP
        let campaignQuote = NewYearLifetimeOffer.price(for: product, storefront: manager.productStorefront)
        let promoConfirmed = campaignQuote != nil
        await manager.purchase(product, quotedStorefront: manager.productStorefront)
        if onVerifiedPurchase != nil, manager.state != .pending, manager.state != .succeeded {
            UserDefaults.standard.removeObject(forKey: FirstRunPolicy.pendingPurchaseKey)
        }
        if manager.state == .succeeded {
            let outcome = LifetimePurchaseOutcome.purchased(productID: productID, isNewOrder: !wasVIP)
            if LifetimeReceiptPolicy.shouldShowReceipt(outcome: outcome,
                                                       presentationEnabled: LifetimeMemberCampaign.presentationEnabled()) {
                let offer = LifetimeReceiptPolicy.allowsPromoPoster(
                    confirmed: promoConfirmed, displayedPrice: displayedPrice, now: .now
                )
                let source = onVerifiedPurchase != nil ? "guide_checkout" : "vip_checkout"
                receipt = LifetimeOverlayRequest(source: source, offer: offer, code: membershipCode,
                                                 quotedPrice: displayedPrice, quotedRegular: campaignQuote?.regular)
                return
            }
            finishSuccessfulPurchase()
        }
    }

    private func finishSuccessfulPurchase() {
        if let onVerifiedPurchase { onVerifiedPurchase() }
        else if VipCommunityAvailability.supportedLanguage { communityPromptAfterPurchase = true }
    }

    private var canStartPurchase: Bool {
        !isBusy && selectedProduct != nil
    }

    private var isBusy: Bool {
        switch manager.state {
        case .loading, .purchasing: return true
        default: return false
        }
    }

    private var isPurchasing: Bool {
        if case .purchasing = manager.state { return true }
        return false
    }

    private var messageColor: Color {
        if case .failed = manager.state { return .red }
        return Theme.textSecondary
    }
}

/// Uses Apple's system redemption sheet instead of accepting codes in app UI.
/// StoreKit 2 returns the redeemed transaction directly on iOS 27; on iOS 26
/// the transaction is delivered through `Transaction.updates`, with the sheet
/// completion used as a fallback reconciliation trigger.
private struct MembershipOfferCodeRedemptionPresenter: ViewModifier {
    @Binding var isPresented: Bool
    let manager: StoreKitPurchaseManager

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 27.0, *) {
            content.offerCodeRedemption(
                options: [],
                isPresented: $isPresented
            ) { result in
                Task { await manager.completeOfferCodeRedemption(result) }
            }
        } else {
            content.offerCodeRedemption(isPresented: $isPresented) { result in
                Task { await manager.offerCodeRedemptionSheetDidClose(result) }
            }
        }
    }
}

/// 会员协议网页（对齐安卓 LegalConfig：用户协议 / 会员协议 / 自动续费服务条款）。
enum MembershipAgreementKind: Hashable {
    case user
    case membership
    case autoRenewal
}

struct MembershipAgreementPage: Identifiable, Hashable {
    let kind: MembershipAgreementKind
    var id: MembershipAgreementKind { kind }

    var url: URL {
        switch kind {
        case .user: return LegalDocuments.termsURL
        case .membership: return LegalDocuments.membershipAgreementURL
        case .autoRenewal: return LegalDocuments.autoRenewalTermsURL
        }
    }

    var title: String {
        switch kind {
        case .user:
            return NSLocalizedString("terms_of_service", value: "用户协议", comment: "")
        case .membership:
            return NSLocalizedString("vip_membership_agreement_title", value: "会员协议", comment: "")
        case .autoRenewal:
            return NSLocalizedString("vip_auto_renew_terms_title", value: "自动续费服务条款", comment: "")
        }
    }
}

struct MembershipAgreementWebPage: View {
    let page: MembershipAgreementPage

    var body: some View {
        AppWebView(url: page.url)
            .background(Theme.backgroundColor)
            .navigationTitle(page.title)
            .navigationBarTitleDisplayMode(.inline)
            .appAnalyticsScreen(.legalWebPage)
    }
}

private extension String {
    var nilIfBlank: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
    }
}
