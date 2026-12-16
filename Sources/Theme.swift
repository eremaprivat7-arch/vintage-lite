import SwiftUI
import UIKit
import Combine

enum VintageTheme {
    static let background = Color(red: 5/255, green: 5/255, blue: 7/255)
    static let card = Color(red: 16/255, green: 16/255, blue: 20/255)
    static let elevated = Color(red: 23/255, green: 23/255, blue: 28/255)
    static let secondary = Color(red: 139/255, green: 139/255, blue: 149/255)
    static let accent = Color(red: 146/255, green: 117/255, blue: 1)
    static let success = Color(red: 52/255, green: 211/255, blue: 153/255)
    static let failure = Color(red: 1, green: 69/255, blue: 69/255)
}

enum VintagePreference {
    static let snow = "vintage.ui.snow"
    static let sound = "vintage.ui.sound"
    static let haptic = "vintage.ui.haptic"
    static let animation = "vintage.ui.animation"
    static func enabled(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) == nil || UserDefaults.standard.bool(forKey: key)
    }
}

struct VintageCard<Content: View>: View {
    private let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        content.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [VintageTheme.elevated, VintageTheme.card], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.30), lineWidth: 0.7))
    }
}

struct VintageButton: ButtonStyle {
    var secondary = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(VintagePreference.animation) private var animations = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.bold)).tracking(1)
            .frame(maxWidth: .infinity, minHeight: 48).padding(.horizontal, 12)
            .foregroundStyle(secondary ? Color.white : Color.black)
            .background(LinearGradient(colors: secondary ? [VintageTheme.elevated, VintageTheme.card] : [Color.white, Color(red: 0.72, green: 0.70, blue: 0.90)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 15))
            .shadow(color: secondary ? .clear : VintageTheme.accent.opacity(0.22), radius: 9)
            .overlay(RoundedRectangle(cornerRadius: 15).stroke(.white.opacity(0.16)))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.35)
            .scaleEffect(configuration.isPressed && animations && !reduceMotion ? 0.98 : 1)
            .animation(animations && !reduceMotion ? .easeOut(duration: 0.15) : nil, value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { pressed in
                if pressed && enabled {
                    VintageHapticManager.selection()
                    VintageSoundManager.shared.play(.tap)
                }
            }
    }
}

struct VintageLogo: View {
    var size: CGFloat = 70
    var body: some View {
        ZStack {
            if let logo = WinterAssets.image("VintageLogo.jpg") {
                Image(uiImage: logo).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: size * 0.2))
            } else {
            Path { p in
                p.move(to: CGPoint(x: size * 0.08, y: size * 0.17))
                p.addLine(to: CGPoint(x: size * 0.35, y: size * 0.27))
                p.addLine(to: CGPoint(x: size * 0.51, y: size * 0.66))
                p.addLine(to: CGPoint(x: size * 0.77, y: size * 0.15))
                p.addLine(to: CGPoint(x: size * 0.94, y: size * 0.05))
                p.addLine(to: CGPoint(x: size * 0.48, y: size * 0.93))
                p.closeSubpath()
            }.fill(LinearGradient(colors: [.white, Color(red: 0.58, green: 0.56, blue: 0.74), .white], startPoint: .topLeading, endPoint: .bottomTrailing))
            Ellipse().stroke(.white.opacity(0.8), lineWidth: 1)
                .frame(width: size * 1.12, height: size * 0.27).rotationEffect(.degrees(-24))
            }
        }.frame(width: size, height: size)
            .shadow(color: VintageTheme.accent.opacity(0.32), radius: 18)
            .accessibilityLabel("VintageLite")
    }
}

/// A bounded, deterministic particle field. No tasks or per-particle state.
struct SnowParticleView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(VintagePreference.snow) private var enabled = true
    @AppStorage(VintagePreference.animation) private var animations = true
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    var body: some View {
        Group {
            if enabled && animations && !reduceMotion && !lowPower && phase == .active {
                TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { timeline in
                    Canvas { context, size in
                        let time = timeline.date.timeIntervalSinceReferenceDate
                        for i in 0..<30 {
                            let seed = Double(i)
                            let radius = 0.7 + Double(i % 3) * 0.45
                            let height = max(1, size.height + 12)
                            let y = (seed * 83 + time * (8 + Double(i % 5) * 3)).truncatingRemainder(dividingBy: height) - 6
                            let x = (seed * 97).truncatingRemainder(dividingBy: max(1, size.width)) + sin(time * 0.2 + seed) * 10
                            let rect = CGRect(x: x, y: y, width: radius * 2, height: radius * 2)
                            context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.12 + Double(i % 4) * 0.045)))
                        }
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

