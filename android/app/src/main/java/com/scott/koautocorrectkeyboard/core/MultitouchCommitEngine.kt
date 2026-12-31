package com.scott.koautocorrectkeyboard.core

interface Cancellable {
    fun cancel()
}

interface KeyTimer {
    fun schedule(delayMs: Long, block: () -> Unit): Cancellable
}

interface KeyGridListener {
    fun onKey(key: KeyDefinition)
    fun onKeyLongPress(key: KeyDefinition)
    fun onPreviewBegan(key: KeyDefinition, previewId: String)
    fun onPreviewEnded(previewId: String)
    fun onPreviewVariant(label: String)
    fun onShiftPressBegan()
    fun onShiftPressEnded()
    fun onSpacePressBegan()
    fun onSpaceLongPress()
    fun onSpaceDrag(translationXPx: Float)
    fun onSpacePressEnded()
    fun onBackspaceRepeatBegan()
    fun onBackspaceRepeat(accelerated: Boolean)
    fun onPressFeedback()
}

class MultitouchCommitEngine(
    private val timer: KeyTimer,
    private val clock: () -> Long,
    private val longPressVariant: (KeyDefinition) -> String?,
    private val listener: KeyGridListener
) {
    private class ActiveTouch(
        val key: KeyDefinition,
        val previewId: String,
        val startX: Float,
        val startY: Float,
        val startTime: Long
    ) {
        var commitSeq: Int? = null
        var variantLabel: String? = null
        var didLongPress: Boolean = false
        var committedOnRollover: Boolean = false
        var committedOnDown: Boolean = false
        var pending: Cancellable? = null
    }

    private val activeTouches = LinkedHashMap<Int, ActiveTouch>()
    private var commitCounter: Int = 0

    val activePointerCount: Int
        get() = activeTouches.size

    val activeKeyIds: Set<String>
        get() {
            if (activeTouches.isEmpty()) return emptySet()
            val ids = LinkedHashSet<String>(activeTouches.size)
            for (touch in activeTouches.values) ids.add(touch.previewId)
            return ids
        }

    fun pointerDown(pointerId: Int, gridKey: GridKey, x: Float, y: Float) {
        if (activeTouches.containsKey(pointerId)) return

        commitHeldReleaseKeys()

        val touch = ActiveTouch(
            key = gridKey.key,
            previewId = gridKey.id,
            startX = x,
            startY = y,
            startTime = clock()
        )
        activeTouches[pointerId] = touch
        listener.onPressFeedback()
        if (!isActive(touch)) return
        beginTouch(touch)
    }

    fun pointerMove(pointerId: Int, x: Float, y: Float) {
        val touch = activeTouches[pointerId] ?: return
        if (touch.key.kind != KeyKind.SPACE) return
        listener.onSpaceDrag(x - touch.startX)
    }

    fun pointerUp(pointerId: Int) {
        val touch = activeTouches.remove(pointerId) ?: return
        finishTouch(touch, cancelled = false)
    }

    fun cancelAll() {
        if (activeTouches.isEmpty()) return
        val states = activeTouches.values.toList()
        activeTouches.clear()
        for (state in states) {
            state.pending?.cancel()
            state.pending = null
        }
        for (state in states) {
            when (state.key.kind) {
                KeyKind.CHARACTER -> listener.onPreviewEnded(state.previewId)
                KeyKind.SPACE -> listener.onSpacePressEnded()
                KeyKind.SHIFT -> listener.onShiftPressEnded()
                KeyKind.BACKSPACE, KeyKind.MODE_SWITCH, KeyKind.LANGUAGE, KeyKind.RETURN -> Unit
            }
        }
    }

    private fun commitHeldReleaseKeys() {
        val pending = activeTouches.values
            .filter { state ->
                if (state.didLongPress || state.committedOnRollover) return@filter false
                when (state.key.kind) {
                    KeyKind.SPACE, KeyKind.BACKSPACE, KeyKind.RETURN -> true
                    KeyKind.CHARACTER, KeyKind.SHIFT, KeyKind.MODE_SWITCH, KeyKind.LANGUAGE -> false
                }
            }
            .sortedBy { it.startTime }

        for (state in pending) {
            state.committedOnRollover = true
            state.pending?.cancel()
            state.pending = null
            if (state.committedOnDown) continue
            if (state.key.kind == KeyKind.SPACE) {
                listener.onSpacePressEnded()
            }
            listener.onKey(state.key)
            bumpCommit()
        }
    }

    private fun beginTouch(touch: ActiveTouch) {
        when (touch.key.kind) {
            KeyKind.CHARACTER -> {
                listener.onPreviewBegan(touch.key, touch.previewId)
                if (!isActive(touch)) return
                bumpCommit()
                touch.commitSeq = commitCounter
                listener.onKey(touch.key)
                if (!isActive(touch)) return
                val variant = longPressVariant(touch.key)
                if (variant != null) {
                    touch.variantLabel = variant
                    scheduleCharacterLongPress(touch)
                }
            }
            KeyKind.SHIFT -> {
                bumpCommit()
                listener.onShiftPressBegan()
                if (!isActive(touch)) return
                listener.onKey(touch.key)
            }
            KeyKind.BACKSPACE -> {
                if (KeyCommitPolicy.commitPhase(touch.key.kind) == KeyCommitPhase.DOWN) {
                    touch.committedOnDown = true
                    bumpCommit()
                    listener.onKey(touch.key)
                    if (!isActive(touch)) return
                }
                scheduleBackspaceLongPress(touch)
            }
            KeyKind.SPACE -> {
                listener.onSpacePressBegan()
                if (!isActive(touch)) return
                scheduleSpaceLongPress(touch)
            }
            KeyKind.MODE_SWITCH, KeyKind.LANGUAGE, KeyKind.RETURN -> Unit
        }
    }

    private fun finishTouch(touch: ActiveTouch, cancelled: Boolean) {
        touch.pending?.cancel()
        touch.pending = null

        when (touch.key.kind) {
            KeyKind.CHARACTER -> listener.onPreviewEnded(touch.previewId)
            KeyKind.SPACE -> {
                listener.onSpacePressEnded()
                if (!cancelled && !touch.didLongPress && !touch.committedOnRollover) {
                    listener.onKey(touch.key)
                    bumpCommit()
                }
            }
            KeyKind.SHIFT -> listener.onShiftPressEnded()
            KeyKind.BACKSPACE, KeyKind.MODE_SWITCH, KeyKind.LANGUAGE, KeyKind.RETURN -> {
                if (KeyCommitPolicy.commitPhase(touch.key.kind) == KeyCommitPhase.UP &&
                    !cancelled &&
                    !touch.didLongPress &&
                    !touch.committedOnRollover &&
                    !touch.committedOnDown
                ) {
                    listener.onKey(touch.key)
                    bumpCommit()
                }
            }
        }
    }

    private fun isActive(touch: ActiveTouch): Boolean =
        activeTouches.values.any { it === touch }

    private fun bumpCommit() {
        commitCounter += 1
    }

    private fun scheduleCharacterLongPress(touch: ActiveTouch) {
        touch.pending?.cancel()
        touch.pending = timer.schedule(LONG_PRESS_MS) {
            if (!isActive(touch)) return@schedule
            if (commitCounter != touch.commitSeq) return@schedule
            val variant = touch.variantLabel ?: return@schedule
            touch.didLongPress = true
            touch.pending = null
            listener.onPreviewVariant(variant)
            if (!isActive(touch)) return@schedule
            listener.onKeyLongPress(touch.key)
            bumpCommit()
        }
    }

    private fun scheduleBackspaceLongPress(touch: ActiveTouch) {
        touch.pending?.cancel()
        touch.pending = timer.schedule(BACKSPACE_LONG_PRESS_MS) {
            if (!isActive(touch)) return@schedule
            touch.didLongPress = true
            listener.onBackspaceRepeatBegan()
            if (!isActive(touch)) return@schedule
            listener.onBackspaceRepeat(false)
            bumpCommit()
            if (!isActive(touch)) return@schedule
            scheduleBackspaceRepeat(touch, accelerated = false)
        }
    }

    private fun scheduleBackspaceRepeat(touch: ActiveTouch, accelerated: Boolean) {
        touch.pending?.cancel()
        touch.pending = timer.schedule(BACKSPACE_REPEAT_MS) {
            if (!isActive(touch)) return@schedule
            val isAccelerated = accelerated ||
                clock() - touch.startTime >= BACKSPACE_ACCELERATION_MS
            listener.onBackspaceRepeat(isAccelerated)
            bumpCommit()
            if (!isActive(touch)) return@schedule
            scheduleBackspaceRepeat(touch, isAccelerated)
        }
    }

    private fun scheduleSpaceLongPress(touch: ActiveTouch) {
        touch.pending?.cancel()
        touch.pending = timer.schedule(SPACE_LONG_PRESS_MS) {
            if (!isActive(touch)) return@schedule
            touch.didLongPress = true
            touch.pending = null
            listener.onSpaceLongPress()
        }
    }

    companion object {
        const val LONG_PRESS_MS = 400L
        const val SPACE_LONG_PRESS_MS = 350L
        const val BACKSPACE_LONG_PRESS_MS = 350L
        const val BACKSPACE_REPEAT_MS = 80L
        const val BACKSPACE_ACCELERATION_MS = 1200L
    }
}
