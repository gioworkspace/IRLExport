import XCTest

final class ScanFlowStateMachineTests: XCTestCase {
    private let failure = ScanFailure(kind: .reconstructionFailed, message: "x", recovery: .retryReconstruction)

    func testHappyPath() throws {
        var machine = ScanFlowStateMachine()
        try machine.transition(to: .preparing)
        try machine.transition(to: .capturing)
        try machine.transition(to: .finishingCapture)
        try machine.transition(to: .reconstructing)
        try machine.transition(to: .validating)
        let id = UUID()
        try machine.transition(to: .completed(id))
        XCTAssertEqual(machine.phase, .completed(id))
        try machine.transition(to: .idle)
    }

    func testReconstructionCannotStartWhileCapturing() {
        var machine = ScanFlowStateMachine()
        XCTAssertNoThrow(try machine.transition(to: .preparing))
        XCTAssertNoThrow(try machine.transition(to: .capturing))
        XCTAssertThrowsError(try machine.transition(to: .reconstructing)) { error in
            XCTAssertEqual(error as? ScanFlowTransitionError, .invalid(from: "capturing", to: "reconstructing"))
        }
        XCTAssertEqual(machine.phase, .capturing, "A rejected transition must not change state")
    }

    func testDuplicateStartIsRejected() throws {
        var machine = ScanFlowStateMachine()
        try machine.transition(to: .preparing)
        XCTAssertThrowsError(try machine.transition(to: .preparing))
        try machine.transition(to: .capturing)
        XCTAssertThrowsError(try machine.transition(to: .capturing))
    }

    func testCompletedCannotGoBackToCapturing() throws {
        var machine = ScanFlowStateMachine()
        try machine.transition(to: .reconstructing)
        try machine.transition(to: .validating)
        try machine.transition(to: .completed(UUID()))
        XCTAssertThrowsError(try machine.transition(to: .capturing))
        XCTAssertThrowsError(try machine.transition(to: .reconstructing))
    }

    func testRetryReconstructionAfterFailure() throws {
        var machine = ScanFlowStateMachine()
        try machine.transition(to: .reconstructing)
        try machine.transition(to: .failed(failure))
        try machine.transition(to: .reconstructing)
        XCTAssertEqual(machine.phase, .reconstructing)
    }

    func testCancellationPaths() throws {
        var capture = ScanFlowStateMachine()
        try capture.transition(to: .preparing)
        try capture.transition(to: .capturing)
        try capture.transition(to: .cancelling)
        try capture.transition(to: .cancelled)
        try capture.transition(to: .idle)

        var lateCancel = ScanFlowStateMachine()
        try lateCancel.transition(to: .reconstructing)
        try lateCancel.transition(to: .cancelling)
        // The model finished before cancellation took effect: it is validated and kept.
        try lateCancel.transition(to: .validating)
    }

    func testValidatingCannotBeCancelledMidway() throws {
        var machine = ScanFlowStateMachine()
        try machine.transition(to: .reconstructing)
        try machine.transition(to: .validating)
        XCTAssertThrowsError(try machine.transition(to: .cancelling))
    }

    func testTokensDetectStaleCallbacks() throws {
        var machine = ScanFlowStateMachine()
        let first = try machine.transition(to: .preparing)
        XCTAssertTrue(machine.isCurrent(first))
        try machine.transition(to: .cancelled)
        XCTAssertFalse(machine.isCurrent(first), "A callback from the preparing phase must be ignored after cancel")
    }

    func testRejectedTransitionKeepsTokenValid() throws {
        var machine = ScanFlowStateMachine()
        let token = try machine.transition(to: .preparing)
        XCTAssertThrowsError(try machine.transition(to: .validating))
        XCTAssertTrue(machine.isCurrent(token))
    }

    func testResetInvalidatesTokens() throws {
        var machine = ScanFlowStateMachine()
        let token = try machine.transition(to: .preparing)
        machine.reset()
        XCTAssertEqual(machine.phase, .idle)
        XCTAssertFalse(machine.isCurrent(token))
    }

    func testBusyPhases() {
        XCTAssertTrue(ScanPhase.capturing.isBusy)
        XCTAssertTrue(ScanPhase.reconstructing.isBusy)
        XCTAssertTrue(ScanPhase.cancelling.isBusy)
        XCTAssertFalse(ScanPhase.idle.isBusy)
        XCTAssertFalse(ScanPhase.failed(failure).isBusy)
        XCTAssertFalse(ScanPhase.completed(UUID()).isBusy)
    }

    func testEveryPhaseHasAtLeastOneExit() {
        let phases: [ScanPhase] = [.idle, .preparing, .capturing, .finishingCapture, .reconstructing,
                                   .validating, .completed(UUID()), .cancelling, .cancelled, .failed(failure)]
        for phase in phases {
            let hasExit = phases.contains { ScanFlowStateMachine.canTransition(from: phase, to: $0) }
            XCTAssertTrue(hasExit, "\(phase.name) is a dead end")
        }
    }
}
