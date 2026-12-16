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

enum VintageDestination: String, CaseIterable, Identifiable {
    case home = "Home", aim = "Aim", skin = "Skin", misc = "Misc", more = "More"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .aim: return "scope"
        case .skin: return "tshirt.fill"
        case .misc: return "square.grid.2x2.fill"
        case .more: return "ellipsis"
        }
    }
}

struct VintageTabBar: View {
    @Binding var selection: VintageDestination
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(VintagePreference.animation) private var animations = true
    var body: some View {
        HStack(spacing: 4) {
            ForEach(VintageDestination.allCases) { tab in
                Button {
                    guard selection != tab else { return }
                    VintageHapticManager.selection()
                    VintageSoundManager.shared.play(.tap)
                    withAnimation(animations && !reduceMotion ? .easeInOut(duration: 0.2) : nil) { selection = tab }
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: tab.symbol).font(.system(size: 19, weight: .medium))
                        Text(tab.rawValue).font(.system(size: 9, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .foregroundStyle(selection == tab ? Color.white : VintageTheme.secondary)
                    .background(selection == tab ? VintageTheme.accent.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 15))
                }.buttonStyle(.plain)
                    .accessibilityLabel(tab.rawValue.capitalized)
                    .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .padding(8).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.12)))
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 5)
    }
}

enum VintageOperationState: Equatable {
    case ready, processing, applied, restoring, restored, failed, unavailable
    var label: String {
        switch self {
        case .ready: return "Ready"
        case .processing: return "Processing"
        case .applied: return "SUCCESSFULLY COMPLETED"
        case .restoring: return "Restoring"
        case .restored: return "Successfully restored"
        case .failed: return "Operation failed"
        case .unavailable: return "File unavailable"
        }
    }
    var working: Bool { self == .processing || self == .restoring }
}

struct OperationStatusView: View {
    let state: VintageOperationState
    let title: String
    var detail = ""
    var progress: Double? = nil
    var retry: (() -> Void)? = nil
    var restore: (() -> Void)? = nil
    var close: (() -> Void)? = nil
    @State private var symbolVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(VintagePreference.animation) private var animations = true
    private var resultSymbol: String {
        switch state {
        case .applied, .restored: return "checkmark.circle"
        case .failed: return "exclamationmark.circle"
        case .unavailable: return "doc.badge.ellipsis"
        default: return "circle.dashed"
        }
    }
    private var resultColor: Color {
        switch state {
        case .applied, .restored: return VintageTheme.success
        case .failed: return VintageTheme.failure
        default: return VintageTheme.secondary
        }
    }
    var body: some View {
        ZStack {
            Color.black.opacity(0.78).ignoresSafeArea()
            VintageCard {
                VStack(spacing: 20) {
                    if state.working {
                        if let progress {
                            ZStack {
                                Circle().stroke(.white.opacity(0.12), lineWidth: 5)
                                Circle().trim(from: 0, to: min(1, max(0, progress)))
                                    .stroke(LinearGradient(colors: [.white, VintageTheme.accent], startPoint: .top, endPoint: .bottom), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                Text("\(Int(min(1, max(0, progress)) * 100))%").font(.title.bold()).monospacedDigit()
                            }.frame(width: 112, height: 112)
                            Text("Текущий этап").font(.caption).foregroundStyle(VintageTheme.secondary)
                        } else {
                            ProgressView().controlSize(.large).tint(VintageTheme.accent)
                        }
                    } else {
                        Image(systemName: resultSymbol)
                            .font(.system(size: 52, weight: .light))
                            .foregroundStyle(resultColor)
                            .scaleEffect(symbolVisible ? 1 : 0.85)
                            .opacity(symbolVisible ? 1 : 0)
                            .onAppear {
                                withAnimation(animations && !reduceMotion ? .easeOut(duration: 0.3) : nil) { symbolVisible = true }
                            }
                            .shadow(color: resultColor.opacity(0.25), radius: 16)
                    }
                    Text(title).font(.title3.bold()).multilineTextAlignment(.center)
                    Text(state.label).font(.caption.weight(.semibold)).tracking(1)
                    if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(VintageTheme.secondary).multilineTextAlignment(.center) }
                    if state == .failed {
                        Link("Поддержка · @osinxff", destination: URL(string: "https://t.me/osinxff")!)
                        if let retry { Button("Повторить", action: retry).buttonStyle(VintageButton()) }
                    }
                    if let restore, state == .applied { Button("RESTORE", action: restore).buttonStyle(VintageButton(secondary: true)) }
                    if let close, !state.working { Button("CLOSE", action: close).buttonStyle(VintageButton(secondary: true)) }
                }.frame(maxWidth: .infinity)
            }.frame(maxWidth: 420).padding(24)
        }
        .animation(animations && !reduceMotion ? .easeOut(duration: 0.2) : nil, value: state)
        .accessibilityAddTraits(.isModal)
    }
}
