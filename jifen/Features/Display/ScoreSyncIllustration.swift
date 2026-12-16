import ImageIO
import SwiftUI
import UIKit

struct ScoreSyncIllustration: View {
    enum Scene: String {
        case cast, room
    }

    let scene: Scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var maxWidth: CGFloat {
        if verticalSizeClass == .compact { return 208 }
        return 448
    }

    var body: some View {
        ScoreSyncPlayback(scene: scene, playing: !reduceMotion && scenePhase == .active)
            .aspectRatio(16 / 9.0, contentMode: .fit)
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

private struct ScoreSyncPlayback: UIViewRepresentable {
    let scene: ScoreSyncIllustration.Scene
    let playing: Bool

    final class Coordinator {
        var playing: Bool?
        var generation = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        let coordinator = context.coordinator
        guard coordinator.playing != playing else { return }
        coordinator.playing = playing
        coordinator.generation += 1
        let generation = coordinator.generation
        let name = "score-sync-\(scene.rawValue)"
        if let still = Bundle.main.url(forResource: name + "-still", withExtension: "png") {
            view.image = UIImage(contentsOfFile: still.path)
        }

        guard playing, let animation = Bundle.main.url(forResource: name, withExtension: "apng") else { return }
        // ImageIO streams APNG frames on the main queue and honors the file's loop count.
        CGAnimateImageAtURLWithBlock(animation as CFURL, nil) { [weak view, weak coordinator] _, frame, stop in
            guard let view, coordinator?.generation == generation else {
                stop.pointee = true
                return
            }
            view.image = UIImage(cgImage: frame)
        }
    }

    static func dismantleUIView(_ view: UIImageView, coordinator: Coordinator) {
        coordinator.generation += 1
        view.image = nil
    }
}
