import Foundation

struct HTMLSanitizationResult {
    let html: String
    let warnings: [String]
}

struct HTMLArtifactSanitizer {
    func sanitize(_ rawHTML: String) -> HTMLSanitizationResult {
        var html = rawHTML
        var warnings: [String] = []

        let scriptPattern = "(?is)<script\\b[^>]*>.*?</script>"
        let scriptsRemoved = replaceRegex(in: &html, pattern: scriptPattern, replacement: "")
        if scriptsRemoved > 0 {
            warnings.append("Scripts were removed for safety.")
        }

        let eventHandlerPattern = "(?i)\\son[a-z]+\\s*=\\s*(\"[^\"]*\"|'[^']*'|[^\\s>]+)"
        let handlersRemoved = replaceRegex(in: &html, pattern: eventHandlerPattern, replacement: "")
        if handlersRemoved > 0 {
            warnings.append("Inline event handlers were removed.")
        }

        let javascriptURLPattern = "(?i)(href|src)\\s*=\\s*([\"'])\\s*javascript:[^\"']*\\2"
        let javascriptURLRewritten = replaceRegex(in: &html, pattern: javascriptURLPattern, replacement: "$1=\"#\"")
        if javascriptURLRewritten > 0 {
            warnings.append("javascript: URLs were blocked.")
        }

        let remoteAssetPattern = "(?i)(href|src)\\s*=\\s*([\"'])https?://[^\"']*\\2"
        let remoteAssetsBlocked = replaceRegex(in: &html, pattern: remoteAssetPattern, replacement: "$1=\"#\"")
        if remoteAssetsBlocked > 0 {
            warnings.append("External links/assets were blocked in preview.")
        }

        let finalHTML = wrappedWithSafetyContainer(html)
        return HTMLSanitizationResult(html: finalHTML, warnings: warnings)
    }

    private func wrappedWithSafetyContainer(_ html: String) -> String {
        let csp = "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; img-src data:; style-src 'unsafe-inline'; font-src data:;\">"
        let viewport = "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"

        let lower = html.lowercased()
        if lower.contains("<html") {
            if let headRange = lower.range(of: "<head>") {
                var output = html
                output.insert(contentsOf: csp + viewport, at: headRange.upperBound)
                return output
            }
            return html.replacingOccurrences(of: "<html>", with: "<html><head>\(csp)\(viewport)</head>")
        }

        return """
        <!doctype html>
        <html>
        <head>
        \(csp)
        \(viewport)
        </head>
        <body>
        \(html)
        </body>
        </html>
        """
    }

    private func replaceRegex(in text: inout String, pattern: String, replacement: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return 0
        }

        let range = NSRange(location: 0, length: text.utf16.count)
        let matches = regex.numberOfMatches(in: text, options: [], range: range)
        guard matches > 0 else { return 0 }
        text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: replacement)
        return matches
    }
}
