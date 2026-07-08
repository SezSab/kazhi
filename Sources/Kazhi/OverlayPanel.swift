import AppKit
import SwiftUI

/// Плаващият overlay — non-activating панел, който показва live транскрипцията
/// без да краде фокуса от активното приложение.
@MainActor
final class OverlayController {
    static let shared = OverlayController()

    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show() {
        hideTask?.cancel()
        if panel == nil { buildPanel() }
        position()
        panel?.orderFrontRegardless()
    }

    func hide() {
        hideTask?.cancel()
        panel?.orderOut(nil)
    }

    /// Кратка пауза преди скриване — да видиш финалния текст.
    func hideSoon() {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if !Task.isCancelled { self?.hide() }
        }
    }

    private func buildPanel() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 140),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true

        let host = NSHostingView(rootView: OverlayView()
            .environmentObject(DictationController.shared)
            .environmentObject(AppSettings.shared))
        host.sizingOptions = []
        host.frame = panel.contentRect(forFrameRect: panel.frame)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        self.panel = panel
    }

    private func position() {
        guard let panel else { return }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? NSScreen.main
        guard let screen else { return }
        let f = screen.visibleFrame
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(
            x: f.midX - size.width / 2,
            y: f.minY + 96
        ))
    }
}

// MARK: - SwiftUI съдържание

struct OverlayView: View {
    @EnvironmentObject var controller: DictationController
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            content
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(borderColor, lineWidth: 1.5)
                        )
                )
                .padding(12)
        }
    }

    private var borderColor: Color {
        switch controller.state {
        case .listening: return .red.opacity(0.55)
        case .error: return .orange.opacity(0.8)
        default: return .secondary.opacity(0.25)
        }
    }

    @ViewBuilder
    private var content: some View {
        if case .error(let message) = controller.state {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.system(size: 13))
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                header
                transcript
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            WaveformView(level: controller.audioLevel,
                         active: controller.state == .listening)
                .frame(width: 52, height: 20)

            Text(stateLabel)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            if let lang = controller.detectedLanguage {
                Text(lang.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                    .foregroundStyle(Color.accentColor)
            }

            if let started = controller.startedAt, controller.state == .listening {
                ElapsedView(since: started)
            }

            Spacer()

            if controller.state == .listening || controller.state == .connecting {
                Button { controller.cancel() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L("overlay.cancel"))

                Button { controller.stop() } label: {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.green)
                }
                .buttonStyle(.plain)
                .help(L("overlay.stop"))
            }
        }
    }

    private var stateLabel: String {
        switch controller.state {
        case .connecting: return L("overlay.connecting")
        case .listening: return L("overlay.listening")
        case .finishing: return L("overlay.finishing")
        default: return ""
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                (Text(controller.finalText)
                    .foregroundColor(.primary)
                 + Text(controller.nonFinalText)
                    .foregroundColor(.secondary))
                    .font(.system(size: settings.overlayFontSize))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .id("transcript")
            }
            .frame(minHeight: 24, maxHeight: 120)
            .onChange(of: controller.finalText) {
                proxy.scrollTo("transcript", anchor: .bottom)
            }
            .onChange(of: controller.nonFinalText) {
                proxy.scrollTo("transcript", anchor: .bottom)
            }
            .overlay(alignment: .leading) {
                if controller.finalText.isEmpty && controller.nonFinalText.isEmpty
                    && controller.state == .listening {
                    Text(L("overlay.speak"))
                        .font(.system(size: settings.overlayFontSize))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }
}

/// Анимирани барчета по RMS нивото на микрофона.
struct WaveformView: View {
    let level: Float
    let active: Bool
    private let barCount = 7

    @State private var history: [Float] = Array(repeating: 0, count: 7)

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<barCount, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(active ? Color.red : Color.secondary.opacity(0.4))
                    .frame(width: 3.5, height: max(3, CGFloat(history[i]) * 20))
                    .animation(.linear(duration: 0.08), value: history[i])
            }
        }
        .frame(maxHeight: .infinity, alignment: .center)
        .onChange(of: level) {
            history.removeFirst()
            history.append(active ? max(0.12, level) : 0)
        }
    }
}

struct ElapsedView: View {
    let since: Date
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let s = Int(context.date.timeIntervalSince(since))
            Text(String(format: "%d:%02d", s / 60, s % 60))
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}
