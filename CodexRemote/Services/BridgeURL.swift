import Foundation

enum BridgeURL {
    static func normalize(_ raw: String) -> URL? {
        var candidate = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else {
            return nil
        }

        if !candidate.contains("://") {
            candidate = "http://\(candidate)"
        }

        guard var components = URLComponents(string: candidate),
              let rawScheme = components.scheme?.lowercased() else {
            return nil
        }

        switch rawScheme {
        case "ws":
            components.scheme = "http"
        case "wss":
            components.scheme = "https"
        case "http", "https":
            break
        default:
            return nil
        }

        guard let host = components.host, !host.isEmpty else {
            return nil
        }

        if components.user != nil || components.password != nil {
            return nil
        }

        components.query = nil
        components.fragment = nil
        components.path = ""

        return components.url
    }

    static func webSocketURL(from baseURL: URL) -> URL {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) ?? URLComponents()
        if components.path.hasSuffix("/") {
            components.path.removeLast()
        }
        components.path = components.path + "/rpc"

        if components.scheme == "https" {
            components.scheme = "wss"
        } else {
            components.scheme = "ws"
        }

        return components.url ?? baseURL
    }

    static func isLikelyPrivateNetworkHost(_ host: String) -> Bool {
        let normalized = host.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized == "localhost" || normalized == "127.0.0.1" || normalized == "::1" || normalized.hasSuffix(".local") {
            return true
        }

        let parts = normalized.split(separator: ".")
        guard parts.count == 4,
              let a = Int(parts[0]),
              let b = Int(parts[1]) else {
            return normalized.hasPrefix("100.")
        }

        return a == 10 ||
        (a == 172 && (16...31).contains(b)) ||
        (a == 192 && b == 168) ||
        (a == 169 && b == 254) ||
        (a == 100 && (64...127).contains(b))
    }
}
