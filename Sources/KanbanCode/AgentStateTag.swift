import AppKit
import SwiftUI
import KanbanCodeCore

/// What the assistant is doing: its icon hops while it codes or waits for an
/// answer, and stands still when idle.
struct AgentStateTag: View {
    let assistant: CodingAssistant
    let state: AgentState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            Group {
                if state == .idle || reduceMotion {
                    AssistantIcon(assistant: assistant)
                } else {
                    HoppingIcon(assistant: assistant, tint: state == .coding ? .systemGreen : .systemOrange)
                }
            }
            .frame(width: CGFloat(13).scaled, height: CGFloat(13).scaled)
            Text(label)
                .font(.app(.caption2, weight: .medium))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(color.opacity(0.15), in: Capsule())
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(assistant.displayName): \(label)")
    }

    private var label: String {
        switch state {
        case .coding: "Coding"
        case .asking: "Waiting for you"
        case .idle: "Idle"
        }
    }

    private var color: Color {
        switch state {
        case .coding: .green
        case .asking: .orange
        case .idle: .secondary
        }
    }
}

/// The assistant's icon, hopping. Core Animation moves it outside the app: a
/// SwiftUI animation lays out the whole window again on every step.
private struct HoppingIcon: NSViewRepresentable {
    let assistant: CodingAssistant
    let tint: NSColor

    func makeNSView(context: Context) -> HoppingIconView { HoppingIconView() }

    func updateNSView(_ view: HoppingIconView, context: Context) {
        view.show(assistant, tint: tint)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: HoppingIconView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

final class HoppingIconView: NSView {
    static let animationKey = "hop"
    /// One hop: a lean, a jump, the other lean, a jump. Steps instead of a
    /// smooth curve suit the pixel mascot.
    private static let frames: [(lift: CGFloat, tilt: CGFloat)] = [(0, 8), (2, 0), (0, -8), (2, 0)]
    private static let frameDuration: TimeInterval = 0.2

    let imageView = NSImageView()
    private var assistant: CodingAssistant?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        imageView.wantsLayer = true
        imageView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(imageView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ assistant: CodingAssistant, tint: NSColor) {
        if self.assistant != assistant {
            self.assistant = assistant
            imageView.image = AssistantIcon.templateImage(for: assistant)
        }
        if imageView.contentTintColor != tint { imageView.contentTintColor = tint }
    }

    /// The card stays clickable through the icon.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        guard imageView.frame != bounds else { return }
        imageView.frame = bounds
        startHopping()
    }

    /// A layer loses its animations when it leaves the window.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { startHopping() }
    }

    private func startHopping() {
        guard let layer = imageView.layer, bounds.width > 0 else { return }
        let hop = CAKeyframeAnimation(keyPath: "transform")
        hop.values = Self.frames.map { frame in
            // A view's layer turns around its corner, the icon around its feet.
            let foot = bounds.width / 2
            var transform = CATransform3DMakeTranslation(foot, frame.lift, 0)
            transform = CATransform3DRotate(transform, frame.tilt * .pi / 180, 0, 0, 1)
            return CATransform3DTranslate(transform, -foot, 0, 0)
        }
        hop.calculationMode = .discrete
        hop.duration = Self.frameDuration * Double(Self.frames.count)
        hop.repeatCount = .infinity
        hop.isRemovedOnCompletion = false
        layer.add(hop, forKey: Self.animationKey)
    }
}
