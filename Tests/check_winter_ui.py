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
    assert (a / 'Assets.xcassets' / (asset + '.imageset') / 'Contents.json').is_file()
info = plistlib.loads((a / 'Info.plist').read_bytes())
assert info['CFBundleIdentifier'] == 'com.apple.mobile.MobileHouseArrest'
assert info['UIFileSharingEnabled'] is False
screens = (a / 'views/VintageScreens.swift').read_text()
assert '.removeAllCachedResponses()' in screens
assert 'removeItem' not in screens and 'DevicePatchService.apply' not in screens
assert 'File unavailable' in screens and '}.disabled(true)' in screens
assert 'localOnly: true' in screens and 'expirationDate:' in screens
print('PASS unchanged license/HWID/transport, registered components, existing assets and safe Home boundaries')
