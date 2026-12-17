import XCTest
@testable import CodexRemote

final class ArtifactParserTests: XCTestCase {
    private let parser = ArtifactParser()

    func testParsesCommandExecutionStructuredArtifactAndFallback() {
        let item: RPCValue = .object([
            "type": .string("commandExecution"),
            "command": .string("swift test"),
            "status": .string("completed"),
            "durationMs": .number(1250)
        ])

        XCTAssertEqual(parser.fallbackContent(for: item), "Ran command: swift test")

        let artifacts = parser.parseArtifacts(
            item: item,
            role: .system,
            content: "Ran command: swift test",
            seedID: "item-1"
        )

        XCTAssertEqual(artifacts.count, 1)
        XCTAssertEqual(artifacts[0].kind, .command)
        XCTAssertEqual(artifacts[0].body, "swift test")
        XCTAssertEqual(artifacts[0].subtitle, "Succeeded • 1.2s")
        XCTAssertEqual(artifacts[0].actions.first?.kind, .run)
    }

    func testParsesFileChangeWithUnifiedDiff() {
        let patch = """
        diff --git a/App.swift b/App.swift
        --- a/App.swift
        +++ b/App.swift
        @@ -1 +1 @@
        -old
        +new
        """
        let item: RPCValue = .object([
            "type": .string("fileChange"),
            "filePath": .string("App.swift"),
            "linesAdded": .number(1),
            "linesRemoved": .number(1),
            "patch": .string(patch)
        ])

        let artifacts = parser.parseArtifacts(
            item: item,
            role: .system,
            content: "Applied file changes: App.swift",
            seedID: "item-2"
        )

        XCTAssertTrue(artifacts.contains(where: { $0.kind == .fileChange && $0.subtitle == "App.swift" }))
        let diffArtifact = artifacts.first(where: { $0.kind == .diff })
        XCTAssertNotNil(diffArtifact)
        XCTAssertEqual(diffArtifact?.actions.first?.kind, .apply)
    }

    func testParsesHeuristicFencedCodeHTMLAndDiffForAssistantOnly() {
        let assistantText = """
        Here is the snippet:
        ```swift
        print("hello")
        ```

        And preview:
        ```html
        <div>Hi</div>
        ```
        """

        let assistantArtifacts = parser.parseArtifacts(
            item: .object(["type": .string("assistantMessage")]),
            role: .assistant,
            content: assistantText,
            seedID: "item-3"
        )

        XCTAssertEqual(assistantArtifacts.count, 2)
        XCTAssertEqual(assistantArtifacts[0].kind, .code)
        XCTAssertEqual(assistantArtifacts[0].language, "swift")
        XCTAssertEqual(assistantArtifacts[1].kind, .htmlPreview)

        let userArtifacts = parser.parseArtifacts(
            item: .object(["type": .string("userMessage")]),
            role: .user,
            content: assistantText,
            seedID: "item-4"
        )
        XCTAssertTrue(userArtifacts.isEmpty)
    }
}
