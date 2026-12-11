import SwiftUI

/// Lucide "radio"（Android ic_menu_share.xml / 鸿蒙 ic_share.svg 同源），
/// 用于计分板与纯显示端的圆形同步入口。24x24 viewBox，2pt 圆头描边。
struct RoomSyncRadioIcon: View {
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let scale = side / 24
            ZStack {
                arc(center: CGPoint(x: 12, y: 12), radius: 6, start: -45, end: 45, scale: scale)
                arc(center: CGPoint(x: 12, y: 12), radius: 10, start: -45, end: 45, scale: scale)
                arc(center: CGPoint(x: 12, y: 12), radius: 6, start: 135, end: 225, scale: scale)
                arc(center: CGPoint(x: 12, y: 12), radius: 10, start: 135, end: 225, scale: scale)
                Circle()
                    .stroke(style: StrokeStyle(lineWidth: 2 * scale, lineCap: .round, lineJoin: .round))
                    .frame(width: 4 * scale, height: 4 * scale)
                    .position(x: 12 * scale, y: 12 * scale)
            }
            .frame(width: side, height: side)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func arc(center: CGPoint, radius: CGFloat, start: Double, end: Double, scale: CGFloat) -> some View {
        Path { path in
            path.addArc(
                center: CGPoint(x: center.x * scale, y: center.y * scale),
                radius: radius * scale,
                startAngle: .degrees(start),
                endAngle: .degrees(end),
                clockwise: false
            )
        }
        .stroke(style: StrokeStyle(lineWidth: 2 * scale, lineCap: .round, lineJoin: .round))
    }
}
