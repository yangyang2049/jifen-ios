import StoreKit
import SwiftUI

// 未开通：Hero 头部 → 权益列表 → 方案卡 → 底部购买栏。
// 已开通：会员摘要卡 → 已解锁权益列表。
/// 方案类型（对齐鸿蒙 VipPage：月/年并排一行，终身独占一行）。
enum MembershipPlanKind {
    case monthly
    case yearly
    case lifetime
}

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

@MainActor
enum NewYearLifetimeOffer {
    static let originalPrice = "¥48"
    static let red = Color(red: 211 / 255, green: 47 / 255, blue: 47 / 255)
    static let start = ISO8601DateFormatter().date(from: "2026-12-25T00:00:00+08:00")!
    static let end = ISO8601DateFormatter().date(from: "2027-01-04T00:00:00+08:00")!

    static func isWithinWindow(at date: Date) -> Bool {
        date >= start && date < end
    }

    static func available(at date: Date) -> Bool {
        isWithinWindow(at: date) && WeekendMembershipCampaign.usesSimplifiedChinese
    }

    static func priceEligible(productID: String, storefront: String?, currencyCode: String, price: Decimal) -> Bool {
        productID == StoreKitPurchaseManager.lifetimeProductID && price == 20 &&
            MembershipStoreQuote.isMainlandPromotion(storefront: storefront, currency: currencyCode)
    }

    static func matches(_ product: Product, storefront: String?, at date: Date = Date()) -> Bool {
        available(at: date) && MembershipStoreQuote.isValid(product, storefront: storefront) && priceEligible(
            productID: product.id,
            storefront: storefront,
            currencyCode: product.priceFormatStyle.currencyCode,
            price: product.price
        )
    }

    static func loadProduct() async -> Product? {
        guard AppFeatureFlags.accountFeaturesEnabled, available(at: .now), AppStore.canMakePayments,
              await StoreKit.Storefront.current?.countryCode == "CHN",
              let product = try? await Product.products(for: [StoreKitPurchaseManager.lifetimeProductID]).first,
              await StoreKit.Storefront.current?.countryCode == "CHN", !Task.isCancelled,
              matches(product, storefront: "CHN") else { return nil }
        return product
    }

    static func remainingDays(at date: Date) -> Int {
        Int(ceil(end.timeIntervalSince(date) / 86400))
    }
}

/// Re-read StoreKit on foregrounding, a store switch, or either campaign boundary.
struct MembershipQuoteRefresh: ViewModifier {
    @Environment(\.scenePhase) private var phase
    let enabled: Bool
    let refresh: @MainActor () async -> Void

    func body(content: Content) -> some View {
        let active = enabled && phase == .active
        content
            .task(id: active) {
                guard active else { return }
                let boundaries = [NewYearLifetimeOffer.start, NewYearLifetimeOffer.end].filter { $0 > Date() }
                await refresh()
                for date in boundaries {
                    do { try await Task.sleep(for: .seconds(max(0, date.timeIntervalSinceNow))) }
                    catch { return }
                    guard !Task.isCancelled else { return }
                    await refresh()
                }
            }
            .task(id: active) {
                guard active else { return }
                for await _ in StoreKit.Storefront.updates {
                    guard !Task.isCancelled else { return }
                    await refresh()
                }
            }
    }
}

/// The settings row links to the regular plans page regardless of the Home prompt.
struct NewYearSettingsEntry<Fallback: View>: View {
    @ViewBuilder let fallback: () -> Fallback
    @Environment(SessionStore.self) private var session
    @State private var price: String?

    var body: some View {
        Group {
            if let price, session.canReceiveMembershipOffer {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    if NewYearLifetimeOffer.available(at: context.date) {
                        NewYearMembershipLabel(home: false, price: price, days: NewYearLifetimeOffer.remainingDays(at: context.date))
                    } else { fallback() }
                }
            } else { fallback() }
        }
        .modifier(MembershipQuoteRefresh(enabled: session.canReceiveMembershipOffer) {
            price = nil
            let product = await NewYearLifetimeOffer.loadProduct()
            guard !Task.isCancelled else { return }
            price = product?.displayPrice
        })
    }
}

struct NewYearMembershipLabel: View {
    let home: Bool
    let price: String
    let days: Int
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 10) {
            if home {
                HStack(spacing: 0) {
                    Text(verbatim: "20").frame(width: 24, height: 34).background(NewYearLifetimeOffer.red)
                    Text(verbatim: "27").frame(width: 24, height: 34).background(Color.blue)
                }.font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(verbatim: home ? "跨年特惠 · 终身买断" : "VIP 会员")
                        .font(.system(size: home ? 14 : 16, weight: .bold)).foregroundStyle(Theme.textPrimary)
                    if !home {
                        Text(verbatim: "跨年特惠").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 2).background(NewYearLifetimeOffer.red, in: Capsule())
                    }
                }
                Text(verbatim: (home ? "" : "终身买断 · ") + (days == 1 ? "今日截止" : "仅剩 \(days) 天"))
                    .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
            if home {
                Text(verbatim: "\(price) 开通").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 12).frame(minHeight: 40).background(NewYearLifetimeOffer.red, in: Capsule())
            } else {
                Text(verbatim: price).font(.system(size: 18, weight: .bold)).foregroundStyle(scheme == .dark ? Color.red : NewYearLifetimeOffer.red)
                Image(systemName: "chevron.right").foregroundStyle(Theme.textSecondary).font(.system(size: 14))
            }
        }
        .frame(minHeight: home ? 68 : 76).padding(.horizontal, 16)
        .background(NewYearLifetimeOffer.red.opacity(scheme == .dark ? 0.16 : 0.09))
        .contentShape(Rectangle())
    }
}

struct MembershipView: View {
    var onVerifiedPurchase: (() -> Void)? = nil
    /// 新手引导方案页的关闭入口；传入后在导航栏右上角固定显示“关闭”，无需等待即可退出。
    var onClose: (() -> Void)? = nil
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
    @State private var rating: AppStoreRating?

    var body: some View {
        GeometryReader { viewport in
            // Measure before the purchase inset so loading products cannot toggle the logo.
            membershipScrollContent(showLogo: viewport.size.height >= 700)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    // 商品读取完成后再显示开通栏，避免 Loading 期间出现不可用的购买按钮。
                    if !isVIP && !manager.products.isEmpty {
                        purchaseBottomBar
                    }
                }
        }
        .background(Theme.backgroundColor.ignoresSafeArea())
        .navigationTitle(NSLocalizedString("membership_title", value: "会员", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    manager.offerCodeRedemptionWillPresent()
                    showOfferCodeRedemption = true
                } label: {
                    Text(NSLocalizedString("membership_redeem_offer_code", value: "兑换", comment: ""))
                }
                .disabled(isBusy)
                .accessibilityIdentifier("membership_redeem_offer_code")

                if let onClose {
                    Button(action: onClose) {
                        Text(NSLocalizedString("close", value: "关闭", comment: ""))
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
        .modifier(MembershipQuoteRefresh(enabled: !isVIP) {
            await manager.loadProducts()
        })
        .task {
            await session.reloadProfile()
            if !isVIP { rating = await AppStoreRatingService.shared.rating() }
        }
        .navigationDestination(item: $agreementPage) { page in
            MembershipAgreementWebPage(page: page)
        }
        .sheet(isPresented: $showLoginSheet) {
            AccountLoginSheet()
        }
        .vipCommunityInvitation(active: !isBusy && !showLoginSheet && !showOfferCodeRedemption && agreementPage == nil,
                                manualRequest: communityRequest,
                                autoPrompt: communityPromptAfterPurchase,
                                onAutoPromptHandled: { communityPromptAfterPurchase = false })
    }

    private func membershipScrollContent(showLogo: Bool) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                if isVIP {
                    activeMembershipCard
                        .padding(.bottom, 24)
                    activeBenefitsSection
                } else {
                    heroHeader(showLogo: showLogo)
                        .padding(.bottom, 18)
                    sectionTitle(
                        NSLocalizedString("vip_features_title", value: "会员专属权益", comment: "")
                    )
                    .padding(.bottom, 8)
                    featureList
                        .padding(.bottom, 10)
                    planCards
                }

                #if STAGING
                Text(NSLocalizedString("membership_staging_note", value: "当前为 Staging：本地 StoreKit 交易通过隔离测试接口授予测试会员，不代表 App Store 正式链路成功。", comment: ""))
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 16)
                #endif
                if VipCommunityAvailability.shared.enabled {
                    VipCommunityEntryBanner(enabled: !isBusy && !showLoginSheet && !showOfferCodeRedemption && agreementPage == nil, locked: !isVIP) {
                        if isVIP { communityRequest += 1 }
                    }
                    .padding(.top, 20)
                    .accessibilityIdentifier("vip_community_entry")
                }
            }
            .padding(.horizontal, Theme.pageHorizontalInset)
            .padding(.top, 8)
            .padding(.bottom, isVIP ? 24 : 16)
            .frame(maxWidth: Theme.meTabContentMaxWidth)
            .expandedPhonePageContent(existingHorizontalInset: Theme.pageHorizontalInset)
            .frame(maxWidth: .infinity)
        }
    }

    private var isVIP: Bool { session.isVIP }

    private var promotion: Product? {
        manager.products.first { NewYearLifetimeOffer.matches($0, storefront: manager.productStorefront) }
    }

    /// 非促销商品按 月 → 年 → 终身 排序。
    private var orderedProducts: [Product] {
        manager.products.sorted {
            planOrder($0.id) < planOrder($1.id)
        }
    }

    private func planOrder(_ id: String) -> Int {
        switch id {
        case StoreKitPurchaseManager.monthlyProductID: return 0
        case StoreKitPurchaseManager.yearlyProductID: return 1
        default: return 2
        }
    }

    private func planKind(for id: String) -> MembershipPlanKind {
        switch id {
        case StoreKitPurchaseManager.monthlyProductID: return .monthly
        case StoreKitPurchaseManager.yearlyProductID: return .yearly
        default: return .lifetime
        }
    }

    private func productForPlan(_ kind: MembershipPlanKind) -> Product? {
        orderedProducts.first { planKind(for: $0.id) == kind }
    }

    private var selectedProduct: Product? {
        orderedProducts.first { $0.id == selectedProductID } ?? orderedProducts.first
    }

    /// 当前选中的是否为自动续订商品（月卡/年卡），决定协议行是否包含自动续费条款。
    private var isSubscriptionSelected: Bool {
        guard let id = selectedProduct?.id else { return false }
        return planKind(for: id) != .lifetime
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
            if !isVIP, let rating {
                membershipRatingBadge(rating)
                    .padding(.top, 10)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - App Store 评分徽章（对齐安卓 StoreRatingBadge：分数 + 星级）

    private func membershipRatingBadge(_ rating: AppStoreRating) -> some View {
        let filled = AppStoreRatingPolicy.filledStarCount(for: rating.averageRating)
        let score = AppStoreRatingPolicy.formattedScore(rating.averageRating)
        return HStack(spacing: 6) {
            Text(score)
                .font(.system(size: 18, weight: .heavy))
                .foregroundColor(Theme.textPrimary)
            HStack(spacing: 2) {
                ForEach(0..<5, id: \.self) { index in
                    Image(systemName: index < filled ? "star.fill" : "star")
                        .font(.system(size: 12))
                        .foregroundColor(index < filled ? Theme.goldText : Color.secondary.opacity(0.3))
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            Text(
                String(
                    format: NSLocalizedString("membership_rating_accessibility", value: "应用评分 %@，%d 星", comment: ""),
                    score, filled
                )
            )
        )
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
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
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

    private var featureList: some View {
        let maxWidth: CGFloat = Locale.current.language.languageCode?.identifier == "zh" ? 170 : 250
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
                    .padding(.vertical, 6)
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
                    .padding(.horizontal, 16)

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
                .padding(.top, 4)
        }
    }

    // MARK: - 方案卡（对齐安卓 AccountMembershipScreens.kt）：
    // 跨年特惠使用置顶横卡。常规套餐在手机上逐行展示，平板上包月与包年并排。
    @ViewBuilder
    private var planCards: some View {
        if manager.products.isEmpty {
            VStack(spacing: 12) {
                if manager.didLoadProducts {
                    Text(NSLocalizedString("membership_store_unavailable", value: "Apple 内购暂不可用", comment: ""))
                        .font(.system(size: 14))
                        .foregroundColor(Theme.textSecondary)
                    Button(NSLocalizedString("retry", value: "重试", comment: "")) {
                        Task { await manager.loadProducts() }
                    }
                    .disabled(isBusy)
                } else {
                    // 商品读取中：只显示一个大号加载指示，不暴露读取来源。
                    ProgressView()
                        .controlSize(.large)
                        .scaleEffect(1.5)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } else {
            VStack(spacing: Theme.usesPadLayout ? 10 : 8) {
                if let offer = promotion { horizontalPlanCard(offer) }
                if Theme.usesPadLayout {
                    HStack(spacing: 10) {
                        if let monthly = productForPlan(.monthly) { planCard(monthly) }
                        if let yearly = productForPlan(.yearly) { planCard(yearly) }
                    }
                } else {
                    if let monthly = productForPlan(.monthly) { horizontalPlanCard(monthly) }
                    if let yearly = productForPlan(.yearly) { horizontalPlanCard(yearly) }
                }
                if promotion == nil, let lifetime = productForPlan(.lifetime) {
                    if Theme.usesPadLayout { planCard(lifetime) }
                    else { horizontalPlanCard(lifetime) }
                }
            }
            .padding(.top, 16)
        }
    }

    /// 手机端横向方案卡（对齐安卓 MembershipPlanCardHorizontal）：
    /// 左侧标题/副标题、右侧价格，终身在价格下方显示徽标。
    private func horizontalPlanCard(_ product: Product) -> some View {
        let isSelected = selectedProduct?.id == product.id
        let promo = promotion?.id == product.id
        let accent = promo ? NewYearLifetimeOffer.red : Theme.accentColor
        let plan = planInfo(for: product.id)
        return Button {
            VibrationManager.shared.vibrateLight()
            withAnimation(.easeInOut(duration: 0.15)) { selectedProductID = product.id }
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(plan.title).font(.system(size: 16, weight: .bold))
                            .foregroundColor(Theme.textPrimary).fixedSize(horizontal: false, vertical: true)
                        if promo {
                            Text(verbatim: "跨年特惠").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 7).padding(.vertical, 3).background(accent, in: Capsule())
                        }
                    }
                    Text(plan.subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(isSelected && !promo ? Theme.accentForeground : Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 10)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(product.displayPrice)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(promo ? accent : (isSelected ? Theme.accentForeground : Theme.textPrimary))
                        .fixedSize()
                    if promo {
                        Text(verbatim: NewYearLifetimeOffer.originalPrice).strikethrough()
                            .font(.system(size: 12)).foregroundColor(Theme.textSecondary)
                    } else if planKind(for: product.id) == .lifetime {
                        Text(plan.badge)
                            .font(.system(size: 10))
                            .foregroundColor(Theme.accentForeground)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 20).fill(isSelected ? accent.opacity(0.12) : Theme.appCardBackground))
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(isSelected ? accent : Theme.divider, lineWidth: isSelected ? 2 : 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("membership_plan_\(product.id)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func planCard(_ product: Product) -> some View {
        let isSelected = selectedProduct?.id == product.id
        let plan = planInfo(for: product.id)
        return Button {
            VibrationManager.shared.vibrateLight()
            withAnimation(.easeInOut(duration: 0.15)) { selectedProductID = product.id }
        } label: {
            ZStack(alignment: .topTrailing) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(plan.title)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(Theme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(plan.subtitle)
                        .font(.system(size: 12))
                        .foregroundColor(isSelected ? Theme.accentForeground : Theme.textSecondary)
                        .padding(.top, 6)
                    Spacer(minLength: 0)
                    Text(product.displayPrice)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(isSelected ? Theme.accentForeground : Theme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

                if !plan.badge.isEmpty && promotion == nil {
                    Text(plan.badge)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Theme.textOnPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(
                            UnevenRoundedRectangle(
                                topLeadingRadius: 0,
                                bottomLeadingRadius: 14,
                                bottomTrailingRadius: 0,
                                topTrailingRadius: 20
                            )
                            .fill(Theme.accentColor)
                        )
                }
            }
            .frame(height: 128)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 20).fill(isSelected ? Theme.accentColor.opacity(0.12) : Theme.appCardBackground))
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(isSelected ? Theme.accentColor : Theme.divider, lineWidth: isSelected ? 2 : 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("membership_plan_\(product.id)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func planInfo(for id: String) -> (title: String, subtitle: String, badge: String) {
        switch planKind(for: id) {
        case .monthly:
            return (
                NSLocalizedString("membership_monthly_plan_title", value: "月卡会员", comment: ""),
                NSLocalizedString("membership_monthly_subtitle", value: "自动续订，可随时取消", comment: ""),
                ""
            )
        case .yearly:
            return (
                NSLocalizedString("membership_yearly_plan_title", value: "年卡会员", comment: ""),
                NSLocalizedString("membership_yearly_subtitle", value: "自动续订，可随时取消", comment: ""),
                NSLocalizedString("membership_yearly_badge", value: "推荐", comment: "")
            )
        case .lifetime:
            return (
                NSLocalizedString("membership_lifetime_plan_title", value: "终身会员", comment: ""),
                NSLocalizedString("vip_one_time_purchase", value: "一次性购买，永久有效", comment: ""),
                NSLocalizedString("membership_lifetime_badge", value: "终身", comment: "")
            )
        }
    }

    // MARK: - 底部购买栏（对齐安卓 MembershipPurchaseBottomBar）

    private var purchaseBottomBar: some View {
        VStack(spacing: 0) {
            if let message = manager.message {
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(messageColor)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 8)
            }

            purchaseButton

            agreementRow
                .padding(.top, 10)

            // 登录完全可选（Guideline 5.1.1(v)）：只说明登录带来的跨设备同步能力，不阻断购买。
            if !session.isAuthenticated {
                HStack(spacing: 6) {
                    Text(NSLocalizedString(
                        "vip_optional_sign_in_hint",
                        value: "登录后可在你的其他设备上同步会员权益",
                        comment: ""
                    ))
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
                    Button(NSLocalizedString("account_login_title", value: "登录", comment: "")) {
                        showLoginSheet = true
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.accentForeground)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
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
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 8)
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
                    if let offer = promotion, selectedProductID == offer.id {
                        Text(verbatim: "继续 · 终身 \(offer.displayPrice)")
                    } else {
                        Text(NSLocalizedString("vip_buy_now", value: "立即开通", comment: ""))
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
    /// 月卡/年卡 → 已阅读并同意《自动续费服务条款》《会员协议》；终身 → 已阅读并同意《会员协议》。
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
        .overlay(alignment: .trailing) {
            if agreementHint {
                Text(agreementHintText)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.destructiveText)
                    .multilineTextAlignment(.trailing)
                    .padding(.leading, 8)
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
        await manager.purchase(product)
        if onVerifiedPurchase != nil, manager.state != .pending, manager.state != .succeeded {
            UserDefaults.standard.removeObject(forKey: FirstRunPolicy.pendingPurchaseKey)
        }
        if manager.state == .succeeded {
            if let onVerifiedPurchase { onVerifiedPurchase() }
            else { communityPromptAfterPurchase = true }
        }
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
