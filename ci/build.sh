#!/bin/bash
set -euo pipefail
python3 ci/catalog.py
sips -z 1024 1024 upstream/docs/elfhub_icon_512.png --out build/Assets.xcassets/AppIcon.appiconset/Icon.png
font=https://raw.githubusercontent.com/notofonts/noto-cjk/f8d157532fbfaeda587e826d4cd5b21a49186f7c/Sans
curl -fsSL --retry 4 "$font/OTF/SimplifiedChinese/NotoSansCJKsc-Regular.otf" -o build/ElfData/CJK.otf
curl -fsSL --retry 4 "$font/LICENSE" -o build/ElfData/Licenses/Noto
test "$(stat -f %z build/ElfData/CJK.otf)" -gt 10000000
xcodegen generate
for sdk in iphoneos iphonesimulator; do
  config=Release
  if [ "$sdk" = iphonesimulator ]; then config=Debug; fi
  xcodebuild -project ElfHub.xcodeproj -scheme ElfHub -sdk "$sdk" -configuration "$config" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CURRENT_PROJECT_VERSION="$((200+${GITHUB_RUN_NUMBER:-0}))" \
    CODE_SIGNING_ALLOWED=NO -derivedDataPath "$PWD/build/dd" build > "build/$sdk.log" 2>&1 || {
      grep -E 'error:|undefined|Undefined|Undefined symbols|referenced from|warning:' "build/$sdk.log" | tail -85 || true
      tail -18 "build/$sdk.log"
      exit 1
    }
  app="build/dd/Build/Products/$config-$sdk/ElfHub.app"
  test -x "$app/ElfHub"
  plutil -p "$app/Info.plist"
  test "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = io.github.elfhub
  test -s "$app/ElfData/Catalog.json"
  test ! -d "$app/Resources"
  swift -e 'import Foundation; let app = Bundle(path: CommandLine.arguments[1]); print("Foundation:",app?.bundleIdentifier ?? "missing"); precondition(app?.bundleIdentifier == "io.github.elfhub")' "$PWD/$app"
  if [ "$sdk" = iphoneos ]; then
    mkdir -p dist/Payload
    ditto "$app" dist/Payload/ElfHub.app
    xcrun vtool -show-build "$app/ElfHub"
    (cd dist && zip -qry ElfHub-Duo-Unsigned.ipa Payload && shasum -a 256 *.ipa > SHA256SUMS)
  fi
done
