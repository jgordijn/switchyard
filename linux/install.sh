#!/bin/bash
# Keep Omarchy's own browser selection and replace only its per-user dispatcher.
set -euo pipefail
if (( $# > 1 )) || [[ -n ${1:-} && $1 != --tray-toggle ]]; then
    echo "Usage: $0 [--tray-toggle]" >&2
    exit 2
fi
cd "$(dirname "$0")"
bin="$HOME/.local/bin"
config="$HOME/.config/switchyard"
apps="$HOME/.local/share/applications"
entry="$apps/omarchy-browser.desktop"
backup="$config/omarchy-browser.desktop.bak"
unit="$HOME/.config/systemd/user/switchyard-tray.service"

for tool in omarchy-launch-browser systemctl desktop-file-validate update-desktop-database; do
    command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done
/usr/bin/python - <<'PY'
import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Dbusmenu", "0.4")
from gi.repository import Gtk, GioUnix, Dbusmenu
import switchyard_data
PY

install -d "$bin" "$config"
if grep -Fxq 'Exec=omarchy-launch-browser %U' "$entry"; then
    cp -p "$entry" "$backup"
elif ! grep -Fxq "Exec=$bin/switchyard %U" "$entry" || [[ ! -f $backup ]]; then
    echo "Expected the standard Omarchy browser launcher at $entry. Leaving it unchanged." >&2
    exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
awk -v cmd="$bin/switchyard" '/^Exec=/ {print "Exec=" cmd " %U"; next} {print}' "$entry" > "$tmp/omarchy-browser.desktop"
desktop-file-validate "$tmp/omarchy-browser.desktop"
if [[ ! -e $config/config.json ]]; then
    install -m600 config.json "$config/config.json"
fi
install -m644 switchyard_*.py "$bin/"
install -m755 switchyard switchyard-tray "$bin/"
install -Dm644 switchyard.svg "$HOME/.local/share/icons/hicolor/scalable/apps/switchyard.svg"
install -Dm644 switchyard-tray.service "$unit"
systemctl --user daemon-reload
systemctl --user enable switchyard-tray.service
systemctl --user restart switchyard-tray.service
install -m644 "$tmp/omarchy-browser.desktop" "$entry"
update-desktop-database "$apps"
echo "Switchyard installed. Open the tray drawer to find its branching arrows."
if [[ ${1:-} == --tray-toggle ]]; then
    ./install-tray-toggle.sh
fi
