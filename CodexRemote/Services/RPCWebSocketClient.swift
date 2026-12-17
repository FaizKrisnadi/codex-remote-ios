import Foundation

actor RPCWebSocketClient {
    enum ClientError: LocalizedError, Equatable {
        case invalidRequestPayload
        case disconnected
        case connectionFailed
        case insecurePublicTransport
        case serverError(code: Int, message: String)

        var errorDescription: String? {
            switch self {
            case .invalidRequestPayload:
                return "Failed to encode RPC request payload."
            case .disconnected:
                return "Bridge websocket is disconnected."
            case .connectionFailed:
                return "Bridge websocket connection failed."
            case .insecurePublicTransport:
                return "Cleartext WebSocket connections are blocked for non-private hosts. Use wss:// or a private LAN / Tailscale address."
            case .serverError(let code, let message):
                return "RPC \(code): \(message)"
            }
        }
    }

    private let baseURL: URL
    private let token: String
    private let connectTimeoutSeconds: TimeInterval

    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var readTask: Task<Void, Never>?
    private var nextRequestID = 1
    private var pending: [String: CheckedContinuation<RPCValue, Error>] = [:]

    private var notificationContinuation: AsyncStream<RPCNotification>.Continuation?
    private var notificationStreamStorage: AsyncStream<RPCNotification>?

    init(baseURL: URL, token: String, connectTimeoutSeconds: TimeInterval = 15) {
        self.baseURL = baseURL
        self.token = token
        self.connectTimeoutSeconds = connectTimeoutSeconds
    }

    func notifications() -> AsyncStream<RPCNotification> {
        if let existing = notificationStreamStorage {
            return existing
        }

        let stream = AsyncStream<RPCNotification> { continuation in
            continuation.onTermination = { [weak self] _ in
                Task {
                    await self?.clearNotificationContinuation()
                }
            }
            self.setNotificationContinuation(continuation)
        }
        notificationStreamStorage = stream
        return stream
    }

    func connect() async throws {
        if task != nil {
            return
        }

        if BridgeURL.isCleartextDisallowed(for: baseURL) {
            throw ClientError.insecurePublicTransport
        }

        let websocketURL = BridgeURL.webSocketURL(from: baseURL)
        var urlRequest = URLRequest(url: websocketURL)
        // Use generous timeouts because thread/read can legitimately be heavy.
        urlRequest.timeoutInterval = 600
        urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 600
        configuration.timeoutIntervalForResource = 3600
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        let task = session.webSocketTask(with: urlRequest)
        // Historical thread/read payloads can exceed URLSession's default cap.
        task.maximumMessageSize = 128 * 1024 * 1024
        self.session = session
        self.task = task
        task.resume()

        readTask = Task { [weak self] in
            await self?.readLoop()
        }

        do {
            _ = try await requestWithTimeout(
                method: "bridge/health/read",
                params: nil,
                timeoutSeconds: connectTimeoutSeconds
            )
        } catch {
            await disconnect()
            throw error
        }
    }

    func disconnect() async {
        readTask?.cancel()
        readTask = nil

        if let task {
            task.cancel(with: .normalClosure, reason: nil)
            self.task = nil
        }

        session?.invalidateAndCancel()
        session = nil

        failPending(with: ClientError.disconnected)
    }

    func request(method: String, params: RPCValue?) async throws -> RPCValue {
        guard let task else {
            throw ClientError.disconnected
        }

        try Task.checkCancellation()

        let id = String(nextRequestID)
        nextRequestID += 1

        var payload: [String: Any] = [
            "id": id,
            "method": method
        ]

        if let params {
            payload["params"] = params.toJSONObject()
        }

        let data = try JSONSerialization.data(withJSONObject: payload, options: [])
        guard let text = String(data: data, encoding: .utf8) else {
            throw ClientError.invalidRequestPayload
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                pending[id] = continuation
                task.send(.string(text)) { [weak self] error in
                    if let error {
                        Task {
                            await self?.resumePending(id: id, result: .failure(error))
                        }
                    }
                }
            }
        } onCancel: {
            Task {
                await self.cancelPending(id: id)
            }
        }
    }

    private func requestWithTimeout(
        method: String,
        params: RPCValue?,
        timeoutSeconds: TimeInterval
    ) async throws -> RPCValue {
        try await withThrowingTaskGroup(of: RPCValue.self) { group in
            group.addTask {
                try await self.request(method: method, params: params)
            }
            group.addTask {
                let nanoseconds = UInt64(max(0.1, timeoutSeconds) * 1_000_000_000)
                try await Task.sleep(nanoseconds: nanoseconds)
                throw URLError(.timedOut)
            }

            guard let first = try await group.next() else {
                throw ClientError.connectionFailed
            }
            group.cancelAll()
            return first
        }
    }

    private func readLoop() async {
        while !Task.isCancelled {
            guard let task else {
                failPending(with: ClientError.disconnected)
                if !Task.isCancelled {
                    notificationContinuation?.yield(
                        RPCNotification(
                            method: "client/disconnected",
                            params: .object(["message": .string(ClientError.disconnected.localizedDescription)])
                        )
                    )
                }
                notificationContinuation?.finish()
                return
            }

            do {
                let message = try await task.receive()
                switch message {
                case .string(let text):
                    await handleIncoming(text: text)
                case .data(let data):
                    guard let text = String(data: data, encoding: .utf8) else {
                        continue
                    }
                    await handleIncoming(text: text)
                @unknown default:
                    continue
                }
            } catch {
                failPending(with: error)
                task.cancel(with: .abnormalClosure, reason: nil)
                self.task = nil
                readTask = nil
                session?.invalidateAndCancel()
                session = nil
                if !Task.isCancelled {
                    notificationContinuation?.yield(
                        RPCNotification(
                            method: "client/disconnected",
                            params: .object(["message": .string(error.localizedDescription)])
                        )
                    )
                }
                notificationContinuation?.finish()
                return
            }
        }
    }

    private func handleIncoming(text: String) async {
        guard let data = text.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data),
              let object = raw as? [String: Any] else {
            return
        }

        if let rawID = object["id"] {
            let id = normalizeID(rawID)
            guard let id else { return }

            if let error = object["error"] as? [String: Any] {
                let code = (error["code"] as? NSNumber)?.intValue ?? -32000
                let message = (error["message"] as? String) ?? "Unknown error"
                resumePending(id: id, result: .failure(ClientError.serverError(code: code, message: message)))
                return
            }

            let parsedResult = object["result"].flatMap(RPCValue.fromJSONObject) ?? .null
            resumePending(id: id, result: .success(parsedResult))
            return
        }

        guard let method = object["method"] as? String else {
            return
        }

        let params = object["params"].flatMap(RPCValue.fromJSONObject)
        notificationContinuation?.yield(RPCNotification(method: method, params: params))
    }

    private func normalizeID(_ raw: Any) -> String? {
        if let value = raw as? String {
            return value
        }
        if let value = raw as? NSNumber {
            return value.stringValue
        }
        return nil
    }

    private func cancelPending(id: String) {
        resumePending(id: id, result: .failure(CancellationError()))
    }

    private func resumePending(id: String, result: Result<RPCValue, Error>) {
        guard let continuation = pending.removeValue(forKey: id) else {
            return
        }

        continuation.resume(with: result)
    }

    private func failPending(with error: Error) {
        let pendingItems = pending
        pending.removeAll()
        for (_, continuation) in pendingItems {
            continuation.resume(throwing: error)
        }
    }

    private func setNotificationContinuation(_ continuation: AsyncStream<RPCNotification>.Continuation) {
        notificationContinuation = continuation
    }

    private func clearNotificationContinuation() {
        notificationContinuation = nil
        notificationStreamStorage = nil
    }
}
