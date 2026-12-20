import SwiftUI

nonisolated struct QRLoginPayload: Decodable, Equatable, Sendable {
    var type: String
    var version: Int
    var sessionId: String
    var scanToken: String
    var apiBaseUrl: String?
    var targetPlatform: String?
    var expiresAt: Int64?

    static func parse(_ raw: String) throws -> QRLoginPayload {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 8_192 else {
            throw QRLoginError.invalidPayload
        }
        if let data = trimmed.data(using: .utf8),
           let payload = try? JSONDecoder().decode(Self.self, from: data) {
            try payload.validate()
            return payload
        }
        guard let components = URLComponents(string: trimmed),
              components.scheme == "https",
              components.host == "jifenqi.com" || components.host == "www.jifenqi.com",
              components.path == "/auth/qr",
              let fragment = components.fragment,
              let values = URLComponents(string: "?\(fragment)")?.queryItems,
              let sessionId = values.first(where: { $0.name == "sid" })?.value,
              let scanToken = values.first(where: { $0.name == "st" })?.value
        else { throw QRLoginError.invalidPayload }
        let payload = Self(
            type: "AUTH_QR_LOGIN",
            version: 1,
            sessionId: sessionId,
            scanToken: scanToken,
            apiBaseUrl: nil,
            targetPlatform: nil,
            expiresAt: nil
        )
        try payload.validate()
        return payload
    }

    static func isWebLoginCode(_ raw: String) -> Bool {
        do {
            _ = try parse(raw)
            return true
        } catch QRLoginError.expired {
            return true
        } catch {
            return false
        }
    }

    private func validate() throws {
        let sessionPattern = /^[A-Za-z0-9_-]{10,128}$/
        let tokenPattern = /^qrl_scan_[A-Za-z0-9_-]{43}$/
        guard type == "AUTH_QR_LOGIN", version == 1,
              sessionId.wholeMatch(of: sessionPattern) != nil,
              scanToken.wholeMatch(of: tokenPattern) != nil
        else { throw QRLoginError.invalidPayload }
        if let apiBaseUrl {
            let allowed = APIEnvironment.current.restBaseURL.appending(path: "/api").absoluteString
            guard apiBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ==
                    allowed.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            else { throw QRLoginError.untrustedServer }
        }
        if let expiresAt, expiresAt <= Int64(Date().timeIntervalSince1970 * 1000) {
            throw QRLoginError.expired
        }
    }
}

/// The Me scanner accepts both invitations and login requests.
nonisolated enum MeQRPayload: Equatable {
    case group(String)
    case login(QRLoginPayload)

    static func parse(_ raw: String, capabilities: GroupCapabilities? = nil) throws -> MeQRPayload {
        if let number = GroupQRPayload.parse(raw, capabilities: capabilities) { return .group(number) }
        return .login(try QRLoginPayload.parse(raw))
    }
}

nonisolated enum QRLoginError: LocalizedError {
    case invalidPayload
    case untrustedServer
    case expired

    var errorDescription: String? {
        switch self {
        case .invalidPayload: NSLocalizedString("qr_login_invalid", value: "不是有效的计分器登录二维码", comment: "")
        case .untrustedServer: NSLocalizedString("qr_login_untrusted", value: "二维码来自未受信任的服务器", comment: "")
        case .expired: NSLocalizedString("qr_login_expired", value: "This QR code has expired. Refresh it on the website.", comment: "")
        }
    }
}

nonisolated private struct QRScanResponse: Decodable, Sendable {
    var status: String
    var sessionId: String?
    var targetPlatform: String?
    var targetDeviceName: String?
    var expiresAt: String?
}

nonisolated private struct QRConfirmResponse: Decodable, Sendable {
    var status: String
    var message: String?
}

struct QRLoginApprovalView: View {
    var onGroupInvitation: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var session
    @State private var parsed: QRLoginPayload?
    @State private var scanResponse: QRScanResponse?
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var scannerPaused = false
    @State private var presentsReauthentication = false
    @State private var blockedScanValue: String?

    var body: some View {
        ZStack {
            Theme.backgroundColor.ignoresSafeArea()
            if let parsed, let scanResponse {
                confirmContent(scanResponse, fallbackPlatform: parsed.targetPlatform)
            } else {
                // 扫码态：统一扫码 Sheet（左上关闭 + 居中小标题 + 右上相册入口）。
                QRScanSheet(
                    hint: groupText("group_qr", "Group QR code") + " · " + NSLocalizedString("qr_login_title", value: "扫码登录", comment: ""),
                    paused: scannerPaused,
                    feedback: errorMessage,
                    onRetry: retryScanning,
                    prefersPhotoValue: { (try? MeQRPayload.parse($0, capabilities: GroupStore.shared.capabilities)) != nil }
                ) { raw in Task { await receive(raw) } }
            }
        }
        .interactiveDismissDisabled(isWorking)
        .appAnalyticsScreen(.qrLoginPage)
        .sheet(isPresented: $presentsReauthentication, onDismiss: {
            if session.isAuthenticated {
                retryScanning()
            } else {
                dismiss()
            }
        }) {
            AccountLoginSheet(message: APIClientError.sessionExpired.localizedDescription)
        }
        #if DEBUG
        .task {
            // Feed the real scanner callback on simulators without a camera.
            let arguments = ProcessInfo.processInfo.arguments
            guard arguments.contains("-UITestGroupsFixture"),
                  let index = arguments.firstIndex(of: "-UITestQRScanPayload"),
                  arguments.indices.contains(index + 1) else { return }
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            await receive(arguments[index + 1])
        }
        #endif
        .overlay { if isWorking { ProgressView().controlSize(.large) } }
        .overlay(alignment: .top) {
            if let errorMessage, parsed != nil {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.destructiveText)
                        .accessibilityHidden(true)
                    Text(errorMessage)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Theme.appCardBackground)
                )
                .padding(.horizontal, Theme.padding)
                .padding(.top, Theme.spacing)
            }
        }
    }

    // 确认态：App 徽标 + 设备信息大卡 + 全宽胶囊按钮（对齐方案 A demo）。
    private func confirmContent(_ scanResponse: QRScanResponse, fallbackPlatform: String?) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 10)
            appLogoBadge
                .padding(.bottom, 22)
            Text(NSLocalizedString("qr_login_confirm_title", value: "确认网页登录", comment: ""))
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            Text(NSLocalizedString("qr_login_confirm_subtitle", value: "以下设备请求登录你的计分器账号", comment: ""))
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
                .padding(.top, Theme.sm)
            deviceCard(scanResponse, fallbackPlatform: fallbackPlatform)
                .padding(.top, 22)
            Spacer()
            HStack(spacing: 12) {
                Button {
                    Task { await confirm(approve: false) }
                } label: {
                    Text(NSLocalizedString("deny", value: "拒绝", comment: ""))
                        .font(.system(size: 16.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Theme.divider.opacity(0.45), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isWorking)

                Button {
                    Task { await confirm(approve: true) }
                } label: {
                    Text(NSLocalizedString("approve", value: "确认登录", comment: ""))
                        .font(.system(size: 16.5, weight: .semibold))
                        .foregroundStyle(Theme.textOnPrimary)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Theme.accentColor, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isWorking)
                .accessibilityIdentifier("qr_login_approve_button")
            }
            Text(NSLocalizedString("qr_login_confirm_fine_print", value: "确认后网页端将立即进入你的账号", comment: ""))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .padding(.top, 14)
        }
        .padding(.horizontal, Theme.lg)
        .padding(.bottom, Theme.padding)
        .expandedPhonePageContent(existingHorizontalInset: 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // App 徽标：复用应用图标（自动适配亮/暗外观）。
    private var appLogoBadge: some View {
        Image("AppLogo")
            .resizable()
            .scaledToFill()
            .frame(width: 92, height: 92)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Theme.divider.opacity(0.5), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.14), radius: 18, y: 8)
    }

    private func deviceCard(_ scanResponse: QRScanResponse, fallbackPlatform: String?) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "laptopcomputer.and.iphone")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(Theme.accentForeground)
                .frame(width: 52, height: 52)
                .background(Theme.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(NSLocalizedString("qr_login_confirm_device_label", value: "登录设备", comment: ""))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                Text(scanResponse.targetDeviceName ?? readablePlatform(scanResponse.targetPlatform ?? fallbackPlatform))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
            }
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(Color(hex: "22C55E"))
        }
        .padding(Theme.padding)
        .frame(maxWidth: .infinity)
        .background(Theme.appCardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func receive(_ raw: String) async {
        guard !isWorking, !presentsReauthentication, parsed == nil, raw != blockedScanValue else { return }
        isWorking = true
        scannerPaused = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            let payload: QRLoginPayload
            switch try MeQRPayload.parse(raw, capabilities: GroupStore.shared.capabilities) {
            case .group(let number):
                blockedScanValue = raw
                onGroupInvitation(number)
                return
            case .login(let login):
                payload = login
            }
            struct Body: Encodable, Sendable { var scanToken: String }
            let response: QRScanResponse = try await APIClient.shared.request(
                "/api/auth/qr/sessions/\(payload.sessionId)/scan",
                method: .post,
                body: Body(scanToken: payload.scanToken),
                requiresAuth: true
            )
            parsed = payload
            scanResponse = response
            blockedScanValue = nil
            errorMessage = nil
        } catch APIClientError.sessionExpired {
            requireReauthentication()
        } catch is CancellationError {
            retryScanning()
        } catch {
            // Keep scanning paused after a failed request. DataScanner reports the
            // same visible QR code again as soon as it resumes, which previously
            // caused a rapid 410 loop followed by server-side 429 throttling.
            blockedScanValue = raw
            errorMessage = scanErrorMessage(error)
        }
    }

    private func requireReauthentication() {
        scannerPaused = true
        parsed = nil
        scanResponse = nil
        errorMessage = nil
        presentsReauthentication = true
    }

    private func scanErrorMessage(_ error: Error) -> String {
        isExpiredCode(error) ? QRLoginError.expired.localizedDescription : UserFacingError.message(for: error)
    }

    private func isExpiredCode(_ error: Error) -> Bool {
        if case .server(status: 410, code: _, message: _, nextAvailableAt: _) = error as? APIClientError {
            return true
        }
        return false
    }

    private func retryScanning() {
        blockedScanValue = nil
        errorMessage = nil
        scannerPaused = false
    }

    private func confirm(approve: Bool) async {
        guard !isWorking, let parsed else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        struct Body: Encodable, Sendable { var scanToken: String; var action: String }
        do {
            let _: QRConfirmResponse = try await APIClient.shared.request(
                "/api/auth/qr/sessions/\(parsed.sessionId)/confirm",
                method: .post,
                body: Body(scanToken: parsed.scanToken, action: approve ? "approve" : "deny"),
                requiresAuth: true
            )
            if approve {
                AppAnalytics.trackLoginSuccess(method: "qr")
            } else {
                AppAnalytics.trackAuthResult(method: "qr", result: .cancelled, errorCategory: "user_denied")
            }
            dismiss()
        } catch is CancellationError {
            return
        } catch {
            if !approve {
                dismiss()
            } else if (error as? APIClientError) == .sessionExpired {
                requireReauthentication()
            } else {
                AppAnalytics.trackAuthResult(method: "qr", result: .failed, errorCategory: "request")
                if isExpiredCode(error) {
                    self.parsed = nil
                    scanResponse = nil
                }
                errorMessage = scanErrorMessage(error)
            }
        }
    }

    private func readablePlatform(_ value: String?) -> String {
        guard let value else { return NSLocalizedString("qr_login_unknown_device", value: "网页设备", comment: "") }
        return value.replacingOccurrences(of: "_", with: " ")
    }
}
