#!/bin/zsh
# Build, bundle and sign Eva with only the Command Line Tools (no Xcode).
#
#   scripts/build-without-xcode.sh [build-number]
#
# Output: $EVA_BUILD_DIR (default ../eva-build)/app/eva.app, signed with hardened runtime
# (Developer ID when available, otherwise ad hoc).
# Mirrors the Xcode Release target: same Swift settings, bundle ids, Info.plist
# keys, entitlements and XPC helper layout. Compiles against the current SDK;
# view state uses EvaState (see eva/EvaState.swift) because SwiftUI macro
# plugins ship only with Xcode. Deployment target: macOS 26.0.
set -euo pipefail

repo="${0:A:h:h}"
build_number="${1:-8}"
marketing_version="1.0"
work="${EVA_BUILD_DIR:-${repo:h}/eva-build}"   # outside the repo by default
ks_src="$work/KeyboardShortcuts/Sources/KeyboardShortcuts"
ks_rev="1aef85578fdd4f9eaeeb8d53b7b4fc31bf08fe27"   # KeyboardShortcuts 2.4.0, as pinned in Package.resolved
sdk="${EVA_SDK:-$(xcrun --show-sdk-path --sdk macosx)}"
identity="${EVA_SIGN_IDENTITY:-Developer ID Application: Saurabh Suman (D82V4DU6T5)}"
# Without that Developer ID in the keychain, sign ad hoc so anyone can build and run it locally.
if [[ "$identity" != "-" ]] && ! security find-identity -v -p codesigning 2>/dev/null | grep -qF "$identity"; then
  echo "Signing identity not found; signing ad hoc (set EVA_SIGN_IDENTITY to use your own)." >&2
  identity="-"
fi
timestamp=(--timestamp); [[ "$identity" == "-" ]] && timestamp=()
obj="$work/obj"; app="$work/app/eva.app"
rm -rf "$obj" "$work/app"; mkdir -p "$obj/ks" "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/XPCServices"

[[ -d "$sdk" ]] || { echo "SDK not found: $sdk" >&2; exit 1; }
if [[ ! -d "$ks_src" ]]; then
  git clone -q https://github.com/sindresorhus/KeyboardShortcuts "$work/KeyboardShortcuts"
fi
[[ "$(git -C "$work/KeyboardShortcuts" rev-parse HEAD)" == "$ks_rev" ]] || git -C "$work/KeyboardShortcuts" checkout -q "$ks_rev"

swift_common=(-sdk "$sdk" -swift-version 5 -O -whole-module-optimization
  -enable-upcoming-feature MemberImportVisibility
  -enable-upcoming-feature NonisolatedNonsendingByDefault
  -enable-upcoming-feature InferIsolatedConformances
  -enable-upcoming-feature InferSendableFromCaptures
  -enable-upcoming-feature DisableOutwardActorInference
  -enable-upcoming-feature GlobalActorIsolatedTypesUsability)

echo "== KeyboardShortcuts (static library)"
ks_bundle="KeyboardShortcuts_KeyboardShortcuts.bundle"
cat > "$obj/ks/resource_bundle_accessor.swift" <<SWIFT
import Foundation
extension Foundation.Bundle {
    /// Equivalent of SwiftPM's generated accessor: the resource bundle sits in
    /// the app's Resources directory.
    static let module: Bundle = {
        let url = Bundle.main.resourceURL!.appendingPathComponent("$ks_bundle")
        return Bundle(url: url) ?? Bundle.main
    }()
}
SWIFT
# The package's #Preview and @State need Xcode's macro plugins: adapt a copy.
mkdir -p "$obj/ks/src"
/usr/bin/python3 -I - "$ks_src" "$obj/ks/src" <<'PY'
import pathlib, re, sys
src, dst = map(pathlib.Path, sys.argv[1:])
for f in src.glob("*.swift"):
    text = f.read_text()
    out, i = [], 0
    while (m := re.search(r"^#Preview\b", text[i:], re.M)):
        start = i + m.start()
        out.append(text[i:start])
        j = text.index("{", start); depth = 0
        for k in range(j, len(text)):
            depth += {"{": 1, "}": -1}.get(text[k], 0)
            if depth == 0:
                i = k + 1
                break
    out.append(text[i:])
    # Same @State macro issue as Eva's own views (see eva/EvaState.swift).
    (dst / f.name).write_text("".join(out).replace("@State ", "@_KeyboardShortcutsState "))
(dst / "_KeyboardShortcutsState.swift").write_text(
    "import SwiftUI\ntypealias _KeyboardShortcutsState = SwiftUI.State\n")
PY
xcrun swiftc -sdk "$sdk" -swift-version 5 -O -whole-module-optimization \
  -target arm64-apple-macos26.0 -parse-as-library -module-name KeyboardShortcuts \
  -emit-library -static -emit-module -emit-module-path "$obj/ks/KeyboardShortcuts.swiftmodule" \
  -o "$obj/ks/libKeyboardShortcuts.a" "$obj/ks/src"/*.swift "$obj/ks/resource_bundle_accessor.swift"
mkdir -p "$app/Contents/Resources/$ks_bundle/Contents/Resources"
cp -R "$ks_src/Localization/"*.lproj "$app/Contents/Resources/$ks_bundle/Contents/Resources/"
plutil -create xml1 "$app/Contents/Resources/$ks_bundle/Contents/Info.plist"
plutil -insert CFBundleIdentifier -string "com.sindresorhus.KeyboardShortcuts.resources" "$app/Contents/Resources/$ks_bundle/Contents/Info.plist"
plutil -insert CFBundlePackageType -string BNDL "$app/Contents/Resources/$ks_bundle/Contents/Info.plist"
plutil -insert CFBundleDevelopmentRegion -string en "$app/Contents/Resources/$ks_bundle/Contents/Info.plist"

echo "== eva"
xcrun swiftc "${swift_common[@]}" -target arm64-apple-macos26.0 -parse-as-library \
  -default-isolation MainActor -module-name eva \
  -I "$obj/ks" -L "$obj/ks" -lKeyboardShortcuts \
  -o "$app/Contents/MacOS/eva" "$repo"/eva/*.swift "$repo/EvaHelperProtocol.swift"

echo "== EvaHelper.xpc"
xpc="$app/Contents/XPCServices/EvaHelper.xpc"
mkdir -p "$xpc/Contents/MacOS"
xcrun swiftc "${swift_common[@]}" -target arm64-apple-macos26.1 -module-name EvaHelper \
  -o "$xpc/Contents/MacOS/EvaHelper" "$repo"/EvaHelper/*.swift "$repo/EvaHelperProtocol.swift"
hp="$xpc/Contents/Info.plist"
cp "$repo/EvaHelper/Info.plist" "$hp"
plutil -insert CFBundleIdentifier -string "ai.kolam.eva.helper.EvaHelper" "$hp"
plutil -insert CFBundleExecutable -string EvaHelper "$hp"
plutil -insert CFBundleName -string EvaHelper "$hp"
plutil -insert CFBundleDisplayName -string EvaHelper "$hp"
plutil -insert CFBundlePackageType -string XPC! "$hp"
plutil -insert CFBundleInfoDictionaryVersion -string 6.0 "$hp"
plutil -insert CFBundleShortVersionString -string "$marketing_version" "$hp"
plutil -insert CFBundleVersion -string "$build_number" "$hp"
plutil -insert LSMinimumSystemVersion -string 26.1 "$hp"
plutil -insert CFBundleSupportedPlatforms -json '["MacOSX"]' "$hp"

echo "== Info.plist and icon"
ip="$app/Contents/Info.plist"
cp "$repo/eva/Info.plist" "$ip"
plutil -insert CFBundleIdentifier -string ai.kolam.eva "$ip"
plutil -insert CFBundleExecutable -string eva "$ip"
plutil -insert CFBundleName -string eva "$ip"
plutil -insert CFBundlePackageType -string APPL "$ip"
plutil -insert CFBundleInfoDictionaryVersion -string 6.0 "$ip"
plutil -insert CFBundleDevelopmentRegion -string en "$ip"
plutil -insert CFBundleShortVersionString -string "$marketing_version" "$ip"
plutil -insert CFBundleVersion -string "$build_number" "$ip"
plutil -insert LSMinimumSystemVersion -string 26.0 "$ip"
plutil -insert LSApplicationCategoryType -string public.app-category.productivity "$ip"
plutil -insert NSPrincipalClass -string NSApplication "$ip"
plutil -insert NSHighResolutionCapable -bool true "$ip"
plutil -insert NSHumanReadableCopyright -string "" "$ip"
plutil -insert CFBundleSupportedPlatforms -json '["MacOSX"]' "$ip"
printf 'APPL????' > "$app/Contents/PkgInfo"
iconset="$obj/AppIcon.iconset"; mkdir -p "$iconset"
cp "$repo"/eva/Assets.xcassets/AppIcon.appiconset/icon_*.png "$iconset/"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"
mkdir -p "$app/Contents/Resources/Fonts"
cp "$repo"/eva/Fonts/*.ttf "$app/Contents/Resources/Fonts/"

echo "== sign (innermost first, hardened runtime, secure timestamp)"
codesign --force --options runtime "${timestamp[@]}" \
  --entitlements "$repo/EvaHelper/EvaHelper.entitlements" --sign "$identity" "$xpc"
codesign --force --options runtime "${timestamp[@]}" \
  --entitlements "$repo/eva/eva.entitlements" --sign "$identity" "$app"
codesign --verify --strict --deep --verbose=1 "$app"
echo "== entitlements"
codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -p - || true
echo "Built $app (version $marketing_version, build $build_number)"
