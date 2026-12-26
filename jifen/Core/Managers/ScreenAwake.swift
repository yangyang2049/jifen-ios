import SwiftUI
import UIKit

@MainActor
enum ScreenAwake {
    private static var owners: Set<UUID> = []

    static var isIdleTimerDisabled: Bool { !owners.isEmpty }
    static var activeOwnerCount: Int { owners.count }

    static func update(_ owner: UUID, active: Bool) {
        if active { owners.insert(owner) }
        else { owners.remove(owner) }
        UIApplication.shared.isIdleTimerDisabled = !owners.isEmpty
    }
}

private struct KeepsScreenAwake: ViewModifier {
    let enabled: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var owner = UUID()
    @State private var visible = false

    private var effectiveActive: Bool {
        visible && enabled && scenePhase == .active
    }

    func body(content: Content) -> some View {
        content
            .onAppear {
                visible = true
                ScreenAwake.update(owner, active: effectiveActive)
            }
            .onChange(of: enabled) { _, _ in
                ScreenAwake.update(owner, active: effectiveActive)
            }
            .onChange(of: scenePhase) { _, _ in
                ScreenAwake.update(owner, active: effectiveActive)
            }
            .onDisappear {
                visible = false
                ScreenAwake.update(owner, active: false)
            }
    }
}

extension View {
    func keepsScreenAwake(_ enabled: Bool = true) -> some View {
        modifier(KeepsScreenAwake(enabled: enabled))
    }
}
