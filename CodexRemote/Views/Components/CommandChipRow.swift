import SwiftUI

struct CommandChipRow: View {
    let artifact: BridgeArtifact

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: iconName)
                .foregroundStyle(iconColor)

            Text(displayText)
                .font(.system(.subheadline, design: .monospaced))
                .foregroundStyle(.white.opacity(0.94))
                .lineLimit(2)

            Spacer(minLength: 8)

            if let status = artifact.metadata["status"], !status.isEmpty {
                Text(status)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.78))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.08), in: Capsule())
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
    }

    private var displayText: String {
        let trimmed = artifact.body.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? artifact.title : trimmed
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

    private var iconColor: Color {
        if let status = artifact.metadata["status"]?.lowercased() {
            if status.contains("fail") || status.contains("error") {
                return .red
            }
            if status.contains("succeed") || status.contains("ok") {
                return .green
            }
        }

        switch artifact.kind {
        case .toolCall:
            return .cyan
        case .fileChange:
            return .blue
        default:
            return .white.opacity(0.74)
        }
    }
}
