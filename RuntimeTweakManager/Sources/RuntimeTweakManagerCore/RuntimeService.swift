import Foundation

public protocol RuntimeService: Sendable {
    func hostEnvironment() async -> HostEnvironment
    func selectedTarget() async -> TargetIdentity
    func assess(_ target: TargetIdentity) async -> TargetAssessment
    func selectTarget(_ target: TargetIdentity) async -> TargetAssessment
    func status() async -> RuntimeStatus
    func capabilities() async -> [RuntimeCapability]
    func catalog() async -> [TweakDescriptor]
    func availability(for tweakID: String) async -> TweakAvailability
    func receiptState(_ receiptID: UUID) async -> ReceiptState?
    func updates() async -> AsyncStream<OperationUpdate>
    func apply(_ request: ApplyRequest) async throws -> OperationReceipt
    func undo(receiptID: UUID) async throws -> OperationReceipt
    func cancel(operationID: UUID) async -> Bool
}
