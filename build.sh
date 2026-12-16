#!/bin/bash
set -euo pipefail
app=Payload/VintageLite.app
mkdir -p "$app" dist
plutil -convert binary1 -o "$app/Info.plist" Info.plist
xcrun swift Icon.swift
xcrun --sdk iphoneos swiftc -parse-as-library -swift-version 5 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" -target arm64-apple-ios16.0 -O -module-name VintageWinter Sources/*.swift -o "$app/VintageLite"
python3 Tests/test.py
zip -q -r dist/VintageLite-2.3.6-unsigned.ipa Payload
cd dist
unzip -tq *.ipa
shasum -a 256 *.ipa > VintageLite-2.3.6-unsigned.ipa.sha256
