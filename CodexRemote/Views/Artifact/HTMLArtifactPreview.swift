import SwiftUI
import WebKit

struct HTMLArtifactPreview: UIViewRepresentable {
    static let contentRuleListIdentifier = "codex-remote-block-external-network"
    static let blockExternalNetworkRuleListJSON = """
    [
      {
        "trigger": {
          "url-filter": "^https?://.*"
        },
        "action": {
          "type": "block"
        }
      },
      {
        "trigger": {
          "url-filter": "^wss?://.*"
        },
        "action": {
          "type": "block"
        }
      },
      {
        "trigger": {
          "url-filter": "^//.*"
        },
        "action": {
          "type": "block"
        }
      }
    ]
    """

    let sanitizedHTML: String

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        context.coordinator.configureAndLoad(html: sanitizedHTML, in: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.loadIfNeeded(html: sanitizedHTML, in: webView)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        private static var cachedRuleList: WKContentRuleList?

        private var isRuleListConfigured = false
        private var pendingHTML: String?
        private var loadedHTML: String?

        func configureAndLoad(html: String, in webView: WKWebView) {
            pendingHTML = html

            if let cached = Self.cachedRuleList {
                webView.configuration.userContentController.add(cached)
                isRuleListConfigured = true
                flushPendingLoad(in: webView)
                return
            }

            Task { @MainActor [weak self, weak webView] in
                guard let self, let webView else { return }
                if let store = WKContentRuleListStore.default(),
                   let ruleList = try? await store.compileContentRuleList(
                       forIdentifier: HTMLArtifactPreview.contentRuleListIdentifier,
                       encodedContentRuleList: HTMLArtifactPreview.blockExternalNetworkRuleListJSON
                   ) {
                    Self.cachedRuleList = ruleList
                    webView.configuration.userContentController.add(ruleList)
                }
                self.isRuleListConfigured = true
                self.flushPendingLoad(in: webView)
            }
        }

        func loadIfNeeded(html: String, in webView: WKWebView) {
            pendingHTML = html
            guard isRuleListConfigured else { return }
            flushPendingLoad(in: webView)
        }

        private func flushPendingLoad(in webView: WKWebView) {
            guard let html = pendingHTML, html != loadedHTML else { return }
            loadedHTML = html
            webView.loadHTMLString(html, baseURL: nil)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            guard let url = navigationAction.request.url,
                  let scheme = url.scheme?.lowercased() else {
                return .cancel
            }

            if scheme == "about" || scheme == "data" {
                return .allow
            }

            return .cancel
        }
    }
}
