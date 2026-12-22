import Foundation

@main struct ResourceSyncTest {
    static func main() async throws {
        let fixture = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory:true)
        func read(_ name: String) throws -> Data { try Data(contentsOf:fixture.appendingPathComponent(name)) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let key = try read("public")
        let store = ResourceStore(root:root,publicKey:key)
        let first = try read("manifest"), latest = try read("restored")
        var forged = try JSONSerialization.jsonObject(with:first) as! [String:Any]
        forged["payload"] = (forged["payload"] as! String) + " "
        do {
            _ = try await store.check(JSONSerialization.data(withJSONObject:forged), installed:0)
            fatalError("unsigned payload accepted")
        } catch SyncError.invalid {}
        let fetch: (ResourceManifest.Asset,Int,Int) async throws -> Data = { asset,_,_ in try read(asset.sha) }
        let a = try await store.install(first,fetch:fetch)
        precondition(a.config["title"] == "Hello" && a.translations["en"]?["common.close"] == "Close window")
        do {
            _ = try await store.install(latest) { asset,done,_ in
                var bytes = try read(asset.sha)
                if done > 0 { bytes[0] ^= 1 }
                return bytes
            }
            fatalError("bad hash accepted")
        } catch SyncError.invalid {}
        let afterFailure = await store.restore()
        precondition(afterFailure.revision == a.revision)
        let b = try await store.install(latest,fetch:fetch)
        precondition(b.revision > a.revision)
        let replay = try await store.check(first, installed:b.revision)
        precondition(replay == nil)
        try Data().write(to:b.files["ui.json"]!)
        let newStore = ResourceStore(root:root,publicKey:key)
        let recovered = await newStore.restore()
        precondition(recovered.revision == a.revision)
        let repaired = try await newStore.install(latest,fetch:fetch)
        precondition(repaired.revision == b.revision)
        print("PASS Worker → CryptoKit, bad signature, damaged file, rollback, replay, restart recovery")
    }
}
