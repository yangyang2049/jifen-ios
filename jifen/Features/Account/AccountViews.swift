import PhotosUI
import SwiftUI
import UIKit

struct AccountCenterView: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        Group {
            switch session.state {
            case .restoring:
                ProgressView()
            case .signedOut:
                AccountLoginView()
            case .authenticated:
                AccountProfileView()
            }
        }
        .navigationTitle(NSLocalizedString("account_title", value: "账户", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}

struct AccountLoginSheet: View {
    var dismissOnAuthentication = true
    var message: String? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var session
    /// 初始高度按 SE2 等 667pt 高度屏幕校准，确保标题、三个登录入口与底部协议行
    /// 在初始视图完整可见；字号放大或内容增多时仍可滚动，也可上拉到 `.large`。
    static let compactDetentHeight: CGFloat = 500
    @State private var selectedDetent: PresentationDetent = .height(AccountLoginSheet.compactDetentHeight)

    var body: some View {
        NavigationStack {
            AccountLoginView(
                onOpenLegal: { selectedDetent = .large },
                onOpenPasswordLogin: { selectedDetent = .large },
                message: message
            )
            .navigationTitle(NSLocalizedString("account_login_title", value: "登录", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ModalCloseButton { dismiss() }
                }
            }
        }
        .presentationDetents([.height(Self.compactDetentHeight), .large], selection: $selectedDetent)
        .presentationDragIndicator(.visible)
        .presentationSizing(.form)
        .accessibilityIdentifier("account_login_sheet")
        .interactiveDismissDisabled(session.isWorking)
        .onChange(of: session.isAuthenticated) { _, isAuthenticated in
            if isAuthenticated && dismissOnAuthentication { dismiss() }
        }
    }
}

private enum LoginLegalDocument: String, Identifiable, Hashable {
    case terms
    case privacy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .terms:
            NSLocalizedString("terms_of_service", value: "用户协议", comment: "")
        case .privacy:
            NSLocalizedString("privacy_policy", value: "隐私政策", comment: "")
        }
    }

    var linkTitle: String {
        switch self {
        case .terms:
            NSLocalizedString("account_login_agreement_terms", value: "《服务条款》", comment: "")
        case .privacy:
            NSLocalizedString("account_login_agreement_privacy", value: "《隐私政策》", comment: "")
        }
    }

    var url: URL {
        switch self {
        case .terms: LegalDocuments.termsURL
        case .privacy: LegalDocuments.privacyURL
        }
    }
}

private struct AccountLoginView: View {
    @Environment(SessionStore.self) private var session
    @State private var agreementAccepted = false
    @State private var agreementError: String?
    @State private var presentsLoginNotice = false
    @State private var legalDocument: LoginLegalDocument?
    @State private var showPasswordLogin = false
    var onOpenLegal: () -> Void = {}
    var onOpenPasswordLogin: () -> Void = {}
    var message: String? = nil

    private var appLanguage: String { Bundle.main.preferredLocalizations.first ?? "en" }
    #if STAGING
    @State private var showStagingToken = false
    @State private var stagingToken = ""
    #endif

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                AppLogoImage(size: 72)
                    .padding(.top, Theme.spacing)
                Text(message ?? NSLocalizedString("account_login_subtitle", value: "登录后同步常用数据、反馈和实时比分", comment: ""))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if WechatLoginPolicy.supports(language: appLanguage) {
                    Button {
                        guard ProductionWechatAuthProvider.isInstalled else {
                            agreementError = WechatAuthError.notInstalled.localizedDescription
                            presentsLoginNotice = true
                            return
                        }
                        guard requireAgreement() else { return }
                        Task {
                            await session.signInWithWechat()
                        }
                    } label: {
                        Text(NSLocalizedString("login_wechat", comment: ""))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color(red: 7 / 255, green: 193 / 255, blue: 96 / 255)))
                    }
                    .buttonStyle(.plain)
                    .disabled(session.isWorking)
                    .accessibilityIdentifier("account_login_wechat")
                }

                AppleIDButton {
                    Task { await startAppleLogin() }
                }
                .frame(height: 50)
                .accessibilityIdentifier("account_login_apple")
                .disabled(session.isWorking)

                // 所有语言和构建渠道都保留账号密码登录。
                if PasswordLoginEntryPolicy.isVisible(language: appLanguage, launchArguments: ProcessInfo.processInfo.arguments) {
                    // 登录入口例外：与上方原生 AppleIDButton 的 10pt 圆角一致，不使用胶囊。
                    Button {
                        onOpenPasswordLogin()
                        showPasswordLogin = true
                    } label: {
                        Text(NSLocalizedString("me_password_login_entry", value: "账号密码登录", comment: ""))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(Theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.controlBackground))
                    }
                    .buttonStyle(.plain)
                    .disabled(session.isWorking)
                    .accessibilityIdentifier("account_login_password")
                }

                loginAgreement

                if session.isWorking {
                    ProgressView()
                }

                #if STAGING
                Text(NSLocalizedString("account_staging_apple_note", value: "Staging 连接隔离测试服务器，登录使用真实 Apple 账号。", comment: ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    if requireAgreement() { showStagingToken = true }
                } label: {
                    Text(NSLocalizedString("staging_token_entry", value: "设置 IAP 测试密钥", comment: ""))
                        .font(.caption)
                }
                #endif

                if let error = agreementError ?? session.lastError {
                    Text(error).font(.footnote).foregroundStyle(Theme.destructiveText).multilineTextAlignment(.center)
                }
            }
            .padding(Theme.lg)
            // 整栏宽度按 Apple 登录按钮的内部上限收口，同级按钮与输入框一起等宽
            // （和账号密码登录页同一顺序：先内边距再限宽，两页正文宽度才一致）。
            .frame(maxWidth: Theme.authContentMaxWidth)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.backgroundColor.ignoresSafeArea())
        .navigationDestination(item: $legalDocument) { document in
            LoginLegalWebPage(document: document)
        }
        .navigationDestination(isPresented: $showPasswordLogin) {
            PasswordLoginView(onOpenLegal: onOpenLegal)
        }
        .appAnalyticsScreen(.loginPage)
        .onChange(of: agreementAccepted) { _, accepted in
            if accepted { agreementError = nil }
        }
        .alert(NSLocalizedString("account_login_title", value: "登录", comment: ""), isPresented: $presentsLoginNotice) {
            Button(NSLocalizedString("confirm", value: "确定", comment: ""), role: .cancel) { }
        } message: {
            Text(agreementError ?? "")
        }
        #if STAGING
        .alert(NSLocalizedString("staging_token_title", value: "Staging 临时密钥", comment: ""), isPresented: $showStagingToken) {
            TextField(NSLocalizedString("staging_token_placeholder", value: "输入临时密钥", comment: ""), text: $stagingToken)
                .textInputAutocapitalization(.never)
            Button(NSLocalizedString("cancel", value: "取消", comment: ""), role: .cancel) { }
            Button(NSLocalizedString("continue", value: "继续", comment: "")) {
                Task {
                    guard requireAgreement() else { return }
                    try? await session.saveStagingToken(stagingToken)
                    await session.signInWithApple()
                }
            }
        } message: {
            Text(NSLocalizedString("staging_token_message", value: "密钥只保存在本机 Keychain，用于受限的 Staging 测试接口。", comment: ""))
        }
        #endif
    }

    private func startAppleLogin() async {
        guard requireAgreement() else { return }
        await session.signInWithApple()
    }

    private func requireAgreement() -> Bool {
        guard agreementAccepted else {
            agreementError = NSLocalizedString(
                "account_login_agreement_hint",
                value: "请先阅读并同意用户协议和隐私政策",
                comment: ""
            )
            presentsLoginNotice = true
            return false
        }
        agreementError = nil
        return true
    }

    private var loginAgreement: some View {
        LoginAgreementBar(agreementAccepted: $agreementAccepted) { document in
            onOpenLegal()
            legalDocument = document
        }
    }
}

/// 账号密码登录页（对齐安卓 PasswordLoginScreen）：
/// 邮箱/手机号 + 密码 + 协议勾选，供自测与审核测试使用。
private struct PasswordLoginView: View {
    @Environment(SessionStore.self) private var session
    var onOpenLegal: () -> Void = {}

    @State private var account = ""
    @State private var password = ""
    @State private var agreementAccepted = false
    @State private var localError: String?
    @State private var legalDocument: LoginLegalDocument?
    @FocusState private var focusedField: Field?

    private enum Field { case account, password }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                AppLogoImage(size: 72)
                    .padding(.top, Theme.Inset.wide)
                Text(NSLocalizedString("me_login_password_title", value: "账号密码登录", comment: ""))
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(Theme.textPrimary)

                TextField(
                    NSLocalizedString("me_login_email_placeholder", value: "请输入邮箱或手机号", comment: ""),
                    text: $account
                )
                .font(.system(size: 16))
                .foregroundColor(Theme.textPrimary)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.username)
                .focused($focusedField, equals: .account)
                .submitLabel(.next)
                .onSubmit { focusedField = .password }
                .padding(.horizontal, Theme.spacing)
                .frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.inputFieldBackground))
                .accessibilityIdentifier("password_login_account")

                SecureField(
                    NSLocalizedString("me_login_password_placeholder", value: "请输入密码", comment: ""),
                    text: $password
                )
                .font(.system(size: 16))
                .foregroundColor(Theme.textPrimary)
                .textContentType(.password)
                .focused($focusedField, equals: .password)
                .submitLabel(.done)
                .onSubmit { Task { await submit() } }
                .padding(.horizontal, Theme.spacing)
                .frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.inputFieldBackground))
                .accessibilityIdentifier("password_login_password")

                Button {
                    Task { await submit() }
                } label: {
                    HStack(spacing: 8) {
                        if session.isWorking {
                            ProgressView()
                                .tint(.white)
                                .frame(width: 20, height: 20)
                            Text(NSLocalizedString("me_password_login_button_loading", value: "登录中...", comment: ""))
                        } else {
                            Text(NSLocalizedString("me_password_login_button", value: "登录", comment: ""))
                        }
                    }
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.textOnPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Capsule().fill(Theme.accentColor.opacity(session.isWorking ? 0.48 : 1)))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("password_login_submit")
                .disabled(session.isWorking)

                LoginAgreementBar(agreementAccepted: $agreementAccepted) { document in
                    onOpenLegal()
                    legalDocument = document
                }

                if let error = localError ?? session.lastError {
                    Text(error).font(.footnote).foregroundStyle(Theme.destructiveText).multilineTextAlignment(.center)
                }
            }
            .padding(Theme.lg)
            // 整栏宽度按 Apple 登录按钮的内部上限收口，同级按钮与输入框一起等宽。
            .frame(maxWidth: Theme.authContentMaxWidth)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.backgroundColor.ignoresSafeArea())
        .navigationDestination(item: $legalDocument) { document in
            LoginLegalWebPage(document: document)
        }
        .onAppear { focusedField = .account }
        .onChange(of: account) { _, _ in localError = nil }
        .onChange(of: password) { _, _ in localError = nil }
        .onChange(of: session.isAuthenticated) { _, authenticated in
            // 登录成功后清掉历史错误，避免返回登录主页时残留。
            if authenticated { localError = nil }
        }
        #if DEBUG
        .toolbar {
            if GroupJoinAuthUITestFixture.enabled {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fixture") { Task { await session.receiveGroupJoinFixtureSession() } }
                        .accessibilityIdentifier("group_receive_fixture_session")
                }
            }
        }
        #endif
        .appAnalyticsScreen(.passwordLoginPage)
    }

    private func submit() async {
        guard !session.isWorking else { return }
        let trimmedAccount = account.trimmingCharacters(in: .whitespacesAndNewlines)
        // 账号允许去掉首尾空白；密码必须原样提交，避免合法密码因客户端改写而无法登录。
        let submittedPassword = password
        if !agreementAccepted {
            localError = NSLocalizedString(
                "account_login_agreement_hint",
                value: "请先阅读并同意用户协议和隐私政策",
                comment: ""
            )
            return
        }
        if trimmedAccount.isEmpty || !PasswordLoginInputValidator.isEmailOrPhoneAccount(trimmedAccount) {
            localError = NSLocalizedString("me_login_enter_email", value: "请输入邮箱或手机号", comment: "")
            return
        }
        if submittedPassword.isEmpty {
            localError = NSLocalizedString("me_login_enter_password", value: "请输入密码", comment: "")
            return
        }
        focusedField = nil
        await session.signInWithEmail(account: trimmedAccount, password: submittedPassword)
    }

}

nonisolated enum PasswordLoginInputValidator {
    /// 对齐安卓 isEmailOrPhoneAccount：包含 @ 视为邮箱，否则按手机号校验。
    static func isEmailOrPhoneAccount(_ value: String) -> Bool {
        if value.contains("@") { return true }
        return value.range(of: #"^\+?[0-9][0-9 -]{5,20}$"#, options: .regularExpression) != nil
    }
}

/// Apple 和微信可用性不影响账号密码入口，兼容旧版 UI 测试启动参数。
nonisolated enum PasswordLoginEntryPolicy {
    static func isVisible(language: String, launchArguments: [String] = []) -> Bool { true }
}

/// 登录协议勾选条（对齐安卓 LoginAgreementBar），登录主页与密码登录页共用。
private struct LoginAgreementBar: View {
    @Binding var agreementAccepted: Bool
    var onOpen: (LoginLegalDocument) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                agreementAccepted.toggle()
            } label: {
                Image(systemName: agreementAccepted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(agreementAccepted ? Theme.accentForeground : Theme.textSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString(
                "account_login_agreement_toggle",
                value: "同意用户协议和隐私政策",
                comment: ""
            ))
            .accessibilityValue(agreementAccepted ? "1" : "0")
            .accessibilityIdentifier("account_login_agreement")

            VStack(alignment: .leading, spacing: 2) {
                Text(NSLocalizedString(
                    "account_login_agreement_prefix",
                    value: "已阅读并同意",
                    comment: ""
                ))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    legalButton(.terms)
                    Text(NSLocalizedString(
                        "account_login_agreement_and",
                        value: "和",
                        comment: ""
                    ))
                    .foregroundStyle(Theme.textSecondary)
                    legalButton(.privacy)
                }
                .font(.footnote)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Theme.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func legalButton(_ document: LoginLegalDocument) -> some View {
        Button(document.linkTitle) {
            onOpen(document)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accentForeground)
        .accessibilityIdentifier("account_login_\(document.rawValue)_link")
    }
}

private struct LoginLegalWebPage: View {
    let document: LoginLegalDocument

    var body: some View {
        AppWebView(url: document.url)
            .background(Theme.backgroundColor)
            .navigationTitle(document.title)
            .navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("account_login_\(document.rawValue)_webview")
            .appAnalyticsScreen(.legalWebPage)
    }
}

// 对齐安卓 ProfileScreen（AccountProfileScreens.kt）：
// 头部卡（头像 + 昵称 + 会员徽章）+ 信息卡（昵称/会员身份/账号ID/注册时间/邮箱）+ 未登录登录按钮。
private struct AccountProfileView: View {
    @Environment(SessionStore.self) private var session
    @State private var showRenameDialog = false
    @State private var showLogoutConfirmation = false
    @State private var showAccountDeletion = false
    @State private var showMembership = false
    @State private var showWechatBinding = false
    @State private var toastMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                ProfileHeaderCard(
                    user: session.user,
                    loggedIn: session.isAuthenticated,
                    isVIP: session.isVIP
                ) { outcome in
                    switch outcome {
                    case .updated:
                        showToastMessage(NSLocalizedString(
                            "me_profile_avatar_update_success",
                            value: "头像已更新",
                            comment: ""
                        ))
                    case .submittedForReview:
                        showToastMessage(NSLocalizedString(
                            "me_profile_avatar_review_submitted",
                            value: "头像已提交审核，审核期间仅自己可见",
                            comment: ""
                        ))
                    case .failed(let message):
                        showToastMessage(message)
                    case .cancelled:
                        break
                    }
                }

                if let moderationLabel = profileModerationLabel {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(moderationLabel)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(Theme.moderationNoticeText)
                        if let reason = profileModerationReason {
                            Text(reason)
                                .font(.system(size: 13))
                                .foregroundColor(Theme.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Theme.Inset.field)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.moderationNoticeBackground))
                    .accessibilityIdentifier("profile_moderation_banner")
                }

                VStack(spacing: 0) {
                    ProfileNicknameRow(
                        label: NSLocalizedString("me_profile_display_name_label", value: "昵称", comment: ""),
                        value: profileDisplayText,
                        showEdit: session.isAuthenticated && session.user != nil
                    ) {
                        showRenameDialog = true
                    }
                    ProfileThinDivider()
                    if session.isVIP {
                        ProfileInfoRow(
                            label: NSLocalizedString("me_profile_vip_status_label", value: "会员状态", comment: ""),
                            value: profileMembershipLabel(session.user, isVIP: true),
                            valueColor: Theme.accentForeground,
                            showChevron: true
                        ) { showMembership = true }
                    } else {
                        ProfileInfoRow(
                            label: NSLocalizedString("me_profile_vip_status_label", value: "会员状态", comment: ""),
                            value: profileMembershipLabel(session.user, isVIP: false),
                            valueColor: Theme.textPrimary,
                            showChevron: false
                        )
                    }
                    ProfileThinDivider()
                    ProfileInfoRow(
                        label: NSLocalizedString("me_profile_account_id", value: "账号 ID", comment: ""),
                        value: displayUserId,
                        showChevron: false
                    ) {
                        copyAccountId()
                    }
                    .disabled(displayUserId == "--")
                    ProfileThinDivider()
                    ProfileInfoRow(
                        label: NSLocalizedString("me_profile_email_label", value: "电子邮箱", comment: ""),
                        value: session.user?.email?.nilIfBlank
                            ?? NSLocalizedString("me_profile_email_not_set", value: "无", comment: ""),
                        showChevron: false
                    )
                    ProfileThinDivider()
                    if let bindings = session.wechatBindingStatus, !bindings.providers.isEmpty {
                        ProfileInfoRow(label: bindingText("login_method"),
                                       value: AccountLoginMethodText.joined(bindings.providers),
                                       richValue: AccountLoginMethodText.currentFirstText(bindings),
                                       showChevron: false)
                        ProfileThinDivider()
                    }
                    ProfileInfoRow(
                        label: NSLocalizedString("me_profile_registered_date_label", value: "注册时间", comment: ""),
                        value: profileRegisteredDate,
                        showChevron: false
                    )
                }
                .background(RoundedRectangle(cornerRadius: 20).fill(Theme.appCardBackground))

                if WechatBindingPolicy.showsEntry(isAuthenticated: session.isAuthenticated,
                    language: Bundle.main.preferredLocalizations.first ?? "en", status: session.wechatBindingStatus) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(bindingText("section")).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, Theme.xs)
                        // 已绑定后仅拦截点击，不整行 disabled：整行禁用会把左侧标签一起压灰。
                        ProfileInfoRow(label: bindingText("bind"),
                            value: bindingText(session.wechatBindingStatus?.wechat.bound == true ? "bound" : "unbound"),
                            valueColor: session.wechatBindingStatus?.wechat.bound == true ? Theme.accentForeground : Theme.textSecondary,
                            showChevron: session.wechatBindingStatus?.wechat.bound != true) {
                                if session.wechatBindingStatus?.wechat.bound != true { showWechatBinding = true }
                            }
                            .disabled(session.isWorking)
                            .background(Theme.appCardBackground, in: RoundedRectangle(cornerRadius: 20))
                            .accessibilityIdentifier("profile_bind_wechat")
                        Text(bindingText("entry_detail")).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, Theme.xs)
                    }
                }
            }
            .padding(Theme.padding)
            .frame(maxWidth: Theme.meTabContentMaxWidth)
            .expandedPhonePageContent(existingHorizontalInset: Theme.pageHorizontalInset)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.backgroundColor.ignoresSafeArea())
        .navigationTitle(NSLocalizedString("me_profile_title", value: "个人资料", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .appAnalyticsScreen(.profilePage)
        .task(id: session.user?.id) { await session.reloadWechatBindingStatus() }
        .sheet(isPresented: $showWechatBinding) { WechatBindingSheet() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    // 退出登录保持中性色（对齐安卓 DropdownMenuItem textPrimary，不用 destructive 红色）。
                    Button {
                        showLogoutConfirmation = true
                    } label: {
                        Label(
                            NSLocalizedString("account_logout", value: "退出登录", comment: ""),
                            systemImage: "rectangle.portrait.and.arrow.right"
                        )
                    }
                    Button(role: .destructive) {
                        showAccountDeletion = true
                    } label: {
                        Label {
                            Text(NSLocalizedString("account_delete", value: "注销账号", comment: ""))
                        } icon: {
                            Image(uiImage: Theme.redTrashIcon)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .disabled(!session.isAuthenticated || session.isWorking)
                .accessibilityLabel(NSLocalizedString("more", value: "更多", comment: ""))
            }
        }
        .navigationDestination(isPresented: $showAccountDeletion) {
            AccountDeletionView()
        }
        .navigationDestination(isPresented: $showMembership) {
            MembershipView()
        }
        .overlay {
            if let toastMessage {
                VStack {
                    Spacer()
                    Text(toastMessage)
                        .font(.system(size: 14))
                        .foregroundColor(.white)
                        .padding(.horizontal, Theme.padding)
                        .padding(.vertical, Theme.Inset.control)
                        .background(Capsule().fill(Color.black.opacity(0.75)))
                        .padding(.bottom, Theme.Inset.footer)
                }
                .transition(.opacity)
            }
        }
        .sheet(isPresented: $showRenameDialog) {
            NicknameEditDialog(
                initialName: profileDisplayText,
                onDismiss: { showRenameDialog = false },
                onSubmit: { name in
                    switch await session.updateProfile(name: name) {
                    case .updated:
                        showRenameDialog = false
                        return nil
                    case .submittedForReview:
                        showRenameDialog = false
                        showToastMessage(NSLocalizedString(
                            "me_profile_nickname_review_submitted",
                            value: "昵称已提交审核，审核期间仅自己可见",
                            comment: ""
                        ))
                        return nil
                    case .failed(let message):
                        return message
                    case .cancelled:
                        return nil
                    }
                }
            )
        }
        .alert(
            NSLocalizedString("account_logout_confirm_title", value: "退出登录", comment: ""),
            isPresented: $showLogoutConfirmation
        ) {
            Button(NSLocalizedString("account_logout", value: "退出登录", comment: ""), role: .destructive) {
                Task { await session.logout() }
            }
            Button(NSLocalizedString("cancel", value: "取消", comment: ""), role: .cancel) { }
        } message: {
            Text(logoutConfirmMessage)
        }
    }

    /// 退出登录确认文案：跨设备同步进行中时附加断开同步的说明（对齐安卓/鸿蒙端）。
    private var logoutConfirmMessage: String {
        var message = NSLocalizedString(
            "account_logout_confirm_message",
            value: "确定要退出当前账号吗？",
            comment: ""
        )
        if CloudSyncSession.shared.isActive {
            message += "\n\n" + NSLocalizedString(
                "account_logout_confirm_syncing",
                value: "正在进行跨设备同步，退出登录会断开同步，观看端将无法继续接收比分更新。",
                comment: ""
            )
        }
        return message
    }

    private var profileDisplayText: String {
        guard let user = session.user else {
            return NSLocalizedString("me_account_logged_out", value: "未登录", comment: "")
        }
        return [user.nickname, user.name, user.email, user.id]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank }
            .first ?? NSLocalizedString("me_account_logged_in", value: "已登录", comment: "")
    }

    private var displayUserId: String {
        (session.user?.uid?.nilIfBlank ?? session.user?.id.nilIfBlank) ?? "--"
    }

    /// 按昵称→头像的固定顺序展示，去重但不打乱顺序。
    private func joinedUnique(_ values: [String], separator: String) -> String? {
        var seen = Set<String>()
        let unique = values.filter { seen.insert($0).inserted }
        return unique.isEmpty ? nil : unique.joined(separator: separator)
    }

    private var profileModerationLabel: String? {
        guard let user = session.user else { return nil }
        return ProfileModerationBanner.label(
            nameVisibility: user.nameVisibility,
            avatarVisibility: user.avatarVisibility
        )
    }

    private var profileModerationReason: String? {
        joinedUnique(
            [session.user?.nameModerationReviewReason, session.user?.avatarModerationReviewReason]
                .compactMap { $0?.nilIfBlank },
            separator: "\n"
        )
    }

    private var profileRegisteredDate: String {
        guard let createdAt = session.user?.createdAt, createdAt > 0 else { return "--" }
        let millis = createdAt < 10_000_000_000 ? createdAt * 1000 : createdAt
        let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000)
        return DateFormatter.localizedString(from: date, dateStyle: .short, timeStyle: .none)
    }

    private func copyAccountId() {
        let id = displayUserId
        guard id != "--" else { return }
        UIPasteboard.general.string = id
        showToastMessage(NSLocalizedString("me_profile_account_id_copied", value: "账号 ID 已复制", comment: ""))
    }

    private func showToastMessage(_ message: String) {
        withAnimation(.easeInOut(duration: 0.2)) { toastMessage = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation(.easeInOut(duration: 0.2)) {
                if toastMessage == message { toastMessage = nil }
            }
        }
    }
}

private extension String {
    var nilIfBlank: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
    }
}

/// 注销账号页（对齐安卓 AccountDeletionScreen）：
/// 影响说明卡 + VIP 会员警告卡 + 红色注销按钮 + 系统 Alert 二次确认。
struct AccountDeletionView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var purchaseManager = StoreKitPurchaseManager.shared
    @State private var loading = true
    @State private var submitting = false
    @State private var showConfirm = false
    @State private var errorMessage: String?
    @State private var toastMessage: String?
    @State private var renewalDecision: AccountDeletionRenewalDecision?
    @State private var renewalChecking = true
    @State private var hasLoadedOnce = false
    @State private var renewalManageHintVisible = false
    @State private var renewalManageFailed = false
    @State private var renewalGuideFailed = false

    /// 安卓 ToolWhistleRed
    private let whistleRed = Theme.Profile.whistle

    var body: some View {
        ZStack {
            Theme.backgroundColor.ignoresSafeArea()

            if loading {
                ProgressView()
                    .tint(Theme.accentForeground)
            } else {
                ScrollView {
                    VStack(spacing: 14) {
                        impactCard

                        if renewalChecking && hasActiveMembership {
                            renewalCheckingCard
                        } else if let renewalDecision, renewalDecision.showNotice {
                            renewalCard(renewalDecision)
                        }

                        if hasActiveMembership {
                            membershipWarningCard
                        }

                        if let errorMessage, !errorMessage.isEmpty {
                            Text(errorMessage)
                                .font(.system(size: 14))
                                .foregroundColor(whistleRed)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                        }

                        applyButton
                            .padding(.top, Theme.xs)
                    }
                    .padding(Theme.padding)
                    .frame(maxWidth: Theme.meTabContentMaxWidth)
                    .expandedPhonePageContent(existingHorizontalInset: Theme.pageHorizontalInset)
                    .frame(maxWidth: .infinity)
                }
            }

            if let toastMessage {
                VStack {
                    Spacer()
                    Text(toastMessage)
                        .font(.system(size: 14))
                        .foregroundColor(.white)
                        .padding(.horizontal, Theme.padding)
                        .padding(.vertical, Theme.Inset.control)
                        .background(Capsule().fill(Color.black.opacity(0.75)))
                        .padding(.bottom, Theme.Inset.footer)
                }
                .transition(.opacity)
            }
        }
        .navigationTitle(NSLocalizedString("account_deletion_title", value: "注销账号", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .appAnalyticsScreen(.accountDeletionPage)
        .task {
            await loadPage()
        }
        .onChange(of: scenePhase) { _, phase in
            // 从订阅管理页/官方指引返回后仅刷新只读状态，不自动弹确认框、不自动提交注销。
            guard phase == .active, hasLoadedOnce, !submitting, !renewalChecking else { return }
            Task { await refreshRenewalDecision(showChecking: false, reloadProfile: true) }
        }
        .alert(
            NSLocalizedString("account_deletion_confirm_title", value: "确认注销账号？", comment: ""),
            isPresented: $showConfirm
        ) {
            Button(NSLocalizedString("account_deletion_confirm_action", value: "确认注销", comment: ""), role: .destructive) {
                Task { await submit() }
            }
            Button(NSLocalizedString("account_deletion_confirm_cancel", value: "再想想", comment: ""), role: .cancel) { }
        } message: {
            Text(confirmMessage)
        }
    }

    private var isVIP: Bool { session.user?.isVIP == true }

    private var hasActiveMembership: Bool {
        isVIP || purchaseManager.hasLocalEntitlement
    }

    private var membershipWarningText: String {
        NSLocalizedString(
            "account_deletion_membership_warning_general",
            value: "当前账号存在有效会员权益。注销账号将一并删除该会员权益，且不可人工恢复。",
            comment: ""
        )
    }

    private var confirmMessage: String {
        let base = NSLocalizedString(
            "account_deletion_confirm_message",
            value: "注销后，你的账号和账号相关数据将被删除或匿名化处理，此操作无法恢复。",
            comment: ""
        )
        var parts = [base]
        if hasActiveMembership { parts.append(membershipWarningText) }
        let reminder = renewalDecision?.dialogReminder ?? (hasActiveMembership ? .unknown : .none)
        switch reminder {
        case .on:
            parts.append(NSLocalizedString(
                "account_deletion_renewal_confirm_on",
                value: "注销不会自动取消自动续费，请先取消自动续费后再注销账号。",
                comment: ""
            ))
        case .unknown:
            parts.append(NSLocalizedString(
                "account_deletion_renewal_confirm_unknown",
                value: "如已开通自动续费，注销后仍可能被扣费，请先在原购买渠道取消。",
                comment: ""
            ))
        case .none:
            break
        }
        return parts.joined(separator: "\n\n")
    }

    private func loadPage() async {
        await session.reloadProfile()
        loading = false
        guard session.user != nil else {
            renewalChecking = false
            dismiss()
            return
        }
        hasLoadedOnce = true
        // 页面先展示「正在检查自动续费状态…」，不阻塞注销页渲染。
        await refreshRenewalDecision(showChecking: true, reloadProfile: false)
    }

    private func refreshRenewalDecision(showChecking: Bool, reloadProfile: Bool) async {
        if showChecking { renewalChecking = true }
        if reloadProfile { _ = await session.reloadProfile() }
        guard let user = session.user, !submitting else {
            renewalChecking = false
            return
        }
        let lookup = await AccountSubscriptionStatusLookup.fetch()
        guard session.user?.id == user.id, !submitting else {
            renewalChecking = false
            return
        }
        let facts = AccountDeletionRenewalFacts(
            membership: AccountDeletionRenewalPolicy.membershipSource(from: user, profileUnavailable: false),
            lookup: lookup,
            localStore: purchaseManager.localRenewalFacts
        )
        renewalDecision = AccountDeletionRenewalPolicy.evaluate(facts)
        renewalManageFailed = false
        renewalGuideFailed = false
        renewalChecking = false
    }

    private var impactCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(NSLocalizedString("account_deletion_impact_title", value: "注销前请确认", comment: ""))
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(Theme.textPrimary)
                .padding(.bottom, Theme.spacing)

            impactRow(NSLocalizedString(
                "account_deletion_impact_account",
                value: "你的账号资料和登录身份将被删除或匿名化处理。",
                comment: ""
            ))
            impactRow(NSLocalizedString(
                "account_deletion_impact_feedback",
                value: "你发布的反馈等账号相关内容可能被删除或匿名化处理。",
                comment: ""
            ))
            impactRow(NSLocalizedString(
                "account_deletion_impact_local_data",
                value: "本机计分记录、预约、常用名称和设置不会被删除。",
                comment: ""
            ))
            impactRow(NSLocalizedString(
                "account_deletion_impact_irreversible",
                value: "注销完成后，该账号无法恢复。",
                comment: ""
            ))
        }
        .padding(Theme.Inset.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.appCardBackground))
    }

    private func impactRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(Theme.accentColor)
                .frame(width: 5, height: 5)
                .padding(.top, Theme.Inset.chip)
            Text(text)
                .font(.system(size: 14))
                .foregroundColor(Theme.textSecondary)
                .lineSpacing(5)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Theme.Inset.compact)
    }

    private var renewalCheckingCard: some View {
        HStack(spacing: 10) {
            ProgressView()
                .tint(Theme.accentForeground)
            Text(NSLocalizedString("account_deletion_renewal_checking", value: "正在检查自动续费状态…", comment: ""))
                .font(.system(size: 14))
                .foregroundColor(Theme.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, Theme.Inset.field)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.appCardBackground))
    }

    private func renewalAccentColor(_ decision: AccountDeletionRenewalDecision) -> Color {
        switch decision.kind {
        case .autoRenewOn: return whistleRed
        case .unknown: return Color.orange
        case .autoRenewOff, .lifetimeNoRenewal, .noMembership: return Theme.accentForeground
        }
    }

    private func renewalTitle(_ decision: AccountDeletionRenewalDecision) -> String {
        switch decision.kind {
        case .autoRenewOn:
            return NSLocalizedString("account_deletion_renewal_on_title", value: "自动续费仍在生效", comment: "")
        case .unknown:
            return NSLocalizedString("account_deletion_renewal_unknown_title", value: "取消自动续费提醒", comment: "")
        case .autoRenewOff:
            return NSLocalizedString("account_deletion_renewal_off_title", value: "自动续费已关闭", comment: "")
        case .lifetimeNoRenewal:
            return NSLocalizedString("account_deletion_renewal_lifetime_title", value: "终身会员无需取消续费", comment: "")
        case .noMembership:
            return ""
        }
    }

    private func renewalMessage(_ decision: AccountDeletionRenewalDecision) -> String {
        switch decision.kind {
        case .autoRenewOn:
            return NSLocalizedString(
                "account_deletion_renewal_on_message",
                value: "当前账号已开通自动续费。注销账号不会自动取消订阅，注销后仍可能被扣费，请先在原购买渠道取消自动续费。",
                comment: ""
            )
        case .unknown:
            return NSLocalizedString(
                "account_deletion_renewal_unknown_message",
                value: "注销账号不会自动取消订阅。如已开通自动续费，注销后仍可能被扣费，请先在原购买渠道取消自动续费。",
                comment: ""
            )
        case .autoRenewOff:
            if let date = decision.expiresAt {
                let text = DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .none)
                return String(
                    format: NSLocalizedString(
                        "account_deletion_renewal_off_message_with_date",
                        value: "当前订阅已关闭自动续费，会员权益可使用至 %@，到期后不会自动扣费。注销账号后，未到期的会员权益仍将无法恢复。",
                        comment: ""
                    ),
                    text
                )
            }
            return NSLocalizedString(
                "account_deletion_renewal_off_message_no_date",
                value: "当前订阅已关闭自动续费，到期后不会自动扣费。注销账号后，未到期的会员权益仍将无法恢复。",
                comment: ""
            )
        case .lifetimeNoRenewal:
            return NSLocalizedString(
                "account_deletion_renewal_lifetime_message",
                value: "当前为终身会员，不存在自动续费，无需取消。注销账号后，终身会员权益将一并删除且无法恢复。",
                comment: ""
            )
        case .noMembership:
            return ""
        }
    }

    private func renewalIsActionRelevant(_ decision: AccountDeletionRenewalDecision) -> Bool {
        decision.kind == .autoRenewOn || decision.kind == .unknown
    }

    private func renewalGuideText(_ channel: AccountRenewalChannel) -> String {
        switch channel {
        case .appleIAP:
            return NSLocalizedString(
                "account_deletion_renewal_apple_guide",
                value: "取消方式：打开 设置 > 你的姓名 > 订阅，选择对应服务并点击取消订阅。",
                comment: ""
            )
        case .huaweiIAP:
            return NSLocalizedString(
                "account_deletion_renewal_huawei_guide",
                value: "取消方式：打开 设置 > 华为帐号 > 付款与账单 > 自动续费，选择并取消对应服务。",
                comment: ""
            )
        case .wechat:
            return NSLocalizedString(
                "account_deletion_renewal_wechat_guide",
                value: "取消方式：打开微信 我 > 服务 > 钱包 > 支付设置 > 自动续费，选择并关闭对应服务。",
                comment: ""
            )
        case .googlePlay:
            return NSLocalizedString(
                "account_deletion_renewal_google_play_guide",
                value: "取消方式：打开 Google Play 商店 > 个人资料图标 > 付款和订阅 > 订阅，选择对应服务并取消订阅。",
                comment: ""
            )
        case .other, .unknown:
            return NSLocalizedString(
                "account_deletion_renewal_other_guide",
                value: "取消方式：请前往原购买渠道取消自动续费（如 App Store：设置 > 你的姓名 > 订阅；微信：我 > 服务 > 钱包 > 支付设置 > 自动续费；支付宝：我的 > 设置 > 支付设置 > 自动续费/免密支付）。",
                comment: ""
            )
        }
    }

    private func renewalCard(_ decision: AccountDeletionRenewalDecision) -> some View {
        let accent = renewalAccentColor(decision)
        let guideLanguage = AccountSubscriptionManagementLinks.preferredLanguageCode()
        let hasGuideURL = AccountSubscriptionManagementLinks.guideURL(for: decision.channel, language: guideLanguage) != nil
        return VStack(alignment: .leading, spacing: 10) {
            Text(renewalTitle(decision))
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(accent)
            Text(renewalMessage(decision))
                .font(.system(size: 14))
                .foregroundColor(Theme.textPrimary)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)

            if decision.multipleSubscriptions {
                Text(NSLocalizedString(
                    "account_deletion_renewal_multi_channel_note",
                    value: "如在多个渠道开通过自动续费，请分别在各自渠道取消。",
                    comment: ""
                ))
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            }

            if renewalIsActionRelevant(decision) {
                if decision.showManageAction {
                    Button {
                        Task { await openSubscriptionManagement() }
                    } label: {
                        Text(NSLocalizedString("account_deletion_renewal_manage_action", value: "管理订阅", comment: ""))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(Theme.actionForeground(on: accent))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(Capsule().fill(accent))
                    }
                    .buttonStyle(.plain)
                }

                Text(renewalGuideText(decision.channel))
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textSecondary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)

                if renewalManageHintVisible && decision.showManageAction {
                    Text(NSLocalizedString(
                        "account_deletion_renewal_manage_hint",
                        value: "请在订阅管理页面内确认或取消自动续费；返回本页不会自动注销账号。",
                        comment: ""
                    ))
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                if renewalManageFailed && decision.showManageAction {
                    Text(NSLocalizedString(
                        "account_deletion_renewal_manage_failed",
                        value: "无法打开订阅管理页面，请按下方指引在原渠道取消。",
                        comment: ""
                    ))
                    .font(.system(size: 12))
                    .foregroundColor(whistleRed)
                    .fixedSize(horizontal: false, vertical: true)
                }

                if decision.showSupportLink && hasGuideURL {
                    Button {
                        Task { await openCancellationGuide(decision.channel) }
                    } label: {
                        Text(NSLocalizedString("account_deletion_renewal_guide_link", value: "查看官方取消指引", comment: ""))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(accent)
                            .frame(maxWidth: .infinity)
                            .frame(height: 38)
                            .background(Capsule().strokeBorder(accent.opacity(0.6), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                if renewalGuideFailed {
                    Text(NSLocalizedString(
                        "account_deletion_renewal_guide_failed",
                        value: "无法打开取消指引，请按上方步骤手动取消。",
                        comment: ""
                    ))
                    .font(.system(size: 12))
                    .foregroundColor(whistleRed)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, Theme.Inset.field)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(accent.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(accent.opacity(0.28), lineWidth: 1)
                )
        )
    }

    private func openSubscriptionManagement() async {
        renewalManageFailed = false
        renewalGuideFailed = false
        let opened = await SubscriptionManagementLauncher.openManageSubscriptions()
        if opened {
            renewalManageHintVisible = true
        } else {
            renewalManageFailed = true
        }
    }

    private func openCancellationGuide(_ channel: AccountRenewalChannel) async {
        renewalGuideFailed = false
        let language = AccountSubscriptionManagementLinks.preferredLanguageCode()
        guard let url = AccountSubscriptionManagementLinks.guideURL(for: channel, language: language) else {
            renewalGuideFailed = true
            return
        }
        let opened = await SubscriptionManagementLauncher.open(url)
        if !opened { renewalGuideFailed = true }
    }

    private var membershipWarningCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(NSLocalizedString("account_deletion_membership_warning_title", value: "会员权益提醒", comment: ""))
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(whistleRed)
            Text(membershipWarningText)
            .font(.system(size: 14))
            .foregroundColor(Theme.textPrimary)
            .lineSpacing(5)
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, Theme.Inset.field)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(whistleRed.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(whistleRed.opacity(0.28), lineWidth: 1)
                )
        )
    }

    private var applyButton: some View {
        Button {
            showConfirm = true
        } label: {
            HStack(spacing: 8) {
                if submitting {
                    ProgressView()
                        .tint(.white)
                        .frame(width: 20, height: 20)
                    Text(NSLocalizedString("account_deletion_submitting", value: "提交中...", comment: ""))
                } else {
                    Text(NSLocalizedString("account_deletion_apply", value: "注销账号", comment: ""))
                }
            }
            .font(.system(size: 16, weight: .medium))
            .foregroundColor(Theme.actionForeground(on: whistleRed))
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(Capsule().fill(whistleRed.opacity(submitting ? 0.48 : 1)))
        }
        .disabled(submitting)
    }

    private func submit() async {
        submitting = true
        errorMessage = nil
        let outcome = await session.deleteAccount()
        submitting = false
        guard let outcome else {
            showConfirm = false
            errorMessage = session.lastError ?? NSLocalizedString(
                "account_deletion_failed",
                value: "账号注销失败，请稍后重试",
                comment: ""
            )
            return
        }
        showConfirm = false
        if outcome.success {
            showToast(outcome.localizedMessage())
            try? await Task.sleep(nanoseconds: 600_000_000)
            dismiss()
        } else {
            let message = outcome.localizedMessage()
            errorMessage = message
            showToast(message)
        }
    }

    private func showToast(_ message: String) {
        withAnimation(.easeInOut(duration: 0.2)) { toastMessage = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation(.easeInOut(duration: 0.2)) {
                if toastMessage == message { toastMessage = nil }
            }
        }
    }
}

/// 会员状态文案（对齐安卓 profileMembershipLabel）。
private func profileMembershipLabel(_ user: AppUser?, isVIP: Bool) -> String {
    guard let user else {
        return isVIP
            ? NSLocalizedString("me_profile_vip_badge", value: "VIP 会员", comment: "")
            : NSLocalizedString("me_profile_basic_badge", value: "普通用户", comment: "")
    }
    guard isVIP else {
        return NSLocalizedString("me_profile_basic_badge", value: "普通用户", comment: "")
    }
    // Only use server membership details when the server itself reports an
    // active membership. A local Apple entitlement otherwise uses a generic
    // VIP label instead of stale/inactive account metadata.
    guard user.isVIP else {
        return NSLocalizedString("me_profile_vip_badge", value: "VIP 会员", comment: "")
    }
    return user.localizedMembershipTitle()
}

/// 头部卡（对齐安卓 ProfileHeaderCard）。登录态整个头像即入口（角标仅视觉提示）：
/// 下拉选拍照/相册 → 1:1 裁剪（完成转 loading）→ SessionStore.uploadAvatar（机审+人工审核链路）。
private struct ProfileHeaderCard: View {
    let user: AppUser?
    let loggedIn: Bool
    let isVIP: Bool
    var onAvatarOutcome: (ProfileUpdateOutcome) -> Void = { _ in }

    @Environment(SessionStore.self) private var session
    @State private var showLibraryPicker = false
    @State private var showCameraPicker = false
    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var cropItem: AvatarCropItem?
    @State private var isUploading = false

    private var cameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    var body: some View {
        VStack(spacing: 0) {
            avatar
                .padding(.top, Theme.Inset.action)
            Text(displayName)
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(Theme.textPrimary)
                .lineLimit(1)
                .padding(.top, Theme.spacing)
            Text(badgeText)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(isVIP ? Theme.accentForeground : Theme.textSecondary)
                .padding(.horizontal, Theme.spacing)
                .padding(.vertical, Theme.Inset.small)
                .background(
                    Capsule().fill(
                        isVIP ? Theme.accentColor.opacity(0.12) : Theme.controlBackground
                    )
                )
                .padding(.top, Theme.spacing)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Theme.Inset.block)
        .padding(.bottom, Theme.Inset.action)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.appCardBackground))
        .photosPicker(
            isPresented: $showLibraryPicker,
            selection: $pickedItems,
            maxSelectionCount: 1,
            matching: .images,
            photoLibrary: .shared()
        )
        .onChange(of: pickedItems) { _, items in
            defer { pickedItems = [] }
            guard let item = items.last else { return }
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else {
                    onAvatarOutcome(.failed(NSLocalizedString(
                        "account_avatar_invalid",
                        value: "无法读取这张图片",
                        comment: ""
                    )))
                    return
                }
                cropItem = AvatarCropItem(image: image)
            }
        }
        .fullScreenCover(isPresented: $showCameraPicker) {
            CameraImagePicker { image in
                cropItem = AvatarCropItem(image: image)
            }
        }
        .sheet(item: $cropItem) { item in
            AvatarCropView(
                source: item.image,
                isBusy: isUploading,
                onCancel: { cropItem = nil },
                onConfirm: { cropped in
                    Task { await uploadAvatar(cropped) }
                }
            )
            .interactiveDismissDisabled(isUploading)
            .presentationDetents([.large])
            .presentationBackground(Color.black)
            .presentationDragIndicator(.hidden)
        }
        #if DEBUG
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-UITestAvatarCrop"), cropItem == nil {
                cropItem = AvatarCropItem(image: Self.uiTestAvatarFixture())
            }
        }
        #endif
    }

    private func uploadAvatar(_ image: UIImage) async {
        guard !isUploading,
              let data = image.jpegData(compressionQuality: 0.9) else { return }
        isUploading = true
        defer { isUploading = false }
        let outcome = await session.uploadAvatar(data)
        cropItem = nil
        onAvatarOutcome(outcome)
    }

    private var displayName: String {
        let name = [user?.nickname, user?.name, user?.email]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank }
            .first
        if let name { return name }
        return loggedIn
            ? NSLocalizedString("me_account_logged_in", value: "已登录", comment: "")
            : NSLocalizedString("me_account_logged_out", value: "未登录", comment: "")
    }

    private var badgeText: String {
        if isVIP {
            return NSLocalizedString("me_profile_vip_badge", value: "VIP 会员", comment: "")
        }
        return user == nil
            ? NSLocalizedString("me_account_logged_out", value: "未登录", comment: "")
            : NSLocalizedString("me_profile_basic_badge", value: "普通用户", comment: "")
    }

    @ViewBuilder
    private var avatar: some View {
        // 原生 Menu：系统锚定弹层挂在整颗头像上（热区即头像），样式由系统渲染。
        if loggedIn {
            Menu {
                if cameraAvailable {
                    Button(NSLocalizedString(
                        "me_profile_avatar_source_camera",
                        value: "拍照",
                        comment: ""
                    )) {
                        showCameraPicker = true
                    }
                    .accessibilityIdentifier("profile_avatar_source_camera")
                }
                Button(NSLocalizedString(
                    "me_profile_avatar_source_library",
                    value: "从相册选择",
                    comment: ""
                )) {
                    showLibraryPicker = true
                }
                .accessibilityIdentifier("profile_avatar_source_library")
            } label: {
                avatarStack
            }
            .menuIndicator(.hidden)
            .disabled(isUploading || session.isWorking)
            .accessibilityLabel(NSLocalizedString(
                "me_profile_avatar_source_title",
                value: "修改头像",
                comment: ""
            ))
            .accessibilityIdentifier("profile_avatar_edit_button")
        } else {
            avatarStack
        }
    }

    /// 头像本体 + 相机角标（纯视觉）+ 上传转圈。
    private var avatarStack: some View {
        ZStack(alignment: .bottomTrailing) {
            avatarCircle
            if loggedIn {
                ZStack {
                    Circle().fill(Color.white)
                    Image(systemName: "camera.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Theme.Profile.badgeText)
                }
                .frame(width: 22, height: 22)
                .overlay(Circle().stroke(Color.black.opacity(0.08), lineWidth: 0.5))
                .shadow(color: Color.black.opacity(0.15), radius: 2, y: 1)
            }
        }
        .overlay {
            if isUploading {
                ZStack {
                    Circle().fill(Color.black.opacity(0.45)).frame(width: 72, height: 72)
                    ProgressView()
                        .tint(.white)
                        .accessibilityIdentifier("profile_avatar_upload_progress")
                }
            }
        }
    }

    @ViewBuilder
    private var avatarCircle: some View {
        let url = avatarURL
        ZStack {
            Circle().fill(Theme.controlBackground)
            if loggedIn, let url {
                RemoteImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    ProfileAvatarFallback(displayName: displayName)
                }
                .clipShape(Circle())
            } else {
                ProfileAvatarFallback(displayName: displayName)
            }
        }
        .frame(width: 72, height: 72)
        .clipShape(Circle())
    }

    private var avatarURL: URL? {
        APIAssetURLResolver.resolve(user?.avatarUrl ?? user?.avatar)
    }

    #if DEBUG
    /// UI 测试用 900×600 假图片，验证裁剪页可达且可取消。
    private static func uiTestAvatarFixture() -> UIImage {
        let size = CGSize(width: 900, height: 600)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.white.setFill()
            context.fill(CGRect(x: 80, y: 80, width: 300, height: 200))
            UIColor.black.setFill()
            context.fill(CGRect(x: 500, y: 320, width: 300, height: 200))
        }
    }
    #endif
}

/// 系统相机拍照包装（UIImagePickerController.sourceType = .camera）。
private struct CameraImagePicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraImagePicker

        init(_ parent: CameraImagePicker) {
            self.parent = parent
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                parent.onImage(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

private struct ProfileAvatarFallback: View {
    let displayName: String

    var body: some View {
        if let initial = displayName.first.map(String.init) {
            Text(initial)
                .font(.system(size: 30, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
        } else {
            Image(systemName: "person.fill")
                .font(.system(size: 36))
                .foregroundColor(Theme.textSecondary)
        }
    }
}

/// 信息行（对齐安卓 ProfileInfoRow / ProfileNicknameRow）：
/// 表格布局——左边名称左对齐，右边信息右对齐，两端分别对齐。
private struct ProfileInfoRow: View {
    let label: String
    let value: String
    /// 富文本值（各段自带颜色）；为 nil 时回退到纯文本 value。
    var richValue: Text? = nil
    var valueColor: Color = Theme.textPrimary
    var showChevron: Bool
    var onClick: (() -> Void)? = nil

    @ViewBuilder
    var body: some View {
        if let onClick {
            Button(action: onClick) {
                rowContent
            }
            .buttonStyle(.plain)
        } else {
            rowContent
        }
    }

    private var rowContent: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 14))
                .foregroundColor(Theme.textSecondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            (richValue ?? Text(value))
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(valueColor)
                .lineLimit(2)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .trailing)
            if showChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                    .frame(width: 18)
            }
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, Theme.spacing)
        .frame(minHeight: 54)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

private struct ProfileNicknameRow: View {
    let label: String
    let value: String
    var showEdit: Bool
    var onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            HStack(spacing: 12) {
                Text(label)
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(value)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Image(systemName: "pencil")
                    .font(.system(size: 15))
                    .foregroundColor(Theme.textSecondary)
                    .frame(width: 18)
                    .opacity(showEdit ? 1 : 0)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.vertical, Theme.spacing)
            .frame(minHeight: 54)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!showEdit)
    }
}

private struct ProfileThinDivider: View {
    var body: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: 1)
    }
}

/// 修改昵称表单使用系统 Sheet：导航栏左上取消、右上保存，标题用系统默认字号字重。
private struct NicknameEditDialog: View {
    let initialName: String
    let onDismiss: () -> Void
    let onSubmit: (String) async -> String?

    @State private var name = ""
    @State private var errorMessage: String?
    @State private var saving = false
    @State private var failedSubmittedName: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextField(
                    NSLocalizedString("me_profile_nickname_edit_placeholder", value: "请输入昵称", comment: ""),
                    text: $name
                )
                .font(.system(size: 16))
                .foregroundColor(Theme.textPrimary)
                .focused($focused)
                .padding(.horizontal, Theme.spacing)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.inputFieldBackground))
                .submitLabel(.done)
                .onSubmit { Task { await submit() } }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 13))
                        .foregroundColor(Theme.destructiveText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, Theme.sm)
                }

                Spacer()
            }
            .padding(.horizontal, Theme.lg)
            .padding(.top, Theme.sm)
            .frame(maxWidth: 400)
            .navigationTitle(NSLocalizedString("me_profile_nickname_edit_title", value: "修改昵称", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ModalCloseButton {
                        onDismiss()
                    }
                    .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(
                        saving
                            ? NSLocalizedString("me_profile_nickname_saving", value: "保存中…", comment: "")
                            : NSLocalizedString("save", value: "保存", comment: "")
                    ) {
                        Task { await submit() }
                    }
                    .disabled(saving || failedSubmittedName == trimmedName)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(saving)
        .onAppear {
            name = initialName
            // 等系统 Sheet 呈现动画完成后再聚焦，避免焦点请求被转场吞掉。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                focused = true
            }
        }
        .onChange(of: name) { _, _ in
            guard failedSubmittedName != nil else { return }
            failedSubmittedName = nil
            errorMessage = nil
        }
    }

    private func submit() async {
        guard !saving else { return }
        let trimmed = trimmedName
        guard !trimmed.isEmpty else {
            errorMessage = NSLocalizedString("me_profile_nickname_empty", value: "昵称不能为空", comment: "")
            return
        }
        guard trimmed.count <= 20 else {
            errorMessage = NSLocalizedString("me_profile_nickname_length", value: "昵称长度需在 1-20 个字符之间", comment: "")
            return
        }
        guard failedSubmittedName != trimmed else { return }
        errorMessage = nil
        saving = true
        let failureMessage = await onSubmit(trimmed)
        saving = false
        if let failureMessage, !failureMessage.isEmpty {
            errorMessage = failureMessage
            failedSubmittedName = trimmed
        }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
