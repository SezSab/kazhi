import AppKit
import SwiftUI

/// Cinema-style caption window: wide, bottom-center, dark glass, never steals focus.
@MainActor
final class CaptionPanelController {
    static let shared = CaptionPanelController()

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

    func hideSoon() {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if !Task.isCancelled { self?.hide() }
        }
    }

    private func buildPanel() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 190),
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

        let host = NSHostingView(rootView: CaptionView()
            .environmentObject(CaptionController.shared)
            .environmentObject(AppSettings.shared))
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
        panel.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.minY + 56))
    }
}

// MARK: - SwiftUI

struct CaptionView: View {
    @EnvironmentObject var controller: CaptionController
    @EnvironmentObject var settings: AppSettings
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            content
                .padding(.horizontal, 26)
                .padding(.top, 12)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .fill(Color.black.opacity(0.55))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                        )
                )
                .padding(10)
        }
        .onHover { hovering = $0 }
        .animation(.easeInOut(duration: 0.15), value: hovering)
    }

    @ViewBuilder
    private var content: some View {
        if case .error(let message) = controller.state {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                header
                captions
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            LiveDot(active: controller.state == .running)
            Text(L("cap.live"))
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(.white.opacity(0.6))
                .kerning(1.5)

            if let src = controller.sourceLanguage {
                LangChip(text: settings.captionTranslate
                         ? "\(src.uppercased()) → \(settings.captionTargetLang.uppercased())"
                         : src.uppercased())
            }

            WaveformView(level: controller.audioLevel, active: controller.state == .running)
                .frame(width: 44, height: 14)
                .opacity(0.8)

            Spacer()

            if hovering {
                Button { controller.stop() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .buttonStyle(.plain)
                .help(L("overlay.stop"))
            }
        }
    }

    @ViewBuilder
    private var captions: some View {
        let hasAnything = !controller.originalText.isEmpty || !controller.originalPartial.isEmpty
            || !controller.translatedText.isEmpty || !controller.translatedPartial.isEmpty

        if !hasAnything {
            Text(L("cap.waiting"))
                .font(.system(size: settings.captionFontSize, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.35))
        } else if settings.captionTranslate {
            VStack(alignment: .leading, spacing: 6) {
                if settings.captionShowOriginal {
                    captionLine(final: controller.originalText,
                                partial: controller.originalPartial,
                                size: settings.captionFontSize * 0.68,
                                opacity: 0.55)
                }
                captionLine(final: controller.translatedText,
                            partial: controller.translatedPartial,
                            size: settings.captionFontSize,
                            opacity: 1.0)
            }
        } else {
            captionLine(final: controller.originalText,
                        partial: controller.originalPartial,
                        size: settings.captionFontSize,
                        opacity: 1.0)
        }
    }

    private func captionLine(final: String, partial: String,
                             size: Double, opacity: Double) -> some View {
        (Text(final).foregroundColor(.white.opacity(opacity))
         + Text(partial).foregroundColor(.white.opacity(opacity * 0.5)))
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .lineLimit(3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .shadow(color: .black.opacity(0.6), radius: 2, y: 1)
            .contentTransition(.opacity)
            .animation(.linear(duration: 0.1), value: final)
    }
}

struct LiveDot: View {
    let active: Bool
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(active ? Color.red : Color.gray)
            .frame(width: 8, height: 8)
            .opacity(pulse ? 0.4 : 1)
            .animation(active ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true) : .default,
                       value: pulse)
            .onAppear { pulse = active }
            .onChange(of: active) { pulse = active }
    }
}

struct LangChip: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Capsule().fill(Color.white.opacity(0.14)))
            .foregroundStyle(.white.opacity(0.85))
    }
}
