import Foundation

public struct HostEnvironment: Sendable, Equatable {
    public let deviceModel: String?
    public let osVersion: String
    public let build: String?
    public init(deviceModel: String?, osVersion: String, build: String?) {
        self.deviceModel = deviceModel; self.osVersion = osVersion; self.build = build
    }
}

public struct TargetIdentity: Sendable, Equatable, Identifiable {
    public var id: String { "\(deviceModel)|\(osVersion)|\(build)" }
    public let deviceModel: String
    public let osVersion: String
    public let build: String
    public init(deviceModel: String, osVersion: String, build: String) {
        self.deviceModel = deviceModel; self.osVersion = osVersion; self.build = build
    }
}

public enum TargetSupport: String, Sendable, Equatable { case supported, unsupported, unverified }
public struct TargetAssessment: Sendable, Equatable {
    public let target: TargetIdentity
    public let support: TargetSupport
    public let explanation: String
    public let assessedAt: Date
    public init(target: TargetIdentity, support: TargetSupport, explanation: String, assessedAt: Date = Date()) {
        self.target = target; self.support = support; self.explanation = explanation; self.assessedAt = assessedAt
    }
}

public enum RuntimeMode: String, Sendable, Equatable { case mock, unavailable, ready }
public struct RuntimeStatus: Sendable, Equatable {
    public let mode: RuntimeMode
    public let summary: String
    public let updatedAt: Date
    public init(mode: RuntimeMode, summary: String, updatedAt: Date = Date()) {
        self.mode = mode; self.summary = summary; self.updatedAt = updatedAt
    }
}

public struct RuntimeCapability: Sendable, Equatable, Identifiable {
    public enum Availability: Sendable, Equatable { case available, unavailable(reason: String), simulated }
    public let id: String
    public let title: String
    public let explanation: String
    public let availability: Availability
    public init(id: String, title: String, explanation: String, availability: Availability) {
        self.id = id; self.title = title; self.explanation = explanation; self.availability = availability
    }
}

public struct TweakDescriptor: Sendable, Equatable, Identifiable {
    public struct Reversibility: Sendable, Equatable {
        public enum Kind: String, Sendable { case reversible, irreversible, unknown }
        public let kind: Kind
        public let explanation: String?
        public init(kind: Kind, explanation: String? = nil) { self.kind = kind; self.explanation = explanation }
    }
    public let id: String
    public let categoryID: String
    public let title: String
    public let summary: String
    public let caveats: [String]
    public let minimumOSVersion: String?
    public let reversibility: Reversibility
    public init(id: String, categoryID: String, title: String, summary: String, caveats: [String] = [], minimumOSVersion: String? = nil, reversibility: Reversibility = .init(kind: .unknown)) {
        self.id = id; self.categoryID = categoryID; self.title = title; self.summary = summary
        self.caveats = caveats; self.minimumOSVersion = minimumOSVersion; self.reversibility = reversibility
    }
}

public struct TweakAvailability: Sendable, Equatable, Identifiable {
    public let tweakID: String
    public var id: String { tweakID }
    public let available: Bool
    public let explanation: String
    public init(tweakID: String, available: Bool, explanation: String) { self.tweakID = tweakID; self.available = available; self.explanation = explanation }
}

public struct ApplyRequest: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let tweakID: String
    public let target: TargetIdentity
    public init(id: UUID = UUID(), tweakID: String, target: TargetIdentity) { self.id = id; self.tweakID = tweakID; self.target = target }
}

public enum OperationKind: String, Sendable, Equatable { case apply, undo }
public enum OperationPhase: String, Sendable, Equatable { case queued, started, progress, succeeded, failed, cancelled }
public struct OperationProgress: Sendable, Equatable {
    public let value: Double
    public init?(value: Double) {
        guard value.isFinite, (0...1).contains(value) else { return nil }
        self.value = value
    }
}
public struct OperationUpdate: Sendable, Equatable, Identifiable {
    public let eventID: UUID
    public var id: UUID { eventID }
    public let operationID: UUID
    public let kind: OperationKind
    public let phase: OperationPhase
    /// nil means indeterminate; otherwise finite and in 0...1. Success is 1.
    public let progress: OperationProgress?
    public let message: String
    public let timestamp: Date
    public init(eventID: UUID = UUID(), operationID: UUID, kind: OperationKind, phase: OperationPhase, progress: OperationProgress?, message: String, timestamp: Date = Date()) {
        self.eventID = eventID; self.operationID = operationID; self.kind = kind; self.phase = phase
        self.progress = progress; self.message = message; self.timestamp = timestamp
    }
}

public enum ExecutionKind: String, Sendable, Equatable { case simulated, real }
public enum UndoAvailability: Sendable, Equatable { case available, unavailable(reason: String), alreadyUndone }
public enum ReceiptState: Sendable, Equatable { case applied, undone }
public struct OperationReceipt: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let operationID: UUID
    public let tweakID: String
    public let target: TargetIdentity
    public let kind: OperationKind
    public let execution: ExecutionKind
    public let completedAt: Date
    public let summary: String
    public let undoAvailability: UndoAvailability
    public init(id: UUID = UUID(), operationID: UUID, tweakID: String, target: TargetIdentity, kind: OperationKind, execution: ExecutionKind, completedAt: Date = Date(), summary: String, undoAvailability: UndoAvailability) {
        self.id = id; self.operationID = operationID; self.tweakID = tweakID; self.target = target
        self.kind = kind; self.execution = execution; self.completedAt = completedAt; self.summary = summary; self.undoAvailability = undoAvailability
    }
}

public enum RuntimeServiceError: Error, Sendable, Equatable {
    case busy
    case targetUnsupported(String)
    case targetUnverified(String)
    case tweakUnavailable(String)
    case operationUnavailable(String)
    case receiptNotFound(UUID)
    case undoUnavailable(String)
    case alreadyUndone(UUID)
    case cancelled
    case simulatedFailure(String)
}
