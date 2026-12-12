#!/bin/bash
set -eu
cd "$(dirname "$0")"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$PWD/target}"
export CARGO_HOME="${CARGO_HOME:-$HOME/.cargo}"
export RUSTUP_HOME="${RUSTUP_HOME:-$HOME/.rustup}"
cargo build --release --locked --bins
cargo test --locked --release
router="$CARGO_TARGET_DIR/release/switchyard"
unset HYPRLAND_INSTANCE_SIGNATURE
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
actual=$("$router" --test \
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
"$router" "$card" https://example.org
for i in {1..100}; do [[ -s "$tmp/app" ]] && break; sleep 0.01; done
[[ $(cat "$tmp/app") == "$card" ]]
[[ $(cat "$tmp/browser") == https://example.org ]]
"$router" --test https://example.net >/dev/null
jq -es --arg card "$card" 'length == 2 and
  .[1].name == "Omarchy" and .[1].rule == null and
  .[0].rule == "Tableau-kaarten" and .[0].url == $card' "$tmp/history.jsonl" >/dev/null
echo "App: $(cat "$tmp/app")"
echo "Browser: $(cat "$tmp/browser")"
echo "History: 2 entries, --test added none"

# Simulate Hyprland with a known parent, then fall back to the focused window.
cat > "$tmp/hyprctl" <<'EOF'
#!/bin/sh
case "$2" in
  clients) printf '[{"pid":%s,"class":"hyphae-tableau"}]' "$CALLER" ;;
  activewindow) echo '{"class":"Focused"}' ;;
esac
EOF
chmod +x "$tmp/hyprctl"
HYPRLAND_INSTANCE_SIGNATURE=test CALLER=$$ "$router" https://example.net
tail -1 "$tmp/history.jsonl" | jq -e '.openerSource=="process" and .openerName=="Test"' >/dev/null
HYPRLAND_INSTANCE_SIGNATURE=test CALLER=0 "$router" https://example.net
tail -1 "$tmp/history.jsonl" | jq -e '.openerSource=="focus" and .opener=="Focused"' >/dev/null

# Exercise the editor with the same temporary Tableau desktop entry.
if [[ ${1:-} == --ui ]]; then
    TEST_ROUTER="$router" cargo test --locked --release --bin switchyard-tray -- --ignored --test-threads=1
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
