import Foundation
import HangulKeyboardCore
import SwiftUI
import UIKit

struct KeyGridGeometry: Equatable {
    var horizontalPadding: CGFloat = 3
    var topInset: CGFloat = 0
    var rowHeight: CGFloat = 0
    var verticalGap: CGFloat = 0
    var horizontalGap: CGFloat = 0
}

@MainActor
struct MultitouchKeyGrid: UIViewRepresentable {
    let rows: [[KeyDefinition]]
    let geometry: KeyGridGeometry
    let colorScheme: ColorScheme
    let longPressVariantLabel: @MainActor (KeyDefinition) -> String?
    let onKey: @MainActor (KeyDefinition) -> Void
    let onKeyLongPress: @MainActor (KeyDefinition) -> Void
    let onGlobeLongPress: @MainActor () -> Void
    let onPreviewBegan: @MainActor (KeyDefinition, String) -> Void
    let onPreviewEnded: @MainActor (String) -> Void
    let onPreviewVariant: @MainActor (String) -> Void
    let onShiftPressBegan: @MainActor () -> Void
    let onShiftPressEnded: @MainActor () -> Void
    let onSpacePressBegan: @MainActor () -> Void
    let onSpaceLongPress: @MainActor () -> Void
    let onSpaceDragChanged: @MainActor (CGSize) -> Void
    let onSpacePressEnded: @MainActor () -> Void
    let onBackspaceRepeatBegan: @MainActor () -> Void
    let onBackspaceRepeat: @MainActor (Bool) -> Void

    func makeUIView(context: Context) -> MultitouchKeyGridView {
        let view = MultitouchKeyGridView()
        view.isMultipleTouchEnabled = true
        view.backgroundColor = .clear
        view.isOpaque = false
        apply(to: view)
        return view
    }

    func updateUIView(_ uiView: MultitouchKeyGridView, context: Context) {
        apply(to: uiView)
    }

    private func apply(to view: MultitouchKeyGridView) {
        view.longPressVariantLabel = longPressVariantLabel
        view.onKey = onKey
        view.onKeyLongPress = onKeyLongPress
        view.onGlobeLongPress = onGlobeLongPress
        view.onPreviewBegan = onPreviewBegan
        view.onPreviewEnded = onPreviewEnded
        view.onPreviewVariant = onPreviewVariant
        view.onShiftPressBegan = onShiftPressBegan
        view.onShiftPressEnded = onShiftPressEnded
        view.onSpacePressBegan = onSpacePressBegan
        view.onSpaceLongPress = onSpaceLongPress
        view.onSpaceDragChanged = onSpaceDragChanged
        view.onSpacePressEnded = onSpacePressEnded
        view.onBackspaceRepeatBegan = onBackspaceRepeatBegan
        view.onBackspaceRepeat = onBackspaceRepeat
        view.update(rows: rows, geometry: geometry, colorScheme: colorScheme)
    }
}

@MainActor
final class MultitouchKeyGridView: UIView {
    private struct KeyFrame {
        let key: KeyDefinition
        let rect: CGRect
        let rowIndex: Int
        let keyIndex: Int
    }

    @MainActor
    private final class ActiveTouch {
        let id: ObjectIdentifier
        let key: KeyDefinition
        let frame: CGRect
        let previewID: String
        let startLocation: CGPoint
        let startTime: Date
        var commitSeq: Int?
        var variantLabel: String?
        var didLongPress = false
        var committedOnRollover = false
        var committedOnDown = false
        var highlightView: UIView?
        var longPressTask: Task<Void, Never>?

        init(
            id: ObjectIdentifier,
            key: KeyDefinition,
            frame: CGRect,
            previewID: String,
            startLocation: CGPoint,
            startTime: Date
        ) {
            self.id = id
            self.key = key
            self.frame = frame
            self.previewID = previewID
            self.startLocation = startLocation
            self.startTime = startTime
        }
    }

    private static let longPressDelayMilliseconds = 400
    private static let spaceLongPressDelayMilliseconds = 350
    private static let backspaceLongPressDelayMilliseconds = 350
    private static let backspaceRepeatIntervalMilliseconds = 80
    private static let backspaceAccelerationDelay: TimeInterval = 1.2
    private static let pressCornerRadius: CGFloat = 8.5

    private var rows: [[KeyDefinition]] = []
    private var geometry = KeyGridGeometry()
    private var colorScheme: ColorScheme = .light

    var longPressVariantLabel: @MainActor (KeyDefinition) -> String? = { _ in nil }
    var onKey: @MainActor (KeyDefinition) -> Void = { _ in }
    var onKeyLongPress: @MainActor (KeyDefinition) -> Void = { _ in }
    var onGlobeLongPress: @MainActor () -> Void = {}
    var onPreviewBegan: @MainActor (KeyDefinition, String) -> Void = { _, _ in }
    var onPreviewEnded: @MainActor (String) -> Void = { _ in }
    var onPreviewVariant: @MainActor (String) -> Void = { _ in }
    var onShiftPressBegan: @MainActor () -> Void = {}
    var onShiftPressEnded: @MainActor () -> Void = {}
    var onSpacePressBegan: @MainActor () -> Void = {}
    var onSpaceLongPress: @MainActor () -> Void = {}
    var onSpaceDragChanged: @MainActor (CGSize) -> Void = { _ in }
    var onSpacePressEnded: @MainActor () -> Void = {}
    var onBackspaceRepeatBegan: @MainActor () -> Void = {}
    var onBackspaceRepeat: @MainActor (Bool) -> Void = { _ in }

    private var activeTouches: [ObjectIdentifier: ActiveTouch] = [:]
    private var keyFrames: [KeyFrame] = []
    private var layoutSize: CGSize = .zero
    private var commitCounter = 0

    @MainActor
    private static let pressFeedback = UIImpactFeedbackGenerator(style: .light)

    static func prepareFeedback() {
        pressFeedback.prepare()
    }

    func update(
        rows newRows: [[KeyDefinition]],
        geometry newGeometry: KeyGridGeometry,
        colorScheme newColorScheme: ColorScheme
    ) {
        // Label-only changes (shift, caps, return title) must not drop held touches.
        // Only a geometry change, such as rotation or a different key count, cancels them.
        let structureChanged = newGeometry != geometry || !Self.sameStructure(rows, newRows)
        if structureChanged {
            cancelAllTouches()
            rows = newRows
            geometry = newGeometry
            rebuildKeyFrames()
        } else if newRows != rows {
            rows = newRows
            rebuildKeyFrames()
        }
        if newColorScheme != colorScheme {
            colorScheme = newColorScheme
            updateHighlightColors()
        }
        if keyFrames.isEmpty && !rows.isEmpty {
            rebuildKeyFrames()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if layoutSize != bounds.size {
            cancelAllTouches()
            rebuildKeyFrames()
        }
    }


    private static func sameStructure(_ lhs: [[KeyDefinition]], _ rhs: [[KeyDefinition]]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (left, right) in zip(lhs, rhs) {
            guard left.count == right.count else { return false }
            for (a, b) in zip(left, right) {
                if a.kind != b.kind || a.widthMultiplier != b.widthMultiplier {
                    return false
                }
            }
        }
        return true
    }

    private func rebuildKeyFrames() {
        layoutSize = bounds.size
        let width = bounds.width
        let horizontalPadding = geometry.horizontalPadding
        let rowWidth = max(width - horizontalPadding * 2, 0)
        var frames: [KeyFrame] = []

        for (rowIndex, row) in rows.enumerated() {
            guard !row.isEmpty else { continue }
            let geometryFrames = KeyboardRowGeometry.frames(
                rowWidth: Double(rowWidth),
                horizontalGap: Double(geometry.horizontalGap),
                keys: row.map(\.rowGeometryDescriptor)
            )
            let y = geometry.topInset
                + CGFloat(rowIndex) * (geometry.rowHeight + geometry.verticalGap)

            for (keyIndex, key) in row.enumerated() {
                guard geometryFrames.indices.contains(keyIndex) else { continue }
                let geometryFrame = geometryFrames[keyIndex]
                let rect = CGRect(
                    x: horizontalPadding + CGFloat(geometryFrame.x),
                    y: y,
                    width: CGFloat(geometryFrame.width),
                    height: geometry.rowHeight
                )
                frames.append(KeyFrame(
                    key: key,
                    rect: rect,
                    rowIndex: rowIndex,
                    keyIndex: keyIndex
                ))
            }
        }

        keyFrames = frames
    }

    private func ensureLayout() {
        if layoutSize != bounds.size || keyFrames.isEmpty {
            rebuildKeyFrames()
        }
    }

    private func keyFrame(at point: CGPoint) -> KeyFrame? {
        ensureLayout()
        if let exact = keyFrames.first(where: { $0.rect.contains(point) }) {
            return exact
        }
        guard !keyFrames.isEmpty else { return nil }

        let rowsByIndex = Dictionary(grouping: keyFrames, by: { $0.rowIndex })
        var nearestRowFrames: [KeyFrame]?
        var nearestRowDistance = CGFloat.greatestFiniteMagnitude

        for frames in rowsByIndex.values {
            guard let first = frames.first, let last = frames.last else { continue }
            let minY = first.rect.minY
            let maxY = last.rect.maxY
            let distance: CGFloat
            if point.y < minY {
                distance = minY - point.y
            } else if point.y > maxY {
                distance = point.y - maxY
            } else {
                distance = 0
            }
            if distance < nearestRowDistance {
                nearestRowDistance = distance
                nearestRowFrames = frames
            }
        }

        guard let rowFrames = nearestRowFrames else { return nil }
        var nearestFrame = rowFrames[0]
        var nearestHorizontalDistance = CGFloat.greatestFiniteMagnitude
        for frame in rowFrames {
            let distance: CGFloat
            if point.x < frame.rect.minX {
                distance = frame.rect.minX - point.x
            } else if point.x > frame.rect.maxX {
                distance = point.x - frame.rect.maxX
            } else {
                distance = 0
            }
            if distance < nearestHorizontalDistance {
                nearestHorizontalDistance = distance
                nearestFrame = frame
            }
        }
        return nearestFrame
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        ensureLayout()
        // A Set has no order. If two fingers land in the same event, commit in
        // touch-down time order so rollover matches the order the fingers hit.
        let ordered = touches.sorted { $0.timestamp < $1.timestamp }
        for touch in ordered {
            let id = ObjectIdentifier(touch)
            guard activeTouches[id] == nil else { continue }
            let location = touch.location(in: self)
            guard let frame = keyFrame(at: location) else { continue }

            let state = ActiveTouch(
                id: id,
                key: frame.key,
                frame: frame.rect,
                previewID: "\(frame.rowIndex)-\(frame.keyIndex)",
                startLocation: location,
                startTime: Date()
            )
            // Commit earlier held space/backspace/return before this finger,
            // including when both landed in the same event.
            commitHeldReleaseKeys()
            activeTouches[id] = state
            addHighlight(for: state)
            performPressDownFeedback()
            beginTouch(state)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            guard let state = activeTouches[id] else { continue }
            guard state.key.kind == .space else { continue }
            let location = touch.location(in: self)
            let translation = CGSize(
                width: location.x - state.startLocation.x,
                height: location.y - state.startLocation.y
            )
            onSpaceDragChanged(translation)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            guard let state = activeTouches.removeValue(forKey: id) else { continue }
            finishTouch(state, cancelled: false)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            guard let state = activeTouches.removeValue(forKey: id) else { continue }
            finishTouch(state, cancelled: true)
        }
    }


    /// Space and return commit on release. If another finger lands while one of them
    /// is still held, commit it first so rollover keeps the order the fingers went down.
    /// Keys already committed on touch-down (characters, shift, backspace) are not
    /// re-committed here, but a held backspace still cancels its pending long press.
    private func commitHeldReleaseKeys() {
        let pending = activeTouches.values.filter { state in
            guard !state.didLongPress, !state.committedOnRollover else { return false }
            switch state.key.kind {
            case .space, .backspace, .returnKey:
                return true
            case .character, .shift, .globe, .modeSwitch:
                return false
            }
        }.sorted { $0.startTime < $1.startTime }

        for state in pending {
            state.committedOnRollover = true
            state.longPressTask?.cancel()
            state.longPressTask = nil
            if state.committedOnDown {
                continue
            }
            if state.key.kind == .space {
                onSpacePressEnded()
            }
            onKey(state.key)
            bumpCommit()
        }
    }

    private func beginTouch(_ state: ActiveTouch) {
        switch state.key.kind {
        case .character:
            onPreviewBegan(state.key, state.previewID)
            commitCounter &+= 1
            state.commitSeq = commitCounter
            onKey(state.key)
            guard isActive(state) else { return }
            if let variant = longPressVariantLabel(state.key) {
                state.variantLabel = variant
                scheduleCharacterLongPress(state)
            }
        case .shift:
            commitCounter &+= 1
            onShiftPressBegan()
            onKey(state.key)
        case .backspace:
            if KeyCommitPolicy.commitPhase(for: state.key.kind.commitRole) == .down {
                state.committedOnDown = true
                bumpCommit()
                onKey(state.key)
                guard isActive(state) else { return }
            }
            scheduleBackspaceLongPress(state)
        case .space:
            onSpacePressBegan()
            guard isActive(state) else { return }
            scheduleSpaceLongPress(state)
        case .globe:
            scheduleGlobeLongPress(state)
        case .modeSwitch, .returnKey:
            break
        }
    }

    private func finishTouch(_ state: ActiveTouch, cancelled: Bool) {
        state.longPressTask?.cancel()
        state.longPressTask = nil
        removeHighlight(for: state)

        switch state.key.kind {
        case .character:
            onPreviewEnded(state.previewID)
        case .space:
            onSpacePressEnded()
            if !cancelled && !state.didLongPress && !state.committedOnRollover {
                onKey(state.key)
                bumpCommit()
            }
        case .shift:
            onShiftPressEnded()
        case .backspace, .modeSwitch, .globe, .returnKey:
            let commitPhase = KeyCommitPolicy.commitPhase(for: state.key.kind.commitRole)
            if commitPhase == .up,
               !cancelled,
               !state.didLongPress,
               !state.committedOnRollover,
               !state.committedOnDown {
                onKey(state.key)
                bumpCommit()
            }
        }
    }

    private func isActive(_ state: ActiveTouch) -> Bool {
        activeTouches[state.id] === state
    }

    private func bumpCommit() {
        commitCounter &+= 1
    }

    private func scheduleCharacterLongPress(_ state: ActiveTouch) {
        state.longPressTask?.cancel()
        state.longPressTask = Task { @MainActor [weak self, weak state] in
            try? await Task.sleep(for: .milliseconds(Self.longPressDelayMilliseconds))
            guard !Task.isCancelled, let self, let state, self.isActive(state) else { return }
            guard self.commitCounter == state.commitSeq,
                  let variant = state.variantLabel else { return }
            state.didLongPress = true
            self.onPreviewVariant(variant)
            self.onKeyLongPress(state.key)
            self.bumpCommit()
        }
    }

    private func scheduleBackspaceLongPress(_ state: ActiveTouch) {
        state.longPressTask?.cancel()
        state.longPressTask = Task { @MainActor [weak self, weak state] in
            try? await Task.sleep(for: .milliseconds(Self.backspaceLongPressDelayMilliseconds))
            guard !Task.isCancelled, let self, let state, self.isActive(state) else { return }
            state.didLongPress = true
            self.onBackspaceRepeatBegan()
            self.onBackspaceRepeat(false)
            self.bumpCommit()

            var accelerated = false
            while !Task.isCancelled {
                try? await Task.sleep(
                    for: .milliseconds(Self.backspaceRepeatIntervalMilliseconds)
                )
                guard !Task.isCancelled, self.isActive(state) else { return }
                if !accelerated,
                   Date().timeIntervalSince(state.startTime) >= Self.backspaceAccelerationDelay {
                    accelerated = true
                }
                self.onBackspaceRepeat(accelerated)
                self.bumpCommit()
            }
        }
    }

    private func scheduleSpaceLongPress(_ state: ActiveTouch) {
        state.longPressTask?.cancel()
        state.longPressTask = Task { @MainActor [weak self, weak state] in
            try? await Task.sleep(for: .milliseconds(Self.spaceLongPressDelayMilliseconds))
            guard !Task.isCancelled, let self, let state, self.isActive(state) else { return }
            state.didLongPress = true
            self.onSpaceLongPress()
        }
    }

    private func scheduleGlobeLongPress(_ state: ActiveTouch) {
        state.longPressTask?.cancel()
        state.longPressTask = Task { @MainActor [weak self, weak state] in
            try? await Task.sleep(for: .milliseconds(Self.longPressDelayMilliseconds))
            guard !Task.isCancelled, let self, let state, self.isActive(state) else { return }
            state.didLongPress = true
            self.onGlobeLongPress()
        }
    }

    private func cancelAllTouches() {
        guard !activeTouches.isEmpty else { return }
        let states = Array(activeTouches.values)
        activeTouches.removeAll()
        for state in states {
            state.longPressTask?.cancel()
            state.longPressTask = nil
            removeHighlight(for: state)
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            for state in states {
                switch state.key.kind {
                case .character:
                    self.onPreviewEnded(state.previewID)
                case .space:
                    self.onSpacePressEnded()
                case .shift:
                    self.onShiftPressEnded()
                case .backspace, .modeSwitch, .globe, .returnKey:
                    break
                }
            }
        }
    }

    private func addHighlight(for state: ActiveTouch) {
        let highlight = UIView(frame: state.frame)
        highlight.backgroundColor = highlightColor
        highlight.layer.cornerRadius = Self.pressCornerRadius
        highlight.layer.cornerCurve = .continuous
        highlight.isUserInteractionEnabled = false
        addSubview(highlight)
        state.highlightView = highlight
    }

    private func removeHighlight(for state: ActiveTouch) {
        state.highlightView?.removeFromSuperview()
        state.highlightView = nil
    }

    private var highlightColor: UIColor {
        if colorScheme == .dark {
            return UIColor.white.withAlphaComponent(0.12)
        }
        return UIColor.black.withAlphaComponent(0.08)
    }

    private func updateHighlightColors() {
        let color = highlightColor
        for state in activeTouches.values {
            state.highlightView?.backgroundColor = color
        }
    }

    private func performPressDownFeedback() {
        Self.pressFeedback.impactOccurred()
        Self.pressFeedback.prepare()
        UIDevice.current.playInputClick()
    }
}

private extension KeyKind {
    var commitRole: KeyCommitPolicy.KeyRole {
        switch self {
        case .character:
            return .character
        case .shift:
            return .shift
        case .backspace:
            return .backspace
        case .modeSwitch:
            return .modeSwitch
        case .globe:
            return .globe
        case .space:
            return .space
        case .returnKey:
            return .returnKey
        }
    }
}
