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
guest = r / 'ThreeOneOSFive/Patches/FPSBoost/RESET GUEST.3105'
assert guest.is_file()
package = guest.read_bytes()
header = plistlib.loads(package[len(b'3105PATCH\x00'):])
assert header['packageID'].upper() == '1F1E6842-F57A-48E0-88B8-BFD7E91D0F85'
assert header['packageID'].upper() in screens
content = (a / 'ContentView.swift').read_text()
detail = (a / 'views/PatchProjectsView.swift').read_text()
catalog = (a / 'views/PrivateContentView.swift').read_text()
assert 'homePresentation: true' in content
assert '!VintageGuestPackage.matches($0)' in catalog
assert 'Button("RESTORE") { setPatchEnabled(false) }' in detail
assert 'Button("INJECT", role: .destructive) { setPatchEnabled(true) }' in detail
assert 'VintageHomeView(resetGuestCard: AnyView(homeGuestCard))' in detail
assert 'localOnly: true' in screens and 'expirationDate:' in screens
print('PASS unchanged license/HWID/transport, registered components, existing assets and safe Home boundaries')
