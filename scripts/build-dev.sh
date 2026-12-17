#!/bin/zsh
# Builds Postern Dev (project-dev.yml) and installs it in ~/Applications, next to the Postern in use, which it never
# touches: its own bundle, Mach services, Keychain group, launch agent and Downloads folder. Background priority.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
xcodegen generate --spec project-dev.yml --quiet
taskpolicy -b xcodebuild -project PosternDev.xcodeproj -scheme Postern -configuration Debug \
  -derivedDataPath build/dev -allowProvisioningUpdates -quiet build
# Xcode writes Sparkle into the package's resolved file; it does not belong there.
git checkout --quiet -- Packages/PosternKit/Package.resolved 2>/dev/null || true
app="build/dev/Build/Products/Debug/Postern Dev.app"
bundle=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Contents/Info.plist")
[[ "$bundle" == "ch.rubencatalao.postern-dev" ]] || { echo "refusing to install: bundle is $bundle" >&2; exit 1; }
# Only the development copy is stopped; the Postern in use keeps running.
pkill -x "Postern Dev" 2>/dev/null || true
mkdir -p ~/Applications
rm -rf ~/Applications/"Postern Dev.app"
ditto "$app" ~/Applications/"Postern Dev.app"
echo "Installed ~/Applications/Postern Dev.app"
~/Applications/"Postern Dev.app"/Contents/MacOS/"Postern Dev" --register-agent
