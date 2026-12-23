import ServiceManagement

/// Opening TrayMe at login. The App Store allows this only after the person has said yes.
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns what still has to be done, or what went wrong. Nil means that it worked.
    static func set(_ isOn: Bool) -> String? {
        do {
            if isOn {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return SMAppService.mainApp.status == .requiresApproval
                ? "Allow TrayMe in System Settings, under Login Items." : nil
        } catch {
            return error.localizedDescription
        }
    }
}
