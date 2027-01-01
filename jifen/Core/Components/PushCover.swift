import SwiftUI

extension View {
    /// 页面式右侧推入覆盖层。
    ///
    /// 用于宿主没有 `NavigationStack`（或无法直接拿到父级导航栈）的入口：整页内容以系统
    /// push 的横向转场从右侧进入 / 退出，而不是模态弹层那样从底部升起。覆盖层内的页面可以
    /// 正常使用 `sheet` / `alert` / `fullScreenCover`，关闭时由页面自己把 `isPresented` 置为 false。
    ///
    /// - Parameters:
    ///   - isPresented: 是否展示覆盖层。
    ///   - onDismiss: 覆盖层完全退出后回调（与 `fullScreenCover` 的 `onDismiss` 时机一致）。
    ///   - content: 覆盖层内容。
    /// 手机用右侧推入，iPad 等宽屏/表单弹层环境保留全屏覆盖（避免把整页内容塞进表单弹层里）。
    func adaptivePageCover<Cover: View>(
        isPresented: Binding<Bool>,
        useFullScreen: Bool,
        allowsEdgeSwipe: Bool = true,
        @ViewBuilder content: @escaping () -> Cover
    ) -> some View {
        modifier(AdaptivePageCoverModifier(
            isPresented: isPresented,
            useFullScreen: useFullScreen,
            allowsEdgeSwipe: allowsEdgeSwipe,
            content: content
        ))
    }

    func pushCover<Cover: View>(
        isPresented: Binding<Bool>,
        allowsEdgeSwipe: Bool = true,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Cover
    ) -> some View {
        modifier(PushCoverModifier(
            isPresented: isPresented,
            allowsEdgeSwipe: allowsEdgeSwipe,
            onDismiss: onDismiss,
            content: content
        ))
    }
}

private struct AdaptivePageCoverModifier<Cover: View>: ViewModifier {
    @Binding var isPresented: Bool
    let useFullScreen: Bool
    let allowsEdgeSwipe: Bool
    let content: () -> Cover

    func body(content base: Content) -> some View {
        Group {
            if useFullScreen {
                base.fullScreenCover(isPresented: $isPresented) { content() }
            } else {
                base.pushCover(isPresented: $isPresented, allowsEdgeSwipe: allowsEdgeSwipe) { content() }
            }
        }
    }
}

private struct PushCoverModifier<Cover: View>: ViewModifier {
    @Binding var isPresented: Bool
    let allowsEdgeSwipe: Bool
    let onDismiss: (() -> Void)?
    let content: () -> Cover

    @State private var dismissGeneration = 0

    func body(content base: Content) -> some View {
        base
            .overlay {
                ZStack {
                    if isPresented {
                        PushCoverSurface(
                            isPresented: $isPresented,
                            allowsEdgeSwipe: allowsEdgeSwipe,
                            content: content
                        )
                            .transition(.move(edge: .trailing))
                            .zIndex(1)
                    }
                }
                .animation(.easeOut(duration: PushCoverMetrics.transitionDuration), value: isPresented)
                .allowsHitTesting(isPresented)
            }
            .onChange(of: isPresented) { _, presented in
                // 无论打开还是关闭都递增代次，避免 0.32s 内快速重开时旧 onDismiss 误触发。
                dismissGeneration += 1
                guard !presented else { return }
                let generation = dismissGeneration
                guard let onDismiss else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + PushCoverMetrics.transitionDuration) {
                    guard generation == dismissGeneration else { return }
                    onDismiss()
                }
            }
    }
}

/// 覆盖层本体：铺满宿主，按需允许左缘右滑退出。
private struct PushCoverSurface<Cover: View>: View {
    @Binding var isPresented: Bool
    let allowsEdgeSwipe: Bool
    let content: () -> Cover

    @State private var dragOffset: CGFloat = 0
    @State private var width: CGFloat = 0

    var body: some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.backgroundColor)
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: PushCoverWidthKey.self, value: proxy.size.width)
                }
            )
            .onPreferenceChange(PushCoverWidthKey.self) { width = $0 }
            .offset(x: allowsEdgeSwipe ? max(0, dragOffset) : 0)
            .simultaneousGesture(edgeSwipeGesture)
            .onChange(of: allowsEdgeSwipe) { _, allowed in
                if !allowed, dragOffset != 0 {
                    dragOffset = 0
                }
            }
    }

    private var edgeSwipeGesture: some Gesture {
        DragGesture(minimumDistance: PushCoverMetrics.edgeSwipeZone, coordinateSpace: .global)
            .onChanged { value in
                guard allowsEdgeSwipe, width > 0 else { return }
                guard value.startLocation.x <= PushCoverMetrics.edgeSwipeEdge,
                      value.translation.width > 0,
                      abs(value.translation.width) > abs(value.translation.height) else { return }
                dragOffset = value.translation.width
            }
            .onEnded { value in
                guard allowsEdgeSwipe, dragOffset > 0 else {
                    dragOffset = 0
                    return
                }
                let projected = max(value.translation.width, value.predictedEndTranslation.width)
                if projected > width * PushCoverMetrics.dismissProgress {
                    isPresented = false
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { dragOffset = 0 }
                }
            }
    }
}

private enum PushCoverMetrics {
    static let transitionDuration: TimeInterval = 0.32
    /// 只有从屏幕左缘起手才算返回手势，避免影响页面内部的横向操作。
    static let edgeSwipeEdge: CGFloat = 24
    static let edgeSwipeZone: CGFloat = 10
    static let dismissProgress: CGFloat = 0.33
}

private struct PushCoverWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
