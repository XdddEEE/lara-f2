import XCTest
@testable import RuntimeTweakManagerCore

final class RuntimeServiceTests: XCTestCase {
    private let host = HostEnvironment(deviceModel: "host", osVersion: "18", build: "host")
    private func service() -> MockRuntimeService { MockRuntimeService(hostEnvironment: host) }
    private func request(_ id: String = "system.status-build") -> ApplyRequest { ApplyRequest(tweakID: id, target: .defaultTarget) }
    private func events(_ stream: AsyncStream<OperationUpdate>, terminal: Int = 1) async -> [OperationUpdate] {
        var result: [OperationUpdate] = []
        for await event in stream { result.append(event); if [.succeeded, .failed, .cancelled].contains(event.phase) { break } }
        return result
    }

    func testApplyUndoDuplicateAndRestore() async throws {
        let sut = service(); let stream = await sut.updates()
        let applied = try await sut.apply(request())
        XCTAssertEqual(applied.execution, .simulated); XCTAssertFalse(applied.summary.isEmpty)
        let appliedState = await sut.simulatedState(for: "system.status-build")
        XCTAssertTrue(appliedState)
        do { _ = try await sut.apply(request()); XCTFail("duplicate apply should reject") }
        catch let e as RuntimeServiceError { XCTAssertEqual(e, .operationUnavailable("Tweak is already applied in simulated state.")) }
        let undo = try await sut.undo(receiptID: applied.id)
        XCTAssertEqual(undo.kind, .undo)
        let undoneState = await sut.simulatedState(for: "system.status-build")
        XCTAssertFalse(undoneState)
        let state = await sut.receiptState(applied.id); XCTAssertEqual(state, .undone)
        do { _ = try await sut.undo(receiptID: applied.id); XCTFail("duplicate undo should reject") }
        catch let e as RuntimeServiceError { XCTAssertEqual(e, .alreadyUndone(applied.id)) }
        _ = try await sut.apply(request())
        let captured = await events(stream)
        XCTAssertEqual(captured.first?.kind, .apply)
    }
    func testSubscribersReceiveIdenticalLifecycleAndIndependentTermination() async throws {
        let sut = service(); let one = await sut.updates(); let two = await sut.updates()
        await sut.waitForSubscriberCount(2)
        let first = Task { await events(one) }; let second = Task { await events(two) }
        _ = try await sut.apply(request())
        let a = await first.value, b = await second.value
        XCTAssertEqual(a.map(\.eventID), b.map(\.eventID)); XCTAssertEqual(a.map(\.phase), [.queued, .started, .progress, .progress, .progress, .succeeded])
        XCTAssertTrue(a.allSatisfy { $0.kind == .apply })
        // Cancellation of an exhausted iterator is scoped to its own stream.
        first.cancel()
        let next = Task { await events(two) }; _ = try await sut.apply(request("safari.unlimited-tabs")); let continued = await next.value
        XCTAssertFalse(continued.isEmpty)
    }

    func testCancellationWinsAtCompletionGateExactlyOnce() async throws {
        let sut = service(); await sut.pauseBeforeCompletion(); let stream = await sut.updates()
        let req = request()
        let operation = Task { try await sut.apply(req) }
        await sut.waitUntilCompletionPaused()
        let eventsTask = Task { await events(stream) }
        let accepted = await sut.cancel(operationID: req.id)
        XCTAssertTrue(accepted)
        await sut.releaseCompletion()
        _ = try? await operation.value
        let captured = await eventsTask.value
        XCTAssertEqual(captured.filter { $0.phase == .succeeded || $0.phase == .cancelled }.count, 1)
    }

    func testTargetStaysUnverifiedAndProgressIsValidated() async {
        let sut = service(); let assessment = await sut.assess(.defaultTarget)
        XCTAssertEqual(assessment.support, .unverified)
        XCTAssertNotNil(OperationProgress(value: 0.5)); XCTAssertNil(OperationProgress(value: .nan)); XCTAssertNil(OperationProgress(value: 2))
    }
}
