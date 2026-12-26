# KramaIsland workspace review

The initial review used NotchNook Pro 3.0.5 on a 1512-point display. The follow-up used those observations, the bundled release notes and the [publisher’s feature overview](https://getnotchnook.com/). Inspection covered its Home, Music, Calendar, Tray and Agents views, including the opening transition and settled states. KramaIsland uses native SwiftUI, AppKit, the existing KramaIsland services, SF Symbols and local application icons. Spring and hover timings were chosen by visual comparison.

## Interaction coverage

| Surface | KramaIsland behavior |
| --- | --- |
| Closed player | The cover reveals the song and artist. Long text scrolls after a pause. The level bars reveal playback control. A horizontal trackpad swipe skips tracks. |
| Home | The default 1024-point strip has a 125-point widget row and a separate six-icon dock measuring about 234 × 32 points. Existing widget orders and customized display sizes take precedence. |
| Navigation | A sliding highlight follows the selection. Each primary workspace has its own width limit. Disabled Music, Calendar and Inbox modules leave the dock. The ellipsis and context menu provide access to other workspaces. |
| Motion | The panel expands outward first and closes vertically first. Home keeps its grid when a hover preview becomes a click. The dock follows the lower edge of the panel. Reduce Motion uses short fades without spring overshoot, content drift or icon magnification. The default visualizer uses animated bars. An optional live meter is available under Modules. |
| Calendar | The agenda and month appear side by side at 510 points and wider. Narrow layouts open to a week. EventKit permissions and meeting links use the existing calendar integration. |
| Files | The Shelf holds up to 12 temporary items plus explicit pins. Only pinned file URLs persist in local preferences. A moved or unavailable file can be relinked. Cached image files may expire. |
| Previews | The notification preview setting hides message bodies. Files, clipboard items and calendar entries can still be visible in the island. |
| Additional controls | Hover can be disabled independently of clicks and file drops. The full dock and translucent material remain selectable. |

### Interrupting an animation

A click takes over from a pending hover. A file drag moves the drop zones to the new display, even when the previous display delivers its exit event late. Once you close the island, clicks beside and below the compact island go to the underlying app while the previous workspace fades. You can interrupt the transition by opening a workspace again.

## Using the new tools

![Additional Home widgets and dock labels](../docs/assets/workspace-widgets.png)

**Home and navigation.** Choose Edit Widgets to add Shortcuts, Clipboard, Messages and Camera Mirror. The camera starts only on request. Press the plus button on Shortcuts to load your list, then select shortcuts to pin. If macOS cannot load the list, your selections remain. The Messages widget uses recent notifications and respects the preview setting. Inbox opens the native Messages composer for review and sending. KramaIsland does not read the Messages database.

| Shortcut in the open island | ⌘0 | ⌘1 | ⌘2 | ⌘3 | ⌘4 | ⌘5 | ⌘6 | ⌘7 | ⌘8 | ⌘9 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Workspace | Home | Controls | Shelf | Notes | Inbox | Calendar | Tasks | Music | Agents | Terminal |

In General, select Icons, Names or Hidden for the compact dock. Names fall back to icons on narrow panels. The ellipsis remains available. Global workspace keys add Control to the shortcuts above and require the existing key interception permission. Brightness key handling also needs that permission and a display that supports brightness control. Both options start off. In Modules, **Compact indicators** keeps the volume and brightness icon, bar and value visible while hiding the caption. Fixed-volume outputs still show the device control guidance.

**Music.** The output picker uses Core Audio. The mixer slider controls the active Music, Spotify or VLC application through Automation. Apple Music shows up to five following tracks in playlist order. Shuffle and manually queued songs can change the actual order. Click **L** to open the lyrics or subtitles view. The player also accepts a timed UTF-8 LRC file up to 1 MB. The current line follows playback, and clicking a line seeks to its timestamp. Lyrics stay in memory until removed or the app quits.

![Music controls](../docs/assets/workspace-music.png)

On macOS 14.2 or later, **Modules → Real-time audio spectrum** uses a [private Core Audio tap](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps) for the system mix while playing with a visible meter. It requests System Audio Recording on first use. Four band levels drive the bars. Audio samples are neither saved nor uploaded. Closing the last visible meter, pausing playback, hiding all panels or disabling the preference releases the tap. The animated fallback remains available without capture.

**Shelf.** Drop onto the dashed area to keep a reference. Drop onto Pocket for a copy or choose an output format and drop onto Convert. Click either button to pick files. Outputs go to `~/Downloads/KramaIsland Pocket`. Name conflicts get a numeric suffix. The folder button opens the results in Finder. Clearing references or local app data leaves exported files in place.

![Shelf tools](../docs/assets/workspace-shelf.png)

| Input | Local output |
| --- | --- |
| File or folder | Separate copy or ZIP per item |
| Image | PNG, JPEG, HEIC or single-page PDF from the first frame |
| RTF or PDF with selectable text | Plain UTF-8 text |
| Compatible movie | MP4 or audio track as M4A |
| Compatible audio | M4A |

The image encoder accepts up to 64 megapixels. Available codecs depend on macOS and the source file. The right-click **Run Shortcut with File** menu appears when Shortcuts are pinned and private content is unlocked. Confirm the Shortcut before running it. It receives the original file and can modify or share it.

**Notes.** Dictation shows a draft until you choose Add to note. In Prompt, the microphone button follows the most recent phrase near the current reading position. Both use on-device speech recognition for the system language and request microphone and speech access only when started. Closing the view stops capture. Use the speed and position controls if local recognition is unavailable. Mirror flips the script for reflective teleprompters.

**Terminal.** Start opens one local interactive zsh login shell in your home directory. Switching tabs, closing the island or locking private content hides the session while jobs continue. Use `exit` or the close button to end it. Quitting KramaIsland closes the session. Shell history follows your zsh settings. This workspace uses [SwiftTerm 1.99.6](https://github.com/migueldeicaza/SwiftTerm/releases/tag/v1.99.6), with its [license](../Resources/SwiftTerm-LICENSE.txt) included in the app.

## Agents

**Agents → Connect** automatically discovers local **Codex** (`~/.codex/hooks.json`), **Claude Code** (`~/.claude/settings.json`), and **Gemini CLI** (`~/.gemini/settings.json`) installations when running from a packaged `.app` bundle. With **Auto-connect installed agents** enabled, KramaIsland merges only its own hook entries (`UserPromptSubmit`/`PreToolUse`/`PostToolUse`/`Stop` for Codex & Claude Code, and `BeforeAgent`/`BeforeTool`/`AfterTool`/`AfterAgent` for Gemini CLI), creates a one-time `.kramaisland.bak` backup before the first edit, preserves all unrelated user settings and third-party hooks, refuses to overwrite malformed JSON, and remembers explicit disconnects. Manual **Copy Hook JSON** remains available for every provider. See [Codex hooks](https://developers.openai.com/codex/hooks/), [Claude Code hooks](https://code.claude.com/docs/en/hooks), and [Gemini CLI hooks](https://geminicli.com/docs/hooks/).

The existing status hooks still publish only a provider and event label. With **Separate sessions** on, the hook reads the event locally and adds a short SHA-256 digest of the session identifier plus sanitized tool name and workspace folder basename. Missing identifiers fall back to a provider-wide count. No prompt, response, tool argument, or full path goes into the distributed status notifications. Other local processes can send these informational labels. The Activity page keeps up to 32 sessions and seven days of tool and turn counts in memory, starting when the app opens. Hover over a day to read its tool and turn counts. The chart menu switches between bars, line and area, with an optional particle reveal on line and area charts. Reduce Motion disables that effect. Clearing activity removes the counters and sessions.

![Activity chart with seven example days](../docs/assets/workspace-activity.png)

**Review permission requests** starts off. Enabling it and merging a new hook configuration adds an independent `PermissionRequest` helper. It reads one tool request through standard input. Review uses macOS device-owner authentication before revealing the tool input and working directory. Choose Deny, Decide in app, or Allow once and confirm. The answer goes only to the requesting hook through its standard output. Status notifications cannot approve requests. The helper never executes the command. Copying a command explicitly places it on the system clipboard, which can also appear in clipboard history.

A skipped review, failed authentication, invalid or oversized request, disabled review setting or 50-second timeout returns no decision. The provider handles its normal approval flow. Replacing or moving KramaIsland can require updating the executable path in hooks. Remove the old KramaIsland entries before adding new ones to avoid duplicate events.

## Verification

Run the following from the project root on macOS with Xcode 26 or later selected. SwiftPM resolves SwiftTerm on the first build.

```sh
KRAMAISLAND_DEMO=1 ISLAND_REVIEW_PATH="$PWD/.build/workspace-review" swift test
scripts/make-dmg.sh --app-only
git diff --check
```

To record a silent seven-second MP4 of the actual SwiftUI transitions, run the opt-in motion review. The test renders sample data in its own offscreen AppKit window. It does not record the desktop or audio.

```sh
KRAMAISLAND_DEMO=1 ISLAND_REVIEW_MOVIE=1 ISLAND_REVIEW_PATH="$PWD/.build/motion-preview" swift test --filter MotionTests
```

The motion tests measure the gap between the panel and dock on a light backdrop, exercise rapid pointer changes across two simulated displays and verify click-through after closing. The other render tests check live editor routing, compact media hovers and panel measurements. Tests also exercise a local zsh process without login configuration, real file exports, duplicate names, calendar boundaries, permission response serialization, session counters, audio band separation, timed lyrics and voice matching. These checks do not measure physical trackpad feel or display frame pacing.

## Differences from the reference

Current differences include streaming video downloads, arbitrary app audio mixing, provider account quotas, token costs, direct agent replies, additional providers, third-party pipeline installation, full message history and inline sending, macOS Lock Screen integration, and the reference app’s sounds and artwork. KramaIsland keeps its own styling and motion. Live microphone, system audio, hardware keys, external players, real agent prompts and account-backed actions require separate device checks.
