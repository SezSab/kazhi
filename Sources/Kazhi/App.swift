import AppKit
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    /// Default: ⌥Space — работи отвсякъде.
    static let dictation = Self("dictation", default: .init(.space, modifiers: [.option]))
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
