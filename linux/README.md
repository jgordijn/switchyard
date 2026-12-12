# Switchyard for Omarchy

Switchyard routes HTTP and HTTPS links opened through Omarchy's desktop handler.
Links inside a browser generally stay in that browser. The included rule sends
Tableau card URLs to the installed Hyphae Tableau desktop app. Other links go
through `omarchy-launch-browser` and follow your usual browser preference.

## Install or update

Run this from the repository root in an Omarchy session with the standard
per-user `omarchy-browser.desktop` launcher and a working user systemd instance.
The Arch packages used are `python`, `python-gobject`, `gtk3`, `libayatana-appindicator`,
`libpsl` and `desktop-file-utils`. Run as your own user.

```sh
./linux/install.sh
~/.local/bin/switchyard --test https://tableau.hyphae.nl/TAB/73
```

The installer backs up the launcher in `~/.config/switchyard/`, installs the
router in `~/.local/bin/`, and starts the tray service at each login. Running it
again keeps your rules and history. The icon with branching arrows may be in the
collapsed tray drawer. Pin it there if you want it always visible.

## Use the Dutch tray menu

- **Geschiedenis** shows links, their destinations and the matching rule. Search,
  group by domain or show only unmatched links. **Vanuit** identifies the calling
  app by matching parent processes to Hyprland windows. **≈** indicates a guess
  based on the focused window. **Onbekend** means the source is unknown.
- Double-click a link to create a rule for the exact URL, first path segment,
  host, domain with subdomains, or a custom regular expression. Select a desktop
  app that accepts URLs. The new rule goes first.
- **Regels** lets you edit, reorder, disable or delete rules. The first enabled
  match wins. Double-click to edit. Custom patterns use Python regular expressions,
  one per line, matched case-insensitively by default. Only use trusted patterns.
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
```

The tests use temporary launchers and a simulated systemd command. The UI test
also needs a graphical session and briefly opens GTK windows.

## Restore Omarchy's launcher

```sh
cp ~/.config/switchyard/omarchy-browser.desktop.bak ~/.local/share/applications/omarchy-browser.desktop
update-desktop-database ~/.local/share/applications
systemctl --user disable --now switchyard-tray.service
```

This leaves your rules, history and installed files in place.
