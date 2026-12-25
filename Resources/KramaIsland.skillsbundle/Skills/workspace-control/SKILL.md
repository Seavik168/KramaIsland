---
name: workspace-control
description: Arrange Mac windows with KramaIsland tiling layouts, toggle Keep Awake, and display custom Dynamic Island status alerts.
---

Use this skill when the user wants to organize open app windows, keep their Mac awake, or show a custom status alert in the Dynamic Island.

## Guidance

1. **Arrange windows** with `TileWindowsIntent`:
   - Use `splitTwo` for side-by-side comparison of two apps.
   - Use `threeColumns` or `gridFour` for multi-window coding or research layouts.
   - Use `leftHalf`, `rightHalf`, `fillScreen`, or `center` to snap only the active window.
2. **Custom Dynamic Island notifications** — call `PostCustomIslandActivityIntent` with a concise `title`, short `subtitle`, relevant SF Symbol (for example `hammer.fill`, `checkmark.circle.fill`, or `bell.fill`), and `durationSeconds`.
3. **Prevent display sleep** during long builds, exports, or presentations with `SetKeepAwakeIntent`.
