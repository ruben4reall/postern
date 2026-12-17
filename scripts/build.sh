#!/bin/zsh
# Builds Postern for development, signed with the team's Apple Development certificate, and installs it in
# ~/Applications. Runs at background priority so it never slows down the machine.
set -euo pipefail
cd "$(dirname "$0")/.."
# This copy takes the place of the Postern in use: its bundle, its agent, its settings. Where one is installed or
# running, only --replace goes on; scripts/build-dev.sh builds Postern Dev beside it instead.
if [[ "${1:-}" != "--replace" ]] && { pgrep -x Postern >/dev/null || [[ -d /Applications/Postern.app ]]; }; then
  echo "Postern is installed or running on this Mac, and this build would stop it and take its place." >&2
  echo "Try changes with scripts/build-dev.sh (Postern Dev, beside it), or run scripts/build.sh --replace." >&2
  exit 1
fi
xcodegen generate --quiet
taskpolicy -b xcodebuild -project Postern.xcodeproj -scheme Postern -configuration Debug \
  -derivedDataPath build -allowProvisioningUpdates -quiet build
app="build/Build/Products/Debug/Postern.app"
pkill -x Postern 2>/dev/null || true
mkdir -p ~/Applications
rm -rf ~/Applications/Postern.app
ditto "$app" ~/Applications/Postern.app
echo "Installed ~/Applications/Postern.app"
~/Applications/Postern.app/Contents/MacOS/Postern --register-agent
