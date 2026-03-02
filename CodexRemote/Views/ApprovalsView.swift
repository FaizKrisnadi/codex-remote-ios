import SwiftUI

struct ApprovalsView: View {
    @Bindable var appModel: AppModel
    @Bindable var controller: BridgeController
    let readOnlyMode: Bool

    var body: some View {
        NavigationStack {
            List {
                if controller.pendingApprovals.isEmpty {
                    ContentUnavailableView(
                        "No Pending Approvals",
                        systemImage: "checkmark.shield",
                        description: Text("Approval prompts from Codex will appear here.")
                    )
                    .frame(maxWidth: .infinity)
                } else {
                    ForEach(controller.pendingApprovals) { approval in
                        ApprovalCard(approval: approval, readOnlyMode: readOnlyMode) { decision in
                            let authorized = await appModel.authorizeSensitiveAction(
                                reason: "Authorize approval decision for Codex."
                            )
                            guard authorized else { return }
                            await controller.resolveApproval(id: approval.id, decision: decision)
                        }
                    }
                }
            }
            .navigationTitle("Approvals")
            .toolbar {
                ToolbarItem {
                    Button {
                        Task {
                            await controller.refreshApprovals()
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .task {
                await controller.refreshApprovals()
            }
        }
        .overlay(alignment: .bottom) {
            if readOnlyMode {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill")
                    Text("Read-only mode: approval actions disabled")
                }
                .font(.caption)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, 8)
            }
        }
    }
}

private struct ApprovalCard: View {
    let approval: PendingApproval
    let readOnlyMode: Bool
    let onDecision: (ApprovalDecision) async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(approval.kind)
                .font(.headline)
            Text("Thread: \(approval.threadId)")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let command = approval.command, !command.isEmpty {
                Text(command)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            }

            if let reason = approval.reason, !reason.isEmpty {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                ForEach(ApprovalDecision.allCases) { decision in
                    Button(decision.title) {
                        Task {
                            await onDecision(decision)
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(readOnlyMode)
                }
            }
        }
        .padding(.vertical, 6)
    }
}
