import SwiftUI

/// 乒乓球双打接发人球拍标记（对齐鸿蒙 `ReceiverIndicator`）。
/// 模板渲染，颜色由调用方按发球指示样式/颜色传入；`off` 用于样式开关里的关闭态预览。
struct ReceiverPaddleIndicator: View {
    var size: CGFloat = 18
    var color: Color
    var off: Bool = false

    var body: some View {
        Image(off ? "ic_pingpong_paddle_indicator_off" : "ic_pingpong_paddle_indicator")
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}