import Foundation
import AppKit

/// One caption segment: a stretch of speech by one speaker in one language.
/// Segments break on speaker change, language change, or an endpoint (<end>).
struct CaptionSegment: Identifiable, Equatable {
    let id: Int
    var speaker: String?
    var language: String?          // source language code
    var original: String = ""
    var translation: String = ""
    var closed = false
}

/// Live captions from system audio: capture what the Mac plays, transcribe,
/// selectively translate (skip languages the user understands) and render
/// as cinema-style subtitles with speaker diarization.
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
    @Published private(set) var segments: [CaptionSegment] = []
    @Published private(set) var partialOriginal: String = ""
    @Published private(set) var partialTranslation: String = ""
    @Published private(set) var speakersSeen: Set<String> = []
    @Published private(set) var audioLevel: Float = 0

    private var capture: SystemAudioCapture?
    private var client: SonioxClient?
    private var nextSegmentID = 0
    private let settings = AppSettings.shared

    private let maxSegments = 3
    private let maxSegmentChars = 260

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
        segments = []
        partialOriginal = ""
        partialTranslation = ""
        speakersSeen = []
        nextSegmentID = 0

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
                DebugLog.log("captions: running (translate=\(self.settings.captionTranslate) → \(self.settings.captionTargetLang), skip=\(self.settings.captionNoTranslateLangs), diarization=\(self.settings.captionDiarization))")
                CaptionPanelController.shared.show()
                StatusBarController.shared?.refreshIcon()
            } catch {
                self.fail("\(L("err.audio")) \(error.localizedDescription)")
            }
        }
    }

    func stop() {
        guard state.isActive else { return }
        DebugLog.log("captions stop: \(segments.count) segments; last orig='\(segments.last?.original.suffix(80) ?? "")' tr='\(segments.last?.translation.suffix(80) ?? "")'")
        capture?.stop()
        client?.endStream()
        client?.close()
        cleanup()
        state = .idle
        CaptionPanelController.shared.hideSoon()
        StatusBarController.shared?.refreshIcon()
    }

    /// Should this source language be translated, per the user's rules?
    func shouldTranslate(_ language: String?) -> Bool {
        guard settings.captionTranslate else { return false }
        guard let language else { return true }
        if language == settings.captionTargetLang { return false }
        return !settings.captionNoTranslateLangs.contains(language)
    }

    // MARK: - Token processing

    private func handle(_ update: SonioxUpdate) {
        for token in update.newFinalTokens {
            if token.isControl {
                // <end> closes the current segment
                if var last = segments.last, !last.closed {
                    last.closed = true
                    segments[segments.count - 1] = last
                }
                continue
            }
            if token.translationStatus == "translation" {
                appendTranslation(token)
            } else {
                appendOriginal(token)
            }
        }

        partialOriginal = update.nonFinalTokens
            .filter { !$0.isControl && $0.translationStatus != "translation" }
            .map(\.text).joined()
        partialTranslation = update.nonFinalTokens
            .filter { !$0.isControl && $0.translationStatus == "translation" }
            .map(\.text).joined()

        if update.finished, state.isActive { stop() }
    }

    private func appendOriginal(_ token: SonioxToken) {
        if let speaker = token.speaker { speakersSeen.insert(speaker) }

        let needNew: Bool
        if let last = segments.last, !last.closed {
            needNew = (token.speaker != nil && last.speaker != nil && token.speaker != last.speaker)
                || (token.language != nil && last.language != nil && token.language != last.language)
                || last.original.count > maxSegmentChars
        } else {
            needNew = true
        }

        if needNew {
            var seg = CaptionSegment(id: nextSegmentID)
            nextSegmentID += 1
            seg.speaker = token.speaker
            seg.language = token.language
            seg.original = token.text.trimmingCharacters(in: .init(charactersIn: " ")).isEmpty
                ? token.text : String(token.text.drop(while: { $0 == " " }))
            segments.append(seg)
            if segments.count > maxSegments { segments.removeFirst(segments.count - maxSegments) }
        } else {
            var last = segments[segments.count - 1]
            last.original += token.text
            if last.speaker == nil { last.speaker = token.speaker }
            if last.language == nil { last.language = token.language }
            segments[segments.count - 1] = last
        }
    }

    private func appendTranslation(_ token: SonioxToken) {
        // Segments whose language the user understands keep original only
        guard shouldTranslate(token.sourceLanguage) else { return }
        // Attach to the most recent segment with a matching source language
        for i in stride(from: segments.count - 1, through: 0, by: -1) {
            if token.sourceLanguage == nil || segments[i].language == token.sourceLanguage {
                segments[i].translation += token.text
                return
            }
        }
        if var last = segments.last {
            last.translation += token.text
            segments[segments.count - 1] = last
        }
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
