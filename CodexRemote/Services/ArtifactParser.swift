import Foundation

struct ArtifactParser {
    func parseArtifacts(
        item: RPCValue,
        role: BridgeMessageRole,
        content: String,
        seedID: String
    ) -> [BridgeArtifact] {
        var artifacts = extractStructuredArtifacts(from: item, seedID: seedID)

        // Fallback to text heuristics for assistant/system narrative payloads.
        if role != .user {
            artifacts.append(contentsOf: extractHeuristicArtifacts(from: content, seedID: seedID))
        }

        return dedupeArtifacts(artifacts)
    }

    func fallbackContent(for item: RPCValue) -> String? {
        let itemType = normalizedType(item["type"]?.stringValue)

        if itemType == "commandexecution" {
            let command = commandString(from: item)
            guard !command.isEmpty else { return "Ran command" }
            let status = normalizedType(item["status"]?.stringValue ?? item["result"]?["status"]?.stringValue)
            if status == "failed" || status == "error" {
                return "Command failed: \(command)"
            }
            return "Ran command: \(command)"
        }

        if itemType == "mcptoolcall" {
            let server = clean(item["server"]?.stringValue) ?? "server"
            let tool = clean(item["tool"]?.stringValue) ?? "tool"
            return "Called tool: \(server)/\(tool)"
        }

        if itemType == "filechange" {
            let file = clean(item["filePath"]?.stringValue) ?? clean(item["path"]?.stringValue)
            if let file {
                return "Applied file changes: \(file)"
            }
            return "Applied file changes"
        }

        if itemType == "websearch" {
            let query = clean(item["query"]?.stringValue) ?? "query"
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

    private func extractStructuredArtifacts(from item: RPCValue, seedID: String) -> [BridgeArtifact] {
        var artifacts: [BridgeArtifact] = []
        let type = normalizedType(item["type"]?.stringValue)

        switch type {
        case "commandexecution":
            if let artifact = commandArtifact(from: item, seedID: seedID) {
                artifacts.append(artifact)
            }
        case "mcptoolcall":
            if let artifact = toolCallArtifact(from: item, seedID: seedID) {
                artifacts.append(artifact)
            }
        case "filechange":
            artifacts.append(contentsOf: fileChangeArtifacts(from: item, seedID: seedID))
        default:
            break
        }

        artifacts.append(contentsOf: explicitFieldArtifacts(from: item, seedID: seedID))
        return artifacts
    }

    private func commandArtifact(from item: RPCValue, seedID: String) -> BridgeArtifact? {
        let command = commandString(from: item)
        guard !command.isEmpty else { return nil }

        let status = normalizedType(item["status"]?.stringValue ?? item["result"]?["status"]?.stringValue)
        let durationText = durationSummary(from: item)
        let subtitle = [statusLabel(status), durationText].compactMap { $0 }.joined(separator: " • ")

        var metadata: [String: String] = [:]
        if let statusLabel = statusLabel(status) {
            metadata["status"] = statusLabel
        }
        if let durationText {
            metadata["duration"] = durationText
        }

        return BridgeArtifact(
            id: "\(seedID)-command",
            title: "Command",
            subtitle: subtitle.isEmpty ? nil : subtitle,
            kind: .command,
            language: "bash",
            body: command,
            metadata: metadata,
            actions: [
                BridgeArtifactAction(kind: .run, label: "Run", payload: command)
            ]
        )
    }

    private func toolCallArtifact(from item: RPCValue, seedID: String) -> BridgeArtifact? {
        let server = clean(item["server"]?.stringValue) ?? "server"
        let tool = clean(item["tool"]?.stringValue) ?? "tool"
        let args = summarizeArguments(item["arguments"] ?? item["args"] ?? item["input"])
        let body = args ?? "No arguments"

        return BridgeArtifact(
            id: "\(seedID)-tool",
            title: "Tool Call",
            subtitle: "\(server)/\(tool)",
            kind: .toolCall,
            body: body,
            metadata: [
                "server": server,
                "tool": tool
            ]
        )
    }

    private func fileChangeArtifacts(from item: RPCValue, seedID: String) -> [BridgeArtifact] {
        var artifacts: [BridgeArtifact] = []
        let filePath = clean(item["filePath"]?.stringValue) ?? clean(item["path"]?.stringValue)
        let added = valueAsIntString(item["linesAdded"] ?? item["added"])
        let removed = valueAsIntString(item["linesRemoved"] ?? item["removed"])

        var summaryBits: [String] = []
        if let filePath {
            summaryBits.append(filePath)
        }
        if let added {
            summaryBits.append("+\(added)")
        }
        if let removed {
            summaryBits.append("-\(removed)")
        }

        let body = summaryBits.isEmpty ? "Applied file changes." : summaryBits.joined(separator: "  ")
        artifacts.append(
            BridgeArtifact(
                id: "\(seedID)-file",
                title: "File Change",
                subtitle: filePath,
                kind: .fileChange,
                body: body,
                metadata: [
                    "added": added ?? "",
                    "removed": removed ?? ""
                ].filter { !$0.value.isEmpty }
            )
        )

        if let diffText = firstNonEmptyString([
            item["patch"]?.stringValue,
            item["diff"]?.stringValue,
            item["unifiedDiff"]?.stringValue
        ]) {
            artifacts.append(
                BridgeArtifact(
                    id: "\(seedID)-file-diff",
                    title: "Patch",
                    subtitle: filePath,
                    kind: .diff,
                    language: "diff",
                    body: diffText,
                    actions: [
                        BridgeArtifactAction(kind: .apply, label: "Apply", payload: diffText)
                    ],
                    isExpandedByDefault: true,
                    prefersExpandedCanvas: true
                )
            )
        }

        return artifacts
    }

    private func explicitFieldArtifacts(from item: RPCValue, seedID: String) -> [BridgeArtifact] {
        var artifacts: [BridgeArtifact] = []

        if let html = firstNonEmptyString([
            item["html"]?.stringValue,
            item["htmlPreview"]?.stringValue,
            item["previewHtml"]?.stringValue
        ]) {
            artifacts.append(
                BridgeArtifact(
                    id: "\(seedID)-html",
                    title: "HTML Preview",
                    kind: .htmlPreview,
                    language: "html",
                    body: html,
                    actions: [
                        BridgeArtifactAction(kind: .send, label: "Send", payload: html)
                    ],
                    prefersExpandedCanvas: true
                )
            )
        }

        if let diff = firstNonEmptyString([
            item["diff"]?.stringValue,
            item["patch"]?.stringValue,
            item["unifiedDiff"]?.stringValue
        ]),
           looksLikeDiff(diff) {
            artifacts.append(
                BridgeArtifact(
                    id: "\(seedID)-diff",
                    title: "Diff",
                    kind: .diff,
                    language: "diff",
                    body: diff,
                    actions: [
                        BridgeArtifactAction(kind: .apply, label: "Apply", payload: diff)
                    ],
                    isExpandedByDefault: true,
                    prefersExpandedCanvas: true
                )
            )
        }

        if let code = firstNonEmptyString([
            item["code"]?.stringValue,
            item["source"]?.stringValue,
            item["snippet"]?.stringValue
        ]) {
            let language = clean(item["language"]?.stringValue)
            artifacts.append(
                BridgeArtifact(
                    id: "\(seedID)-code",
                    title: "Code",
                    kind: .code,
                    language: language,
                    body: code,
                    actions: [
                        BridgeArtifactAction(kind: .send, label: "Send", payload: code)
                    ],
                    prefersExpandedCanvas: true
                )
            )
        }

        return artifacts
    }

    private func extractHeuristicArtifacts(from text: String, seedID: String) -> [BridgeArtifact] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var artifacts: [BridgeArtifact] = []
        let fenced = fencedBlocks(in: trimmed)

        for (index, block) in fenced.enumerated() {
            if block.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                continue
            }

            let blockID = "\(seedID)-fence-\(index)"
            if looksLikeDiff(block.body) || block.language == "diff" {
                artifacts.append(
                    BridgeArtifact(
                        id: blockID,
                        title: "Diff Snippet",
                        kind: .diff,
                        language: "diff",
                        body: block.body,
                        actions: [
                            BridgeArtifactAction(kind: .apply, label: "Apply", payload: block.body)
                        ],
                        isExpandedByDefault: true,
                        prefersExpandedCanvas: true
                    )
                )
                continue
            }

            let language = block.language.isEmpty ? nil : block.language
            if language == "html" || looksLikeHTML(block.body) {
                artifacts.append(
                    BridgeArtifact(
                        id: blockID,
                        title: "HTML Snippet",
                        kind: .htmlPreview,
                        language: "html",
                        body: block.body,
                        actions: [
                            BridgeArtifactAction(kind: .send, label: "Send", payload: block.body)
                        ],
                        prefersExpandedCanvas: true
                    )
                )
            } else {
                artifacts.append(
                    BridgeArtifact(
                        id: blockID,
                        title: "Code Snippet",
                        kind: .code,
                        language: language,
                        body: block.body,
                        actions: [
                            BridgeArtifactAction(kind: .send, label: "Send", payload: block.body)
                        ],
                        prefersExpandedCanvas: true
                    )
                )
            }
        }

        if artifacts.isEmpty, looksLikeDiff(trimmed) {
            artifacts.append(
                BridgeArtifact(
                    id: "\(seedID)-heuristic-diff",
                    title: "Diff",
                    kind: .diff,
                    language: "diff",
                    body: trimmed,
                    actions: [
                        BridgeArtifactAction(kind: .apply, label: "Apply", payload: trimmed)
                    ],
                    isExpandedByDefault: true,
                    prefersExpandedCanvas: true
                )
            )
        }

        if artifacts.isEmpty, let command = shellCommand(from: trimmed) {
            artifacts.append(
                BridgeArtifact(
                    id: "\(seedID)-heuristic-command",
                    title: "Command",
                    kind: .command,
                    language: "bash",
                    body: command,
                    actions: [
                        BridgeArtifactAction(kind: .run, label: "Run", payload: command)
                    ]
                )
            )
        }

        return artifacts
    }

    private func dedupeArtifacts(_ artifacts: [BridgeArtifact]) -> [BridgeArtifact] {
        var seen: Set<String> = []
        var deduped: [BridgeArtifact] = []

        for artifact in artifacts {
            let key = [
                artifact.kind.rawValue,
                artifact.title,
                String(artifact.body.prefix(260))
            ].joined(separator: "|")
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            deduped.append(artifact)
        }

        return deduped
    }

    private func commandString(from item: RPCValue) -> String {
        firstNonEmptyString([
            item["command"]?.stringValue,
            item["invocation"]?["command"]?.stringValue,
            item["toolInput"]?["command"]?.stringValue,
            item["input"]?["command"]?.stringValue
        ]) ?? ""
    }

    private func durationSummary(from item: RPCValue) -> String? {
        if let durationMs = item["durationMs"]?.intValue {
            return formatDuration(milliseconds: durationMs)
        }

        if let durationSec = item["durationSec"]?.intValue {
            return formatDuration(milliseconds: durationSec * 1000)
        }

        return nil
    }

    private func formatDuration(milliseconds: Int) -> String {
        if milliseconds < 1000 {
            return "\(milliseconds)ms"
        }

        let seconds = Double(milliseconds) / 1000
        if seconds < 10 {
            return String(format: "%.1fs", seconds)
        }
        return String(format: "%.0fs", seconds)
    }

    private func statusLabel(_ status: String) -> String? {
        guard !status.isEmpty else { return nil }
        switch status {
        case "success", "succeeded", "ok", "completed":
            return "Succeeded"
        case "failed", "error":
            return "Failed"
        case "running", "inprogress", "executing":
            return "Running"
        default:
            return status.capitalized
        }
    }

    private func summarizeArguments(_ value: RPCValue?) -> String? {
        guard let value else { return nil }

        switch value {
        case .string(let string):
            return clean(string)
        case .number(let number):
            return String(number)
        case .bool(let bool):
            return String(bool)
        case .null:
            return nil
        case .array, .object:
            let object = value.toJSONObject()
            guard JSONSerialization.isValidJSONObject(object),
                  let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
                  var json = String(data: data, encoding: .utf8) else {
                return nil
            }

            if json.count > 320 {
                json = String(json.prefix(317)) + "..."
            }
            return json
        }
    }

    private func valueAsIntString(_ value: RPCValue?) -> String? {
        if let intValue = value?.intValue {
            return String(intValue)
        }
        if let stringValue = clean(value?.stringValue) {
            return stringValue
        }
        return nil
    }

    private func shellCommand(from text: String) -> String? {
        let lines = text
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }

        for line in lines.prefix(4) {
            if line.hasPrefix("$ ") {
                let command = String(line.dropFirst(2))
                if !command.isEmpty {
                    return command
                }
            }
        }

        return nil
    }

    private func looksLikeDiff(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("diff --git") || trimmed.contains("@@") {
            return true
        }

        let hasHeaders = trimmed.contains("\n+++") && trimmed.contains("\n---")
        if hasHeaders {
            return true
        }

        let lines = trimmed.split(separator: "\n", omittingEmptySubsequences: true)
        let marked = lines.filter { line in
            line.hasPrefix("+") || line.hasPrefix("-")
        }
        return lines.count > 8 && marked.count > 3
    }

    private func looksLikeHTML(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("<html") ||
            lower.contains("<!doctype html") ||
            (lower.contains("<div") && lower.contains("</"))
    }

    private func fencedBlocks(in text: String) -> [(language: String, body: String)] {
        let pattern = "```([A-Za-z0-9_+.-]*)\\n([\\s\\S]*?)```"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return []
        }

        let range = NSRange(location: 0, length: text.utf16.count)
        let matches = regex.matches(in: text, options: [], range: range)

        return matches.compactMap { match in
            guard match.numberOfRanges >= 3,
                  let languageRange = Range(match.range(at: 1), in: text),
                  let bodyRange = Range(match.range(at: 2), in: text) else {
                return nil
            }

            let language = text[languageRange]
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let body = String(text[bodyRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            return (language, body)
        }
    }

    private func firstNonEmptyString(_ values: [String?]) -> String? {
        for value in values {
            if let cleaned = clean(value) {
                return cleaned
            }
        }
        return nil
    }

    private func clean(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func normalizedType(_ value: String?) -> String {
        guard let value else { return "" }
        return value
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]", with: "", options: .regularExpression)
    }
}
