import Foundation
import AppKit

/// Live captions from system audio: capture what the Mac plays, transcribe
/// (and optionally translate) in real time, render as cinema-style subtitles.
@MainActor
final class CaptionController: ObservableObject {
    static let shared = CaptionController()

    enum State: Equatable {
        case idle
        case starting
        case running
        case error(String)

        var isActive: Bool {
            switch self {
            case .starting, .running: return true
            default: return false
            }
        }
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var originalText: String = ""
    @Published private(set) var originalPartial: String = ""
    @Published private(set) var translatedText: String = ""
    @Published private(set) var translatedPartial: String = ""
    @Published private(set) var sourceLanguage: String?
    @Published private(set) var audioLevel: Float = 0

    private var capture: SystemAudioCapture?
    private var client: SonioxClient?
    private let settings = AppSettings.shared

    /// Rolling window so captions read like live subtitles, not an endless page.
    private let maxChars = 190

    func toggle() {
        if state.isActive { stop() } else { start() }
    }

    func start() {
        guard !state.isActive else { return }
        guard !settings.apiKey.isEmpty else {
            fail(L("err.noKey"))
            return
        }
        guard SystemAudioCapture.hasPermission else {
            SystemAudioCapture.requestPermission()
            fail(L("err.screenrec"))
            return
        }

        state = .starting
        originalText = ""; originalPartial = ""
        translatedText = ""; translatedPartial = ""
        sourceLanguage = nil

        let client = SonioxClient()
        self.client = client
        client.onUpdate = { [weak self] update in
            Task { @MainActor in self?.handle(update) }
        }
        client.onError = { [weak self] message in
            Task { @MainActor in self?.fail(message) }
        }
        client.connect(url: settings.wsURL, config: settings.sonioxCaptionConfig())

        let capture = SystemAudioCapture()
        self.capture = capture
        capture.onChunk = { [weak client] data in client?.sendAudio(data) }
        capture.onLevel = { [weak self] level in
            Task { @MainActor in self?.audioLevel = level }
        }
        capture.onStop = { [weak self] message in
            Task { @MainActor in
                if let message, self?.state.isActive == true { self?.fail(message) }
            }
        }

        Task {
            do {
                try await capture.start()
                guard self.state == .starting else { return }
                self.state = .running
                DebugLog.log("captions: running (translate=\(self.settings.captionTranslate) → \(self.settings.captionTargetLang))")
                CaptionPanelController.shared.show()
                StatusBarController.shared?.refreshIcon()
            } catch {
                self.fail("\(L("err.audio")) \(error.localizedDescription)")
            }
        }
    }

    func stop() {
        guard state.isActive else { return }
        capture?.stop()
        client?.endStream()
        client?.close()
        cleanup()
        state = .idle
        CaptionPanelController.shared.hideSoon()
        StatusBarController.shared?.refreshIcon()
    }

    private func handle(_ update: SonioxUpdate) {
        var newOriginal = "", newTranslated = ""
        var partOriginal = "", partTranslated = ""

        for token in update.newFinalTokens where !token.isControl {
            if token.translationStatus == "translation" { newTranslated += token.text }
            else {
                newOriginal += token.text
                if let lang = token.language { sourceLanguage = lang }
            }
        }
        for token in update.nonFinalTokens where !token.isControl {
            if token.translationStatus == "translation" { partTranslated += token.text }
            else { partOriginal += token.text }
        }

        if !newOriginal.isEmpty { originalText = trim(originalText + newOriginal) }
        if !newTranslated.isEmpty { translatedText = trim(translatedText + newTranslated) }
        originalPartial = partOriginal
        translatedPartial = partTranslated

        if update.finished, state.isActive { stop() }
    }

    /// Keeps the tail of the text, cutting at a word boundary.
    private func trim(_ text: String) -> String {
        guard text.count > maxChars else { return text }
        let tail = String(text.suffix(maxChars))
        if let space = tail.firstIndex(of: " ") {
            return String(tail[tail.index(after: space)...])
        }
        return tail
    }

    private func fail(_ message: String) {
        capture?.stop()
        client?.close()
        cleanup()
        state = .error(message)
        DebugLog.log("captions error: \(message)")
        CaptionPanelController.shared.show()
        StatusBarController.shared?.refreshIcon()
        Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if case .error = self.state {
                self.state = .idle
                CaptionPanelController.shared.hide()
                StatusBarController.shared?.refreshIcon()
            }
        }
    }

    private func cleanup() {
        capture = nil
        client = nil
        audioLevel = 0
    }
}
