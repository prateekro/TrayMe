import AppKit
import SwiftUI

struct MarkdownView: View {
    let source: String

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(Array(Markdown.blocks(in: source).enumerated()), id: \.offset) { _, block in
                    view(for: block)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
            .textSelection(.enabled)
        }
        .font(.system(size: 13))
        .environment(\.openURL, OpenURLAction { url in
            // A note can hold text from anywhere, so only ordinary links are opened.
            ["https", "http", "mailto"].contains(url.scheme?.lowercased() ?? "") ? .systemAction : .discarded
        })
    }

    @ViewBuilder
    private func view(for block: Markdown.Block) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(Markdown.inline(text))
                .font(.system(size: [20, 17, 15][min(level, 3) - 1], weight: .semibold))
                .padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
        case .paragraph(let text):
            Text(Markdown.inline(text))
        case .bullet(let indent, let text):
            row(indent, text) { Text("•") }
        case .numbered(let indent, let number, let text):
            row(indent, text) { Text("\(number).").monospacedDigit() }
        case .task(let indent, let isDone, let text):
            row(indent, text) {
                Image(systemName: isDone ? "checkmark.square.fill" : "square")
                    .accessibilityLabel(isDone ? "Done" : "Not done")
            }
        case .quote(let text):
            Text(Markdown.inline(text))
                .foregroundStyle(.secondary)
                .padding(.leading, 10)
                .overlay(alignment: .leading) { Rectangle().fill(.tertiary).frame(width: 2) }
        case .code(let text):
            Text(text)
                .font(.system(size: 12, design: .monospaced))
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(0.05), in: .rect(cornerRadius: 6))
        case .divider:
            Divider()
        }
    }

    private func row(_ indent: Int, _ text: String, @ViewBuilder mark: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            mark().foregroundStyle(.secondary)
            Text(Markdown.inline(text))
        }
        .padding(.leading, Double(indent) * 16)
    }
}
