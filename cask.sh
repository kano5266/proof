#!/bin/sh
# cask.sh <tag> [folder]: the Homebrew cask for a published release, Casks/proof.rb, written into the tap's clone
# (kano5266/homebrew-tap, shared by Proof, proof-term and Capsule Papers) or printed. Its checksum is the published Proof.dmg's; PROOF_ASSETS=<folder> reads Proof.dmg
# from that folder instead.
set -e
TAG="${1:?usage: ./cask.sh <tag> [tap folder]}"; V="${TAG#v}"; TAP="$2"
REPO=kano5266/proof
if [ -n "$PROOF_ASSETS" ]; then D="$PROOF_ASSETS"; URL="file://$D/Proof.dmg"
else D=$(mktemp -d); gh release download "$TAG" -R "$REPO" -p Proof.dmg -D "$D"
  URL="https://github.com/$REPO/releases/download/v#{version}/Proof.dmg"; fi
SUM=$(shasum -a 256 "$D/Proof.dmg" | awk '{print $1}')
CASK=$(cat <<RUBY
cask "proof" do
  version "$V"
  sha256 "$SUM"

  url "$URL"
  name "Proof"
  desc "PDF reader for LaTeX, with SyncTeX both ways"
  homepage "https://github.com/$REPO"

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :sequoia

  app "Proof.app"

  zap trash: [
    "~/Library/Application Support/io.github.kano5266.proof",
    "~/Library/Caches/io.github.kano5266.proof",
    "~/Library/Preferences/io.github.kano5266.proof.plist",
  ]
end
RUBY
)
if [ -n "$TAP" ]; then mkdir -p "$TAP/Casks"; printf '%s\n' "$CASK" > "$TAP/Casks/proof.rb"; echo "wrote $TAP/Casks/proof.rb"
else printf '%s\n' "$CASK"; fi
