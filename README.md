# SIH Monitor — macOS Status Bar App

A native, lightweight macOS menu bar app (`LSUIElement`) that watches [`https://www.sih.gov.in/`](https://www.sih.gov.in/) in the background and tells you **when the Smart India Hackathon (SIH) website was last updated** — so you don't have to refresh it every day while waiting for results.

---

## Features

- **Menu Bar Timestamp at a Glance**: Displays `SIH · 18 Nov` (or `SIH · New!` when an update is detected) right in your macOS menu bar. Choose between **Icon + Date**, **Icon + Relative Age**, or **Icon Only**.
- **Accurate Laravel Change Detection**: `sih.gov.in` returns `Cache-Control: no-cache, private` with rotating CSRF tokens on every request. SIH Monitor strips dynamic `_token` / `csrf-token` values and HTML comments before hashing, eliminating false positives.
- **Two Clear Timestamps**:
  - **Last Website Update (Live)**: Exact timestamp and diff summary when any monitored page, announcement, banner, or route changes.
  - **Server Assets Last-Modified**: Probes static SIH assets (`robots.txt`, banners, CSS/JS, PDFs) via `HEAD` requests to surface the newest server-side `Last-Modified` date immediately on first launch.
- **Live Homepage Announcements & Banners**: Read the current `<marquee>` ticker notices and active 2026 carousel banners directly inside the popover without opening a browser.
- **Multi-Target & Result Route Probing**:
  - SIH Homepage (`https://www.sih.gov.in/`)
  - SIH 2026 Problem Statements (`https://www.sih.gov.in/sih2026PS`)
  - SIH Login Portal (`https://www.sih.gov.in/signin`)
  - Candidate 2026 Result URLs (`/sih2026-screening-result`, `/screeningresult`, `/sih2026`, `/sih2026-prescreening-result`, `/sih2026/sih2026-grand-finale-result`) — alerts immediately if any switches from `404` to `200`/`302`.
  - Plus any **custom URLs** you add in Settings.
- **Native macOS Notifications**: Sends banner + sound notifications on updates (with Time Sensitive priority when keywords like `result`, `shortlist`, `screening`, `nodal`, `finale`, `winner`, or `batch` appear).
- **Wake-from-Sleep Catchup & Launch at Login**: Automatically checks when your Mac wakes from sleep and supports macOS **Launch at Login** (`SMAppService`).

---

## Requirements

- **macOS 14.0 (Sonoma)** or later
- **Swift 6.2+** / Xcode Command Line Tools (`xcode-select --install`) — no full Xcode installation required

---

## Installation

### 1. Clone the repository

```bash
git clone https://github.com/ArjunaAyush/SIHMonitor.git
cd SIHMonitor
```

### 2. Build the `.app` bundle

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
```

This compiles `SIHMonitorApp` in release mode, generates `AppIcon.icns`, packages `build/SIH Monitor.app` (`LSUIElement = true`), and ad-hoc signs the bundle.

### 3. Install to `/Applications` (recommended)

```bash
./scripts/build-app.sh --install
open "/Applications/SIH Monitor.app"
```

Or launch directly from the local `build/` folder without copying:

```bash
open "build/SIH Monitor.app"
```

---

## First-Time Setup

1. Look for **`SIH · <date>`** in the top-right macOS menu bar.
2. Click it to open the popover, then open **Settings**:
   - **Check Interval**: Default is every **15 minutes** (options: 5 min, 15 min, 30 min, 1 hour, 6 hours, or Manual).
   - **Notifications**: Allow notifications when prompted, or click **Send Test Notification** to verify.
   - **Launch at Login**: Toggle on if you want SIH Monitor to start automatically when you log in to your Mac (requires running from `SIH Monitor.app`).

---

## Running Tests

```bash
./scripts/test.sh
```

(Uses `swift test` with Xcode, or automatically passes the Command Line Tools `Testing.framework` paths if full Xcode is not installed.)

---

## Project Structure

```text
SIHMonitor/
├── Package.swift
├── Sources/
│   ├── SIHMonitorCore/       # Nonisolated Swift 6 library: HTML analyzer, HTTP check service, models, JSON store
│   └── SIHMonitorApp/        # @MainActor SwiftUI MenuBarExtra app, notifications, Launch at Login
├── Tests/
│   └── SIHMonitorCoreTests/  # Unit & mock HTTP lifecycle tests
└── scripts/
    ├── build-app.sh          # Release build, icon generator, Info.plist, codesign & /Applications installer
    └── test.sh               # Runs Swift Testing suite (Xcode or Command Line Tools)
```

---

## Persistence & Logs

- State & preferences are stored in `~/Library/Application Support/SIHMonitor/` (`state.json` and `preferences.json`).
- Logs use Apple's unified logging (`OSLog`) under subsystem `com.ayush.SIHMonitor`.
