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
