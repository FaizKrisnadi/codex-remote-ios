import SwiftUI

struct ThreadListView: View {
    @Bindable var appModel: AppModel
    @Bindable var controller: BridgeController
    let readOnlyMode: Bool

    @State private var navigationPath = NavigationPath()
    @State private var showCreateThread = false
    @State private var initialPrompt = ""
    @State private var selectedRecentWorkspace = ""
    @State private var manualWorkspacePath = ""
    @State private var collapsedGroupIDs: Set<String> = []

    private var groupedThreads: [ThreadGroup] {
        var orderedKeys: [String] = []
        var grouped: [String: [BridgeThreadSummary]] = [:]

        for thread in controller.threads {
            let key = normalizedWorkspacePath(thread.cwd) ?? ""
            if grouped[key] == nil {
                orderedKeys.append(key)
            }
            grouped[key, default: []].append(thread)
        }

        return orderedKeys.map { key in
            let items = grouped[key] ?? []
            if key.isEmpty {
                return ThreadGroup(
                    id: "__no_repo__",
                    title: "No Repository",
                    fullPath: nil,
                    threads: items
                )
            }

            let repoName = URL(fileURLWithPath: key).lastPathComponent
            return ThreadGroup(
                id: key,
                title: repoName.isEmpty ? key : repoName,
                fullPath: key,
                threads: items
            )
        }
    }

    private var effectiveCreateCwd: String? {
        if let manual = normalizedWorkspacePath(manualWorkspacePath) {
            return manual
        }
        return normalizedWorkspacePath(selectedRecentWorkspace)
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            List {
                Section {
                    Text("Older history threads may be read-only snapshots. If sending fails, create a new thread.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                ForEach(groupedThreads) { group in
                    Section {
                        if !isGroupCollapsed(group.id) {
                            ForEach(group.threads) { thread in
                                NavigationLink(value: thread.id) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(thread.title)
                                            .font(.headline)
                                        Text(thread.status)
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                        Text(thread.updatedAt)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } header: {
                        Button {
                            toggleGroupCollapse(group.id)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: isGroupCollapsed(group.id) ? "chevron.right" : "chevron.down")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(group.title)
                                    if let fullPath = group.fullPath {
                                        Text(fullPath)
                                            .font(.caption2)
                                            .textCase(nil)
                                    }
                                }

                                Spacer()
                                Text("\(group.threads.count)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Threads")
            .navigationDestination(for: String.self) { threadID in
                ThreadDetailView(
                    appModel: appModel,
                    controller: controller,
                    threadID: threadID,
                    readOnlyMode: readOnlyMode
                )
            }
            .toolbar {
                ToolbarItemGroup {
                    Button {
                        Task {
                            await controller.refreshThreads()
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }

                    Button {
                        showCreateThread = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .disabled(readOnlyMode)
                }
            }
            .task {
                await controller.refreshThreads()
            }
            .onChange(of: showCreateThread) { _, isPresented in
                guard isPresented else { return }
                initialPrompt = ""
                manualWorkspacePath = ""
                selectedRecentWorkspace = controller.recentWorkspaces.first ?? ""
            }
            .sheet(isPresented: $showCreateThread) {
                NavigationStack {
                    Form {
                        Section("Repository / Workspace") {
                            Picker("Recent", selection: $selectedRecentWorkspace) {
                                Text("None").tag("")
                                ForEach(controller.recentWorkspaces, id: \.self) { workspace in
                                    Text(workspace).tag(workspace)
                                }
                            }

                            TextField("Manual path (optional)", text: $manualWorkspacePath)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }

                        Section("Initial Prompt (Optional)") {
                            TextEditor(text: $initialPrompt)
                                .frame(minHeight: 140)
                        }

                        Section {
                            Button("Create") {
                                let prompt = initialPrompt
                                let cwd = effectiveCreateCwd
                                initialPrompt = ""
                                manualWorkspacePath = ""
                                selectedRecentWorkspace = ""
                                showCreateThread = false
                                Task {
                                    let authorized = await appModel.authorizeSensitiveAction(
                                        reason: "Authorize creating a new Codex thread."
                                    )
                                    guard authorized else { return }
                                    if let threadID = await controller.createThread(initialPrompt: prompt, cwd: cwd) {
                                        await MainActor.run {
                                            navigationPath.append(threadID)
                                        }
                                    }
                                }
                            }
                            .disabled(readOnlyMode)
                        }
                    }
                    .navigationTitle("New Thread")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") {
                                initialPrompt = ""
                                manualWorkspacePath = ""
                                selectedRecentWorkspace = ""
                                showCreateThread = false
                            }
                        }
                    }
                }
            }
        }
        .overlay(alignment: .bottom) {
            if readOnlyMode {
                ReadOnlyBanner()
                    .padding(.bottom, 8)
            }
        }
    }

    private func normalizedWorkspacePath(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func isGroupCollapsed(_ id: String) -> Bool {
        collapsedGroupIDs.contains(id)
    }

    private func toggleGroupCollapse(_ id: String) {
        if collapsedGroupIDs.contains(id) {
            collapsedGroupIDs.remove(id)
        } else {
            collapsedGroupIDs.insert(id)
        }
    }
}

private struct ThreadGroup: Identifiable {
    let id: String
    let title: String
    let fullPath: String?
    let threads: [BridgeThreadSummary]
}

private struct ReadOnlyBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
            Text("Read-only mode: write actions are disabled")
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
    }
}
