import SwiftUI
import UIKit

/// UIKit-backed TopBar settings control. SwiftUI `Button` inside a keyboard
/// extension `UIHostingController` drops quick taps and small thumb rolls.
@MainActor
struct TopBarSettingsButton: UIViewRepresentable {
    var isSettingsPresented: Bool
    var isLandscape: Bool
    var reduceMotion: Bool
    var onTap: @MainActor () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTap: onTap)
    }

    func makeUIView(context: Context) -> TopBarSettingsControl {
        let control = TopBarSettingsControl()
        control.onTap = { [weak coordinator = context.coordinator] in
            coordinator?.onTap()
        }
        apply(to: control)
        return control
    }

    func updateUIView(_ control: TopBarSettingsControl, context: Context) {
        context.coordinator.onTap = onTap
        control.onTap = { [weak coordinator = context.coordinator] in
            coordinator?.onTap()
        }
        apply(to: control)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: TopBarSettingsControl,
        context: Context
    ) -> CGSize {
        TopBarSettingsControl.touchSize(isLandscape: isLandscape)
    }

    private func apply(to control: TopBarSettingsControl) {
        control.isSettingsPresented = isSettingsPresented
        control.isLandscape = isLandscape
        control.reduceMotion = reduceMotion
        control.refreshAppearance()
    }

    final class Coordinator {
        var onTap: @MainActor () -> Void

        init(onTap: @escaping @MainActor () -> Void) {
            self.onTap = onTap
        }
    }
}

@MainActor
final class TopBarSettingsControl: UIControl {
    static func touchSize(isLandscape: Bool) -> CGSize {
        isLandscape ? CGSize(width: 40, height: 36) : CGSize(width: 48, height: 44)
    }

    var onTap: (() -> Void)?
    var isSettingsPresented = false
    var isLandscape = false
    var reduceMotion = false

    private let circleView = UIView()
    private let iconView = UIImageView()
    private let impactFeedback = UIImpactFeedbackGenerator(style: .light)
    private var isTrackingTouch = false

    /// Expand toward the trailing edge and vertically; keep left expansion small
    /// so the hit area does not overlap the `✨ AI` pill.
    private var expandedHitBounds: CGRect {
        bounds.inset(
            by: UIEdgeInsets(
                top: -10,
                left: -4,
                bottom: -10,
                right: -12
            )
        )
    }

    /// Generous release tolerance so a 1–2mm thumb roll still counts as a tap.
    private var forgivingReleaseBounds: CGRect {
        bounds.insetBy(dx: -16, dy: -16)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    override var intrinsicContentSize: CGSize {
        Self.touchSize(isLandscape: isLandscape)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        expandedHitBounds.contains(point)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = trackedTouch(in: touches) else { return }
        let location = touch.location(in: self)
        guard expandedHitBounds.contains(location) else { return }
        isTrackingTouch = true
        impactFeedback.prepare()
        setPressed(true, animated: true)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isTrackingTouch, let touch = trackedTouch(in: touches) else { return }
        let location = touch.location(in: self)
        setPressed(forgivingReleaseBounds.contains(location), animated: true)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isTrackingTouch else { return }
        isTrackingTouch = false
        let location = trackedTouch(in: touches)?.location(in: self) ?? .zero
        let shouldFire = forgivingReleaseBounds.contains(location)
        setPressed(false, animated: true)
        if shouldFire {
            fireTap()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        isTrackingTouch = false
        setPressed(false, animated: true)
    }

    override func accessibilityActivate() -> Bool {
        fireTap()
        return true
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        disableAncestorScrollTouchDelay()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let circleSide: CGFloat = isLandscape ? 28 : 30
        circleView.bounds = CGRect(x: 0, y: 0, width: circleSide, height: circleSide)
        circleView.center = CGPoint(x: bounds.midX, y: bounds.midY)
        circleView.layer.cornerRadius = circleSide / 2
        iconView.frame = circleView.bounds
    }

    func refreshAppearance() {
        invalidateIntrinsicContentSize()
        let symbolName = isSettingsPresented ? "gearshape.fill" : "gearshape"
        let pointSize: CGFloat = isLandscape ? 17 : 19
        let configuration = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        iconView.image = UIImage(systemName: symbolName, withConfiguration: configuration)
        iconView.tintColor = isSettingsPresented ? tintColor : .secondaryLabel
        circleView.backgroundColor = isSettingsPresented
            ? tintColor.withAlphaComponent(0.16)
            : UIColor.secondaryLabel.withAlphaComponent(0.12)
        accessibilityLabel = "AI 설정"
        accessibilityTraits = .button
        accessibilityValue = isSettingsPresented ? "열림" : "닫힘"
        setNeedsLayout()
    }

    private func configure() {
        isExclusiveTouch = true
        isMultipleTouchEnabled = false
        isAccessibilityElement = true
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false

        circleView.isUserInteractionEnabled = false
        circleView.clipsToBounds = true
        addSubview(circleView)

        iconView.isUserInteractionEnabled = false
        iconView.contentMode = .center
        circleView.addSubview(iconView)

        refreshAppearance()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
            (control: TopBarSettingsControl, _: UITraitCollection) in
            control.refreshAppearance()
        }
    }

    private func trackedTouch(in touches: Set<UITouch>) -> UITouch? {
        touches.first
    }

    private func setPressed(_ pressed: Bool, animated: Bool) {
        let scale: CGFloat = (pressed && !reduceMotion) ? 0.95 : 1
        let alpha: CGFloat = pressed ? 0.75 : 1
        let updates = {
            self.circleView.transform = CGAffineTransform(scaleX: scale, y: scale)
            self.circleView.alpha = alpha
        }
        if animated {
            UIView.animate(
                withDuration: 0.12,
                delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut],
                animations: updates
            )
        } else {
            updates()
        }
    }

    private func fireTap() {
        impactFeedback.impactOccurred()
        onTap?()
    }

    /// Keyboard hosting can sit under scroll views; never delay the first touch.
    private func disableAncestorScrollTouchDelay() {
        var current: UIView? = superview
        while let view = current {
            if let scrollView = view as? UIScrollView {
                scrollView.delaysContentTouches = false
            }
            current = view.superview
        }
    }
}
