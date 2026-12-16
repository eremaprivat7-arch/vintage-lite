import UIKit
import AVFoundation

@MainActor enum VintageHapticManager {
    static func selection() {
        if VintagePreference.enabled(VintagePreference.haptic) { UISelectionFeedbackGenerator().selectionChanged() }
    }
}
@MainActor final class VintageSoundManager {
    static let shared = VintageSoundManager()
    enum Cue { case tap }
    private var player: AVAudioPlayer?
    func play(_ cue: Cue) {
        guard VintagePreference.enabled(VintagePreference.sound),
              let url = WinterAssets.file("button-tap.m4a"),
              let sample = try? AVAudioPlayer(contentsOf: url) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        player = sample
        sample.play()
    }
}
