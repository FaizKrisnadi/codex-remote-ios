import WebKit
import XCTest
@testable import CodexRemote

final class HTMLArtifactSanitizerTests: XCTestCase {
    private let sanitizer = HTMLArtifactSanitizer()

    func testStripsScriptsHandlersBaseMetaRefreshAndDangerousURLs() {
        let raw = """
        <base href="https://evil.example/">
        <meta http-equiv="refresh" content="0;url=https://evil.example/">
        <script>alert(1)</script>
        <img src=https://evil.example/pixel.png onerror=alert(1) srcset="https://evil.example/a.png 1x, //evil.example/b.png 2x">
        <a href=javascript:alert(1)>Click</a>
        <a href="//evil.example/leak">Proto-relative</a>
        <div style="background: url('https://evil.example/bg.png')">Hello</div>
        <style>@import url("https://evil.example/s.css"); body { background: url(//evil.example/x.png); }</style>
        """

        let result = sanitizer.sanitize(raw)

        XCTAssertFalse(result.html.lowercased().contains("<script"))
        XCTAssertFalse(result.html.lowercased().contains("<base"))
        XCTAssertFalse(result.html.lowercased().contains("http-equiv=\"refresh\""))
        XCTAssertFalse(result.html.lowercased().contains("onerror="))
        XCTAssertFalse(result.html.lowercased().contains("javascript:"))
        XCTAssertFalse(result.html.contains("evil.example"))
        XCTAssertTrue(result.html.contains("Content-Security-Policy"))
        XCTAssertTrue(result.warnings.contains("Scripts were removed for safety."))
        XCTAssertTrue(result.warnings.contains("Base tags were removed for safety."))
        XCTAssertTrue(result.warnings.contains("Meta refresh tags were removed for safety."))
        XCTAssertTrue(result.warnings.contains("Inline event handlers were removed."))
        XCTAssertTrue(result.warnings.contains("javascript: URLs were blocked."))
        XCTAssertTrue(result.warnings.contains("External links/assets were blocked in preview."))
    }

    func testInjectsCSPSafelyWithUppercaseHTMLAttributesAndExpandingUnicode() {
        // Turkish dotted capital İ expands in UTF-16 length when lowercased,
        // which previously caused invalid index slicing when mixing lowercased indices.
        let raw = """
        <!DOCTYPE html>
        <!-- İİİİİİİİİİ -->
        <HTML lang="tr"><HEAD data-x="İ"><title>İSTANBUL</title></HEAD><body><p>Merhaba İ</p></body></HTML>
        """

        let result = sanitizer.sanitize(raw)

        XCTAssertTrue(result.html.contains("http-equiv=\"Content-Security-Policy\""))
        XCTAssertTrue(result.html.contains("<title>İSTANBUL</title>"))
        XCTAssertTrue(result.html.contains("<p>Merhaba İ</p>"))
    }

    func testInjectsHeadAndCSPWhenHTMLTagHasAttributesAndNoHeadTag() {
        let raw = "<HTML lang=\"en\"><body><h1>Report</h1></body></HTML>"
        let result = sanitizer.sanitize(raw)

        XCTAssertTrue(result.html.contains("<head><meta http-equiv=\"Content-Security-Policy\""))
        XCTAssertTrue(result.html.contains("<h1>Report</h1>"))
    }

    func testWrapsFragmentWithCSPAndViewport() {
        let result = sanitizer.sanitize("<div><p>Safe</p></div>")

        XCTAssertTrue(result.html.contains("<!doctype html>"))
        XCTAssertTrue(result.html.contains("Content-Security-Policy"))
        XCTAssertTrue(result.html.contains("<div><p>Safe</p></div>"))
        XCTAssertTrue(result.warnings.isEmpty)
    }

    @MainActor
    func testWebKitContentRuleListCompiles() async throws {
        let store = try XCTUnwrap(WKContentRuleListStore.default())
        let compiled = try await store.compileContentRuleList(
            forIdentifier: "codex-remote-test-block-network",
            encodedContentRuleList: HTMLArtifactPreview.blockExternalNetworkRuleListJSON
        )
        XCTAssertNotNil(compiled)
    }
}
