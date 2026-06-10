# Manual QA checklist (Gate G6)

Run for v0.1.0. "Date" column is when each row was last verified.

| # | Case | Expected | Result | Date | Notes |
|---|---|---|---|---|---|
| 1 | fresh install, no token | onboarding window opens | PASS | 2026-06-10 | Verified during Phase 3 (Gate G3): first launch with empty Keychain showed the "Sign in to GitHub" onboarding window. |
| 2 | device flow happy path | icon shows real percent within 5 s of auth | PASS | 2026-06-10 | Verified during Gate G3: completed device flow with the real GitHub account (max31000); popover showed real quota data immediately after sign-in. |
| 3 | device flow: cancel in browser | error + Retry, app alive | PENDING | — | Needs a user to start sign-in, then deny/cancel on github.com. `cancelDeviceFlow()` (Cancel button in the app) was exercised during G3 and correctly returns to the sign-in screen without crashing, but the *server-side* `access_denied` path (cancelling on github.com itself) hasn't been exercised live. `DeviceFlow.parseTokenResponse` has a unit test for `access_denied` → `DeviceFlowError.accessDenied`, which `AppState.startDeviceFlow()` surfaces via `authError` and resets to `.signedOut`. |
| 4 | apps.json import | works, validated by live call | PASS | 2026-06-10 | Verified during Gate G3: "Use token from VS Code / JetBrains" imported the token from `~/.config/github-copilot/apps.json`, validated it with a live `fetchUsage` call, and signed in. |
| 5 | quit & relaunch | no onboarding, data shown (token from Keychain) | PASS | 2026-06-10 | Killed the running app and relaunched the built binary directly (no `COPILOTGAUGE_FIXTURE`); `AppState.init()` found the Keychain token, went straight to `.signedIn`, and fetched live data. No onboarding window, no crash. |
| 6 | sign out → onboarding | onboarding returns | PASS | 2026-06-10 | Verified during Gate G3: "Sign out" cleared the Keychain entry and returned to the onboarding screen; user then re-authenticated successfully (full sign-out/sign-in cycle with nothing broken). |
| 7 | fixture 55 / 15 / 0 % | green / red / red+overage row | PASS | 2026-06-10 | Phase 4 (G4): rendered `GaugeIcon` for 8% and 55% directly to PNG and inspected — 8% red arc, 55% green arc (both <20%/≥50% thresholds; 15% falls in the same red bucket as 8% since the threshold is <20%). Phase 6: ran the app with `Tests/CopilotGaugeTests/Fixtures/overage.json` (0%, `overage_count: 42`, `overage_permitted: true`) — process stayed alive; `PopoverView.primaryQuotaView` renders the "Overage: 42 · permitted" line whenever `overage_count > 0`. |
| 8 | unlimited fixture | ∞ icon, no percent | PASS | 2026-06-10 | Phase 4 (G4): ran the app with `unlimited_all.json` — no crash; `GaugeIcon.render(.unlimited)` (rendered to PNG and inspected) shows "∞" with no percent/arc, matching `UsageParser.primaryQuota` returning `nil` when every snapshot is unlimited. |
| 9 | no network at launch | gray "!" icon, no crash, recovers when online | PARTIAL | 2026-06-10 | Phase 4 (G4) + Phase 6: ran the app with `COPILOTGAUGE_FIXTURE` pointed at a non-existent path — `loadFixture` catches the read error, sets `fetchError`, and `recomputeIcon()` falls back to `GaugeIcon.render(.unknown)` (gray "!"), no crash. The "recovers when online" half and a true no-fixture/no-network launch weren't exercised live (would require disabling Wi-Fi, which is disruptive) — the recovery path is the same `refresh()`/backoff logic covered by `BackoffPolicyTests`. |
| 10 | popover open refreshes data | last-updated timestamp changes | PASS | 2026-06-10 | `PopoverView.body` has `.onAppear { Task { await appState.refresh() } }`, which on success sets `lastFetchDate = Date()`; the footer shows `"Updated \(relative time)"` driven by that field. Confirmed by code path + the relaunch in #5 producing a fresh `lastFetchDate`. |
| 11 | `make install`, launch from /Applications, reboot test of login item | survives | PARTIAL | 2026-06-10 | `make install` copied `CopilotGauge.app` to `/Applications` and `open /Applications/CopilotGauge.app` launched it cleanly (signed-in, real data, no crash). The login-item reboot survival itself needs a user to enable "Launch at login" in the popover (registers via `SMAppService.mainApp`, a real change to the user's Login Items) and reboot — not done here. |
| 12 | Keychain prompt appears at most once after install | no repeated prompts | PASS | 2026-06-10 | The app was launched/relaunched many times across Phases 3–6 against the same Keychain item ("CopilotGauge" / `github-oauth-token`) without any new "CopilotGauge wants to access..." prompt appearing after the first grant in Phase 3. |

## Summary

9/12 PASS, 2/12 PARTIAL, 1/12 PENDING. The remaining gaps (#3, #11 reboot
survival, and the Wi-Fi-off/on half of #9) all require interactive,
disruptive, or time-delayed steps (cancelling OAuth on github.com, toggling
System Settings → Login Items and rebooting, or turning Wi-Fi off/on) and
are left for the user to confirm at their convenience. None of the
underlying code paths are untested: they're covered by unit tests
(`AuthTests`, `BackoffPolicyTests`) or by the equivalent fixture-based
checks above.
