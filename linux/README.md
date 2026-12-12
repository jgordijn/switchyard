# Switchyard for Omarchy

Switchyard routes HTTP and HTTPS links opened through Omarchy's desktop handler.
Links inside a browser generally stay in that browser. The included rule sends
Tableau card URLs to the installed Hyphae Tableau desktop app. Other links go
through `omarchy-launch-browser` and follow your usual browser preference.

## Install or update

Run this from the repository root in an Omarchy session with the standard
per-user `omarchy-browser.desktop` launcher and a working user systemd instance.
Run as your own user.
The installer builds both Rust binaries with Cargo. Install the Arch packages
`rust` (1.89 or newer), `base-devel`, `gtk3`, `libdbusmenu-glib`, `libpsl`,
`pcre2` and `desktop-file-utils`. The first build downloads the locked crates.
The installed programs do not need Cargo or Python.

```sh
./linux/install.sh
~/.local/bin/switchyard --test https://tableau.hyphae.nl/TAB/73
```

The installer backs up the launcher in `~/.config/switchyard/`, installs the
router in `~/.local/bin/`, and starts the tray service at each login. Running it
again keeps your rules and history. The icon with branching arrows may be in the
collapsed tray drawer. Pin it there if you want it always visible.

### Toggle the menu and hide its tooltip

Run `./linux/install.sh --tray-toggle` to install Switchyard with this behavior.
For an existing installation, run `./linux/install-tray-toggle.sh` alone.
This optional step requires `patch` and `jq`. It clones Omarchy's tray widget
if needed, applies a Switchyard-only change to the user copy, and restarts the
shell once. Both left and right clicks then toggle the menu. The Switchyard
tooltip appears only while you hover over its icon with the menu closed.
Run the same command to upgrade a previous click-only patch. If the widget
already has both changes, the installer skips the restart.

The clone is local and does not automatically inherit future Omarchy tray
updates. If the patch no longer applies, the installer leaves the widget code
unchanged. To undo just this change, run the following from the repository root:

```sh
patch -R -F0 "$HOME/.config/omarchy/plugins/$USER.tray/Tray.qml" < linux/tray-tooltip.diff
patch -R -F0 "$HOME/.config/omarchy/plugins/$USER.tray/Tray.qml" < linux/tray-toggle.patch
omarchy restart shell
```

## Use the Dutch tray menu

Left-click or right-click the branching arrows to open the same menu.

- **Geschiedenis** shows links, their destinations and the matching rule. Search,
  group by domain or show only unmatched links. **Vanuit** identifies the calling
  app by matching parent processes to Hyprland windows. **≈** indicates a guess
  based on the focused window. **Onbekend** means the source is unknown.
- Double-click a link to create a rule for the exact URL, first path segment,
  host, domain with subdomains, or a custom regular expression. Select a desktop
  app that accepts URLs. The new rule goes first.
- **Regels** lets you edit, reorder, disable or delete rules. The first enabled
  match wins. Double-click to edit. Custom patterns use PCRE2, one per line,
  matched case-insensitively by default. Only use trusted patterns. The default
  rule and generated scopes still work. Check custom Python patterns with
  **Link testen** after upgrading. Python-specific syntax such as inline
  `(?a)` and Unicode case matching can behave differently.
- **Link testen** checks a URL without opening or logging it.

Rules are read from `~/.config/switchyard/config.json` on each invocation.
Linux targets use desktop IDs such as `hyphae-tableau.desktop`. Keep this file
separate from the macOS configuration, which uses bundle IDs.

History is enabled by default. The last 5,000 full URLs, including query strings
and fragments that may contain private tokens, are stored locally in
`~/.config/switchyard/history.jsonl`. Uncheck **Geschiedenis bijhouden** to stop
logging. Use **Wissen** to remove previous entries. To start without logging,
set `"logHistory": false` in the configuration before opening links.

## Tests

```sh
./linux/test.sh
./linux/test.sh --ui
./linux/test-tray-toggle.sh
```

The router tests require `jq`. They use temporary launchers and a simulated systemd command. The UI test
also needs a graphical session and briefly opens GTK windows. The tray test
requires Omarchy's installed tray widget and Qt 6's QML test runner. It uses
a temporary clone and tests the click handlers offscreen.

## Restore Omarchy's launcher

```sh
cp ~/.config/switchyard/omarchy-browser.desktop.bak ~/.local/share/applications/omarchy-browser.desktop
update-desktop-database ~/.local/share/applications
systemctl --user disable --now switchyard-tray.service
```

This leaves your rules, history and installed files in place.
