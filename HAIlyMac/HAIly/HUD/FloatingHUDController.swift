import AppKit
import Combine
import HAIlyMacCore
import SwiftUI

@MainActor
final class FloatingHUDController {
    var onUndo: (() -> Void)?
    var positionPreference: HUDPositionPreference = .aboveSentence

    private let model = HUDViewModel()
    private let panel = FloatingHUDPanel()
    private var hostingView: HUDHostingView<FloatingHUDView>? = nil
    private var dismissTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    private var refreshSizeTask: Task<Void, Never>?
    private var dismissDeadline: Date?
    private var pausedRemaining: TimeInterval?
    private var isHovering = false
    private var lastAnchor: HUDAnchor?
    private var undoButtonFrame: CGRect = .zero
    private var mouseTrackingTimer: Timer?

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    init() {
        model.onUndo = { [weak self] in
            self?.handleUndoClick()
        }
        model.onHoverChange = { [weak self] hovering in
            self?.handleHoverChange(hovering)
        }
        model.onUndoButtonFrameChange = { [weak self] frame in
            self?.handleUndoButtonFrameChange(frame)
        }

        let root = FloatingHUDView(model: model)
        let hosting = HUDHostingView(rootView: root)
        hosting.frame = NSRect(x: 0, y: 0, width: 180, height: 32)
        hosting.autoresizingMask = [.width, .height]
        hostingView = hosting
        panel.contentView = hosting
    }

    func showWorking(translate: Bool, anchor: HUDAnchor?) {
        present(.working(translate: translate), anchor: anchor, dismissAfter: nil)
    }

    func showDone(translate: Bool, anchor: HUDAnchor?) {
        present(.done(translate: translate), anchor: anchor, dismissAfter: 6.0)
        announce(translate
            ? "번역됨. 원문으로 되돌리려면 Control Option Z"
            : "교정됨. 원문으로 되돌리려면 Control Option Z")
    }

    func showRestored(anchor: HUDAnchor?) {
        present(.restored, anchor: anchor, dismissAfter: 1.8)
        announce("원문으로 복원됨")
    }

    func showError(_ message: String, anchor: HUDAnchor?) {
        present(.error(message), anchor: anchor, dismissAfter: 5.0)
        announce(message)
    }

    func hide() {
        cancelDismiss()
        hideTask?.cancel()
        hideTask = nil
        refreshSizeTask?.cancel()
        refreshSizeTask = nil
        stopMouseTracking()
        isHovering = false
        undoButtonFrame = .zero
        panel.ignoresMouseEvents = true
        model.isPresented = false
        panel.orderOut(nil)
    }

    private func present(
        _ content: FloatingHUDContent,
        anchor: HUDAnchor?,
        dismissAfter interval: TimeInterval?
    ) {
        hideTask?.cancel()
        hideTask = nil

        let wasVisible = panel.isVisible
        lastAnchor = anchor
        model.content = content
        hostingView?.layoutSubtreeIfNeeded()
        let fitting = hostingView?.fittingSize ?? NSSize(width: 180, height: 32)
        let size = NSSize(
            width: min(max(fitting.width, 120), 360),
            height: 32
        )

        switch content {
        case .done:
            break
        default:
            undoButtonFrame = .zero
        }
        panel.ignoresMouseEvents = true

        positionPanel(size: size, anchor: anchor)

        if !wasVisible {
            model.isPresented = false
            panel.alphaValue = 1
            panel.orderFrontRegardless()
            withAnimation(HailyTheme.spring(reduceMotion: reduceMotion)) {
                model.isPresented = true
            }
        } else if !model.isPresented {
            withAnimation(HailyTheme.spring(reduceMotion: reduceMotion)) {
                model.isPresented = true
            }
        }

        startMouseTracking()
        updateMousePassthrough()

        refreshSizeTask?.cancel()
        refreshSizeTask = Task { @MainActor [weak self] in
            await Task.yield()
            self?.refreshPanelSize()
        }

        if let interval {
            scheduleDismiss(after: interval)
        } else {
            cancelDismiss()
        }
    }

    private func refreshPanelSize() {
        guard let hostingView, panel.isVisible else { return }
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let width = min(max(fitting.width, 120), 360)
        if abs(panel.frame.width - width) < 0.5 {
            return
        }
        positionPanel(
            size: NSSize(width: width, height: 32),
            anchor: lastAnchor
        )
    }

    private func positionPanel(size: NSSize, anchor: HUDAnchor?) {
        let screens = NSScreen.screens.map {
            HUDScreen(frame: $0.frame, visibleFrame: $0.visibleFrame)
        }
        let placement = HUDPlacement.place(
            size: size,
            anchor: anchor,
            preference: positionPreference,
            screens: screens
        )
        panel.setFrame(placement.frame, display: false)
    }

    private func handleUndoClick() {
        onUndo?()
    }

    private func handleUndoButtonFrameChange(_ frame: CGRect) {
        undoButtonFrame = frame
        updateMousePassthrough()
    }

    private func startMouseTracking() {
        guard mouseTrackingTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateMousePassthrough()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        mouseTrackingTimer = timer
    }

    private func stopMouseTracking() {
        mouseTrackingTimer?.invalidate()
        mouseTrackingTimer = nil
    }

    private func updateMousePassthrough() {
        guard panel.isVisible else {
            stopMouseTracking()
            panel.ignoresMouseEvents = true
            return
        }
        guard case .done = model.content else {
            panel.ignoresMouseEvents = true
            return
        }
        let buttonScreenFrame = screenRect(forContentFrame: undoButtonFrame)
        let interactive = !buttonScreenFrame.isEmpty
            && buttonScreenFrame.contains(NSEvent.mouseLocation)
        let shouldIgnore = !interactive
        if panel.ignoresMouseEvents != shouldIgnore {
            panel.ignoresMouseEvents = shouldIgnore
        }
    }

    private func screenRect(forContentFrame rect: CGRect) -> CGRect {
        guard rect != .zero else { return .zero }
        return CGRect(
            x: panel.frame.minX + rect.minX,
            y: panel.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    private func handleHoverChange(_ hovering: Bool) {
        isHovering = hovering
        if hovering {
            if let dismissDeadline {
                pausedRemaining = max(0, dismissDeadline.timeIntervalSinceNow)
                dismissTask?.cancel()
                dismissTask = nil
                self.dismissDeadline = nil
            }
        } else if let remaining = pausedRemaining {
            pausedRemaining = nil
            if remaining <= 0.01 {
                dismissNow()
            } else {
                startDismissCountdown(remaining)
            }
        }
    }

    private func scheduleDismiss(after interval: TimeInterval) {
        cancelDismiss()
        if isHovering {
            pausedRemaining = interval
        } else {
            startDismissCountdown(interval)
        }
    }

    private func startDismissCountdown(_ interval: TimeInterval) {
        dismissTask?.cancel()
        pausedRemaining = nil
        dismissDeadline = Date().addingTimeInterval(interval)
        let nanoseconds = UInt64(min(max(interval, 0), 3600) * 1_000_000_000)
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard !Task.isCancelled else { return }
            self?.dismissNow()
        }
    }

    private func cancelDismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        dismissDeadline = nil
        pausedRemaining = nil
    }

    private func dismissNow() {
        cancelDismiss()
        guard panel.isVisible else { return }
        isHovering = false
        withAnimation(.linear(duration: reduceMotion ? 0.12 : 0.15)) {
            model.isPresented = false
        }
        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 160_000_000)
            guard !Task.isCancelled else { return }
            self?.stopMouseTracking()
            self?.undoButtonFrame = .zero
            self?.panel.ignoresMouseEvents = true
            self?.panel.orderOut(nil)
        }
    }

    private func announce(_ message: String) {
        NSAccessibility.post(
            element: panel,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )
    }
}
