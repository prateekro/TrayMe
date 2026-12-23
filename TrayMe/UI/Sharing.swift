import AppKit

/// The macOS share menu: AirDrop, Messages, Mail and whatever else is switched on in System Settings.
final class Sharing: NSObject, NSSharingServicePickerDelegate, NSSharingServiceDelegate {
    struct Content {
        let items: [Any]
        /// For text: the name of the file that AirDrop sends, because it can't send plain text.
        var fileName: String?
    }

    /// True from opening the menu until the chosen service is done, so its window isn't hidden with the panel.
    private(set) static var isActive = false

    /// Not every service says when it is done.
    static func reset() { isActive = false }

    /// Called when the menu closes, with whether something was chosen.
    var onChoice: (Bool) -> Void = { _ in }
    private var picker: NSSharingServicePicker?
    private var content = Content(items: [])
    private let airDrop = NSSharingService(named: .sendViaAirDrop)
    /// Our own entry in the menu for sending text with AirDrop.
    private var textAirDrop: NSSharingService?

    /// Opens the menu where the pointer is.
    func show(_ content: Content, in view: NSView) {
        guard !content.items.isEmpty, let window = view.window else { return }
        let point = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        let isInside = view.bounds.contains(point)
        let place = isInside ? point : NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        let picker = NSSharingServicePicker(items: content.items)
        picker.delegate = self
        self.content = content
        self.picker = picker
        Self.isActive = true
        picker.show(relativeTo: NSRect(x: place.x - 1, y: place.y - 1, width: 2, height: 2), of: view, preferredEdge: .minY)
    }

    // MARK: AirDrop for text

    func sharingServicePicker(
        _ picker: NSSharingServicePicker, sharingServicesForItems items: [Any],
        proposedSharingServices proposed: [NSSharingService]
    ) -> [NSSharingService] {
        guard content.fileName != nil, let airDrop, !proposed.contains(airDrop) else { return proposed }
        let service = NSSharingService(title: airDrop.title, image: airDrop.image, alternateImage: nil) { [weak self] in
            self?.sendText()
        }
        textAirDrop = service
        return [service] + proposed
    }

    private func sendText() {
        guard let airDrop, let name = content.fileName, let url = Transit.store(text: text, named: name) else {
            return finish()
        }
        Self.isActive = true
        airDrop.delegate = self
        airDrop.perform(withItems: [url])
    }

    private var text: String {
        content.items.map { ($0 as? URL)?.absoluteString ?? "\($0)" }.joined(separator: "\n")
    }

    // MARK: Following what happens

    func sharingServicePicker(_ picker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        self.picker = nil
        if service == nil { Self.isActive = false }
        onChoice(service != nil)
    }

    func sharingServicePicker(
        _ picker: NSSharingServicePicker, delegateFor service: NSSharingService
    ) -> NSSharingServiceDelegate? {
        // Our own entry only starts AirDrop, which reports by itself.
        service === textAirDrop ? nil : self
    }

    func sharingService(_ service: NSSharingService, didShareItems items: [Any]) { finish() }

    func sharingService(_ service: NSSharingService, didFailToShareItems items: [Any], error: Error) { finish() }

    private func finish() {
        Self.isActive = false
        NSApp.stepBack()
    }
}
