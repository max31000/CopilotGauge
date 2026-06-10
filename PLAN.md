# CopilotGauge — Implementation Plan

macOS menu bar (tray) app showing a circular gauge of the remaining GitHub Copilot
quota (premium requests / AI credits). Clicking the icon opens a popover with details.
First launch runs a GitHub authorization flow.

**Audience of this document:** an AI coding agent (possibly a less capable model).
Follow it literally, phase by phase. Do not skip gates. Do not invent alternative
APIs or architectures. When something fails, use the Failure Playbook (§8) before
improvising.

**Environment quirk (resolved, don't re-debug):** this machine has only Xcode
Command Line Tools, no full Xcode app, so `XCTest.framework` is unavailable and
plain `swift test` fails with "XCTest not available". All tests use the **Swift
Testing** framework (`import Testing`, `@Test`, `#expect`/`#require`) instead of
XCTest. `Package.swift` is `swift-tools-version: 6.0`. Always run tests via
`make test` (→ `scripts/test.sh`), never bare `swift test` — the script adds the
framework search path and a build-dir symlink Swift Testing needs to run without
Xcode. If `make test` ever fails with an XCTest/Testing-framework linkage error,
re-read `scripts/test.sh`'s comments before changing anything.

---

## 0. Verified facts (do not re-research, already confirmed 2026-06-10)

- Data source: `GET https://api.github.com/copilot_internal/user` — internal endpoint
  used by VS Code's own status bar. Works with the user's **corporate Copilot
  Enterprise** seat. Full contract, headers, auth and a **real captured response**:
  see [docs/API.md](docs/API.md) and [docs/fixtures/copilot_user_sample.json](docs/fixtures/copilot_user_sample.json).
- The gauge metric is `quota_snapshots.premium_interactions.percent_remaining` (0–100).
- Auth: OAuth device flow (client_id `Iv1.b507a08c87ecfe98`, scope `read:user`) or
  import of the existing IDE token from `~/.config/github-copilot/apps.json`.
- Reference implementation exists: https://github.com/wojtekmaj/ai-usage (Swift,
  same endpoint, same device flow). Consult it if stuck, but do not copy wholesale.
- Host machine: macOS 15 (Darwin 24.x), Apple Silicon assumed. Swift toolchain
  availability must be checked in Phase 0.
- Since 2026-06-01 GitHub bills Copilot by tokens ("AI Credits"); the endpoint still
  reports `premium_interactions` with `token_based_billing: true`. UI must not
  hardcode the word "requests" — use the neutral label "quota" with raw numbers.

## 1. Product decisions (already made — do not re-litigate)

| Decision | Choice | Rationale |
|---|---|---|
| App name / root dir | `CopilotGauge`, lives at `~/MyProjects/CopilotGauge` | user requirement |
| Stack | Swift 5.9+ / SwiftUI, **Swift Package Manager only** (no .xcodeproj) | native, tiny, buildable headlessly via `swift build`; proven by ai-usage |
| Min macOS | 14.0 | allows `MenuBarExtra(.window)` and modern SwiftUI |
| UI form | `MenuBarExtra` with custom-drawn ring/pie icon; window-style popover for details | user requirement |
| Auth UX | first-run window: button A "Sign in with GitHub" (device flow), button B "Use token from VS Code/JetBrains" (apps.json import, shown only if file exists) | zero-friction + clean fallback |
| Token storage | macOS Keychain only | security |
| Refresh | every 5 min by timer + immediately on popover open + manual "Refresh" button; exponential backoff on errors (1→2→4→8 min, cap 16) | endpoint is internal, be polite |
| Distribution | local: `make app` produces `CopilotGauge.app`, ad-hoc codesigned; optional Login Item | personal tool, no notarization needed |
| Dock icon | none (`LSUIElement = true`) | tray-only app |

Out of scope (do NOT build): multi-provider support, org-wide analytics, Sparkle
auto-update, notarized DMG, Windows/Linux.

## 2. Repository layout (create exactly this)

```
CopilotGauge/
├── PLAN.md                      # this file
├── README.md                    # short: what it is, how to build, how to install
├── Makefile                     # build / test / app / install / clean
├── Package.swift                # SPM manifest: one executable target + test target
├── docs/
│   ├── API.md                   # verified API contract (already written)
│   └── fixtures/
│       └── copilot_user_sample.json   # real captured response (already written)
├── Sources/CopilotGauge/
│   ├── App.swift                # @main, MenuBarExtra scene
│   ├── AppState.swift           # ObservableObject: auth state, snapshot, errors, timer
│   ├── Models.swift             # QuotaSnapshot, UsagePayload (Codable, tolerant)
│   ├── UsageParser.swift        # pure function: Data -> UsagePayload (testable)
│   ├── CopilotAPI.swift         # URLSession client for copilot_internal/user
│   ├── DeviceFlow.swift         # device-code OAuth implementation
│   ├── AppsJsonImporter.swift   # reads ~/.config/github-copilot/apps.json
│   ├── Keychain.swift           # minimal SecItem wrapper (save/load/delete string)
│   ├── GaugeIcon.swift          # renders ring icon NSImage/SwiftUI for menu bar
│   ├── Views/
│   │   ├── PopoverView.swift    # details: %, remaining/total, reset date, per-quota rows, refresh, sign out
│   │   └── OnboardingView.swift # first-run auth UI (device code display, polling state)
│   └── Resources/               # (only if needed)
├── Tests/CopilotGaugeTests/
│   ├── UsageParserTests.swift
│   └── Fixtures/                # copies/variants of the sample JSON
└── scripts/
    └── make_app.sh              # bundles SPM binary into CopilotGauge.app
```

## 3. Phases

Every phase ends with a **gate**: explicit verification commands + acceptance
criteria. Do not start phase N+1 until gate N passes. After each gate, commit
(`git init` in Phase 0; one commit per phase minimum).

---

### Phase 0 — Preflight & live API re-verification

Tasks:
1. `git init` in `~/MyProjects/CopilotGauge`; add `.gitignore` (`.build/`, `*.app`, `.DS_Store`).
2. Check toolchain: `swift --version` (need 5.9+), `xcode-select -p` (need Xcode or CLT).
   If missing → STOP and tell the user to run `xcode-select --install` (don't run it yourself,
   it's an interactive GUI installer).
3. Re-run the smoke test from [docs/API.md §3](docs/API.md). Save the fresh response
   (secrets redacted: drop any key matching `token|secret|key`, redact `analytics_tracking_id`)
   over `docs/fixtures/copilot_user_sample.json` if the schema changed.

**Gate G0 (decision gate):**
- ✅ smoke test returns HTTP 200 with numeric `quota_snapshots.premium_interactions.percent_remaining`
  → proceed.
- ❌ 401/403 → the IDE token is stale; that's fine — device flow is the primary auth.
  Verify the device-flow endpoints respond (Step 1 of API.md §2a returns a `user_code`),
  then proceed; you'll do a live auth in Phase 3.
- ❌ 404 or `quota_snapshots` missing/renamed → **STOP. Escalate to the user** with the
  raw response. Propose fallback §4 of API.md only after the user confirms.

---

### Phase 1 — Skeleton app in the menu bar

Tasks:
1. `Package.swift`: executable target `CopilotGauge` (platform `.macOS(.v14)`),
   test target `CopilotGaugeTests`.
2. `App.swift`: `@main struct CopilotGaugeApp: App` with
   `MenuBarExtra("CopilotGauge", systemImage: "circle.dashed") { Text("Hello") }`
   `.menuBarExtraStyle(.window)`.
3. `scripts/make_app.sh` + `Makefile`:
   - `make build` → `swift build -c release`
   - `make app` → bundle: copy binary into `CopilotGauge.app/Contents/MacOS/`,
     write `Info.plist` (CFBundleIdentifier `dev.mvv42.copilotgauge`,
     `LSUIElement` = `true`, `LSMinimumSystemVersion` = `14.0`,
     CFBundleName/Executable = `CopilotGauge`), then `codesign --force --deep -s - CopilotGauge.app`.
   - `make run` → `swift run` (dev mode; icon appears even without bundling)
   - `make test` → `swift test`
   - `make install` → `rm -rf /Applications/CopilotGauge.app && cp -R CopilotGauge.app /Applications/`

**Gate G1:** `make app` exits 0; `open CopilotGauge.app` shows an icon in the menu
bar, no Dock icon, clicking opens the placeholder window. If the icon doesn't appear:
check Console.app for crash logs; most common cause is a malformed Info.plist —
validate with `plutil -lint`.

---

### Phase 2 — Models, parser, API client (test-first)

Tasks:
1. `Models.swift`: `struct QuotaSnapshot: Codable` with **all fields optional**
   except `quota_id`; `struct UsagePayload: Codable` with `copilot_plan`,
   `quota_reset_date`, `quota_reset_date_utc`, `quota_snapshots: [String: QuotaSnapshot]`.
   Use `JSONDecoder` with `.convertFromSnakeCase` OR explicit CodingKeys — pick one,
   be consistent.
2. `UsageParser.swift`: `parse(_ data: Data) throws -> UsagePayload`, plus a derived
   `primaryQuota(of payload:) -> QuotaSnapshot?` that returns, in priority order:
   `premium_interactions` if present and not unlimited → else first snapshot with
   `unlimited == false && has_quota == true` → else nil ("unlimited mode").
3. Percent for the gauge: prefer `percent_remaining`; if missing, compute
   `100 * remaining / entitlement` when `entitlement > 0`; clamp to 0...100.
4. `CopilotAPI.swift`: async `fetchUsage(token:) throws -> UsagePayload` with the exact
   headers from API.md §1; map status codes to a typed `APIError`
   (`.unauthorized`, `.notFound`, `.rateLimited`, `.server(Int)`, `.network(Error)`).
5. Tests (`UsageParserTests`) against fixtures:
   - real sample (expect: percent 8.0, remaining 323, entitlement 4000, reset 2026-07-01);
   - variant `unlimited_all.json` (all snapshots unlimited → primaryQuota nil);
   - variant `overage.json` (`percent_remaining: 0`, `overage_count: 42`);
   - variant `missing_percent.json` (no `percent_remaining` → computed from remaining/entitlement);
   - variant `garbage.json` (HTML error page → parser throws, doesn't crash);
   - variant `unknown_extra_fields.json` (extra keys → still parses).
   Create these variants by editing copies of the real sample.

**Gate G2:** `swift test` — all green. No test touches the network.

---

### Phase 3 — Authentication

Tasks:
1. `Keychain.swift`: save/load/delete a string for (service `CopilotGauge`,
   account `github-oauth-token`) via SecItemAdd/CopyMatching/Delete,
   `kSecAttrAccessibleAfterFirstUnlock`.
2. `DeviceFlow.swift`: implement API.md §2a exactly, including `authorization_pending`,
   `slow_down` (increase interval), `expired_token` (restart), `access_denied` (surface
   error). Expose as `AsyncStream`/callbacks so UI can show state.
3. `AppsJsonImporter.swift`: parse `~/.config/github-copilot/apps.json`, return first
   `oauth_token`; validate it with one live `fetchUsage` call before accepting.
4. `OnboardingView.swift`: shown when keychain has no token. Two buttons (B hidden if
   apps.json absent). Device flow screen shows the `user_code` in large monospaced
   text, a "Copy code & open browser" button (`NSWorkspace.shared.open`), and a
   live status line (waiting / success / error with retry).
5. Sign-out: popover menu item → delete keychain item → back to onboarding.
6. On `.unauthorized` from any refresh: clear stored token? **No** — keep it but flip
   UI into "Re-authorize" state (token might be temporarily rejected); only delete on
   explicit sign-out or successful re-auth.

**Gate G3 (live, interactive):** delete any stored token, launch app, complete device
flow with the real GitHub account, see real data rendered. Also verify path B
(apps.json import) works. This gate needs the user at the keyboard — tell them what
to click. If device flow returns `access_denied` because the org blocks the OAuth
app: fall back to path B permanently and note it in README (decision gate: ask the
user before doing so).

---

### Phase 4 — Gauge icon & details popover

Tasks:
1. `GaugeIcon.swift`: draw an 18×18 pt (36×36 px @2x) ring: background circle in
   `secondaryLabelColor`, arc from 12 o'clock clockwise proportional to
   `percent_remaining`, color by threshold: >50% green, 20–50% yellow/orange,
   <20% red, unlimited → ∞ glyph, error/stale → gray ring with "!"
   Render via `NSImage(size:flipped:drawingHandler:)`; set `isTemplate = false`
   (we want colors). Optionally show the integer percent as text next to the icon
   (user-toggleable later; default: icon only).
2. `AppState.swift`: `@MainActor final class AppState: ObservableObject` holding
   `authState`, `lastPayload`, `lastFetchDate`, `fetchError`, backoff state; a
   `refresh()` async func; a timer (`Timer` or `Task.sleep` loop) every 5 min;
   refresh on popover open via `.onAppear`.
3. `PopoverView.swift` contents, top to bottom:
   - big percent + ring (large version), "323 of 4000 left" line;
   - overage line if `overage_count > 0` ("Overage: 42 · permitted");
   - "Resets July 1, 2026" (parse `quota_reset_date_utc`, format with user locale);
   - secondary rows for `chat` / `completions` (show "Unlimited" when unlimited);
   - footer: last-updated relative time, Refresh button, Sign out, Quit.
   - stale indicator: if `lastFetchDate` older than 15 min, show "⚠️ data may be stale".

**Gate G4:** visual check with real data + forced states. To force states without
mocking the API, add a debug-only env var `COPILOTGAUGE_FIXTURE=/path/to/fixture.json`
that makes the app load a fixture instead of the network (keep this in release builds —
it's harmless and useful). Verify: 8% → red arc; edited fixture 55% → green; unlimited
fixture → ∞; airplane-mode/no network → previous data + stale badge, no crash.

**G4 result (passed):** same screenshot/Accessibility limitations as G1 (multi-monitor,
`osascript`/System Events denied) made a clean menu-bar screenshot impractical again, so
verification combined two angles instead:
1. Rendered `GaugeIcon.render(...)` for all 7 states (8% red, 35% yellow, 55% green,
   55%+stale badge, unlimited ∞, unlimited+stale, unknown "!") to PNGs via a standalone
   `swift` script and visually inspected each — colors, arc proportions, ∞ glyph and
   stale badge all correct per spec.
2. Ran the built `.app` binary directly (not `make app`'s default launch) with
   `COPILOTGAUGE_FIXTURE` pointed at `real_sample.json` (8%), `green_55.json` (new
   fixture, 55%), `unlimited_all.json`, and a non-existent path (load-error case).
   Process stayed alive for all four (`pgrep` + `log show` checked for crashes/faults —
   none found). `green_55.json` added to `Tests/CopilotGaugeTests/Fixtures/` as a
   reusable fixture.
Did not separately exercise "real airplane-mode + previously-fetched data goes stale"
since that needs a 15-minute wait; the stale-badge *rendering* itself is covered by (1)
and the no-crash-on-fetch-error path is covered by (2)'s missing-fixture case.

---

### Phase 5 — Resilience & quality-of-life

Tasks:
1. Error backoff (1→2→4→8→16 min) on `.network/.server/.rateLimited`; reset to 5 min
   on success. Never busy-loop.
2. Wake-from-sleep: observe `NSWorkspace.didWakeNotification` → refresh.
3. Launch at login: `SMAppService.mainApp.register()` behind a toggle in the popover
   (default off; remember choice in UserDefaults).
4. Optional low-quota notification: `UNUserNotificationCenter`, fire once per reset
   period when percent first drops below 10% (persist "already notified for period
   X" in UserDefaults keyed by `quota_reset_date`). Ask notification permission lazily,
   only when the toggle is enabled.
5. Logging: lightweight in-memory ring buffer + "Copy diagnostics" button in popover
   (includes last HTTP status and redacted payload — never the token).

**Gate G5:** `swift test` green; manual: toggle login item on → check
`System Settings → General → Login Items` lists the app; simulate network loss
(turn Wi-Fi off) → backoff observable in diagnostics, UI shows stale, Wi-Fi on →
recovers within one backoff cycle.

**G5 result (partial, rest deferred to Phase 6 QA):** implemented backoff via a new
pure `BackoffPolicy` (1→2→4→8→16 min, capped, never busy-loops) with 3 dedicated
Swift Testing tests (24 total now passing); `NSWorkspace.didWakeNotification` triggers
`refresh()`; `SMAppService.mainApp` toggle + `UNUserNotificationCenter` low-quota
notification (gated per reset period via UserDefaults) wired into `AppState` and
exposed as two toggles in `PopoverView`, plus a "Copy diagnostics" button backed by
an in-memory ring buffer (token/Authorization header never logged). `make test` and
`make app` both green; app runs without crashing with the new UI.
Deferred to Phase 6's manual QA checklist (which already has a login-item test, #11):
actually flipping "Launch at login" (registers a real login item in the user's
System Settings — a system-state change) and the Wi-Fi-off/on backoff/stale/recovery
walkthrough (disruptive to the whole machine). Both need the user at the keyboard.

---

### Phase 6 — Final QA, docs, install

Tasks:
1. README.md: one-paragraph description, screenshot placeholder, `make app && make install`,
   auth explanation, troubleshooting table (401 → re-auth; 404 → see docs/API.md §4;
   icon missing → Console.app).
2. Full manual test checklist (run every item, record results in `docs/QA.md`):

   | # | Case | Expected |
   |---|---|---|
   | 1 | fresh install, no token | onboarding window opens |
   | 2 | device flow happy path | icon shows real percent within 5 s of auth |
   | 3 | device flow: cancel in browser | error + Retry, app alive |
   | 4 | apps.json import | works, validated by live call |
   | 5 | quit & relaunch | no onboarding, data shown (token from Keychain) |
   | 6 | revoke token (sign out of IDE doesn't affect us; test via Sign out) | onboarding returns |
   | 7 | fixture 55 / 15 / 0 % | green / red / red+overage row |
   | 8 | unlimited fixture | ∞ icon, no percent |
   | 9 | no network at launch | gray "!" icon, no crash, recovers when online |
   | 10 | popover open refreshes data | last-updated timestamp changes |
   | 11 | `make install`, launch from /Applications, reboot test of login item | survives |
   | 12 | Keychain prompt appears at most once after install | no repeated prompts |

3. Tag `v0.1.0`.

**Gate G6 (final):** all 12 checklist rows pass; `swift test` green; `make app`
from a clean checkout (`git clean -fdx` then build) succeeds.

---

## 4. Decision gates summary (when to stop and ask the user)

| Gate | Trigger | Action |
|---|---|---|
| G-API | `copilot_internal/user` returns 404 / schema lost `quota_snapshots` | STOP, show raw response, propose official billing API (API.md §4) — needs user-created fine-grained PAT, and confirm corporate premium requests actually appear there |
| G-OAUTH | org policy blocks device-flow OAuth app (`access_denied` consistently) | ask user: switch primary auth to apps.json import? |
| G-TOOLCHAIN | no Swift toolchain | ask user to install Xcode CLT |
| G-SCOPE | any temptation to add features not in §1 | don't; finish v0.1.0 first |

## 5. Failure playbook (§8 referenced above)

- **HTTP 401/403 mid-flight** → UI "Re-authorize" state; keep last data visible; do not delete token automatically.
- **HTTP 429** → respect `Retry-After` header if present, else backoff; never retry faster than 60 s.
- **Schema drift** (200 but parser throws) → keep last good data, show stale badge, log raw body to diagnostics buffer (redacted), surface "API changed — see diagnostics". This is gate G-API if persistent.
- **Keychain errors** (errSecInteractionNotAllowed etc.) → degrade to in-memory token for the session + visible warning; never silently write token to disk.
- **Crash loop** → all parsing wrapped in do/catch; the menu bar scene must render even with `lastPayload == nil`.
- **Build fails on CI-less machine** → everything must build with `swift build` only; if a step requires Xcode GUI, the plan is wrong — restructure, don't ask the user to open Xcode.

## 6. Security requirements (hard rules)

1. Token lives only in Keychain (or process memory). Grep the codebase before each
   gate: `grep -rn "gho_" Sources/` must return nothing.
2. No analytics, no third-party network calls — the app talks only to
   `api.github.com` and `github.com`.
3. Diagnostics output redacts `Authorization` headers and any `*token*` JSON keys.
4. `scope=read:user` only — never request broader scopes.

## 7. Estimated effort

Phases 0–2: ~1 session. Phase 3: ~1 session (needs user interaction at G3).
Phases 4–6: 1–2 sessions. Total ≈ 3–4 working sessions for a mid-capability agent.
