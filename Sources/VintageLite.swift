import SwiftUI
struct ActivationError: Error { let message: String }

@main
struct VintageLite: App {
    @StateObject private var license = LicenseSession()
    @Environment(\.scenePhase) private var phase
    @State private var loading = true
    @State private var entered = false
    @State private var serial = UUID()
    @AppStorage(VintagePreference.sound) private var sound = true
    @AppStorage(VintagePreference.snow) private var snow = true

    var body: some Scene {
        WindowGroup {
            ZStack {
                VintageTheme.background.ignoresSafeArea()
                RadialGradient(colors: [VintageTheme.accent.opacity(0.23), .clear], center: .top, startRadius: 0, endRadius: 470).ignoresSafeArea()
                SnowParticleView()
                ScrollView {
                    VStack(spacing: 24) {
                        if license.allowed && entered {
                            VintageLogo(size: 92)
                        } else {
                            Image(systemName: "snowflake").font(.system(size: 62, weight: .light)).foregroundStyle(.white)
                        }
                        VStack(spacing: 6) {
                            Text("VINTAGE LITE").font(.largeTitle.bold()).tracking(2)
                            Text("WINTER EDITION").font(.caption.bold()).tracking(4).foregroundStyle(.secondary)
                        }
                        if loading { ProgressView("Checking License…") }
                        else if license.allowed && entered {
                            VintageCard {
                                VStack(spacing: 18) {
                                    if let sky = WinterAssets.image("VintageSky.jpg") {
                                        Image(uiImage: sky).resizable().scaledToFit().cornerRadius(16)
                                    }
                                    Label("License active", systemImage: "checkmark.seal.fill").foregroundStyle(VintageTheme.success)
                                    if let expiry = license.expiresAt { Text(expiry, style: .date).foregroundStyle(.secondary) }
                                    Toggle("Snowfall", isOn: $snow)
                                    Toggle("Tap sound", isOn: $sound)
                                    Button("Check for updates") { entered = false }.buttonStyle(VintageButton())
                                }
                            }
                        } else {
                            WinterResourceInstaller(hasVerifiedLicense: license.allowed, activate: { key in
                                guard await license.verify(key) else { throw ActivationError(message: license.message) }
                            }, request: { route, body, progress in
                                let credentials = try license.contentCredentials()
                                return try await PrivateContentClient.shared.winterDemoResource(route, body: body, credentials: credentials, progress: progress)
                            }, onContinue: { if license.allowed { entered = true } }).id(serial)
                        }
                        Text("VintageLite  ·  2.3.6 (36)").font(.caption).foregroundStyle(.secondary)
                    }.padding(.horizontal, 22).padding(.vertical, 56).frame(maxWidth: 520).frame(maxWidth: .infinity)
                }
            }
            .preferredColorScheme(.dark).tint(VintageTheme.accent)
            .task { await license.resume(); loading = false }
            .onChange(of: license.allowed) { allowed in
                if !allowed { entered = false; serial = UUID() }
            }
            .onChange(of: phase) { phase in
                if phase == .background {
                    loading = true
                    license.suspend()
                } else if phase == .active && loading {
                    Task { await license.resume(); loading = false }
                }
            }
        }
    }
}
