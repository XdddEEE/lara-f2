import Foundation

public actor MockRuntimeService: RuntimeService {
    private enum OperationState { case running(id: UUID, kind: OperationKind), cancelRequested(id: UUID, kind: OperationKind), terminal(id: UUID, kind: OperationKind, phase: OperationPhase) }
    private struct StoredReceipt { let receipt: OperationReceipt; var state: ReceiptState; let previousValue: Bool? }
    private struct Subscriber { let continuation: AsyncStream<OperationUpdate>.Continuation }
    private let host: HostEnvironment
    private let delay: UInt64
    private var target: TargetIdentity
    private var operation: OperationState?
    private var completionPaused = false
    private var receipts: [UUID: StoredReceipt] = [:]
    private var simulatedState: [String: Bool] = [:]
    private var subscribers: [UUID: Subscriber] = [:]
    #if DEBUG
    private var forcedFailure: String?
    private var pauseAtCompletion = false
    private var completionContinuation: CheckedContinuation<Void, Never>?
    public func configureFailure(_ message: String?) { forcedFailure = message }
    public func pauseBeforeCompletion() { pauseAtCompletion = true }
    public func releaseCompletion() { pauseAtCompletion = false; completionContinuation?.resume(); completionContinuation = nil }
    public func subscriberCount() -> Int { subscribers.count }
    public func waitUntilCompletionPaused() async { while !completionPaused { await Task.yield() } }
    #endif

    public init(hostEnvironment: HostEnvironment, selectedTarget: TargetIdentity = .defaultTarget, operationDelayNanoseconds: UInt64 = 20_000_000) {
        host = hostEnvironment; target = selectedTarget; delay = operationDelayNanoseconds
    }
    public func hostEnvironment() -> HostEnvironment { host }
    public func selectedTarget() -> TargetIdentity { target }
    public func assess(_ target: TargetIdentity) -> TargetAssessment { Self.assessment(target) }
    public func selectTarget(_ target: TargetIdentity) -> TargetAssessment { self.target = target; return Self.assessment(target) }
    public func status() -> RuntimeStatus { .init(mode: .mock, summary: "Simulated only; no device operations are available.") }
    public func capabilities() -> [RuntimeCapability] { [RuntimeCapability(id: "simulation", title: "Simulation", explanation: "Mock state only.", availability: .simulated)] }
    public func catalog() -> [TweakDescriptor] { Self.entries }
    public func availability(for tweakID: String) -> TweakAvailability {
        let exists = Self.entries.contains { $0.id == tweakID }
        return .init(tweakID: tweakID, available: exists, explanation: exists ? "Simulated workflow only; real device operation unavailable." : "Unknown tweak.")
    }
    public func simulatedState(for tweakID: String) -> Bool { simulatedState[tweakID] ?? false }
    public func receiptState(_ receiptID: UUID) -> ReceiptState? { receipts[receiptID]?.state }
    public func receipt(_ receiptID: UUID) -> OperationReceipt? { receipts[receiptID]?.receipt }
    #if DEBUG
    public func waitForSubscriberCount(_ count: Int) async {
        while subscribers.count < count { await Task.yield() }
    }
    #endif

    public func updates() -> AsyncStream<OperationUpdate> {
        let id = UUID()
        return AsyncStream(bufferingPolicy: .unbounded) { continuation in
            subscribers[id] = Subscriber(continuation: continuation)
            continuation.onTermination = { [weak self] _ in Task { await self?.removeSubscriber(id) } }
        }
    }
    public func apply(_ request: ApplyRequest) async throws -> OperationReceipt {
        // Admission is complete before any lifecycle event is published.
        guard !hasActiveOperation else { throw RuntimeServiceError.busy }
        guard request.target == target else { throw RuntimeServiceError.operationUnavailable("Request target is not selected.") }
        guard availability(for: request.tweakID).available else { throw RuntimeServiceError.tweakUnavailable("Unknown tweak.") }
        guard simulatedState[request.tweakID] != true else { throw RuntimeServiceError.operationUnavailable("Tweak is already applied in simulated state.") }
        let prior = simulatedState[request.tweakID]
        reserve(request.id, .apply)
        do {
            try await work(id: request.id, kind: .apply)
            #if DEBUG
            if let forcedFailure { throw RuntimeServiceError.simulatedFailure(forcedFailure) }
            #endif
            await completionBarrier()
            return try commitApply(id: request.id, request: request, prior: prior)
        } catch { failOrCancel(id: request.id, kind: .apply, error: error); throw normalized(error) }
    }
    public func undo(receiptID: UUID) async throws -> OperationReceipt {
        guard !hasActiveOperation else { throw RuntimeServiceError.busy }
        guard let stored = receipts[receiptID] else { throw RuntimeServiceError.receiptNotFound(receiptID) }
        guard stored.state != .undone else { throw RuntimeServiceError.alreadyUndone(receiptID) }
        guard stored.receipt.undoAvailability == .available else { throw RuntimeServiceError.undoUnavailable("No restoration snapshot.") }
        let id = UUID(); reserve(id, .undo)
        do {
            try await work(id: id, kind: .undo)
            await completionBarrier()
            return try commitUndo(id: id, receiptID: receiptID, stored: stored)
        } catch { failOrCancel(id: id, kind: .undo, error: error); throw normalized(error) }
    }
    public func cancel(operationID: UUID) -> Bool {
        guard case let .running(id, kind)? = operation, id == operationID else { return false }
        operation = .cancelRequested(id: id, kind: kind)
        return true
    }
    private var hasActiveOperation: Bool {
        switch operation { case .running, .cancelRequested: return true; default: return false }
    }
    private func reserve(_ id: UUID, _ kind: OperationKind) {
        operation = .running(id: id, kind: kind)
        emit(id, kind, .queued, 0, "Queued simulated operation.")
        emit(id, kind, .started, 0, "Started simulated operation.")
    }
    private func work(id: UUID, kind: OperationKind) async throws {
        for p in [0.25, 0.6, 0.9] {
            try ensureRunning(id, kind)
            try await Task.sleep(nanoseconds: delay)
            try ensureRunning(id, kind)
            emit(id, kind, .progress, p, "Simulating; device unchanged.")
        }
        try ensureRunning(id, kind)
    }
    private func ensureRunning(_ id: UUID, _ kind: OperationKind) throws {
        switch operation {
        case .running(let current, _) where current == id: return
        case .cancelRequested(let current, _) where current == id:
            terminal(id, kind, .cancelled, nil, "Cancelled; device unchanged."); throw RuntimeServiceError.cancelled
        default: throw RuntimeServiceError.cancelled
        }
    }
    private func commitApply(id: UUID, request: ApplyRequest, prior: Bool?) throws -> OperationReceipt {
        try ensureRunning(id, .apply)
        // Linearization point: this actor-isolated, suspension-free block changes state,
        // creates the receipt, and commits the sole succeeded terminal transition.
        simulatedState[request.tweakID] = true
        let receipt = OperationReceipt(operationID: id, tweakID: request.tweakID, target: request.target, kind: .apply, execution: .simulated,
            summary: "Simulated apply only; device unchanged.", undoAvailability: .available)
        receipts[receipt.id] = StoredReceipt(receipt: receipt, state: .applied, previousValue: prior)
        terminal(id, .apply, .succeeded, 1, receipt.summary)
        return receipt
    }
    private func commitUndo(id: UUID, receiptID: UUID, stored: StoredReceipt) throws -> OperationReceipt {
        try ensureRunning(id, .undo)
        // Same linearization rule as apply: no await between decision and state/event commit.
        if let prior = stored.previousValue { simulatedState[stored.receipt.tweakID] = prior }
        else { simulatedState.removeValue(forKey: stored.receipt.tweakID) }
        receipts[receiptID]?.state = .undone
        let receipt = OperationReceipt(operationID: id, tweakID: stored.receipt.tweakID, target: stored.receipt.target, kind: .undo, execution: .simulated,
            summary: "Simulated undo only; device unchanged.", undoAvailability: .unavailable(reason: "Undo receipt is not reversible."))
        receipts[receipt.id] = StoredReceipt(receipt: receipt, state: .applied, previousValue: nil)
        terminal(id, .undo, .succeeded, 1, receipt.summary)
        return receipt
    }
    private func failOrCancel(id: UUID, kind: OperationKind, error: Error) {
        if case .terminal(let current, _, _)? = operation, current == id { return }
        if case .cancelRequested(let current, _) = operation, current == id {
            terminal(id, kind, .cancelled, nil, "Cancelled; device unchanged.")
        } else { terminal(id, kind, .failed, nil, String(describing: error)) }
    }
    private func terminal(_ id: UUID, _ kind: OperationKind, _ phase: OperationPhase, _ progress: Double?, _ message: String) {
        guard case .running(let current, _) = operation, current == id else {
            guard case .cancelRequested(let current, _) = operation, current == id, phase == .cancelled else { return }
            operation = .terminal(id: id, kind: kind, phase: phase)
            emit(id, kind, phase, progress, message); return
        }
        operation = .terminal(id: id, kind: kind, phase: phase)
        emit(id, kind, phase, progress, message)
    }
    private func normalized(_ error: Error) -> Error { (error as? RuntimeServiceError) ?? RuntimeServiceError.simulatedFailure(String(describing: error)) }
    private func completionBarrier() async {
        #if DEBUG
        if pauseAtCompletion {
            completionPaused = true
            await withCheckedContinuation { completionContinuation = $0 }
            completionPaused = false
        }
        #endif
    }
    private func emit(_ id: UUID, _ kind: OperationKind, _ phase: OperationPhase, _ value: Double?, _ message: String) {
        let progress = value.flatMap(OperationProgress.init(value:))
        let event = OperationUpdate(operationID: id, kind: kind, phase: phase, progress: progress, message: message)
        for subscriber in subscribers.values { subscriber.continuation.yield(event) }
    }
    private func removeSubscriber(_ id: UUID) { subscribers.removeValue(forKey: id) }
    private static func assessment(_ target: TargetIdentity) -> TargetAssessment { .init(target: target, support: .unverified, explanation: "No authoritative compatibility evidence; target remains unverified.") }
    private static let entries: [TweakDescriptor] = [
        .init(id: "system.status-build", categoryID: "system", title: "Show build number", summary: "Metadata only.", reversibility: .init(kind: .unknown)),
        .init(id: "safari.unlimited-tabs", categoryID: "safari", title: "Unlimited Safari tabs", summary: "Metadata only.", reversibility: .init(kind: .unknown))
    ]
}
public extension TargetIdentity { static let defaultTarget = TargetIdentity(deviceModel: "iPhone18,1", osVersion: "27.0.1", build: "24A446") }
