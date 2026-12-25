---
name: focus-session
description: Orchestrate distraction-free focus and Pomodoro work sessions using KramaIsland timers, Quiet Mode, Keep Awake, and window tiling.
---

Use this skill when the user asks to start a focus block, Pomodoro session, study sprint, or distraction-free work period in KramaIsland.

## Guidance

1. **Start the countdown** with `StartTimerIntent` using the requested duration (default to `25` minutes for a Pomodoro or `45` minutes for deep work).
2. **Silence interruptions** when the user asks for focus or zero distractions by calling `SetQuietModeIntent` with `enabled: true` and matching `durationMinutes` to the timer length.
3. **Keep the screen awake** if the user mentions presenting, compiling, or reading hands-free by calling `SetKeepAwakeIntent` with `enabled: true`.
4. **Pause, resume, or end a session** using `ToggleTimerIntent` or `StopTimerIntent`, and turn Quiet Mode off via `SetQuietModeIntent(enabled: false)` when the user asks to end their focus session.
5. Note that enabling Quiet Mode hides the macOS system Timer Live Activity automatically while keeping the in-app KramaIsland timer running.
