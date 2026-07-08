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

struct CaptionView: View {
    @EnvironmentObject var controller: CaptionController
    @EnvironmentObject var settings: AppSettings
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            content
                .padding(.horizontal, 30)
                .padding(.top, 14)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .fill(LinearGradient(
                                    colors: [Color.black.opacity(0.50), Color.black.opacity(0.68)],
                                    startPoint: .top, endPoint: .bottom))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.22), Color.white.opacity(0.06)],
                                        startPoint: .top, endPoint: .bottom),
                                    lineWidth: 1)
                        )
                )
                .padding(12)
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
            VStack(alignment: .leading, spacing: 10) {
                header
                captionStack
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            LiveDot(active: controller.state == .running)
            Text(L("cap.live"))
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(.white.opacity(0.55))
                .kerning(1.6)

            if settings.captionTranslate {
                LangChip(text: "→ \(settings.captionTargetLang.uppercased())")
            }

            WaveformView(level: controller.audioLevel, active: controller.state == .running)
                .frame(width: 44, height: 14)
                .opacity(0.75)

            Spacer()

            if hovering {
                Button { controller.stop() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .buttonStyle(.plain)
                .help(L("overlay.stop"))
            }
        }
    }

    @ViewBuilder
    private var captionStack: some View {
        let segments = controller.segments
        if segments.isEmpty && controller.partialOriginal.isEmpty {
            Text(L("cap.waiting"))
                .font(.system(size: settings.captionFontSize, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.32))
        } else {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                    SegmentView(
                        segment: segment,
                        isLast: index == segments.count - 1,
                        partialOriginal: index == segments.count - 1 ? controller.partialOriginal : "",
                        partialTranslation: index == segments.count - 1 ? controller.partialTranslation : "",
                        emphasis: emphasis(index: index, total: segments.count),
                        showSpeaker: settings.captionDiarization && controller.speakersSeen.count > 1
                    )
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .animation(.easeOut(duration: 0.18), value: segments.map(\.id))
        }
    }

    /// Older segments fade out — the newest is fully bright.
    private func emphasis(index: Int, total: Int) -> Double {
        let age = total - 1 - index
        switch age {
        case 0: return 1.0
        case 1: return 0.55
        default: return 0.32
        }
    }
}

/// One caption segment: speaker chip + language chip + big main line
/// (translation when translated, original otherwise) + optional small original.
struct SegmentView: View {
    @EnvironmentObject var controller: CaptionController
    @EnvironmentObject var settings: AppSettings

    let segment: CaptionSegment
    let isLast: Bool
    let partialOriginal: String
    let partialTranslation: String
    let emphasis: Double
    let showSpeaker: Bool

    private static let speakerColors: [Color] = [
        .cyan, .orange, .green, .pink, .purple, .yellow, .mint, .indigo
    ]

    private var speakerColor: Color {
        guard let s = segment.speaker, let n = Int(s) else { return .white }
        return Self.speakerColors[(n - 1 + Self.speakerColors.count) % Self.speakerColors.count]
    }

    private var translated: Bool {
        controller.shouldTranslate(segment.language)
            && !(segment.translation.isEmpty && partialTranslation.isEmpty)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if showSpeaker, let speaker = segment.speaker {
                Text("S\(speaker)")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(speakerColor.opacity(0.28)))
                    .foregroundStyle(speakerColor)
                    .padding(.top, 5)
            }

            VStack(alignment: .leading, spacing: 3) {
                if translated {
                    if settings.captionShowOriginal {
                        line(final: segment.original, partial: partialOriginal,
                             size: settings.captionFontSize * 0.58, opacity: 0.5,
                             weight: .medium)
                    }
                    line(final: segment.translation, partial: partialTranslation,
                         size: settings.captionFontSize, opacity: 1.0, weight: .bold)
                } else {
                    line(final: segment.original, partial: partialOriginal,
                         size: settings.captionFontSize, opacity: 1.0, weight: .bold)
                }
            }

            if let lang = segment.language {
                LangChip(text: lang.uppercased())
                    .padding(.top, 5)
            }
        }
        .opacity(emphasis)
    }

    private func line(final: String, partial: String, size: Double,
                      opacity: Double, weight: Font.Weight) -> some View {
        let part = isLast ? partial : ""
        // Subtitles must always show the LATEST words: when the text outgrows
        // ~3 lines, trim from the FRONT (word boundary) with a leading ellipsis.
        let shown = Self.tail(final, budget: Self.charBudget(for: size) - part.count)
        return (Text(shown).foregroundColor(.white.opacity(opacity))
         + Text(part).foregroundColor(.white.opacity(opacity * 0.45)))
            .font(.system(size: size, weight: weight, design: .rounded))
            .frame(maxWidth: .infinity, alignment: .leading)
            .shadow(color: .black.opacity(0.65), radius: 2.5, y: 1)
            .contentTransition(.opacity)
            .animation(.linear(duration: 0.1), value: final)
    }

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
