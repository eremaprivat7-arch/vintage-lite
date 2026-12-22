from pathlib import Path
import plistlib
from hashlib import sha256

root = Path(__file__).resolve().parents[1]
app = root / "ThreeOneOSSix"
plist = plistlib.loads((app / "Info.plist").read_bytes())
assert (plist["CFBundleShortVersionString"], plist["CFBundleVersion"]) == ("3.0.2", "40")
assert plist["RemotePatchCatalogEnabled"] is False
project = (root / "ThreeOneOSSix.xcodeproj/project.pbxproj").read_text(encoding="utf8")
assert project.count("MARKETING_VERSION = 3.0.2;") == 2
assert project.count("CURRENT_PROJECT_VERSION = 40;") == 2
assert project.count("/* ResourceSync.swift in Sources */") == 2
s = (app / "App.swift").read_text(encoding="utf-8-sig")
assert "ServerConnectionTest" not in s and "ResourceUpdateView(updater: resources)" in s
assert "else if license.unlocked" in s and "AccessSeal.verify(token:" in s and "sealUntil > now && expiresAt > now" in s
license_section = s[s.index("private final class LicenseTransport"):s.index("enum VintageRelease")]
assert sha256(license_section.encode()).hexdigest() == "43459d508731542733ee2d79918d8d1e456d173eef206a0ecc1d770133948602"
print("PASS 3.0.2/40, Xcode target, existing license checks")
