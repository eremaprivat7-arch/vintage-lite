import CryptoKit
import Foundation
import SwiftUI
import UIKit

enum WinterAssets {
    static func file(_ name: String) -> URL? {
        guard ["VintageLogo.jpg","VintageSky.jpg","button-tap.m4a"].contains(name),
              let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let dir = base.appendingPathComponent("VintageLite/WinterResources")
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("installed.json")),
              let id = try? JSONDecoder().decode(String.self, from: data),
              id.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil else { return nil }
        return dir.appendingPathComponent(id).appendingPathComponent(name)
    }
    static func image(_ name: String) -> UIImage? {
        file(name).flatMap { UIImage(contentsOfFile: $0.path) }
    }
}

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
        guard names.count == 3, Set(names) == Set(["VintageSky.jpg","VintageLogo.jpg","button-tap.m4a"]),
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
    let activate: (String) async throws -> Void
    let request: (String, [String: String], WinterProgress?) async throws -> (Data, Bool)
    let onContinue: () -> Void
    @State private var key = ""
    @State private var manifest: WinterManifest?
    @State private var stage = Stage.notInstalled
    @State private var progress: Double?
    @State private var error: String?
    @State private var store = WinterResourceStore()

    init(hasVerifiedLicense: Bool, activate: @escaping (String) async throws -> Void,
         request: @escaping (String, [String: String], WinterProgress?) async throws -> (Data, Bool),
         onContinue: @escaping () -> Void) {
        self.hasVerifiedLicense = hasVerifiedLicense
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
                    Text("Not Installed").foregroundStyle(.secondary)
                    Button(error == nil ? "Download Files" : "Retry") { Task { await download() } }
                case .downloading:
                    if let progress { ProgressView("Downloading…", value: progress) }
                    else { ProgressView("Downloading…") }
                case .installing:
                    ProgressView("Installing…")
                case .ready:
                    if let sky = WinterAssets.image("VintageSky.jpg") {
                        Image(uiImage: sky).resizable().scaledToFill().frame(height: 116).clipped().cornerRadius(16)
                    }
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
            if hasVerifiedLicense, stage == .notInstalled {
                await verify(useExistingLicense: true)
            }
        }
    }

    private func verify(useExistingLicense: Bool = false) async {
        guard stage == .notInstalled else { return }
        stage = .checking
        error = nil
        do {
            if !useExistingLicense { try await activate(key); key = "" }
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
        let (data, _) = try await request("manifest", [:], nil)
        let received = try JSONDecoder().decode(WinterManifest.self, from: data)
        try received.validate()
        return received
    }

    private func safeMessage(for error: Error) -> String {
        if let reason = error as? ActivationError { return reason.message }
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
        return (error as? PrivateContentError)?.errorDescription ?? "The operation could not be completed. Try again."
    }

    private func download() async {
        guard stage == .offered, manifest != nil else { return }
        stage = .downloading
        error = nil
        progress = nil
        do {
            let current = try await fetchManifest()
            manifest = current
            let total = current.files.reduce(0) { $0 + $1.size }
            var received = 0
            var payloads: [String: Data] = [:]
            for entry in current.files {
                try Task.checkCancellation()
                let offset = received
                let (data, known) = try await request("file", ["name": entry.name, "version": current.version], { bytes in
                    self.progress = bytes.map { Double(offset + min($0, entry.size)) / Double(total) }
                })
                guard data.count == entry.size else { throw WinterResourceError.damagedResource }
                payloads[entry.name] = data
                received += data.count
                progress = known ? Double(received) / Double(total) : nil
            }
            try Task.checkCancellation()
            stage = .installing
            try await store.install(current, payloads: payloads)
            stage = .ready
        } catch {
            stage = .offered
            self.error = safeMessage(for: error)
        }
    }
}
