import SwiftUI

struct SessionView: View {
    @Bindable var appModel: AppModel
    @Bindable var controller: BridgeController

    var body: some View {
        NavigationStack {
            Form {
                Section("Connection") {
                    LabeledContent("Status", value: statusText)
                    LabeledContent("Bridge URL", value: controller.config.baseURL.absoluteString)
                    if let health = controller.health {
                        LabeledContent("Last Health", value: health.at)
                        LabeledContent("Uptime", value: "\(health.uptimeSec)s")
                    }
                }

                Section("Safety") {
                    Label("Keep bridge private (Tailscale or private LAN)", systemImage: "lock.shield")
                    Label("Never port-forward bridge port to internet", systemImage: "wifi.exclamationmark")
                    Label("Use strong token and rotate on device loss", systemImage: "key")
                }

                Section("Modes") {
                    Toggle(
                        "Read-only mode",
                        isOn: Binding(
                            get: { appModel.readOnlyMode },
                            set: { value in
                                appModel.setReadOnlyMode(value)
                            }
                        )
                    )
                    Text("Disables create thread, send message, and approval resolution actions.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Toggle(
                        "Face ID / Passcode lock",
                        isOn: Binding(
                            get: { appModel.biometricLockEnabled },
                            set: { value in
                                Task {
                                    await appModel.setBiometricLockEnabled(value)
                                }
                            }
                        )
                    )
                    Text("Prompts Face ID/Passcode before write actions. Successful unlock is cached for 30 seconds.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Toggle(
                        "Approval notifications",
                        isOn: Binding(
                            get: { appModel.approvalNotificationsEnabled },
                            set: { value in
                                Task {
                                    await appModel.setApprovalNotificationsEnabled(value)
                                }
                            }
                        )
                    )
                    Text("Shows local iOS notifications when Codex requests approval.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let warning = appModel.warningMessage {
                    Section("Warnings") {
                        Text(warning)
                            .foregroundStyle(.orange)
                    }
                }

                if let error = controller.errorMessage {
                    Section("Last Error") {
                        Text(error)
                            .foregroundStyle(.red)
                    }
                }

                Section("Actions") {
                    Button("Refresh Now") {
                        Task {
                            await controller.refreshAll()
                        }
                    }

                    Button("Disconnect") {
                        Task {
                            await appModel.disconnectKeepSettings()
                        }
                    }

                    Button("Disconnect & Forget Device") {
                        Task {
                            await appModel.disconnectAndForget()
                        }
                    }
                    .foregroundStyle(.red)
                }

                Section("Activity") {
                    if controller.activityFeed.isEmpty {
                        Text("No activity yet")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(controller.activityFeed, id: \.self) { line in
                            Text(line)
                                .font(.caption2)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .navigationTitle("Session")
            .task {
                await controller.refreshHealth()
            }
        }
    }

    private var statusText: String {
        switch controller.connectionState {
        case .connected:
            return "Connected"
        case .connecting:
            return "Connecting"
        case .disconnected:
            return "Disconnected"
        case .failed(let message):
            return "Failed: \(message)"
        }
    }
}
