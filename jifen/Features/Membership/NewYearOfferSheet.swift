import SwiftUI

struct NewYearOfferSheet: View {
    let price: NewYearOfferPrice
    let signedIn: Bool
    let checkout: @MainActor @Sendable (NewYearCheckout) async -> String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    @Environment(\.layoutDirection) private var direction
    @State private var contentHeight: CGFloat = 510
    @State private var agreed = false
    @State private var busy = false
    @State private var feedback: String?
    @State private var agreementPage: MembershipAgreementPage?

    private var accent: Color {
        scheme == .dark ? Color(red: 1, green: 0.59, blue: 0.58) : Color(red: 0.77, green: 0.1, blue: 0.15)
    }

    // Display Apple's scheduled dates, not the UTC dates of a particular storefront's rollout.
    private var period: String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        let first = formatter.string(from: NewYearLifetimeOffer.firstDay)
        let last = formatter.string(from: NewYearLifetimeOffer.lastDay)
        return first + " – " + last
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    NewYearScoreArtwork()
                        .frame(height: 157)
                    Text(NSLocalizedString("new_year_title", comment: ""))
                        .font(.title.bold())
                        .minimumScaleFactor(0.78)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 5)
                    Text(verbatim: period)
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.top, 5)
                    ticket.padding(.top, 18)
                    agreement.padding(.vertical, 6)
                    Button {
                        guard agreed else {
                            feedback = NSLocalizedString(signedIn ? "vip_agreement_hint" : "vip_agreement_hint_signed_out", comment: "")
                            return
                        }
                        run(.purchase)
                    } label: {
                        HStack {
                            if busy { ProgressView().tint(.white) }
                            Text(verbatim: price.buyLabel)
                                .font(.headline)
                                .minimumScaleFactor(0.78)
                                .padding(.horizontal, Theme.spacing)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(NewYearLifetimeOffer.red, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("new_year_2027_buy")
                    HStack(spacing: 18) {
                        NavigationLink {
                            benefits
                        } label: {
                            Text(NSLocalizedString("vip_features_title", comment: ""))
                                .frame(minHeight: 44)
                        }
                        Divider().frame(height: 13)
                        Button { run(.restore) } label: {
                            Text(NSLocalizedString("membership_restore", comment: ""))
                                .frame(minHeight: 44)
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, Theme.xs)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 22)
                .padding(.top, Theme.lg)
                .padding(.bottom, Theme.sm)
                .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { height in
                    contentHeight = height
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(sheetBackground)
            .overlay(alignment: .topTrailing) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                        .background(.quaternary, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(NSLocalizedString("close", comment: "")))
                .accessibilityIdentifier("new_year_2027_close")
                .padding(10)
            }
            .toolbar(.hidden, for: .navigationBar)
            .disabled(busy)
        }
        .interactiveDismissDisabled(busy)
        .presentationBackground(Color(uiColor: .systemBackground))
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(max(486, contentHeight)), .large])
        .presentationDragIndicator(.visible)
        .sheet(item: $agreementPage) { page in
            NavigationStack {
                MembershipAgreementWebPage(page: page)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(NSLocalizedString("close", comment: "")) { agreementPage = nil }
                        }
                    }
            }
        }
        .alert(feedback ?? "", isPresented: Binding(get: { feedback != nil }, set: { if !$0 { feedback = nil } })) {
            Button(NSLocalizedString("confirm", comment: "")) { feedback = nil }
        }
    }

    private var ticket: some View {
        let line = accent.opacity(0.26)
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text(NSLocalizedString("membership_lifetime_plan_title", comment: ""))
                    .font(.headline)
                Text(NSLocalizedString("vip_one_time_purchase", comment: ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, Theme.padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            Path { path in
                path.move(to: .zero)
                path.addLine(to: CGPoint(x: 0, y: 51))
            }
            .stroke(line, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .frame(width: 1, height: 51)
            VStack(spacing: 2) {
                Text(verbatim: price.current)
                    .font(.title2.bold().monospacedDigit())
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Text(verbatim: price.regular)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .font(.footnote)
                    .strikethrough()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 5)
            .frame(width: 118)
        }
        .padding(.vertical, Theme.spacing)
        .frame(minHeight: 80)
        .background {
            let shape = NewYearTicket(rtl: direction == .rightToLeft)
            // The path already accounts for layout direction. Keep fill and stroke in one coordinate system.
            ZStack {
                shape.fill(accent.opacity(0.05))
                shape.stroke(line, lineWidth: 1)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("new_year_2027_ticket")
    }

    private var agreement: some View {
        var text = AttributedString(NSLocalizedString("vip_agreement_plain_prefix", comment: ""))
        if !signedIn {
            var user = AttributedString(NSLocalizedString("vip_user_agreement_link", comment: ""))
            user.link = LegalDocuments.termsURL
            text += user
            text += AttributedString(NSLocalizedString("vip_agreement_link_separator", comment: ""))
        }
        var member = AttributedString(NSLocalizedString("vip_membership_agreement_link", comment: ""))
        member.link = LegalDocuments.membershipAgreementURL
        text += member

        return HStack(spacing: 0) {
            Button { agreed.toggle() } label: {
                Image(systemName: agreed ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundStyle(agreed ? accent : Color.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(NSLocalizedString("vip_agreement_plain_prefix", comment: "")))
            .accessibilityAddTraits(agreed ? .isSelected : [])
            .accessibilityIdentifier("new_year_2027_agree")
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .tint(accent)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .environment(\.openURL, OpenURLAction { url in
                    agreementPage = MembershipAgreementPage(kind: url == LegalDocuments.termsURL ? .user : .membership)
                    return .handled
                })
        }
    }

    private var sheetBackground: some View {
        LinearGradient(colors: [NewYearLifetimeOffer.red.opacity(0.075), .clear],
                       startPoint: .top, endPoint: .center)
            .background(Color(uiColor: .systemBackground))
            .ignoresSafeArea()
    }

    private var benefits: some View {
        VStack(spacing: 0) {
            NewYearBenefitsHeader()
            List {
                ForEach(MembershipView.benefits, id: \.0) { key, title, icon in
                    Label(NSLocalizedString(key, value: title, comment: ""), systemImage: icon)
                        .frame(minHeight: 34)
                        .listRowBackground(accent.opacity(0.05))
                }
            }
            .tint(accent)
            .contentMargins(.top, 12, for: .scrollContent)
            .scrollContentBackground(.hidden)
        }
        .background(sheetBackground)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func run(_ action: NewYearCheckout) {
        guard !busy else { return }
        busy = true
        Task {
            feedback = await checkout(action)
            busy = false
        }
    }
}

/// Keep the same navigation bar visibility on both sides of the push, so the sheet's top inset stays fixed.
private struct NewYearBenefitsHeader: View {
    @Environment(\.dismiss) private var pop

    var body: some View {
        Text(NSLocalizedString("vip_features_title", comment: ""))
            .font(.headline)
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 52)
            .frame(maxWidth: .infinity, minHeight: 44)
            .overlay(alignment: .leading) {
                Button { pop() } label: {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel(Text("back"))
                .accessibilityIdentifier("new_year_2027_back")
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, Theme.spacing)
    }
}

private struct NewYearTicket: Shape {
    let rtl: Bool
    func path(in rect: CGRect) -> Path {
        let x = rtl ? rect.minX + 118 : rect.maxX - 118
        var path = Path(roundedRect: rect, cornerRadius: 14)
        for y in [rect.minY, rect.maxY] {
            path = path.subtracting(Path(ellipseIn: CGRect(x: x - 6, y: y - 6, width: 12, height: 12)))
        }
        return path
    }
}

private struct NewYearScoreArtwork: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var raised = false

    // The shared artwork uses a 320 × 170 canvas and a three-frame 20 / 26 / 27 strip.
    private static let phone = image("new_year_2027_phone")
    private static let scores = image("new_year_2027_scores")
    private static let star = image("new_year_2027_star")

    private static func image(_ name: String) -> Image {
        guard let data = NSDataAsset(name: name)?.data, let image = UIImage(data: data) else {
            return Image(systemName: "sparkle")
        }
        return Image(uiImage: image)
    }

    var body: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / 320, geometry.size.height / 170)
            ZStack(alignment: .topLeading) {
                Self.phone.resizable().frame(width: 320, height: 170)
                // Opaque captions match the two solid panels in the shared phone asset.
                greeting("new_year_greeting_left", panel: Color(red: 1, green: 59 / 255, blue: 48 / 255))
                    .position(x: 105, y: 54)
                greeting("new_year_greeting_right", panel: Color(red: 0, green: 122 / 255, blue: 1))
                    .position(x: 214, y: 54)
                score(frame: 0).offset(x: 65, y: 69)
                score(frame: raised || reduceMotion ? 2 : 1).offset(x: 174, y: 69)
                Self.star.resizable().frame(width: 14, height: 14).position(x: 28, y: 39)
                Self.star.resizable().frame(width: 18, height: 18).position(x: 292, y: 131)
            }
            .frame(width: 320, height: 170)
            .scaleEffect(scale)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 0.52).delay(0.42)) { raised = true }
        }
    }

    private func greeting(_ key: String, panel: Color) -> some View {
        Text(verbatim: NSLocalizedString(key, comment: ""))
            .font(.system(size: 16, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.64)
            .frame(width: 99, height: 24)
            .background(panel)
    }

    private func score(frame: CGFloat) -> some View {
        Self.scores.resizable()
            .frame(width: 81, height: 171)
            .offset(y: -57 * frame)
            .frame(width: 81, height: 57, alignment: .top)
            .clipped()
    }
}
