import AppKit
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    /// Default: ⌥Space — works everywhere.
    static let dictation = Self("dictation", default: .init(.space, modifiers: [.option]))
    /// Default: ⌃⌥Space — live captions from system audio.
    static let captions = Self("captions", default: .init(.space, modifiers: [.control, .option]))
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBar: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusBar = StatusBarController()

        let settings = AppSettings.shared
        let controller = DictationController.shared

        KeyboardShortcuts.onKeyDown(for: .dictation) {
            switch settings.hotkeyMode {
            case .toggle: controller.toggle()
            case .hold: controller.start()
            }
        }
        KeyboardShortcuts.onKeyUp(for: .dictation) {
            if settings.hotkeyMode == .hold { controller.stop() }
        }
        KeyboardShortcuts.onKeyDown(for: .captions) {
            CaptionController.shared.toggle()
        }

        // Първо стартиране — отвори настройките, ако няма ключ
        if settings.apiKey.isEmpty {
            statusBar?.openSettings()
        }

        // Дебъг hook: тества insert пътя отвън
        //   swift -e 'import Foundation; DistributedNotificationCenter.default().postNotificationName(.init("bg.nux.kazhi.typetest"), object: nil, deliverImmediately: true)'
        DistributedNotificationCenter.default().addObserver(
            forName: .init("bg.nux.kazhi.typetest"), object: nil, queue: .main
        ) { _ in
            Task { @MainActor in
                DebugLog.log("typetest triggered")
                TextInserter.insert("kazhi-test-123 ", method: AppSettings.shared.insertMethod,
                                    restoreClipboard: AppSettings.shared.restoreClipboard)
            }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: .init("bg.nux.kazhi.toggle"), object: nil, queue: .main
        ) { _ in
            Task { @MainActor in
                DebugLog.log("toggle triggered externally")
                DictationController.shared.toggle()
            }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: .init("bg.nux.kazhi.captions"), object: nil, queue: .main
        ) { _ in
            Task { @MainActor in
                DebugLog.log("captions toggle triggered externally")
                CaptionController.shared.toggle()
            }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: .init("bg.nux.kazhi.settings"), object: nil, queue: .main
        ) { note in
            let tab = note.object as? String
            Task { @MainActor in
                if let tab { SettingsNav.shared.tab = tab }
                StatusBarController.shared?.openSettings()
            }
        }
    }
}

@main
struct KazhiApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
