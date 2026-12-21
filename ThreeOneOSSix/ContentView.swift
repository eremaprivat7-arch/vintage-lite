import SwiftUI
import UIKit

private typealias VintageTab = VintageDestination

struct ContentView: View {
    @Environment(\.appLanguage) private var language
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @EnvironmentObject private var draftCoordinator: PatchDraftCoordinator
    @EnvironmentObject private var store: PatchProjectStore
    @State private var selection: VintageTab = .home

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
            if requestID != nil { selection = .aim }
        }
        .onChange(of: draftCoordinator.importRequest?.id) { requestID in
            if requestID != nil { selection = .aim }
        }
        .patchStorePresentation(store)
    }

    private var compactLayout: some View {
        VStack(spacing: 0) {
            TabView(selection: $selection) {
                ForEach(VintageTab.allCases) { tab in
                    tabContent(tab)
                        .toolbar(.hidden, for: .tabBar)
                        .tag(tab)
                }
            }
            .toolbar(.hidden, for: .tabBar)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            VintageTabBar(selection: $selection)
                .fixedSize(horizontal: false, vertical: true)
        }
        .background(VintageTheme.background)

    }

    private var regularLayout: some View {
        NavigationSplitView {
            List {
                ForEach(VintageTab.allCases) { tab in
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { selection = tab }
                    } label: {
                        Label(tab.rawValue, systemImage: tab.symbol)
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
            VintageHomeView()
        case .aim:
            NavigationStack { PrivateContentView(scope: .aim) }
        case .skin:
            NavigationStack { PrivateContentView(scope: .skin) }
        case .misc:
            NavigationStack { PrivateContentView(scope: .misc) }
        case .more:
            VintageMoreView()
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

    var body: some View {
        NavigationStack {
            List {
                deviceSection
            }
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
