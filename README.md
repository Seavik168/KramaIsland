<div align="center">
  <img src="docs/assets/icon.png" width="132" height="132" alt="KramaIsland Logo" />
  <h1>KramaIsland</h1>
  <p><strong>A native, 120 fps Dynamic Island for macOS — media, volume, window tiling, notifications, clipboard &amp; launcher in one seamless obsidian surface.</strong></p>

  <p>
    <a href="https://github.com/Seavik2142/KramaIsland/releases"><img src="https://img.shields.io/badge/version-1.6.29-0A84FF?style=flat-square" alt="Version 1.6.29" /></a>
    <img src="https://img.shields.io/badge/macOS-13.0%2B-111827?style=flat-square&logo=apple&logoColor=white" alt="macOS 13+" />
    <img src="https://img.shields.io/badge/architecture-Apple%20Silicon-111827?style=flat-square" alt="Apple Silicon" />
    <img src="https://img.shields.io/badge/Swift-6.2%2B-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.2+" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-30D158?style=flat-square" alt="MIT License" /></a>
  </p>

  <p>
    <a href="https://github.com/Seavik2142/KramaIsland/releases/latest/download/KramaIsland.dmg"><strong>Download KramaIsland.dmg</strong></a>
    &nbsp;·&nbsp;
    <a href="https://github.com/Seavik2142/KramaIsland/releases">Releases</a>
    &nbsp;·&nbsp;
    <a href="https://seavik2142.github.io/KramaIsland/">Website</a>
    &nbsp;·&nbsp;
    <a href="https://github.com/Seavik2142/KramaIsland/issues">Report an Issue</a>
  </p>

  <p><sub>Created and maintained by <a href="https://github.com/Seavik2142"><strong>Mao Seavik</strong></a> · Pure Swift, SwiftUI &amp; AppKit · No account required</sub></p>
</div>

<br />

<div align="center">
  <img src="docs/assets/workspace-home.png" width="1080" alt="KramaIsland with Now Playing, System Monitor, Focus Timer, Tasks and a five-tab dock" />
</div>

---

## Overview

**KramaIsland** turns your MacBook's notch — or the top bezel of any external display — into a true-black, fluid **Dynamic Island** that stays invisible while idle and expands smoothly when you need it.

Built from scratch in **Swift, SwiftUI, AppKit, and CoreAudio** with [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) for the embedded terminal, KramaIsland uses a fixed-size transparent click-through `NSPanel` and GPU-composited spring physics so hover, volume, notifications, and workspace controls stay responsive at **120 fps** with minimal CPU impact.

---

## Home, Widgets & Teleprompter

Hover to preview Home without taking keyboard focus. Click to keep it open. The dock opens **Home, Music, Calendar, Shelf and Agents**. Use **…** at the upper right or right-click the island for Controls, Notes, Tasks, Inbox, Terminal, settings and widget editing. Escape closes the panel outside the terminal.

- **Home** starts with Now Playing, System Monitor, Focus Timer and Tasks. **Edit Widgets** supports dragging and arrow buttons. Choose from 13 widgets, including Shortcuts, Clipboard, Messages and Camera Mirror. **Reset** restores the default arrangement and keeps your data.
- **Music** opens a player or website when idle. During playback, scrub the track, switch sources or click the cover to open the player. Hover over the cover on the closed island for track information. Hover over the bars and click to pause or resume. Music also offers audio output, player volume for Music, Spotify and VLC, the next five Apple Music playlist entries and timed lyrics from a local LRC file.
- **System Monitor** shows CPU usage and estimated memory use. Click a chart to open Activity Monitor.
- **Focus Timer** remembers separate Focus and Break durations. Click the time for presets or drag the ruler from 1 to 60 minutes. The speaker toggles the chime. The stopwatch button starts a separate count. Right-click the stopwatch for lap times. Repeat a finished countdown from its alert.
- **Calendar** pairs the agenda with the selected month on wide panels. Select a day to view its events. Click the month heading to return to today. With Calendar access, use **+** to save a new event to your default calendar.
- **Shelf** accepts dropped files, folders and images. Right-click a file to pin it across launches. Locate a missing item to update its reference. The history button reveals recent files, apps and clipboard tools. Removing a reference leaves the file on disk. **Pocket** keeps a separate copy in Downloads. **Convert** exports a new file. Right-click for Quick Look or to run a pinned Shortcut with the file.
- **Agents** automatically discovers and connects local **Codex**, **Claude Code**, and **Gemini CLI** configs while preserving existing settings and third-party hooks (with one-time `.kramaisland.bak` backups), showing live tool/project activity, 7-day charts, and optional Touch ID permission review. See [setup and data handling](architecture/workspace-review.md#agents).
- **Tasks** supports adding, renaming, checking off and reopening items. **Quick Notes** supports Markdown, inline editing on Home and the floating script prompter. Choose **Prompt** in a note for speed, mirror and voice following. The microphone in the note editor lets you review dictation before adding it.
- **Terminal** opens with ⌘9. Click **Start** for a local zsh session that stays available when you switch tabs.
- **Inbox** can hand a draft to Messages. Choose recipients and send from the macOS composer.

In **Settings ▸ General**, choose the opening tab, hover timing, glass appearance, dock labels or full dock. Optional global ⌃⌘0–9 shortcuts use the existing keyboard permission. With **Swipe gestures** on, swipe horizontally on the dock to switch tabs, on the closed player to change tracks or on a notification to dismiss it. The **Strip** size fits the default widgets in a single row on wide screens. **Compact** uses two rows.

[Workspace review and test instructions](architecture/workspace-review.md) · [Earlier Home review](architecture/home-audit.md)

## Key Features

### macOS 27.3+ / 27.3.1 Support, Live Activities & Siri AI Skills

- **Interactive Timer & Downloads Live Activities** — Start a timer from the Shade, launcher, or Siri to show an interactive countdown with native **Pause/Resume** and **Stop** controls (`LiveActivityIntent`) right inside the macOS 27.3+ system Dynamic Island or menu bar. Active `~/Downloads` transfers also mirror as a live progress Live Activity. Quiet Mode hides both automatically; toggle individually under **Settings ▸ Modules**.
- **Native App Intents & Siri AI App Skills (`Skills.skillsc`)** — Exposes 9 `@AppIntent(.tool)` tools and Apple Shortcuts phrases (`StartTimerIntent`, `SetQuietModeIntent`, `SetKeepAwakeIntent`, `LockWithPrivacyShieldIntent`, `RunSecurityScanIntent`, `TileWindowsIntent`, `PostCustomIslandActivityIntent`, and timer controls) paired with compiled Siri AI `SKILL.md` workflows (`focus-session`, `privacy-and-security`, `workspace-control`).
- **iPhone Mirroring & Continuity Notifications** — Recognizes mirrored iOS notifications (`com.apple.ScreenContinuity` / Continuity alerts), displays an `iPhone` source tag and corner badge in Dynamic Island banners and Inbox rows, and launches **iPhone Mirroring** in one click when an iOS app isn't installed on Mac.
- **Adaptive Island Position** — Under **Settings ▸ Visibility**, Automatic places the panel below the menu bar on built-in multi-touch displays and at the top edge elsewhere. Choose **Below menu bar** or **Top edge** to override this on all selected displays.
- **Per-App Permissions** — Choose the apps KramaIsland can tile in **System Settings ▸ Privacy & Security ▸ System & App Protection Override**. Live banners use access to Notification Center. Global key interception and notification history have separate checks. Existing grants stay in place on macOS 27.3 / 27.3.1+.

### Dynamic Island & Multi-Display
- **Bezel-Matched Surface** — Measures the real physical notch from `NSScreen` with smooth concave top shoulders, balanced 34 pt live ears on notched MacBooks, and a unified compact Dynamic Island pill on non-notch and external monitors.
- **Full Horizontal & Vertical Sizing** — Customize the open island width (`360–1024 pt`), vertical height (`220–860 pt`), and compact bar extra width/height in **Settings ▸ General ▸ Dynamic Island Size** (with presets and real-time **Live Preview**), or drag the Shade's bottom-right corner grip directly.
- **120 fps Zero-Lag Hover** — Instant hover readout with clock, Mic/Camera/Focus/Awake indicators, battery badge, active timer, upcoming calendar meeting, and Now Playing.
- **All Connected Displays & Auto Full-Screen Video Hiding** — Runs simultaneously on **All Displays** (built-in MacBook notch + external monitors), **Follow Cursor**, or any pinned monitor, and automatically hides per-display whenever you play full-screen videos (YouTube, Safari, Chrome, VLC, IINA, QuickTime).
- **Zero-Lag AirDrop & File Shelf** — Drag any file, folder, or browser image toward the top-center of any display to magnetically open side-by-side **AirDrop | File Shelf** drop zones with pre-warmed native macOS AirDrop, instant O(1) drag-out, and an always-accessible Shade card.
- **Automatic Update Alerts & 1-Click In-Place Updates** — Lightweight ETag checks on launch, wake, and every 2 hours notify users via an interactive Dynamic Island HUD, native Update Alert sheet with release notes, and Menu Bar badge — then download, verify the signing certificate (preserving macOS permissions), swap in place, and relaunch.

### Native CoreAudio Volume HUD (Replaces macOS Volume Overlay)
- **Zero-Latency Volume Control** — Powered directly by CoreAudio / AudioToolbox listeners rather than AppleScript polling.
- **Native OSD Replacement** — Intercepts hardware **Volume Up**, **Volume Down**, and **Mute** keys via `CGEventTap` so macOS never shows its default volume popup while KramaIsland is active.
- **Interactive 120 fps HUD** — Displays active output device icon & name (MacBook Pro Speakers, AirPods Pro, Headphones, etc.), click-to-mute speaker badge, spring-interpolated scrub bar, elastic 0%/100% limit bounce, and `⌥⇧` fine 1/64-step precision.

### Windows 11-Style Snap Layouts & Custom Project Grid (`Rows × Columns`)
- **Custom Project Grid (`1–4 Rows × 1–4 Columns`)** — Configure your exact `Rows × Columns` workspace grid in **Settings ▸ General** (with live miniature preview & presets like `1×2`, `1×3`, `2×2`, `2×3`, `3×2`, `3×3`) or expand the Shade's `R×C` chip for an interactive clickable cell map (`R1·C1`, `R1·C2`, …) and inline steppers.
- **Multi-App & Multi-Window Tiling** — One-click **2-App Split (50/50)**, **Focus Split (2/3 + 1/3)**, **3-Column**, and custom **`R×C` Project Grid** (`⌃⌥G`) tiling across both multiple apps and multiple windows of the same app, with configurable gap spacing (`0 pt`, `6 pt`, `12 pt`).
- **Accessible Everywhere** — Trigger from the Shade, Menu Bar **Window Layout** submenu, `⌥ Space` Launcher, or global `⌃⌥` keyboard shortcuts.

### Universal Now Playing
- **Works Across Every Platform** — Native system Now Playing feed (`MediaRemoteAdapter`) for Apple Music, TV, Podcasts, QuickTime, IINA, plus direct scripting for Spotify, VLC, Safari, and all Chromium browsers (Chrome, Brave, Edge, Arc, Vivaldi, Opera, Dia, Comet).
- **Rich Platform Awareness** — Detects streaming platforms (YouTube, YouTube Music, Spotify Web, SoundCloud, Twitch, Netflix, etc.), extracts dominant album-art color tint washes, lists multiple active streams as switchable chips, and jumps straight to the playing browser tab.

### Productivity & Utilities
- **Universal Notification Center & Native Banner Takeover** — Dual-engine capture (Notification Center SQLite/WAL + Live `NotificationCenterUI` Accessibility observer) mirrors alerts from all apps and browsers, automatically closes macOS's original top-right banners so only KramaIsland shows, detects 2FA/OTP verification codes with one-click Copy, extracts meeting links (`Join Meeting`), queues alert bursts (`+N`), and organizes alerts into a filterable, collapsible grouped Shade with per-app mute and privacy body redaction.
- **Boot-Session Clipboard History** — Tracks your recent copied text with source app icons, skips password-manager concealed/transient items, persists across app restarts within the current boot (`kern.boottime`), and **automatically wipes history and pasteboard on shutdown/restart**.
- **Raycast-Style Launcher (`⌥ Space`)** — Fuzzy app search with frequency ranking, Spotlight file search, safe recursive-descent calculator, unit converter (`5 km to mi`, `100 f in c`), clipboard search (`clip`), and system quick actions.
- **Calendar, Local Weather, Pomodoro Timer, File Shelf, Quick Notes & Camera Mirror** — One-click Join buttons for Zoom/Meet/Teams/Webex, permission-gated local forecast, countdown ring in the notch ears, drag-and-drop File Shelf with AirDrop, locally stored Quick Notes (`⌃⌥N`), and instant Camera Mirror check before meetings.
- **Live Activities** — Charger plug/unplug & low-battery alerts (20/10/5%), AirPods/Bluetooth connect alerts with L/R/Case battery, active `~/Downloads` progress ring, and Shortcuts custom activities via JSON.

### Face Scan

Open **Settings ▸ Face Scan ▸ Set Up Face Scan**. Verify with macOS to start the camera. With just your face in view, look ahead, turn slightly to either side, then look back. Verify again to save the profile in Keychain. KramaIsland stores measurements and image feature prints without saving camera photos or video.

Profiles created before guided setup need to be replaced once. Canceling setup leaves the existing profile untouched. Use **Reset** to erase it after macOS verification.

For everyday scans, look at the camera and hold still briefly. **Require a mouth gesture** adds an optional movement check. A photo or recording may fool a camera check. A match opens the requested Privacy Shield or protected Shade items immediately, and **Settings ▸ Face Scan ▸ Re-lock private items** lets you keep protected Shade tabs unlocked for `15 min` (default), `5 min`, `Every close`, or `Until Mac locks`. After a manual lock, choose **Scan Face** to start. Touch ID or your Mac password remains available as an alternative. Use the macOS Lock Screen to lock the whole Mac.

### Privacy-First Architecture & Very High Security Guard
- **100% On-Device Security Guard (`Very High` Level)** — Real-time `~/Downloads` and `~/Library/Caches` malware drop watchers, **Deep Hidden Files & Patched Apps Scanner** (dot-executables, macOS `chflags UF_HIDDEN` stealth items, cracked/dylib-injected apps, `CorePatch` leftovers, `/Library/PrivilegedHelperTools`, and Browser `NativeMessagingHosts`), native Apple `Security.framework` code-signature & fake Apple app detection (`Finder.app` / `com.apple.*` impersonators), Background Task Management (`sfltool dumpbtm`) and `LaunchAgents`/`LaunchDaemons` persistence guard, `setuid`-root privilege escalation detection, Chrome/Chromium remote-debugging port (`9222`) cookie-theft guard, active remote-control/RAT alerts (SSH, VNC, AnyDesk, TeamViewer, RustDesk), drag-to-notch **Scan File**, one-click **Stop Process** / **Move to Trash**, and a **10-point macOS Security Posture** dashboard in **Settings ▸ Security**.
- **Local storage** — Notes and tasks stay in Application Support on this Mac. Optional forecasts use Open-Meteo and update checks contact GitHub.
- **Privacy & Permissions Dashboard** — Review macOS permissions, disable automatic update checks, hide notification previews, set clipboard expiry and confirm before clearing local data.

---

## Installation

### Download DMG (Recommended)
1. Download **[KramaIsland.dmg](https://github.com/Seavik2142/KramaIsland/releases/latest/download/KramaIsland.dmg)** and drag **KramaIsland** into **Applications**.
2. **First Launch (Gatekeeper):** Because KramaIsland is free, open source, and signed with the project's stable local certificate rather than a paid notarized Developer ID, macOS will ask you to confirm the first launch once:
   - **macOS 15+:** Click **Done**, then open **System Settings ▸ Privacy & Security**, scroll to *"KramaIsland was blocked"*, and click **Open Anyway**.
   - **macOS 13–14:** Right-click `KramaIsland.app` in Applications ▸ **Open**.
   - **Terminal alternative:**
     ```bash
     xattr -dr com.apple.quarantine /Applications/KramaIsland.app
     ```
3. **Grant Permissions You Want to Use:** Open **KramaIsland Settings ▸ Privacy** for one-click status checks and direct links to System Settings.
4. **Automatic Update Alerts:** Whenever a new release is published to [GitHub Releases](https://github.com/Seavik2142/KramaIsland/releases), KramaIsland alerts you in the Dynamic Island and with a clean Update Alert window — click **Update & Relaunch** to install in place while keeping all macOS permissions.

### Build & Run from Source

Requires **macOS 13+** and **Xcode 26+ / Swift 6.2+** on Apple Silicon.

```bash
git clone https://github.com/Seavik2142/KramaIsland.git
cd KramaIsland
swift run
```

For native Live Activities, build the app bundle with Xcode 27.3 or later. A bare `swift run` uses the in-app timer. The host still targets macOS 13, and only the WidgetKit extension requires macOS 27.3.

```bash
scripts/make-dmg.sh 1.6.29 --app-only   # prints the signed app path under .build
```

To build a signed `.app` bundle and distributable `.dmg`:

```bash
scripts/signing-identity.sh   # one-time setup: creates stable "KramaIsland Developer" cert
scripts/make-dmg.sh 1.6.29    # builds dist/KramaIsland.app and dist/KramaIsland.dmg
```

To publish a new release so every user automatically receives an update alert:

```bash
scripts/release.sh 1.6.29      # builds, signs, pushes, and publishes GitHub Release with DMG
```

For a new version, use a Git signing key registered with the publishing account on GitHub. After merging each repository’s release commit, run the app repository’s `scripts/sign-release-tag.sh vX.Y.Z <merge-commit>` from that checkout. The helper accepts a tag once GitHub verifies its signature and target. Use `gh release create --verify-tag` when publishing manually.


> **Tip:** To regenerate the app icon assets from `Resources/AppIcon-artwork.jpg`:
> ```bash
> swift scripts/icon.swift dist/AppIcon.iconset && iconutil -c icns dist/AppIcon.iconset -o Resources/AppIcon.icns
> ```

---

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌥ Space` | Open / close the KramaIsland Launcher *(configurable)* |
| `⌘ 0` / `1` / `2` / `3` | Home, Controls, Shelf or Notes while the island is open |
| `⌘ 4` / `5` / `6` | Inbox, Calendar or Tasks while the island is open |
| `⌘ 7` / `8` | Music or Agents while the island is open |
| `⌃ ⌥ N` | Create a Quick Note |
| `Vol Up` / `Vol Down` / `Mute` | Smooth Dynamic Island Volume HUD *(replaces macOS OSD)* |
| `⌥ ⇧ Vol Up` / `Vol Down` | Fine 1/64-step volume precision |
| `⌃ ⌥ ←` / `→` / `↑` / `↓` | Snap active window to Left / Right / Top / Bottom half |
| `⌃ ⌥ ↩` | Maximize / fill active display |
| `⌃ ⌥ C` | Center active window |
| `⌃ ⌥ ⌫` | Restore window to previous size & position |
| `⌃ ⌥ 2` / `3` / `4` | Tile 2 apps (50/50), 3 apps (columns), or 4 apps (2×2 grid) |
| `⌃ ⌥ G` | Tile open project windows into your custom `Rows × Columns` grid |

---

## Feature Matrix

| Category | Capability | Status | Details |
|---|---|---|---|
| **Island** | True-black notch surface & concave bezel shoulders | ✅ | Pixel-accurate `NSScreen` notch + non-notch pill |
| **Island** | 120 fps fixed-size click-through panel & hover | ✅ | Zero `NSWindow` resize lag; Reduce Motion supported |
| **Island** | Multi-display placement, Quiet Mode & custom H/V resizing | ✅ | Auto / Main / specific display; Settings live-preview sliders + corner drag-to-resize |
| **Volume** | Native CoreAudio HUD & macOS OSD replacement | ✅ | `CGEventTap` key interception, drag scrub, click-to-mute |
| **Windows** | Snap layouts & custom `Rows × Columns` project grid tiling | ✅ | 1–4 Rows × 1–4 Cols, interactive Shade cell map, Menu Bar, Launcher & `⌃⌥` hotkeys |
| **Media** | Universal Now Playing + multi-stream source chips | ✅ | System MediaRemote feed, Music, Spotify, VLC, Safari & Chromium |
| **Alerts** | Universal notification mirroring, native banner takeover & OTP copy | ✅ | Dual-engine (WAL + Live AX), auto-dismisses macOS banners, queues bursts, category filters & per-app mute |
| **Clipboard** | Boot-session clipboard history | ✅ | Auto-wipes on shutdown (`kern.boottime`) & skips secrets |
| **Activities** | Battery, AirPods/Bluetooth, Downloads, Timer, Calendar | ✅ | IOKit, IOBluetooth, `~/Downloads`, EventKit + Join links |
| **Launcher** | Apps, Spotlight files, calculator, units, quick actions | ✅ | `⌥ Space` global tap; `clip`, `timer 25`, math & conversions |
| **Automation** | Shortcuts.app custom Live Activities | ✅ | Write JSON to `~/Library/Application Support/KramaIsland/activity.json` |
| **Updates** | Signature-verified in-place updater | ✅ | Checks GitHub Releases once daily (toggleable offline mode) |

---

## Permissions

Permissions depend on the modules you enable. **Protect private Shade content** covers Notes, Tasks, Clipboard and Inbox for the current visit. This is a display lock. Notes and tasks are local JSON files in `~/Library/Application Support/KramaIsland/`.

| Permission | Required For | Notes |
|---|---|---|
| **System & App Protection Override** (Accessibility on earlier systems) | Window tiling, live banners, global shortcuts, volume and browser media keys | On 27.3, choosing individual apps allows targeted window control. If key interception is unavailable, the standard macOS volume popup remains available. |
| **Full Disk Access** | Optional Notification Center history | On 27.3, select KramaIsland and choose the folder containing the notification database. Use **Settings ▸ Privacy ▸ Folder** to locate it. Live banners can work independently. |
| **Calendar** | Next upcoming meeting & one-click Join links | Requested only when enabled |
| **Location** | Local Weather | Load or Refresh sends coordinates rounded to two decimal places to Open-Meteo. Hovering alone makes no forecast request. |
| **Camera** | Face Scan, Privacy Shield return checks, Away Auto-Lock and Camera Mirror | After permission is granted, enabled features can check the camera on wake or while idle. |
| **Bluetooth** | AirPods & Bluetooth device connection + battery HUD | Deferred after launch |
| **Automation** | Browser tab control, Music/Spotify/VLC & Dark Mode | Requested per app by macOS on first interaction |

> **Browser Tab Controls:** For full per-tab controls in Chromium browsers enable **View ▸ Developer ▸ Allow JavaScript from Apple Events**; in Safari enable **Develop ▸ Allow JavaScript from Apple Events**. Even without this switch, browsers still appear via the system Now Playing feed.

---

## Architecture

The [architecture guide](architecture/README.md) maps the Swift package targets, traces an event through the island, and identifies the source files for each major feature.

```text
Sources/
├── KramaIsland/
│   ├── AppDelegate.swift          # App lifecycle, hotkey/volume tap sync, screen observers
│   ├── NotchPanel.swift           # Fixed-size click-through NSPanel & live pointer tracking
│   ├── NotchGeometry.swift        # Physical notch & multi-display geometry measurement
│   ├── IslandLayout.swift         # Layout state machine (collapsed/compact/volume/activity/banner/expanded/shade/launcher)
│   ├── IslandState.swift          # Central state coordinator & quick actions
│   ├── NotchView.swift            # Liquid concave island surface, compact ears, hover readout
│   ├── ShadeView.swift            # Control Center toggles, window snap, media, clipboard, notifications
│   ├── VolumeController.swift     # CoreAudio volume engine, CGEventTap key interceptor & Volume HUD
│   ├── WindowManager.swift        # Accessibility-based window snapping & multi-app tiling
│   ├── MediaController.swift      # Multi-source media polling, transport & platform detection
│   ├── MediaRemoteBridge.swift    # System Now Playing feed bridge via MediaRemoteAdapter
│   ├── MediaViews.swift           # Artwork color extraction, level meter, media cards & source picker
│   ├── NotificationWatcher.swift  # On-device Notification Center SQLite/WAL observer
│   ├── Monitors.swift             # Battery, mic/cam/Focus, Bluetooth, Downloads, boot-session Clipboard, Shortcuts
│   ├── LauncherEngine.swift       # Fuzzy search, Spotlight files, calculator & unit converter
│   ├── LauncherView.swift         # Command bar UI
│   ├── SettingsWindow.swift       # macOS split-sidebar Settings & Privacy dashboard
│   ├── Permissions.swift          # TCC status inspection, registration & repair helpers
│   ├── Updater.swift              # Signature-verified GitHub Releases self-updater
│   └── DesignSystem.swift         # Unified visual tokens, glass cards, pills & typography
├── MediaRemoteAdapter/            # Lightweight Objective-C dylib for macOS 15.4+ Now Playing feed
└── KramaIslandInfoPlist/          # Embedded Info.plist for `swift run` builds
```

### Shortcuts Custom Activity Example

Push any custom Live Activity into the island from Apple Shortcuts or shell scripts:

```bash
echo '{"title":"Build Complete","subtitle":"main · 12s","symbol":"hammer.fill","progress":1,"seconds":5}' \
  > ~/Library/Application\ Support/KramaIsland/activity.json
```

### Developer Environment Flags

| Variable | Effect |
|---|---|
| `KRAMAISLAND_PREVIEW=volume\|shade\|expanded\|launcher\|banner\|activity\|settings` | Opens directly into that island state or Settings window |
| `KRAMAISLAND_SETTINGS_TAB=general\|modules\|visibility\|permissions\|updates\|about` | Selects initial tab when previewing `settings` |
| `KRAMAISLAND_DEMO=1` | Seeds sample media, notifications, calendar, notes, charts, tasks and clipboard data. Notes and tasks use a temporary directory. |
| `KRAMAISLAND_QUIET=1` | Forces Quiet Mode for the current run |
| `KRAMAISLAND_MEDIA_LOG=1` | Logs media stream discovery and selection to stderr |

---

## Author

Created and maintained by **Mao Seavik** ([@Seavik2142](https://github.com/Seavik2142)).

Questions, feature requests, or bug reports? Open an [issue on GitHub](https://github.com/Seavik2142/KramaIsland/issues).

## License

Released under the **MIT License**. See [LICENSE](LICENSE) for full details.
