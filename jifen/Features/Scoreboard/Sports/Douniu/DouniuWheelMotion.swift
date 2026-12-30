import SwiftUI

/// Only the incoming players move. The outgoing player is revealed by the settled board.
struct DouniuWheelMotion {
    static let duration: TimeInterval = 0.62
    let started = Date()
    let event: DouniuEvent
    var turning: Bool { event.rotation == .turn }

    init?(state: DouniuState, previousCount: Int) {
        guard state.config.mode == .wheel, !state.finished, state.events.count == previousCount + 1,
              let last = state.events.last, !last.finished, last.rotation != .none,
              (1...2).contains(last.queueBefore.count) else { return nil }
        event = last
    }

    struct Tile: Identifiable {
        let id: Int
        let frame: CGRect
        let source: Int
        let destination: Int
        let growth: CGFloat
        let tint: CGFloat
    }

    private func phase(_ time: CGFloat, _ start: CGFloat, _ end: CGFloat) -> CGFloat {
        let p = min(1, max(0, (time - start) / (end - start)))
        return p * p * (3 - 2 * p)
    }

    func tiles(at time: CGFloat, size: CGSize, bench: CGFloat) -> [Tile] {
        let wide = size.width > size.height
        let single = event.queueBefore.count == 1
        let floor = size.height - bench
        let width = wide ? size.width / 2 : size.width
        let height = wide ? floor : floor / 2
        let y = floor - height
        let start: CGFloat = wide && (single || turning) ? 0.34 : 0
        let rise = max(0, (time - start) / (1 - start))
        let lift = phase(rise, 0, 1)
        let initialWidth = single ? size.width : size.width / 2
        // Three-player landscape folds the full bench into the left lane before it rises.
        let expand = wide && single ? phase(time, 0, start) : lift
        let lead = CGRect(x: 0, y: floor - height * lift,
                          width: initialWidth + (width - initialWidth) * expand,
                          height: bench + (height - bench) * lift)
        var result = [Tile(id: event.queueBefore[0], frame: lead, source: 2, destination: 1,
                           growth: lift, tint: phase(rise, 0.48, 0.95))]
        if !single {
            let x = size.width / 2 * (1 - phase(rise, 0.28, 1))
            let rest = CGRect(x: x, y: floor, width: size.width / 2, height: bench)
            result.append(Tile(id: event.queueBefore[1], frame: rest, source: 3, destination: 2,
                               growth: 0, tint: phase(rise, 0.63, 0.97)))
        }
        if turning {
            let end: CGFloat = wide ? 0.57 : 1
            let shift = phase(time, 0, end)
            let attack = CGRect(x: wide ? width * shift : 0, y: y * (1 - shift), width: width, height: height)
            result.append(Tile(id: event.defenderBefore, frame: attack, source: 1, destination: 0,
                               growth: 1, tint: phase(time, end / 2, end)))
        }
        return result
    }
}

/// Draw in board coordinates rather than clipping movement to each seat's old bounds.
struct DouniuMotionLayer: View {
    let motion: DouniuWheelMotion
    let players: [Int: DouniuPlayerView]
    let size: CGSize
    let bench: CGFloat
    let scale: CGFloat
    let control: CGFloat
    let scoreSize: CGFloat
    let actionHeight: CGFloat

    var body: some View {
        TimelineView(.animation) { context in
            let progress = CGFloat(context.date.timeIntervalSince(motion.started) / DouniuWheelMotion.duration)
            let tiles = motion.tiles(at: progress, size: size, bench: bench)
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    DouniuSeatStyle.color(2).brightness(-0.10)
                    if size.width > size.height || motion.event.queueBefore.count == 2 {
                        DouniuSeatStyle.color(3)
                    }
                }
                .frame(width: size.width, height: bench)
                .offset(y: size.height - bench)
                ForEach(tiles) { tile in
                    if let player = players[tile.id] {
                        card(tile, player)
                            .position(x: tile.frame.midX, y: tile.frame.midY)
                    }
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
        }
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func card(_ tile: DouniuWheelMotion.Tile, _ player: DouniuPlayerView) -> some View {
        let p = tile.growth
        let benchName = max(13, 16 * control)
        let benchScore = max(24, min(46, 30 * control))
        let inset = max(0, (bench - 1.2 * (benchName + benchScore) - 1 - Theme.Inset.small * control) / 2)
        let top = (inset + Theme.Inset.small * control) * (1 - p) + Theme.Inset.title * control * p
        let bottom = inset * (1 - p) + actionHeight * p
        return VStack(spacing: 1 - p) {
            Text(player.name)
                .font(.system(size: benchName * (1 - p) + max(15, min(30, 22 * scale)) * p, weight: .bold))
                .lineLimit(1)
                .padding(.horizontal, Theme.sm)
                .frame(height: 1.2 * benchName * (1 - p) + 64 * scale * p)
            Text(String(player.score))
                .font(.system(size: benchScore * (1 - p) + scoreSize * p, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(.white)
        .padding(.top, top)
        .padding(.bottom, bottom)
        .frame(width: tile.frame.width, height: tile.frame.height)
        .background(DouniuSeatStyle.color(tile.source).mix(with: DouniuSeatStyle.color(tile.destination), by: tile.tint))
        .clipped()
    }
}
