# KramaIsland workspace review

The reference was the running NotchNook Pro 3.0.5 on a 1512-point display. Inspection covered its Home, Music, Calendar, Tray and Agents views, including the opening transition and settled states. KramaIsland uses native SwiftUI, AppKit, the existing KramaIsland services, SF Symbols and local application icons. The spring, blur and hover timings were chosen by visual comparison.

## Interaction coverage

| Surface | KramaIsland behavior |
| --- | --- |
| Closed player | The cover reveals the song and artist. Long text scrolls after a pause. The level bars reveal playback control. A horizontal trackpad swipe skips tracks. |
| Home | The default 1024-point strip has a 125-point widget row and a separate 196 × 32 point dock. Existing widget orders and customized display sizes take precedence. |
| Navigation | A sliding highlight follows the selection. Each primary workspace has its own width limit. Disabled Music and Calendar modules leave the dock. The ellipsis and context menu provide access to other workspaces. |
| Motion | The panel springs to its new size while content fades into focus. System Reduce Motion removes the blur, scale and icon magnification. The visualizer uses animated bars and never requests an audio recording grant. |
| Calendar | The agenda and month appear side by side at 510 points and wider. Narrow layouts open to a week. EventKit permissions and meeting links use the existing calendar integration. |
| Files | The Shelf holds up to 12 temporary items plus explicit pins. Only pinned file URLs persist in local preferences. A moved or unavailable file can be relinked. Cached image files may expire. |
| Private content | The agent workspace uses the same access gate as Tasks and Notes. Clipboard previews still use the existing privacy gate. As before, filenames on the Shelf and calendar events can be visible when private content is locked. |
| Additional controls | Hover can be disabled independently of clicks and file drops. The full dock and translucent material remain selectable. |

## Agents

**Agents → Providers → Copy hooks** copies JSON for the chosen provider, using the running app's executable path. Choose a stable location for the app before configuring a provider. Merge the copied events with existing entries in the provider's configuration and review any trust prompts in the provider. See [Codex hooks](https://developers.openai.com/codex/hooks/) and [Claude Code hooks](https://code.claude.com/docs/en/hooks). Remove just the KramaIsland entries to disconnect. No configuration files are changed by the app.

The helper receives a provider and event name as command arguments and exits before starting the app. It ignores standard input. Local distributed notifications transmit only those two labels. The running app keeps the latest event, a count of completed tool calls and local time per provider in memory. Concurrent sessions of the same provider share the counter. The display is informational and another local process can send these labels. It cannot authorize actions. An unlocked, non-quiet island can show a turn completion banner.

## Verification

Run the following from the project root on macOS with Xcode selected.

```sh
KRAMAISLAND_DEMO=1 ISLAND_REVIEW_PATH="$PWD/.build/workspace-review" swift test
scripts/make-dmg.sh --app-only
git diff --check
```

The render test hosts the production SwiftUI hierarchy in an offscreen AppKit window on a light backdrop. It uses isolated demo stores and checks live editor routing, locked states, compact media hovers and panel measurements. The model tests exercise file pins, relinking, swipe thresholds and inertia, stopwatch state, tab sizing and generated hook configuration. These checks do not measure physical trackpad feel or display frame pacing.

## Differences from the reference

The file shelf keeps references. It does not take ownership of files or download videos. Agents reports activity without providing account quotas or remote approvals. The music bars are simulated. Third-party messaging, voice-following dictation, terminal sessions, pipeline installation and the reference app's proprietary animations and sounds are outside this implementation.
