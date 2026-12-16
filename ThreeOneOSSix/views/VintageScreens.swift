import SwiftUI
import UIKit

struct VintageSplashView: View {
    var message = "Проверяем доступ…"
    var checking = true
    var retry: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(VintagePreference.animation) private var animations = true
    @State private var visible = false
    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            VintageLogo(size: 112)
            Text("VINTAGELITE").font(.system(.largeTitle, design: .rounded).weight(.heavy)).tracking(2)
            Text("PREMIUM EXPERIENCE").font(.caption.weight(.medium)).tracking(4).foregroundStyle(VintageTheme.secondary)
            Spacer()
            if checking { ProgressView().tint(VintageTheme.accent) }
            Text(message).font(.subheadline).multilineTextAlignment(.center).foregroundStyle(VintageTheme.secondary)
            if !checking, let retry { Button("Повторить проверку", action: retry).buttonStyle(VintageButton()) }
            Text("v\(VintageRelease.version) · \(VintageRelease.build)").font(.caption.monospaced()).foregroundStyle(VintageTheme.secondary)
        }
        .padding(32).frame(maxWidth: 520).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VintageTheme.background.ignoresSafeArea())
        .opacity(visible ? 1 : 0)
        .onAppear { withAnimation(animations && !reduceMotion ? .easeOut(duration: 0.25) : nil) { visible = true } }
    }
}

struct VintageBanner: View {
    var title = "VintageLite"
    var subtitle = "WINTER EDITION"
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            GeometryReader { proxy in
                Image("VintageAnime").resizable().scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height).clipped()
            }
            LinearGradient(colors: [VintageTheme.accent.opacity(0.08), .black.opacity(0.85)], startPoint: .topTrailing, endPoint: .bottomLeading)
            VStack(alignment: .leading, spacing: 7) {
                Text(subtitle).font(.caption2.weight(.bold)).tracking(3).foregroundStyle(.white.opacity(0.7))
                Text(title).font(.system(.largeTitle, design: .rounded).weight(.bold)).italic()
            }.padding(22)
        }.frame(height: 176).clipShape(RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.16)))
    }
}

struct VintageHomeView: View {
    @EnvironmentObject private var license: LicenseSession
    @EnvironmentObject private var store: PatchProjectStore
    private var guest: PatchLibraryItem? {
        store.items.first { $0.id.uuidString == "1F1E6842-F57A-48E0-88B8-BFD7E91D0F85" }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("VintageLite").font(.title2.bold()).italic()
                                Text("v\(VintageRelease.version)").font(.system(size: 9, weight: .semibold)).padding(4)
                                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(.white.opacity(0.35)))
                            }
                            Text("OFFICIAL APPLICATION").font(.system(size: 9)).tracking(2).foregroundStyle(VintageTheme.secondary)
                        }
                        Spacer()
                        Link(destination: URL(string: "https://t.me/VintageLiteStatus")!) {
                            Image(systemName: "bell").font(.title3).frame(width: 44, height: 44)
                        }.accessibilityLabel("Канал обновлений")
                    }
                    VintageBanner()
                    // One bundled banner, so a single active page indicator.
                    Circle().fill(.white).frame(width: 5, height: 5).accessibilityHidden(true)
                    NavigationLink { VintageCleanerView() } label: {
                        VintageFeatureRow(title: "Cleaner", subtitle: "Clean VintageLite cache", icon: "trash")
                    }.buttonStyle(VintageNavigationStyle())
                    if let guest {
                        if guest.isLocked {
                            Button { store.requestUnlock(for: guest) } label: {
                                VintageFeatureRow(title: "Reset Guest", subtitle: "Unlock reset guest patch", icon: "arrow.triangle.2.circlepath")
                            }.buttonStyle(VintageNavigationStyle())
                        } else {
                            NavigationLink { PatchProjectDetailView(store: store, projectID: guest.id) } label: {
                                VintageFeatureRow(title: "Reset Guest", subtitle: "Apply guest reset patch", icon: "arrow.triangle.2.circlepath")
                            }.buttonStyle(VintageNavigationStyle())
                        }
                    } else {
                        VintageFeatureRow(title: "Reset Guest", subtitle: store.isBusy ? "Loading…" : "File unavailable", icon: "arrow.triangle.2.circlepath").opacity(0.5)
                    }
                    VintageCard {
                        HStack(spacing: 12) {
                            Label(license.busy ? "Checking…" : (license.allowed ? "Access verified" : "Not verified"), systemImage: "checkmark.shield")
                                .foregroundStyle(license.allowed ? VintageTheme.success : VintageTheme.secondary)
                            Divider().frame(height: 24)
                            VStack(alignment: .leading, spacing: 3) {
                                Label(license.allowed ? "License Active" : "License Inactive", systemImage: "key.horizontal")
                                if let end = license.expiresAt { Text(end, style: .date).foregroundStyle(VintageTheme.secondary) }
                            }
                        }.font(.system(size: 10, weight: .medium)).frame(maxWidth: .infinity)
                    }
                }.padding(20).frame(maxWidth: 640).frame(maxWidth: .infinity)
            }.background(VintageTheme.background).toolbar(.hidden, for: .navigationBar)
        }
    }
}

struct VintageFeatureRow: View {
    let title: String
    let subtitle: String
    let icon: String
    var body: some View {
        VintageCard {
            HStack(spacing: 18) {
                Image(systemName: icon).font(.system(size: 29, weight: .medium))
                    .frame(width: 38).shadow(color: VintageTheme.accent.opacity(0.45), radius: 8)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(VintageTheme.secondary)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right").font(.subheadline)
            }.foregroundStyle(.white).frame(minHeight: 40)
        }
    }
}

struct VintageNavigationStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.65 : 1)
            .onChange(of: configuration.isPressed) { pressed in
                if pressed { VintageHapticManager.selection(); VintageSoundManager.shared.play(.tap) }
            }
    }
}

struct VintageMoreView: View {
    @State private var showAccount = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Button { showAccount = true } label: {
                        VintageFeatureRow(title: "Account", subtitle: "License and bonus", icon: "person.crop.circle")
                    }
                    NavigationLink { VintageSettingsView() } label: {
                        VintageFeatureRow(title: "Settings", subtitle: "Sound, voice and appearance", icon: "gearshape")
                    }
                }.padding(20).frame(maxWidth: 640).frame(maxWidth: .infinity)
            }.background(VintageTheme.background).navigationTitle("MORE").navigationBarTitleDisplayMode(.inline)
                .buttonStyle(VintageNavigationStyle())
                .sheet(isPresented: $showAccount) { VintageAccountView() }
        }
    }
}

struct VintageCleanerView: View {
    @State private var cleaning = false
    @State private var result: Int64?
    @State private var showOperation = false
    @Environment(\.scenePhase) private var phase
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VintageBanner(title: "Cleaner", subtitle: "VINTAGELITE CACHE")
                VintageCard {
                    VStack(spacing: 20) {
                        Image(systemName: "trash").font(.system(size: 44, weight: .light))
                        Text("Ready to clean").font(.title2.bold())
                        Text("Очищает только HTTP-кэш VintageLite. Аккаунты, файлы игры и резервные копии сохраняются.")
                            .font(.subheadline).foregroundStyle(VintageTheme.secondary).multilineTextAlignment(.center)
                        if let result { Text("Освобождено: \(ByteCountFormatter.string(fromByteCount: result, countStyle: .file))").font(.caption) }
                        Button("CLEANER", action: clean).buttonStyle(VintageButton()).disabled(cleaning)
                    }.frame(maxWidth: .infinity)
                }
            }.padding(20).frame(maxWidth: 640).frame(maxWidth: .infinity)
        }.background(VintageTheme.background).navigationTitle("CLEANER").navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(cleaning)
            .overlay {
                if showOperation {
                    OperationStatusView(state: cleaning ? .processing : .applied, title: "CLEANER",
                        detail: cleaning ? "Очищаем HTTP-кэш…" : "Освобождено: \(ByteCountFormatter.string(fromByteCount: result ?? 0, countStyle: .file))",
                        close: { showOperation = false })
                }
            }
    }
    @MainActor private func clean() {
        guard !cleaning else { return }
        cleaning = true; showOperation = true
        VintageHapticManager.selection()
        Task {
            let freed = await Task.detached(priority: .utility) {
                let cache = URLCache.shared
                let before = cache.currentDiskUsage
                cache.removeAllCachedResponses()
                return Int64(max(0, before - cache.currentDiskUsage))
            }.value
            result = freed; cleaning = false
            if phase == .active {
                VintageHapticManager.result(success: true)
            }
        }
    }
}

struct VintageAccountView: View {
    @EnvironmentObject private var license: LicenseSession
    @Environment(\.scenePhase) private var phase
    @State private var renewalOpen = false
    @State private var confirmCopy = false
    @State private var copied = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VintageBanner(title: "Your account", subtitle: "VINTAGELITE MEMBERSHIP")
                    VintageCard {
                        VStack(alignment: .leading, spacing: 16) {
                            Label(license.allowed ? "Ключ активен" : "Доступ не подтверждён", systemImage: "checkmark.shield")
                                .foregroundStyle(license.allowed ? VintageTheme.success : VintageTheme.secondary)
                            if let end = license.expiresAt {
                                TimelineView(.periodic(from: .now, by: phase == .active ? 1 : 3600)) { tick in
                                    Text(remaining(end, now: tick.date)).font(.system(.largeTitle, design: .rounded).bold())
                                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                                }
                                Text("До \(end.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(VintageTheme.secondary)
                            } else { Text("Уточняем срок ключа…").foregroundStyle(VintageTheme.secondary) }
                            Button("Продлить ключ") { renewalOpen = true }
                                .buttonStyle(VintageButton()).disabled(!license.allowed)
                            Divider()
                            Text("Ключ: •••• " + String(license.activeKey.suffix(4))).font(.subheadline.monospaced())
                        }
                    }
                    VintageCard {
                        VStack(spacing: 15) {
                            LabeledContent("Устройство", value: AppInfo.displayMachineName)
                            LabeledContent("iOS", value: AppInfo.osVersion)
                            LabeledContent("VintageLite", value: "\(VintageRelease.version) (\(VintageRelease.build))")
                        if Bundle.main.object(forInfoDictionaryKey: "EnableWinterDemoResources") as? Bool == true {
                            Button { repeatResourceSetup = true } label: {
                                Label("Winter Resources", systemImage: "snowflake")
                            }
                        }
                            LabeledContent("Проверка сервера", value: license.busy ? "Выполняется" : (license.allowed ? "Доступ подтверждён" : "Нет подтверждения"))
                        }.font(.subheadline)
                    }
                    VintageCard {
                        VStack(alignment: .leading, spacing: 15) {
                            Text("Бонус за ключ").font(.headline)
                            Text("При необходимости скопируй ключ для личного чата с ботом.").font(.subheadline).foregroundStyle(VintageTheme.secondary)
                            Button(copied ? "Ключ скопирован" : "Скопировать ключ") { confirmCopy = true }
                                .disabled(license.activeKey.isEmpty).buttonStyle(VintageButton(secondary: true))
                            Link("Получить бонус", destination: URL(string: "https://t.me/vintagelite_bot")!).buttonStyle(VintageButton())
                            Link("Канал обновлений", destination: URL(string: "https://t.me/VintageLiteStatus")!)
                        }
                    }
                }.padding(20).frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
            .background(VintageTheme.background).navigationTitle("ACCOUNT").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $renewalOpen) { LicenseRenewalView(license: license) }
            .confirmationDialog("Скопировать полный ключ в буфер обмена?", isPresented: $confirmCopy, titleVisibility: .visible) {
                Button("Скопировать") {
                    UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: license.activeKey]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)])
                    copied = true
                }
                Button("Отмена", role: .cancel) {}
            }
        }
    }
    private func remaining(_ end: Date, now: Date) -> String {
        let s = max(0, Int(end.timeIntervalSince(now)))
        return String(format: "%d д %02d:%02d:%02d", s / 86400, s / 3600 % 24, s / 60 % 60, s % 60)
    }
}

struct VintageSettingsView: View {
    @EnvironmentObject private var license: LicenseSession
    @State private var repeatResourceSetup = false

    @State private var showSystemSettings = false
    @State private var showLogs = false
    @AppStorage(VintagePreference.snow) private var snow = true
    @AppStorage(VintagePreference.sound) private var sound = true
    @AppStorage(VintagePreference.haptic) private var haptic = true
    @AppStorage(VintagePreference.animation) private var animations = true
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VintageCard {
                    VStack(spacing: 18) {
                        Toggle(isOn: $snow) { Label("Snow Effect", systemImage: "snowflake") }
                        Divider()
                        Toggle(isOn: $sound) { Label("Sound Effects", systemImage: "speaker.wave.2") }
                        Divider()
                        Toggle(isOn: $haptic) { Label("Haptic Feedback", systemImage: "hand.tap") }
                        Divider()
                        Toggle(isOn: $animations) { Label("Interface Animations", systemImage: "sparkles") }
                    }.font(.subheadline)
                }
                Text("Снег приостанавливается в фоне, при Reduce Motion и энергосбережении. Звуки можно отключить переключателем Sound Effects.")
                    .font(.caption).foregroundStyle(VintageTheme.secondary)
                VintageCard {
                    VStack(alignment: .leading, spacing: 20) {
                        LabeledContent("VintageLite", value: "\(VintageRelease.version) (\(VintageRelease.build))")
                        if Bundle.main.object(forInfoDictionaryKey: "EnableWinterDemoResources") as? Bool == true {
                            Button { repeatResourceSetup = true } label: {
                                Label("Winter Resources", systemImage: "snowflake")
                            }
                        }
                        Button { showSystemSettings = true } label: { Label("Системные настройки и сведения", systemImage: "slider.horizontal.3") }
                        Button { showLogs = true } label: { Label("Журнал приложения", systemImage: "terminal") }
                        Link("Поддержка · @osinxff", destination: URL(string: "https://t.me/osinxff")!)
                        Link("Канал обновлений", destination: URL(string: "https://t.me/VintageLiteStatus")!)
                    }.font(.subheadline)
                }
            }.padding(20).frame(maxWidth: 640).frame(maxWidth: .infinity)
        }.background(VintageTheme.background).navigationTitle("SETTINGS").navigationBarTitleDisplayMode(.inline)
            .onChange(of: snow) { _ in VintageSoundManager.shared.play(.tap) }
            .onChange(of: sound) { enabled in if enabled { VintageSoundManager.shared.play(.tap) } }
            .onChange(of: haptic) { _ in VintageSoundManager.shared.play(.tap) }
            .onChange(of: animations) { _ in VintageSoundManager.shared.play(.tap) }
            .sheet(isPresented: $showSystemSettings) { SettingsView() }
            .sheet(isPresented: $showLogs) { LogView() }
            .sheet(isPresented: $repeatResourceSetup) {
                WinterResourceInstaller(
                    hasVerifiedLicense: license.allowed,
                    activate: { key in
                        guard await license.verify(key) else {
                            throw PrivateContentError(code: "license_denied")
                        }
                    },
                    request: { route, body in
                        let credentials = try license.contentCredentials()
                        return try await PrivateContentClient.shared.winterDemoResource(
                            route, body: body, credentials: credentials
                        )
                    },
                    onContinue: { repeatResourceSetup = false }
                )
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(VintageTheme.background.ignoresSafeArea())
            }
    }
}

private struct LicenseRenewalView: View {
    @ObservedObject var license: LicenseSession
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var sending = false
    @State private var feedback = ""
    @State private var finished = false

    var body: some View {
        NavigationStack {
            Form {
                if finished {
                    Label("Срок ключа продлён", systemImage: "checkmark.circle")
                } else {
                    Section {
                        SecureField("Новый ключ", text: $key)
                            .autocorrectionDisabled().textInputAutocapitalization(.never)
                            .disabled(sending)
                    } footer: {
                        Text("Время нового ключа добавится к оставшемуся сроку. Использовать новый ключ для входа после этого нельзя.")
                    }
                    if !feedback.isEmpty { Text(feedback) }
                    Button(sending ? "Продлеваем…" : "Продлить ключ") {
                        sending = true
                        feedback = ""
                        Task {
                            defer { sending = false }
                            do {
                                try await license.renew(using: key.trimmingCharacters(in: .whitespacesAndNewlines))
                                key = ""
                                finished = true
                            } catch {
                                feedback = error.localizedDescription
                            }
                        }
                    }.disabled(sending || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("Продлить ключ")
            .toolbar { Button(finished ? "Готово" : "Закрыть") { dismiss() }.disabled(sending) }
        }.interactiveDismissDisabled(sending)
    }
}
