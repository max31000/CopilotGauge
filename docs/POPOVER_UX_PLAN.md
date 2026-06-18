# Popover UX/UI: audit and redesign plan

Plan for an AI executor. Scope: the popover only (`PopoverView.swift` +
supporting `AppState`/`TimeClient` changes). Mockup of the target design was
shown to the user in chat (two states: connected / token expired).

## Audit findings

### Reported by the user (must fix)

**P1. Token state is invisible.** After pasting a token and pressing Save the
only feedback is the SecureField placeholder quietly changing. Nothing says
"saved", and nothing says whether the token actually *works* — a typo'd token
looks identical to a valid one until the next quota change triggers a publish
(possibly days later).
→ Fix: verify the token immediately on save with `GET /users/me`, and render a
persistent connection chip: green "● @username" / red "● Session expired" /
gray "● No token". Saving becomes "Connect" — it both stores and validates.

**P2. Publish activity is invisible.** No way to tell whether the status ever
updated, what was sent, or when. The change-only logic makes this worse:
"nothing happened" is the *normal* steady state and is indistinguishable from
"broken".
→ Fix: a "last published" line — `Published "37% used" · 5 min ago` — backed by
persisted state, plus a "Publish now" button that bypasses the change-only
cache for instant verification.

**P3. Template silently fails to save.** Root cause (confirmed in code):
`TextField.onSubmit` saves only on Return, and `.onAppear` overwrites the
`@State templateField` with the stored value every time the popover opens. Type
without Return → close popover → edit is gone.
→ Fix: persist on every keystroke (UserDefaults writes are cheap) via a custom
Binding into AppState; *publishing* the change is debounced (~2 s) so we don't
spam the Time API while typing. `.onAppear` seeding is then naturally correct
because state lives in AppState, not in view-local `@State`.

### Found during audit (fix in the same pass)

**P4. No template preview.** The user can't see what the rendered status will
look like without checking Time. → Live preview line under the field, rendered
with current real quota numbers: `Preview: 37% used`.

**P5. Token expiry is detected too late.** A 401 only surfaces during a
publish; with an unchanged percent the app can sit on a dead token for days
while the user believes the integration works. → Cheap proactive check: when
the popover opens and Time integration is enabled, re-verify the token
(`GET /users/me`) at most once per hour; update the chip.

**P6. Token UX details.** The SecureField keeps focus/content after save; the
disabled Save button doesn't explain itself; there is no way to remove the
token (privacy). → After successful connect, collapse the input into the chip +
a "Change token…" link; add "Forget token" next to it; clear the field after
save.

**P7. Section hierarchy is muddy.** Three identical Dividers separate
heterogeneous blocks; toggles, fields and buttons all float at the same visual
level; the popover keeps growing. → Introduce uppercase 11 pt section labels
("Settings", "Time status") in `secondary`/`tertiary` color, native
settings-style. Keep one VStack — no scrolling, no tabs.

**P8. Two different "updated" concepts collide.** "Updated 2 min ago" (Copilot
fetch) vs Time publish time. → Keep the Copilot timestamp inside the quota
block (merge into the reset-date caption line), and the publish timestamp
inside the Time section, each clearly scoped by its section.

**P9. Width.** 280 pt is tight for token field + button + chip. → 300 pt.

**P10. Hint density.** The DevTools hint is shown always. → Show it only when
the token input is visible (no token yet, or "Change token…" pressed, or
expired).

## Target layout (matches the mockup)

```
GitHub Copilot                                  [↻]
63% remaining
189 / 300 — Premium interactions
Resets July 1, 2026 · updated 2 min ago
──────────────────────────────────────────────
SETTINGS
  Launch at login                          [switch]
  Notify when quota is low                 [switch]
  Show Copilot mark in icon                [switch]
──────────────────────────────────────────────
TIME STATUS                       [● @max31000]
  [template field..............................]
  Preview: 37% used · variables: {used_percentage},
  {remaining_percentage}
  ✓ Published "37% used" · 5 min ago  [Publish now]
  Change token… · Forget token
──────────────────────────────────────────────
Refresh    Copy diagnostics      Sign out · Quit
```

Token-input state (no token / expired / "Change token…"):

```
TIME STATUS                    [● Session expired]
  [Paste MMAUTHTOKEN..............]  [Connect]
  Time in browser → DevTools → Application →
  Cookies → MMAUTHTOKEN
  Last published: "37% used" · 3 days ago
```

When `timeIntegrationEnabled == false`, the section shows only the toggle row
(label + switch), nothing else — same as today.

## Implementation plan

### 1. `TimeClient`: verification call

- `static func parseUsername(fromUser data: Data) -> String?` — reads
  `username` from the `/users/me` response (pure, testable).
- `func verify(token: String) async throws -> String` — `GET /users/me` via the
  existing `send`, returns username; throws `TimeError.unauthorized` on 401/403.
- Reuse the response of the existing `meRequest`; no new request builder needed.

### 2. `AppState`: connection + publish state

New types/state (all `@MainActor`, mirroring existing patterns):

```swift
enum TimeConnectionState: Equatable {
    case noToken
    case verifying
    case connected(username: String)
    case invalid(message: String)   // expired/bad token, keychain error
}
@Published private(set) var timeConnection: TimeConnectionState
@Published private(set) var timeLastPublished: (text: String, date: Date)?  // persisted
```

- Persist last published **text** (existing `timeLastPublishedTextKey`) plus new
  `timeLastPublishedDate` (UserDefaults `Date`). Expose both for the UI; keep
  using the text as the change-only cache (unchanged semantics).
- Replace `hasTimeToken`/`timeAuthError` usages with `timeConnection` (the chip
  is derived 1:1 from it). `timeAuthError` goes away.
- `setTimeToken(_:)` → rename flow to `connectTime(token: String) async`:
  save to Keychain → `.verifying` → `verify()` → `.connected(username)` +
  `forceRepublishToTime()`, or `.invalid(message)` on failure.
- `forgetTimeToken()`: delete Keychain item, `.noToken`, clear publish cache.
- `setTimeStatusTemplate(_:)` is called on **every keystroke**: writes
  UserDefaults + `@Published` immediately; schedules a debounced republish
  (cancel-and-restart `Task` with `Task.sleep(2 s)` → `publishToTimeIfNeeded()`).
  Store the debounce task in a private property.
- `publishToTimeIfNeeded(force: Bool = false)`: `force` skips the text-equality
  check (for "Publish now"). On success also set `timeLastPublished`. On 401 set
  `.invalid("Session expired — paste a fresh MMAUTHTOKEN")`.
- Proactive re-verify: `func verifyTimeTokenIfStale() async` — runs `verify()`
  if integration enabled, token present, and last verification > 1 h ago
  (in-memory `Date` is fine); called from `PopoverView.onAppear`.
- On init: token present → `.connected(username: "…")`? No — username unknown
  until verified; init to `.connected(username: "")` is wrong. Init to
  `.noToken` / or token present → optimistic `.verifying` and kick an async
  verify. Simplest honest version: token present → `.verifying` + Task verify.

### 3. `PopoverView` restructure

- `frame(width: 300)`.
- Add `sectionLabel(_ text: String)` helper: `Text(text.uppercased())`
  `.font(.caption2).foregroundStyle(.tertiary)` (P7).
- Quota block: append `· updated N min ago` to the reset-date caption; remove
  the standalone "Updated…" line from `statusSection` (P8).
- Time section rewrite:
  - Header row: section label + connection chip (small capsule:
    `Circle().frame(6)` + text; green `.green`/red `.red`/gray `.secondary`
    backgrounds via `Capsule().fill(...)` with low opacity).
  - Template `TextField` bound via `Binding(get: { appState.timeStatusTemplate },
    set: { appState.setTimeStatusTemplate($0) })` — **no view-local @State, no
    onSubmit reliance** (P3).
  - Preview caption (P4): render `StatusTemplate.render` with the current
    payload's used/remaining (reuse the same derivation as
    `publishToTimeIfNeeded`; extract a small
    `AppState.currentUsedRemaining() -> (Int, Int)?` to avoid duplication).
    Hidden when quota is unlimited/unknown.
  - Publish line (P2): if `timeLastPublished != nil` show
    `✓ Published "<text>" · <relative time>` (RelativeDateTimeFormatter,
    already used in the file) + `Publish now` button →
    `Task { await appState.publishToTimeIfNeeded(force: true) }`.
  - Token area (P1/P6/P10): when `.connected` → links row
    `Change token… · Forget token`; when `.noToken`/`.invalid`/user pressed
    "Change token…" (`@State showTokenField`) → SecureField + `Connect` button
    (spinner while `.verifying`) + DevTools hint caption; `.invalid` message in
    red caption above the field.
- Keep `@State timeTokenField` for the SecureField (it's transient input, not
  persisted state — that's the correct use of @State; clear after connect).

### 4. Tests (`make test`)

- `parseUsername` happy/missing cases.
- Debounce: calling `setTimeStatusTemplate` twice quickly results in one
  republish (inject a fake/recording publisher or test the debouncer as a
  small pure-ish helper; keep it deterministic — e.g. expose the debounce
  interval and use a short one in tests).
- `publishToTimeIfNeeded(force: true)` publishes even when text unchanged
  (via recording fake client if AppState is refactored for injection;
  otherwise cover the cache-check helper as a pure function:
  `shouldPublish(rendered:cached:force:)`).
- Existing 31 tests keep passing; template persistence regression test:
  `setTimeStatusTemplate` immediately reflects in UserDefaults.

### 5. Manual QA additions (`docs/QA.md`)

- Paste valid token → chip turns green with username within ~2 s.
- Paste garbage token → chip red "Session expired/invalid", message visible.
- Type template chars without Return, close & reopen popover → text kept.
- Typing pause → status republishes once (~2 s), preview matches Time.
- "Publish now" updates Time immediately and refreshes the published line.
- "Forget token" clears chip to gray and stops publishing.

## Out of scope (noted, not planned)

- Emoji picker (decision stands: preserve user's emoji).
- Localizing the popover to Russian (UI is English today; separate decision).
- Moving settings to a separate window/tab — popover stays single-column.
