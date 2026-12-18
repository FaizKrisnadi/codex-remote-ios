import SwiftUI

private enum ArtifactDetailTab: String, CaseIterable, Identifiable {
    case source
    case preview

    var id: String { rawValue }

    var title: String {
        switch self {
        case .source:
            return "Source"
        case .preview:
            return "Preview"
        }
    }
}

struct ArtifactDetailView: View {
    let artifact: BridgeArtifact
    let actionDisabledReason: String?
    let onClose: () -> Void
    let onPerformAction: (BridgeArtifactAction, String) -> Void

    @State private var isEditing = false
    @State private var editorText: String
    @State private var selectedTab: ArtifactDetailTab = .source

    init(
        artifact: BridgeArtifact,
        actionDisabledReason: String?,
        onClose: @escaping () -> Void,
        onPerformAction: @escaping (BridgeArtifactAction, String) -> Void
    ) {
        self.artifact = artifact
        self.actionDisabledReason = actionDisabledReason
        self.onClose = onClose
        self.onPerformAction = onPerformAction
        _editorText = State(initialValue: artifact.body)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                titleHeader

                if supportsPreviewTab {
                    Picker("View", selection: $selectedTab) {
                        ForEach(ArtifactDetailTab.allCases) { tab in
                            Text(tab.title).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if supportsPreviewTab && selectedTab == .preview {
                    previewPanel
                } else if isEditing {
                    ArtifactEditorView(text: $editorText)
                } else {
                    sourcePanel
                }

                actionToolbar
            }
            .padding(14)
            .background(.black)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") {
                        onClose()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if supportsEditing {
                        Button(isEditing ? "Done" : "Edit") {
                            isEditing.toggle()
                            selectedTab = .source
                        }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .preferredColorScheme(.dark)
        }
    }

    private var titleHeader: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(artifact.title)
                .font(.headline)
                .foregroundStyle(.white)

            if let subtitle = artifact.subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.66))
            }

            if hasUnsavedChanges {
                Text("Edited")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.orange.opacity(0.15), in: Capsule())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var sourcePanel: some View {
        switch artifact.kind {
        case .diff:
            ScrollView {
                DiffSnippetView(diffText: editorText, maxLines: Int.max)
            }
            .scrollIndicators(.hidden)
        case .command, .toolCall:
            CommandChipRow(
                artifact: BridgeArtifact(
                    id: artifact.id,
                    title: artifact.title,
                    subtitle: artifact.subtitle,
                    kind: artifact.kind,
                    language: artifact.language,
                    body: editorText,
                    metadata: artifact.metadata,
                    actions: artifact.actions,
                    isExpandedByDefault: true,
                    prefersExpandedCanvas: artifact.prefersExpandedCanvas
                )
            )
        default:
            ScrollView {
                CodeSnippetView(
                    codeText: editorText,
                    language: artifact.kind == .htmlPreview ? "html" : artifact.language,
                    maxLines: Int.max,
                    showsCopyButton: true
                )
            }
            .scrollIndicators(.hidden)
        }
    }

    @ViewBuilder
    private var previewPanel: some View {
        let result = HTMLArtifactSanitizer().sanitize(editorText)

        VStack(alignment: .leading, spacing: 8) {
            if result.warnings.isEmpty {
                EmptyView()
            } else {
                ForEach(result.warnings, id: \.self) { warning in
                    Text(warning)
                        .font(.caption)
                        .foregroundStyle(.orange.opacity(0.90))
                }
            }

            HTMLArtifactPreview(sanitizedHTML: result.html)
                .clipShape(.rect(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(.white.opacity(0.12), lineWidth: 1)
                )
        }
    }

    private var actionToolbar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !artifact.actions.isEmpty {
                HStack(spacing: 8) {
                    ForEach(artifact.actions) { action in
                        Button(action.label) {
                            onPerformAction(action, editorText)
                        }
                        .buttonStyle(.plain)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.white.opacity(0.10), in: Capsule())
                        .opacity(actionDisabledReason == nil ? 1 : 0.45)
                        .disabled(actionDisabledReason != nil)
                    }
                }
            }

            if let actionDisabledReason {
                Text(actionDisabledReason)
                    .font(.caption)
                    .foregroundStyle(.orange.opacity(0.90))
            }
        }
    }

    private var supportsPreviewTab: Bool {
        artifact.kind == .htmlPreview
    }

    private var supportsEditing: Bool {
        artifact.kind == .code || artifact.kind == .diff || artifact.kind == .htmlPreview || artifact.kind == .command
    }

    private var hasUnsavedChanges: Bool {
        editorText != artifact.body
    }
}
