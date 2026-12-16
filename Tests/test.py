from pathlib import Path
import sys, plistlib
a=Path("Sources")
app=Path("Payload/VintageLite.app")
assert {p.name for p in app.iterdir()}=={"VintageLite","Info.plist","Icon60@2x.png","Icon60@3x.png"}
info=plistlib.loads((app/"Info.plist").read_bytes())
assert info["LicenseServerURL"]=="https://vintage-lite-license.vintage-lite-keys.workers.dev"
assert info["CFBundleVersion"]=="36"
print("PASS production URL, version, app resource allowlist")
# Run the exact Foundation-only installer on the macOS runner, isolated from app data.
if len(sys.argv) == 1 and sys.platform == 'darwin':
    import subprocess, tempfile
    impl = (a / 'Installer.swift').read_text()
    core = impl[impl.index('private struct WinterManifest'):impl.index('/// Host this panel')]
    core = core.replace('let root = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,\n                              appropriateFor: nil, create: true)', 'let root = URL(fileURLWithPath: CommandLine.arguments[1])')
    assert 'applicationSupportDirectory' not in core
    with tempfile.TemporaryDirectory() as temp:
        source = Path(temp) / 'Store.swift'
        source.write_text('import Foundation\nimport CryptoKit\n' + core + r'''
@main struct TestInstall {
    static func main() async throws {
        let store = WinterResourceStore()
        let names = ["VintageSky.jpg", "VintageLogo.jpg", "button-tap.m4a"]
        func make(_ b: UInt8) -> (WinterManifest, [String:Data]) {
            let bytes = Data([b, 4, 7])
            let hash = SHA256.hash(data: bytes).map { String(format:"%02x",$0) }.joined()
            return (WinterManifest(version:hash, files:names.map { WinterManifest.Entry(name:$0,size:3,sha256:hash) }),
                    Dictionary(uniqueKeysWithValues:names.map { ($0,bytes) }))
        }
        let (old, files) = make(1)
        let (new, updated) = make(2)
        var damaged = updated
        damaged[names[2]] = Data([2,4,8])
        do { try await store.install(new,payloads:damaged); fatalError() }
        catch WinterResourceError.damagedResource {}
        let first = try await store.hasInstalled(new)
        precondition(!first)
        try await store.install(old,payloads:files)
        for partial in [damaged, [names[0]:updated[names[0]]!]] {
            do { try await store.install(new,payloads:partial); fatalError() }
            catch WinterResourceError.damagedResource {}
            let kept = try await store.hasInstalled(old)
            precondition(kept)
        }
        try await store.install(new,payloads:updated)
        let valid = try await WinterResourceStore().hasInstalled(new)
        precondition(valid)
        print("PASS Swift clean install, corruption, interruption, rollback, Retry and reopen")
    }
}
''')
        binary = Path(temp) / 'test'
        subprocess.run(['swiftc','-parse-as-library',str(source),'-o',str(binary)],check=True)
        subprocess.run([str(binary),temp],check=True)
