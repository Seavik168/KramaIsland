import AppKit
import SwiftUI
import XCTest
@testable import KramaIsland

final class MotionTests: XCTestCase {
    // MARK: - Directional Transition Classification

    func testDirectionalTransitionClassificationCoversAllCoreModes() {
        let collapsed = IslandLayout(mode: .collapsed)
        let compact = IslandLayout(mode: .compact, compactEars: true)
        let activity = IslandLayout(mode: .activity, compactEars: true)
        let volume = IslandLayout(mode: .volume, compactEars: true)
        let banner = IslandLayout(mode: .banner, compactEars: true)
        let security = IslandLayout(mode: .securityAlert, compactEars: true)
        let hoverCompact = IslandLayout(mode: .expanded, showsMedia: true, previewWidgets: false, compactEars: true)
        let hoverWidgets = IslandLayout(mode: .expanded, showsMedia: true, previewWidgets: true, compactEars: true, workspace: .home)
        let smartTiling = IslandLayout(mode: .smartTiling, compactEars: true)
        let shadeHome = IslandLayout(mode: .shade, compactEars: true, workspace: .home)
        let shadeMusic = IslandLayout(mode: .shade, compactEars: true, workspace: .music)
        let shadeMusicSubs = IslandLayout(mode: .shade, compactEars: true, workspace: .music, musicSubtitlesOpen: true)
        let launcher = IslandLayout(mode: .launcher, compactEars: true)

        // Collapsed <-> Compact
        XCTAssertEqual(IslandTransitionKind.classify(from: collapsed, to: compact), .compactResize)
        XCTAssertEqual(IslandTransitionKind.classify(from: compact, to: collapsed), .compactResize)

        // Collapsed / Compact <-> Expanded
        XCTAssertEqual(IslandTransitionKind.classify(from: collapsed, to: hoverCompact), .expand)
        XCTAssertEqual(IslandTransitionKind.classify(from: hoverCompact, to: collapsed), .collapse)
        XCTAssertEqual(IslandTransitionKind.classify(from: compact, to: hoverCompact), .expand)
        XCTAssertEqual(IslandTransitionKind.classify(from: hoverCompact, to: compact), .collapse)
        XCTAssertEqual(IslandTransitionKind.classify(from: compact, to: hoverWidgets), .expand)
        XCTAssertEqual(IslandTransitionKind.classify(from: hoverWidgets, to: compact), .collapse)

        // Compact <-> Shade / Launcher / Smart Tiling
        XCTAssertEqual(IslandTransitionKind.classify(from: compact, to: shadeHome), .expand)
        XCTAssertEqual(IslandTransitionKind.classify(from: shadeHome, to: compact), .collapse)
        XCTAssertEqual(IslandTransitionKind.classify(from: compact, to: launcher), .expand)
        XCTAssertEqual(IslandTransitionKind.classify(from: launcher, to: compact), .collapse)
        XCTAssertEqual(IslandTransitionKind.classify(from: compact, to: smartTiling), .expand)
        XCTAssertEqual(IslandTransitionKind.classify(from: smartTiling, to: compact), .collapse)

        // Expanded <-> Shade (and shared workspace branch identity for widget previews!)
        XCTAssertEqual(IslandTransitionKind.classify(from: hoverCompact, to: shadeHome), .expand)
        XCTAssertEqual(IslandTransitionKind.classify(from: shadeHome, to: hoverCompact), .collapse)
        XCTAssertEqual(IslandTransitionKind.classify(from: hoverWidgets, to: shadeHome), .workspaceSwitch)
        XCTAssertEqual(hoverWidgets.branchID, .workspace)
        XCTAssertEqual(shadeHome.branchID, .workspace)
        XCTAssertEqual(hoverCompact.branchID, .hoverCard)

        // Compact <-> Live Activities / Volume / Banner / Security Alert
        XCTAssertEqual(IslandTransitionKind.classify(from: compact, to: activity), .liveActivity)
        XCTAssertEqual(IslandTransitionKind.classify(from: activity, to: compact), .collapse)
        XCTAssertEqual(IslandTransitionKind.classify(from: compact, to: volume), .liveActivity)
        XCTAssertEqual(IslandTransitionKind.classify(from: volume, to: compact), .collapse)
        XCTAssertEqual(IslandTransitionKind.classify(from: compact, to: banner), .liveActivity)
        XCTAssertEqual(IslandTransitionKind.classify(from: banner, to: compact), .collapse)
        XCTAssertEqual(IslandTransitionKind.classify(from: compact, to: security), .liveActivity)
        XCTAssertEqual(IslandTransitionKind.classify(from: security, to: compact), .collapse)

        // Workspace <-> Workspace & Dynamic Content Size Changes
        XCTAssertEqual(IslandTransitionKind.classify(from: shadeHome, to: shadeMusic), .workspaceSwitch)
        XCTAssertEqual(IslandTransitionKind.classify(from: shadeMusic, to: shadeMusicSubs), .workspaceSwitch)
        XCTAssertEqual(IslandTransitionKind.classify(from: shadeHome, to: launcher), .workspaceSwitch)
    }

    // MARK: - Continuous Shape Symmetry, AnimatableData & Spring Overshoot Safety

    func testIslandSurfaceShapesRemainSymmetricAndValidThroughOvershoot() {
        let testCases: [(CGRect, CGFloat, CGFloat)] = [
            // Compact resting notch
            (CGRect(x: 0, y: 0, width: 265, height: 32), 11, 6),
            // Expanded banner / HUD
            (CGRect(x: 0, y: 0, width: 392, height: 118), 22, 8),
            // Wide Liquid Glass Shade
            (CGRect(x: 0, y: 0, width: 1060, height: 213), 36, 18),
            // Floating non-notch pill (shoulder == 0)
            (CGRect(x: 0, y: 0, width: 236, height: 28), 14, 0),
            // Floating expanded non-notch panel
            (CGRect(x: 0, y: 0, width: 532, height: 260), 36, 0),
            // Near-zero floating transition continuity
            (CGRect(x: 0, y: 0, width: 320, height: 64), 18, 0.0005),
            // Spring undershoot (negative radii/shoulders)
            (CGRect(x: 0, y: 0, width: 250, height: 32), -4.5, -2.0),
            // Extreme spring overshoot (radii & shoulders larger than rect)
            (CGRect(x: 0, y: 0, width: 180, height: 28), 300, 120),
        ]

        for (rect, radius, shoulder) in testCases {
            var surface = IslandSurfaceShape(radius: radius, shoulder: shoulder)
            var border = IslandSurfaceBorderShape(radius: radius, shoulder: shoulder)
            var shadowMask = InverseIslandShadowMask(radius: radius, shoulder: shoulder)

            // Verify animatableData conforms and round-trips identically across all three shapes.
            surface.animatableData = AnimatablePair(radius, shoulder)
            border.animatableData = AnimatablePair(radius, shoulder)
            shadowMask.animatableData = AnimatablePair(radius, shoulder)
            XCTAssertEqual(surface.radius, radius)
            XCTAssertEqual(surface.shoulder, shoulder)
            XCTAssertEqual(border.radius, radius)
            XCTAssertEqual(border.shoulder, shoulder)
            XCTAssertEqual(shadowMask.radius, radius)
            XCTAssertEqual(shadowMask.shoulder, shoulder)

            let surfacePath = surface.path(in: rect)
            let borderPath = border.path(in: rect)
            let maskPath = shadowMask.path(in: rect)

            XCTAssertFalse(surfacePath.isEmpty)
            XCTAssertFalse(borderPath.isEmpty)
            XCTAssertFalse(maskPath.isEmpty)

            let sb = surfacePath.boundingRect
            XCTAssertTrue(sb.minX.isFinite && sb.maxX.isFinite && sb.minY.isFinite && sb.maxY.isFinite)
            // Left and right edges must stay strictly symmetrical about rect.midX.
            XCTAssertEqual(sb.midX, rect.midX, accuracy: 0.5)
            XCTAssertGreaterThanOrEqual(sb.minX, rect.minX - 0.5)
            XCTAssertLessThanOrEqual(sb.maxX, rect.maxX + 0.5)
            XCTAssertGreaterThanOrEqual(sb.minY, rect.minY - 0.5)
            XCTAssertLessThanOrEqual(sb.maxY, rect.maxY + 0.5)

            let bb = borderPath.boundingRect
            XCTAssertEqual(bb.midX, rect.midX, accuracy: 0.5)

            let mb = maskPath.boundingRect
            XCTAssertEqual(mb.midX, rect.midX, accuracy: 0.5)
            XCTAssertEqual(mb.width, rect.width + shadowMask.outset * 2, accuracy: 1.0)
        }

        // Degenerate zero-size rect never crashes or produces NaN.
        XCTAssertTrue(IslandSurfaceShape(radius: 20, shoulder: 10).path(in: .zero).isEmpty)
    }

    // MARK: - Rapid Hover & Mid-Flight Interruption Stress Tests

    @MainActor
    func testRapidHoverEnterExitAndInterruptionsLeaveNoStaleCallbacks() {
        let defaults = UserDefaults.standard
        let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }

        defaults.setVolatileDomain([
            "openOnHover": true,
            "hoverDelay": 0.025,
            "hoverCloseDelay": 0.04,
            "haptics": false,
            "sounds": false,
            "notificationSound": false,
            "notificationsEnabled": true,
            "showWidgetsOnHover": true,
        ], forName: UserDefaults.argumentDomain)
        AppSettings.shared.objectWillChange.send()

        let state = IslandState()
        state.activities.silence()
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        let displayA: CGDirectDisplayID = 101
        let displayB: CGDirectDisplayID = 202
        state.managedDisplayIDs = [displayA, displayB]
        state.activeDisplayID = displayA
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        state.geometries[displayA] = NotchGeometry(displayID: displayA, frame: frame, visibleFrame: frame, safeTop: 32, cameraWidth: 185, builtInTouch: false, placement: "edge")
        state.geometries[displayB] = NotchGeometry(displayID: displayB, frame: frame, visibleFrame: frame, safeTop: 0, cameraWidth: nil, builtInTouch: false, placement: "below")

        // 1. Rapid 30x hover-enter / hover-exit oscillation ending outside must settle cleanly collapsed/compact.
        for cycle in 0..<30 {
            state.setHovering(true, on: displayA)
            if cycle % 5 == 0 {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            state.setHovering(false, on: displayA)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        XCTAssertFalse(state.isExpanded, "Stale hover timer fired after 30 rapid enter/exit cycles")
        XCTAssertEqual(state.layout(for: displayA).mode, state.layout(for: displayA).compactEars ? .compact : .collapsed)

        // 2. Rapid enter -> click (openShade) before hoverDelay fires, then closeShade must NOT bounce back to expanded.
        state.setHovering(true, on: displayA)
        state.openShade(on: displayA, tab: .home)
        XCTAssertTrue(state.isShadeOpen)
        XCTAssertFalse(state.isExpanded)
        RunLoop.main.run(until: Date().addingTimeInterval(0.06))
        XCTAssertFalse(state.isExpanded, "Stale hoverWork should have been cancelled when opening Shade")
        state.closeShade()
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        XCTAssertFalse(state.isShadeOpen)
        XCTAssertFalse(state.isExpanded)

        // Wait past closeShade's 0.25s hover suppression window.
        RunLoop.main.run(until: Date().addingTimeInterval(0.26))

        // 3. Hover enter -> let expand -> hover exit -> interrupt mid-collapse with re-enter!
        state.setHovering(true, on: displayA)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(state.isExpanded)
        XCTAssertEqual(state.transitionKind(for: displayA, layout: state.layout(for: displayA)), .expand)

        state.setHovering(false, on: displayA)
        RunLoop.main.run(until: Date().addingTimeInterval(0.015)) // still inside hoverCloseDelay
        state.setHovering(true, on: displayA) // graze recovery!
        RunLoop.main.run(until: Date().addingTimeInterval(0.06))
        XCTAssertTrue(state.isExpanded, "Re-entering during hoverCloseDelay must keep the island expanded")

        // 4. Exit -> let collapse trigger -> interrupt mid-collapse with a Notification Banner!
        state.setHovering(false, on: displayA)
        RunLoop.main.run(until: Date().addingTimeInterval(0.06))
        XCTAssertFalse(state.isExpanded)
        XCTAssertEqual(state.transitionKind(for: displayA, layout: state.layout(for: displayA)), .collapse)

        let note = NotchNotification(
            id: "interrupt.banner",
            bundleID: "com.apple.MobileSMS",
            appName: "Messages",
            title: "Interrupt Test",
            subtitle: "",
            body: "Banner arrived mid-collapse",
            date: Date()
        )
        state.presentBannerOnly(note)
        XCTAssertEqual(state.layout(for: displayA).mode, .banner)
        XCTAssertEqual(state.transitionKind(for: displayA, layout: state.layout(for: displayA)), .liveActivity)
        state.dismissBanner()
        XCTAssertNotEqual(state.layout(for: displayA).mode, .banner)
        XCTAssertEqual(state.transitionKind(for: displayA, layout: state.layout(for: displayA)), .collapse)

        // 5. Workspace switching mid-expansion classifies as workspaceSwitch.
        state.openShade(on: displayA, tab: .home)
        XCTAssertEqual(state.transitionKind(for: displayA, layout: state.layout(for: displayA)), .expand)
        state.openShade(on: displayA, tab: .music)
        XCTAssertEqual(state.transitionKind(for: displayA, layout: state.layout(for: displayA)), .workspaceSwitch)
        state.openShade(on: displayA, tab: .calendar)
        XCTAssertEqual(state.transitionKind(for: displayA, layout: state.layout(for: displayA)), .workspaceSwitch)
        state.closeShade()
        XCTAssertEqual(state.transitionKind(for: displayA, layout: state.layout(for: displayA)), .collapse)

        // 6. Drag-and-drop during transitions cleanly expands & collapses without stuck hover.
        state.setDragTargeted(true, on: displayA)
        XCTAssertEqual(state.layout(for: displayA).mode, .expanded)
        XCTAssertEqual(state.layout(for: displayA).branchID, .hoverCard)
        state.setDragTargeted(false, on: displayA)
        XCTAssertFalse(state.isDragTargeted)

        // 7. Multi-display isolation: hover exit on displayB must NOT cancel pending hover enter on displayA!
        RunLoop.main.run(until: Date().addingTimeInterval(0.28))
        state.setHovering(true, on: displayA)
        state.setHovering(false, on: displayB)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(state.isExpanded, "Hover exit on display B must not cancel pending hover enter on display A")
        XCTAssertEqual(state.activeDisplayID, displayA)
        state.setHovering(false, on: displayA)
        RunLoop.main.run(until: Date().addingTimeInterval(0.06))
        XCTAssertFalse(state.isExpanded)
    }

    @MainActor
    func testDragHandoffAndBannerTakePriorityOverInstantHover() {
        let defaults = UserDefaults.standard
        let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }
        defaults.setVolatileDomain(["openOnHover": true, "hoverDelay": 0.0, "hoverCloseDelay": 0.0,
                                    "notificationSound": false, "notificationsEnabled": true,
                                    "haptics": false, "sounds": false], forName: UserDefaults.argumentDomain)
        let state = IslandState()
        let a: CGDirectDisplayID = 501, b: CGDirectDisplayID = 502
        state.managedDisplayIDs = [a, b]
        state.setHovering(true, on: a)
        XCTAssertTrue(state.isExpanded)
        state.setDragTargeted(true, on: a)
        state.setDragTargeted(true, on: b)
        state.setDragTargeted(false, on: a)
        state.setHovering(true, on: a)
        XCTAssertEqual(state.activeDisplayID, b)
        XCTAssertTrue(state.isDragTargeted)
        XCTAssertEqual(state.layout(for: b).branchID, .hoverCard)
        state.setDragTargeted(false, on: b)
        XCTAssertFalse(state.isExpanded)
        state.presentBannerOnly(NotchNotification(id: "hover-priority", bundleID: "com.apple.MobileSMS",
            appName: "Messages", title: "Test", subtitle: "", body: "Interrupted hover", date: Date()))
        state.setHovering(true, on: a)
        state.dismissBanner()
        XCTAssertFalse(state.isExpanded)
        state.hiddenDisplayIDs = [b]
        state.setHovering(true, on: b)
        XCTAssertFalse(state.isExpanded)
        state.setHovering(true, on: a)
        XCTAssertTrue(state.isExpanded)
        state.setRenderedSurfaceSize(CGSize(width: 900, height: 200), for: a)
        state.dockWidths[a] = 196
        _ = state.transitionKind(for: a, layout: state.layout(for: a))
        state.removePanelState(for: a)
        XCTAssertFalse(state.isExpanded)
        XCTAssertNil(state.dockWidths[a])
        XCTAssertEqual(state.renderedSurfaceSize(for: a), .zero)
        XCTAssertEqual(state.transitionKind(for: a, layout: IslandLayout()), .compactResize)
    }

    @MainActor
    func testClosedPanelReleasesPreviousWorkspaceClickAreaImmediately() {
        _ = NSApplication.shared
        let state = IslandState()
        let id = state.activeDisplayID
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let geo = NotchGeometry(displayID: id, frame: frame, visibleFrame: frame, safeTop: 32,
                                cameraWidth: 185, builtInTouch: false, placement: "edge")
        let panel = NotchPanel(state: state, geometry: geo)
        defer { panel.close() }
        state.setRenderedSurfaceSize(CGSize(width: 992, height: 320), for: id)
        let top = geo.islandFrame.maxY
        XCTAssertTrue(panel.isPointInsideIsland(NSPoint(x: frame.midX, y: top - 12)))
        XCTAssertFalse(panel.isPointInsideIsland(NSPoint(x: frame.midX + 380, y: top - 12)))
        XCTAssertFalse(panel.isPointInsideIsland(NSPoint(x: frame.midX, y: top - 120)))
    }

    // MARK: - Opt-In Non-Notch, Normal, Liquid Glass & Rapid-Transition Rendering Audit

    /// Measure the rendered edges, since layout reports the destination even mid-spring.
    /// The lower quartile across the center ignores icons, text and the highlight.
    private func dockGap(in bitmap: NSBitmapImageRep) -> CGFloat? {
        let scale = CGFloat(bitmap.pixelsWide) / bitmap.size.width
        let rows = (0..<Int(bitmap.size.height)).map { row -> CGFloat in
            let samples = stride(from: -66, through: 66, by: 11).compactMap { offset in
                bitmap.colorAt(x: bitmap.pixelsWide / 2 + Int(CGFloat(offset) * scale),
                               y: Int(CGFloat(row) * scale))?.usingColorSpace(.deviceRGB)?.greenComponent
            }
            return samples.isEmpty ? 0 : samples.sorted()[samples.count / 4]
        }
        // On the light demo background the shell ends at a sharp dark-to-light edge.
        guard let bottom = (29..<(rows.count - 1)).first(where: {
            rows[$0] > 0.55 && rows[$0] - rows[$0 - 2] > 0.26
        }) else { return nil }
        // A nearly transparent dock can be indistinguishable from the backdrop.
        guard let dock = ((bottom + 2)..<max(bottom + 2, rows.count - 5)).first(where: {
            rows[$0 - 2] - rows[$0] > 0.08 && rows[$0 + 4] < rows[$0 - 2] - 0.05
        }) else { return nil }
        return CGFloat(dock - bottom)
    }

    @MainActor
    func testMotionSequenceAndNonNotchFloatingPillRenderAudit() throws {
        guard let path = ProcessInfo.processInfo.environment["ISLAND_REVIEW_PATH"],
              ProcessInfo.processInfo.environment["KRAMAISLAND_DEMO"] == "1" else {
            throw XCTSkip("Run with KRAMAISLAND_DEMO=1 and ISLAND_REVIEW_PATH set")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        _ = NSApplication.shared

        let defaults = UserDefaults.standard
        let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }

        defaults.setVolatileDomain([
            "islandWidth": 920,
            "islandHeight": 244,
            "islandDisplaySizesJSON": "",
            "shadeStartTab": "home",
            "showWidgetsOnHover": true,
            "islandShadow": true,
            "openOnHover": true,
            "hoverDelay": 0.02,
            "hoverCloseDelay": 0.04,
            "compactDock": true,
            "compactDockStyle": "icons",
            "translucentShade": true,
            "mediaEnabled": true,
            "calendarEnabled": true,
            "timerEnabled": true,
            "shelfEnabled": true,
            "notificationsEnabled": true,
            "haptics": false,
            "sounds": false,
            "timerLiveActivityEnabled": false,
            "downloadLiveActivityEnabled": false,
            "homeWidgetOrder": HomeWidget.defaults.map(\.rawValue),
        ], forName: UserDefaults.argumentDomain)
        AppSettings.shared.objectWillChange.send()

        let state = IslandState()
        state.timer.onActivityChange = { _ in }
        state.seedDemo()
        let id = state.activeDisplayID
        state.managedDisplayIDs = [id]
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        state.geometries[id] = NotchGeometry(displayID: id, frame: frame, visibleFrame: frame, safeTop: 32,
                                             cameraWidth: 185, builtInTouch: false, placement: "edge")

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 520), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isOpaque = false
        window.ignoresMouseEvents = true
        window.setFrameOrigin(NSPoint(x: -40000, y: -40000))
        window.alphaValue = 0.01
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)

        let host = NSHostingView(rootView: NotchView(state: state, displayID: id)
            .background(LinearGradient(colors: [Color(red: 0.78, green: 0.86, blue: 0.96),
                                                Color(red: 0.68, green: 0.76, blue: 0.88)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)))
        host.sizingOptions = []
        window.contentView = host

        @discardableResult
        func snap(_ name: String) throws -> NSBitmapImageRep {
            host.layoutSubtreeIfNeeded()
            let rect = CGRect(x: 40, y: host.isFlipped ? 0 : host.bounds.height - 300, width: host.bounds.width - 80, height: 300).integral
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: rect))
            host.cacheDisplay(in: rect, to: rep)
            let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            try data.write(to: directory.appending(path: name + ".png"), options: .atomic)
            return rep
        }

        // Let demo media seed settle in compact state.
        RunLoop.main.run(until: Date().addingTimeInterval(0.55))
        try snap("motion-01-compact")

        // Measure 25 rapid toggle/layout transition passes for layout budget diagnostics.
        let t0 = CFAbsoluteTimeGetCurrent()
        for i in 0..<25 {
            if i % 2 == 0 {
                state.openShade(on: id, tab: .home)
            } else {
                state.closeShade()
            }
            host.layoutSubtreeIfNeeded()
        }
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        NSLog("KramaIsland MotionTests: 25 rapid open/close layout passes completed in %.2f ms (%.2f ms/transition)", elapsedMs, elapsedMs / 25.0)
        // Generous ceiling to catch runaway layout loops on a loaded debug runner.
        XCTAssertLessThan(elapsedMs, 1500.0)

        // Capture expansion -> settled -> workspace switch -> collapse sequence.
        state.closeShade()
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))

        state.openShade(on: id, tab: .home)
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        let opening = try snap("motion-02-expand-mid")
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        let settled = try snap("motion-03-expand-settled")
        let gap = state.layout(for: id).dockSpacing
        XCTAssertEqual(try XCTUnwrap(dockGap(in: settled)), gap, accuracy: 2)
        if let openingGap = dockGap(in: opening) {
            XCTAssertLessThanOrEqual(openingGap, gap + 2, "Dock jumped to the final position before the shell")
        }

        // Verify the tethered floating dock receives AppKit hit-testing cleanly at its settled position.
        let settledSize = state.renderedSurfaceSize(for: id)
        XCTAssertEqual(settledSize.height, 213, accuracy: 1)
        let dockYFromTop = settledSize.height - state.layout(for: id).dockBarHeight / 2
        let dockPointInHost = NSPoint(
            x: host.bounds.midX,
            y: host.isFlipped ? dockYFromTop : host.bounds.height - dockYFromTop
        )
        XCTAssertNotNil(host.hitTest(dockPointInHost), "Floating dock must remain hit-testable when tethered below the shell")

        state.openShade(on: id, tab: .music)
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        try snap("motion-04-workspace-music")

        state.closeShade()
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        let closing = try snap("motion-05-collapse-mid")
        if let closingGap = dockGap(in: closing) {
            XCTAssertLessThanOrEqual(closingGap, gap + 2)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        try snap("motion-06-collapse-settled")
        XCTAssertEqual(state.renderedSurfaceSize(for: id).height, 32, accuracy: 1)
        try MotionPreview.write(host: host, state: state, directory: directory)

        // Non-notch floating pill display geometry verification.
        let extFrame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let extVisible = CGRect(x: 0, y: 0, width: 1920, height: 1052)
        state.geometries[id] = NotchGeometry(displayID: id, frame: extFrame, visibleFrame: extVisible, safeTop: 0,
                                             cameraWidth: nil, builtInTouch: false, placement: "below")
        state.objectWillChange.send()
        RunLoop.main.run(until: Date().addingTimeInterval(0.40))
        try snap("motion-07-floating-compact")

        state.openShade(on: id, tab: .home)
        RunLoop.main.run(until: Date().addingTimeInterval(0.50))
        try snap("motion-08-floating-expanded")
        XCTAssertEqual(state.geometry(for: id).floatsBelowMenu, true)
        XCTAssertEqual(state.renderedSurfaceSize(for: id).width, state.layout(for: id).surfaceWidth(state.geometry(for: id)), accuracy: 1)
    }

    @MainActor
    func testMusicSubtitlesToShelfWidthTransitionReportsAccurateSurfaceSize() throws {
        _ = NSApplication.shared
        let defaults = UserDefaults.standard
        let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }

        defaults.setVolatileDomain([
            "islandWidth": 1024, "islandHeight": 244, "islandDisplaySizesJSON": "",
            "shadeStartTab": "home", "showWidgetsOnHover": true,
            "compactDock": true, "compactDockStyle": "icons",
            "translucentShade": true, "mediaEnabled": true, "shelfEnabled": true,
            "haptics": false, "sounds": false,
            "timerLiveActivityEnabled": false, "downloadLiveActivityEnabled": false,
        ], forName: UserDefaults.argumentDomain)
        AppSettings.shared.objectWillChange.send()

        let state = IslandState()
        state.timer.onActivityChange = { _ in }
        state.seedDemo()
        let id = state.activeDisplayID
        state.managedDisplayIDs = [id]
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        state.geometries[id] = NotchGeometry(displayID: id, frame: frame, visibleFrame: frame, safeTop: 32,
                                             cameraWidth: 185, builtInTouch: false, placement: "edge")

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1160, height: 680), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isOpaque = false
        window.ignoresMouseEvents = true
        window.setFrameOrigin(NSPoint(x: -40000, y: -40000))
        window.alphaValue = 0.01
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        let host = NSHostingView(rootView: NotchView(state: state, displayID: id))
        host.sizingOptions = []
        window.contentView = host

        state.openShade(tab: .music)
        RunLoop.main.run(until: Date().addingTimeInterval(0.55))
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(state.renderedSurfaceSize(for: id).width, 432, accuracy: 1, "music")

        state.musicSubtitlesOpen = true
        state.objectWillChange.send()
        RunLoop.main.run(until: Date().addingTimeInterval(0.55))
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(state.renderedSurfaceSize(for: id).width, 736, accuracy: 1, "music-subtitles")

        state.musicSubtitlesExpanded = true
        state.objectWillChange.send()
        RunLoop.main.run(until: Date().addingTimeInterval(0.55))
        host.layoutSubtreeIfNeeded()

        state.musicSubtitlesExpanded = false
        state.musicSubtitlesOpen = false
        state.objectWillChange.send()
        state.openShade(tab: .shelf)
        RunLoop.main.run(until: Date().addingTimeInterval(0.85))
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(state.renderedSurfaceSize(for: id).width, 568, accuracy: 1, "shelf after subtitles")
    }
}
