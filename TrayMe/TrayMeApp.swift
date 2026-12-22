//
//  TrayMeApp.swift
//  TrayMe - Unclutter Clone
//
//  A productivity app with clipboard manager, files hub, and quick notes
//

import SwiftUI
import AppKit
import Combine
import Carbon.HIToolbox

@main
struct TrayMeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        // Hidden main window - we'll use a custom panel
        Settings {
            SettingsView()
                .environmentObject(appDelegate.appSettings)
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var mainPanel: MainPanel?
    var mouseTracker: MouseTracker?
    var dragDetector: DragDetectorWindow?
    var statusBarItem: NSStatusItem?
    
    // Carbon hotkey reference
    private var hotkeyRef: EventHotKeyRef?
    private var hotkeyEventHandlerRef: EventHandlerRef?
    
    // Shared managers
    let clipboardManager = ClipboardManager()
    let filesManager = FilesManager()
    let notesManager = NotesManager()
    let appSettings = AppSettings()
    
    // Combine cancellables for settings observation
    private var settingsCancellables = Set<AnyCancellable>()
    
    // Unique hotkey ID
    private static let hotkeyID = EventHotKeyID(signature: OSType(0x544D4559), id: 1) // "TMEY"
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        let appStartTime = CFAbsoluteTimeGetCurrent()
        print("🚀 TrayMe starting...")
        
        // Hide dock icon for menu bar app behavior
        NSApp.setActivationPolicy(.accessory)
        
        // Sync settings to managers
        syncSettingsToManagers()
        observeSettingsChanges()
        
        // Create status bar item
        let statusBarTime = CFAbsoluteTimeGetCurrent()
        setupStatusBar()
        print("✅ Status bar created (\(String(format: "%.3f", CFAbsoluteTimeGetCurrent() - statusBarTime))s)")
        
        // Create main panel with shared managers
        let panelStartTime = CFAbsoluteTimeGetCurrent()
        mainPanel = MainPanel(
            clipboardManager: clipboardManager,
            filesManager: filesManager,
            notesManager: notesManager,
            appSettings: appSettings
        )
        print("✅ Main panel created (\(String(format: "%.3f", CFAbsoluteTimeGetCurrent() - panelStartTime))s)")
        
        // Setup global hotkey using Carbon API (reliable, always works)
        registerCarbonHotkey()
        
        // Request necessary permissions
        requestAccessibilityPermissions()
        
        // Setup mouse tracking for top-screen activation
        mouseTracker = MouseTracker { [weak self] in
            self?.mainPanel?.show()
        }
        
        // Setup drag detector window
        dragDetector = DragDetectorWindow(
            dragStartCallback: { [weak self] in
                self?.mainPanel?.setDragging(true)
            },
            dragEndCallback: { [weak self] in
                self?.mainPanel?.setDragging(false)
            },
            dragActivateCallback: { [weak self] in
                self?.mainPanel?.showWithFilesTab()
            }
        )
        
        print("✅ TrayMe ready! (Total: \(String(format: "%.3f", CFAbsoluteTimeGetCurrent() - appStartTime))s)")
    }
    
    /// Apply current AppSettings values to ClipboardManager and FilesManager
    private func syncSettingsToManagers() {
        clipboardManager.maxHistorySize = appSettings.clipboardMaxHistory
        clipboardManager.ignorePasswordManagers = appSettings.ignorePasswordManagers
        clipboardManager.isEnabled = appSettings.clipboardEnabled
        
        filesManager.maxFiles = appSettings.filesMaxStorage
    }
    
    /// Observe changes on AppSettings and push them to the managers in real time
    private func observeSettingsChanges() {
        appSettings.$clipboardMaxHistory
            .removeDuplicates()
            .sink { [weak self] newValue in
                self?.clipboardManager.maxHistorySize = newValue
            }
            .store(in: &settingsCancellables)
        
        appSettings.$ignorePasswordManagers
            .removeDuplicates()
            .sink { [weak self] newValue in
                self?.clipboardManager.ignorePasswordManagers = newValue
            }
            .store(in: &settingsCancellables)
        
        appSettings.$clipboardEnabled
            .removeDuplicates()
            .sink { [weak self] newValue in
                self?.clipboardManager.isEnabled = newValue
            }
            .store(in: &settingsCancellables)
        
        appSettings.$filesMaxStorage
            .removeDuplicates()
            .sink { [weak self] newValue in
                self?.filesManager.maxFiles = newValue
            }
            .store(in: &settingsCancellables)
        
        // Re-register hotkey when settings change
        appSettings.$hotkeyKeyCode
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.registerCarbonHotkey()
            }
            .store(in: &settingsCancellables)
        
        appSettings.$hotkeyModifierFlags
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.registerCarbonHotkey()
            }
            .store(in: &settingsCancellables)
        
        appSettings.$enableHotkeyActivation
            .removeDuplicates()
            .sink { [weak self] enabled in
                if enabled {
                    self?.registerCarbonHotkey()
                } else {
                    self?.unregisterCarbonHotkey()
                }
            }
            .store(in: &settingsCancellables)
    }
    
    func setupStatusBar() {
        statusBarItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        
        if let button = statusBarItem?.button {
            button.image = NSImage(systemSymbolName: "tray.2.fill", accessibilityDescription: "TrayMe")
            button.action = #selector(togglePanel)
            button.target = self
        }
    }
    
    @objc func togglePanel() {
        print("🔄 Toggle panel called")
        mainPanel?.toggle()
    }
    
    // MARK: - Carbon Hotkey (Reliable System-Wide)
    
    private func registerCarbonHotkey() {
        // Always unregister first
        unregisterCarbonHotkey()
        
        guard appSettings.enableHotkeyActivation else {
            print("⌨️ Hotkey disabled in settings")
            return
        }
        
        let keyCode = appSettings.hotkeyKeyCode
        let carbonMods = appSettings.hotkeyModifierFlags
        
        // Convert Carbon modifier flags to the format RegisterEventHotKey expects
        var modifiers: UInt32 = 0
        if carbonMods & UInt32(cmdKey) != 0 { modifiers |= UInt32(cmdKey) }
        if carbonMods & UInt32(shiftKey) != 0 { modifiers |= UInt32(shiftKey) }
        if carbonMods & UInt32(optionKey) != 0 { modifiers |= UInt32(optionKey) }
        if carbonMods & UInt32(controlKey) != 0 { modifiers |= UInt32(controlKey) }
        
        // Install event handler if not already installed
        if hotkeyEventHandlerRef == nil {
            var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            
            let appDelegateSelf = Unmanaged.passUnretained(self).toOpaque()
            
            let status = InstallEventHandler(
                GetApplicationEventTarget(),
                { (nextHandler, theEvent, userData) -> OSStatus in
                    guard let userData = userData else { return OSStatus(eventNotHandledErr) }
                    let appDelegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
                    
                    var hotkeyID = EventHotKeyID()
                    let err = GetEventParameter(
                        theEvent,
                        EventParamName(kEventParamDirectObject),
                        EventParamType(typeEventHotKeyID),
                        nil,
                        MemoryLayout<EventHotKeyID>.size,
                        nil,
                        &hotkeyID
                    )
                    
                    if err == noErr && hotkeyID.id == AppDelegate.hotkeyID.id {
                        print("🔥 Carbon hotkey triggered!")
                        DispatchQueue.main.async {
                            appDelegate.togglePanel()
                        }
                        return noErr
                    }
                    
                    return OSStatus(eventNotHandledErr)
                },
                1,
                &eventType,
                appDelegateSelf,
                &hotkeyEventHandlerRef
            )
            
            if status != noErr {
                print("❌ Failed to install hotkey event handler: \(status)")
                return
            }
        }
        
        // Register the hotkey
        let hotKeyID = AppDelegate.hotkeyID
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotkeyRef
        )
        
        if status == noErr {
            print("✅ Carbon hotkey registered: \(appSettings.hotkeyDisplayString) (keyCode=\(keyCode), mods=\(modifiers))")
        } else {
            print("❌ Failed to register hotkey: \(status)")
        }
    }
    
    private func unregisterCarbonHotkey() {
        if let ref = hotkeyRef {
            UnregisterEventHotKey(ref)
            hotkeyRef = nil
            print("⌨️ Carbon hotkey unregistered")
        }
    }
    
    func requestAccessibilityPermissions() {
        let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false]
        let accessEnabled = AXIsProcessTrustedWithOptions(options)
        
        if accessEnabled {
            print("✅ Accessibility permissions granted!")
        } else {
            print("ℹ️  Accessibility permissions not granted (optional)")
            print("   • Mouse scroll activation requires accessibility")
            print("   • Hotkey works without it (using Carbon API)")
            print("")
            print("   To enable mouse activation:")
            print("   Go to: System Settings > Privacy & Security > Accessibility")
            print("   Enable 'TrayMe' and restart the app")
        }
    }
    
    deinit {
        unregisterCarbonHotkey()
        if let ref = hotkeyEventHandlerRef {
            RemoveEventHandler(ref)
        }
    }
}
