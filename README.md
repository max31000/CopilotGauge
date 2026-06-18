# CopilotGauge

[![CI](https://github.com/max31000/CopilotGauge/actions/workflows/ci.yml/badge.svg)](https://github.com/max31000/CopilotGauge/actions/workflows/ci.yml)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)

A small macOS menu bar app that shows your remaining GitHub Copilot premium
quota as a ring gauge — green when you're fine, yellow as it gets low, red
when you're nearly out. Click the icon for the exact numbers, reset date,
and per-category breakdown (chat / completions / premium interactions).

> _Screenshot: a small ring icon in the menu bar (green/yellow/red arc, or
> "∞"), with a popover showing percent remaining, reset date, and
> per-category quota when clicked._

## Requirements

- macOS 14+
- A GitHub account with Copilot access (individual, business, or enterprise)
- Xcode Command Line Tools (`xcode-select --install`) — no full Xcode needed

## Install

### Download a release

Grab the latest `CopilotGauge-<version>.zip` from the
[Releases](https://github.com/max31000/CopilotGauge/releases) page, unzip it,
and move `CopilotGauge.app` to `/Applications`.

Releases are **ad-hoc signed, not notarized by Apple**, so the first launch is
blocked by Gatekeeper. Open it once via **right-click → Open → Open**, or clear
the download quarantine flag:

```sh
xattr -dr com.apple.quarantine /Applications/CopilotGauge.app
```

See [docs/DISTRIBUTION.md](docs/DISTRIBUTION.md) for why, and the path to a fully
notarized build.

### Build from source

```sh
make app       # builds CopilotGauge.app in this directory
make install   # copies it to /Applications
```

Then launch `CopilotGauge` from `/Applications` (or `open CopilotGauge.app`
during development). It runs as a menu bar item only — no Dock icon, no
window until you click the gauge.

## First run / authorization

On first launch you'll see a small window with two ways to connect your
GitHub account:

- **Sign in with GitHub** — starts the standard OAuth device flow. You'll
  get a one-time code and a link to github.com; enter the code there and
  approve access (`read:user` scope only).
- **Use token from VS Code / JetBrains** — if you already use GitHub
  Copilot in an IDE, CopilotGauge can reuse that token from
  `~/.config/github-copilot/apps.json`. It validates the token with one
  live API call before storing it.

Either way, the token is stored only in your macOS Keychain (service
"CopilotGauge") and is used solely to call
`https://api.github.com/copilot_internal/user`. Sign out from the popover
to remove it.

## Using it

- The menu bar icon is a ring showing percent of premium-interaction quota
  remaining: **green** ≥ 50%, **yellow** 20–50%, **red** < 20%. An "∞"
  means your plan has no quota limit. A small orange "!" badge means the
  data is more than 15 minutes old (last refresh failed).
- Click the icon for details: percent and counts remaining, overage info
  (if any), reset date, and per-category quota.
- The popover also has optional toggles:
  - **Launch at login** — registers the app as a login item.
  - **Notify when quota is low** — sends one local notification per quota
    period the first time you drop below 10%.
  - **Show Copilot mark in icon** — draws the Copilot glyph in the ring center.
  - **Publish quota to Time** — mirrors your quota into your Time (Mattermost)
    custom status (see below).
- **Copy diagnostics** copies a redacted log (state, timestamps, HTTP
  status codes — never your token) for troubleshooting.
- Data refreshes every 5 minutes, on wake from sleep, and whenever you open
  the popover.

### Publish quota to Time

Mirrors the live quota into your [Time](https://dodobrands.time-messenger.ru)
custom status, e.g. `37% used`, updating only when the percentage actually
changes. Your existing status emoji is preserved (a default is used only if you
have no custom status set).

1. Enable **Publish quota to Time** in the popover.
2. Get your session token: open Time in a browser → DevTools (F12) →
   Application → Cookies → `dodobrands.time-messenger.ru` → copy the
   `MMAUTHTOKEN` value → paste it into the token field → **Connect**. A
   connection chip shows the result: green `● @username` once verified, or
   red `● Session expired` with a reason if the token didn't work.
3. Optionally edit the **status template**. Variables: `{used_percentage}`,
   `{remaining_percentage}` (integers) — saved as you type, with a live
   preview of the rendered text. Edits republish a couple seconds after you
   stop typing.
4. The "Time status" section shows when the status was last published
   (`Published "37% used" · 5 min ago`). Use **Publish now** to push
   immediately, bypassing the change-only check. **Change token…** lets you
   replace the session token; **Forget token** removes it and stops
   publishing.

The token is stored in the Keychain and only the rendered status text leaves
your machine (sent only to the Time server). Session tokens expire roughly
monthly; the connection chip is re-checked about once an hour, and turns red
with "Session expired — paste a fresh MMAUTHTOKEN" when that happens.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Popover shows "GitHub rejected the stored token" / icon shows "!" with a re-authorize banner | Token expired or was revoked (HTTP 401/403) | Click "Sign in again" in the popover |
| "Copilot usage endpoint returned 404" | Account has no Copilot seat, or GitHub changed the endpoint | Check your Copilot subscription; see [docs/API.md §4](docs/API.md) for fallback data sources |
| Icon stuck on gray "!" | No data yet, or every fetch has failed (see "Copy diagnostics") | Check network; the app retries with backoff (1→2→4→8→16 min) and recovers automatically |
| Menu bar icon missing entirely | App crashed at launch, or didn't start | Open Console.app, filter for "CopilotGauge", look for crash logs |
| "Launch at login" toggle shows an error | macOS rejected the registration (e.g. app not running from `/Applications`) | Run `make install` and launch from `/Applications`, then retry the toggle |
| Connection chip shows "Session expired" under Time status | The `MMAUTHTOKEN` session token expired (SSO sessions last ~30 days) | Click "Change token…", re-copy `MMAUTHTOKEN` from the browser, and Connect again |
| Time status not updating | Integration off, no token, plan is unlimited, or the percent hasn't changed (updates are change-only) | Check the toggle/token; "Copy diagnostics" logs each publish and failure |

## Development

- `make test` — runs the test suite (Swift Testing, see
  [PLAN.md](PLAN.md) for why this needs a wrapper script on
  CLT-only setups)
- `make run` — runs via `swift run` (debug build)
- `COPILOTGAUGE_FIXTURE=/path/to/fixture.json` — env var that makes the app
  load usage data from a local JSON file instead of the network; useful for
  exercising gauge states. See `Tests/CopilotGaugeTests/Fixtures/` for
  examples.
- See [docs/API.md](docs/API.md) for the verified `copilot_internal/user`
  API contract, and [PLAN.md](PLAN.md) for the full implementation plan and
  decision log.
- The app icon is rendered from source by `tools/RenderIcon.swift` (reusing the
  same Copilot glyph as the menu bar mark); regenerate it with
  `swiftc tools/RenderIcon.swift Sources/CopilotGauge/SVGPath.swift -o /tmp/rendericon && /tmp/rendericon assets/AppIcon-1024.png`,
  then rebuild the `.icns` with `sips`/`iconutil` (see `assets/`).

## Releasing

CI (`.github/workflows/ci.yml`) builds and tests every push and PR. To cut a
release, push a tag:

```sh
git tag v0.2.0
git push origin v0.2.0
```

`.github/workflows/release.yml` then builds the app, zips it, and publishes a
GitHub Release with the zip attached and install instructions in the notes. See
[docs/DISTRIBUTION.md](docs/DISTRIBUTION.md) for signing/notarization details.

## License

[GPL-3.0](LICENSE) © Maxim Vodopianov
