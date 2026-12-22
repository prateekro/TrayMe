import AppKit
import Quartz

/// Shows one file in the system preview window. Keys work the same whether that
/// window or the TrayMe panel has the keyboard.
final class QuickLook: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    var onKey: (KeyPress) -> Bool = { _ in false }
    var onClose: () -> Void = {}
    private var url: URL?

    var isVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible && url != nil
    }

    func show(_ url: URL) {
        guard let panel = QLPreviewPanel.shared() else { return }
        self.url = url
        if !panel.isVisible {
            panel.level = .popUpMenu
            panel.orderFront(nil)
        }
        panel.updateController()
        if panel.currentController == nil { takeControl(of: panel) }
        panel.reloadData()
    }

    func close() {
        guard isVisible else { return }
        QLPreviewPanel.shared().orderOut(nil)
        url = nil
        onClose()
    }

    func takeControl(of panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
    }

    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        event.type == .keyDown && onKey(KeyPress(event))
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        url == nil ? 0 : 1
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        url.map { $0 as NSURL }
    }
}
