import Photos
import StoreKit
import SwiftUI
import UIKit

/// Presentation request shared by the member center, Me tab and checkout receipts.
struct LifetimeOverlayRequest: Identifiable {
    let id = UUID()
    let source: String
    let offer: Bool
    let code: String
    var quotedPrice: String? = nil
    var quotedRegular: String? = nil
    var onShareLink: (@MainActor () async throws -> Void)? = nil
    var onDone: (@MainActor () -> Void)? = nil
}

struct LifetimeCardView: View {
    let code: String

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .topLeading) {
                if let image = UIImage(named: "vip_lifetime_face") {
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: width, height: geo.size.height)
                } else {
                    RoundedRectangle(cornerRadius: width * 22 / 360, style: .continuous)
                        .fill(Color(red: 0.09, green: 0.10, blue: 0.14))
                }
                if !code.isEmpty {
                    VStack(alignment: .leading, spacing: max(1, width * 0.01)) {
                        Text(NSLocalizedString("lifetime_member_number_label", value: "会员编号", comment: ""))
                            .font(.system(size: max(9, width / 36)))
                            .foregroundStyle(Color(red: 1, green: 0xEB / 255, blue: 0xC5 / 255).opacity(0.8))
                        Text(code)
                            .font(.system(size: max(9, width / 24), weight: .medium, design: .monospaced))
                            .foregroundStyle(Color(red: 1, green: 0xEB / 255, blue: 0xC5 / 255))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                    .frame(width: width * 0.65, alignment: .leading)
                    .offset(x: width * 0.064, y: geo.size.height * 0.72)
                }
            }
            .frame(width: width, height: geo.size.height)
            .clipShape(RoundedRectangle(cornerRadius: width * 22 / 360, style: .continuous))
            .shadow(color: Color(red: 0.08, green: 0.08, blue: 0.11).opacity(0.14), radius: 9, x: 0, y: 5)
        }
        .aspectRatio(360 / 208, contentMode: .fit)
    }
}

struct LifetimeMemberPanel: View {
    let code: String
    @State private var impression = LifetimeShareImpression()
    @State private var request: LifetimeOverlayRequest?

    var body: some View {
        VStack(spacing: 0) {
            LifetimeCardView(code: code)
                .contentShape(Rectangle())
                .onTapGesture {
                    request = LifetimeOverlayRequest(source: "card", offer: false, code: code)
                }
                .accessibilityIdentifier("lifetime_card")
                .accessibilityAddTraits(.isButton)
                .padding(.bottom, Theme.Inset.large)

            VStack(alignment: .leading, spacing: 6) {
                Text(NSLocalizedString("lifetime_member_recommend_title", value: "推荐全能计分器", comment: ""))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(NSLocalizedString("lifetime_member_recommend_subtitle", value: "下场比赛，和球友一起记分", comment: ""))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                Button {
                    request = LifetimeOverlayRequest(source: "member_center", offer: false, code: code)
                } label: {
                    Text(NSLocalizedString("lifetime_member_share_app", value: "分享应用", comment: ""))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, Theme.Inset.large)
                        .frame(minHeight: 40)
                        .background(Color(red: 0x20 / 255, green: 0x85 / 255, blue: 0x58 / 255), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("lifetime_member_share")
                .padding(.top, Theme.Inset.control)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Inset.block)
            .background(Theme.dialogSurfaceBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, Theme.spacing)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lifetime_member_panel")
        .onAppear {
            if impression.consume("entry") {
                LifetimeShareAnalytics.track(source: "member_center", promo: false, result: .entryView)
            }
        }
        .fullScreenCover(item: $request) { item in
            LifetimeOverlayContent(request: item, onClose: {
                request = nil
                item.onDone?()
            })
        }
    }
}

@MainActor
enum LifetimePromotionConfirmation {
    /// Re-confirms the campaign quote with local StoreKit. Offline or an
    /// ineligible quote returns nil so the overlay falls back to the daily poster.
    static func live(now: Date = .now) async -> LifetimePromotionQuote? {
        guard LifetimeMemberCampaign.isNewYearWindow(now) else { return nil }
        let storefront = await StoreKit.Storefront.current?.countryCode
        guard let quote = await NewYearLifetimeOffer.loadQuote(storefront: storefront),
              LifetimeMemberCampaign.displayAmount(quote.price.current) != nil,
              LifetimeMemberCampaign.isNewYearWindow(.now),
              let validUntil = LifetimeReceiptPolicy.promoValidity(confirmedAt: .now, now: .now) else { return nil }
        return LifetimePromotionQuote(price: quote.price.current, regular: quote.price.regular, validUntil: validUntil)
    }
}

@MainActor
enum LifetimeSystemShare {
    static func present(items: [Any]) -> Bool {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive && $0.keyWindow != nil }),
              let root = scene.keyWindow?.rootViewController else { return false }
        var presenter = root
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed {
            presenter = presented
        }
        guard presenter.presentedViewController == nil else { return false }
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        presenter.present(controller, animated: true)
        return true
    }

    static func presentLink(url: URL, text: String) async throws {
        guard present(items: [text, url]) else { throw LifetimeExportError.presentation }
    }
}

private enum LifetimeExportError: Error {
    case encoding
    case presentation
}

private enum LifetimeOverlayMode {
    case receipt, poster, zoom
}

struct LifetimeOverlayContent: View {
    let request: LifetimeOverlayRequest
    let onClose: () -> Void
    private let promotionConfirmation: (@MainActor () async -> LifetimePromotionQuote?)?
    private let clock: @MainActor () -> Date

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var impression = LifetimeShareImpression()
    @State private var mode: LifetimeOverlayMode = .receipt
    @State private var promo = false
    @State private var posterImage: UIImage?
    @State private var rendering = false
    @State private var failed = false
    @State private var busy = false
    @State private var promoQuote: LifetimePromotionQuote?
    @State private var generation = 0
    @State private var toast: String?
    @State private var didStart = false
    @State private var didClose = false
    @State private var expiryTask: Task<Void, Never>?
    @State private var toastTask: Task<Void, Never>?

    init(request: LifetimeOverlayRequest, onClose: @escaping () -> Void,
         promotionConfirmation: (@MainActor () async -> LifetimePromotionQuote?)? = nil,
         now: @escaping @MainActor () -> Date = { .now }) {
        self.request = request
        self.onClose = onClose
        self.promotionConfirmation = promotionConfirmation
        self.clock = now
    }

    private var validUntil: Date? { promoQuote?.validUntil }
    private var promoPricePrefix: String {
        let prefix = NSLocalizedString("lifetime_receipt_promo_prefix", value: "跨年特惠 · 终身买断", comment: "")
        return prefix.trimmingCharacters(in: .whitespaces) + (displayedPromoPrice.isEmpty ? "" : " ")
    }

    private var displayedPromoPrice: String {
        promoQuote?.price ?? request.quotedPrice ?? ""
    }

    private var directPoster: Bool { LifetimeMemberCampaign.posterSources.contains(request.source) }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 600
            ZStack {
                background(wide: wide).ignoresSafeArea()
                Group {
                    switch mode {
                    case .poster:
                        posterPanel(size: geo.size, wide: wide)
                    case .zoom:
                        zoomPanel(size: geo.size)
                    case .receipt:
                        receiptPanel(size: geo.size, wide: wide)
                    }
                }
                .frame(maxWidth: wide ? (mode == .zoom ? 680 : (mode == .poster ? .infinity : 480)) : .infinity,
                       maxHeight: wide ? (mode == .zoom ? 480 : (mode == .poster ? .infinity : 720)) : .infinity)
                .background(mode == .receipt || mode == .zoom ? Color.white : Color(red: 0xF7 / 255, green: 0xF7 / 255, blue: 0xF9 / 255))
                .clipShape(RoundedRectangle(cornerRadius: wide ? 24 : 0, style: .continuous))
                .shadow(color: wide ? Color.black.opacity(0.14) : .clear, radius: 22, x: 0, y: 5)

                if let toast {
                    VStack {
                        Spacer()
                        Text(toast)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, Theme.Inset.block)
                            .padding(.vertical, Theme.Inset.control)
                            .background(Color.black.opacity(0.78), in: Capsule())
                            .padding(.horizontal, Theme.lg)
                            .padding(.bottom, Theme.Inset.bottomActions)
                            .accessibilityIdentifier("lifetime_toast")
                    }
                    .allowsHitTesting(false)
                }
            }
        }
        .preferredColorScheme(.light)
        .interactiveDismissDisabled(busy)
        .onAppear { start() }
        .onDisappear { stop() }
    }

    private func background(wide: Bool) -> Color {
        if mode == .poster { return Color(red: 0xF7 / 255, green: 0xF7 / 255, blue: 0xF9 / 255) }
        return wide ? Color(red: 0xE9 / 255, green: 0xED / 255, blue: 0xF2 / 255) : Color.white
    }

    // MARK: - Lifecycle

    private func start() {
        guard !didStart else { return }
        didStart = true
        mode = request.source == "card" ? .zoom : (directPoster ? .poster : .receipt)
        promo = LifetimeMemberCampaign.isNewYearReceiptShare(source: request.source, offer: request.offer, now: clock())
        guard mode != .zoom else { return }
        if impression.consume("start") {
            LifetimeShareAnalytics.track(source: request.source, promo: promo,
                                         result: mode == .poster ? .posterView : .receiptView)
        }
        if promo {
            expiryTask = Task { @MainActor in
                let delay = LifetimeMemberCampaign.newYearEnd.timeIntervalSince(clock())
                if delay > 0 {
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled else { return }
                }
                useDailyPoster()
            }
        }
        if mode == .poster { preparePoster() }
    }

    private func stop() {
        generation += 1
        expiryTask?.cancel()
        expiryTask = nil
        toastTask?.cancel()
        toastTask = nil
        posterImage = nil
        rendering = false
        busy = false
    }

    private func close() {
        guard !didClose else { return }
        didClose = true
        stop()
        dismiss()
        onClose()
    }

    private func back() {
        if mode == .zoom && request.source != "card" {
            mode = .receipt
            return
        }
        if mode == .poster && !directPoster {
            mode = .receipt
            return
        }
        close()
    }

    // MARK: - Poster generation

    private func currentPicks() async -> [LifetimePosterProject] {
        let records = await ScoreboardRecordsViewModel.shared.finishedSummariesForPoster()
        let config = QuickStartConfigManager.shared.quickStartConfig
        return LifetimePosterPolicy.picks(records: records, config: config,
                                          isWide: horizontalSizeClass == .regular)
    }

    private func confirmPromotion() async -> LifetimePromotionQuote? {
        if let promotionConfirmation { return await promotionConfirmation() }
        return await LifetimePromotionConfirmation.live(now: clock())
    }

    private func preparePoster() {
        guard !rendering else { return }
        if posterImage != nil, !promo { return }
        if posterImage != nil, promo, let validUntil, clock() < validUntil { return }
        if promo { posterImage = nil }
        rendering = true
        failed = false
        generation += 1
        let gen = generation
        let promoSnapshot = promo
        Task { @MainActor in
            defer { if gen == generation { rendering = false } }
            var price = ""
            var regular: String?
            if promoSnapshot {
                let quote = await confirmPromotion()
                guard gen == generation, promo else { return }
                guard let quote, quote.validUntil > clock() else {
                    useDailyPoster()
                    return
                }
                promoQuote = quote
                price = quote.price
                regular = quote.regular
            }
            let picks = promoSnapshot ? [] : await currentPicks()
            guard gen == generation, promoSnapshot == promo else { return }
            let image = LifetimePosterRenderer.render(promo: promoSnapshot, picks: picks,
                                                      price: price, regular: regular)
            guard gen == generation, promoSnapshot == promo else { return }
            if let image {
                posterImage = image
                failed = false
            } else {
                failed = true
            }
        }
    }

    private func useDailyPoster() {
        guard promo else { return }
        generation += 1
        promo = false
        promoQuote = nil
        posterImage = nil
        failed = false
        rendering = false
        if mode == .poster {
            preparePoster()
            showToast(NSLocalizedString("lifetime_poster_fallback_daily_toast", value: "优惠价未确认或活动已结束，已切换为日常海报", comment: ""))
        }
    }

    private func openPoster() {
        mode = .poster
        preparePoster()
        LifetimeShareAnalytics.track(source: request.source, promo: promo, result: .posterView)
    }

    // MARK: - Export

    private func export(save: Bool) async {
        guard let image = posterImage, !busy, !rendering else { return }
        if promo && LifetimeReceiptPolicy.isQuoteExpired(validUntil: validUntil, now: clock()) {
            promoQuote = nil
            preparePoster()
            showToast(NSLocalizedString("lifetime_poster_requote_toast", value: "正在重新确认优惠价，确认后请再次操作", comment: ""))
            return
        }
        busy = true
        let gen = generation
        let promoSnapshot = promo
        let source = request.source
        defer { busy = false }
        do {
            if save {
                let service = SystemScreenshotPhotoLibraryService()
                var access = service.authorizationStatus()
                if access == .notDetermined { access = await service.requestAuthorization() }
                guard LifetimeSaveDecision.resolve(status: access) == .save else {
                    showToast(NSLocalizedString("lifetime_poster_no_permission_toast", value: "未获得保存授权，请重试", comment: ""))
                    return
                }
                guard gen == generation, mode == .poster else { return }
                if promoSnapshot && LifetimeReceiptPolicy.isQuoteExpired(validUntil: validUntil, now: clock()) {
                    preparePoster()
                    showToast(NSLocalizedString("lifetime_poster_requote_toast", value: "正在重新确认优惠价，确认后请再次操作", comment: ""))
                    return
                }
                try await service.save(image)
                guard gen == generation else { return }
                LifetimeShareAnalytics.track(source: source, promo: promoSnapshot, result: .saved)
                showToast(NSLocalizedString("lifetime_poster_saved_toast", value: "已保存到相册", comment: ""))
            } else {
                guard gen == generation, mode == .poster,
                      !(promoSnapshot && LifetimeReceiptPolicy.isQuoteExpired(validUntil: validUntil, now: clock())) else { return }
                guard let data = image.pngData() else { throw LifetimeExportError.encoding }
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("vip_poster_\(UUID().uuidString).png")
                try data.write(to: url, options: .atomic)
                guard LifetimeSystemShare.present(items: [url, NSLocalizedString("lifetime_poster_share_text", value: "下场比赛，一起记分", comment: "")]) else {
                    throw LifetimeExportError.presentation
                }
                guard gen == generation else { return }
                LifetimeShareAnalytics.track(source: source, promo: promoSnapshot, result: .sharePanel)
            }
        } catch {
            guard gen == generation else { return }
            LifetimeShareAnalytics.track(source: source, promo: promoSnapshot, result: save ? .saveFailed : .shareFailed)
            showToast(save
                ? NSLocalizedString("lifetime_poster_save_failed_toast", value: "保存失败，请重试", comment: "")
                : NSLocalizedString("lifetime_poster_share_failed_toast", value: "暂时无法分享", comment: ""))
        }
    }

    private func shareLink() {
        guard let onShareLink = request.onShareLink, !busy else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                try await onShareLink()
            } catch {
                showToast(NSLocalizedString("lifetime_poster_share_link_failed_toast", value: "分享失败，请重试", comment: ""))
            }
        }
    }

    private func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            if toast == message { toast = nil }
        }
    }

    // MARK: - Receipt

    private func receiptPanel(size: CGSize, wide: Bool) -> some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button { close() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(red: 0x56 / 255, green: 0x58 / 255, blue: 0x61 / 255))
                        .frame(width: 30, height: 30)
                        .background(Color.black.opacity(0.06), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(NSLocalizedString("close", comment: "")))
                .accessibilityIdentifier("lifetime_receipt_close")
            }
            .frame(height: 48)
            .padding(.horizontal, Theme.Inset.control)

            ScrollView {
                VStack(spacing: 0) {
                    ZStack {
                        Circle().fill(Color(red: 0xE9 / 255, green: 0xF7 / 255, blue: 0xEF / 255)).frame(width: 70, height: 70)
                        Circle().fill(Color(red: 0x20 / 255, green: 0x97 / 255, blue: 0x61 / 255)).frame(width: 52, height: 52)
                        Image(systemName: "checkmark")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .padding(.top, Theme.Inset.hero)

                    VStack(spacing: 9) {
                        Text(NSLocalizedString("lifetime_receipt_title", value: "终身会员已开通", comment: ""))
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(Color(red: 0x20 / 255, green: 0x21 / 255, blue: 0x27 / 255))
                        Text(NSLocalizedString("lifetime_receipt_subtitle", value: "感谢你的支持与信任", comment: ""))
                            .font(.system(size: 13))
                            .foregroundStyle(Color(red: 0x73 / 255, green: 0x74 / 255, blue: 0x7D / 255))
                    }
                    .multilineTextAlignment(.center)
                    .padding(.top, Theme.Inset.header)
                    .padding(.bottom, Theme.Inset.panel)

                    LifetimeCardView(code: request.code)
                        .frame(width: 274)
                        .contentShape(Rectangle())
                        .onTapGesture { mode = .zoom }
                        .accessibilityIdentifier("lifetime_receipt_card")

                    Spacer(minLength: 32)

                    VStack(spacing: 5) {
                        if promo {
                            (Text(verbatim: promoPricePrefix)
                                .foregroundColor(Color(red: 0x73 / 255, green: 0x74 / 255, blue: 0x7D / 255))
                             + Text(verbatim: displayedPromoPrice)
                                .foregroundColor(Color(red: 0xC2 / 255, green: 0x2F / 255, blue: 0x29 / 255))
                                .fontWeight(.semibold))
                                .font(.system(size: 13))
                                .padding(.bottom, Theme.Inset.control)
                            primaryButton(NSLocalizedString("lifetime_receipt_share_promo", value: "分享优惠给球友", comment: "")) { openPoster() }
                                .accessibilityIdentifier("lifetime_receipt_poster")
                            secondaryButton(NSLocalizedString("lifetime_receipt_start", value: "开始使用", comment: "")) { close() }
                                .accessibilityIdentifier("lifetime_receipt_start")
                        } else {
                            primaryButton(NSLocalizedString("lifetime_receipt_start", value: "开始使用", comment: "")) { close() }
                                .accessibilityIdentifier("lifetime_receipt_start")
                            secondaryButton(NSLocalizedString("lifetime_receipt_recommend", value: "推荐给球友", comment: "")) { openPoster() }
                                .accessibilityIdentifier("lifetime_receipt_poster")
                        }
                    }
                    .padding(.bottom, Theme.spacing)
                }
                .frame(maxWidth: 360)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Theme.Inset.block)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lifetime_receipt")
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Color(red: 0x20 / 255, green: 0x85 / 255, blue: 0x58 / 255), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }

    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color(red: 0x56 / 255, green: 0x58 / 255, blue: 0x61 / 255))
                .frame(maxWidth: .infinity, minHeight: 50)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }

    // MARK: - Poster preview

    private func posterPanel(size: CGSize, wide: Bool) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button { back() } label: {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color(red: 0x20 / 255, green: 0x21 / 255, blue: 0x27 / 255))
                        .frame(width: 40, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("back"))
                .accessibilityIdentifier("lifetime_poster_back")
                Text(NSLocalizedString("lifetime_poster_title", value: "海报预览", comment: ""))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(red: 0x20 / 255, green: 0x21 / 255, blue: 0x27 / 255))
                    .frame(maxWidth: .infinity)
                Color.clear.frame(width: 40, height: 44)
            }
            .frame(height: 56)
            .padding(.horizontal, Theme.spacing)

            ScrollView {
                VStack(spacing: 12) {
                    posterContent(size: size, wide: wide)
                    if request.onShareLink != nil {
                        Button { shareLink() } label: {
                            Text(NSLocalizedString("lifetime_poster_share_link", value: "分享下载链接", comment: ""))
                                .font(.system(size: 14))
                                .foregroundStyle(Color(red: 0x20 / 255, green: 0x85 / 255, blue: 0x58 / 255))
                                .frame(minHeight: 40)
                                .padding(.horizontal, Theme.padding)
                        }
                        .buttonStyle(.plain)
                        .disabled(busy)
                        .accessibilityIdentifier("lifetime_poster_share_link")
                    } else {
                        Text(NSLocalizedString("lifetime_poster_caption", value: "分享给球友或保存到相册", comment: ""))
                            .font(.system(size: 12))
                            .foregroundStyle(Color(red: 0x73 / 255, green: 0x74 / 255, blue: 0x7D / 255))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.spacing)
            }
            .scrollBounceBehavior(.basedOnSize)

            GeometryReader { row in
                HStack(spacing: 10) {
                    Button { Task { await export(save: true) } } label: {
                        Text(NSLocalizedString("lifetime_poster_save", value: "保存到相册", comment: ""))
                            .font(.system(size: 14))
                            .foregroundStyle(Color(red: 0x20 / 255, green: 0x21 / 255, blue: 0x27 / 255))
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .frame(width: row.size.width * 0.4)
                    .accessibilityIdentifier("lifetime_poster_save")

                    Button { Task { await export(save: false) } } label: {
                        Text(NSLocalizedString("lifetime_poster_share", value: "分享海报", comment: ""))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(promo ? Color(red: 0xD3 / 255, green: 0x2F / 255, blue: 0x2F / 255)
                                              : Color(red: 0x20 / 255, green: 0x85 / 255, blue: 0x58 / 255), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("lifetime_poster_share")
                }
                .disabled(posterImage == nil || busy || rendering)
                .opacity(posterImage == nil || busy || rendering ? 0.5 : 1)
            }
            .frame(height: 48)
            .padding(.horizontal, Theme.Inset.block)
            .padding(.top, Theme.Inset.control)
            .padding(.bottom, Theme.Inset.large)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lifetime_poster_preview")
    }

    private func posterContent(size: CGSize, wide: Bool) -> some View {
        let artwork = promo ? LifetimePosterRenderer.promoSize : LifetimePosterRenderer.dailySize
        let aspect = artwork.width / artwork.height
        // Reserve the header, actions, scroll padding, spacing and caption/link.
        let availableHeight = size.height - 56 - 76 - 24 - 12 - (request.onShareLink == nil ? 18 : 40)
        let fittingWidth = max(210, availableHeight * aspect)
        let maxWidth = min(size.width - 40, wide ? fittingWidth : min(360, fittingWidth))
        return ZStack {
            if rendering {
                ProgressView().controlSize(.large)
            } else if let posterImage {
                Image(uiImage: posterImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(color: Color.black.opacity(0.08), radius: 10, x: 0, y: 4)
                    .accessibilityIdentifier("lifetime_poster_image")
            } else {
                Button { preparePoster() } label: {
                    Text(NSLocalizedString("lifetime_poster_failed_retry", value: "海报生成失败，点击重试", comment: ""))
                        .font(.system(size: 14))
                        .foregroundStyle(.white)
                        .padding(.horizontal, Theme.Inset.large)
                        .frame(minHeight: 44)
                        .background(Color(red: 0x20 / 255, green: 0x85 / 255, blue: 0x58 / 255), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("lifetime_poster_retry")
            }
        }
        .frame(width: maxWidth, height: maxWidth / aspect)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Theme.Inset.block)
    }

    // MARK: - Zoomed card

    private func zoomPanel(size: CGSize) -> some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button { back() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(red: 0x20 / 255, green: 0x21 / 255, blue: 0x27 / 255))
                        .frame(width: 30, height: 30)
                        .background(Color.black.opacity(0.06), in: Circle())
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(NSLocalizedString("close", comment: "")))
                .accessibilityIdentifier("lifetime_card_zoom_close")
            }
            .frame(height: 48)
            .padding(.horizontal, Theme.Inset.control)

            GeometryReader { geo in
                LifetimeCardView(code: request.code)
                    .frame(maxWidth: min(680, max(1, geo.size.height) * 360 / 208))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onTapGesture { back() }
                    .accessibilityIdentifier("lifetime_card_zoom")
            }
            .padding(.horizontal, Theme.Inset.block)
        }
    }
}

#if DEBUG
/// Explicit DEBUG-only fixture used by VisualAudit screenshots. It renders the real
/// receipt/poster views without touching StoreKit transactions or real accounts.
struct LifetimePreviewFixtureView: View {
    let kind: String
    @State private var request: LifetimeOverlayRequest?

    private var configuration: (source: String, offer: Bool, code: String, price: String?, regular: String?) {
        switch kind {
        case "receipt_promo": return ("weekend_checkout", true, "JF2027-0001", "¥20.00", "¥48.00")
        case "receipt_regular": return ("vip_checkout", false, "JF2027-0001", "¥20.00", "¥48.00")
        case "poster_daily": return ("member_center", false, "JF2027-0001", nil, nil)
        case "poster_promo": return ("weekend_checkout", true, "JF2027-0001", "¥20.00", "¥48.00")
        case "me_poster": return ("me_tab", false, "", nil, nil)
        default: return ("member_center", false, "JF2027-0001", nil, nil)
        }
    }

    /// Promo fixtures use a fixed in-window Beijing time so screenshots do not
    /// depend on when the audit runs; the injected quote mirrors the iOS ¥20 price.
    private var fixtureClock: @MainActor () -> Date {
        let promo = kind == "receipt_promo" || kind == "poster_promo"
        guard promo, let fixed = ISO8601DateFormatter().date(from: "2026-12-31T04:00:00Z") else { return { Date() } }
        return { fixed }
    }

    var body: some View {
        let clock = fixtureClock
        Theme.backgroundColor.ignoresSafeArea()
            .onAppear {
                let config = configuration
                request = LifetimeOverlayRequest(source: config.source, offer: config.offer, code: config.code,
                                                 quotedPrice: config.price, quotedRegular: config.regular)
            }
            .fullScreenCover(item: $request) { item in
                LifetimeOverlayContent(request: item, onClose: { request = nil }, promotionConfirmation: {
                    let now = clock()
                    guard let until = LifetimeReceiptPolicy.promoValidity(confirmedAt: now, now: now) else { return nil }
                    return LifetimePromotionQuote(price: "¥20.00", regular: "¥48.00", validUntil: until)
                }, now: clock)
            }
    }
}
#endif
