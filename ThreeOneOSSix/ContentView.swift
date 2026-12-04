import SwiftUI
import UIKit
import AVFoundation

private enum VintageTab: CaseIterable, Identifiable {
    case home
    case patches
    case account

    var id: Self { self }

    func title(in language: AppLanguage) -> String {
        switch self {
        case .home: return language.text("tab.home")
        case .patches: return language.text("tab.patches")
        case .account: return "Аккаунт"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .patches: return "shippingbox.fill"
        case .account: return "person.crop.circle.fill"
        }
    }
}

struct ContentView: View {
    @Environment(\.appLanguage) private var language
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @EnvironmentObject private var draftCoordinator: PatchDraftCoordinator
    @EnvironmentObject private var store: PatchProjectStore
    @State private var selection: VintageTab = .home
    @AppStorage("vintage.snow.enabled") private var snowEnabled = true
    @AppStorage("vintage.voice.enabled") private var voiceEnabled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var welcomed = false

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                regularLayout
            } else {
                compactLayout
            }
        }
        .tint(AppTheme.accent)
        .imageScale(.small)
        .onChange(of: draftCoordinator.request?.id) { requestID in
            if requestID != nil { selection = .patches }
        }
        .onChange(of: draftCoordinator.importRequest?.id) { requestID in
            if requestID != nil { selection = .patches }
        }
        .patchStorePresentation(store)
        .overlay {
            if snowEnabled && !reduceMotion {
                VintageSnowOverlay()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .ignoresSafeArea()
            }
        }
        .onAppear {
            if !welcomed {
                welcomed = true
                if voiceEnabled { VintageWelcomeVoice.shared.speak() }
            }
        }
    }

    private var compactLayout: some View {
        TabView(selection: $selection) {
            ForEach(VintageTab.allCases) { tab in
                tabContent(tab)
                    .tabItem {
                        CompactTabLabel(title: tab.title(in: language), systemImage: tab.systemImage)
                    }
                    .tag(tab)
            }
        }
    }

    private var regularLayout: some View {
        NavigationSplitView {
            List {
                ForEach(VintageTab.allCases) { tab in
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { selection = tab }
                    } label: {
                        Label(tab.title(in: language), systemImage: tab.systemImage)
                            .fontWeight(tab == selection ? .semibold : .regular)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(tab == selection ? AppTheme.accent.opacity(0.14) : Color.clear)
                    .accessibilityAddTraits(tab == selection ? .isSelected : [])
                }
            }
            .navigationTitle("VintageLite")
            .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 300)
        } detail: {
            tabContent(selection)
                .id(selection)
        }
        .navigationSplitViewStyle(.balanced)
    }

    @ViewBuilder
    private func tabContent(_ tab: VintageTab) -> some View {
        switch tab {
        case .home:
            DashboardView()
        case .patches:
            NavigationStack { PrivateContentView() }
        case .account:
            LicenseAccountView()
        }
    }
}

private struct CompactTabLabel: View {
    let title: String
    let systemImage: String

    @ViewBuilder
    var body: some View {
        if let image = UIImage(
            systemName: systemImage,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
        )?.withRenderingMode(.alwaysTemplate) {
            Image(uiImage: image)
        } else {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .medium))
        }
        Text(title)
    }
}

private struct DashboardView: View {
    @Environment(\.appLanguage) private var language
    @EnvironmentObject private var appState: AppState
    @State private var showSettings = false
    @State private var showLogs = false
    @AppStorage("vintage.snow.enabled") private var snowEnabled = true
    @AppStorage("vintage.voice.enabled") private var voiceEnabled = true

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: "snowflake")
                            .font(.system(size: 32, weight: .light))
                        Text("VintageLite").font(.largeTitle.bold())
                        Text("OFFICIAL APPLICATION")
                            .font(.caption.weight(.semibold)).tracking(2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 18)
                }
                Section("Appearance & sound") {
                    Toggle("Snow effect", isOn: $snowEnabled)
                    Toggle("Welcome voice", isOn: $voiceEnabled)
                }
                deviceSection
            }
            .scrollContentBackground(.hidden)
            .background(Color.black)
            .navigationTitle("VintageLite")
            .navigationBarTitleDisplayMode(.inline)
            .tint(AppTheme.accent)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showLogs = true } label: {
                        Image(systemName: "apple.terminal")
                    }
                    .accessibilityLabel(language.text("accessibility.open_logs"))
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel(language.text("accessibility.open_settings"))
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showLogs) { LogView() }
        }
    }

    private var deviceSection: some View {
        Section {
            LabeledContent(language.text("dashboard.hardware_model")) {
                Text(AppInfo.displayMachineName)
                    .font(.body.monospaced())
            }
            LabeledContent(language.text("settings.ios_version")) {
                Text("\(AppInfo.osVersion) (\(AppInfo.osBuild))")
                    .font(.body.monospaced())
            }
            HStack {
                Text(language.text("settings.compatibility"))
                Spacer()
                Text(language.text(appState.isSupported ? "settings.supported" : "settings.unsupported"))
                .foregroundStyle(appState.isSupported ? Color.green : Color.red)
            }

            if appState.kernelExploitApplicable {
                HStack {
                    Text(language.text("dashboard.patch_access"))
                    Spacer()
                    if appState.kernelExploitRunning {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(language.text("dashboard.kernel_running"))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } else if SandboxAccess.needsWorseQuery && !SandboxAccess.hasAppGroup {
                        Text(language.text("appgroup.title")).foregroundStyle(.orange)
                    } else if appState.exploitStatus.isFailed {
                        Text(language.text("common.failed")).foregroundStyle(.red)
                    } else {
                        Text(language.text(appState.exploitStatus.isSuccess ? "dashboard.kernel_active" : "dashboard.kernel_inactive"))
                        .foregroundStyle(appState.exploitStatus.isSuccess ? Color.green : Color.secondary)
                    }
                }
            }
        } header: {
            Text(language.text("common.device"))
        } footer: {
            Text(language.text("settings.supported_range_summary"))
        }
    }
}


// Decorative overlay only; does not participate in file or license operations.
private struct VintageSnowOverlay: View {
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: scenePhase != .active)) { timeline in
            Canvas { context, size in
                guard size.width > 0, size.height > 0 else { return }
                let t = timeline.date.timeIntervalSinceReferenceDate
                for i in 0..<36 {
                    let seed = Double(i)
                    let x = (seed * 73.7).truncatingRemainder(dividingBy: size.width)
                    let y = (seed * 97.3 + t * (9 + Double(i % 5) * 4)).truncatingRemainder(dividingBy: size.height + 12) - 6
                    let drift = sin(t * 0.55 + seed) * 9
                    let radius = 0.65 + Double(i % 4) * 0.45
                    let rect = CGRect(x: x + drift, y: y, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.12 + Double(i % 4) * 0.09)))
                }
            }
        }
    }
}

@MainActor
private final class VintageWelcomeVoice {
    static let shared = VintageWelcomeVoice()
    private let synthesizer = AVSpeechSynthesizer()
    func speak() {
        guard !synthesizer.isSpeaking else { return }
        let utterance = AVSpeechUtterance(string: "Welcome to Vintage Lite.")
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        synthesizer.speak(utterance)
    }
}
