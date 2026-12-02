import SwiftUI
import UIKit

@MainActor
private enum ScreenAwake {
    private static var owners: Set<UUID> = []

    static func update(_ owner: UUID, active: Bool) {
        if active { owners.insert(owner) }
        else { owners.remove(owner) }
        UIApplication.shared.isIdleTimerDisabled = !owners.isEmpty
    }
}

private struct KeepsScreenAwake: ViewModifier {
    let enabled: Bool
    @State private var owner = UUID()
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                visible = true
                ScreenAwake.update(owner, active: enabled)
            }
            .onChange(of: enabled) { _, enabled in
                ScreenAwake.update(owner, active: visible && enabled)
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
