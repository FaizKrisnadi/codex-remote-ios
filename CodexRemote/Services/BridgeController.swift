import Foundation
import Observation

@MainActor
@Observable
final class BridgeController {
    let config: BridgeConfig

    var connectionState: BridgeConnectionState = .disconnected
    var readOnlyMode = false
    var health: BridgeHealth?
    var threads: [BridgeThreadSummary] = []
    var threadDetails: [String: BridgeThreadDetail] = [:]
    var recentWorkspaces: [String] = []
    var modelOptions: [BridgeModelOption] = []
    var pendingApprovals: [PendingApproval] = []
    var activityFeed: [String] = []
    var errorMessage: String?

    private var client: RPCWebSocketClient?
    private var notificationsTask: Task<Void, Never>?
    private let onApprovalRequested: ((PendingApproval) -> Void)?
    private let onApprovalResolved: ((String) -> Void)?
    private var activeStreamingThreadIDs: Set<String> = []
    private var reconnectTask: Task<Void, Never>?
    private var isManualDisconnect = false
    private var focusedThreadID: String?
    private var blockedThreadIDs: Set<String> = []

    init(
        config: BridgeConfig,
        readOnlyMode: Bool = false,
        onApprovalRequested: ((PendingApproval) -> Void)? = nil,
        onApprovalResolved: ((String) -> Void)? = nil
    ) {
        self.config = config
        self.readOnlyMode = readOnlyMode
        self.onApprovalRequested = onApprovalRequested
        self.onApprovalResolved = onApprovalResolved
    }

    func connect() async {
        guard connectionState != .connected, connectionState != .connecting else {
            return
        }

        isManualDisconnect = false
        reconnectTask?.cancel()
        reconnectTask = nil
        connectionState = .connecting
        errorMessage = nil

        let client = RPCWebSocketClient(baseURL: config.baseURL, token: config.token)
        self.client = client

        do {
            try await client.connect()
            connectionState = .connected
            await startNotifications(using: client)
            await refreshAll()
        } catch {
            self.client = nil
            connectionState = .failed(error.localizedDescription)
            errorMessage = error.localizedDescription
        }
    }

    func disconnect() async {
        isManualDisconnect = true
        reconnectTask?.cancel()
        reconnectTask = nil
        notificationsTask?.cancel()
        notificationsTask = nil

        if let client {
            await client.disconnect()
        }

        client = nil
        activeStreamingThreadIDs.removeAll()
        connectionState = .disconnected
    }

    func setFocusedThread(_ threadID: String?) {
        focusedThreadID = threadID
    }

    func isThreadSendBlocked(threadID: String) -> Bool {
        blockedThreadIDs.contains(threadID)
    }

    func blockedThreadMessage(threadID: String) -> String? {
        guard blockedThreadIDs.contains(threadID) else { return nil }
        return "This thread is read-only history. Create a new thread to continue."
    }

    func refreshAll() async {
        await refreshHealth()
        await refreshThreads()
        await refreshModels()
        await refreshApprovals()
    }

    func refreshHealth() async {
        do {
            let response = try await rpc("bridge/health/read")
            guard let status = response["status"]?.stringValue,
                  let at = response["at"]?.stringValue else {
                return
            }

            let uptime = response["uptimeSec"]?.intValue ?? 0
            health = BridgeHealth(status: status, at: at, uptimeSec: uptime)
        } catch {
            handleError(error)
        }
    }

    func refreshThreads() async {
        do {
            let response = try await rpc("thread/list", params: .object([
                "cursor": .null,
                "limit": .number(200),
                "sortKey": .null,
                "modelProviders": .null,
                "sourceKinds": .array([
                    .string("cli"),
                    .string("vscode"),
                    .string("exec"),
                    .string("appServer"),
                    .string("unknown")
                ]),
                "archived": .bool(false),
                "cwd": .null
            ]))

            threads = parseThreadSummaries(response)
            rebuildRecentWorkspaces()
        } catch {
            handleError(error)
        }
    }

    func refreshModels() async {
        do {
            let response = try await rpc("model/list", params: .object([
                "includeHidden": .bool(false)
            ]))
            modelOptions = parseModelOptions(response)
        } catch {
            if modelOptions.isEmpty {
                modelOptions = [
                    BridgeModelOption(
                        id: "gpt-5.3-codex",
                        displayName: "gpt-5.3-codex",
                        isDefault: true,
                        reasoningEfforts: ["minimal", "low", "medium", "high"]
                    )
                ]
            }
        }
    }

    @discardableResult
    func createThread(initialPrompt: String?, cwd: String?) async -> String? {
        guard !readOnlyMode else {
            blockReadOnlyAction("create a thread")
            return nil
        }

        let normalizedCWD = normalizeCwd(cwd)

        do {
            let response = try await rpc("thread/start", params: .object([
                "model": .null,
                "modelProvider": .null,
                "cwd": normalizedCWD.map(RPCValue.string) ?? .null,
                "approvalPolicy": .string("on-request"),
                "sandbox": .string("workspace-write"),
                "config": .null,
                "baseInstructions": .null,
                "developerInstructions": .null,
                "personality": .null,
                "ephemeral": .null,
                "experimentalRawEvents": .bool(false),
                "persistExtendedHistory": .bool(true)
            ]))

            guard let threadID = response["thread"]?["id"]?.stringValue else {
                return nil
            }
            blockedThreadIDs.remove(threadID)

            if let normalizedCWD {
                addRecentWorkspace(normalizedCWD)
                threadDetails[threadID] = BridgeThreadDetail(
                    id: threadID,
                    title: "Chat \(threadID.prefix(8))",
                    status: "idle",
                    messages: [],
                    updatedAt: timestamp(),
                    cwd: normalizedCWD
                )
            }

            await refreshThreads()

            if let initialPrompt {
                let trimmed = initialPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    _ = await sendMessage(to: threadID, text: trimmed)
                }
            }

            await loadThread(threadID: threadID, attemptFullHistory: true)
            return threadID
        } catch {
            handleError(error)
            return nil
        }
    }

    func loadThread(threadID: String, attemptFullHistory: Bool = true) async {
        // Always load lightweight snapshot first so UI stays responsive.
        do {
            let lightweight = try await readThread(threadID: threadID, includeTurns: false)
            if let detail = parseThreadDetail(lightweight) {
                applyThreadDetailUpdate(detail, source: .lightweight)
            }
        } catch {
            handleError(error)
            return
        }

        guard attemptFullHistory else {
            return
        }

        do {
            let response = try await readThread(threadID: threadID, includeTurns: true)

            if let detail = parseThreadDetail(response) {
                applyThreadDetailUpdate(detail, source: .full)
            }
        } catch {
            if isMaterializationGapError(error) || isLargeMessageError(error) || isRequestTimedOutError(error) {
                do {
                    let fallback = try await readThread(threadID: threadID, includeTurns: false)
                    if let detail = parseThreadDetail(fallback) {
                        applyThreadDetailUpdate(detail, source: .lightweight)
                        if isLargeMessageError(error) {
                            warningThreadTooLarge(threadID: threadID)
                        } else if isRequestTimedOutError(error) {
                            warningThreadTimedOut(threadID: threadID)
                        }
                        return
                    }
                } catch {
                    handleError(error)
                    return
                }
            }
            handleError(error)
        }
    }

    @discardableResult
    func sendMessage(
        to threadID: String,
        text: String,
        model: String? = nil,
        effort: String? = nil,
        collaborationMode: String? = nil
    ) async -> Bool {
        guard !readOnlyMode else {
            blockReadOnlyAction("send messages")
            return false
        }

        if blockedThreadIDs.contains(threadID) {
            errorMessage = blockedThreadMessage(threadID: threadID)
            return false
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return false
        }

        let normalizedModel = normalizeModelSelection(model)
        let normalizedEffort = normalizeEffortSelection(effort)
        let collaborationPayload = collaborationModePayload(
            mode: collaborationMode,
            model: normalizedModel,
            effort: normalizedEffort
        )
        let resolvedCWD = resolveThreadCwd(threadID: threadID)

        do {
            // Older or unloaded threads often need resume before turn/start.
            try? await resumeThread(threadID: threadID, model: normalizedModel, cwd: resolvedCWD)

            try await startTurn(
                threadID: threadID,
                text: trimmed,
                model: normalizedModel,
                effort: normalizedEffort,
                collaborationMode: collaborationPayload,
                cwd: resolvedCWD
            )

            appendUserEcho(threadID: threadID, text: trimmed)
            blockedThreadIDs.remove(threadID)
            await refreshThreads()
            return true
        } catch {
            let message = error.localizedDescription.lowercased()
            if message.contains("thread not found") {
                blockedThreadIDs.insert(threadID)
                errorMessage = "This is a historical thread and cannot accept new messages. Create a new thread to continue."
                return false
            }

            handleError(error)
            return false
        }
    }

    func refreshApprovals() async {
        do {
            let response = try await rpc("bridge/approvals/list")
            pendingApprovals = parseApprovals(response)
        } catch {
            handleError(error)
        }
    }

    func resolveApproval(id: String, decision: ApprovalDecision) async {
        guard !readOnlyMode else {
            blockReadOnlyAction("resolve approvals")
            return
        }

        do {
            _ = try await rpc("bridge/approvals/resolve", params: .object([
                "id": .string(id),
                "decision": .string(decision.rawValue)
            ]))

            await refreshApprovals()
            await refreshThreads()
        } catch {
            handleError(error)
        }
    }

    private func startNotifications(using client: RPCWebSocketClient) async {
        notificationsTask?.cancel()

        let stream = await client.notifications()
        notificationsTask = Task { [weak self] in
            guard let self else { return }

            for await notification in stream {
                await MainActor.run {
                    self.handleNotification(notification)
                }
            }

            await MainActor.run {
                guard !self.isManualDisconnect else { return }
                if self.connectionState == .connected {
                    self.errorMessage = "Realtime stream ended. Reconnecting..."
                    self.scheduleReconnect()
                }
            }
        }
    }

    private func handleNotification(_ notification: RPCNotification) {
        let line = "\(timestamp())  \(notification.method)"
        activityFeed.append(line)
        if activityFeed.count > 120 {
            activityFeed.removeFirst(activityFeed.count - 120)
        }

        if isAssistantDeltaNotification(notification.method) {
            guard let params = notification.params,
                  let threadID = extractThreadID(params),
                  let delta = extractAssistantDelta(from: params),
                  !delta.isEmpty else {
                return
            }
            appendAssistantDelta(threadID: threadID, delta: delta)
            return
        }

        if notification.method == "bridge/approval.requested" ||
            notification.method == "bridge/approval.resolved" {
            if let params = notification.params {
                if notification.method == "bridge/approval.requested",
                   let approval = parseApproval(params) {
                    onApprovalRequested?(approval)
                }

                if notification.method == "bridge/approval.resolved",
                   let approvalID = params["id"]?.stringValue {
                    onApprovalResolved?(approvalID)
                }
            }

            Task {
                await self.refreshApprovals()
            }
            return
        }

        if notification.method == "client/disconnected" {
            if let message = notification.params?["message"]?.stringValue {
                errorMessage = "Connection lost: \(message)"
            }
            scheduleReconnect()
            return
        }

        if notification.method == "turn/completed" {
            let threadID = notification.params.flatMap(extractThreadID)
            Task {
                await self.refreshThreads()
                if let threadID {
                    activeStreamingThreadIDs.remove(threadID)
                    await self.loadThread(threadID: threadID, attemptFullHistory: true)
                }
            }
            return
        }

        if notification.method == "turn/failed" || notification.method == "turn/cancelled" {
            let threadID = notification.params.flatMap(extractThreadID)
            if let threadID { activeStreamingThreadIDs.remove(threadID) }
            Task {
                await self.refreshThreads()
                if let threadID {
                    await self.loadThread(threadID: threadID, attemptFullHistory: true)
                }
            }
            return
        }

        if notification.method == "thread/status/changed" {
            let threadID = notification.params.flatMap(extractThreadID)
            let status = extractThreadStatus(notification.params)
            let shouldLoadFullHistory = (status.map(isTerminalStatus) ?? false) ||
                (threadID.map { activeStreamingThreadIDs.contains($0) } ?? false)
            Task {
                await self.refreshThreads()
                if let threadID {
                    if shouldLoadFullHistory {
                        activeStreamingThreadIDs.remove(threadID)
                    }
                    await self.loadThread(threadID: threadID, attemptFullHistory: shouldLoadFullHistory)
                }
            }
        }
    }

    private func appendUserEcho(threadID: String, text: String) {
        var detail = threadDetails[threadID] ?? placeholderThreadDetail(threadID: threadID)

        detail = BridgeThreadDetail(
            id: detail.id,
            title: detail.title,
            status: detail.status,
            messages: detail.messages + [
                BridgeMessage(
                    id: UUID().uuidString,
                    role: .user,
                    content: text,
                    createdAt: timestamp()
                )
            ],
            updatedAt: timestamp(),
            cwd: detail.cwd
        )

        threadDetails[threadID] = detail
    }

    private func appendAssistantDelta(threadID: String, delta: String) {
        activeStreamingThreadIDs.insert(threadID)
        var detail = threadDetails[threadID] ?? placeholderThreadDetail(threadID: threadID)

        var messages = detail.messages
        if let last = messages.last, last.role == .assistant {
            let merged = BridgeMessage(
                id: last.id,
                role: .assistant,
                content: last.content + delta,
                createdAt: last.createdAt
            )
            messages[messages.count - 1] = merged
        } else {
            messages.append(
                BridgeMessage(
                    id: UUID().uuidString,
                    role: .assistant,
                    content: delta,
                    createdAt: timestamp()
                )
            )
        }

        detail = BridgeThreadDetail(
            id: detail.id,
            title: detail.title,
            status: detail.status,
            messages: messages,
            updatedAt: timestamp(),
            cwd: detail.cwd
        )
        threadDetails[threadID] = detail
    }

    private func rpc(_ method: String, params: RPCValue? = nil) async throws -> RPCValue {
        guard let client else {
            throw RPCWebSocketClient.ClientError.disconnected
        }

        return try await client.request(method: method, params: params)
    }

    private func readThread(threadID: String, includeTurns: Bool) async throws -> RPCValue {
        try await rpc("thread/read", params: .object([
            "threadId": .string(threadID),
            "includeTurns": .bool(includeTurns)
        ]))
    }

    private func resumeThread(threadID: String, model: String?, cwd: String?) async throws {
        _ = try await rpc("thread/resume", params: .object([
            "threadId": .string(threadID),
            "history": .null,
            "path": .null,
            "model": model.map(RPCValue.string) ?? .null,
            "modelProvider": .null,
            "cwd": cwd.map(RPCValue.string) ?? .null,
            "approvalPolicy": .string("on-request"),
            "sandbox": .string("workspace-write"),
            "config": .null,
            "baseInstructions": .null,
            "developerInstructions": .null,
            "personality": .null,
            "persistExtendedHistory": .bool(true)
        ]))
    }

    private func startTurn(
        threadID: String,
        text: String,
        model: String?,
        effort: String?,
        collaborationMode: RPCValue,
        cwd: String?
    ) async throws {
        _ = try await rpc("turn/start", params: .object([
            "threadId": .string(threadID),
            "input": .array([
                .object([
                    "type": .string("text"),
                    "text": .string(text),
                    "text_elements": .array([])
                ])
            ]),
            "cwd": cwd.map(RPCValue.string) ?? .null,
            "approvalPolicy": .null,
            "sandboxPolicy": .null,
            "model": model.map(RPCValue.string) ?? .null,
            "effort": effort.map(RPCValue.string) ?? .null,
            "summary": .null,
            "personality": .null,
            "outputSchema": .null,
            "collaborationMode": collaborationMode
        ]))
    }

    private enum ThreadReadSource {
        case lightweight
        case full
    }

    private func applyThreadDetailUpdate(_ incoming: BridgeThreadDetail, source: ThreadReadSource) {
        switch source {
        case .lightweight:
            applyMetadataOnly(incoming)
        case .full:
            applyFullTimeline(incoming)
        }
    }

    private func applyMetadataOnly(_ incoming: BridgeThreadDetail) {
        let existing = threadDetails[incoming.id]
        let merged: BridgeThreadDetail
        guard let existing else {
            merged = incoming
            threadDetails[incoming.id] = merged
            if let cwd = merged.cwd {
                addRecentWorkspace(cwd)
            }
            return
        }

        let preservedMessages = existing.messages.isEmpty ? incoming.messages : existing.messages
        merged = BridgeThreadDetail(
            id: incoming.id,
            title: incoming.title,
            status: incoming.status,
            messages: preservedMessages,
            updatedAt: incoming.updatedAt,
            cwd: incoming.cwd ?? existing.cwd
        )
        threadDetails[incoming.id] = merged
        if let cwd = merged.cwd {
            addRecentWorkspace(cwd)
        }
    }

    private func applyFullTimeline(_ incoming: BridgeThreadDetail) {
        let existing = threadDetails[incoming.id]
        let merged: BridgeThreadDetail
        guard let existing else {
            merged = incoming
            threadDetails[incoming.id] = merged
            if let cwd = merged.cwd {
                addRecentWorkspace(cwd)
            }
            return
        }

        let finalMessages = incoming.messages.isEmpty ? existing.messages : incoming.messages
        merged = BridgeThreadDetail(
            id: incoming.id,
            title: incoming.title,
            status: incoming.status,
            messages: finalMessages,
            updatedAt: incoming.updatedAt,
            cwd: incoming.cwd ?? existing.cwd
        )
        threadDetails[incoming.id] = merged
        if let cwd = merged.cwd {
            addRecentWorkspace(cwd)
        }
    }

    private func placeholderThreadDetail(threadID: String) -> BridgeThreadDetail {
        let summary = threads.first(where: { $0.id == threadID })
        return BridgeThreadDetail(
            id: threadID,
            title: summary?.title ?? "Chat \(threadID.prefix(8))",
            status: summary?.status ?? "running",
            messages: [],
            updatedAt: summary?.updatedAt ?? timestamp(),
            cwd: summary?.cwd
        )
    }

    private func isAssistantDeltaNotification(_ method: String) -> Bool {
        let normalized = normalizedType(method)
        return normalized == "itemagentmessagedelta" ||
            normalized == "itemassistantmessagedelta"
    }

    private func extractAssistantDelta(from params: RPCValue) -> String? {
        let candidates: [String?] = [
            params["delta"]?.stringValue,
            params["text"]?.stringValue,
            params["message"]?["delta"]?.stringValue,
            params["message"]?["text"]?.stringValue
        ]

        for candidate in candidates {
            if let candidate = candidate?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !candidate.isEmpty {
                return candidate
            }
        }

        let fallback = extractText(from: params)
        return fallback.isEmpty ? nil : fallback
    }

    private func resolveThreadCwd(threadID: String) -> String? {
        if let detailCwd = normalizeCwd(threadDetails[threadID]?.cwd) {
            return detailCwd
        }

        let summaryCwd = threads.first(where: { $0.id == threadID })?.cwd
        return normalizeCwd(summaryCwd)
    }

    private func extractCwd(from value: RPCValue) -> String? {
        let candidates: [String?] = [
            value["cwd"]?.stringValue,
            value["path"]?.stringValue,
            value["workspacePath"]?.stringValue,
            value["workspace_path"]?.stringValue,
            value["workdir"]?.stringValue,
            value["currentWorkingDirectory"]?.stringValue,
            value["workspace"]?["cwd"]?.stringValue,
            value["workspace"]?["path"]?.stringValue,
            value["workspace"]?["root"]?.stringValue,
            value["context"]?["cwd"]?.stringValue,
            value["context"]?["path"]?.stringValue,
            value["thread"]?["cwd"]?.stringValue,
            value["thread"]?["path"]?.stringValue
        ]

        for candidate in candidates {
            if let normalized = normalizeCwd(candidate) {
                return normalized
            }
        }

        return nil
    }

    private func normalizeCwd(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func addRecentWorkspace(_ workspace: String) {
        guard let normalized = normalizeCwd(workspace) else {
            return
        }

        recentWorkspaces.removeAll { normalizeCwd($0) == normalized }
        recentWorkspaces.insert(normalized, at: 0)

        if recentWorkspaces.count > 30 {
            recentWorkspaces.removeLast(recentWorkspaces.count - 30)
        }
    }

    private func rebuildRecentWorkspaces() {
        var seen: Set<String> = []
        var rebuilt: [String] = []

        for thread in threads {
            guard let cwd = normalizeCwd(thread.cwd), !seen.contains(cwd) else {
                continue
            }
            seen.insert(cwd)
            rebuilt.append(cwd)
        }

        recentWorkspaces = Array(rebuilt.prefix(30))
    }

    private func scheduleReconnect() {
        guard !isManualDisconnect else { return }
        guard reconnectTask == nil else { return }

        reconnectTask = Task { @MainActor [weak self] in
            guard let self else { return }

            connectionState = .connecting
            let delays: [UInt64] = [0, 1, 2, 5, 10]
            var lastErrorText = "unknown"

            for (attemptIndex, delaySeconds) in delays.enumerated() {
                if Task.isCancelled || isManualDisconnect {
                    reconnectTask = nil
                    return
                }

                if delaySeconds > 0 {
                    try? await Task.sleep(nanoseconds: delaySeconds * 1_000_000_000)
                }

                errorMessage = "Connection lost. Reconnecting (attempt \(attemptIndex + 1))..."
                do {
                    notificationsTask?.cancel()
                    notificationsTask = nil

                    let candidate = RPCWebSocketClient(baseURL: config.baseURL, token: config.token)
                    client = candidate
                    try await candidate.connect()
                    connectionState = .connected
                    await startNotifications(using: candidate)
                    await refreshAll()

                    if let focusedThreadID {
                        await loadThread(threadID: focusedThreadID, attemptFullHistory: true)
                    }

                    errorMessage = nil
                    reconnectTask = nil
                    return
                } catch {
                    lastErrorText = error.localizedDescription
                }
            }

            connectionState = .failed(lastErrorText)
            errorMessage = "Connection dropped and auto-reconnect failed: \(lastErrorText)"
            reconnectTask = nil
        }
    }

    private func extractThreadStatus(_ value: RPCValue?) -> String? {
        guard let value else { return nil }
        let status = value["status"]?["type"]?.stringValue ??
            value["status"]?.stringValue ??
            value["thread"]?["status"]?["type"]?.stringValue ??
            value["thread"]?["status"]?.stringValue
        return status?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func isTerminalStatus(_ status: String) -> Bool {
        let normalized = normalizedType(status)
        return normalized.contains("completed") ||
            normalized.contains("idle") ||
            normalized.contains("failed") ||
            normalized.contains("cancelled") ||
            normalized.contains("error")
    }

    private func handleError(_ error: Error) {
        errorMessage = error.localizedDescription
        if case RPCWebSocketClient.ClientError.disconnected = error {
            connectionState = .failed(error.localizedDescription)
            scheduleReconnect()
            return
        }
        if case RPCWebSocketClient.ClientError.connectionFailed = error {
            connectionState = .failed(error.localizedDescription)
            scheduleReconnect()
        }
    }

    private func blockReadOnlyAction(_ action: String) {
        errorMessage = "Read-only mode is enabled. Disable it to \(action)."
    }

    private func parseThreadSummaries(_ payload: RPCValue) -> [BridgeThreadSummary] {
        let items = payload["data"]?.arrayValue ??
            payload["data"]?["threads"]?.arrayValue ??
            payload["threads"]?.arrayValue ??
            payload.arrayValue ??
            []

        let mapped = items.compactMap { item -> (BridgeThreadSummary, Double)? in
            guard let id = item["id"]?.stringValue else {
                return nil
            }

            let title = item["name"]?.stringValue ??
            item["title"]?.stringValue ??
            item["preview"]?.stringValue ??
            "Chat \(id.prefix(8))"

            let updatedAtValue = item["updatedAt"]
            let updatedEpoch = updatedAtValue?.intValue.map(Double.init) ?? Date().timeIntervalSince1970
            let updatedAt = isoDate(fromUnixSeconds: updatedEpoch)

            let status = item["status"]?["type"]?.stringValue ??
            item["status"]?.stringValue ??
            "idle"
            let cwd = extractCwd(from: item)

            return (
                BridgeThreadSummary(
                    id: id,
                    title: previewText(title),
                    updatedAt: updatedAt,
                    status: status,
                    cwd: cwd
                ),
                updatedEpoch
            )
        }

        return mapped
            .sorted { lhs, rhs in lhs.1 > rhs.1 }
            .map(\.0)
    }

    private func parseContainers(from payload: RPCValue) -> [RPCValue] {
        var containers: [RPCValue] = []

        func add(_ value: RPCValue?) {
            guard let value else { return }
            if containers.contains(where: { $0 == value }) {
                return
            }
            containers.append(value)
        }

        add(payload["thread"])
        add(payload["data"]?["thread"])
        add(payload["data"])
        add(payload["result"]?["thread"])
        add(payload["result"]?["data"]?["thread"])
        add(payload["result"]?["data"])
        add(payload)

        return containers
    }

    private func parseThreadDetail(_ payload: RPCValue) -> BridgeThreadDetail? {
        let containers = parseContainers(from: payload)
        let thread = containers.first(where: { $0["id"]?.stringValue != nil }) ??
            payload["thread"] ??
            payload["data"]?["thread"] ??
            payload["data"] ??
            payload
        guard let id = thread["id"]?.stringValue else {
            return nil
        }

        let title = thread["name"]?.stringValue ??
        thread["title"]?.stringValue ??
        thread["preview"]?.stringValue ??
        "Chat \(id.prefix(8))"

        let status = thread["status"]?["type"]?.stringValue ??
        thread["status"]?.stringValue ??
        "idle"

        let updatedEpoch = thread["updatedAt"]?.intValue.map(Double.init) ?? Date().timeIntervalSince1970
        let updatedAt = isoDate(fromUnixSeconds: updatedEpoch)
        let cwd = extractCwd(from: thread)

        let messages = parseMessages(containers: containers)

        return BridgeThreadDetail(
            id: id,
            title: previewText(title),
            status: status,
            messages: messages,
            updatedAt: updatedAt,
            cwd: cwd
        )
    }

    private func parseMessages(containers: [RPCValue]) -> [BridgeMessage] {
        for container in containers {
            let fromTurns = parseMessagesFromTurns(container)
            if !fromTurns.isEmpty {
                return fromTurns
            }
        }

        for container in containers {
            let flat = container["messages"]?.arrayValue ??
                container["items"]?.arrayValue ??
                container["events"]?.arrayValue ??
                []
            let parsed = parseFlatMessages(flat)
            if !parsed.isEmpty {
                return parsed
            }
        }

        return []
    }

    private func parseMessagesFromTurns(_ container: RPCValue) -> [BridgeMessage] {
        let turns = container["turns"]?.arrayValue ??
            container["thread"]?["turns"]?.arrayValue ??
            container["data"]?["turns"]?.arrayValue ??
            []
        guard !turns.isEmpty else { return [] }

        var messages: [BridgeMessage] = []
        for turn in turns {
            let items = turn["items"]?.arrayValue ??
                turn["messages"]?.arrayValue ??
                turn["events"]?.arrayValue ??
                [turn]
            messages.append(contentsOf: parseTurnItems(items))
        }
        return messages
    }

    private func parseTurnItems(_ items: [RPCValue]) -> [BridgeMessage] {
        var messages: [BridgeMessage] = []
        for item in items {
            let itemType = normalizedType(item["type"]?.stringValue)

            if itemType == "usermessage" {
                let merged = extractText(from: item)
                guard !merged.isEmpty else { continue }

                messages.append(
                    BridgeMessage(
                        id: item["id"]?.stringValue ?? UUID().uuidString,
                        role: .user,
                        content: merged,
                        createdAt: timestamp()
                    )
                )
                continue
            }

            if itemType == "agentmessage" || itemType == "assistantmessage" {
                let text = extractText(from: item)
                guard !text.isEmpty else { continue }

                messages.append(
                    BridgeMessage(
                        id: item["id"]?.stringValue ?? UUID().uuidString,
                        role: .assistant,
                        content: text,
                        createdAt: timestamp()
                    )
                )
                continue
            }

            let roleRaw = normalizedType(
                item["role"]?.stringValue ??
                item["author"]?.stringValue
            )
            if roleRaw.contains("assistant") || roleRaw.contains("agent") {
                let text = extractText(from: item)
                guard !text.isEmpty else { continue }

                messages.append(
                    BridgeMessage(
                        id: item["id"]?.stringValue ?? UUID().uuidString,
                        role: .assistant,
                        content: text,
                        createdAt: timestamp()
                    )
                )
                continue
            }

            if roleRaw.contains("user") {
                let text = extractText(from: item)
                guard !text.isEmpty else { continue }

                messages.append(
                    BridgeMessage(
                        id: item["id"]?.stringValue ?? UUID().uuidString,
                        role: .user,
                        content: text,
                        createdAt: timestamp()
                    )
                )
                continue
            }

            if let toolSummary = toolLikeMessage(item) {
                messages.append(
                    BridgeMessage(
                        id: item["id"]?.stringValue ?? UUID().uuidString,
                        role: .system,
                        content: toolSummary,
                        createdAt: timestamp()
                    )
                )
            }
        }

        return messages
    }

    private func parseFlatMessages(_ rawItems: [RPCValue]) -> [BridgeMessage] {
        var messages: [BridgeMessage] = []

        for item in rawItems {
            let text = extractText(from: item)
            guard !text.isEmpty else { continue }

            let roleRaw = normalizedType(
                item["role"]?.stringValue ??
                item["author"]?.stringValue ??
                item["type"]?.stringValue
            )

            let role: BridgeMessageRole
            if roleRaw.contains("assistant") || roleRaw.contains("agent") {
                role = .assistant
            } else if roleRaw.contains("system") || roleRaw.contains("tool") {
                role = .system
            } else {
                role = .user
            }

            messages.append(
                BridgeMessage(
                    id: item["id"]?.stringValue ?? UUID().uuidString,
                    role: role,
                    content: text,
                    createdAt: timestamp()
                )
            )
        }

        return messages
    }

    private func extractText(from value: RPCValue) -> String {
        var parts: [String] = []

        if let text = value["text"]?.stringValue, !text.isEmpty {
            parts.append(text)
        }

        if let text = value["content"]?.stringValue, !text.isEmpty {
            parts.append(text)
        }

        if let text = value["message"]?["text"]?.stringValue, !text.isEmpty {
            parts.append(text)
        }

        if let delta = value["delta"]?.stringValue, !delta.isEmpty {
            parts.append(delta)
        }

        parts.append(contentsOf: extractTextFromContentArray(value["content"]?.arrayValue ?? []))
        parts.append(contentsOf: extractTextFromContentArray(value["input"]?.arrayValue ?? []))
        parts.append(contentsOf: extractTextFromContentArray(value["output"]?.arrayValue ?? []))
        parts.append(contentsOf: extractTextFromContentArray(value["message"]?["content"]?.arrayValue ?? []))

        return parts
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func extractTextFromContentArray(_ contentItems: [RPCValue]) -> [String] {
        contentItems.compactMap { content -> String? in
            let type = normalizedType(content["type"]?.stringValue)
            switch type {
            case "text", "outputtext", "inputtext":
                return content["text"]?.stringValue
            case "image":
                return "[image: \(content["url"]?.stringValue ?? "unknown")]"
            case "localimage":
                return "[local image: \(content["path"]?.stringValue ?? "unknown")]"
            case "mention":
                return "[file: \(content["path"]?.stringValue ?? "unknown")]"
            default:
                // Some payloads omit `type` but still contain textual content.
                return content["text"]?.stringValue
            }
        }
    }

    private func toolLikeMessage(_ item: RPCValue) -> String? {
        let itemType = normalizedType(item["type"]?.stringValue)

        if itemType == "commandexecution" {
            let command = item["command"]?.stringValue ?? "command"
            let status = normalizedType(item["status"]?.stringValue)
            if status == "failed" || status == "error" {
                return "Command failed: \(command)"
            }
            return "Ran command: \(command)"
        }

        if itemType == "mcptoolcall" {
            let server = item["server"]?.stringValue ?? "server"
            let tool = item["tool"]?.stringValue ?? "tool"
            return "Called tool: \(server)/\(tool)"
        }

        if itemType == "filechange" {
            return "Applied file changes"
        }

        if itemType == "websearch" {
            let query = item["query"]?.stringValue ?? "query"
            return "Web search: \(query)"
        }

        if itemType == "enteredreviewmode" {
            return "Entered review mode"
        }

        if itemType == "exitedreviewmode" {
            return "Exited review mode"
        }

        return nil
    }

    private func parseApprovals(_ payload: RPCValue) -> [PendingApproval] {
        let list = payload.arrayValue ?? payload["data"]?.arrayValue ?? []
        return list.compactMap(parseApproval)
    }

    private func parseModelOptions(_ payload: RPCValue) -> [BridgeModelOption] {
        let raw = payload["data"]?.arrayValue ?? payload.arrayValue ?? []

        let parsed = raw.compactMap { item -> BridgeModelOption? in
            guard let id = item["id"]?.stringValue ?? item["model"]?.stringValue else {
                return nil
            }

            let displayName = item["displayName"]?.stringValue ??
                item["name"]?.stringValue ??
                id

            let isDefault = item["isDefault"]?.boolValue ?? false
            let efforts = parseReasoningEfforts(item)

            return BridgeModelOption(
                id: id,
                displayName: displayName,
                isDefault: isDefault,
                reasoningEfforts: efforts
            )
        }

        if parsed.isEmpty {
            return [
                BridgeModelOption(
                    id: "gpt-5.3-codex",
                    displayName: "gpt-5.3-codex",
                    isDefault: true,
                    reasoningEfforts: ["minimal", "low", "medium", "high"]
                )
            ]
        }

        return parsed
            .sorted { lhs, rhs in
                if lhs.isDefault != rhs.isDefault {
                    return lhs.isDefault && !rhs.isDefault
                }
                if lhs.id == "gpt-5.3-codex" && rhs.id != "gpt-5.3-codex" {
                    return true
                }
                if rhs.id == "gpt-5.3-codex" && lhs.id != "gpt-5.3-codex" {
                    return false
                }
                return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            }
    }

    private func parseApproval(_ value: RPCValue) -> PendingApproval? {
        guard let id = value["id"]?.stringValue else {
            return nil
        }

        return PendingApproval(
            id: id,
            kind: value["kind"]?.stringValue ?? "unknown",
            threadId: value["threadId"]?.stringValue ?? value["thread_id"]?.stringValue ?? "unknown-thread",
            command: value["command"]?.stringValue,
            reason: value["reason"]?.stringValue,
            requestedAt: value["requestedAt"]?.stringValue ?? value["requested_at"]?.stringValue ?? timestamp()
        )
    }

    private func extractThreadID(_ value: RPCValue) -> String? {
        value["threadId"]?.stringValue ??
        value["thread_id"]?.stringValue ??
        value["thread"]?["id"]?.stringValue ??
        value["msg"]?["threadId"]?.stringValue ??
        value["msg"]?["thread_id"]?.stringValue
    }

    private func normalizedType(_ value: String?) -> String {
        guard let value else { return "" }
        return value
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]", with: "", options: .regularExpression)
    }

    private func normalizeModelSelection(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func normalizeEffortSelection(_ value: String?) -> String? {
        guard let value else { return nil }
        let normalized = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        switch normalized {
        case "none", "minimal", "low", "medium", "high", "xhigh":
            return normalized
        default:
            return nil
        }
    }

    private func collaborationModePayload(mode: String?, model: String?, effort: String?) -> RPCValue {
        guard let mode else { return .null }
        let normalized = mode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalized == "plan", let model else { return .null }

        return .object([
            "mode": .string("plan"),
            "settings": .object([
                "model": .string(model),
                "reasoning_effort": effort.map(RPCValue.string) ?? .null,
                "developer_instructions": .null
            ])
        ])
    }

    private func isMaterializationGapError(_ error: Error) -> Bool {
        let message = error.localizedDescription.lowercased()
        return message.contains("includeturns") &&
            (message.contains("material") || message.contains("materialis"))
    }

    private func isLargeMessageError(_ error: Error) -> Bool {
        let message = error.localizedDescription.lowercased()
        return message.contains("message too long")
    }

    private func isRequestTimedOutError(_ error: Error) -> Bool {
        let message = error.localizedDescription.lowercased()
        if message.contains("request timed out") || message.contains("timed out") {
            return true
        }

        let nsError = error as NSError
        return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorTimedOut
    }

    private func parseReasoningEfforts(_ item: RPCValue) -> [String] {
        let supported = item["supportedReasoningEfforts"]?.arrayValue ?? []
        if !supported.isEmpty {
            let values = supported.compactMap { entry -> String? in
                entry["reasoningEffort"]?.stringValue ??
                entry["effort"]?.stringValue ??
                entry.stringValue
            }
            let deduped = Array(Set(values)).sorted()
            if !deduped.isEmpty {
                return deduped
            }
        }

        let legacy = item["reasoningEfforts"]?.arrayValue?.compactMap(\.stringValue) ?? []
        return Array(Set(legacy)).sorted()
    }

    private func warningThreadTooLarge(threadID: String) {
        errorMessage = "Thread \(threadID.prefix(8)) is large. Showing summary mode; open or create a newer thread for full timeline."
    }

    private func warningThreadTimedOut(threadID: String) {
        errorMessage = "Thread \(threadID.prefix(8)) is taking too long to load full history. Showing summary mode."
    }

    private func previewText(_ raw: String) -> String {
        let collapsed = raw
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if collapsed.count <= 140 {
            return collapsed
        }

        return String(collapsed.prefix(137)) + "..."
    }

    private func isoDate(fromUnixSeconds value: Double) -> String {
        let date = Date(timeIntervalSince1970: value)
        return ISO8601DateFormatter().string(from: date)
    }

    private func timestamp() -> String {
        ISO8601DateFormatter().string(from: Date())
    }
}
