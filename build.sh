#!/bin/sh
# Proof's build: the app from this folder's sources with swiftc (the Command Line Tools), no Xcode project.
#   ./build.sh            .build/Proof.app, signed ad hoc (yours to run on this Mac)
#   ./build.sh install    the same, copied into /Applications
#   ./build.sh release    signed with a Developer ID and the hardened runtime, notarized and stapled, zipped as
#                         .build/Proof.zip (the name the README and the Homebrew cask download); its SHA-256 printed for
#                         the cask. The Developer ID is this Mac's "Developer ID Application" certificate unless PROOF_SIGN
#                         names one; the notary profile is "proof" unless PROOF_NOTARY_PROFILE names another, stored once
#                         with `xcrun notarytool store-credentials proof`. PROOF_SKIP_NOTARY=1 stops after the signing (a
#                         try of it; that zip is not for anyone else, Gatekeeper refuses it)
# The languages need xcstringstool and the icon actool (both the full Xcode's); without them Proof is built in English
# alone and with the system's plain icon, and a release refuses to be built. SyncTeX is read by TeX
# Live's own parser, built in from Sources/SyncTeX, so no TeX command is needed to run Proof.
set -e
cd "$(dirname "$0")"
command -v swiftc >/dev/null || { echo "swiftc is missing: xcode-select --install" >&2; exit 1; }
VERSION=$(cat VERSION); BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)
APP=.build/Proof.app; ID=io.github.kano5266.proof; OPT=-O
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/en.lproj"
# SyncTeX's parser, TeX Live's own C (Sources/SyncTeX, its origin and licence in its README), compiled beside the Swift
SYNCTEX=$(mktemp -d)
for c in Sources/SyncTeX/synctex_parser.c Sources/SyncTeX/synctex_parser_utils.c; do
  clang -c -O2 -w -arch arm64 -mmacosx-version-min=26.0 -ISources/SyncTeX -o "$SYNCTEX/$(basename "$c" .c).o" "$c"
done
swiftc $OPT -parse-as-library -target arm64-apple-macosx26.0 -o "$APP/Contents/MacOS/Proof" Sources/Proof/*.swift Sources/Frame/*.swift \
  -import-objc-header Sources/SyncTeX/bridge.h "$SYNCTEX"/*.o -lz
rm -rf "$SYNCTEX"
# the icon, an Icon Composer document compiled into the bundle's asset catalogue, so macOS shows it at its own size
if xcrun --find actool >/dev/null 2>&1; then
  xcrun actool "$PWD/Resources/Proof.icon" --compile "$PWD/$APP/Contents/Resources" --platform macosx --minimum-deployment-target 26.0 \
    --app-icon Proof --output-partial-info-plist "$(mktemp -d)/icon.plist" >/dev/null
else
  [ "$1" = release ] && { echo "actool is missing (the full Xcode's): a release needs Proof's icon" >&2; exit 1; }
  echo "actool is missing (the full Xcode's): Proof is built with the system's plain icon" >&2
fi
cat docs/keys.md docs/editors.md > "$APP/Contents/Resources/README.md"   # Help › Proof Help
if xcrun --find xcstringstool >/dev/null 2>&1; then
  xcrun xcstringstool compile Resources/Localizable.xcstrings --output-directory "$APP/Contents/Resources"
else
  echo "xcstringstool is missing (the full Xcode's): Proof is built in English alone" >&2
fi
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Proof</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>ja</string><string>zh-Hans</string></array>
  <key>CFBundleDisplayName</key><string>Proof</string>
  <key>CFBundleIdentifier</key><string>$ID</string>
  <key>CFBundleExecutable</key><string>Proof</string>
  <key>CFBundleIconFile</key><string>Proof</string>
  <key>CFBundleIconName</key><string>Proof</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleDocumentTypes</key><array><dict>
    <key>CFBundleTypeName</key><string>PDF</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>com.adobe.pdf</string></array>
  </dict></array>
</dict></plist>
PLIST
if [ "$1" = release ]; then
  SIGN=${PROOF_SIGN:-$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ {print $2; exit}')}
  PROFILE=${PROOF_NOTARY_PROFILE:-proof}
  [ -n "$SIGN" ] || { echo "release needs a Developer ID Application certificate in the keychain, or PROOF_SIGN" >&2; exit 1; }
  codesign --force --options runtime --timestamp --sign "$SIGN" "$APP"
  codesign --verify --strict --deep "$APP"
  ZIP=.build/Proof.zip; rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
  [ "$PROOF_SKIP_NOTARY" = 1 ] && { echo "signed $APP with $SIGN, zipped $ZIP: not notarized, not for release"; exit 0; }
  # notarized: the submission must come back Accepted (notarytool's --wait ends well whatever Apple says), else its log
  NOTE=$(xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait 2>&1) || { echo "$NOTE" >&2; exit 1; }
  echo "$NOTE"
  if ! echo "$NOTE" | grep -q "status: Accepted"; then
    SUB=$(echo "$NOTE" | awk '$1 == "id:" {print $2; exit}')
    [ -n "$SUB" ] && xcrun notarytool log "$SUB" --keychain-profile "$PROFILE" >&2
    echo "notarization was not accepted" >&2; exit 1
  fi
  xcrun stapler staple "$APP"; xcrun stapler validate "$APP"
  spctl --assess --type execute --verbose "$APP"   # Gatekeeper's own word on it, as a download will meet it
  rm -f "$ZIP"; ditto -c -k --keepParent "$APP" "$ZIP"
  echo "built and notarized $ZIP, Proof $VERSION ($BUILD)"
  echo "sha256 $(shasum -a 256 "$ZIP" | awk '{print $1}')"
  exit 0
fi
codesign --force --sign - "$APP"
[ "$1" = install ] && { rm -rf /Applications/Proof.app; cp -R "$APP" /Applications/Proof.app; echo "installed /Applications/Proof.app"; exit 0; }
echo "built $APP"
