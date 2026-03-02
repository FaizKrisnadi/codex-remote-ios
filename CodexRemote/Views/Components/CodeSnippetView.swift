import SwiftUI
import UIKit

struct CodeSnippetView: View {
    let codeText: String
    let language: String?
    let maxLines: Int
    let showsCopyButton: Bool

    init(codeText: String, language: String? = nil, maxLines: Int = 18, showsCopyButton: Bool = true) {
        self.codeText = codeText
        self.language = language
        self.maxLines = maxLines
        self.showsCopyButton = showsCopyButton
    }

    var body: some View {
        let lines = codeText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let preview = Array(lines.prefix(maxLines))
        let remaining = max(0, lines.count - preview.count)

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let languageLabel = languageDisplay {
                    Text(languageLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.78))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.09), in: Capsule())
                }

                Spacer()

                if showsCopyButton {
                    Button("Copy") {
                        UIPasteboard.general.string = codeText
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.84))
                }
            }

            Text(preview.joined(separator: "\n"))
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.white.opacity(0.90))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)

            if remaining > 0 {
                Text("… +\(remaining) more")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.56))
            }
        }
        .padding(10)
        .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 10))
    }

    private var languageDisplay: String? {
        guard let language,
              !language.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return language.uppercased()
    }
}
