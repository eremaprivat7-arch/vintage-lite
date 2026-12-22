import SwiftUI
import Security
import UIKit
import Foundation

@main
struct ThreeOneOSSixApp: App {
    @StateObject private var license = LicenseSession()
    @State private var initialAccessCheck = true
    @StateObject private var appState = AppState()
    @StateObject private var patchDraftCoordinator = PatchDraftCoordinator()
    @StateObject private var fileOperationCoordinator = FileOperationCoordinator()
    @StateObject private var patchStore = PatchProjectStore()
    @AppStorage(AppLanguage.storageKey) private var languageCode = AppLanguage.english.rawValue
    @Environment(\.scenePhase) private var scenePhase

    init() {
        setupLogCapture()
        SandboxAccess.prepare()
        log("app: VintageLite \(VintageRelease.version) (\(VintageRelease.build)) launching — iOS \(AppInfo.osVersion) (\(AppInfo.osBuild)) \(AppInfo.machineName)")
    }

    private var language: AppLanguage {
        AppLanguage(rawValue: languageCode) ?? .english
    }

    var body: some Scene {
      WindowGroup {
    Group {
        if initialAccessCheck {
            VintageSplashView()
        } else if license.unlocked {
            ContentView()
                .overlay(alignment: .top) {
                    ServerConnectionTest()
                        .padding(.top, 10)
                        .allowsHitTesting(false)
                }
                .preferredColorScheme(.dark)
                .tint(VintageTheme.accent)
                .environmentObject(license)
                .environmentObject(appState)
                .environmentObject(patchDraftCoordinator)
                .environmentObject(fileOperationCoordinator)
                .environmentObject(patchStore)
                .environment(\.appLanguage, language)
                .environment(\.locale, language.locale)
                .onAppear {
                    appState.detectSupport()
                }
                .onChange(of: scenePhase) { phase in
                    guard phase == .active else { return }
                    appState.detectSupport()
                }
            } else {
                if license.maintenance || license.needsUpdate {
                    ReleaseBlockedView(license: license)
                    .task {
                        while !Task.isCancelled {
                            do { try await Task.sleep(nanoseconds: 15_000_000_000) }
                            catch { return }
                            await license.resume()
                        }
                    }
                } else if license.hasSavedKey {
                    VintageSplashView(
                        message: license.message.isEmpty ? "Проверяем доступ…" : license.message,
                        checking: license.busy || license.message.isEmpty,
                        retry: { Task { await license.resume() } }
                    )
                } else {
                    AccessKeyView(license: license)
                }
            }
            }
            .onOpenURL { url in
                patchDraftCoordinator.presentImport(url)
            }
            .modifier(VintageExperienceModifier(license: license))
            .task {
                await license.resume()
                initialAccessCheck = false
                SyncService.shared.startAutoSync(coordinator: patchDraftCoordinator)
            }
            .onChange(of: scenePhase) { phase in
                if phase == .background { license.suspend() }
                if phase == .active { Task { await license.resume() } }
            }
        }
    }
}

private final class LicenseTransport: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
final class LicenseSession: ObservableObject {
    @Published private(set) var needsUpdate = false
    @Published private(set) var maintenance = false
    @Published private(set) var allowed = false {
        didSet {
            if !allowed { sealUntil = nil }
        }
    }
    private var sealUntil: Date?
    var unlocked: Bool {
        guard allowed, let sealUntil, let expiresAt else { return false }
        let now = Date()
        return sealUntil > now && expiresAt > now
    }
    @Published private(set) var busy = false
    @Published private(set) var message = ""
    private static let item: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "VintageLite.activation",
        kSecAttrAccount as String: "license"
    ]
    @Published private(set) var hasSavedKey = false
    @Published private(set) var expiresAt: Date?
    private(set) var activeKey = ""

    init() {
        var query = Self.item
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let data = result as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty {
            activeKey = key
            hasSavedKey = true
        }
    }

    private func remember(_ key: String) throws {
        if hasSavedKey && activeKey == key { return }
        let attributes: [String: Any] = [
            kSecValueData as String: Data(key.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        var status = SecItemUpdate(Self.item as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let item = Self.item.merging(attributes) { _, value in value }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw LicenseFailure("Не удалось сохранить ключ на iPhone.") }
        hasSavedKey = true
    }
    private func deviceIdentifier() throws -> String {
        var item = Self.item
        item[kSecAttrAccount as String] = "device-id"
        var query = item
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data,
           let value = String(data: data, encoding: .utf8), UUID(uuidString: value) != nil {
            return value
        }
        guard status == errSecItemNotFound, let identifier = UIDevice.current.identifierForVendor else {
            throw LicenseFailure("Не удалось прочитать ID этого устройства.")
        }
        let value = identifier.uuidString
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else {
            throw LicenseFailure("Не удалось сохранить ID этого устройства.")
        }
        return value
    }

    private var generation = UUID()
    private var timer: Task<Void, Never>?
    private let client: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration, delegate: LicenseTransport(), delegateQueue: nil)
    }()

    func suspend() {
        Task { await PrivateContentClient.shared.clear() }
        generation = UUID()
        timer?.cancel()
        busy = false
        allowed = false
    }

    func resume() async {
        guard !busy, !unlocked else { return }
        if !activeKey.isEmpty {
            _ = await verify(activeKey)
        } else {
            guard let configured = Bundle.main.object(forInfoDictionaryKey: "LicenseServerURL") as? String,
                  let base = URL(string: configured), base.scheme == "https", base.host != nil,
                  var components = URLComponents(url: base.appendingPathComponent("api/status"),
                                                 resolvingAgainstBaseURL: false) else { return }
            components.queryItems = [
                URLQueryItem(name: "app_version", value: VintageRelease.version),
                URLQueryItem(name: "app_build", value: VintageRelease.build)
            ]
            guard let url = components.url else { return }
            let attempt = generation
            busy = true
            defer { if generation == attempt { busy = false } }
            struct Status: Decodable {
                let maintenance: Bool
                let update_required: Bool?
            }
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            guard let (data, response) = try? await client.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200, generation == attempt,
                  let status = try? JSONDecoder().decode(Status.self, from: data) else { return }
            maintenance = status.maintenance
            needsUpdate = status.update_required == true
        }
    }

    func contentCredentials() throws -> PrivateContentCredentials {
        guard allowed, !activeKey.isEmpty else { throw PrivateContentError(code: "license_denied") }
        return PrivateContentCredentials(key: activeKey, device: try deviceIdentifier())
    }

    func checkForApply() async -> Bool {
        guard allowed, !activeKey.isEmpty else { return false }
        return await verify(activeKey)
    }

    func verify(_ supplied: String) async -> Bool {
        let attempt = UUID()
        generation = attempt
        timer?.cancel()
        busy = true
        message = ""
        let key = supplied.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { if generation == attempt { busy = false } }
        do {
            guard let configured = Bundle.main.object(forInfoDictionaryKey: "LicenseServerURL") as? String,
                  let base = URL(string: configured), base.scheme == "https", base.host != nil else {
                throw LicenseFailure("Сервер ключей не настроен.")
            }
            let device = try deviceIdentifier()
            let textHash = AccessSeal.textDigest()
            guard textHash.count == 64 else { throw LicenseFailure("Integrity error") }
            var request = URLRequest(url: base.appendingPathComponent("api/check"))
            request.httpMethod = "POST"
            request.timeoutInterval = 10
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(["key": key, "device": device, "text_sha": textHash,
                                                        "app_version": VintageRelease.version,
                                                        "app_build": VintageRelease.build])
            let (data, response) = try await client.data(for: request)
            guard generation == attempt else { return false }
            struct Reply: Decodable {
                let valid: Bool?
                let token: String?
                let remaining: Int?
                let error: String?
                let update_required: Bool?
            }
            let reply = try JSONDecoder().decode(Reply.self, from: data)
            if (response as? HTTPURLResponse)?.statusCode == 503, reply.error == "maintenance" {
                allowed = false
                maintenance = true
                needsUpdate = reply.update_required == true
                return false
            }
            maintenance = false
            needsUpdate = false
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  reply.valid == true, let seconds = reply.remaining, seconds > 0 else {
                let reasons = ["expired": "Срок ключа истёк.", "full": "Все места на ключе заняты.",
                               "blocked": "Это устройство отключено.", "invalid": "Ключ неверный или отозван."]
                if (response as? HTTPURLResponse)?.statusCode == 403,
                   reasons[reply.error ?? ""] != nil {
                    SecItemDelete(Self.item as CFDictionary)
                    hasSavedKey = false
                    activeKey = ""
                }
                throw LicenseFailure(reasons[reply.error ?? ""] ?? "Сервер не подтвердил доступ.")
            }
            guard let token = reply.token,
                  let sealExpiry = AccessSeal.verify(token: token, device: device, key: key, text: textHash)
            else { throw LicenseFailure("Invalid license signature") }
            try remember(key)
            activeKey = key
            expiresAt = Date().addingTimeInterval(TimeInterval(seconds))
            sealUntil = sealExpiry
            allowed = true
            timer = Task { [weak self] in
                let remaining = min(TimeInterval(seconds), sealExpiry.timeIntervalSinceNow)
                let delay = max(0, min(30.0, remaining / 2.0))
                do { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
                catch { return }
                guard let self, self.generation == attempt else { return }
                if sealExpiry.timeIntervalSinceNow <= 0 || self.expiresAt.map({ $0 <= Date() }) == true { self.allowed = false }
                // A separate task lets verify cancel the previous timer without cancelling the request.
                Task { _ = await self.verify(key) }
            }
            return true
        } catch {
            guard generation == attempt else { return false }
            allowed = false
            message = (error as? LicenseFailure)?.text ?? "Не удалось проверить ключ. Проверь подключение."
            return false
        }
    }

    private struct LicenseFailure: Error {
        let text: String
        init(_ text: String) { self.text = text }
    }
}

enum VintageRelease {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "AppReleaseDisplayVersion") as? String
            ?? "3.0.0"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "38"
    }
}

private struct ReleaseBlockedView: View {
    @ObservedObject var license: LicenseSession

    var body: some View {
        VStack(spacing: 20) {
            Image("VintageLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 20))
            Text(license.needsUpdate ? "UPDATE REQUIRED" : "MAINTENANCE")
                .font(.title.bold())
            Text(license.needsUpdate
                 ? "Для этой версии включён патч. Скачай новую версию в нашем Telegram-канале."
                 : "В приложении идут работы. Информация об обновлении — в нашем Telegram-канале.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Link("DOWNLOAD UPDATE",
                 destination: URL(string: "https://t.me/VintageLiteStatus")!)
                .buttonStyle(VintageButton())
            Button("Проверить снова") { Task { await license.resume() } }
                .disabled(license.busy)
            Text("Версия \(VintageRelease.version) · сборка \(VintageRelease.build)")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(28)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VintageTheme.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

struct LicenseAccountView: View {
    var body: some View { VintageAccountView() }
}

private struct AccessKeyView: View {
    @ObservedObject var license: LicenseSession
    @State private var key = ""


    @State private var revealKey = false

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 26) {
                    VintageLogo(size: 96)
                    VStack(spacing: 8) {
                        Text("VINTAGE LITE").font(.largeTitle.weight(.black)).tracking(2)
                        Text("PREMIUM ACCESS").font(.caption.weight(.bold)).tracking(3)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Group {
                            if revealKey { TextField("Введи ключ", text: $key) }
                            else { SecureField("Введи ключ", text: $key) }
                        }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(validate)
                        Button { revealKey.toggle() } label: {
                            Image(systemName: revealKey ? "eye.slash" : "eye").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(revealKey ? "Скрыть ключ" : "Показать ключ")
                    }
                    .padding(.leading, 16).padding(.trailing, 4).padding(.vertical, 4)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.18)))
                    if license.busy { ProgressView("Проверяем лицензию…").tint(VintageTheme.accent) }
                    if !license.message.isEmpty {
                        Text(license.message).font(.subheadline).foregroundStyle(VintageTheme.failure)
                    }
                    Button(action: validate) {
                        Text(license.busy ? "VERIFYING…" : "ACTIVATE").font(.headline.weight(.heavy)).tracking(1.5)
                            .frame(maxWidth: .infinity).padding(.vertical, 17)
                            .foregroundStyle(.white).background(VintageTheme.accent.opacity(0.8), in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .disabled(license.busy)
                .padding(28).frame(maxWidth: 480)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
        }
        .background(VintageTheme.background.ignoresSafeArea())
        .preferredColorScheme(.dark).tint(VintageTheme.accent)
    }

    private func validate() {
        guard !license.busy else { return }
        Task { _ = await license.verify(key) }
    }
}

class AppState: ObservableObject {
    @Published var exploitStatus: ExploitStatus = .notStarted
    @Published var unsupportedMessage: String?
    @Published var kernelExploitRunning = false

    private var autoRunAttempted = false

    var kernelExploitApplicable: Bool {
        KernelExploit.isApplicable(
            major: AppInfo.versionTuple.major,
            minor: AppInfo.versionTuple.minor,
            patch: AppInfo.versionTuple.patch,
            build: AppInfo.osBuild
        )
    }

    var isSupported: Bool { unsupportedMessage == nil }

    func detectSupport() {
        let v = AppInfo.versionTuple
        let supported = ExploitSupportPolicy.isSupported(
            major: v.major,
            minor: v.minor,
            patch: v.patch,
            build: AppInfo.osBuild
        )
#if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--simulate-access") {
            exploitStatus = .success(method: "Simulator preview")
        }
#endif

        unsupportedMessage = supported ? nil : "iOS \(AppInfo.osVersion) (\(AppInfo.osBuild))"
        if let unsupportedMessage {
            exploitStatus = .unsupported(unsupportedMessage)
            return
        }

        let applicable = KernelExploit.isApplicable(
            major: v.major,
            minor: v.minor,
            patch: v.patch,
            build: AppInfo.osBuild
        )
        guard applicable else { return }

        refreshKernelExploitStatus()
        maybeAutoRunKernelExploit()
    }

    private func maybeAutoRunKernelExploit() {
        guard !kernelExploitRunning,
              !exploitStatus.isSuccess,
              !exploitStatus.isFailed,
              !autoRunAttempted else { return }
        autoRunAttempted = true
        log("app: starting kernel exploit automatically")
        runKernelExploitIfNeeded()
    }

    private func refreshKernelExploitStatus() {
        guard !kernelExploitRunning else { return }

        // iOS < 26: kernel R/W success persists (no sandbox probe)
        // iOS >= 26: verify full sandbox escape is still active
        if KernelExploit.requiresSandboxEscape {
            if KernelExploit.hasSandboxAccess() {
                if !exploitStatus.isSuccess {
                    exploitStatus = .success(method: SandboxAccess.backend.displayName)
                    log("app: existing \(SandboxAccess.backend.displayName) access is still active")
                }
            } else if exploitStatus.isSuccess {
                exploitStatus = .notStarted
                log("app: sandbox access is no longer active")
            }
        }
    }

    func runKernelExploitIfNeeded() {
        refreshKernelExploitStatus()
        guard !kernelExploitRunning,
              !exploitStatus.isSuccess,
              !exploitStatus.isFailed else { return }
        kernelExploitRunning = true
        exploitStatus = .notStarted
        let backend = SandboxAccess.backend
        log("app: running \(backend.displayName) access setup on background...")
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = KernelExploit.run()
            DispatchQueue.main.async {
                self.kernelExploitRunning = false
                if ok {
                    self.exploitStatus = .success(method: backend.displayName)
                    if backend == .kernel {
                        log("app: kernel access active")
                    } else {
                        log("app: \(backend.displayName) access active")
                    }
                } else {
                    self.exploitStatus = .failed(method: backend.displayName, code: -1)
                    if backend == .worseQuery && !SandboxAccess.hasAppGroup {
                        log("app: worse_query needs an App Group; re-sign with a tool that provides one")
                    } else {
                        log("app: \(backend.displayName) setup failed — relaunch the app before retrying")
                    }
                }
            }
        }
    }
}

extension LicenseSession {
    func renew(using donor: String) async throws {
        let credentials = try contentCredentials()
        guard let configured = Bundle.main.object(forInfoDictionaryKey: "LicenseServerURL") as? String,
              let base = URL(string: configured), base.scheme == "https", base.host != nil else {
            throw RenewalError("Сервер ключей не настроен.")
        }
        var request = URLRequest(url: base.appendingPathComponent("api/renew"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["key": credentials.key, "device": credentials.device,
            "renewal_key": donor, "app_version": VintageRelease.version, "app_build": VintageRelease.build])
        let (data, response) = try await client.data(for: request)
        struct Reply: Decodable { let remaining: Int? }
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 409 || status == 400 {
            throw RenewalError("Проверьте новый ключ. Для продления нужен действующий ключ без привязанных устройств.")
        }
        guard status == 200, let seconds = try JSONDecoder().decode(Reply.self, from: data).remaining, seconds > 0 else {
            throw RenewalError("Сервер не подтвердил продление. Попробуйте позже с тем же ключом.")
        }
        if activeKey == credentials.key && allowed {
            expiresAt = Date().addingTimeInterval(TimeInterval(seconds))
        }
    }

    private struct RenewalError: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }
}

import Foundation

import CryptoKit
import MachO

enum AccessSeal {
    private static let appId = "vintagelite"
    private static let publicKey = "x/aUEiOVBybb4VSKqxKfiyrCCJ339Fn5+MP/A38AqO4="

    static func textDigest() -> String {
        guard let header = _dyld_get_image_header(0) else { return "" }
        var size: UInt = 0
        guard let pointer = getsectiondata(UnsafeRawPointer(header).assumingMemoryBound(to: mach_header_64.self), "__TEXT", "__text", &size), size > 0 else { return "" }
        let digest = SHA256.hash(data: Data(bytes: UnsafeRawPointer(pointer), count: Int(size)))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func verify(token: String, device: String, key: String, text: String) -> Date? {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4, parts[0] == "v2", parts[1] == "e" else { return nil }
        guard let signature = decodeBase64URL(String(parts[3])),
              let payload = decodeBase64URL(String(parts[2])) else { return nil }
        guard let publicKeyData = Data(base64Encoded: publicKey),
              let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData) else { return nil }
        guard pub.isValidSignature(signature, for: Data("v2.e.\(parts[2])".utf8)) else { return nil }

        struct Claims: Decodable {
            let v: Int
            let i: String
            let d: String
            let k: String
            let e: Int
            let t: String?
        }
        guard let claims = try? JSONDecoder().decode(Claims.self, from: payload) else { return nil }
        guard claims.v == 2, claims.i == appId else { return nil }
        let expiry = Date(timeIntervalSince1970: TimeInterval(claims.e))
        guard expiry.timeIntervalSinceNow > 20 else { return nil }
        guard claims.d == String(sha256Hex(device.lowercased()).prefix(16)) else { return nil }
        guard claims.k == String(sha256Hex(key.uppercased()).prefix(16)) else { return nil }
        guard text.count == 64, claims.t == text else { return nil }
        return expiry
    }

    private static func sha256Hex(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func decodeBase64URL(_ value: String) -> Data? {
        var text = value.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text.append("=") }
        return Data(base64Encoded: text)
    }
}

struct ServerConnectionTest: View {
    @State private var status = "Подключение..."

    struct Manifest: Decodable {
        let status: String
        let version: String
    }

    var body: some View {
        Text(status)
            .font(.caption)
            .foregroundColor(.white)
            .padding(10)
            .background(Color.black.opacity(0.8))
            .cornerRadius(12)
            .task {
                do {
                    let url = URL(string: "https://vintage-files.vintage-lite-keys.workers.dev/api/app/manifest")!
                    let (data, _) = try await URLSession.shared.data(from: url)
                    let json = try JSONDecoder().decode(Manifest.self, from: data)

                    status = json.status == "ok"
                        ? "Сервер подключён • \(json.version)"
                        : "Ошибка сервера"
                } catch {
                    status = "Ошибка подключения"
                }
            }
    }
}
// === AUTO SYNC SERVICE ===
final class SyncService {
    static let shared = SyncService()
    private let baseURL = "https://vintage-files.vintage-lite-keys.workers.dev"
    private let hashesKey = "vintagelite.sync.hashes"
    private var isSyncing = false

    struct Manifest: Decodable {
        let files: [RemoteFile]
        let cursor: String
    }
    struct RemoteFile: Decodable {
        let path: String
        let hash: String
        let updated_at: String
        let size: Int
    }

    func startAutoSync(coordinator: PatchDraftCoordinator) {
        Task {
            await syncNow(coordinator: coordinator)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                await syncNow(coordinator: coordinator)
            }
        }
    }

    @MainActor
    func syncNow(coordinator: PatchDraftCoordinator) async {
        if isSyncing { return }
        isSyncing = true
        defer { isSyncing = false }

        do {
            guard let url = URL(string: "\(baseURL)/api/sync/manifest") else { return }
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return }
            let manifest = try JSONDecoder().decode(Manifest.self, from: data)

            var savedHashes = (UserDefaults.standard.dictionary(forKey: hashesKey) as? [String: String]) ?? [:]
            let docs = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let syncDir = docs.appendingPathComponent("SyncedPatches", isDirectory: true)
            try FileManager.default.createDirectory(at: syncDir, withIntermediateDirectories: true)

            let remotePaths = Set(manifest.files.map { $0.path })
            for key in savedHashes.keys where !remotePaths.contains(key) {
                savedHashes.removeValue(forKey: key)
                try? FileManager.default.removeItem(at: syncDir.appendingPathComponent(key))
            }

            for file in manifest.files {
                if savedHashes[file.path] == file.hash { continue }

                var comps = URLComponents(string: "\(baseURL)/api/sync/file")!
                comps.queryItems = [URLQueryItem(name: "path", value: file.path)]
                guard let fileURL = comps.url else { continue }

                let (fileData, fileResp) = try await URLSession.shared.data(from: fileURL)
                guard let fileHTTP = fileResp as? HTTPURLResponse, fileHTTP.statusCode == 200 else { continue }

                let dest = syncDir.appendingPathComponent(file.path)
                try? FileManager.default.removeItem(at: dest)
                try fileData.write(to: dest, options: .atomic)

                savedHashes[file.path] = file.hash
                UserDefaults.standard.set(savedHashes, forKey: hashesKey)

                coordinator.presentImport(dest)
                print("[sync] imported: \(file.path)")
            }
        } catch {
            print("[sync] error: \(error)")
        }
    }
}
