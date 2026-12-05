import AVFoundation
import UIKit
import SwiftUI

enum VintageVoiceCue: String {
    case welcome, verified, processing, success, restored, cleaned, failed, expired
    var phrase: String {
        switch self {
        case .welcome: return "Welcome to Vintage Lite."
        case .verified: return "License verified."
        case .processing: return "Processing. Please wait."
        case .success: return "Successfully completed."
        case .restored: return "Successfully restored."
        case .cleaned: return "Cleaning completed."
        case .failed: return "Operation failed. Please try again."
        case .expired: return "Your license has expired."
        }
    }
}

@MainActor
final class VintageVoiceManager: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = VintageVoiceManager()
    private let synthesizer = AVSpeechSynthesizer()
    private var recorded: AVAudioPlayer?
    private var lastCue: VintageVoiceCue?
    private var lastTime = Date.distantPast
    override private init() {
        super.init()
        synthesizer.delegate = self
        synthesizer.usesApplicationAudioSession = true
    }
    func speak(_ cue: VintageVoiceCue) {
        guard VintagePreference.enabled(VintagePreference.voice),
              UIApplication.shared.applicationState == .active,
              !UIAccessibility.isVoiceOverRunning else { return }
        guard !VintageSoundManager.shared.resultIsPlaying else { return }
        guard cue != lastCue || Date().timeIntervalSince(lastTime) > 3 else { return }
        lastCue = cue; lastTime = Date()
        stop()
        // Ambient respects the silent switch and mixes with the user's music.
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        } catch { return }
        // Optional future recordings: vintage_voice_<cue>.m4a in the bundle.
        if let url = Bundle.main.url(forResource: "vintage_voice_" + cue.rawValue, withExtension: "m4a"),
           let audio = try? AVAudioPlayer(contentsOf: url) {
            recorded = audio; audio.volume = 0.55; audio.play(); return
        }
        let voice = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") && $0.gender == .female }
            .sorted { $0.quality.rawValue > $1.quality.rawValue }.first
            ?? AVSpeechSynthesisVoice(language: "en-US")
        let utterance = AVSpeechUtterance(string: cue.phrase)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        utterance.volume = 0.55
        synthesizer.speak(utterance)
    }
    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        recorded?.stop(); recorded = nil
    }
}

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
    enum Cue { case tap, launch, success, restored, failure }
    static let shared = VintageSoundManager()
    private var player: AVAudioPlayer?
    private var playingResult = false
    var resultIsPlaying: Bool { playingResult && player?.isPlaying == true }
    func stop() { player?.stop() }
    @discardableResult func play(_ cue: Cue) -> Bool {
        guard VintagePreference.enabled(VintagePreference.sound),
              UIApplication.shared.applicationState == .active,
              !UIAccessibility.isVoiceOverRunning else { return false }
        if resultIsPlaying && (cue == .tap || cue == .launch) { return false }
        if cue == .success || cue == .restored {
            if let url = Bundle.main.url(forResource: cue == .success ? "patch-on" : "patch-off", withExtension: "m4a", subdirectory: "Sounds"),
               let audio = try? AVAudioPlayer(contentsOf: url) {
                VintageVoiceManager.shared.stop()
                do { try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers]) } catch { return false }
                player?.stop(); player = audio; playingResult = true
                audio.volume = 0.55
                return audio.play()
            }
            return false
        }
        playingResult = false
        // Short, original synthesized chimes, no network or private system sound IDs.
        let frequency: Double
        switch cue { case .tap: frequency = 550; case .launch: frequency = 740; case .success, .restored: frequency = 880; case .failure: frequency = 240 }
        let rate = 22050
        let count = cue == .tap ? 660 : 2205
        var data = Data()
        func u16(_ x: UInt16) { var v = x.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
        func u32(_ x: UInt32) { var v = x.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
        data.append(contentsOf: "RIFF".utf8); u32(UInt32(36 + count * 2)); data.append(contentsOf: "WAVEfmt ".utf8)
        u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        data.append(contentsOf: "data".utf8); u32(UInt32(count * 2))
        for i in 0..<count {
            let envelope = pow(sin(Double.pi * Double(i) / Double(count)), 2)
            let sample = Int16(sin(2 * Double.pi * frequency * Double(i) / Double(rate)) * 1800 * envelope)
            u16(UInt16(bitPattern: sample))
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            player?.stop()
            player = try AVAudioPlayer(data: data)
            player?.volume = 0.3
            return player?.play() ?? false
        } catch { return false }
    }
}

@MainActor
enum VintageResultFeedback {
    static func play(success: Bool, restored: Bool = false) {
        VintageVoiceManager.shared.stop()
        VintageSoundManager.shared.stop()
        VintageHapticManager.result(success: success)
        if success {
            if !VintageSoundManager.shared.play(restored ? .restored : .success) {
                VintageVoiceManager.shared.speak(restored ? .restored : .success)
            }
        } else {
            // Spoken failure is clearer than two overlapping audio cues.
            if VintagePreference.enabled(VintagePreference.voice) { VintageVoiceManager.shared.speak(.failed) }
            else { VintageSoundManager.shared.play(.failure) }
        }
    }
}

struct VintageExperienceModifier: ViewModifier {
    @ObservedObject var license: LicenseSession
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(VintagePreference.animation) private var animations = true
    @AppStorage(VintagePreference.voice) private var voice = true
    @AppStorage(VintagePreference.sound) private var sound = true
    @State private var greeted = false
    func body(content: Content) -> some View {
        content
            .preferredColorScheme(.dark).tint(VintageTheme.accent)
            .background(VintageTheme.background.ignoresSafeArea())
            .overlay { SnowParticleView().ignoresSafeArea() }
            .transaction { if reduceMotion || !animations || ProcessInfo.processInfo.isLowPowerModeEnabled { $0.animation = nil } }
            .onAppear { greetIfActive() }
            .onChange(of: phase) { value in
                if value != .active {
                    VintageVoiceManager.shared.stop()
                    VintageSoundManager.shared.stop()
                } else { greetIfActive() }
            }
            .onChange(of: voice) { if !$0 { VintageVoiceManager.shared.stop() } }
            .onChange(of: sound) { if !$0 { VintageSoundManager.shared.stop() } }
            .onChange(of: license.allowed) { allowed in
                if allowed { VintageVoiceManager.shared.speak(.verified) }
            }
            .onChange(of: license.message) { message in
                if message == "Срок ключа истёк." { VintageVoiceManager.shared.speak(.expired) }
            }
    }
    @MainActor private func greetIfActive() {
        guard phase == .active, !greeted else { return }
        greeted = true
        if VintagePreference.enabled(VintagePreference.voice) { VintageVoiceManager.shared.speak(.welcome) }
        else { VintageSoundManager.shared.play(.launch) }
    }
}
