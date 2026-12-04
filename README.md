```text
   ███████╗██╗██╗  ██╗    ███╗   ███╗ ██████╗ ███╗   ██╗██╗████████╗ ██████╗ ██████╗
   ██╔════╝██║██║  ██║    ████╗ ████║██╔═══██╗████╗  ██║██║╚══██╔══╝██╔═══██╗██╔══██╗
   ███████╗██║███████║    ██╔████╔██║██║   ██║██╔██╗ ██║██║   ██║   ██║   ██║██████╔╝
   ╚════██║██║██╔══██║    ██║╚██╔╝██║██║   ██║██║╚██╗██║██║   ██║   ██║   ██║██╔══██╗
   ███████║██║██║  ██║    ██║ ╚═╝ ██║╚██████╔╝██║ ╚████║██║   ██║   ╚██████╔╝██║  ██║
   ╚══════╝╚═╝╚═╝  ╚═╝    ╚═╝     ╚═╝ ╚═════╝ ╚═╝  ╚═══╝╚═╝   ╚═╝    ╚═════╝ ╚═╝  ╚═╝
                macOS Status Bar App  •  Smart India Hackathon Update Watcher
```

[![Latest Release](https://img.shields.io/github/v/release/ArjunaAyush/SIHMonitor?label=Latest%20Release&style=for-the-badge)](https://github.com/ArjunaAyush/SIHMonitor/releases/latest)
[![Download DMG](https://img.shields.io/badge/Download-SIH--Monitor.dmg-blue?style=for-the-badge&logo=apple)](https://github.com/ArjunaAyush/SIHMonitor/releases/latest/download/SIH-Monitor.dmg)

> **Pinned Release:** Always grab the newest build from [Latest Release (`SIH-Monitor.dmg`)](https://github.com/ArjunaAyush/SIHMonitor/releases/latest).

A lightweight, native macOS menu bar app (`LSUIElement`) that watches [`https://www.sih.gov.in/`](https://www.sih.gov.in/) in the background and tells you **when the Smart India Hackathon (SIH) website was last updated** — so you don't have to manually refresh the portal every day while waiting for results.

---

## Screenshots

| Overview (Live Status & Ticker) | Changes (Result Alert & Diffs) | Settings (Schedule & Targets) |
| :---: | :---: | :---: |
| ![SIH Monitor Overview](docs/screenshots/overview.png) | ![SIH Monitor Changes](docs/screenshots/changes.png) | ![SIH Monitor Settings](docs/screenshots/settings.png) |

---

## Why This Exists & How It Works

Dynamic pages on `sih.gov.in` run on Laravel with `Cache-Control: no-cache, private` — meaning they return **no `Last-Modified` or `ETag` headers** and rotate CSRF tokens (`<meta name="csrf-token">`, `_token` inputs) on every request. A naive HTTP poller either misses updates or fires false alarms on every check.

**SIH Monitor** solves this with a multi-layer detection pipeline:

### Process Flow

```mermaid
flowchart TD
    A["Trigger: Launch / Timer / Wake from Sleep / Manual (⌘R)"] --> B["GET https://www.sih.gov.in/"]
    B --> C["Strip HTML comments & rotating Laravel CSRF tokens"]
    C --> D["Compute SHA-256 fingerprint + extract marquee, banners & links"]
    D --> E["Concurrent HEAD probes on static assets (robots.txt, banners, CSS/JS, PDFs)"]
    D --> F["Concurrent checks on /sih2026PS, /signin, custom URLs & 2026 result routes"]

    E --> G{"Newer server Last-Modified?"}
    F --> H{"404 → 200/302 or content hash changed?"}
    D --> I{"Normalized homepage hash changed?"}

    G -- Yes --> J["Build ChangeEvent + diff summary"]
    H -- Yes --> J
    I -- Yes --> J

    G -- No --> K["Keep baseline / update Last Checked"]
    H -- No --> K
    I -- No --> K

    J --> L{"Matches priority keywords?\n(result, shortlist, screening, finale...)"}
    L -- Yes --> M["macOS Time-Sensitive Notification + SIH · New! badge"]
    L -- No --> N["macOS Standard Notification + SIH · New! badge"]
```

### Key Capabilities

- **Menu Bar Timestamp at a Glance**: Shows `SIH · 18 Nov` normally (from `sih.gov.in` server asset timestamps) and switches to `SIH · New!` when a live update is detected. Customizable between **Icon + Date**, **Icon + Relative Age**, or **Icon Only**.
- **Two Honest Timestamps**:
  - **Last Website Update (Live)**: Exact timestamp and diff summary when any monitored page, announcement, banner, or route changes.
  - **Server Assets Modified**: Probes static SIH files via `HEAD` requests to show the newest server-side `Last-Modified` date immediately on first launch.
- **Live Ticker & Banner Reader**: View the active `<marquee>` announcements and 2026 carousel banners right inside the popover.
- **2026 Result Route Probing**: Continuously probes `/sih2026-screening-result`, `/screeningresult`, `/sih2026`, `/sih2026-prescreening-result`, and `/sih2026/sih2026-grand-finale-result` and alerts immediately if any goes live (`404` → `200`/`302`).
- **Team / PS ID Scanner (HTML & PDF)**: Save your Team ID, Team Name, College Name, and up to 2 Problem Statement IDs in Settings — SIH Monitor automatically scans new result pages and linked PDFs (via `PDFKit`) and flags **`TEAM MATCH`** when your team appears.
- **Result-Day Traffic Resilience**: Automatically retries with exponential backoff (`60s` → `120s` → `240s`) if `sih.gov.in` is overloaded (`502`/`503`/`504` or timeouts) instead of waiting for the next full interval.
- **Copy Update for Teammates**: One-click **Copy Update** button on every change card formats a ready-to-paste WhatsApp/Discord alert for your team.
- **Wake-from-Sleep Catchup**: Automatically runs a fresh check when your MacBook wakes from sleep.

---

## Installation Guide

### Option 1: Download Pre-Built `.dmg` (Easiest — No Xcode Required)

1. Download **`SIH-Monitor.dmg`** from the [GitHub Releases](https://github.com/ArjunaAyush/SIHMonitor/releases) page and double-click it to mount.
2. Run the included installer script in **Terminal** (this copies the app to `/Applications`, clears macOS's internet quarantine flag so Gatekeeper won't block it, and launches the app):
   ```bash
   bash "/Volumes/SIH Monitor/Install SIH Monitor.command"
   ```
   > **Why run the script?** Because the app is ad-hoc signed rather than Apple-notarized, dragging it directly from a downloaded `.dmg` triggers macOS's *"cannot be opened because Apple cannot check it for malicious software"* warning. Running `Install SIH Monitor.command` clears `com.apple.quarantine` and sets it up cleanly in one step.

### Option 2: Build from Source & Install to `/Applications`

Prerequisites: **macOS 14.0+** and **Xcode Command Line Tools** (`xcode-select --install`).

```bash
# 1. Clone the repository
git clone https://github.com/ArjunaAyush/SIHMonitor.git
cd SIHMonitor

# 2. Build the release .app bundle and install to /Applications
chmod +x scripts/build-app.sh
./scripts/build-app.sh --install

# 3. Launch SIH Monitor
open "/Applications/SIH Monitor.app"
```

To build a distributable `.dmg` locally:

```bash
chmod +x scripts/build-dmg.sh
./scripts/build-dmg.sh
# Output: build/SIH-Monitor.dmg
```

---

## First-Time Setup

1. Look for **`SIH · <date>`** in the top-right macOS menu bar.
2. Click it to open the popover, then switch to **Settings**:
   - **Check Interval**: Default is **Every 15 min** (options: `5 min`, `15 min`, `30 min`, `1 hour`, `6 hours`, or `Manual only`).
   - **Notifications**: Allow notifications when macOS prompts, or click **Send Test Notification** to verify banners and sounds.
   - **Priority Keywords**: Customize comma-separated keywords (`result, shortlist, screening, batch, nodal, finale, winner, merit`) and optionally enable **Only notify for priority keywords**.
   - **Custom Watch URLs**: Add any extra SIH, nodal center, or SPOC URLs you want to monitor alongside the built-in targets.
   - **Launch at Login**: Toggle on to start SIH Monitor automatically when you log in (`SMAppService.mainApp` — works when running from `SIH Monitor.app`).

---

## Updating & Uninstalling

### Update to the Latest Version

```bash
cd SIHMonitor
pkill -x SIHMonitorApp || true
git pull
./scripts/build-app.sh --install
open "/Applications/SIH Monitor.app"
```

### Uninstall

```bash
pkill -x SIHMonitorApp || true
rm -rf "/Applications/SIH Monitor.app"
rm -rf "$HOME/Library/Application Support/SIHMonitor"
```

---

## Running Tests

The core HTML normalizer, diff engine, persistence store, and check service are covered by Swift Testing unit tests:

```bash
chmod +x scripts/test.sh
./scripts/test.sh
```

> `scripts/test.sh` uses `swift test` directly when Xcode is installed, or automatically passes the Command Line Tools `Testing.framework` paths when only Command Line Tools are present.

---

## Project Structure

```text
SIHMonitor/
├── Package.swift
├── docs/
│   └── screenshots/          # App UI screenshots (overview, changes, settings)
├── Sources/
│   ├── SIHMonitorCore/       # Nonisolated Swift 6 library: HTML analyzer, HTTP check service, models, JSON store
│   └── SIHMonitorApp/        # @MainActor SwiftUI MenuBarExtra app, notifications, Launch at Login
├── Tests/
│   └── SIHMonitorCoreTests/  # Swift Testing unit & mock HTTP lifecycle tests
└── scripts/
    ├── build-app.sh          # Release build, icon generator, Info.plist, codesign & /Applications installer
    └── test.sh               # Runs Swift Testing suite (Xcode or Command Line Tools)
```

---

## Persistence & Diagnostics

- **State & Preferences**: Stored as ISO-8601 JSON in `~/Library/Application Support/SIHMonitor/` (`state.json` and `preferences.json`).
- **Logs**: Uses Apple's unified logging (`OSLog`) under subsystem `com.ayush.SIHMonitor`. Stream live logs with:
  ```bash
  log stream --predicate 'subsystem == "com.ayush.SIHMonitor"' --level info
  ```
