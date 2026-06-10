# Verified API contract (captured 2026-06-10, live probe)

This file documents the **exact, verified** behavior of the GitHub endpoints CopilotGauge
depends on. All facts below were confirmed against the real account `max31000`
(Copilot Enterprise seat in org `dodocopilotenterprise`). Do not "improve" or guess —
if reality diverges from this document, follow the Failure Playbook in PLAN.md.

---

## 1. Usage endpoint (the only data source)

```
GET https://api.github.com/copilot_internal/user
```

### Required headers

```
Authorization: token <GITHUB_OAUTH_TOKEN>      # a gho_... token, see §2
Accept: application/json
Editor-Version: vscode/1.96.2
Editor-Plugin-Version: copilot-chat/0.26.7
User-Agent: GitHubCopilotChat/0.26.7
```

Notes:
- Auth scheme is `token <...>`, not `Bearer <...>`.
- The Editor-* / User-Agent headers mimic VS Code's Copilot Chat extension. Keep them
  exactly as above. The endpoint may work without them, but do not rely on that.
- This is an **internal, undocumented** endpoint (the one VS Code's status bar uses).
  It can change without notice. Parse defensively (see PLAN.md Phase 2).

### Response (relevant fields only)

See `docs/fixtures/copilot_user_sample.json` for the full real sample.

| JSON path | Type | Meaning |
|---|---|---|
| `copilot_plan` | string | `"enterprise"`, `"business"`, `"individual"`, ... |
| `quota_reset_date` | string `YYYY-MM-DD` | next quota reset (1st of next month) |
| `quota_reset_date_utc` | ISO 8601 string | same, with time, UTC |
| `quota_snapshots` | object | map of quota_id → snapshot |
| `quota_snapshots.premium_interactions` | object | **the main metric to display** |
| `...premium_interactions.entitlement` | number | total monthly allowance (e.g. `4000`) |
| `...premium_interactions.remaining` | number (int) | remaining, rounded (e.g. `323`) |
| `...premium_interactions.quota_remaining` | number (float) | remaining, precise (e.g. `323.4`) |
| `...premium_interactions.percent_remaining` | number | 0–100 (e.g. `8.0`) — **drives the gauge** |
| `...premium_interactions.unlimited` | bool | if `true`, hide gauge / show ∞ |
| `...premium_interactions.overage_permitted` | bool | overage allowed after quota hits 0 |
| `...premium_interactions.overage_count` | number | requests consumed beyond quota |
| `...premium_interactions.timestamp_utc` | ISO 8601 | when the snapshot was computed |
| `...premium_interactions.token_based_billing` | bool | `true` since the June 2026 billing change |

Other snapshots present: `chat`, `completions` — both `unlimited: true` on this plan.
Show them in the detail popover as secondary rows; never use them for the gauge unless
`premium_interactions` is missing.

### Status codes

| Code | Meaning | App behavior |
|---|---|---|
| 200 | OK | parse and display |
| 401 / 403 | token invalid/revoked/expired | drop to "re-authorize" state |
| 404 | endpoint removed or no Copilot seat | trigger Failure Playbook gate G-API |
| 429 / 5xx | rate limit / server error | keep last data, retry with backoff |

---

## 2. Authentication

Two supported ways to obtain a `gho_...` OAuth token. Both verified.

### 2a. OAuth Device Flow (primary, used in first-run UI)

Constants (these are VS Code's public GitHub OAuth app credentials — device flow has
no client secret; this is the same approach used by the open-source `wojtekmaj/ai-usage` app):

```
client_id = Iv1.b507a08c87ecfe98
scope     = read:user
```

Step 1 — request device code:

```
POST https://github.com/login/device/code
Accept: application/json
Content-Type: application/x-www-form-urlencoded

client_id=Iv1.b507a08c87ecfe98&scope=read:user
```

Response: `device_code`, `user_code`, `verification_uri` (https://github.com/login/device),
`expires_in` (sec), `interval` (sec, min polling period).

Step 2 — show `user_code` to the user, open `verification_uri` in browser.

Step 3 — poll for token (no more often than `interval` seconds):

```
POST https://github.com/login/oauth/access_token
Accept: application/json
Content-Type: application/x-www-form-urlencoded

client_id=Iv1.b507a08c87ecfe98&device_code=<device_code>&grant_type=urn:ietf:params:oauth:grant-type:device_code
```

Poll responses (JSON):
- `{"access_token":"gho_...","token_type":"bearer","scope":"..."}` → done
- `{"error":"authorization_pending"}` → keep polling
- `{"error":"slow_down","interval":N}` → increase polling interval to N
- `{"error":"expired_token"}` → restart flow from Step 1
- `{"error":"access_denied"}` → user cancelled; show error, offer retry

### 2b. Import from IDE config (fallback / convenience)

VS Code / JetBrains Copilot plugins store their OAuth token in:

```
~/.config/github-copilot/apps.json
```

Format: `{ "<app-key>": { "oauth_token": "gho_...", "user": "...", ... }, ... }` —
take `to_entries[0].value.oauth_token`. Verified present and working on this machine
(2026-06-10). Caveats: file may be absent on machines without an IDE Copilot login;
token is revoked if the user signs out of the IDE.

### Token storage

Store the token only in the macOS Keychain (service `CopilotGauge`,
account `github-oauth-token`). Never write it to disk, logs, or UserDefaults.

---

## 3. Manual smoke test (run any time)

```bash
TOKEN=$(jq -r 'to_entries[0].value.oauth_token' ~/.config/github-copilot/apps.json)
curl -s https://api.github.com/copilot_internal/user \
  -H "Authorization: token $TOKEN" \
  -H "Accept: application/json" \
  -H "Editor-Version: vscode/1.96.2" \
  -H "Editor-Plugin-Version: copilot-chat/0.26.7" \
  -H "User-Agent: GitHubCopilotChat/0.26.7" | jq '.quota_snapshots, .quota_reset_date'
```

Expected: JSON with `premium_interactions.percent_remaining` as a number 0–100.

---

## 4. Known fallback data sources (only if §1 dies — see PLAN.md gate G-API)

1. **Enhanced billing platform API** (official, documented):
   `GET https://api.github.com/users/{username}/settings/billing/usage` with a
   fine-grained PAT, Account permission "Plan: read-only". Caveat: for **corporate
   seats** premium requests are billed to the org, so the personal billing endpoint
   may not contain them. Verify before switching.
2. **Org-level Copilot usage APIs** — require org admin role; assume not available.
3. Scraping https://github.com/settings/billing — last resort, do not implement
   without explicit user approval.
