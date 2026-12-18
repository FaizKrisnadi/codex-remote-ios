import SwiftUI

struct ArtifactCardView: View {
    let artifact: BridgeArtifact
    let actionDisabledReason: String?
    let onOpen: () -> Void
    let onAction: (BridgeArtifactAction) -> Void

    @State private var isExpanded: Bool

    init(
        artifact: BridgeArtifact,
        actionDisabledReason: String?,
        onOpen: @escaping () -> Void,
        onAction: @escaping (BridgeArtifactAction) -> Void
    ) {
        self.artifact = artifact
        self.actionDisabledReason = actionDisabledReason
        self.onOpen = onOpen
        self.onAction = onAction
        _isExpanded = State(initialValue: artifact.isExpandedByDefault)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            if let subtitle = artifact.subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.64))
            }

            previewBlock

            if !artifact.actions.isEmpty {
                actionRow
            }

            if let actionDisabledReason {
                Text(actionDisabledReason)
                    .font(.caption2)
                    .foregroundStyle(.orange.opacity(0.88))
            }
        }
        .padding(12)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: iconName)
                .foregroundStyle(.white.opacity(0.82))

            Text(artifact.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.94))

            Spacer(minLength: 8)

            Button(isExpanded ? "Collapse" : "Expand") {
                isExpanded.toggle()
            }
            .buttonStyle(.plain)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white.opacity(0.70))

            Button("Open") {
                onOpen()
            }
            .buttonStyle(.plain)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.blue.opacity(0.95))
        }
    }

    @ViewBuilder
    private var previewBlock: some View {
        switch artifact.kind {
        case .command, .toolCall:
            CommandChipRow(artifact: artifact)
        case .diff:
            DiffSnippetView(diffText: artifact.body, maxLines: isExpanded ? 26 : 9)
        case .code:
            CodeSnippetView(
                codeText: artifact.body,
                language: artifact.language,
                maxLines: isExpanded ? 24 : 8,
                showsCopyButton: isExpanded
            )
        case .htmlPreview:
            CodeSnippetView(
                codeText: artifact.body,
                language: "html",
                maxLines: isExpanded ? 20 : 7,
                showsCopyButton: isExpanded
            )
        case .fileChange:
            Text(artifact.body)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.white.opacity(0.84))
                .lineLimit(isExpanded ? nil : 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private var actionRow: some View {
        HStack(spacing: 8) {
            ForEach(artifact.actions) { action in
                Button(action.label) {
                    onAction(action)
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.90))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.white.opacity(0.10), in: Capsule())
                .opacity(actionDisabledReason == nil ? 1 : 0.45)
                .disabled(actionDisabledReason != nil)
            }
        }
    }

    private var iconName: String {
        switch artifact.kind {
        case .command:
            return "terminal"
        case .toolCall:
            return "wrench.and.screwdriver"
        case .fileChange:
            return "doc.badge.gearshape"
        case .code:
            return "curlybraces"
        case .diff:
            return "arrow.triangle.branch"
        case .htmlPreview:
            return "globe"
        }
    }
}
