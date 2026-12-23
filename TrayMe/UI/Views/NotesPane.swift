import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct NotesPane: View {
    @Bindable var model: PanelModel
    let focus: FocusState<PanelField?>.Binding
    let showsSettings: Bool

    private static let listWidth = 168.0
    /// Below this width the list and the note take turns.
    private static let minimumForBoth = 400.0

    var body: some View {
        GeometryReader { proxy in
            let hasRoom = Double(proxy.size.width) >= Self.minimumForBoth
            HStack(spacing: 0) {
                if model.settings.showsNoteList {
                    NoteList(model: model, focus: focus, showsSettings: showsSettings && !hasRoom) {
                        if !hasRoom { model.settings.showsNoteList = false }
                    }
                    .frame(width: hasRoom ? Self.listWidth : proxy.size.width)
                    if hasRoom { Divider().opacity(0.6) }
                }
                if hasRoom || !model.settings.showsNoteList {
                    NoteEditor(model: model, focus: focus, showsSettings: showsSettings)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

private struct NoteList: View {
    let model: PanelModel
    let focus: FocusState<PanelField?>.Binding
    let showsSettings: Bool
    let didSelect: () -> Void

    var body: some View {
        @Bindable var notes = model.notes
        let visible = notes.visibleNotes
        VStack(spacing: 0) {
            PaneHeader(prompt: "Search notes", search: $notes.searchText, field: .notesSearch, focus: focus) {
                if showsSettings { SettingsButton(model: model) }
            }
            if visible.isEmpty {
                EmptyHint(symbol: "magnifyingglass", title: "No matches")
            } else {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(visible) { note in
                            NoteRow(model: model, note: note, isSelected: note.id == notes.selectedID) {
                                notes.select(note.id)
                                model.activate(.notes)
                                didSelect()
                            }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 8)
                }
            }
        }
    }
}

private struct NoteRow: View {
    let model: PanelModel
    let note: Note
    let isSelected: Bool
    let select: () -> Void
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(note.displayTitle)
                    .font(.system(size: 13))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if note.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.tint)
                }
            }
            HStack(spacing: 6) {
                Text(RelativeTime.text(for: note.modifiedDate, now: max(model.now, note.modifiedDate)))
                    .foregroundStyle(.tertiary)
                    .fixedSize()
                Text(note.preview)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .font(.system(size: 11))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(SelectionBackground(isSelected: isSelected, isHovered: isHovered, isActive: model.pane == .notes))
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .onTapGesture(perform: select)
        .contextMenu { NoteActions(model: model, note: note) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, select)
    }
}

private struct NoteActions: View {
    let model: PanelModel
    let note: Note

    var body: some View {
        Button(note.isPinned ? "Unpin" : "Pin") { model.notes.togglePin(note.id) }
        Button("Duplicate") { model.notes.duplicate(note.id) }
        Button("Copy") {
            model.clipboard.copyText(note.markdown)
            model.notify("Copied")
        }
        .disabled(note.isEmpty)
        Button("Share…") { model.shareNote(note) }
            .disabled(note.isEmpty)
        Button("Export…") { NoteExport.run(note, model: model) }
            .disabled(note.isEmpty)
        Divider()
        Button("Delete", role: .destructive) { model.deleteNote(note.id) }
    }
}

private struct NoteEditor: View {
    @Bindable var model: PanelModel
    let focus: FocusState<PanelField?>.Binding
    let showsSettings: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            toolbar
            if let problem = model.notes.problem {
                ProblemNotice(problem: problem) { model.notes.dismissProblem() }
            }
            if let note = model.notes.selected {
                editor(note)
                    .id(note.id)
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 4) {
            IconButton(model.settings.showsNoteList ? "Hide List" : "Show List", symbol: "sidebar.left") {
                model.settings.showsNoteList.toggle()
            }
            Spacer()
            IconButton("New Note", symbol: "square.and.pencil") { model.createNote() }
            IconButton("Share", symbol: "square.and.arrow.up") {
                if let note = model.notes.selected { model.shareNote(note) }
            }
            .disabled(model.notes.selected?.isEmpty != false)
            IconButton(model.isShowingMarkdown ? "Edit" : "Preview Markdown",
                       symbol: model.isShowingMarkdown ? "eye.fill" : "eye", isOn: model.isShowingMarkdown) {
                model.isShowingMarkdown.toggle()
                model.focus(model.isShowingMarkdown ? nil : .noteBody)
            }
            Menu {
                if let note = model.notes.selected {
                    NoteActions(model: model, note: note)
                    Divider()
                }
                Picker("Sort By", selection: Binding(
                    get: { model.notes.sort },
                    set: { model.notes.sort = $0; model.settings.noteSort = $0 }
                )) {
                    ForEach(NoteSort.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: 24, height: 24)
            .help("Note Options")
            .accessibilityLabel("Note Options")
            if showsSettings { SettingsButton(model: model) }
        }
        .padding(10)
    }

    @ViewBuilder
    private func editor(_ note: Note) -> some View {
        TextField("Title", text: Binding(
            get: { note.title },
            set: { model.notes.edit(note.id, title: $0) }
        ))
        .textFieldStyle(.plain)
        .font(.system(size: 17, weight: .semibold))
        .focused(focus, equals: .noteTitle)
        .onSubmit { model.focus(.noteBody) }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)

        if model.isShowingMarkdown {
            MarkdownView(source: note.content)
        } else {
            TextEditor(text: Binding(
                get: { note.content },
                set: { model.notes.edit(note.id, content: $0) }
            ))
            .font(.system(size: 13))
            .lineSpacing(2)
            .scrollContentBackground(.hidden)
            .focused(focus, equals: .noteBody)
            .padding(.horizontal, 9)
            .accessibilityLabel("Note text")
        }
        NoteFooter(note: note, now: model.now)
    }
}

private struct NoteFooter: View {
    let note: Note
    let now: Date
    @State private var size = TextSize()

    var body: some View {
        HStack {
            Text(size.words == 1 ? "1 word" : "\(size.words) words")
                .help("Characters: \(size.characters.formatted())\nLines: \(size.lines.formatted())")
            Spacer()
            Text("Edited \(RelativeTime.text(for: note.modifiedDate, now: max(now, note.modifiedDate)).lowercased())")
                .help("""
                    Edited \(note.modifiedDate.formatted(date: .abbreviated, time: .shortened))
                    Created \(note.createdDate.formatted(date: .abbreviated, time: .shortened))
                    """)
        }
        .font(.system(size: 11))
        .foregroundStyle(.tertiary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .task(id: note.content) {
            // Waits for a pause in typing, then counts in the background.
            try? await Task.sleep(for: .milliseconds(200))
            if Task.isCancelled { return }
            let measured = await TextSize.measure(note.content)
            if !Task.isCancelled { size = measured }
        }
    }
}

nonisolated struct TextSize: Equatable, Sendable {
    var words = 0
    var characters = 0
    var lines = 0

    @concurrent
    static func measure(_ text: String) async -> TextSize {
        var size = TextSize()
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in
            size.words += 1
        }
        size.characters = text.count
        size.lines = text.isEmpty ? 0 : text.reduce(1) { $1.isNewline ? $0 + 1 : $0 }
        return size
    }
}

enum NoteExport {
    static func run(_ note: Note, model: PanelModel) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = note.fileName
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.canCreateDirectories = true
        panel.level = .modalPanel
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(note.markdown.utf8).write(to: url, options: .atomic)
            model.notify("Exported to “\(url.lastPathComponent)”")
        } catch {
            model.notify("The note couldn't be exported. \(error.localizedDescription)")
        }
    }
}
