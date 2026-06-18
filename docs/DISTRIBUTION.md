# Distribution, signing & notarization

How CopilotGauge is signed today, what that means for people who download it,
and the exact steps to upgrade to a fully notarized build if you ever enroll in
the Apple Developer Program.

> Sources for the commands below: Apple,
> [Notarizing macOS software before distribution](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)
> and [Signing Mac Software with Developer ID](https://developer.apple.com/developer-id/);
> CI recipe adapted from Federico Terzi,
> [Automatic Code-signing and Notarization for macOS apps using GitHub Actions](https://federicoterzi.com/blog/automatic-code-signing-and-notarization-for-macos-apps-using-github-actions/).

## Current state: ad-hoc signed

`scripts/make_app.sh` signs the bundle ad-hoc:

```sh
codesign --force --deep -s - CopilotGauge.app
```

The `-s -` means "sign with no identity". This makes the binary run locally and
satisfies the macOS requirement that all executables carry *a* signature, but it
is **not** tied to a known developer and the app is **not notarized**. There is
no paid Apple Developer Program account behind this build (a deliberate choice —
notarization requires the $99/yr membership).

### What downloaders see

When someone downloads the release zip, macOS attaches a *quarantine* flag
(`com.apple.quarantine`). On first launch Gatekeeper then either:

- shows "CopilotGauge can't be opened because it is from an unidentified
  developer", or
- (for an unsigned/ad-hoc app that was zipped and downloaded) "CopilotGauge is
  damaged and can't be opened."

Neither means the app is actually broken — it means macOS can't verify a
Developer ID or a notarization ticket.

### Workarounds for users (documented in the release notes)

- **Right-click → Open.** Control-click (or right-click) the app in Finder,
  choose **Open**, then **Open** again in the dialog. macOS records the
  exception and launches normally from then on.
- **Clear quarantine manually** (needed when the message is "damaged"):
  ```sh
  xattr -dr com.apple.quarantine /Applications/CopilotGauge.app
  ```

These steps are good enough for a personal / open-source utility but are friction
for non-technical users. The clean fix is notarization, below.

## Upgrade path: Developer ID + notarization

This removes all Gatekeeper friction. It requires:

- An **Apple Developer Program** membership ($99/yr).
- A **Developer ID Application** certificate (created in Xcode under Settings →
  Accounts → Manage Certificates, or on the Apple Developer portal). This is a
  different certificate type from "Apple Development" / "Mac App Distribution".
- An **app-specific password** for your Apple ID (appleid.apple.com → Sign-In &
  Security → App-Specific Passwords), used by the notary service.
- Your **Team ID** (Apple Developer → Membership).

### 1. Sign with Developer ID + hardened runtime

Notarization requires the **hardened runtime** (`--options runtime`) and a secure
timestamp (included automatically when signing with a real identity):

```sh
codesign --force --deep --timestamp --options runtime \
  --sign "Developer ID Application: Your Name (TEAMID)" \
  CopilotGauge.app
```

> Replace the ad-hoc `codesign --force --deep -s -` line in
> `scripts/make_app.sh` with the above when you have a certificate.

If you later add entitlements (this app currently needs none beyond defaults),
pass them with `--entitlements CopilotGauge.entitlements`.

### 2. Zip and submit to the notary service

`notarytool` (the modern replacement for the retired `altool`, which Apple
stopped accepting on 2023-11-01) needs a zip, not a raw `.app`:

```sh
ditto -c -k --keepParent CopilotGauge.app CopilotGauge.zip

# One-time: store your credentials in the keychain under a profile name.
xcrun notarytool store-credentials "notarytool-profile" \
  --apple-id "you@example.com" \
  --team-id "TEAMID" \
  --password "app-specific-password"

# Submit and block until Apple finishes (usually < a few minutes).
xcrun notarytool submit CopilotGauge.zip \
  --keychain-profile "notarytool-profile" \
  --wait
```

### 3. Staple the ticket

Stapling attaches the notarization ticket to the app so Gatekeeper can verify it
offline:

```sh
xcrun stapler staple CopilotGauge.app
```

Re-zip the **stapled** app for distribution. Verify with:

```sh
spctl --assess --type execute --verbose CopilotGauge.app   # => "accepted, source=Notarized Developer ID"
xcrun stapler validate CopilotGauge.app
```

## Doing it in GitHub Actions

The release workflow (`.github/workflows/release.yml`) currently produces the
ad-hoc build. To notarize in CI, add these **repository secrets** (Settings →
Secrets and variables → Actions):

| Secret | What it is |
|---|---|
| `MACOS_CERTIFICATE` | Base64 of your exported `Developer ID Application` `.p12` (cert + private key). Export from Keychain Access → select both items → "Export 2 items…" → `.p12`; then `base64 -i cert.p12 \| pbcopy`. |
| `MACOS_CERTIFICATE_PWD` | The password you set when exporting the `.p12`. |
| `MACOS_CERTIFICATE_NAME` | Full identity string, e.g. `Developer ID Application: Your Name (TEAMID)`. |
| `MACOS_CI_KEYCHAIN_PWD` | Any strong random string (password for the throwaway CI keychain). |
| `MACOS_NOTARIZATION_APPLE_ID` | Your Apple ID email. |
| `MACOS_NOTARIZATION_TEAM_ID` | Your Team ID. |
| `MACOS_NOTARIZATION_PWD` | The app-specific password. |

Then insert these steps after **Build app** and before **Zip app**:

```yaml
      - name: Import Developer ID certificate
        env:
          MACOS_CERTIFICATE: ${{ secrets.MACOS_CERTIFICATE }}
          MACOS_CERTIFICATE_PWD: ${{ secrets.MACOS_CERTIFICATE_PWD }}
          MACOS_CI_KEYCHAIN_PWD: ${{ secrets.MACOS_CI_KEYCHAIN_PWD }}
        run: |
          echo "$MACOS_CERTIFICATE" | base64 --decode > cert.p12
          security create-keychain -p "$MACOS_CI_KEYCHAIN_PWD" build.keychain
          security default-keychain -s build.keychain
          security unlock-keychain -p "$MACOS_CI_KEYCHAIN_PWD" build.keychain
          security import cert.p12 -k build.keychain \
            -P "$MACOS_CERTIFICATE_PWD" -T /usr/bin/codesign
          security set-key-partition-list -S apple-tool:,apple:,codesign: \
            -s -k "$MACOS_CI_KEYCHAIN_PWD" build.keychain
          rm cert.p12

      - name: Sign
        env:
          MACOS_CERTIFICATE_NAME: ${{ secrets.MACOS_CERTIFICATE_NAME }}
        run: |
          codesign --force --deep --timestamp --options runtime \
            --sign "$MACOS_CERTIFICATE_NAME" CopilotGauge.app

      - name: Notarize and staple
        env:
          APPLE_ID: ${{ secrets.MACOS_NOTARIZATION_APPLE_ID }}
          TEAM_ID: ${{ secrets.MACOS_NOTARIZATION_TEAM_ID }}
          NOTARY_PWD: ${{ secrets.MACOS_NOTARIZATION_PWD }}
        run: |
          ditto -c -k --keepParent CopilotGauge.app notarize.zip
          xcrun notarytool submit notarize.zip \
            --apple-id "$APPLE_ID" --team-id "$TEAM_ID" --password "$NOTARY_PWD" \
            --wait
          xcrun stapler staple CopilotGauge.app
```

(The existing **Zip app** step then re-zips the signed, stapled bundle for the
release — so notarization must run before it.)

When this is in place, drop the Gatekeeper workaround section from
`.github/RELEASE_NOTES_HEADER.md` — downloaders will be able to open the app
with a normal double-click.
