<div align="center">
  <img src="docs/assets/app-icon.png" alt="Teamora App Icon" width="112" height="112" />
  <h1>Teamora</h1>
  <p><strong>A fast, native macOS SwiftUI + WebKit desktop client for Microsoft Teams.</strong></p>
  <p>
    <a href="https://kobenguyent.github.io/Teamora/">Documentation Site</a> •
    <a href="https://kobenguyent.github.io/Teamora/guide.html">Install &amp; User Guide</a> •
    <a href="https://kobenguyent.github.io/Teamora/architecture.html">Architecture</a> •
    <a href="https://github.com/kobenguyent/Teamora/releases">Releases</a>
  </p>
  <p><sub><em>Independent open-source macOS client — not affiliated with, endorsed by, or sponsored by Microsoft Corporation.</em></sub></p>
</div>

---

## Why Teamora?

**Teamora** delivers **100% of Microsoft Teams features** — audio/video calls, screen sharing, corporate SSO/MFA/Passkeys, Channels, Chats, Calendar, OneDrive/SharePoint, Loop, Whiteboard, and Copilot — powered by Apple's native **WebKit** engine and wrapped in a crisp **SwiftUI + AppKit** macOS desktop shell.

### Native macOS Superpowers
- **Isolated Multi-Tenant Workspaces** — Each account (Work v2, Classic, Personal, GCC, Custom URL) runs in its own macOS 14+ `WKWebsiteDataStore(forIdentifier:)`. Switch tenants instantly with `⌥⌘1`–`⌥⌘9` without getting signed out.
- **Memory Saver (Workspace Sleep)** — Put idle tenants to sleep to reclaim RAM while preserving persistent login sessions.
- **Full Calls, Video & Screen Sharing** — Native Camera, Microphone, and Screen Recording permission diagnostics + live toolbar & Menu Bar call controls (`⇧⌘M` Mute, `⇧⌘O` Camera, `⇧⌘E` Raise Hand, `⇧⌘H` Leave).
- **Live Video Call Virtual Backgrounds (`⇧⌘B`)** — Powered natively by Apple Vision's Neural Engine (`VNGeneratePersonSegmentationRequest`) + Metal CoreImage. Switch live between **Soft/Strong Blur**, **6 Designer Studio Scenes**, or **your own custom photos** (PNG/JPEG/HEIC/WebP) with a real-time native camera preview — zero meeting restart required.
- **Automatic Keep Awake** — Detects active Teams calls and prevents MacBook display sleep automatically during meetings and screen shares.
- **Native Notification Center & Dock Badge** — Bridges web notifications into macOS Notification Center with click-to-focus workspace routing, real-time Dock unread badges, and Quiet Hours.
- **Menu Bar Companion & Command Palette (`⌘K`)** — Quick jump (`⌘1`–`⌘6`), `msteams://` deep link support (`⇧⌘J`), native Downloads manager, Focus Mode (`⇧⌘S`), and custom CSS tweaks.
- **SHA-256 Verified Auto-Updater** — Checks GitHub Releases, downloads the Universal `.zip`, verifies `SHA256SUMS.txt` with CryptoKit, cleanly closes Teamora, atomically swaps the bundle, and relaunches.

---

## Install on Your MacBook Pro (No Apple Developer Account Required)

macOS lets you compile, sign, and run native SwiftUI apps locally without a paid Apple Developer Program account:

```bash
git clone https://github.com/kobenguyent/Teamora.git
cd Teamora

# Optional one-time step: creates a free local Keychain code-signing cert ("Teamora Local Dev")
# so macOS remembers Camera, Microphone & Screen Recording permissions across rebuilds
make cert

# Compiles release binary, generates .icns icon, signs, strips quarantine, installs to /Applications
make install
```

### Installing Prebuilt GitHub Release Artifacts
Download `Teamora-x.y.z-macOS-universal.dmg` from [GitHub Releases](https://github.com/kobenguyent/Teamora/releases/latest), drag `Teamora.app` into `/Applications`, and clear Gatekeeper quarantine once:

```bash
xattr -cr /Applications/Teamora.app
open /Applications/Teamora.app
```

After first launch, use **Teamora → Check for Updates…** to download and install new releases automatically.

---

## Developer Commands & Auto-Release Workflow

```bash
make build              # Debug SwiftPM build
make test               # Run XCTest unit test suite (TeamoraCoreTests)
make run                # Launch directly via SwiftPM
make package            # Build native .app, .zip, .dmg & SHA256SUMS.txt
make package-universal  # Build Universal (arm64 + x86_64) distribution artifacts
make release-dry        # Preview next SemVer version & Markdown changelog
make release            # Run tests, tag vX.Y.Z, and push to trigger GitHub Release
```

### Automated GitHub Actions Pipelines
| Workflow | Trigger | What It Does |
|---|---|---|
| [`.github/workflows/ci.yml`](.github/workflows/ci.yml) | Push / PR to `main` | Runs `swift test`, builds `.app`/`.zip`/`.dmg`, verifies `codesign` & SHA-256 |
| [`.github/workflows/auto-release.yml`](.github/workflows/auto-release.yml) | Push to `main` or manual dispatch | Analyzes Conventional Commits (`feat:` → minor, `fix:` → patch, `feat!:` → major), creates tag `vX.Y.Z`, and triggers `release.yml` |
| [`.github/workflows/release.yml`](.github/workflows/release.yml) | Tag `v*.*.*` / `workflow_call` | Builds Universal macOS (`arm64` + `x86_64`) `.dmg`, `.zip`, `SHA256SUMS.txt` and publishes the GitHub Release |
| [`.github/workflows/pages.yml`](.github/workflows/pages.yml) | Push to `main` (`docs/**`) | Deploys the responsive documentation site to GitHub Pages |

---

## Requirements
- **macOS 14.0 (Sonoma) or later** (Apple Silicon & Intel Universal)
- **Swift 5.9+** (for local source builds)

## Disclaimer & Trademark Notice
**Teamora** is an independent, community-developed open-source macOS application. It is **not affiliated with, associated with, authorized, endorsed by, sponsored by, or in any way officially connected with Microsoft Corporation** or any of its subsidiaries or affiliates.

"Microsoft", "Microsoft Teams", and related product names, icons, and trademarks are registered trademarks or trademarks of Microsoft Corporation. Teamora connects directly to Microsoft's official Teams web application inside Apple's native WebKit engine.

## License
MIT © 2026 [kobenguyent](https://github.com/kobenguyent)
