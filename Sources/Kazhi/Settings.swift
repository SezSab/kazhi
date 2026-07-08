import Foundation
import SwiftUI
import ServiceManagement

/// Всички настройки на приложението. UserDefaults + Keychain (за API ключа).
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let d = UserDefaults.standard

    // MARK: - UI language
    @Published var uiLanguage: String { didSet { d.set(uiLanguage, forKey: "uiLanguage") } }

    // MARK: - API
    @Published var apiKey: String {
        didSet { Keychain.set(apiKey, account: "soniox-api-key") }
    }
    @Published var wsURL: String { didSet { d.set(wsURL, forKey: "wsURL") } }
    @Published var model: String { didSet { d.set(model, forKey: "model") } }

    // MARK: - Езици
    @Published var languageHints: [String] { didSet { d.set(languageHints, forKey: "languageHints") } }
    @Published var languageHintsStrict: Bool { didSet { d.set(languageHintsStrict, forKey: "languageHintsStrict") } }
    @Published var enableLanguageIdentification: Bool { didSet { d.set(enableLanguageIdentification, forKey: "enableLanguageIdentification") } }

    // MARK: - Endpoint detection (v5)
    @Published var enableEndpointDetection: Bool { didSet { d.set(enableEndpointDetection, forKey: "enableEndpointDetection") } }
    @Published var maxEndpointDelayMs: Double { didSet { d.set(maxEndpointDelayMs, forKey: "maxEndpointDelayMs") } }
    @Published var endpointSensitivity: Double { didSet { d.set(endpointSensitivity, forKey: "endpointSensitivity") } }
    @Published var endpointLatencyAdjustment: Int { didSet { d.set(endpointLatencyAdjustment, forKey: "endpointLatencyAdjustment") } }

    // MARK: - Custom context / речник
    @Published var contextText: String { didSet { d.set(contextText, forKey: "contextText") } }
    @Published var contextTerms: String { didSet { d.set(contextTerms, forKey: "contextTerms") } }

    // MARK: - Вкарване на текст
    enum InsertTiming: String, CaseIterable, Identifiable {
        case live = "live"          // each finalized token immediately
        case onStop = "onStop"      // the whole text on stop
        var id: String { rawValue }
        @MainActor var label: String { L("timing.\(rawValue)") }
    }
    enum InsertMethod: String, CaseIterable, Identifiable {
        case type = "type"          // CGEvent unicode typing
        case paste = "paste"        // clipboard + ⌘V
        var id: String { rawValue }
        @MainActor var label: String { L("method.\(rawValue)") }
    }
    @Published var insertTiming: InsertTiming { didSet { d.set(insertTiming.rawValue, forKey: "insertTiming") } }
    @Published var insertMethod: InsertMethod { didSet { d.set(insertMethod.rawValue, forKey: "insertMethod") } }
    @Published var insertEnabled: Bool { didSet { d.set(insertEnabled, forKey: "insertEnabled") } }
    @Published var restoreClipboard: Bool { didSet { d.set(restoreClipboard, forKey: "restoreClipboard") } }
    @Published var trailingSpace: Bool { didSet { d.set(trailingSpace, forKey: "trailingSpace") } }
    @Published var copyToClipboardOnStop: Bool { didSet { d.set(copyToClipboardOnStop, forKey: "copyToClipboardOnStop") } }

    // MARK: - Hotkey поведение
    enum HotkeyMode: String, CaseIterable, Identifiable {
        case toggle = "toggle"      // press to start, press again to stop
        case hold = "hold"          // push-to-talk
        var id: String { rawValue }
        @MainActor var label: String { L("mode.\(rawValue)") }
    }
    @Published var hotkeyMode: HotkeyMode { didSet { d.set(hotkeyMode.rawValue, forKey: "hotkeyMode") } }

    // MARK: - UI
    @Published var playSounds: Bool { didSet { d.set(playSounds, forKey: "playSounds") } }
    @Published var showOverlay: Bool { didSet { d.set(showOverlay, forKey: "showOverlay") } }
    @Published var overlayFontSize: Double { didSet { d.set(overlayFontSize, forKey: "overlayFontSize") } }
    @Published var launchAtLogin: Bool {
        didSet {
            d.set(launchAtLogin, forKey: "launchAtLogin")
            do {
                if launchAtLogin { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Kazhi: launch-at-login error: \(error)")
            }
        }
    }

    // MARK: - Превод
    @Published var translationEnabled: Bool { didSet { d.set(translationEnabled, forKey: "translationEnabled") } }
    @Published var translationTarget: String { didSet { d.set(translationTarget, forKey: "translationTarget") } }

    // MARK: - Live captions (system audio)
    @Published var captionTranslate: Bool { didSet { d.set(captionTranslate, forKey: "captionTranslate") } }
    @Published var captionTargetLang: String { didSet { d.set(captionTargetLang, forKey: "captionTargetLang") } }
    @Published var captionShowOriginal: Bool { didSet { d.set(captionShowOriginal, forKey: "captionShowOriginal") } }
    @Published var captionFontSize: Double { didSet { d.set(captionFontSize, forKey: "captionFontSize") } }
    @Published var captionDiarization: Bool { didSet { d.set(captionDiarization, forKey: "captionDiarization") } }
    /// Languages the user understands — their segments show original only, untranslated.
    @Published var captionNoTranslateLangs: [String] { didSet { d.set(captionNoTranslateLangs, forKey: "captionNoTranslateLangs") } }

    private init() {
        // Ключ: Keychain, с еднократна миграция от UserDefaults seed
        var key = Keychain.get(account: "soniox-api-key") ?? ""
        if key.isEmpty, let seeded = d.string(forKey: "SonioxAPIKey"), !seeded.isEmpty {
            key = seeded
            Keychain.set(seeded, account: "soniox-api-key")
            d.removeObject(forKey: "SonioxAPIKey")
        }
        apiKey = key

        uiLanguage = d.string(forKey: "uiLanguage") ?? "system"
        wsURL = d.string(forKey: "wsURL") ?? "wss://stt-rt.soniox.com/transcribe-websocket"
        model = d.string(forKey: "model") ?? "stt-rt-v5"
        languageHints = d.stringArray(forKey: "languageHints") ?? ["bg", "en"]
        languageHintsStrict = d.object(forKey: "languageHintsStrict") as? Bool ?? false
        enableLanguageIdentification = d.object(forKey: "enableLanguageIdentification") as? Bool ?? true
        enableEndpointDetection = d.object(forKey: "enableEndpointDetection") as? Bool ?? true
        maxEndpointDelayMs = d.object(forKey: "maxEndpointDelayMs") as? Double ?? 2000
        endpointSensitivity = d.object(forKey: "endpointSensitivity") as? Double ?? 0.0
        endpointLatencyAdjustment = d.object(forKey: "endpointLatencyAdjustment") as? Int ?? 0
        contextText = d.string(forKey: "contextText") ?? ""
        contextTerms = d.string(forKey: "contextTerms") ?? ""
        insertTiming = InsertTiming(rawValue: d.string(forKey: "insertTiming") ?? "") ?? .live
        insertMethod = InsertMethod(rawValue: d.string(forKey: "insertMethod") ?? "") ?? .type
        insertEnabled = d.object(forKey: "insertEnabled") as? Bool ?? true
        restoreClipboard = d.object(forKey: "restoreClipboard") as? Bool ?? true
        trailingSpace = d.object(forKey: "trailingSpace") as? Bool ?? true
        copyToClipboardOnStop = d.object(forKey: "copyToClipboardOnStop") as? Bool ?? false
        hotkeyMode = HotkeyMode(rawValue: d.string(forKey: "hotkeyMode") ?? "") ?? .toggle
        playSounds = d.object(forKey: "playSounds") as? Bool ?? true
        showOverlay = d.object(forKey: "showOverlay") as? Bool ?? true
        overlayFontSize = d.object(forKey: "overlayFontSize") as? Double ?? 15
        launchAtLogin = d.object(forKey: "launchAtLogin") as? Bool ?? false
        translationEnabled = d.object(forKey: "translationEnabled") as? Bool ?? false
        translationTarget = d.string(forKey: "translationTarget") ?? "en"
        captionTranslate = d.object(forKey: "captionTranslate") as? Bool ?? false
        captionTargetLang = d.string(forKey: "captionTargetLang") ?? "bg"
        captionShowOriginal = d.object(forKey: "captionShowOriginal") as? Bool ?? true
        captionFontSize = d.object(forKey: "captionFontSize") as? Double ?? 26
        captionDiarization = d.object(forKey: "captionDiarization") as? Bool ?? true
        captionNoTranslateLangs = d.stringArray(forKey: "captionNoTranslateLangs") ?? []
    }

    /// Сглобява config JSON за Soniox WebSocket сесия.
    func sonioxConfig() -> [String: Any] {
        var cfg: [String: Any] = [
            "api_key": apiKey,
            "model": model,
            "audio_format": "pcm_s16le",
            "sample_rate": 16000,
            "num_channels": 1,
            "client_reference_id": "kazhi-mac"
        ]
        if !languageHints.isEmpty {
            cfg["language_hints"] = languageHints
            if languageHintsStrict { cfg["language_hints_strict"] = true }
        }
        if enableLanguageIdentification { cfg["enable_language_identification"] = true }
        if enableEndpointDetection {
            cfg["enable_endpoint_detection"] = true
            cfg["max_endpoint_delay_ms"] = Int(maxEndpointDelayMs)
            if endpointSensitivity != 0 { cfg["endpoint_sensitivity"] = endpointSensitivity }
            if endpointLatencyAdjustment > 0 { cfg["endpoint_latency_adjustment_level"] = endpointLatencyAdjustment }
        }
        var context: [String: Any] = [:]
        let text = contextText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { context["text"] = text }
        let terms = contextTerms
            .split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if !terms.isEmpty { context["terms"] = terms }
        if !context.isEmpty { cfg["context"] = context }
        if translationEnabled {
            cfg["translation"] = ["type": "one_way", "target_language": translationTarget]
        }
        return cfg
    }

    /// Config for the live-captions session (system audio, optional translation).
    func sonioxCaptionConfig() -> [String: Any] {
        var cfg: [String: Any] = [
            "api_key": apiKey,
            "model": model,
            "audio_format": "pcm_s16le",
            "sample_rate": 16000,
            "num_channels": 1,
            "enable_language_identification": true,
            "enable_endpoint_detection": true,
            "client_reference_id": "kazhi-captions"
        ]
        if !languageHints.isEmpty { cfg["language_hints"] = languageHints }
        if captionDiarization { cfg["enable_speaker_diarization"] = true }
        if captionTranslate {
            cfg["translation"] = ["type": "one_way", "target_language": captionTargetLang]
        }
        return cfg
    }
}
