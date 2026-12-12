# Switchyard

A tiny personal take on [Finicky](https://github.com/johnste/finicky): Switchyard poses as your default
browser and sends every link to the browser (or app) you choose, based on regex rules. It also logs every
link that passes through, so you can see what you actually open and turn that into rules with a double-click.

For Omarchy, see the [Linux installation and usage guide](linux/README.md). The instructions below cover macOS.

## Install on macOS

```sh
make install     # builds, ad-hoc signs, copies to ~/Applications and launches
```

Then open **Settings → Make Default…** and confirm the macOS prompt. Optionally turn on *Open at login*.
The browser that was the default becomes the fallback ("When no rule matches, open in").

On another Mac, install (or update to) the latest release without building:

```sh
curl -fsSL https://raw.githubusercontent.com/jgordijn/switchyard/main/scripts/install.sh | sh
```

Other targets: `make test`, `make run` (runs from `build/` without installing), `make release` (builds
`build/Switchyard.app.zip`), `make clean`.

## Releasing

Push a version tag, e.g. `git tag v0.2.0 && git push origin v0.2.0`. GitHub Actions runs the tests, builds a
universal (Apple Silicon and Intel) app stamped with that version and attaches `Switchyard.app.zip` to a
GitHub Release.

## Using it

- **History** shows every link, grouped by domain or as a flat list, with the app it was clicked in and
  where it went. Tick *Only links no rule matched* to see what still falls through. Double-click a row to
  create a rule: pick how broad it should be (whole domain, host, first path segment, or exact URL), where it
  should go and, optionally, only for links clicked in certain apps.
- **Rules** are checked top to bottom; the first enabled match wins. Drag to reorder, use the checkbox to
  disable. *Test a URL* shows where a link would go.
- The menu bar icon reopens the window.
- Vivaldi workspaces can't be chosen from outside the browser. Route to the right Vivaldi profile here and let
  Vivaldi's own workspace rules pick the workspace.

## Config file

Everything lives in `~/.config/switchyard/` (override with `SWITCHYARD_HOME`):

- `config.json`: the rules. Edit it by hand or from scripts; Switchyard reloads it on change and re-reads it
  for every link, so edits apply immediately. If the file becomes invalid JSON, the window shows an error and
  routing keeps using the last good version.
- `history.jsonl`: one JSON object per opened link, newest last, capped at 5000 entries. Easy to analyse with
  `jq`, e.g. `jq -r .url ~/.config/switchyard/history.jsonl | sort | uniq -c | sort -rn`.

```json
{
  "defaultTarget": { "app": "com.vivaldi.Vivaldi" },
  "logHistory": true,
  "rules": [
    {
      "name": "Work stuff in the work profile",
      "enabled": true,
      "patterns": ["^https?://([^/?#@]+\\.)?atlassian\\.net(:\\d+)?([/?#]|$)", "^https?://github\\.com/RoyalAholdDelhaize([/?#]|$)"],
      "target": { "app": "com.vivaldi.Vivaldi", "profile": "Profile 1" }
    },
    {
      "name": "Everything clicked in Teams",
      "patterns": [],
      "openers": ["com.microsoft.teams2"],
      "target": { "app": "com.microsoft.edgemac" }
    },
    {
      "name": "Zoom links straight into Zoom",
      "patterns": ["^https://([a-z0-9-]+\\.)?zoom\\.us/j/(\\d+)\\??"],
      "rewrite": "zoommtg://zoom.us/join?confno=$2&",
      "target": { "app": "us.zoom.xos" }
    }
  ]
}
```

| Field | Meaning |
| --- | --- |
| `defaultTarget` | Where links go when no rule matches. |
| `rules[].patterns` | Regular expressions, case-insensitive, matched against the full URL. Any match is enough. Empty = every link (requires `openers`). |
| `rules[].openers` | Optional bundle IDs of apps the link must be clicked in. |
| `rules[].rewrite` | Optional replacement for the part of the URL the pattern matched; `$1`, `$2` refer to capture groups. Use it to turn web links into app links (`zoommtg:`, `msteams:`). |
| `rules[].target.app` | Bundle ID of the app to open. Find one with `osascript -e 'id of app "Google Chrome"'`. |
| `rules[].target.profile` | Chromium profile directory (`Default`, `Profile 1`, …). The UI lists profiles by name. Works for Chrome, Edge, Brave, Vivaldi and Chromium. macOS protects Chrome's and Edge's data, so Switchyard can only list their profiles once allowed to access data from other apps; otherwise type the folder name (see `chrome://version` → Profile Path). |
| `enabled`, `name`, `openers`, `rewrite`, `logHistory` | Optional. |

Outlook/Teams Safe Links (`*.safelinks.protection.outlook.com`) are unwrapped for matching and logging, but
the original wrapped link is what gets opened, so Microsoft's link scanning still applies. A rule with a
`rewrite` opens the rewritten real URL.

## How it works

- `Info.plist` declares the `http`/`https` URL schemes, so macOS lets it be the default browser. It runs as a
  menu bar agent (`LSUIElement`), so links open without a launch delay.
- It handles the `GURL` Apple Event itself, which carries the sender's process ID: that's how rules know which
  app a link was clicked in.
- Links go to the target with `NSWorkspace`. For a profile, it launches a new browser instance with
  `--profile-directory`, which hands the link to the already running browser and exits.
- If the target fails to open (app uninstalled, etc.), it falls back to the default, then Safari, and logs the
  error in history.

Code: `Sources/SwitchyardCore` holds the config, matching, pattern suggestions and history (unit tested);
`Sources/Switchyard` is the AppKit/SwiftUI app.
