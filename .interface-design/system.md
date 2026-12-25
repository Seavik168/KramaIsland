# KramaIsland Interface Design System

## Visual Direction & Feel
- **Aesthetic:** Apple-native **Smoked Obsidian Liquid Glass** anchored directly to the MacBook hardware camera bezel.
- **Atmosphere:** Quiet, focused, optical graphite crystal — free of muddy purple/violet color washes or decorative neon gradients. Real desktop vibrancy refracts behind smoked glass via `NSVisualEffectView(.hudWindow)` while guaranteed dark-obsidian luminance veils keep white text legible over pure `#FFFFFF` light windows.
- **Signature:** Seamless optical transition from pure matte-black hardware bezel (`g.contentInset`) into behind-window smoked obsidian Liquid Glass with top-lit specular hairline rims (`0.65–0.85 pt`), paired with a detached smoked Liquid Glass floating navigation dock pill.

## Color & Material Palette (`DesignSystem.swift`)
- **Obsidian Glass Stops:**
  - `UI.glassObsidianTop`: `rgb(0.042, 0.046, 0.060)`
  - `UI.glassObsidianMid`: `rgb(0.064, 0.070, 0.090)`
  - `UI.glassObsidianBottom`: `rgb(0.088, 0.096, 0.122)`
- **Layered Frosted Surfaces (Luminance Stepping):**
  - Shell: `IslandGlassBackdrop(material: .hudWindow)` + smoked obsidian vertical gradient + top-center `RadialGradient(.white.opacity(0.065) → .clear)` sheen + pure `.black` notch bezel cap.
  - Card (`IslandCard`): `UI.cardGlassGradient` (`white 0.105 → 0.058 → 0.038`) + `UI.cardEdge` (`white 0.24 → 0.095 → 0.048`, `0.75 pt`) + ambient shadow (`black 0.18`, `radius: 6, y: 2`).
  - Tile (`ControlModule` / list rows): `UI.glassTileGradient(active:hovering:)` + `UI.tileEdge` / `UI.tileHoverEdge` / `UI.tileActiveEdge`.
  - Inset Inputs & Instrument Wells (`HomeNotes`, `QuickNotes` editor, `SystemWidget` gauges, slider tracks, `LayoutMiniDiagram`): `UI.insetSurfaceFill` (`black 0.28`) + `UI.insetSurfaceEdge` (`white 0.13 → 0.05`) — inputs sit subtly recessed darker than surrounding glass.
- **Text Hierarchy (4 Tiers):**
  - Primary: `white 0.96` · Secondary: `white 0.68` · Tertiary / Muted: `white 0.50` · On Active White Surface: `Color(white: 0.08)`.
- **Semantic Status (Used Strictly for Meaning):**
  - Critical: `rgb(0.96, 0.38, 0.36)` · Warning: `rgb(0.96, 0.76, 0.28)` · Positive: `rgb(0.36, 0.82, 0.48)` · Info: `rgb(0.42, 0.70, 1.00)` · Timer: `rgb(1.00, 0.62, 0.04)`.

## Depth, Radii & Spacing Grid
- **Depth Strategy:** Layered translucent glass elevation + top-lit specular hairline rims (`0.6–0.85 pt`) + restrained ambient drop shadows (`y: 2–6`) on dark; never harsh uniform borders.
- **Concentric Corner Radii:** Shell `18–22 pt` (`continuous`) → Card `14 pt` (`UI.cardRadius`) → Tile `10 pt` (`UI.tileRadius`) → Pill / Chip `7.5 pt` (`UI.pillRadius`) or `Capsule()`.
- **Spacing Density:** `cardPadding: 11 pt`, `stack: 8 pt`, `columnGap: 10 pt`, `gridGap: 7 pt`, `dockHeight: 34 pt`, `dockGap: 7 pt`.

## Typography
- SF Pro system hierarchy with weight + opacity doing primary separation, and `.monospacedDigit()` + rounded numerals (`UI.numeral(_:)`) for all dynamic readouts (clocks, percentages, timers, counts).
- Scale: `windowTitle` 13 pt semibold rounded · `title` 11.5–13 pt semibold · `controlLabel` 11.5 pt medium · `body` 10.5 pt regular · `sectionTitle` 10 pt semibold tracked `0.55–0.6` · `metaFont` 9.5 pt medium · `caption` 9 pt medium.

## Core Reusable Components
- `IslandCard` (`.islandCard(padding:tint:)`) — Smoked frosted glass surface card with top-lit specular rim.
- `NativeGlassCapsuleBackground` (`.liquidGlassCapsule(tint:interactive:)`) — Floating smoked Liquid Glass pill using `IslandGlassBackdrop` so borderless non-activating `NSPanel` windows and offscreen snapshots render identically across macOS 13–27.
- `PillButton` — `22 pt` (small) / `26 pt` capsule; supports `prominent` satin-white, `prominent + tint` semantic glass (e.g., destructive `UI.semanticCritical`), and default smoked glass with specular top rim.
- `IconButton` — `19–24 pt` circular glass control with top-lit specular ring (`Menu` buttons must apply circular glass chrome outside `.menuStyle(.borderlessButton)`).
- `ControlModule` — `36 pt` tall glass toggle tile with `21 pt` satin-white active disc and top-lit active rim.
- `MonoSliderRow` — Recessed smoked glass groove (`4.5–6 pt` height) with satin fill and hover/drag thumb reveal.

## Accessibility & Platform Guardrails
- Always honor `@Environment(\.accessibilityReduceTransparency)` and `AppSettings.shared.translucentShade` with solid `UI.glassObsidianTop` / `UI.glassObsidianMid` fallbacks.
- Always honor `@Environment(\.accessibilityReduceMotion)` / `Motion.reduce`.
- Never rely on SwiftUI `.glassEffect` inside transparent borderless non-activating `NSPanel`s without verifying live and `cacheDisplay` snapshots; prefer `IslandGlassBackdrop` (`NSVisualEffectView`) + smoked obsidian optical layers.
