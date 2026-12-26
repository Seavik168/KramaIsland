import XCTest
@testable import KramaIsland

final class KramaIntentsAndSkillsTests: XCTestCase {
    @MainActor func testIntentDispatcherControlsTimerAndCustomActivity() {
        // The sample notification must not outlive this test in the app-wide HUD.
        let state = IslandState(activities: ActivityCenter())
        let startMsg = KramaIntentDispatcher.startTimer(minutes: 15, on: state)
        XCTAssertTrue(startMsg.contains("15-minute"))
        XCTAssertTrue(state.timer.isActive)
        XCTAssertTrue(state.timer.isRunning)

        let pauseMsg = KramaIntentDispatcher.toggleTimer(on: state)
        XCTAssertTrue(pauseMsg.contains("Paused"))
        XCTAssertFalse(state.timer.isRunning)

        let resumeMsg = KramaIntentDispatcher.toggleTimer(on: state)
        XCTAssertTrue(resumeMsg.contains("Resumed"))
        XCTAssertTrue(state.timer.isRunning)

        let stopMsg = KramaIntentDispatcher.stopTimer(on: state)
        XCTAssertTrue(stopMsg.contains("Stopped"))
        XCTAssertFalse(state.timer.isActive)

        let customMsg = KramaIntentDispatcher.postCustomActivity(
            title: "CI Passed",
            subtitle: "main · 48 tests",
            symbol: "checkmark.circle.fill",
            durationSeconds: 5,
            on: state
        )
        XCTAssertTrue(customMsg.contains("CI Passed"))

        let emptyMsg = KramaIntentDispatcher.postCustomActivity(title: "   ", on: state)
        XCTAssertTrue(emptyMsg.contains("Provide a title"))
    }

    func testSkillsBundleContainsValidSkillFrontmatter() throws {
        let testFile = URL(fileURLWithPath: #filePath)
        let repoRoot = testFile
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let skillsDir = repoRoot
            .appendingPathComponent("Resources")
            .appendingPathComponent("KramaIsland.skillsbundle")
            .appendingPathComponent("Skills")

        let expectedSkills = ["focus-session", "privacy-and-security", "workspace-control"]
        for skill in expectedSkills {
            let path = skillsDir.appendingPathComponent(skill).appendingPathComponent("SKILL.md")
            let content = try String(contentsOf: path, encoding: .utf8)
            XCTAssertTrue(content.hasPrefix("---\n"), "\(skill)/SKILL.md must begin with YAML frontmatter")
            XCTAssertTrue(content.contains("name: \(skill)"), "\(skill)/SKILL.md must declare matching name")
            XCTAssertTrue(content.contains("description:"), "\(skill)/SKILL.md must declare description")
        }
    }
}
