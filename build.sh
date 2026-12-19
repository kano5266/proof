#!/bin/sh
# Proof's build: the app from this folder's sources with swiftc (the Command Line Tools), no Xcode project.
#   ./build.sh            .build/Proof.app, signed ad hoc (yours to run on this Mac)
#   ./build.sh install    the same, copied into /Applications
#   ./build.sh release    signed with a Developer ID and the hardened runtime, notarized and stapled, put in a disk
#                         image beside a link to /Applications as .build/Proof.dmg (the name the README and the Homebrew
#                         cask download), the image signed, notarized and stapled too; its SHA-256 printed for the cask.
#                         The Developer ID is this Mac's "Developer ID Application" certificate unless PROOF_SIGN names
#                         one; the notary profile is "proof" unless PROOF_NOTARY_PROFILE names another, stored once with
#                         `xcrun notarytool store-credentials proof`. PROOF_SKIP_NOTARY=1 makes the image without
#                         notarizing (a try of it; that image is not for anyone else, Gatekeeper refuses it).
#                         Beside the image .build/appcast.xml, the feed Proof's updates read from the latest release,
#                         signed with the Sparkle key in this Mac's login keychain (made once with
#                         .build/sparkle/bin/generate_keys; Sources/Sparkle/public-key is its public half), the release's
#                         notes taken from the file RELEASE_NOTES names
# Proof updates itself with Sparkle (github.com/sparkle-project/Sparkle, MIT), its framework downloaded at the build by
# Sources/Sparkle/sparkle.sh from the release that script names and checked against its published SHA-256.
# The languages need xcstringstool and the icon actool (both the full Xcode's); without them Proof is built in English
# alone and with the system's plain icon, and a release refuses to be built. Proof's core, what it reads from a PDF with
# no window, is the Swift package Sources/ProofCore (`swift test` there runs its tests, with pdflatex); SyncTeX is read by
# TeX Live's own parser, built in there, so no TeX command is needed to run Proof.
set -e
cd "$(dirname "$0")"
command -v swiftc >/dev/null || { echo "swiftc is missing: xcode-select --install" >&2; exit 1; }
VERSION=$(cat VERSION); BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)
APP=.build/Proof.app; ID=io.github.kano5266.proof; OPT=-O
sh Sources/Sparkle/sparkle.sh fetch .build/sparkle
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/en.lproj"
# the core, built once into .build/proof-core with TeX Live's SyncTeX parser (Sources/ProofCore/Sources/SyncTeXParser,
# its origin and licence in its README)
sh Sources/ProofCore/build.sh .build/proof-core
# a PDF handed to PDFKit so that it reads the words apart (Sources/CommonPDF)
sh Sources/CommonPDF/build.sh .build/proof-core
swiftc $OPT -parse-as-library -package-name Proof -target arm64-apple-macosx15.0 -o "$APP/Contents/MacOS/Proof" Sources/Proof/*.swift Sources/Frame/*.swift \
  -I .build/proof-core -I Sources/ProofCore/Sources/SyncTeXParser/include -L .build/proof-core -lProofCore -lCommonPDF -lz \
  -F .build/sparkle -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks
# capsule-agents, the Chat's service, run by the app as its child (Sources/Agents)
swiftc -O -package-name Proof -target arm64-apple-macosx15.0 -o "$APP/Contents/MacOS/capsule-agents" Sources/Agents/*.swift Sources/Frame/AgentsSocket.swift
# the icon, an Icon Composer document compiled into the bundle's asset catalogue, so macOS shows it at its own size
if xcrun --find actool >/dev/null 2>&1; then
  xcrun actool "$PWD/Resources/Proof.icon" --compile "$PWD/$APP/Contents/Resources" --platform macosx --minimum-deployment-target 15.0 \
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
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>$(sh Sources/Sparkle/sparkle.sh plist kano5266/proof)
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
  [ -s Sources/Sparkle/public-key ] || { echo "a release needs Sparkle's public key in Sources/Sparkle/public-key (.build/sparkle/bin/generate_keys -p)" >&2; exit 1; }
  sh Sources/Sparkle/sparkle.sh embed .build/sparkle "$APP" "$SIGN"
  codesign --force --options runtime --timestamp --sign "$SIGN" "$APP/Contents/MacOS/capsule-agents"
  codesign --force --options runtime --timestamp --sign "$SIGN" "$APP"
  codesign --verify --strict --deep "$APP"
  # notarized: a submission must come back Accepted (notarytool's --wait ends well whatever Apple says), else its log
  notarize() {
    NOTE=$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait 2>&1) || { echo "$NOTE" >&2; exit 1; }
    echo "$NOTE"
    if ! echo "$NOTE" | grep -q "status: Accepted"; then
      SUB=$(echo "$NOTE" | awk '$1 == "id:" {print $2; exit}')
      [ -n "$SUB" ] && xcrun notarytool log "$SUB" --keychain-profile "$PROFILE" >&2
      echo "notarization of $1 was not accepted" >&2; exit 1
    fi
  }
  # the app is notarized and stapled before it goes in the image, so that the copy dragged out carries its own ticket
  if [ "$PROOF_SKIP_NOTARY" != 1 ]; then
    ZIP=.build/Proof.zip; rm -f "$ZIP"; ditto -c -k --keepParent "$APP" "$ZIP"
    notarize "$ZIP"; rm -f "$ZIP"
    xcrun stapler staple "$APP"; xcrun stapler validate "$APP"
    spctl --assess --type execute --verbose "$APP"   # Gatekeeper's own word on it, as a download will meet it
  fi
  # made writable and filled, then compressed: an image made from a folder leaves out its .DS_Store, the window's layout
  DMG=.build/Proof.dmg; RW=.build/Proof-rw.dmg; MNT=$(mktemp -d); rm -f "$DMG" "$RW"
  diskutil image create blank --format UDRW --fs APFS --volumeName Proof --size "$(( $(du -sm "$APP" | cut -f1) + 20 ))m" "$RW" >/dev/null
  diskutil image attach --mountOptions nobrowse --mountPoint "$MNT" "$RW" >/dev/null
  ditto "$APP" "$MNT/Proof.app"; ln -s /Applications "$MNT/Applications"
  cp dmg.DS_Store "$MNT/.DS_Store"   # written by dmg-layout.py, in Capsule
  diskutil eject "$MNT" >/dev/null; rmdir "$MNT"
  diskutil image create from --format ULFO "$RW" "$DMG" >/dev/null 2>&1; rm -f "$RW"
  codesign --force --timestamp --sign "$SIGN" "$DMG"
  # the feed signed over the image as it is published, so after its ticket is stapled
  feed() { sh Sources/Sparkle/sparkle.sh appcast .build/sparkle "$APP" "$DMG" kano5266/proof ${RELEASE_NOTES:+"$RELEASE_NOTES"}; }
  [ "$PROOF_SKIP_NOTARY" = 1 ] && { feed; echo "signed $APP and $DMG with $SIGN: not notarized, not for release"; exit 0; }
  notarize "$DMG"
  xcrun stapler staple "$DMG"; xcrun stapler validate "$DMG"
  spctl --assess --type open --context context:primary-signature --verbose "$DMG"
  feed
  echo "built and notarized $DMG, Proof $VERSION ($BUILD)"
  echo "sha256 $(shasum -a 256 "$DMG" | awk '{print $1}')"
  exit 0
fi
sh Sources/Sparkle/sparkle.sh embed .build/sparkle "$APP" -
codesign --force --sign - "$APP"
[ "$1" = install ] && { rm -rf /Applications/Proof.app; cp -R "$APP" /Applications/Proof.app; echo "installed /Applications/Proof.app"; exit 0; }
echo "built $APP"
