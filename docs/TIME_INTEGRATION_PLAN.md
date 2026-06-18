# Feature plan: publish Copilot quota to Time (Mattermost) custom status

Implementation brief for an AI executor. Goal: keep the user's Time **custom
status text** showing live Copilot quota, e.g. `37% used`, **preserving the
user's existing status emoji**, updated only when the integer percent changes.

Status: **feasible, low effort.** All facts verified live against
`https://dodobrands.time-messenger.ru` on 2026-06-11 unless marked ASSUMPTION.

## Locked decisions (from the user)

1. **Write target = Custom status** (the one with the emoji), not Position.
2. **Preserve the user's current emoji**, change only the text. Confirmed
   feasible (read-modify-write, see below) — so **no emoji picker is built**.
3. **Auth = reuse the browser session token** (`MMAUTHTOKEN`), pasted manually.
   No admin involvement, no Personal Access Token.
4. **Status text is a user-editable template** with variables, not a fixed
   string. A textfield in the app holds the template; supported tokens are
   substituted on each publish.

## What Time is

Time is a Mattermost deployment (server `Version 7.8.0`, webapp `v6.58.1`;
from `~/Library/Application Support/Time/config.json` + the public
`config/client` endpoint). API base:
`https://dodobrands.time-messenger.ru/api/v4`. `GET /system/ping` → `200`;
authed endpoints → `401` unauthenticated (confirmed). Login is Google OpenID
SSO; LDAP/SAML off.

## Custom status: read-modify-write to preserve emoji

Custom status is stored on the user object in `props.customStatus` as a
**JSON-encoded string**:

```json
{"emoji":"mango","text":"On vacation","duration":"","expires_at":""}
```

There is no field-level patch — `PUT /api/v4/users/me/status/custom` replaces
the entire custom-status object. So to change only the text:

1. `GET /api/v4/users/me` → read `props.customStatus` (a string). Parse it.
   - If present and `emoji` non-empty → reuse that `emoji`.
   - If absent/empty (user has no custom status set) → use a **default emoji**
     (recommend `"robot_face"`; the user can change it once in Time and it's
     preserved thereafter). The PUT requires a non-empty emoji or it renders as
     the generic speech balloon.
2. `PUT /api/v4/users/me/status/custom` with
   `{"emoji": "<preserved-or-default>", "text": "37% used", "duration": ""}`.
   - `duration: ""` (and no `expires_at`) = status does not auto-expire.

Self-scope only — "must be logged in as the user whose custom status is being
updated" — so the session token is sufficient, no special role.

Note: each publish re-reads the current emoji, so if the user changes their
emoji in Time between publishes, the next publish keeps the new one.

## Auth: browser session token (`MMAUTHTOKEN`)

The user is already logged into Time via Google SSO. The session cookie
`MMAUTHTOKEN` is a valid bearer token: `Authorization: Bearer <MMAUTHTOKEN>`
works against the API with no new login.

**Onboarding (manual paste — do NOT auto-scrape the desktop app's cookie
store):**
- User opens Time in a browser → DevTools (F12) → Application → Cookies →
  `https://dodobrands.time-messenger.ru` → copy the `MMAUTHTOKEN` value →
  paste into CopilotGauge.

**Lifetime:** session tokens expire with the SSO session length
(`SessionLengthSSOInHours`, ASSUMPTION ~30 days). On expiry the API returns
`401`; the app surfaces "Time session expired — paste a new token" and keeps
the integration enabled. This re-paste is the only recurring user action.

## Status text template

The status text is rendered from a user-editable template string with
`{variable}` tokens, so the user controls the wording.

- Supported variables (each expands to an **integer**, no `%` sign — the user
  puts literal text/`%`/emoji around them):
  - `{used_percentage}` → `100 - round(percent_remaining)`
  - `{remaining_percentage}` → `round(percent_remaining)`
- Default template: `{used_percentage}% used` (renders e.g. `37% used`).
- Unknown `{tokens}` are left **verbatim** (least surprising; lets us add
  variables later without breaking saved templates).
- Pure function `StatusTemplate.render(_:used:remaining:) -> String`, fully unit
  tested.
- Mattermost custom-status text max length is 100 chars (ASSUMPTION, enforce in
  UI + truncate defensively before PUT).

## Update-only-on-change

- Render the template to its final text, then compare against the **last
  published text** cached in UserDefaults (`timeLastPublishedText`). If equal,
  do nothing (no network call). This naturally covers both quota changes and
  the user editing the template (changed text → republish).
- Piggybacks on the existing `AppState.refresh()` cycle; no new timer.

## Implementation plan (for the AI executor)

Mirror existing architecture: pure logic + thin SwiftUI/AppKit shell; tests via
`make test` (never bare `swift test` — see `scripts/test.sh`); token in
Keychain; tokens/Authorization never written to the diagnostics ring buffer.
New files under `Sources/CopilotGauge/`.

### 1. `TimeClient.swift` (new)

- `struct TimeClient` with `baseURL`
  (default `https://dodobrands.time-messenger.ru`) and a token provider.
- `func currentCustomStatusEmoji() async throws -> String?`
  → `GET /api/v4/users/me`, decode `props.customStatus` (string → JSON →
  `emoji`); return nil if unset.
- `func publish(text: String, emoji: String) async throws`
  → `PUT /api/v4/users/me/status/custom`,
  body `{"emoji": emoji, "text": text, "duration": ""}`.
- `Authorization: Bearer <token>` on every request.
- Map `401` → typed `TimeError.unauthorized` so the UI prompts for a new token.
- Factor request-building into pure functions returning `URLRequest` so they're
  unit-testable without network.

### 2. Token storage

- Reuse `Keychain.swift` with a new account, e.g. `time-session-token`.
  Never log it.

### 3. `StatusTemplate.swift` (new, pure)

- `enum StatusTemplate { static func render(_ template: String, used: Int,
  remaining: Int) -> String }`.
- Substitutes `{used_percentage}` and `{remaining_percentage}`; leaves unknown
  tokens verbatim. Default template constant `defaultTemplate`.

### 4. `AppState` wiring

Mirror the `showCopilotMark` / `lowQuotaNotificationsEnabled` settings pattern:

- Published: `timeIntegrationEnabled: Bool`
  (UserDefaults `timeIntegrationEnabled`), `timeStatusTemplate: String`
  (UserDefaults `timeStatusTemplate`, default `StatusTemplate.defaultTemplate`),
  `timeAuthError: String?`.
- Private cache: `timeLastPublishedText: String?`
  (UserDefaults `timeLastPublishedText`).
- `setTimeIntegrationEnabled(_:)`, `setTimeStatusTemplate(_:)` (resets
  `timeLastPublishedText` so the next refresh republishes), `setTimeToken(_:)`
  (saves to Keychain, resets `timeLastPublishedText`).
- New `publishToTimeIfNeeded()` called from the `refresh()` success path **after**
  `recomputeIcon()`, on a detached task so a slow/failed Time call never blocks
  the Copilot refresh or icon update:
  - guard `timeIntegrationEnabled`, token present, and a real
    `percent_remaining` (skip `.unlimited` / `.unknown`).
  - `remaining = Int(round(percent_remaining))`, `used = 100 - remaining`.
  - `text = StatusTemplate.render(timeStatusTemplate, used: used, remaining: remaining)`.
  - if `text == timeLastPublishedText`, return.
  - `emoji = (try? await client.currentCustomStatusEmoji()) ?? defaultEmoji`.
  - `try await client.publish(text: text, emoji: emoji)`.
  - on success: set `timeLastPublishedText = text`, clear `timeAuthError`.
  - on `.unauthorized`: set `timeAuthError`, leave enabled (user re-pastes).
- Keep `defaultEmoji` (`"robot_face"`) in one place.

### 5. UI (`PopoverView.settingsSection`)

- Section "Publish quota to Time":
  - Toggle bound to `timeIntegrationEnabled`.
  - When enabled:
    - a `SecureField` for the `MMAUTHTOKEN` + "Save token"; short hint
      ("DevTools → Application → Cookies → MMAUTHTOKEN").
    - a `TextField` bound to `timeStatusTemplate` with a caption listing the
      available variables (`{used_percentage}`, `{remaining_percentage}`).
  - Show `timeAuthError` in red (like `launchAtLoginError`); when set, the field
    doubles as the re-paste affordance.
  - Optional: "Publish now" button that force-publishes (ignores the cache).

### 6. Tests (`make test`, Swift Testing)

- `StatusTemplate.render`: `{used_percentage}`/`{remaining_percentage}`
  substitution; default template → `"37% used"` at remaining 63; unknown token
  left verbatim; both tokens in one template.
- `used = 100 - round(remaining)` boundaries (0, 100, 37.4→37, 36.5→37).
- Publish-only-on-change: fake client recording calls; same rendered text →
  one publish; changed quota or changed template → second publish.
- Emoji preservation: given `props.customStatus` with `emoji:"mango"`, the PUT
  body carries `mango`; given no custom status, it carries `defaultEmoji`.
- Request building: correct method/path/body/Authorization for GET-me and
  PUT-custom-status (assert on the pure `URLRequest`).
- 401 → `TimeError.unauthorized` mapping.

### 7. Docs

- README "Publish to Time" section: how to copy `MMAUTHTOKEN`, the ~monthly
  re-paste on expiry, and a privacy note (token in Keychain; only the integer
  percent leaves the machine, sent only to the corp Time server; the existing
  emoji is preserved).
- Add manual QA rows to `docs/QA.md`: enable + paste token → status shows
  `N% used` with the existing emoji intact; change quota (or fixture) → updates;
  unchanged → no redundant write; bad/expired token → `timeAuthError` shown.

## Sources

- Custom status endpoint (`PUT /users/{id}/status/custom`, self-scope, stored
  in user props):
  https://github.com/mattermost/mattermost-api-reference/blob/master/v4/source/status.yaml
- Custom status stored in `props.customStatus`; PUT replaces the object and
  records recent statuses: https://mattermost.com/blog/custom-statuses/ and
  feature request confirming you read current status from the user props:
  https://mattermost.uservoice.com/forums/306457-general/suggestions/44935630-get-current-custom-status-via-rest-api
- Login `Token` header / Bearer auth / session expiry vs PAT:
  https://github.com/mattermost/mattermost-api-reference/blob/master/v4/source/introduction.yaml
- Live probes: `config/client?format=old`, `system/ping`, `users/me` on
  `https://dodobrands.time-messenger.ru` (2026-06-11).
