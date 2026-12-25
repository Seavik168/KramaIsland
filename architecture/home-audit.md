# KramaIsland Home and interaction audit

**Scope** — Workspace changes on top of 1.6.25, reviewed on macOS 27.3.1 with Swift 6.4.4. This review covers the island, widget layout, Quick Notes, Tasks, the routes into Shelf and Mirror, and weather requests. It does not certify the entire app or its security features.

The reference was the supplied NotchNook Pro 3.0.5 bundle, its public-facing descriptions, the developer’s [widget workflow](https://getnotchnook.com/redesign-nook) and [interface still](https://getnotchnook.com/press/stills/notchnook-pro-the-nook-1920x1080.jpg). The supplied executable was ad hoc signed and was left unopened. KramaIsland uses its own SwiftUI views, services, assets and settings.

## Findings and changes

| Priority | Finding | Result |
| --- | --- | --- |
| High | Clearing history silently removed Quick Notes as well. | Settings lists the affected data and defaults to Cancel. Removing Shelf entries leaves the underlying files intact. |
| High | The new Home and Notes surfaces could reveal personal text while private content was locked. | The existing per-visit lock now covers Notes and Tasks, including previews. A new-note request waits for access. A cancelled request leaves no empty note. |
| High | Mirror could start after dismissal if camera authorization or capture startup finished late. | Dismissal cancels pending permission handling. A serial queue orders stop after any pending start. Leaving Controls also turns off Mirror. |
| High | The location manager could trigger a forecast on an existing grant without a new user action. | Weather waits for Load or Refresh and sends coordinates rounded to two decimals to Open-Meteo. Turning off the module cancels the request and clears the cached location. |
| Medium | The hourly forecast began at midnight, including hours already in the past. | The forecast uses the response’s local time and keeps indexes aligned when crossing midnight. |
| Medium | Shelf drops and the launcher’s Mirror action could open the wrong tab. | Both routes now choose a specific destination. The configured opening tab applies to ordinary opens. |
| Medium | Frequently used controls were hidden behind a disclosure, and navigation changed sides with width. | Home shares interactive widgets with hover. The tab bar stays below the scroll region. Reordering supports dragging and explicit up/down controls. |
| Medium | A media transition briefly drew two titles. Calendar times wrapped at the AM/PM suffix. Seasonal artwork competed with controls. | Player states switch directly, time labels stay on one line, and optional decorations are confined to the top inset. The seasonal theme defaults to off while explicit preferences are preserved. |
| Medium | The tab bar shared the panel background. Blank space next to a detached bar could block clicks. | The glass ends above the dock. Hit testing narrows to the center beneath it. The dock contains search, settings, power and editing under the ellipsis. |
| Medium | The hover panel could initially measure 144 points regardless of the number of rows. | Home now calculates its height from the row count and display limits before the first render. |
| High | The inline editor could show the previous note until the next resize after a selection change. | The editor receives a snapshot of the selected note. A regression test changes notes at a fixed width, checks the actual AppKit text, then checks that the field is absent while locked. |

## Data and behavior

- **Home** remembers widget order across displays. Each display retains its own size setting. The default Strip preset is 920 points wide, limited by available space. Compact is 532 points. The migration upgrades the old global 532 × 244 stock profile once if there is no saved widget order or ear customization. Per-display overrides remain in place. Home and the hover preview share one adaptive layout. Only the open panel hosts a text editor.
- **System Monitor** samples Mach CPU tick deltas and estimates the memory fraction from active, wired and compressed pages divided by physical memory. It keeps at most 30 samples per graph while the view is active. Demo mode uses fixed values. The live sampler has a separate test.
- **Tasks** uses atomic JSON writes in `~/Library/Application Support/KramaIsland/tasks.json`. The checklist holds 250 items of up to 240 characters each. A write failure preserves the previous list and the text draft. An unreadable file blocks replacement until recovery or an explicit clear.
- **Quick Notes** continues using `quick-notes.json`. The Home editor saves plain Markdown. The toolbar can format a selection, show a rendered preview and copy text to the clipboard on request. Merely opening Home creates no note. The teleprompter reads the selected note body and keeps playback position in memory. It starts manually and does not capture audio or video.
- The private-content lock controls presentation. It does not encrypt the JSON files. Calendar, Now Playing and Shelf remain outside that lock. Remove their widgets or disable hover previews if those details should stay off the hover surface.

## Reproduce the checks

From the repository root, run the model tests and the opt-in AppKit render check together.

```sh
KRAMAISLAND_DEMO=1 ISLAND_REVIEW_PATH="$PWD/.build/island-review" swift test
scripts/make-dmg.sh --app-only
git diff --check
```

The UI test uses sample content and temporary notes and tasks. It renders via AppKit and SwiftUI, without launching the full app delegate. Review the PNGs at 360, 436, 532 and 920 points, including the [default Strip](../docs/assets/home-strip.png), [Compact](../docs/assets/home.png), [editor](../docs/assets/widget-editor.png), timer states, privacy gate, Calendar, Controls, Notes and prompter. The normal `swift test` command skips screenshot output. The app-only build creates a fresh signed bundle under `.build` and leaves the installed app and release DMG unchanged.

The local run passed all 62 tests, including the opt-in render test, which produced 20 images. The editor test typed into a blank note, applied bold to the selection and switched between saved notes. The live sampler test read CPU counters and a bounded memory estimate on the host. The pointer tests cover geometry calculations only.

## Remaining checks before distribution

1. On a notched Mac and an external display, drag widgets between positions, check pointer exit and click-through, then drag a Finder file to Shelf and back out.
2. With a test profile, open protected Notes and Tasks, verify access and close the island. Confirm that the next visit locks again. Test cancelling a camera permission prompt after leaving Mirror.
3. Test real player transport, an authorized Calendar meeting, a live forecast and VoiceOver navigation. Measure idle energy and frame pacing on hardware before making performance claims.

## Further feature work

The next candidates are reusable widget arrangements for different displays and a persistent file collection with clear ownership and missing-file recovery. Voice-following scripts, messaging, terminal access and agent approvals would each need separate permission and data-handling designs. They are outside this build.
