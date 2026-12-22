import AppKit
import SwiftUI

struct ClipboardPane: View {
    @Bindable var model: PanelModel
    let focus: FocusState<PanelField?>.Binding
    let showsSettings: Bool

    var body: some View {
        if let item = model.clipboard.item(model.editedClip) {
            ClipEditor(model: model, item: item, focus: focus)
        } else {
            list
        }
    }

    private var list: some View {
        @Bindable var clipboard = model.clipboard
        let items = clipboard.visibleItems
        return VStack(spacing: 0) {
            PaneHeader(prompt: "Search clipboard", search: $clipboard.searchText,
                       field: .clipboardSearch, focus: focus) {
                IconButton(clipboard.showsFavoritesOnly ? "Show All Clips" : "Show Favorites Only",
                           symbol: clipboard.showsFavoritesOnly ? "star.fill" : "star",
                           isOn: clipboard.showsFavoritesOnly) {
                    clipboard.showsFavoritesOnly.toggle()
                }
                IconButton("Clear History (Keeps Favorites)", symbol: "trash") { model.clearClips() }
                    .disabled(clipboard.items.allSatisfy(\.isFavorite))
                if showsSettings { SettingsButton(model: model) }
            }
            if let problem = clipboard.problem {
                ProblemNotice(problem: problem) { clipboard.dismissProblem() }
            }
            if !model.settings.clipboardEnabled {
                Notice(symbol: "pause.circle", message: "Recording is paused", actionTitle: "Resume",
                       action: { model.settings.clipboardEnabled = true })
            }
            if clipboard.isAccessDenied {
                EmptyHint(
                    symbol: "lock", title: "TrayMe can't read the clipboard",
                    detail: "Allow “Paste from Other Apps” for TrayMe in Privacy & Security.",
                    actionTitle: "Open System Settings", action: { Self.openPrivacySettings() }
                )
            } else if items.isEmpty {
                emptyHint
            } else {
                rows(items)
            }
        }
        .onChange(of: items.map(\.id)) { _, ids in
            // New search results start at the best match. Otherwise the selection stays.
            let isStillThere = model.selectedClip.map(ids.contains) ?? false
            if !isStillThere || !clipboard.searchText.isEmpty { model.selectedClip = ids.first }
        }
    }

    @ViewBuilder
    private var emptyHint: some View {
        if !model.clipboard.searchText.isEmpty {
            EmptyHint(symbol: "magnifyingglass", title: "No matches")
        } else if model.clipboard.showsFavoritesOnly {
            EmptyHint(symbol: "star", title: "No favorites yet", detail: "Star a clip to keep it here.")
        } else {
            EmptyHint(symbol: Pane.clipboard.symbol, title: "Nothing copied yet",
                      detail: "What you copy shows up here.")
        }
    }

    private func rows(_ items: [ClipboardItem]) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(items) { item in
                        ClipRow(model: model, item: item, isSelected: item.id == model.selectedClip)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 8)
            }
            .onChange(of: model.selectedClip) { _, id in
                if let id { scroll.scrollTo(id) }
            }
        }
    }

    private static func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

private struct ClipRow: View {
    let model: PanelModel
    let item: ClipboardItem
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            icon
                .frame(width: 32, height: 32)
                .background(.primary.opacity(0.05))
                .clipShape(.rect(cornerRadius: 6))
            Text(item.summary)
                .font(item.type == .code ? .system(size: 12, design: .monospaced) : .system(size: 13))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .modifier(SelectionBackground(isSelected: isSelected, isHovered: isHovered, isActive: model.pane == .clipboard))
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .onTapGesture {
            model.activate(.clipboard)
            if NSEvent.isDoubleClick {
                model.useClip(item.id)
            } else {
                model.copyClip(item.id)
            }
        }
        .contextMenu { menu }
        .help(item.type == .file ? item.content : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.copyClip(item.id) }
        .accessibilityAction(named: item.isFavorite ? "Remove from Favorites" : "Add to Favorites") {
            model.clipboard.toggleFavorite(item.id)
        }
        .accessibilityAction(named: "Edit") { model.editClip(item.id) }
        .accessibilityAction(named: "Delete") { model.deleteClip(item.id) }
    }

    @ViewBuilder
    private var icon: some View {
        if item.type == .image {
            ClipThumbnail(url: model.clipboard.imageURL(item.id))
        } else {
            Image(systemName: item.isSecret ? "lock" : symbol)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
    }

    private var symbol: String {
        switch item.type {
        case .text: "text.alignleft"
        case .url: "link"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .image: "photo"
        case .file: item.fileURLs.count > 1 ? "doc.on.doc" : "doc"
        }
    }

    @ViewBuilder
    private var trailing: some View {
        if isHovered {
            HStack(spacing: 0) {
                IconButton(item.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                           symbol: item.isFavorite ? "star.fill" : "star", isOn: item.isFavorite) {
                    model.clipboard.toggleFavorite(item.id)
                }
                if item.type != .file {
                    IconButton("Edit", symbol: "pencil") { model.editClip(item.id) }
                }
                IconButton("Delete", symbol: "xmark") { model.deleteClip(item.id) }
            }
        } else {
            HStack(spacing: 6) {
                if item.isFavorite {
                    Image(systemName: "star.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.tint)
                }
                Text(RelativeTime.text(for: item.timestamp, now: model.now))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    @ViewBuilder
    private var menu: some View {
        Button("Copy") { model.copyClip(item.id) }
        if item.hasFormatting {
            Button("Copy as Plain Text") { model.copyClip(item.id, plainText: true) }
        }
        if item.recognizedText?.isEmpty == false {
            Button("Copy Text from Image") { model.copyImageText(item) }
        }
        if item.type == .url, let url = URL(string: item.content.trimmingCharacters(in: .whitespacesAndNewlines)),
           url.scheme == "https" || url.scheme == "http" {
            Button("Open Link") {
                NSWorkspace.shared.open(url)
                model.closePanel()
            }
        }
        if item.type == .file {
            Button("Show in Finder") { model.editClip(item.id) }
            if model.settings.filesEnabled {
                Button("Add to Files") { model.addFiles(item.fileURLs) }
            }
        } else {
            Button(item.type == .image ? "Edit Image…" : "Edit") { model.editClip(item.id) }
        }
        Button(item.isFavorite ? "Remove from Favorites" : "Add to Favorites") {
            model.clipboard.toggleFavorite(item.id)
        }
        Divider()
        Button("Delete", role: .destructive) { model.deleteClip(item.id) }
    }

    private var accessibilityLabel: String {
        let kind = switch item.type {
        case .text: "Text"
        case .url: "Link"
        case .code: "Code"
        case .image: "Image"
        case .file: "File"
        }
        let summary = item.isSecret ? "Hidden, looks like a password" : item.summary
        return "\(kind), \(summary), \(RelativeTime.text(for: item.timestamp, now: model.now))"
            + (item.isFavorite ? ", favorite" : "")
    }
}

/// Replaces the list while a text clip is edited. Changes are saved as you type.
private struct ClipEditor: View {
    let model: PanelModel
    let item: ClipboardItem
    let focus: FocusState<PanelField?>.Binding

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                IconButton("Back to Clipboard", symbol: "chevron.left") { model.closeClipEditor() }
                Text("Edit Clip")
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                IconButton(item.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                           symbol: item.isFavorite ? "star.fill" : "star", isOn: item.isFavorite) {
                    model.clipboard.toggleFavorite(item.id)
                }
                Button("Copy") { model.useClip(item.id) }
                    .controlSize(.small)
            }
            .padding(10)
            TextEditor(text: Binding(
                get: { item.content },
                set: { model.clipboard.edit(item.id, content: $0) }
            ))
            .font(.system(size: 13, design: item.type == .code ? .monospaced : .default))
            .scrollContentBackground(.hidden)
            .focused(focus, equals: .clipEditor)
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            .accessibilityLabel("Clip text")
            .id(item.id)
        }
    }
}
