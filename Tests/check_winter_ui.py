"""Guard licensing preservation, component registration and resource availability."""
from pathlib import Path
import hashlib
import plistlib
r = Path(__file__).resolve().parents[1]
a = r / 'ThreeOneOSSix'
s = (a / 'App.swift').read_text()
license_source = s[s.index('private final class LicenseTransport'):s.index('enum VintageRelease')]
assert hashlib.sha256(license_source.encode()).hexdigest() == '939a42e15fe566b2a95c0e9dabe48c3531db2000440ee2eabcd5a571ee20d870', 'UI patch changed licensing/transport logic'
project = (r / 'ThreeOneOSSix.xcodeproj/project.pbxproj').read_text()
for name in ['VintageTheme.swift', 'VintageScreens.swift', 'VintageFeedback.swift']:
    assert project.count('/* ' + name + ' in Sources */') == 2, name
    assert project.count('path = ' + name + ';') == 1, name
for asset in ['VintageLogo', 'VintageSky']:
    assert not (a / 'Assets.xcassets' / (asset + '.imageset')).exists()
assert not (a / 'Sounds/button-tap.m4a').exists()
for asset in ['VintageAnime']:
    assert (a / 'Assets.xcassets' / (asset + '.imageset') / 'Contents.json').is_file()
info = plistlib.loads((a / 'Info.plist').read_bytes())
assert info['CFBundleIdentifier'] == 'com.apple.mobile.MobileHouseArrest'
assert info['UIFileSharingEnabled'] is False
screens = (a / 'views/VintageScreens.swift').read_text()
assert '.removeAllCachedResponses()' in screens
assert 'removeItem' not in screens and 'DevicePatchService.apply' not in screens
assert '1F1E6842-F57A-48E0-88B8-BFD7E91D0F85' in screens
assert 'PatchProjectDetailView(store: store, projectID: guest.id)' in screens
for clip in ['patch-on.m4a', 'patch-off.m4a']:
    assert (a / 'Sounds' / clip).stat().st_size > 1000
assert project.count('/* Sounds in Resources */') == 2
assert 'localOnly: true' in screens and 'expirationDate:' in screens
print('PASS unchanged license/HWID/transport, registered components, existing assets and safe Home boundaries')

import sys, zipfile
if len(sys.argv) > 1:
    with zipfile.ZipFile(sys.argv[1]) as ipa:
        names = ipa.namelist()
        assert not any(n.endswith(('/button-tap.m4a','/sky.jpg','/VintageLogo.jpg')) for n in names)
        for clip in ['patch-on.m4a', 'patch-off.m4a']:
            matches = [n for n in names if n.endswith('/Sounds/' + clip)]
            assert len(matches) == 1, clip
            assert ipa.read(matches[0]) == (a / 'Sounds' / clip).read_bytes(), clip
        assert any(n.endswith('/Assets.car') for n in names)
    print('PASS packaged ON/OFF audio matches supplied clips')

# Run the exact Foundation-only installer on the macOS runner, isolated from app data.
if len(sys.argv) == 1 and sys.platform == 'darwin':
    import subprocess, tempfile
    impl = (a / 'views/WinterResourceInstaller.swift').read_text()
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
