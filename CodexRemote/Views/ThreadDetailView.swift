import SwiftUI

struct ThreadDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var appModel: AppModel
    @Bindable var controller: BridgeController
    let threadID: String
    let readOnlyMode: Bool

    @State private var composerText = ""
    @State private var selectedMode: ComposerMode = .default
    @State private var selectedModel = ""
    @State private var selectedEffort: ComposerEffort = .medium
    @State private var selectedArtifact: BridgeArtifact?

    private var detail: BridgeThreadDetail? {
        controller.threadDetails[threadID]
    }

    private var messages: [BridgeMessage] {
        detail?.messages ?? []
    }

    private var availableModels: [BridgeModelOption] {
        if controller.modelOptions.isEmpty {
            return [
                BridgeModelOption(
                    id: "gpt-5.3-codex",
                    displayName: "gpt-5.3-codex",
                    isDefault: true,
                    reasoningEfforts: ["minimal", "low", "medium", "high"]
                )
            ]
        }
        return controller.modelOptions
    }

    private var selectedModelOption: BridgeModelOption? {
        availableModels.first { $0.id == selectedModel } ??
        availableModels.first(where: \.isDefault) ??
        availableModels.first
    }

    private var availableEfforts: [ComposerEffort] {
        guard let selectedModelOption else { return ComposerEffort.allCases }
        let allowed = Set(selectedModelOption.reasoningEfforts)
        if allowed.isEmpty {
            return ComposerEffort.allCases
        }

        let filtered = ComposerEffort.allCases.filter { allowed.contains($0.rawValue) }
        return filtered.isEmpty ? ComposerEffort.allCases : filtered
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar

                Divider()
                    .overlay(Color.white.opacity(0.10))

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if messages.isEmpty {
                                emptyState
                            } else {
                                ForEach(messages) { message in
                                    TimelineMessageRow(
                                        message: message,
                                        actionDisabledReason: artifactActionDisabledReason,
                                        onOpenArtifact: { artifact in
                                            selectedArtifact = artifact
                                        },
                                        onArtifactAction: { artifact, action in
                                            performArtifactAction(
                                                artifact: artifact,
                                                action: action,
                                                payload: action.payload
                                            )
                                        }
                                    )
                                    .id(message.id)
                                }
                            }

                            if let error = controller.errorMessage, !error.isEmpty {
                                errorBanner(error)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 12)
                        .padding(.bottom, 24)
                    }
                    .onChange(of: messages.count) { _, _ in
                        guard let lastID = messages.last?.id else { return }
                        withAnimation(.easeOut(duration: 0.20)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            composerBar
        }
        .task {
            controller.setFocusedThread(threadID)
            await controller.refreshModels()
            initializeComposerDefaultsIfNeeded()
            await controller.loadThread(threadID: threadID, attemptFullHistory: true)
        }
        .onDisappear {
            controller.setFocusedThread(nil)
        }
        .onChange(of: controller.modelOptions.count) { _, _ in
            initializeComposerDefaultsIfNeeded()
        }
        .onChange(of: selectedModel) { _, _ in
            guard !availableEfforts.contains(selectedEffort),
                  let fallback = availableEfforts.first else {
                return
            }
            selectedEffort = fallback
        }
        .sheet(item: $selectedArtifact) { artifact in
            ArtifactDetailView(
                artifact: artifact,
                actionDisabledReason: artifactActionDisabledReason,
                onClose: {
                    selectedArtifact = nil
                },
                onPerformAction: { action, editedBody in
                    performArtifactAction(
                        artifact: artifact,
                        action: action,
                        payload: editedBody,
                        dismissSheetOnSuccess: true
                    )
                }
            )
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .foregroundStyle(.white.opacity(0.88))
            }
            .buttonStyle(.plain)

            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.white.opacity(0.88))

            Text(detail?.title ?? "Codex")
                .font(.headline)
                .foregroundStyle(.white)
                .lineLimit(1)

            Spacer()

            Button {
                Task {
                    await controller.loadThread(threadID: threadID, attemptFullHistory: true)
                }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .foregroundStyle(.white.opacity(0.88))
            }

            Button {
                Task {
                    await controller.loadThread(threadID: threadID, attemptFullHistory: true)
                }
            } label: {
                Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                    .foregroundStyle(.white.opacity(0.88))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.black)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No timeline yet")
                .font(.headline)
                .foregroundStyle(.white.opacity(0.95))
            Text("Send a prompt to start this thread. For older chats, tap the history icon to try full timeline loading.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.58))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 14))
    }

    private var composerBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                TextField("Message Codex...", text: $composerText, axis: .vertical)
                    .lineLimit(1...6)
                    .textFieldStyle(.plain)
                    .foregroundStyle(.white)

                Button {
                    sendCurrentMessage()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.black)
                .background(
                    Circle()
                        .fill(sendEnabled ? Color.white : Color.gray.opacity(0.35))
                )
                .disabled(!sendEnabled)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color.white.opacity(0.07), in: Capsule())

            HStack(spacing: 18) {
                Menu {
                    ForEach(ComposerMode.allCases) { mode in
                        Button(mode.label) {
                            selectedMode = mode
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: selectedMode == .plan ? "circle" : "bolt.horizontal")
                        Text(selectedMode.label)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .medium))
                    }
                }
                .buttonStyle(.plain)

                Menu {
                    ForEach(availableModels) { model in
                        Button(model.displayName) {
                            selectedModel = model.id
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(selectedModelOption?.displayName ?? selectedModel)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .medium))
                    }
                }
                .buttonStyle(.plain)

                Menu {
                    ForEach(availableEfforts) { effort in
                        Button(effort.rawValue) {
                            selectedEffort = effort
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(selectedEffort.rawValue)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .medium))
                    }
                }
                .buttonStyle(.plain)
            }
            .font(.caption)
            .foregroundStyle(.white.opacity(0.62))
            .frame(maxWidth: .infinity, alignment: .leading)

            if readOnlyMode {
                Text("Read-only mode is enabled. Disable it in Session to send messages.")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let blocked = controller.blockedThreadMessage(threadID: threadID) {
                Text(blocked)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if case .connected = controller.connectionState {
                EmptyView()
            } else {
                Text("Realtime connection interrupted. Reconnecting...")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Color.black.opacity(0.94))
        .overlay(alignment: .top) {
            Divider().overlay(Color.white.opacity(0.10))
        }
    }

    private func errorBanner(_ message: String) -> some View {
        Text(message)
            .font(.caption)
            .foregroundStyle(.red.opacity(0.90))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
    }

    private var sendEnabled: Bool {
        let isConnected: Bool
        if case .connected = controller.connectionState {
            isConnected = true
        } else {
            isConnected = false
        }

        return !readOnlyMode &&
            isConnected &&
            !controller.isThreadSendBlocked(threadID: threadID) &&
            !composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendCurrentMessage() {
        guard sendEnabled else { return }
        let outgoing = composerText
        Task {
            let authorized = await appModel.authorizeSensitiveAction(
                reason: "Authorize sending a message to Codex."
            )
            guard authorized else { return }

            let sent = await controller.sendMessage(
                to: threadID,
                text: outgoing,
                model: selectedModelOption?.id,
                effort: selectedEffort.rawValue,
                collaborationMode: selectedMode.rawValue
            )
            if sent {
                composerText = ""
            }
        }
    }

    private var artifactActionDisabledReason: String? {
        if readOnlyMode {
            return "Read-only mode is enabled. Disable it in Session to run artifact actions."
        }
        if controller.connectionState != .connected {
            return "Connect to the bridge to run artifact actions."
        }
        return controller.blockedThreadMessage(threadID: threadID)
    }

    private func performArtifactAction(
        artifact: BridgeArtifact,
        action: BridgeArtifactAction,
        payload: String,
        dismissSheetOnSuccess: Bool = false
    ) {
        guard artifactActionDisabledReason == nil, !readOnlyMode else {
            return
        }

        let trimmedPayload = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPayload.isEmpty else {
            return
        }

        let prompt = artifactActionPrompt(artifact: artifact, action: action, payload: trimmedPayload)
        let authReason = artifactAuthReason(for: action)

        Task {
            let authorized = await appModel.authorizeSensitiveAction(reason: authReason)
            guard authorized else { return }

            let sent = await controller.sendMessage(
                to: threadID,
                text: prompt,
                model: selectedModelOption?.id,
                effort: selectedEffort.rawValue,
                collaborationMode: selectedMode.rawValue
            )
            if sent && dismissSheetOnSuccess {
                selectedArtifact = nil
            }
        }
    }

    private func artifactAuthReason(for action: BridgeArtifactAction) -> String {
        switch action.kind {
        case .run:
            return "Authorize running an artifact command in Codex."
        case .apply:
            return "Authorize applying a diff artifact in Codex."
        case .send:
            return "Authorize sending an artifact payload to Codex."
        }
    }

    private func artifactActionPrompt(
        artifact: BridgeArtifact,
        action: BridgeArtifactAction,
        payload: String
    ) -> String {
        switch action.kind {
        case .run:
            return "Run this command:\n```bash\n\(payload)\n```"
        case .apply:
            return "Apply this patch:\n```diff\n\(payload)\n```"
        case .send:
            if let language = artifact.language?.trimmingCharacters(in: .whitespacesAndNewlines),
               !language.isEmpty {
                return "Use this \(language) snippet:\n```\(language)\n\(payload)\n```"
            }
            return payload
        }
    }

    private func initializeComposerDefaultsIfNeeded() {
        if selectedModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !availableModels.contains(where: { $0.id == selectedModel }) {
            selectedModel = selectedModelOption?.id ?? "gpt-5.3-codex"
        }

        guard !availableEfforts.contains(selectedEffort),
              let fallback = availableEfforts.first else {
            return
        }
        selectedEffort = fallback
    }
}

private struct TimelineMessageRow: View {
    let message: BridgeMessage
    let actionDisabledReason: String?
    let onOpenArtifact: (BridgeArtifact) -> Void
    let onArtifactAction: (BridgeArtifact, BridgeArtifactAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if shouldShowPrimaryRow {
                primaryRow
            }

            if !message.artifacts.isEmpty {
                ForEach(message.artifacts) { artifact in
                    ArtifactCardView(
                        artifact: artifact,
                        actionDisabledReason: actionDisabledReason,
                        onOpen: { onOpenArtifact(artifact) },
                        onAction: { action in onArtifactAction(artifact, action) }
                    )
                }
            }
        }
    }

    private var shouldShowPrimaryRow: Bool {
        guard !message.artifacts.isEmpty else {
            return true
        }

        switch kind {
        case .command, .tool, .fileChange:
            return false
        case .user, .assistant, .system:
            return true
        }
    }

    @ViewBuilder
    private var primaryRow: some View {
        switch kind {
        case .command(let command, let successful):
            commandCard(command: command, successful: successful)
        case .tool(let toolName):
            toolCard(toolName: toolName)
        case .fileChange(let summary):
            fileChangeCard(summary: summary)
        case .user(let text):
            userMessage(text: text)
        case .assistant(let text):
            assistantMessage(text: text)
        case .system(let text):
            systemMessage(text: text)
        }
    }

    private var kind: TimelineKind {
        let content = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = content.lowercased()

        if lower.hasPrefix("ran command:") {
            return .command(extractCommand(content, prefix: "Ran command:"), true)
        }

        if lower.hasPrefix("command failed:") {
            return .command(extractCommand(content, prefix: "Command failed:"), false)
        }

        if lower.hasPrefix("called tool:") {
            return .tool(extractCommand(content, prefix: "Called tool:"))
        }

        if lower.contains("file changes") {
            return .fileChange(content)
        }

        switch message.role {
        case .assistant:
            return .assistant(content)
        case .user:
            return .user(content)
        case .system:
            return .system(content)
        }
    }

    private func extractCommand(_ text: String, prefix: String) -> String {
        if text.hasPrefix(prefix) {
            return String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    private func commandCard(command: String, successful: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "chevron.right")
                .foregroundStyle(.white.opacity(0.70))

            Text(command.isEmpty ? "Command" : command)
                .font(.system(.subheadline, design: .monospaced))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)

            Spacer(minLength: 10)

            Image(systemName: successful ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(successful ? .green : .red)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 13))
    }

    private func toolCard(toolName: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "wrench.and.screwdriver.fill")
                .foregroundStyle(.cyan)
            Text(toolName.isEmpty ? "Tool call" : toolName)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 13))
    }

    private func fileChangeCard(summary: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "doc.badge.gearshape")
                    .foregroundStyle(.blue)
                Text("File Changes")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.95))
            }

            Text(summary)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.68))
                .lineLimit(3)
        }
        .padding(12)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 13))
    }

    private func assistantMessage(text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .font(.body)
                .foregroundStyle(.white.opacity(0.95))
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 2)
        .padding(.vertical, 4)
    }

    private func userMessage(text: String) -> some View {
        HStack {
            Spacer(minLength: 28)
            Text(text)
                .font(.body)
                .foregroundStyle(.white)
                .textSelection(.enabled)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.blue.opacity(0.35), in: RoundedRectangle(cornerRadius: 13))
        }
    }

    private func systemMessage(text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.white.opacity(0.74))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 2)
            .padding(.vertical, 2)
    }
}

private enum TimelineKind {
    case command(String, Bool)
    case tool(String)
    case fileChange(String)
    case user(String)
    case assistant(String)
    case system(String)
}

private enum ComposerMode: String, CaseIterable, Identifiable {
    case plan
    case `default`

    var id: String { rawValue }

    var label: String {
        switch self {
        case .plan:
            return "Plan"
        case .default:
            return "Default"
        }
    }
}

private enum ComposerEffort: String, CaseIterable, Identifiable {
    case none
    case minimal
    case low
    case medium
    case high
    case xhigh

    var id: String { rawValue }
}
