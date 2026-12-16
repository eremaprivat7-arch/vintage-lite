import CryptoKit
import Foundation
import SwiftUI

private struct WinterManifest: Codable, Equatable {
    struct Entry: Codable, Equatable {
        let name: String
        let size: Int
        let sha256: String
    }

    let version: String
    let files: [Entry]

    func validate() throws {
        let names = files.map(\.name)
        guard names.count == 2, Set(names) == Set(["palette.json", "copy.json"]),
              Self.isDigest(version),
              files.allSatisfy({ (1...65536).contains($0.size) && Self.isDigest($0.sha256) }) else {
            throw WinterResourceError.invalidManifest
        }
    }

    private static func isDigest(_ string: String) -> Bool {
        string.utf8.count == 64 && string.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}

private enum WinterResourceError: LocalizedError {
    case invalidManifest, damagedResource

    var errorDescription: String? {
        switch self {
        case .invalidManifest: return "The resource manifest is invalid."
        case .damagedResource: return "A downloaded resource failed verification."
        }
    }
}

private actor WinterResourceStore {
    private let fm = FileManager.default

    private func root() throws -> URL {
        let root = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                              appropriateFor: nil, create: true)
            .appendingPathComponent("VintageLite/WinterResources", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func validate(_ staging: URL, manifest: WinterManifest) throws {
        for entry in manifest.files {
            let data = try Data(contentsOf: staging.appendingPathComponent(entry.name))
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard data.count == entry.size, digest == entry.sha256 else {
                throw WinterResourceError.damagedResource
            }
        }
    }

    func hasInstalled(_ manifest: WinterManifest) throws -> Bool {
        let root = try root()
        let pointer = root.appendingPathComponent("installed.json")
        guard let data = try? Data(contentsOf: pointer),
              let version = try? JSONDecoder().decode(String.self, from: data),
              version == manifest.version else { return false }
        do {
            try validate(root.appendingPathComponent(version, isDirectory: true), manifest: manifest)
            return true
        } catch { return false }
    }

    func install(_ manifest: WinterManifest, payloads: [String: Data]) throws {
        try manifest.validate()
        let root = try root()
        let stage = root.appendingPathComponent(".staging-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: stage) }
        for entry in manifest.files {
            guard let data = payloads[entry.name] else { throw WinterResourceError.damagedResource }
            try data.write(to: stage.appendingPathComponent(entry.name))
        }
        try validate(stage, manifest: manifest)
        let destination = root.appendingPathComponent(manifest.version, isDirectory: true)
        if fm.fileExists(atPath: destination.path) {
            // A retry may see a previously staged copy of this same version.
            if (try? validate(destination, manifest: manifest)) == nil {
                _ = try fm.replaceItemAt(destination, withItemAt: stage)
            }
        } else {
            try fm.moveItem(at: stage, to: destination)
        }
        let pointer = root.appendingPathComponent("installed.json")
        try JSONEncoder().encode(manifest.version).write(to: pointer, options: .atomic)
    }
}

/// Host this panel with the app's existing activation action and signed transport.
@MainActor
struct WinterResourceInstaller: View {
    let hasVerifiedLicense: Bool
    let loadSavedKey: (() async throws -> String?)?
    let activate: (String) async throws -> Void
    let request: (String, [String: String]) async throws -> Data
    let onContinue: () -> Void
    @State private var key = ""
    @State private var manifest: WinterManifest?
    @State private var stage = Stage.notInstalled
    @State private var progress = 0.0
    @State private var error: String?
    @State private var store = WinterResourceStore()

    init(hasVerifiedLicense: Bool, loadSavedKey: (() async throws -> String?)? = nil,
         activate: @escaping (String) async throws -> Void,
         request: @escaping (String, [String: String]) async throws -> Data,
         onContinue: @escaping () -> Void) {
        self.hasVerifiedLicense = hasVerifiedLicense
        self.loadSavedKey = loadSavedKey
        self.activate = activate
        self.request = request
        self.onContinue = onContinue
    }

    private enum Stage: Equatable {
        case notInstalled, checking, offered, downloading, installing, ready
    }

    var body: some View {
        VintageCard {
            VStack(alignment: .leading, spacing: 16) {
                Label("Winter Resources", systemImage: "snowflake")
                    .font(.headline)
                switch stage {
                case .notInstalled:
                    Text("Not Installed").foregroundStyle(.secondary)
                    SecureField("Enter License Key", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button(error == nil ? "Activate" : "Retry") {
                        Task { await verify(useExistingLicense: hasVerifiedLicense && key.isEmpty) }
                    }
                    .disabled(!hasVerifiedLicense && key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                case .checking:
                    ProgressView("Checking License…")
                case .offered:
                    Button(error == nil ? "Download Files" : "Retry") { Task { await download() } }
                case .downloading:
                    ProgressView("Downloading…", value: progress)
                case .installing:
                    ProgressView("Installing…")
                case .ready:
                    Text("Ready")
                    Button("Continue", action: onContinue)
                }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(VintageButton())
        }
        .task {
            guard stage == .notInstalled else { return }
            if hasVerifiedLicense {
                await verify(useExistingLicense: true)
            } else if let loadSavedKey {
                do {
                    if let saved = try await loadSavedKey(), stage == .notInstalled, key.isEmpty {
                        key = saved
                        await verify()
                    }
                } catch {
                    self.error = "The saved key could not be opened. Enter it again."
                }
            }
        }
    }

    private func verify(useExistingLicense: Bool = false) async {
        guard stage == .notInstalled else { return }
        stage = .checking
        error = nil
        do {
            if !useExistingLicense { try await activate(key) }
            let received = try await fetchManifest()
            manifest = received
            key = ""
            stage = try await store.hasInstalled(received) ? .ready : .offered
        } catch {
            stage = .notInstalled
            self.error = safeMessage(for: error)
        }
    }

    private func fetchManifest() async throws -> WinterManifest {
        let data = try await request("manifest", [:])
        let received = try JSONDecoder().decode(WinterManifest.self, from: data)
        try received.validate()
        return received
    }

    private func safeMessage(for error: Error) -> String {
        if let validation = error as? WinterResourceError {
            return validation.errorDescription ?? "Verification failed."
        }
        if let network = error as? URLError {
            return network.code == .notConnectedToInternet || network.code == .networkConnectionLost
                ? "Connection lost. Reconnect and retry."
                : "The server is unreachable. Try again."
        }
        if let denial = error as? PrivateContentError {
            switch denial.code {
            case "invalid", "expired", "license_denied", "license_expired", "unauthorized":
                return "The server did not approve this license."
            case "device_key_changed", "device_denied":
                return "The license could not be verified for this device."
            default:
                break
            }
        }
        return "The operation could not be completed. Try again."
    }

    private func download() async {
        guard stage == .offered, manifest != nil else { return }
        stage = .downloading
        error = nil
        progress = 0
        do {
            let current = try await fetchManifest()
            manifest = current
            let total = current.files.reduce(0) { $0 + $1.size }
            var received = 0
            var payloads: [String: Data] = [:]
            for entry in current.files {
                try Task.checkCancellation()
                let data = try await request("file", ["name": entry.name, "version": current.version])
                guard data.count == entry.size else { throw WinterResourceError.damagedResource }
                payloads[entry.name] = data
                received += data.count
                progress = Double(received) / Double(total)
            }
            stage = .installing
            try await store.install(current, payloads: payloads)
            stage = .ready
        } catch {
            stage = .offered
            self.error = safeMessage(for: error)
        }
    }
}
