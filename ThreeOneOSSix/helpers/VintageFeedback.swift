import AVFoundation
import UIKit
import SwiftUI

@MainActor
enum VintageHapticManager {
    static func selection() {
        guard VintagePreference.enabled(VintagePreference.haptic), UIApplication.shared.applicationState == .active else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }
    static func result(success: Bool) {
        guard VintagePreference.enabled(VintagePreference.haptic), UIApplication.shared.applicationState == .active else { return }
        UINotificationFeedbackGenerator().notificationOccurred(success ? .success : .error)
    }
}

@MainActor
final class VintageSoundManager {
    enum Cue { case tap, success, restored }
    static let shared = VintageSoundManager()
    private var player: AVAudioPlayer?
    private var playingResult = false
    private var lastTap = Date.distantPast
    func stop() { player?.stop(); playingResult = false }
    @discardableResult func play(_ cue: Cue) -> Bool {
        guard VintagePreference.enabled(VintagePreference.sound),
              UIApplication.shared.applicationState == .active,
              !UIAccessibility.isVoiceOverRunning else { return false }
        if cue == .tap {
            // Result audio has priority. Coalesce nested button/selection callbacks.
            guard !(playingResult && player?.isPlaying == true), Date().timeIntervalSince(lastTap) > 0.08 else { return false }
            lastTap = Date()
        }
        let name: String
        switch cue { case .tap: name = "button-tap"; case .success: name = "patch-on"; case .restored: name = "patch-off" }
        let field = cue == .tap ? "tap" : (cue == .success ? "success" : "restored")
        let replacement = ResourceCache.shared.value.file(field, defaults: ["m4a","mp3","wav"].map { name+"."+$0 })
        guard let url = replacement ?? Bundle.main.url(forResource: name, withExtension: "m4a", subdirectory: "Sounds"),
              let audio = try? AVAudioPlayer(contentsOf: url) else { return false }
        do { try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers]) }
        catch { return false }
        player?.stop(); player = audio; playingResult = cue != .tap
        audio.volume = cue == .tap ? 0.35 : 0.55
        return audio.play()
    }
}

@MainActor
enum VintageResultFeedback {
    static func play(success: Bool, restored: Bool = false) {
        VintageSoundManager.shared.stop()
        VintageHapticManager.result(success: success)
        if success { VintageSoundManager.shared.play(restored ? .restored : .success) }
    }
}

struct VintageExperienceModifier: ViewModifier {
    @ObservedObject var license: LicenseSession
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(VintagePreference.animation) private var animations = true
    @AppStorage(VintagePreference.sound) private var sound = true
    func body(content: Content) -> some View {
        content
            .preferredColorScheme(.dark).tint(VintageTheme.accent)
            .buttonStyle(VintageNavigationStyle())
            .background(VintageTheme.background.ignoresSafeArea())
            .overlay { SnowParticleView().ignoresSafeArea() }
            .transaction { if reduceMotion || !animations || ProcessInfo.processInfo.isLowPowerModeEnabled { $0.animation = nil } }
            .onChange(of: phase) { value in
                if value != .active { VintageSoundManager.shared.stop() }
            }
            .onChange(of: sound) { if !$0 { VintageSoundManager.shared.stop() } }
    }
}
