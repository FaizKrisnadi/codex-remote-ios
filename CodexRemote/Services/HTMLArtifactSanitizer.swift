import Foundation

struct HTMLSanitizationResult {
    let html: String
    let warnings: [String]
}

struct HTMLArtifactSanitizer {
    func sanitize(_ rawHTML: String) -> HTMLSanitizationResult {
        var html = rawHTML
        var warnings: [String] = []

        let scriptBlockRemoved = replaceRegex(
            in: &html,
            pattern: "(?is)<script\\b[^>]*>.*?</script>",
            replacement: ""
        )
        let strayScriptRemoved = replaceRegex(
            in: &html,
            pattern: "(?is)<script\\b[^>]*/?>",
            replacement: ""
        )
        if scriptBlockRemoved + strayScriptRemoved > 0 {
            warnings.append("Scripts were removed for safety.")
        }

        let baseTagsRemoved = replaceRegex(
            in: &html,
            pattern: "(?is)<base\\b[^>]*>",
            replacement: ""
        )
        if baseTagsRemoved > 0 {
            warnings.append("Base tags were removed for safety.")
        }

        let metaRefreshRemoved = replaceRegex(
            in: &html,
            pattern: "(?is)<meta\\b[^>]*\\bhttp-equiv\\s*=\\s*(?:\"[^\"]*refresh[^\"]*\"|'[^']*refresh[^']*'|refresh\\b)[^>]*>",
            replacement: ""
        )
        if metaRefreshRemoved > 0 {
            warnings.append("Meta refresh tags were removed for safety.")
        }

        let eventHandlerPattern = "(?i)(?:[\\s/]|(?<=[\"']))on[a-z]+\\s*=\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s>]+)"
        let handlersRemoved = replaceRegex(in: &html, pattern: eventHandlerPattern, replacement: " ")
        if handlersRemoved > 0 {
            warnings.append("Inline event handlers were removed.")
        }

        let quotedDangerousURLRemoved = replaceRegex(
            in: &html,
            pattern: "(?i)\\b(href|src|action|formaction|poster|xlink:href|data)\\s*=\\s*([\"'])\\s*(?:javascript|vbscript):[^\"']*\\2",
            replacement: "$1=\"#\""
        )
        let unquotedDangerousURLRemoved = replaceRegex(
            in: &html,
            pattern: "(?i)\\b(href|src|action|formaction|poster|xlink:href|data)\\s*=\\s*(?:javascript|vbscript):[^\\s>\"']+",
            replacement: "$1=\"#\""
        )
        if quotedDangerousURLRemoved + unquotedDangerousURLRemoved > 0 {
            warnings.append("javascript: URLs were blocked.")
        }

        let quotedRemoteAssetsBlocked = replaceRegex(
            in: &html,
            pattern: "(?i)\\b(href|src|action|formaction|poster|xlink:href|background|cite|data)\\s*=\\s*([\"'])\\s*(?:https?://|wss?://|//)[^\"']*\\2",
            replacement: "$1=\"#\""
        )
        let unquotedRemoteAssetsBlocked = replaceRegex(
            in: &html,
            pattern: "(?i)\\b(href|src|action|formaction|poster|xlink:href|background|cite|data)\\s*=\\s*(?:https?://|wss?://|//)[^\\s>\"']+",
            replacement: "$1=\"#\""
        )
        let quotedSrcsetBlocked = replaceRegex(
            in: &html,
            pattern: "(?i)\\bsrcset\\s*=\\s*([\"'])[^\"']*(?:https?://|wss?://|//)[^\"']*\\1",
            replacement: "srcset=\"\""
        )
        let unquotedSrcsetBlocked = replaceRegex(
            in: &html,
            pattern: "(?i)\\bsrcset\\s*=\\s*(?:https?://|wss?://|//)[^\\s>\"']+",
            replacement: "srcset=\"\""
        )
        let cssURLBlocked = replaceRegex(
            in: &html,
            pattern: "(?i)url\\s*\\(\\s*(?:\"\\s*(?:https?://|wss?://|//)[^\"]*\"|'\\s*(?:https?://|wss?://|//)[^']*'|\\s*(?:https?://|wss?://|//)[^)\\s]+)[^)]*\\)",
            replacement: "url()"
        )
        let cssImportBlocked = replaceRegex(
            in: &html,
            pattern: "(?i)@import\\s+(?:url\\s*\\([^)]*\\)|\"[^\"]*\"|'[^']*')[^;\\n]*;?",
            replacement: ""
        )
        let totalRemoteBlocked = quotedRemoteAssetsBlocked +
            unquotedRemoteAssetsBlocked +
            quotedSrcsetBlocked +
            unquotedSrcsetBlocked +
            cssURLBlocked +
            cssImportBlocked
        if totalRemoteBlocked > 0 {
            warnings.append("External links/assets were blocked in preview.")
        }

        let finalHTML = wrappedWithSafetyContainer(html)
        return HTMLSanitizationResult(html: finalHTML, warnings: warnings)
    }

    private func wrappedWithSafetyContainer(_ html: String) -> String {
        let csp = "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; img-src data:; style-src 'unsafe-inline'; font-src data:;\">"
        let viewport = "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"
        let injectedMeta = csp + viewport

        let fullRange = NSRange(location: 0, length: html.utf16.count)
        if let htmlRegex = try? NSRegularExpression(pattern: "<html\\b[^>]*>", options: [.caseInsensitive]),
           let htmlMatch = htmlRegex.firstMatch(in: html, options: [], range: fullRange),
           let htmlRange = Range(htmlMatch.range, in: html) {
            let afterHTMLRange = NSRange(
                location: htmlMatch.range.upperBound,
                length: html.utf16.count - htmlMatch.range.upperBound
            )
            if let headRegex = try? NSRegularExpression(pattern: "<head\\b[^>]*>", options: [.caseInsensitive]),
               let headMatch = headRegex.firstMatch(in: html, options: [], range: afterHTMLRange),
               let headRange = Range(headMatch.range, in: html) {
                var output = html
                output.insert(contentsOf: injectedMeta, at: headRange.upperBound)
                return output
            }

            var output = html
            output.insert(contentsOf: "<head>\(injectedMeta)</head>", at: htmlRange.upperBound)
            return output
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
