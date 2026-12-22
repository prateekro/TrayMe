import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Three columns when there is room, one pane with tabs when there isn't.
struct PanelView: View {
    let model: PanelModel
    @FocusState private var focus: PanelField?
    @State private var isDropTarget = false

    private static let minimumColumn = 300.0
    private static let shape = UnevenRoundedRectangle(
        bottomLeadingRadius: 14, bottomTrailingRadius: 14, style: .continuous
    )

    var body: some View {
        let panes = model.settings.panes
        GeometryReader { proxy in
            if Double(proxy.size.width) >= Self.minimumColumn * Double(panes.count) {
                ColumnsView(panes: panes, settings: model.settings, minimum: Self.minimumColumn * 0.8) { pane in
                    view(for: pane, showsSettings: pane == panes.last)
                }
            } else {
                VStack(spacing: 0) {
                    if panes.count > 1 { PaneTabs(model: model, panes: panes) }
                    view(for: panes.contains(model.pane) ? model.pane : .clipboard, showsSettings: panes.count == 1)
                }
            }
        }
        .background {
            // The tint keeps text readable whatever is behind the panel.
            PanelBackground().overlay(Color(nsColor: .windowBackgroundColor).opacity(0.7))
        }
        .overlay { Self.shape.strokeBorder(.primary.opacity(0.1), lineWidth: 0.5) }
        .overlay(alignment: .bottom) { ToastView(model: model) }
        .clipShape(Self.shape)
        .onDrop(of: model.settings.filesEnabled ? [UTType.fileURL] : [], isTargeted: $isDropTarget) { providers in
            FileDrop.load(providers) { model.addFiles($0) }
            return true
        }
        .onChange(of: model.focusRequest) { _, request in
            // The field may only appear in this update, so wait for it.
            Task { focus = request.field }
        }
        .onChange(of: focus) { _, field in
            model.field = field
            if let field { model.pane = field.pane }
        }
    }

    @ViewBuilder
    private func view(for pane: Pane, showsSettings: Bool) -> some View {
        switch pane {
        case .clipboard: ClipboardPane(model: model, focus: $focus, showsSettings: showsSettings)
        case .files: FilesPane(model: model, focus: $focus, showsSettings: showsSettings, isDropTarget: isDropTarget)
        case .notes: NotesPane(model: model, focus: $focus, showsSettings: showsSettings)
        }
    }
}

private struct PaneTabs: View {
    let model: PanelModel
    let panes: [Pane]

    var body: some View {
        HStack {
            Picker("Pane", selection: Binding(get: { model.pane }, set: { model.show($0) })) {
                ForEach(panes) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            SettingsButton(model: model)
        }
        .padding([.horizontal, .top], 10)
    }
}

struct SettingsButton: View {
    let model: PanelModel

    var body: some View {
        IconButton("Settings", symbol: "gearshape") { model.showSettings() }
    }
}

// MARK: - Columns

/// Columns with dividers you can drag. Double-click a divider to make them equal.
private struct ColumnsView<Content: View>: View {
    let panes: [Pane]
    let settings: AppSettings
    let minimum: Double
    @ViewBuilder let content: (Pane) -> Content
    @State private var dragged: [Double]?

    var body: some View {
        GeometryReader { proxy in
            let widths = dragged ?? ColumnLayout.widths(
                total: proxy.size.width, shares: panes.map(share), minimum: minimum
            )
            HStack(spacing: 0) {
                ForEach(Array(panes.enumerated()), id: \.element) { index, pane in
                    content(pane)
                        .frame(width: CGFloat(widths[min(index, widths.count - 1)]))
                        .overlay(alignment: .trailing) {
                            if index < panes.count - 1 { divider(after: index, total: proxy.size.width) }
                        }
                }
            }
        }
        .onChange(of: panes) { dragged = nil }
    }

    private func share(of pane: Pane) -> Double {
        settings.columnShares[Pane.allCases.firstIndex(of: pane) ?? 0]
    }

    private func save(_ widths: [Double]) {
        var shares = settings.columnShares
        for (pane, width) in zip(panes, widths) {
            shares[Pane.allCases.firstIndex(of: pane) ?? 0] = width
        }
        settings.columnShares = shares
        dragged = nil
    }

    private func divider(after index: Int, total: Double) -> some View {
        Rectangle()
            .fill(.primary.opacity(0.08))
            .frame(width: 1)
            .overlay {
                Color.clear
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .pointerStyle(.columnResize)
                    .onTapGesture(count: 2) { save(panes.map { _ in total / Double(panes.count) }) }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { drag in
                                let start = ColumnLayout.widths(
                                    total: total, shares: panes.map(share), minimum: minimum
                                )
                                dragged = ColumnLayout.moving(
                                    divider: index, by: drag.translation.width, in: start, minimum: minimum
                                )
                            }
                            .onEnded { _ in if let dragged { save(dragged) } }
                    )
            }
            .accessibilityHidden(true)
    }
}

nonisolated enum ColumnLayout {
    static func widths(total: Double, shares: [Double], minimum: Double) -> [Double] {
        let sum = shares.reduce(0, +)
        guard sum > 0, !shares.isEmpty else { return [] }
        guard minimum * Double(shares.count) < total else {
            return shares.map { _ in total / Double(shares.count) }
        }
        // Everyone gets the minimum, and the rest is divided by share.
        let wanted = shares.map { $0 / sum * total }
        let missing = wanted.reduce(0) { $0 + max(0, minimum - $1) }
        let spare = wanted.reduce(0) { $0 + max(0, $1 - minimum) }
        return wanted.map { width in
            width <= minimum ? minimum : width - (width - minimum) / spare * missing
        }
    }

    static func moving(divider: Int, by distance: Double, in widths: [Double], minimum: Double) -> [Double] {
        guard widths.indices.contains(divider), widths.indices.contains(divider + 1) else { return widths }
        var result = widths
        let both = widths[divider] + widths[divider + 1]
        let left = min(max(widths[divider] + distance, minimum), both - minimum)
        result[divider] = left
        result[divider + 1] = both - left
        return result
    }
}

// MARK: - Dropping files

nonisolated enum FileDrop {
    /// Loads all dropped files at the same time and reports them once, in their original order.
    static func load(_ providers: [NSItemProvider], completion: @escaping @MainActor @Sendable ([URL]) -> Void) {
        let slots = Slots(count: providers.count)
        let group = DispatchGroup()
        for (index, provider) in providers.enumerated() {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url = (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) } ?? item as? URL
                slots.set(url, at: index)
                group.leave()
            }
        }
        group.notify(queue: .main) {
            MainActor.assumeIsolated { completion(slots.urls) }
        }
    }

    private nonisolated final class Slots: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [URL?]

        init(count: Int) { values = Array(repeating: nil, count: count) }

        func set(_ url: URL?, at index: Int) { lock.withLock { values[index] = url } }
        var urls: [URL] { lock.withLock { values.compactMap { $0 } } }
    }
}

// MARK: - Background

private struct PanelBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
