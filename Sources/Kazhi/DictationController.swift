import Foundation
import AppKit

/// Сърцето на Kazhi — state machine, което върже hotkey → микрофон → Soniox → вкарване на текст.
@MainActor
final class DictationController: ObservableObject {
    static let shared = DictationController()

    enum State: Equatable {
        case idle
        case connecting
        case listening
        case finishing
        case error(String)

        var isActive: Bool {
            switch self {
            case .connecting, .listening, .finishing: return true
            default: return false
            }
        }
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var finalText: String = ""
    @Published private(set) var nonFinalText: String = ""
    @Published private(set) var detectedLanguage: String?
    @Published private(set) var audioLevel: Float = 0
    @Published private(set) var startedAt: Date?

    private var audio: AudioCapture?
    private var client: SonioxClient?
    private var insertedChars = 0
    private var finishTimeout: Task<Void, Never>?

    private let settings = AppSettings.shared

    // MARK: - Public API

    func toggle() {
        if state.isActive { stop() } else { start() }
    }

    func start() {
        guard !state.isActive else { return }

        guard !settings.apiKey.isEmpty else {
            showError(L("err.noKey"))
            NSApp.activate(ignoringOtherApps: true)
            StatusBarController.shared?.openSettings()
            return
        }

        if settings.insertEnabled && !TextInserter.hasAccessibility {
            TextInserter.promptForAccessibility()
            showError(L("err.accessibility"))
            return
        }

        state = .connecting
        finalText = ""
        nonFinalText = ""
        detectedLanguage = nil
        insertedChars = 0
        startedAt = nil

        Task {
            guard await AudioCapture.requestPermission() else {
                self.showError(L("err.mic"))
                return
            }
            self.beginSession()
        }
    }

    func stop() {
        guard state == .listening || state == .connecting else { return }
        state = .finishing
        audio?.stop()
        client?.endStream()

        // Ако Soniox не върне finished до 3 s — приключваме принудително
        finishTimeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.completeSession()
        }
    }

    func cancel() {
        finishTimeout?.cancel()
        audio?.stop()
        client?.close()
        cleanup()
        state = .idle
        OverlayController.shared.hide()
        StatusBarController.shared?.refreshIcon()
        playSound(start: false)
    }

    // MARK: - Session

    private func beginSession() {
        // stop()/cancel() може да е дошъл докато чакахме permission — не възкресяваме сесията
        guard state == .connecting else {
            finishTimeout?.cancel()
            cleanup()
            state = .idle
            OverlayController.shared.hide()
            StatusBarController.shared?.refreshIcon()
            return
        }
        let client = SonioxClient()
        self.client = client

        client.onUpdate = { [weak self] update in
            Task { @MainActor in self?.handle(update) }
        }
        client.onError = { [weak self] message in
            Task { @MainActor in self?.showError(message) }
        }
        client.connect(url: settings.wsURL, config: settings.sonioxConfig())

        let audio = AudioCapture()
        self.audio = audio
        audio.onChunk = { [weak client] data in client?.sendAudio(data) }
        audio.onLevel = { [weak self] level in
            Task { @MainActor in self?.audioLevel = level }
        }

        do {
            try audio.start()
        } catch {
            showError("\(L("err.audio")) \(error.localizedDescription)")
            client.close()
            return
        }

        state = .listening
        startedAt = Date()
        playSound(start: true)
        if settings.showOverlay { OverlayController.shared.show() }
        StatusBarController.shared?.refreshIcon()
    }

    private func handle(_ update: SonioxUpdate) {
        if let lang = update.detectedLanguage { detectedLanguage = lang }

        // Превод: ако е включен, вкарваме само превода; иначе — само оригинала
        let wantTranslation = settings.translationEnabled
        let newFinal = update.newFinalTokens
            .filter { !$0.isControl }
            .filter { wantTranslation ? $0.translationStatus == "translation" : $0.translationStatus != "translation" }
            .map(\.text)
            .joined()

        if !newFinal.isEmpty {
            DebugLog.log("handle: newFinal=\(newFinal.count) chars, state=\(state), timing=\(settings.insertTiming.rawValue), insertEnabled=\(settings.insertEnabled)")
            finalText += newFinal
            // Вкарваме и по време на .finishing — Soniox финализира повечето
            // tokens чак след края на аудио потока.
            if settings.insertEnabled && settings.insertTiming == .live
                && (state == .listening || state == .finishing) {
                TextInserter.insert(newFinal, method: settings.insertMethod,
                                    restoreClipboard: settings.restoreClipboard)
                insertedChars += newFinal.count
            }
        }

        nonFinalText = update.nonFinalTokens
            .filter { !$0.isControl }
            .filter { wantTranslation ? $0.translationStatus == "translation" : $0.translationStatus != "translation" }
            .map(\.text)
            .joined()

        if update.finished {
            finishTimeout?.cancel()
            completeSession()
        }
    }

    private func completeSession() {
        guard state == .finishing || state == .listening else { return }

        let text = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
        DebugLog.log("complete: final=\(finalText.count) chars, inserted=\(insertedChars), timing=\(settings.insertTiming.rawValue)")

        if settings.insertEnabled, !text.isEmpty {
            switch settings.insertTiming {
            case .onStop:
                let out = settings.trailingSpace ? text + " " : text
                TextInserter.insert(out, method: settings.insertMethod,
                                    restoreClipboard: settings.restoreClipboard)
            case .live:
                // Остатък, финализиран след последния live insert (ако има)
                let remainder = String(finalText.dropFirst(insertedChars))
                var out = remainder
                if settings.trailingSpace,
                   insertedChars > 0 || !remainder.trimmingCharacters(in: .whitespaces).isEmpty {
                    out += " "
                }
                if !out.isEmpty {
                    TextInserter.insert(out, method: settings.insertMethod,
                                        restoreClipboard: settings.restoreClipboard)
                }
            }
        }

        if settings.copyToClipboardOnStop, !text.isEmpty {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }

        if !text.isEmpty {
            HistoryStore.shared.add(text: text, language: detectedLanguage,
                                    duration: startedAt.map { Date().timeIntervalSince($0) } ?? 0)
        }

        client?.close()
        cleanup()
        state = .idle
        playSound(start: false)
        OverlayController.shared.hideSoon()
        StatusBarController.shared?.refreshIcon()
    }

    private func cleanup() {
        audio = nil
        client = nil
        audioLevel = 0
        finishTimeout = nil
    }

    private func showError(_ message: String) {
        audio?.stop()
        client?.close()
        cleanup()
        state = .error(message)
        StatusBarController.shared?.refreshIcon()
        if settings.showOverlay { OverlayController.shared.show() }
        Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if case .error = self.state {
                self.state = .idle
                OverlayController.shared.hide()
                StatusBarController.shared?.refreshIcon()
            }
        }
    }

    private func playSound(start: Bool) {
        guard settings.playSounds else { return }
        NSSound(named: start ? "Pop" : "Bottle")?.play()
    }
}
