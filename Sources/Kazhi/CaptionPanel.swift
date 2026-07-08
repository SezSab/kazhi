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
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 300),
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
        // Never let SwiftUI resize the window — the Spacer's unbounded ideal
        // height otherwise balloons the panel to thousands of pixels off-screen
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
        panel.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.minY + 48))
    }
}

// MARK: - SwiftUI

/// TV-style subtitles: centered dark strips on a transparent panel.
/// The current utterance is big; the previous one sits above, small and dim,
/// so you keep context while the translation catches up. Controls on hover only.
struct CaptionView: View {
    @EnvironmentObject var controller: CaptionController
    @EnvironmentObject var settings: AppSettings
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            if hovering || !controller.state.isActive { controlBar }
            content
        }
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity)
        .onHover { hovering = $0 }
        .animation(.easeInOut(duration: 0.15), value: hovering)
    }

    // MARK: content

    @ViewBuilder
    private var content: some View {
        if case .error(let message) = controller.state {
            strip {
                Text(Image(systemName: "exclamationmark.triangle.fill")) .foregroundColor(.orange)
                + Text("  " + message).foregroundColor(.white)
            }
            .font(.system(size: 13))
        } else {
            let segments = controller.segments
            if segments.isEmpty && controller.partialOriginal.isEmpty {
                strip {
                    Text(L("cap.waiting")).foregroundColor(.white.opacity(0.45))
                }
                .font(.system(size: settings.captionFontSize * 0.6,
                              weight: .medium, design: .rounded))
            } else if segments.isEmpty {
                // Speech started but nothing finalized yet — show the partial
                strip {
                    Text(controller.partialOriginal)
                        .foregroundColor(.white.opacity(0.75))
                }
                .font(.system(size: settings.captionFontSize, weight: .bold, design: .rounded))
            } else {
                // Previous utterance — small, dim, one line of context
                if segments.count >= 2 {
                    let prev = segments[segments.count - 2]
                    utteranceStrip(segment: prev, isCurrent: false)
                        .transition(.opacity)
                }
                // Current utterance — the star
                if let current = segments.last {
                    utteranceStrip(segment: current, isCurrent: true)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
        }
    }

    /// One utterance rendered as centered subtitle strips.
    @ViewBuilder
    private func utteranceStrip(segment: CaptionSegment, isCurrent: Bool) -> some View {
        let translated = controller.shouldTranslate(segment.language)
        let mainSize = isCurrent ? settings.captionFontSize : settings.captionFontSize * 0.55
        let opacity: Double = isCurrent ? 1.0 : 0.55
        let partialO = isCurrent ? controller.partialOriginal : ""
        let partialT = isCurrent ? controller.partialTranslation : ""
        let lines = isCurrent ? 3.0 : 1.2

        // Translation takes the main strip as soon as it starts arriving;
        // until then the original holds the stage so nothing feels missing.
        let hasTranslation = translated && !(segment.translation.isEmpty && partialT.isEmpty)
        let mainFinal = hasTranslation ? segment.translation : segment.original
        let mainPartial = hasTranslation ? partialT : partialO

        VStack(spacing: 5) {
            // Small original above the translation — context for the big line
            if isCurrent, hasTranslation, settings.captionShowOriginal,
               !(segment.original.isEmpty && partialO.isEmpty) {
                strip {
                    subtitleText(final: segment.original, partial: partialO,
                                 size: mainSize * 0.5, opacity: 0.6, lines: 1.5)
                }
                .font(.system(size: mainSize * 0.5, weight: .medium, design: .rounded))
            }

            if !(mainFinal.isEmpty && mainPartial.isEmpty) {
                strip {
                    speakerPrefix(segment, size: mainSize)
                    + subtitleText(final: mainFinal, partial: mainPartial,
                                   size: mainSize, opacity: opacity, lines: lines)
                }
                .font(.system(size: mainSize, weight: .bold, design: .rounded))
            }
        }
    }

    // MARK: text pieces

    /// Colored "S1 · " prefix when several speakers are in play.
    private func speakerPrefix(_ segment: CaptionSegment, size: Double) -> Text {
        guard settings.captionDiarization, controller.speakersSeen.count > 1,
              let s = segment.speaker, let n = Int(s) else { return Text("") }
        let colors: [Color] = [.cyan, .orange, .green, .pink, .purple, .yellow, .mint, .indigo]
        let color = colors[(n - 1 + colors.count) % colors.count]
        return Text("S\(s) ")
            .font(.system(size: size * 0.62, weight: .heavy, design: .rounded))
            .foregroundColor(color)
    }

    /// Tail-trimmed subtitle text — the latest words are always visible.
    private func subtitleText(final: String, partial: String,
                              size: Double, opacity: Double, lines: Double) -> Text {
        let budget = max(20, Int(Double(Self.charBudget(for: size)) * lines / 3.0) - partial.count)
        let shown = Self.tail(final, budget: budget)
        return Text(shown).foregroundColor(.white.opacity(opacity))
            + Text(partial).foregroundColor(.white.opacity(opacity * 0.5))
    }

    /// The dark strip behind each subtitle block — YouTube/TV style.
    private func strip(@ViewBuilder _ text: () -> Text) -> some View {
        text()
            .multilineTextAlignment(.center)
            .shadow(color: .black.opacity(0.8), radius: 2, y: 1)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.black.opacity(0.74))
            )
            .frame(maxWidth: 920)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: controls (hover only)

    private var controlBar: some View {
        HStack(spacing: 10) {
            LiveDot(active: controller.state == .running)
            Text(L("cap.live"))
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(.white.opacity(0.6))
                .kerning(1.5)
            if settings.captionTranslate {
                LangChip(text: "→ \(settings.captionTargetLang.uppercased())")
            }
            if let lang = controller.segments.last?.language {
                LangChip(text: lang.uppercased())
            }
            WaveformView(level: controller.audioLevel, active: controller.state == .running)
                .frame(width: 44, height: 14)
                .opacity(0.8)
            Button { controller.stop() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.75))
            }
            .buttonStyle(.plain)
            .help(L("overlay.stop"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Capsule().fill(Color.black.opacity(0.74)))
        .transition(.opacity)
    }

    // MARK: helpers

    /// ~3 lines worth of characters at this font size on the panel width.
    private static func charBudget(for size: Double) -> Int {
        max(40, Int(4600 / size))
    }

    private static func tail(_ text: String, budget: Int) -> String {
        let budget = max(20, budget)
        guard text.count > budget else { return text }
        var t = String(text.suffix(budget))
        if let space = t.firstIndex(of: " ") {
            t = String(t[t.index(after: space)...])
        }
        return "…" + t
    }
}

struct LiveDot: View {
    let active: Bool
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(active ? Color.red : Color.gray)
            .frame(width: 8, height: 8)
            .shadow(color: active ? .red.opacity(0.8) : .clear, radius: 4)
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
