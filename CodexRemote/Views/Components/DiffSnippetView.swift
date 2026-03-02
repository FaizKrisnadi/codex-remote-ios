import SwiftUI

struct DiffSnippetView: View {
    let diffText: String
    let maxLines: Int

    init(diffText: String, maxLines: Int = 18) {
        self.diffText = diffText
        self.maxLines = maxLines
    }

    var body: some View {
        let lines = diffText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let preview = Array(lines.prefix(maxLines))
        let remaining = max(0, lines.count - preview.count)

        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(preview.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(color(for: line))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if remaining > 0 {
                Text("… +\(remaining) more")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.56))
                    .padding(.top, 4)
            }
        }
        .padding(10)
        .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 10))
    }

    private func color(for line: String) -> Color {
        if line.hasPrefix("+") {
            return .green.opacity(0.86)
        }
        if line.hasPrefix("-") {
            return .red.opacity(0.86)
        }
        if line.hasPrefix("@@") || line.hasPrefix("diff --git") || line.hasPrefix("+++") || line.hasPrefix("---") {
            return .blue.opacity(0.88)
        }
        return .white.opacity(0.82)
    }
}
