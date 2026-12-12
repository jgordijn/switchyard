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

prepare_widget() {
    local change
    cp "$1" "$tmp/Tray.qml"
    for change in tray-toggle.patch tray-tooltip.diff; do
        if patch --dry-run -s -f -F0 -R "$tmp/Tray.qml" < "$change" >/dev/null; then
            continue
        fi
        patch -s -f -F0 -r "$tmp/rejects" "$tmp/Tray.qml" < "$change"
    done
}

if [[ ! -e "$dir" ]]; then
    # Check compatibility before replacing the stock widget with a clone.
    prepare_widget "$stock"
    omarchy plugin clone omarchy.tray
fi
if [[ ! -f "$file" || -L "$file" ]] ||
   ! jq -e '.omarchy.clonedFrom == "omarchy.tray"' "$dir/manifest.json" >/dev/null; then
    echo "Expected an Omarchy tray clone at $dir" >&2
    exit 1
fi
prepare_widget "$file"
if cmp -s "$file" "$tmp/Tray.qml"; then
    echo "Switchyard tray changes already installed."
    exit 0
fi
install -Dm600 "$file" "$HOME/.config/switchyard/Tray-before-toggle.qml"
install -m644 "$tmp/Tray.qml" "$file"
omarchy restart shell
