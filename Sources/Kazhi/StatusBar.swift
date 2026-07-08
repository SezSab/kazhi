import AppKit
import SwiftUI
import KeyboardShortcuts

/// Menu bar икона + меню + settings прозорец.
@MainActor
final class StatusBarController: NSObject, NSWindowDelegate, NSMenuDelegate {
    static var shared: StatusBarController?

    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?

    override init() {
        super.init()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = icon(recording: false)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        StatusBarController.shared = self
    }

    // Rebuilds every time it opens — picks up UI language and hotkey changes
    nonisolated func menuNeedsUpdate(_ menu: NSMenu) {
        MainActor.assumeIsolated {
            menu.removeAllItems()
            fillMenu(menu)
        }
    }

    func refreshIcon() {
        let active = DictationController.shared.state.isActive
            || CaptionController.shared.state.isActive
        statusItem.button?.image = icon(recording: active)
    }

    private func icon(recording: Bool) -> NSImage? {
        let name = recording ? "mic.fill" : "mic"
        let img = NSImage(systemSymbolName: name, accessibilityDescription: "Kazhi")
        img?.isTemplate = !recording
        if recording {
            return img?.withSymbolConfiguration(.init(paletteColors: [.systemRed]))
        }
        return img
    }

    private func fillMenu(_ menu: NSMenu) {
        var toggleTitle = L("menu.toggle")
        if let shortcut = KeyboardShortcuts.getShortcut(for: .dictation) {
            toggleTitle += " (\(shortcut))"
        }
        let toggleItem = NSMenuItem(title: toggleTitle,
                                    action: #selector(toggleDictation), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        var captionsTitle = L("menu.captions")
        if let shortcut = KeyboardShortcuts.getShortcut(for: .captions) {
            captionsTitle += " (\(shortcut))"
        }
        let captionsItem = NSMenuItem(title: captionsTitle,
                                      action: #selector(toggleCaptions), keyEquivalent: "")
        captionsItem.target = self
        captionsItem.state = CaptionController.shared.state.isActive ? .on : .off
        menu.addItem(captionsItem)
        menu.addItem(NSMenuItem.separator())

        let settingsItem = NSMenuItem(title: L("menu.settings"),
                                      action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: L("menu.quit"),
                                action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc private func toggleDictation() {
        DictationController.shared.toggle()
    }

    @objc private func toggleCaptions() {
        CaptionController.shared.toggle()
    }

    @objc private func openSettingsAction() {
        openSettings()
    }

    func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 560, height: 480),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered, defer: false
            )
            window.title = L("settings.title")
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsRootView()
                .environmentObject(AppSettings.shared))
            window.center()
            window.delegate = self
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
