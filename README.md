# TickTick Float

A lightweight, native macOS SwiftUI floating widget that keeps your **TickTick** Today & overdue tasks always on top—with **zero** Screen Recording or Accessibility permissions required.

## Features
- **Always on Top:** Uses native `NSWindow.Level.floating` across all Spaces, with a one-click pin toggle.
- **Today & Overdue Tasks:** Fetches incomplete tasks due today or earlier via TickTick's Open API (`https://api.ticktick.com/open/v1`).
- **Quick Actions:**
  - Click the circle next to a task to mark it complete directly via API.
  - Click any task title (or the top-right open button) to bring **TickTick.app** to the front.
- **Auto-Refresh:** Syncs every 10 minutes, plus a manual refresh button.
- **Themes & Custom Colors:** Switch between **System**, **Dark**, **Light**, **Warm**, **Midnight**, or **Custom** (with a native macOS color picker and opacity slider).

## Requirements
- macOS 13.0+
- Xcode Command Line Tools (`swiftc`)
- A TickTick Personal API Token (from **TickTick Web → Settings → Account → API Token**)

## Build & Run

```bash
chmod +x build.sh
./build.sh
open TickTickFloat.app
```

You can also drag `TickTickFloat.app` into your **Applications** folder after building.

## Project Structure
- `Sources/TickTickFloat/TickTickClient.swift` — TickTick Open API client and task models
- `Sources/TickTickFloat/TickTickFloatApp.swift` — Floating SwiftUI window, theme settings, and UI
- `Info.plist` — macOS app bundle metadata
- `build.sh` — Compiles the Swift sources into `TickTickFloat.app`
