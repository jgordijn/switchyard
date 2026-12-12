#!/bin/bash
set -eu
cd "$(dirname "$0")"
# Exercise actual GIO dispatch without opening a window.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp config.json "$tmp/"
export SWITCHYARD_HOME="$tmp"
export XDG_DATA_HOME="$tmp" PATH="$tmp:$PATH"
mkdir "$tmp/applications"
printf '[Desktop Entry]\nType=Application\nName=Test\nExec=%s/capture %%U\n' "$tmp" > "$tmp/applications/hyphae-tableau.desktop"
printf '#!/bin/sh\nprintf "%%s\\n" "$1" > "$XDG_DATA_HOME/app"\n' > "$tmp/capture"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "$XDG_DATA_HOME/browser"\n' > "$tmp/omarchy-launch-browser"
chmod +x "$tmp/capture" "$tmp/omarchy-launch-browser"
actual=$(./switchyard --test \
  https://tableau.hyphae.nl/TAB/72 \
  'https://tableau.hyphae.nl/MYC/212?view=detail#comment' \
  https://tableau.hyphae.nl.evil.example/TAB/72 \
  https://tableau.hyphae.nl@evil.example/TAB/72 \
  https://tableau.hyphae.nl/auth/123 \
  https://tableau.hyphae.nl/api/123 \
  https://tableau.hyphae.nl/TAB/72/file.pdf \
  https://example.org)
diff -u <(printf '%s\n' hyphae-tableau.desktop hyphae-tableau.desktop; printf 'omarchy-launch-browser\n%.0s' {1..6}) - <<<"$actual"

card='https://tableau.hyphae.nl/TAB/72?x=1&y=2#comment'
./switchyard "$card" https://example.org
for i in {1..100}; do [[ -s "$tmp/app" ]] && break; sleep 0.01; done
[[ $(cat "$tmp/app") == "$card" ]]
[[ $(cat "$tmp/browser") == https://example.org ]]
./switchyard --test https://example.net >/dev/null
python - <<'PY'
import switchyard_data as data
entries = data.history()
assert len(entries)==2
assert entries[0]['name']=='Omarchy' and entries[0]['rule'] is None
assert entries[1]['rule']=='Tableau-kaarten'
assert entries[1]['url'].endswith('?x=1&y=2#comment')
PY

# Exercise the editor with the same temporary Tableau desktop entry.
if [[ ${1:-} == --ui ]]; then
    timeout 30 python test_ui.py
fi

# Test a fresh install and upgrade without touching the live desktop.
(
    unset SWITCHYARD_HOME XDG_DATA_HOME
    export HOME="$tmp/home"
    entry="$HOME/.local/share/applications/omarchy-browser.desktop"
    config="$HOME/.config/switchyard"
    mkdir -p "$(dirname "$entry")"
    printf '[Desktop Entry]\nType=Application\nName=Browser\nExec=omarchy-launch-browser %%U\n' > "$entry"
    cp "$entry" "$tmp/original"
    ln -s /usr/bin/true "$tmp/systemctl"
    ./install.sh
    grep -Fxq "Exec=$HOME/.local/bin/switchyard %U" "$entry"
    cmp config.json "$config/config.json"
    printf '{"rules": [], "logHistory": false}\n' > "$tmp/custom"
    cp "$tmp/custom" "$config/config.json"
    ./install.sh
    cmp "$tmp/original" "$config/omarchy-browser.desktop.bak"
    cmp "$tmp/custom" "$config/config.json"
    [[ $("$HOME/.local/bin/switchyard" --test "$card") == omarchy-launch-browser ]]
)
