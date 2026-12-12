#!/bin/bash
# Patch the user's clone only. Never edit the packaged Omarchy shell.
set -euo pipefail
cd "$(dirname "$0")"
id="${USER:-$(id -un)}.tray"
dir="$HOME/.config/omarchy/plugins/$id"
file="$dir/Tray.qml"
stock=/usr/share/omarchy/shell/plugins/bar/widgets/Tray.qml
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

apply_toggle() {
    patch -s -f -F0 -r "$tmp/rejects" -o "$tmp/Tray.qml" "$1" < tray-toggle.patch
}

if [[ ! -e "$dir" ]]; then
    # Check compatibility before replacing the stock widget with a clone.
    apply_toggle "$stock"
    rm "$tmp/Tray.qml"
    omarchy plugin clone omarchy.tray
fi
if [[ ! -f "$file" || -L "$file" ]] ||
   ! jq -e '.omarchy.clonedFrom == "omarchy.tray"' "$dir/manifest.json" >/dev/null; then
    echo "Expected an Omarchy tray clone at $dir" >&2
    exit 1
fi
if patch --dry-run -s -f -F0 -R "$file" < tray-toggle.patch >/dev/null; then
    echo "Switchyard click toggle already installed."
    exit 0
fi
apply_toggle "$file"
install -Dm600 "$file" "$HOME/.config/switchyard/Tray-before-toggle.qml"
install -m644 "$tmp/Tray.qml" "$file"
omarchy restart shell
