import SwiftUI
import XCTest
@testable import OrbitoaApp

@MainActor
final class FocusTimerFlowTests: XCTestCase {
    func testRunningPlusOneMinuteExtendsCountdownAndEndTime() {
        let start = Date(timeIntervalSince1970: 1_766_142_000)
        let state = FocusTimerState(
            taskTitle: "Focus",
            taskEmoji: "⏳",
            badgeColor: .cream,
            totalSeconds: 900,
            remainingSeconds: 900,
            phase: .idle
        )
        let viewModel = FocusTimerViewModel(initialState: state, now: { start })

        viewModel.togglePlayPause()
        XCTAssertEqual(viewModel.displayPhase, .running)
        let beforeRange = viewModel.activeSessionTimeRangeText

        viewModel.adjustTime(minutes: 1)
        XCTAssertEqual(viewModel.state.totalSeconds, 960)
        XCTAssertEqual(viewModel.state.remainingSeconds, 960)
        XCTAssertNotEqual(viewModel.activeSessionTimeRangeText, beforeRange)

        viewModel.togglePlayPause()
        XCTAssertEqual(viewModel.displayPhase, .paused)

        viewModel.togglePlayPause()
        XCTAssertEqual(viewModel.displayPhase, .running)

        viewModel.reset()
        XCTAssertEqual(viewModel.displayPhase, .idle)
    }

    func testTaskQuickActionSheetInitializesWithExpectedTaskAndCallbacks() {
        let task = OrbitoaTask(
            title: "Prepare breakfast",
            emoji: "🍳",
            badgeColor: .sage,
            durationMinutes: 15
        )
        let list = TaskList(name: "Morning", iconName: "sun.max")
        var didEdit = false
        var movedListID: UUID?
        var didStart = false
        var didSkip = false
        var didSchedule = false

        let sheet = TaskQuickActionSheet(
            task: task,
            lists: [list],
            onEdit: { didEdit = true },
            onMoveToList: { movedListID = $0 },
            onStartTask: { didStart = true },
            onSkipTask: { didSkip = true },
            onSchedule: { didSchedule = true }
        )

        sheet.onEdit()
        sheet.onMoveToList(list.id)
        sheet.onStartTask()
        sheet.onSkipTask()
        sheet.onSchedule()

        XCTAssertTrue(didEdit)
        XCTAssertEqual(movedListID, list.id)
        XCTAssertTrue(didStart)
        XCTAssertTrue(didSkip)
        XCTAssertTrue(didSchedule)
    }
}
