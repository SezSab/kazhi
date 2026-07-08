import Foundation
import AppKit
import ApplicationServices

/// Вкарва текст в активното приложение — чрез синтетични клавиатурни
/// събития (unicode typing) или чрез clipboard + ⌘V.
@MainActor
enum TextInserter {

    static var hasAccessibility: Bool {
        AXIsProcessTrusted()
    }

    static func promptForAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        AXIsProcessTrustedWithOptions(opts)
    }

    static func insert(_ text: String, method: AppSettings.InsertMethod, restoreClipboard: Bool) {
        guard !text.isEmpty else { return }
        let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
        DebugLog.log("insert \(text.count) chars via \(method.rawValue), AX=\(AXIsProcessTrusted()), front=\(front)")
        switch method {
        case .type: typeText(text)
        case .paste: pasteText(text, restore: restoreClipboard)
        }
    }

    // MARK: - Unicode typing

    private static func typeText(_ text: String) {
        let source = CGEventSource(stateID: .combinedSessionState)
        let units = Array(text.utf16)
        var i = 0
        // CGEvent носи ограничен unicode payload — режем на парчета по 20 UTF-16 units.
        while i < units.count {
            let chunk = Array(units[i..<min(i + 20, units.count)])
            if let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true) {
                down.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                // Изрично без модификатори — иначе физически държан hotkey
                // (⌘/⌥/⌃) замърсява събитието и апликацията вижда шорткът, не текст
                down.flags = []
                down.post(tap: .cghidEventTap)
            }
            if let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) {
                up.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                up.flags = []
                up.post(tap: .cghidEventTap)
            }
            i += 20
        }
    }

    // MARK: - Paste

    private static func pasteText(_ text: String, restore: Bool) {
        let pb = NSPasteboard.general
        let saved: String? = restore ? pb.string(forType: .string) : nil

        pb.clearContents()
        pb.setString(text, forType: .string)

        let source = CGEventSource(stateID: .combinedSessionState)
        let vKey: CGKeyCode = 9 // kVK_ANSI_V
        if let down = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true) {
            down.flags = .maskCommand
            down.post(tap: .cghidEventTap)
        }
        if let up = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false) {
            up.flags = .maskCommand
            up.post(tap: .cghidEventTap)
        }

        if let saved {
            // Връщаме стария clipboard след като paste-ът е минал
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                pb.clearContents()
                pb.setString(saved, forType: .string)
            }
        }
    }
}
