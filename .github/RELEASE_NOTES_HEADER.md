## Install

1. Download `CopilotGauge-<version>.zip` below and unzip it.
2. Move `CopilotGauge.app` to `/Applications`.
3. This build is **ad-hoc signed** (not notarized by Apple), so macOS Gatekeeper
   will block it on first launch. To open it the first time:
   - **Right-click** (or Control-click) the app → **Open** → **Open** in the
     dialog. macOS remembers your choice for subsequent launches.
   - If macOS says the app "is damaged and can't be opened" (the quarantine
     flag on a downloaded unsigned app), clear it once with:
     ```sh
     xattr -dr com.apple.quarantine /Applications/CopilotGauge.app
     ```

See [docs/DISTRIBUTION.md](https://github.com/max31000/CopilotGauge/blob/main/docs/DISTRIBUTION.md)
for why this happens and how it would change with Apple notarization.

---
