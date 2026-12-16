import SwiftUI
import UIKit

enum VintageRelease {
    static let version = "2.3.4"
    static let build = "34"
}

private let winterAccent = Color(red: 0.58, green: 0.46, blue: 1)

struct VintageCard<Content: View>: View {
    private let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        content.padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 24))
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.16)) }
    }
}

struct VintageButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(winterAccent.opacity(configuration.isPressed ? 0.7 : 1),
                        in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(.white)
            .opacity(isEnabled ? 1 : 0.35)
    }
}

@main
@MainActor
struct VintageWinterDemoApp: App {
    @State private var credentials: PrivateContentCredentials?
    @State private var completed = false

    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "snowflake")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(winterAccent)
                        Text("VintageLite").font(.largeTitle.bold())
                        Text("Winter Demo").foregroundStyle(.secondary)
                    }
                    if completed {
                        VintageCard {
                            Label("Winter resources installed", systemImage: "checkmark.circle.fill")
                        }
                    } else {
                        WinterResourceInstaller(
                            hasVerifiedLicense: false,
                            loadSavedKey: { try await PrivateContentClient.shared.savedLicenseKey() },
                            activate: { key in
                                guard let device = UIDevice.current.identifierForVendor else {
                                    throw PrivateContentError(code: "device_denied")
                                }
                                let verified = PrivateContentCredentials(
                                    key: key.trimmingCharacters(in: .whitespacesAndNewlines),
                                    device: device.uuidString.lowercased()
                                )
                                try await PrivateContentClient.shared.activate(verified)
                                credentials = verified
                            },
                            request: { resource, body in
                                guard let credentials else {
                                    throw PrivateContentError(code: "unauthorized")
                                }
                                return try await PrivateContentClient.shared.winterDemoResource(
                                    resource, body: body, credentials: credentials
                                )
                            },
                            onContinue: {
                                completed = true
                                credentials = nil
                                Task { await PrivateContentClient.shared.clear() }
                            }
                        )
                    }
                }
                .frame(maxWidth: 480)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .background {
                RadialGradient(colors: [winterAccent.opacity(0.28), .black],
                               center: .topTrailing, startRadius: 0, endRadius: 440)
                    .ignoresSafeArea()
            }
            .preferredColorScheme(.dark)
        }
    }
}
