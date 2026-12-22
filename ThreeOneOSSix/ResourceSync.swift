import Foundation
import CryptoKit
#if canImport(UIKit)
import UIKit
import ImageIO
import AVFoundation
import SwiftUI
#endif

struct ResourceManifest: Decodable {
    struct Asset: Decodable {
        let name, sha, kind: String
        let size: Int
    }
    struct Envelope: Decodable { let payload, signature: String }
    let schema, revision: Int
    let app, version: String
    let assets: [Asset]
    static let pinnedKey = "oSyBwwVeLysF+CWR0VdoZbB/GPvgNqnuev9y7oeqxjM="
    static func verify(_ data: Data, publicKey: Data) throws -> Self {
        let decoder = JSONDecoder()
        let envelope = try decoder.decode(Envelope.self, from: data)
        let payload = Data(envelope.payload.utf8)
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: publicKey)
        guard let signature = Data(base64Encoded: envelope.signature),
              key.isValidSignature(signature, for: payload) else { throw SyncError.invalid }
        let m = try decoder.decode(Self.self, from: payload)
        guard m.schema == 1, m.app == "VintageLite.resources", m.revision > 0,
              !m.version.isEmpty, m.version.count <= 100, m.assets.count <= 40 else { throw SyncError.invalid }
        var names = Set<String>(), total = 0
        for a in m.assets {
            guard (1...33554432).contains(a.size), names.insert(a.name.lowercased()).inserted,
                  a.sha.range(of: #"\A[a-f0-9]{64}\z"#, options: .regularExpression) != nil,
                  a.name.range(of: #"\A[A-Za-z0-9][A-Za-z0-9._-]{0,94}\.(json|png|jpe?g|m4a|mp3|wav)\z"#, options: .regularExpression) != nil,
                  !a.name.contains("..") else { throw SyncError.invalid }
            let ext = (a.name as NSString).pathExtension
            let kind = ext == "json" ? (a.name.hasSuffix(".strings.json") ? "locale" : "json") :
                (["png","jpg","jpeg"].contains(ext) ? "image" : "sound")
            guard kind == a.kind, ext != "json" || a.size <= 524288 else { throw SyncError.invalid }
            total += a.size
        }
        guard total <= 67108864 else { throw SyncError.invalid }
        return m
    }
}
enum SyncError: Error { case invalid, network, stale }

struct UIResources {
    var revision = 0
    var config: [String:String] = [:]
    var translations: [String:[String:String]] = [:]
    var files: [String:URL] = [:]
    func file(_ field: String, defaults: [String]) -> URL? {
        if let name = config[field] { return files[name] }
        return defaults.compactMap { files[$0] }.first
    }
    mutating func accept(_ asset: ResourceManifest.Asset, data: Data, url: URL) throws {
        guard data.count == asset.size,
              SHA256.hash(data: data).map({String(format:"%02x",$0)}).joined() == asset.sha else { throw SyncError.invalid }
        switch asset.kind {
        case "locale":
            let dictionary = try JSONDecoder().decode([String:String].self, from: data)
            guard !dictionary.values.contains(where: { $0.contains("%") }) else { throw SyncError.invalid }
            translations[String(asset.name.dropLast(".strings.json".count))] = dictionary
        case "json":
            guard try JSONSerialization.jsonObject(with: data) is [String:Any] else { throw SyncError.invalid }
            if asset.name == "ui.json" {
                config = try JSONDecoder().decode([String:String].self, from: data)
            }
        #if canImport(UIKit)
        case "sound":
            guard try AVAudioPlayer(data: data).duration > 0 else { throw SyncError.invalid }
        case "image":
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString:Any],
                  let width = props[kCGImagePropertyPixelWidth] as? Int,
                  let height = props[kCGImagePropertyPixelHeight] as? Int,
                  (1...8192).contains(width), (1...8192).contains(height), width * height <= 16000000,
                  CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately:true] as CFDictionary) != nil,
                  CGImageSourceGetStatus(source) == .statusComplete else { throw SyncError.invalid }
        #endif
        default: throw SyncError.invalid
        }
        files[asset.name] = url
    }
    func validateLinks(_ m: ResourceManifest) throws {
        for (key,kind) in ["logo":"image","banner":"image","tap":"sound","success":"sound","restored":"sound"] {
            if let name = config[key], !m.assets.contains(where: { $0.name == name && $0.kind == kind }) {
                throw SyncError.invalid
            }
        }
    }
}

// The only mutable file is a small atomic index. A failed download never changes it.
actor ResourceStore {
    private struct Index: Codable {
        let current: UUID
        let previous: UUID?
        let highest: Int
    }
    private let root: URL
    private let publicKey: Data
    private var indexURL: URL { root.appendingPathComponent("active.json") }
    private var index: Index? {
        guard let data = try? Data(contentsOf: indexURL) else { return nil }
        return try? JSONDecoder().decode(Index.self, from: data)
    }
    private var good: UUID?
    private var busy = false
    init(root: URL, publicKey: Data) {
        self.root = root
        self.publicKey = publicKey
    }
    private func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    func restore() -> UIResources {
        guard let saved = index else { return UIResources() }
        for id in [saved.current,saved.previous].compactMap({ $0 }) {
            do {
                let dir = folder(id)
                let m = try ResourceManifest.verify(Data(contentsOf: dir.appendingPathComponent("manifest")), publicKey: publicKey)
                var result = UIResources(revision:m.revision)
                for asset in m.assets {
                    let url = dir.appendingPathComponent(asset.name)
                    try result.accept(asset, data: Data(contentsOf: url), url: url)
                }
                try result.validateLinks(m)
                good = id
                return result
            } catch { continue }
        }
        return UIResources()
    }
    func check(_ data: Data, installed: Int) throws -> ResourceManifest? {
        let m = try ResourceManifest.verify(data, publicKey: publicKey)
        guard m.revision >= (index?.highest ?? 0), m.revision > installed else { return nil }
        return m
    }
    func install(_ data: Data, fetch: (ResourceManifest.Asset,Int,Int) async throws -> Data) async throws -> UIResources {
        guard !busy else { throw SyncError.stale }
        busy = true
        defer { busy = false }
        let m = try ResourceManifest.verify(data, publicKey: publicKey)
        let old = index
        guard m.revision >= (old?.highest ?? 0),
              old == nil || good != old?.current || m.revision > (old?.highest ?? 0) else { throw SyncError.stale }
        let id = UUID(), fm = FileManager.default
        let dir = folder(id)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var committed = false
        defer { if !committed { try? fm.removeItem(at: dir) } }
        let total = m.assets.reduce(0) { $0 + $1.size }
        var result = UIResources(revision: m.revision), received = 0
        for asset in m.assets {
            try Task.checkCancellation()
            let bytes = try await fetch(asset, received, total)
            let url = dir.appendingPathComponent(asset.name)
            try result.accept(asset, data: bytes, url: url)
            try bytes.write(to: url, options: .atomic)
            received += asset.size
        }
        try result.validateLinks(m)
        try data.write(to: dir.appendingPathComponent("manifest"), options:.atomic)
        try Task.checkCancellation()
        let next = Index(current:id, previous:good, highest:m.revision)
        try JSONEncoder().encode(next).write(to:indexURL,options:.atomic)
        committed = true
        good = id
        for url in (try? fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)) ?? [] {
            if let candidate = UUID(uuidString:url.lastPathComponent), candidate != id, candidate != next.previous {
                try? fm.removeItem(at:url)
            }
        }
        return result
    }
}

#if canImport(UIKit)
final class ResourceCache {
    static let shared = ResourceCache()
    private let lock = NSLock()
    private var snapshot = UIResources()
    var value: UIResources {
        get { lock.lock(); defer { lock.unlock() }; return snapshot }
        set { lock.lock(); snapshot = newValue; lock.unlock() }
    }
    static func image(_ field: String, fallback: String) -> Image {
        if let url = shared.value.file(field, defaults: ["png","jpg","jpeg"].map({fallback+"."+$0})),
           let image = UIImage(contentsOfFile:url.path) { return Image(uiImage:image) }
        return Image(fallback)
    }
}

private final class ResourceTransport: NSObject, URLSessionTaskDelegate {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 180
        config.timeoutIntervalForRequest = 20
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        return URLSession(configuration:config,delegate:ResourceTransport(),delegateQueue:nil)
    }()
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }

    static func load(_ path: String, maxSize: Int, progress: @escaping (Int) async -> Void = { _ in }) async throws -> Data {
        let base = URL(string:"https://vintage-files.vintage-lite-keys.workers.dev/api/app/")!
        let url = base.appendingPathComponent(path)
        let (stream,response) = try await session.bytes(from:url)
        guard let http = response as? HTTPURLResponse, http.url == url else { throw SyncError.network }
        if http.statusCode == 204 && path == "manifest" { return Data() }
        guard http.statusCode == 200, response.expectedContentLength <= Int64(maxSize) else { throw SyncError.network }
        var data = Data()
        data.reserveCapacity(maxSize)
        for try await byte in stream {
            guard data.count < maxSize else { throw SyncError.invalid }
            data.append(byte)
            if data.count % 65536 == 0 {
                try Task.checkCancellation()
                await progress(data.count)
            }
        }
        await progress(data.count)
        return data
    }
}

@MainActor
final class ResourceUpdater: ObservableObject {
    @Published var revision = 0
    @Published var prompt = false
    @Published var progress: Double?
    @Published var failed = false
    private var pending: Data?
    private var checking = false
    private var hydrated = false
    private let store = ResourceStore(
        root: FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("VintageLite-UI",isDirectory:true),
        publicKey:Data(base64Encoded:ResourceManifest.pinnedKey)!)
    func check() async {
        guard !checking, progress == nil, !prompt else { return }
        checking = true
        defer { checking = false }
        if !hydrated {
            let local = await store.restore()
            ResourceCache.shared.value = local
            revision = local.revision
            hydrated = true
        }
        do {
            let data = try await ResourceTransport.load("manifest",maxSize:262144)
            guard !data.isEmpty, try await store.check(data,installed:revision) != nil else { return }
            try Task.checkCancellation()
            pending = data
            prompt = true
        } catch { /* Offline starts keep the verified local snapshot. */ }
    }
    func install() async {
        guard let data = pending, progress == nil else { return }
        progress = 0
        defer { progress = nil }
        do {
            let local = try await store.install(data) { asset, done, total in
                try await ResourceTransport.load("file/"+asset.sha,maxSize:asset.size) { n in
                    await MainActor.run { self.progress = Double(done+n) / Double(total) }
                }
            }
            ResourceCache.shared.value = local
            revision = local.revision
            pending = nil
        } catch { failed = true }
    }
}

struct ResourceUpdateView: View {
    @ObservedObject var updater: ResourceUpdater
    var body: some View {
        ZStack {
            if let progress = updater.progress {
                Color.black.opacity(0.45).ignoresSafeArea()
                VStack(spacing:14) {
                    Text("Обновление файлов").font(.headline)
                    ProgressView(value:progress)
                    Text(progress,format:.percent).monospacedDigit()
                }
                .padding(24).frame(maxWidth:310).background(.regularMaterial,in:RoundedRectangle(cornerRadius:22))
            }
        }
        .task { await updater.check() }
        .alert("Доступно обновление файлов", isPresented:$updater.prompt) {
            Button("Обновить") { Task { await updater.install() } }
            Button("Позже",role:.cancel) {}
        }
        .alert("Не удалось обновить файлы", isPresented:$updater.failed) {
            Button("Повторить") { Task { await updater.check() } }
            Button("Закрыть",role:.cancel) {}
        } message: { Text("Предыдущая версия сохранена.") }
    }
}
#endif
