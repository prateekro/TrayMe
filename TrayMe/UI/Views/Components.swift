import AppKit
import SwiftUI

/// The small set of parts that every pane is built from.

struct IconButton: View {
    let label: String
    let symbol: String
    var isOn = false
    let action: () -> Void
    @State private var isHovered = false

    init(_ label: String, symbol: String, isOn: Bool = false, action: @escaping () -> Void) {
        self.label = label
        self.symbol = symbol
        self.isOn = isOn
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 24, height: 24)
                .background(.primary.opacity(isHovered ? 0.08 : 0), in: .rect(cornerRadius: 6))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The top row of a pane: a search field, then its buttons.
struct PaneHeader<Actions: View>: View {
    let prompt: String
    @Binding var search: String
    let field: PanelField
    let focus: FocusState<PanelField?>.Binding
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 4) {
            SearchField(prompt: prompt, text: $search, field: field, focus: focus)
                .padding(.trailing, 4)
            actions
        }
        .padding(10)
    }
}

struct SearchField: View {
    let prompt: String
    @Binding var text: String
    let field: PanelField
    let focus: FocusState<PanelField?>.Binding

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused(focus, equals: field)
            if !text.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 7))
    }
}

/// What a pane says when it has nothing to list.
struct EmptyHint: View {
    let symbol: String
    let title: String
    var detail = ""
    var actionTitle: String?
    var action: () -> Void = {}

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.tertiary)
                .padding(.bottom, 4)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 13, weight: .medium))
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if let actionTitle {
                Button(actionTitle, action: action)
                    .controlSize(.small)
                    .padding(.top, 6)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One line above a list, for something the person should know.
struct Notice: View {
    let symbol: String
    let message: String
    var actionTitle: String?
    var action: () -> Void = {}
    var dismiss: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let actionTitle {
                Button(actionTitle, action: action)
                    .controlSize(.small)
            }
            if let dismiss {
                IconButton("Dismiss", symbol: "xmark", action: dismiss)
            }
        }
        .font(.system(size: 12))
        .padding(8)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 8))
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }
}

struct ProblemNotice: View {
    let problem: StorageProblem
    let dismiss: () -> Void

    var body: some View {
        Notice(
            symbol: "exclamationmark.triangle", message: problem.message,
            actionTitle: problem.file == nil ? nil : "Show File",
            action: { if let file = problem.file { NSWorkspace.shared.activateFileViewerSelecting([file]) } },
            dismiss: dismiss
        )
    }
}

/// A short message at the bottom of the panel, with Undo when there is something to undo.
struct ToastView: View {
    let model: PanelModel

    var body: some View {
        ZStack {
            if let toast = model.toast {
                HStack(spacing: 10) {
                    Text(toast.message)
                        .lineLimit(2)
                    if toast.undo != nil {
                        Button("Undo") { model.undoLast() }
                            .buttonStyle(.plain)
                            .fontWeight(.semibold)
                            .foregroundStyle(.tint)
                    }
                }
                .font(.system(size: 12))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background {
                    Capsule().fill(Color(nsColor: .windowBackgroundColor))
                        .overlay(Capsule().fill(.primary.opacity(0.08)))
                }
                .overlay { Capsule().strokeBorder(.primary.opacity(0.12), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                .padding(12)
                .transition(.opacity)
                .id(toast.id)
                .onAppear { AccessibilityNotification.Announcement(toast.message).post() }
            }
        }
        .animation(.easeOut(duration: 0.15), value: model.toast?.id)
    }
}

/// The highlight behind a row or card.
struct SelectionBackground: ViewModifier {
    let isSelected: Bool
    let isHovered: Bool
    /// False when another pane has the keyboard.
    var isActive = true

    func body(content: Content) -> some View {
        content
            .background(fill, in: .rect(cornerRadius: 7))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var fill: Color {
        if isSelected { return isActive ? .accentColor.opacity(0.18) : .primary.opacity(0.08) }
        return .primary.opacity(isHovered ? 0.05 : 0)
    }
}

enum RelativeTime {
    private static let formatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    static func text(for date: Date, now: Date) -> String {
        now.timeIntervalSince(date) < 60 ? "Now" : formatter.localizedString(for: date, relativeTo: now)
    }
}

extension NSEvent {
    /// True while the second click of a double-click is handled.
    static var isDoubleClick: Bool {
        guard let event = NSApp.currentEvent, event.type == .leftMouseUp || event.type == .leftMouseDown else {
            return false
        }
        return event.clickCount == 2
    }
}
