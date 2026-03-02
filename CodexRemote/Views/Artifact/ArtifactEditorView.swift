import SwiftUI

struct ArtifactEditorView: View {
    @Binding var text: String

    var body: some View {
        TextEditor(text: $text)
            .font(.system(.body, design: .monospaced))
            .padding(8)
            .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            .foregroundStyle(.white.opacity(0.94))
    }
}
