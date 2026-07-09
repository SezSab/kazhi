import SwiftUI
import KeyboardShortcuts

/// Allows selecting the settings tab programmatically (menu, debug hooks).
@MainActor
final class SettingsNav: ObservableObject {
    static let shared = SettingsNav()
    @Published var tab: String = "general"
}

struct SettingsRootView: View {
    @EnvironmentObject var settings: AppSettings
    @ObservedObject var nav = SettingsNav.shared

    var body: some View {
        TabView(selection: $nav.tab) {
            GeneralTab()
                .tabItem { Label(L("tab.general"), systemImage: "gearshape") }
                .tag("general")
            TranscriptionTab()
                .tabItem { Label(L("tab.transcription"), systemImage: "waveform") }
                .tag("transcription")
            InsertionTab()
                .tabItem { Label(L("tab.insertion"), systemImage: "keyboard") }
                .tag("insertion")
            CaptionsTab()
                .tabItem { Label(L("tab.captions"), systemImage: "captions.bubble") }
                .tag("captions")
            AdvancedTab()
                .tabItem { Label(L("tab.advanced"), systemImage: "slider.horizontal.3") }
                .tag("advanced")
            HistoryTab()
                .tabItem { Label(L("tab.history"), systemImage: "clock.arrow.circlepath") }
                .tag("history")
        }
        .frame(width: 640, height: 520)
        .id(settings.uiLanguage) // re-render the whole tree on language change
    }
}

// MARK: - General

struct GeneralTab: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Picker(L("gen.language"), selection: $settings.uiLanguage) {
                    ForEach(Localization.available, id: \.code) { lang in
                        Text(lang.name).tag(lang.code)
                    }
                }
            }
            Section(L("gen.hotkeySection")) {
                KeyboardShortcuts.Recorder(L("gen.hotkeyLabel"), name: .dictation)
                Picker(L("gen.mode"), selection: $settings.hotkeyMode) {
                    ForEach(AppSettings.HotkeyMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.radioGroup)
                Text(settings.hotkeyMode == .hold ? L("gen.modeHintHold") : L("gen.modeHintToggle"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section(L("gen.behavior")) {
                Toggle(L("gen.launchAtLogin"), isOn: $settings.launchAtLogin)
                Toggle(L("gen.sounds"), isOn: $settings.playSounds)
                Toggle(L("gen.showOverlay"), isOn: $settings.showOverlay)
                if settings.showOverlay {
                    HStack {
                        Text(L("gen.overlayFont"))
                        Slider(value: $settings.overlayFontSize, in: 11...24, step: 1)
                            .frame(width: 180)
                        Text("\(Int(settings.overlayFontSize)) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section(L("gen.permissions")) {
                PermissionRow(
                    label: L("gen.axPermission"),
                    granted: TextInserter.hasAccessibility
                ) {
                    TextInserter.promptForAccessibility()
                    NSWorkspace.shared.open(URL(string:
                        "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct PermissionRow: View {
    let label: String
    let granted: Bool
    let action: () -> Void

    var body: some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(granted ? .green : .red)
            Text(label)
            Spacer()
            if !granted {
                Button(L("gen.allow"), action: action)
            }
        }
    }
}

// MARK: - Transcription

struct TranscriptionTab: View {
    @EnvironmentObject var settings: AppSettings

    private static let commonLanguages: [(String, String)] = [
        ("bg", "Български"), ("en", "English"), ("tr", "Türkçe"), ("de", "Deutsch"),
        ("ru", "Русский"), ("fr", "Français"), ("es", "Español"), ("it", "Italiano"),
        ("ro", "Română"), ("el", "Ελληνικά"), ("ar", "العربية"), ("nl", "Nederlands")
    ]

    var body: some View {
        Form {
            Section(L("tr.langSection")) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))], alignment: .leading, spacing: 6) {
                    ForEach(Self.commonLanguages, id: \.0) { code, name in
                        Toggle(name, isOn: Binding(
                            get: { settings.languageHints.contains(code) },
                            set: { on in
                                if on { settings.languageHints.append(code) }
                                else { settings.languageHints.removeAll { $0 == code } }
                            }
                        ))
                        .toggleStyle(.checkbox)
                    }
                }
                Toggle(L("tr.strict"), isOn: $settings.languageHintsStrict)
                Toggle(L("tr.langId"), isOn: $settings.enableLanguageIdentification)
            }
            Section(L("tr.endpointSection")) {
                Toggle(L("tr.endpointToggle"), isOn: $settings.enableEndpointDetection)
                if settings.enableEndpointDetection {
                    HStack {
                        Text(L("tr.maxDelay"))
                        Slider(value: $settings.maxEndpointDelayMs, in: 500...3000, step: 100)
                            .frame(width: 160)
                        Text("\(Int(settings.maxEndpointDelayMs)) ms")
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                    HStack {
                        Text(L("tr.sensitivity"))
                        Slider(value: $settings.endpointSensitivity, in: -1...1, step: 0.1)
                            .frame(width: 160)
                        Text(String(format: "%+.1f", settings.endpointSensitivity))
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                    Picker(L("tr.latency"), selection: $settings.endpointLatencyAdjustment) {
                        Text(L("tr.latencyDefault")).tag(0)
                        Text("\(L("tr.level")) 1").tag(1)
                        Text("\(L("tr.level")) 2").tag(2)
                        Text(L("tr.level3")).tag(3)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Insertion

struct InsertionTab: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Form {
            Section(L("ins.section")) {
                Toggle(L("ins.auto"), isOn: $settings.insertEnabled)
                if settings.insertEnabled {
                    Picker(L("ins.when"), selection: $settings.insertTiming) {
                        ForEach(AppSettings.InsertTiming.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.radioGroup)
                    Picker(L("ins.how"), selection: $settings.insertMethod) {
                        ForEach(AppSettings.InsertMethod.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.radioGroup)
                    if settings.insertMethod == .paste {
                        Toggle(L("ins.restoreClipboard"), isOn: $settings.restoreClipboard)
                    }
                    Toggle(L("ins.trailingSpace"), isOn: $settings.trailingSpace)
                }
            }
            Section(L("ins.clipboardSection")) {
                Toggle(L("ins.copyOnStop"), isOn: $settings.copyToClipboardOnStop)
            }
            Section {
                Text(L("ins.note"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Captions

struct CaptionsTab: View {
    @EnvironmentObject var settings: AppSettings

    private static let targetLanguages: [(String, String)] = [
        ("bg", "Български"), ("en", "English"), ("tr", "Türkçe"), ("de", "Deutsch"),
        ("ru", "Русский"), ("es", "Español"), ("fr", "Français"), ("it", "Italiano")
    ]

    var body: some View {
        Form {
            Section(L("cap.section")) {
                KeyboardShortcuts.Recorder(L("cap.hotkey"), name: .captions)
                Text(L("cap.note"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section(L("adv.translationSection")) {
                Toggle(L("cap.translate"), isOn: $settings.captionTranslate)
                if settings.captionTranslate {
                    Picker(L("adv.toLang"), selection: $settings.captionTargetLang) {
                        ForEach(Self.targetLanguages, id: \.0) { code, name in
                            Text(name).tag(code)
                        }
                    }
                    Toggle(L("cap.showOriginal"), isOn: $settings.captionShowOriginal)
                    Text(L("cap.noTranslate"))
                        .font(.caption).foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))], alignment: .leading, spacing: 6) {
                        ForEach(Self.targetLanguages, id: \.0) { code, name in
                            Toggle(name, isOn: Binding(
                                get: { settings.captionNoTranslateLangs.contains(code) },
                                set: { on in
                                    if on { settings.captionNoTranslateLangs.append(code) }
                                    else { settings.captionNoTranslateLangs.removeAll { $0 == code } }
                                }
                            ))
                            .toggleStyle(.checkbox)
                        }
                    }
                }
            }
            Section {
                Toggle(L("cap.diarization"), isOn: $settings.captionDiarization)
                HStack {
                    Text(L("cap.fontSize"))
                    Slider(value: $settings.captionFontSize, in: 16...42, step: 1)
                        .frame(width: 180)
                    Text("\(Int(settings.captionFontSize)) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                PermissionRow(
                    label: L("cap.screenrecPermission"),
                    granted: SystemAudioCapture.hasPermission
                ) {
                    SystemAudioCapture.requestPermission()
                    NSWorkspace.shared.open(URL(string:
                        "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Advanced

struct AdvancedTab: View {
    @EnvironmentObject var settings: AppSettings
    @State private var models: [SonioxAPI.Model] = []
    @State private var testStatus: String?
    @State private var testing = false

    var body: some View {
        Form {
            Section(L("adv.api")) {
                SecureField(L("adv.apiKey"), text: $settings.apiKey)
                HStack {
                    if models.isEmpty {
                        TextField(L("adv.model"), text: $settings.model)
                    } else {
                        Picker(L("adv.model"), selection: $settings.model) {
                            ForEach(models) { m in Text("\(m.name) (\(m.id))").tag(m.id) }
                        }
                    }
                    Button(testing ? L("adv.testing") : L("adv.test")) {
                        testConnection()
                    }
                    .disabled(testing || settings.apiKey.isEmpty)
                }
                if let testStatus {
                    Text(testStatus).font(.caption)
                        .foregroundStyle(testStatus.hasPrefix("✓") ? .green : .red)
                }
                TextField(L("adv.wsUrl"), text: $settings.wsURL)
                    .font(.system(.caption, design: .monospaced))
            }
            Section(L("adv.dictSection")) {
                Text(L("adv.termsHint"))
                    .font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $settings.contextTerms)
                    .font(.system(.body, design: .monospaced))
                    .frame(height: 60)
                Text(L("adv.contextHint"))
                    .font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $settings.contextText)
                    .frame(height: 60)
            }
            Section(L("adv.translationSection")) {
                Toggle(L("adv.translate"), isOn: $settings.translationEnabled)
                if settings.translationEnabled {
                    Picker(L("adv.toLang"), selection: $settings.translationTarget) {
                        Text("English").tag("en")
                        Text("Български").tag("bg")
                        Text("Deutsch").tag("de")
                        Text("Türkçe").tag("tr")
                        Text("Français").tag("fr")
                        Text("Español").tag("es")
                    }
                    Text(L("adv.translationNote"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func testConnection() {
        testing = true
        testStatus = nil
        Task {
            do {
                let list = try await SonioxAPI.listModels(apiKey: settings.apiKey)
                models = list
                testStatus = "\(L("adv.testOk")) \(list.count) \(L("adv.models"))"
            } catch {
                testStatus = "✗ \(error.localizedDescription)"
            }
            testing = false
        }
    }
}

// MARK: - History

struct HistoryTab: View {
    @ObservedObject var history = HistoryStore.shared

    private static let df: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd.MM HH:mm"
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            if history.entries.isEmpty {
                Spacer()
                Text(L("hist.empty"))
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                List {
                    ForEach(history.entries) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(Self.df.string(from: entry.date))
                                    .font(.caption).foregroundStyle(.secondary)
                                if let lang = entry.language {
                                    Text(lang.uppercased())
                                        .font(.caption2.bold())
                                        .foregroundStyle(Color.accentColor)
                                }
                                Text("\(Int(entry.duration)) \(L("hist.sec"))")
                                    .font(.caption).foregroundStyle(.tertiary)
                                Spacer()
                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(entry.text, forType: .string)
                                } label: {
                                    Image(systemName: "doc.on.doc")
                                }
                                .buttonStyle(.borderless)
                                .help(L("hist.copy"))
                                Button {
                                    HistoryStore.shared.delete(entry)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                                .help(L("hist.delete"))
                            }
                            Text(entry.text)
                                .font(.system(size: 12))
                                .lineLimit(4)
                                .textSelection(.enabled)
                        }
                        .padding(.vertical, 2)
                    }
                }
                HStack {
                    Spacer()
                    Button(L("hist.clear"), role: .destructive) {
                        HistoryStore.shared.clear()
                    }
                    .padding(8)
                }
            }
        }
    }
}
