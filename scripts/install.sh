#!/bin/sh
# Installs the latest Switchyard release into ~/Applications.
# Usage: curl -fsSL https://raw.githubusercontent.com/jgordijn/switchyard/main/scripts/install.sh | sh
set -eu

dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT

curl -fsSL https://github.com/jgordijn/switchyard/releases/latest/download/Switchyard.app.zip -o "$dir/Switchyard.app.zip"
ditto -x -k "$dir/Switchyard.app.zip" "$dir"

pkill -x Switchyard || true
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Switchyard.app"
mv "$dir/Switchyard.app" "$HOME/Applications/"
# The app is only ad-hoc signed; clear quarantine in case the zip picked it up.
xattr -dr com.apple.quarantine "$HOME/Applications/Switchyard.app" 2>/dev/null || true
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$HOME/Applications/Switchyard.app"
open "$HOME/Applications/Switchyard.app"
