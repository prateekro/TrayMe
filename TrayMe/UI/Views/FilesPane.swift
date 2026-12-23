import AppKit
import SwiftUI

struct FilesPane: View {
    @Bindable var model: PanelModel
    let focus: FocusState<PanelField?>.Binding
    let showsSettings: Bool

    fileprivate static let cardWidth = 96.0
    private static let spacing = 6.0
    private static let padding = 10.0

    var body: some View {
        @Bindable var files = model.files
        let visible = files.visibleFiles
        VStack(spacing: 0) {
            PaneHeader(prompt: "Search files", search: $files.searchText, field: .filesSearch, focus: focus) {
                if files.isWorking { ProgressView().controlSize(.small) }
                if !files.files.isEmpty {
                    count(files.files.count)
                    IconButton("Share", symbol: "square.and.arrow.up") { model.shareFiles(model.selectedFiles) }
                        .disabled(model.fileSelection.ids.isEmpty)
                }
                options
                if showsSettings { SettingsButton(model: model) }
            }
            if let problem = files.problem {
                ProblemNotice(problem: problem) { files.dismissProblem() }
            }
            if !visible.isEmpty {
                grid(visible)
            } else if files.files.isEmpty {
                EmptyHint(symbol: "tray.and.arrow.down", title: "Drop files or pictures here",
                          detail: "They stay handy until you remove them.")
            } else {
                EmptyHint(symbol: "magnifyingglass", title: "No matches")
            }
        }
        .contentShape(.rect)
        .onTapGesture {
            model.activate(.files)
            model.selectedFile = nil
        }
        .onChange(of: files.searchText) { model.selectedFile = files.visibleFiles.first?.id }
    }

    private func count(_ number: Int) -> some View {
        let limit = model.settings.filesLimit
        let selected = model.fileSelection.ids.count
        return Text(selected > 1 ? "\(selected) selected" : "\(number)/\(limit)")
            .font(.system(size: 11))
            .monospacedDigit()
            .foregroundStyle(number < limit ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.orange))
            .fixedSize()
            .help("The shelf holds \(number) of \(limit) files. Change the limit in Settings.")
            .accessibilityLabel(selected > 1 ? "\(selected) of \(number) files selected" : "\(number) of \(limit) files")
    }

    private func grid(_ files: [FileItem]) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.cardWidth), spacing: Self.spacing)],
                          spacing: Self.spacing) {
                    ForEach(files) { file in
                        FileCard(model: model, file: file, isSelected: model.fileSelection.ids.contains(file.id))
                    }
                }
                .padding([.horizontal, .bottom], Self.padding)
            }
            .onGeometryChange(for: Int.self) { proxy in
                FilesPane.columns(in: proxy.size.width)
            } action: { model.fileColumns = $0 }
            .onChange(of: model.selectedFile) { _, id in
                if let id { scroll.scrollTo(id) }
            }
        }
    }

    nonisolated private static func columns(in width: Double) -> Int {
        max(1, Int((width - 20 + 6) / (96 + 6)))
    }

    private var options: some View {
        Menu {
            Toggle("Keep Copies of Added Files", isOn: Bindable(model.settings).copiesFiles)
            Button("Show Copies in Finder") { model.files.openStorageFolder() }
            Divider()
            Button("Remove Links") { model.clearFiles(.references) }
            Button("Remove Copies") { model.clearFiles(.copies) }
            Button("Remove Everything") { model.clearFiles(.everything) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: 24, height: 24)
        .help("File Options")
        .accessibilityLabel("File Options")
    }
}

private struct FileCard: View {
    let model: PanelModel
    let file: FileItem
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        let isCopy = model.files.isCopy(file)
        let details = details(isCopy: isCopy)
        VStack(spacing: 6) {
            FileThumbnail(file: file, version: model.now)
                .frame(width: 72, height: 56)
                .opacity(file.isMissing ? 0.35 : 1)
                .overlay {
                    if file.isMissing {
                        Image(systemName: "questionmark.circle.fill")
                            .font(.system(size: 18))
                            .symbolRenderingMode(.hierarchical)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    // Links are the rule. A copy takes space and lives on when the original is gone.
                    if isCopy {
                        Image(systemName: "square.on.square.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .padding(3)
                            .background(.background, in: .circle)
                    }
                }
            Text(file.name)
                .font(.system(size: 11))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .top)
        }
        .padding(6)
        .modifier(SelectionBackground(isSelected: isSelected, isHovered: isHovered, isActive: model.pane == .files))
        .overlay(alignment: .topTrailing) {
            if isHovered {
                IconButton("Remove", symbol: "xmark") { model.removeFiles([file]) }
            }
        }
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .onTapGesture {
            let keys = NSApp.currentEvent?.modifierFlags ?? []
            model.clickFile(file.id, command: keys.contains(.command), shift: keys.contains(.shift))
            if NSEvent.isDoubleClick, keys.isDisjoint(with: [.command, .shift]) { model.open([file]) }
        }
        .onDragOut { model.dragFile(file) }
        .contextMenu { FileMenu(model: model, file: file) }
        .help(details)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(details)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.open([file]) }
        .accessibilityAction(named: "Share") { model.shareFiles([file]) }
        .accessibilityAction(named: "Remove") { model.removeFiles([file]) }
    }

    private func details(isCopy: Bool) -> String {
        var parts = [file.name]
        if file.size > 0 { parts.append(file.formattedSize) }
        parts.append(file.isMissing ? "Missing" : isCopy ? "Copy kept by TrayMe" : "Link to the original")
        return parts.joined(separator: ", ")
    }
}

private struct FileMenu: View {
    let model: PanelModel
    let file: FileItem

    private static let imageTypes: Set<String> = ["png", "jpg", "jpeg", "gif", "bmp", "tif", "tiff", "heic", "webp"]

    var body: some View {
        let targets = model.targets(of: file)
        if targets.count > 1 {
            let present = targets.filter { !$0.isMissing }
            let name = "\(present.count) Files"
            Button("Open \(name)") { model.open(present) }
            Button("Show \(name) in Finder") { model.reveal(present) }
            Button("Copy \(name)") { model.copy(present) }
            Button("Share \(name)…") { model.shareFiles(present) }
            Divider()
            Button("Remove \(targets.count) Files", role: .destructive) { model.removeFiles(targets) }
        } else {
            single
        }
    }

    @ViewBuilder
    private var single: some View {
        if !file.isMissing {
            Button("Open") { model.open([file]) }
            Button("Quick Look") {
                model.selectedFile = file.id
                model.toggleQuickLook()
            }
            Button("Show in Finder") { model.reveal([file]) }
            Button("Copy") { model.copy([file]) }
            Button("Share…") { model.shareFiles([file]) }
            if Self.imageTypes.contains(file.fileType.lowercased()) {
                Button("Copy Image") { model.copyImage(in: file) }
            }
            Divider()
        }
        Button(model.files.isCopy(file) ? "Remove Copy" : "Remove Link", role: .destructive) {
            model.removeFiles([file])
        }
    }
}
