import Foundation

enum BridgeConnectionState: Equatable {
    case disconnected
    case connecting
    case connected
    case failed(String)
}

struct BridgeConfig: Equatable {
    let baseURL: URL
    let token: String
}

struct BridgeHealth: Equatable {
    let status: String
    let at: String
    let uptimeSec: Int
}

struct BridgeThreadSummary: Identifiable, Equatable {
    let id: String
    let title: String
    let updatedAt: String
    let status: String
    let cwd: String?
}

enum BridgeMessageRole: String, Equatable {
    case user
    case assistant
    case system
}

enum BridgeArtifactKind: String, Equatable {
    case command
    case toolCall
    case fileChange
    case code
    case diff
    case htmlPreview
}

enum BridgeArtifactActionKind: String, Equatable {
    case run
    case apply
    case send
}

struct BridgeArtifactAction: Identifiable, Equatable {
    let id: String
    let kind: BridgeArtifactActionKind
    let label: String
    let payload: String

    init(
        id: String = UUID().uuidString,
        kind: BridgeArtifactActionKind,
        label: String,
        payload: String
    ) {
        self.id = id
        self.kind = kind
        self.label = label
        self.payload = payload
    }
}

struct BridgeArtifact: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String?
    let kind: BridgeArtifactKind
    let language: String?
    let body: String
    let metadata: [String: String]
    let actions: [BridgeArtifactAction]
    let isExpandedByDefault: Bool
    let prefersExpandedCanvas: Bool

    init(
        id: String = UUID().uuidString,
        title: String,
        subtitle: String? = nil,
        kind: BridgeArtifactKind,
        language: String? = nil,
        body: String,
        metadata: [String: String] = [:],
        actions: [BridgeArtifactAction] = [],
        isExpandedByDefault: Bool = false,
        prefersExpandedCanvas: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.kind = kind
        self.language = language
        self.body = body
        self.metadata = metadata
        self.actions = actions
        self.isExpandedByDefault = isExpandedByDefault
        self.prefersExpandedCanvas = prefersExpandedCanvas
    }
}

struct BridgeMessage: Identifiable, Equatable {
    let id: String
    let role: BridgeMessageRole
    let content: String
    let artifacts: [BridgeArtifact]
    let createdAt: String

    init(
        id: String,
        role: BridgeMessageRole,
        content: String,
        artifacts: [BridgeArtifact] = [],
        createdAt: String
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.artifacts = artifacts
        self.createdAt = createdAt
    }
}

struct BridgeThreadDetail: Identifiable, Equatable {
    let id: String
    let title: String
    let status: String
    let messages: [BridgeMessage]
    let updatedAt: String
    let cwd: String?
}

struct BridgeModelOption: Identifiable, Equatable {
    let id: String
    let displayName: String
    let isDefault: Bool
    let reasoningEfforts: [String]
}

struct PendingApproval: Identifiable, Equatable {
    let id: String
    let kind: String
    let threadId: String
    let command: String?
    let reason: String?
    let requestedAt: String
}

enum ApprovalDecision: String, CaseIterable, Identifiable {
    case accept
    case acceptForSession
    case decline
    case cancel

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accept:
            return "Allow Once"
        case .acceptForSession:
            return "Allow Session"
        case .decline:
            return "Decline"
        case .cancel:
            return "Cancel"
        }
    }
}
