# CopilotGauge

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

## Build & install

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
- The popover also has two optional toggles:
  - **Launch at login** — registers the app as a login item.
  - **Notify when quota is low** — sends one local notification per quota
    period the first time you drop below 10%.
- **Copy diagnostics** copies a redacted log (state, timestamps, HTTP
  status codes — never your token) for troubleshooting.
- Data refreshes every 5 minutes, on wake from sleep, and whenever you open
  the popover.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Popover shows "GitHub rejected the stored token" / icon shows "!" with a re-authorize banner | Token expired or was revoked (HTTP 401/403) | Click "Sign in again" in the popover |
| "Copilot usage endpoint returned 404" | Account has no Copilot seat, or GitHub changed the endpoint | Check your Copilot subscription; see [docs/API.md §4](docs/API.md) for fallback data sources |
| Icon stuck on gray "!" | No data yet, or every fetch has failed (see "Copy diagnostics") | Check network; the app retries with backoff (1→2→4→8→16 min) and recovers automatically |
| Menu bar icon missing entirely | App crashed at launch, or didn't start | Open Console.app, filter for "CopilotGauge", look for crash logs |
| "Launch at login" toggle shows an error | macOS rejected the registration (e.g. app not running from `/Applications`) | Run `make install` and launch from `/Applications`, then retry the toggle |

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
