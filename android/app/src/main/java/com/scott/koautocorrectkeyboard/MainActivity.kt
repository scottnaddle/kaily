package com.scott.koautocorrectkeyboard

import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.text.Editable
import android.text.InputType
import android.text.Layout
import android.text.SpannableString
import android.text.Spanned
import android.text.TextWatcher
import android.text.style.ForegroundColorSpan
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import androidx.core.view.WindowCompat
import androidx.core.widget.TextViewCompat
import com.google.android.material.button.MaterialButton
import com.google.android.material.button.MaterialButtonToggleGroup
import com.google.android.material.chip.Chip
import com.google.android.material.chip.ChipGroup
import com.google.android.material.progressindicator.LinearProgressIndicator
import com.google.android.material.switchmaterial.SwitchMaterial
import com.google.android.material.tabs.TabLayout
import com.scott.koautocorrectkeyboard.core.AutoAssistMode
import com.scott.koautocorrectkeyboard.core.CorrectionProvider
import com.scott.koautocorrectkeyboard.core.HttpURLConnectionTransport
import com.scott.koautocorrectkeyboard.core.KeyboardSettingsPresentation
import com.scott.koautocorrectkeyboard.core.ManagedSubscriptionClient
import com.scott.koautocorrectkeyboard.core.ManagedSubscriptionPlan
import com.scott.koautocorrectkeyboard.core.ManagedSubscriptionStatus
import com.scott.koautocorrectkeyboard.core.ManagedUsageSnapshot
import com.scott.koautocorrectkeyboard.core.SentenceCorrectorFactory
import com.scott.koautocorrectkeyboard.core.TranslationLanguage
import com.scott.koautocorrectkeyboard.ime.ChromeMotion
import com.scott.koautocorrectkeyboard.settings.CompanionInsets
import com.scott.koautocorrectkeyboard.settings.CompanionPalette
import com.scott.koautocorrectkeyboard.settings.MaxWidthLinearLayout
import com.scott.koautocorrectkeyboard.settings.SettingsRepository
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : AppCompatActivity() {
    private lateinit var repository: SettingsRepository
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val subscriptionClient: ManagedSubscriptionClient by lazy {
        ManagedSubscriptionClient(repository, HttpURLConnectionTransport())
    }

    private lateinit var palette: CompanionPalette
    private var updatingUi = false
    private var restoringState = false

    private var setupView: View? = null
    private var settingsView: View? = null
    private var playgroundView: View? = null
    private var playgroundInput: EditText? = null

    private val engineChips = linkedMapOf<CorrectionProvider, Chip>()
    private var keyStatusView: TextView? = null
    private var keySectionTitle: TextView? = null
    private var keyCardView: View? = null
    private var apiKeyInput: EditText? = null
    private var keyMessageView: TextView? = null
    private var modelInput: EditText? = null
    private var chipGroup: ChipGroup? = null
    private var punctuationSwitch: SwitchMaterial? = null
    private var returnSwitch: SwitchMaterial? = null
    private var debounceInput: EditText? = null
    private var testButton: MaterialButton? = null
    private var testResultView: TextView? = null

    private val autoModeButtons = linkedMapOf<AutoAssistMode, MaterialButton>()
    private val languageChips = linkedMapOf<TranslationLanguage, Chip>()
    private var languageChipGroup: ChipGroup? = null

    private var usageSnapshot: ManagedUsageSnapshot? = null
    private var subscriptionMessage: String? = null
    private var isStartingTrial = false
    private var isRefreshingUsage = false
    private var isPurchasing = false
    private var showManualTokenFallback = false

    private var subscriptionBadgeView: TextView? = null
    private var usageBlock: LinearLayout? = null
    private var dailyUsageValue: TextView? = null
    private var monthlyUsageValue: TextView? = null
    private var dailyProgress: LinearProgressIndicator? = null
    private var monthlyProgress: LinearProgressIndicator? = null
    private var trialButton: BusyAction? = null
    private var monthlyButton: BusyAction? = null
    private var yearlyButton: BusyAction? = null
    private var restoreButton: BusyAction? = null
    private var refreshUsageButton: BusyAction? = null
    private var manualTokenHeader: LinearLayout? = null
    private var manualTokenChevron: TextView? = null
    private var manualTokenContainer: LinearLayout? = null
    private var manualTokenStatusView: TextView? = null
    private var proxyBaseUrlInput: EditText? = null
    private var proxyTokenInput: EditText? = null
    private var subscriptionMessageView: TextView? = null

    private class BusyAction(
        val root: FrameLayout,
        val button: MaterialButton,
        val progress: ProgressBar
    ) {
        fun setBusy(busy: Boolean) {
            button.isEnabled = !busy
            progress.visibility = if (busy) View.VISIBLE else View.INVISIBLE
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        palette = CompanionPalette.from(this)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        @Suppress("DEPRECATION")
        window.statusBarColor = Color.TRANSPARENT
        @Suppress("DEPRECATION")
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
        }
        repository = SettingsRepository(this)
        usageSnapshot = repository.loadManagedUsageSnapshot()

        val root = LinearLayout(this).apply {
            id = R.id.companion_root
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(palette.background)
        }

        val tabLayout = TabLayout(this).apply {
            id = R.id.companion_tabs
            addTab(newTab().setText("설정 안내"))
            addTab(newTab().setText("AI 설정"))
            addTab(newTab().setText("테스트"))
            tabMode = TabLayout.MODE_FIXED
            tabGravity = TabLayout.GRAVITY_FILL
            setBackgroundColor(palette.surface)
            setTabTextColors(palette.secondaryText, palette.accent)
            setSelectedTabIndicatorColor(palette.accent)
            tabRippleColor = ColorStateList.valueOf(withAlpha(palette.accent, 0.12f))
        }

        val divider = View(this).apply {
            setBackgroundColor(palette.divider)
        }

        val content = FrameLayout(this)
        setupView = buildSetupView()
        settingsView = buildSettingsView()
        playgroundView = buildPlaygroundView()

        content.addView(
            setupView,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )
        content.addView(
            settingsView,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )
        content.addView(
            playgroundView,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )

        root.addView(
            tabLayout,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )
        root.addView(
            divider,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                dp(1)
            )
        )
        root.addView(
            content,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
        )

        CompanionInsets.install(root) { imeBottom, _ ->
            if (imeBottom > 0) {
                scrollFocusedIntoView()
            }
        }

        setContentView(root)
        val dark = CompanionPalette.isDark(this)
        WindowCompat.getInsetsController(window, root).apply {
            isAppearanceLightStatusBars = !dark
            isAppearanceLightNavigationBars = !dark
        }

        tabLayout.addOnTabSelectedListener(object : TabLayout.OnTabSelectedListener {
            override fun onTabSelected(tab: TabLayout.Tab?) {
                activateTab(tab?.position ?: 0, focusPlayground = !restoringState)
            }

            override fun onTabUnselected(tab: TabLayout.Tab?) = Unit
            override fun onTabReselected(tab: TabLayout.Tab?) = Unit
        })

        val initialTab = savedInstanceState?.getInt(KEY_SELECTED_TAB, 0) ?: 0
        restoringState = true
        tabLayout.getTabAt(initialTab)?.select()
        restoringState = false
        activateTab(initialTab, focusPlayground = false)
        refreshSettingsUi()
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putInt(KEY_SELECTED_TAB, companionTabLayout()?.selectedTabPosition ?: 0)
    }

    private fun companionTabLayout(): TabLayout? =
        findViewById(R.id.companion_tabs)

    private fun activateTab(position: Int, focusPlayground: Boolean) {
        when (position) {
            0 -> showTab(setupView)
            1 -> {
                refreshSettingsUi()
                showTab(settingsView)
            }
            2 -> {
                showTab(playgroundView)
                if (focusPlayground) {
                    playgroundInput?.requestFocus()
                }
            }
            else -> showTab(setupView)
        }
    }

    private fun scrollFocusedIntoView() {
        val focused = currentFocus ?: return
        focused.post {
            var parent = focused.parent
            while (parent != null && parent !is ScrollView) {
                parent = parent.parent
            }
            val scroll = parent as? ScrollView ?: return@post
            val content = scroll.getChildAt(0) ?: return@post
            var top = 0
            var current: View? = focused
            while (current != null && current !== content) {
                top += current.top
                current = current.parent as? View
            }
            val viewportBottom = scroll.height - scroll.paddingBottom
            val focusedBottom = top + focused.height
            val margin = dp(16)
            if (focusedBottom + margin > scroll.scrollY + viewportBottom) {
                scroll.scrollTo(0, focusedBottom + margin - viewportBottom)
            } else if (top < scroll.scrollY) {
                scroll.scrollTo(0, (top - margin).coerceAtLeast(0))
            }
        }
    }

    override fun onResume() {
        super.onResume()
        usageSnapshot = repository.loadManagedUsageSnapshot()
        renderSubscriptionUi()
        if (repository.getProxyToken() != null) {
            refreshUsageSilently()
        }
        if (settingsView?.visibility == View.VISIBLE) {
            refreshSettingsUi()
        }
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }

    private fun showTab(view: View?) {
        setupView?.visibility = if (view === setupView) View.VISIBLE else View.GONE
        settingsView?.visibility = if (view === settingsView) View.VISIBLE else View.GONE
        playgroundView?.visibility = if (view === playgroundView) View.VISIBLE else View.GONE
    }

    private fun dp(value: Int): Int =
        TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value.toFloat(),
            resources.displayMetrics
        ).toInt()

    private fun sp(value: Float): Int =
        TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_SP,
            value,
            resources.displayMetrics
        ).toInt()

    private fun withAlpha(color: Int, alpha: Float): Int =
        Color.argb(
            (255f * alpha).toInt().coerceIn(0, 255),
            Color.red(color),
            Color.green(color),
            Color.blue(color)
        )

    private fun roundedDrawable(
        color: Int,
        radiusDp: Int,
        strokeColor: Int? = null,
        strokeDp: Int = 1
    ): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            setColor(color)
            cornerRadius = dp(radiusDp).toFloat()
            if (strokeColor != null) {
                setStroke(dp(strokeDp), strokeColor)
            }
        }
    }

    private fun fieldDrawable(radiusDp: Int = 8): GradientDrawable =
        roundedDrawable(palette.fieldBackground, radiusDp, palette.divider)

    private fun applyKoreanWrapping(view: TextView) {
        view.breakStrategy = Layout.BREAK_STRATEGY_HIGH_QUALITY
        view.hyphenationFrequency = Layout.HYPHENATION_FREQUENCY_NONE
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            view.lineBreakWordStyle =
                android.graphics.text.LineBreakConfig.LINE_BREAK_WORD_STYLE_PHRASE
        }
    }

    private fun sectionTitle(text: String): TextView {
        return TextView(this).apply {
            this.text = text
            textSize = 15f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(palette.primaryText)
            setPadding(0, dp(20), 0, dp(8))
            applyKoreanWrapping(this)
        }
    }

    private fun bodyText(text: String, color: Int = palette.secondaryText): TextView {
        return TextView(this).apply {
            this.text = text
            textSize = 13f
            setTextColor(color)
            setLineSpacing(dp(2).toFloat(), 1f)
            applyKoreanWrapping(this)
        }
    }

    private fun card(): LinearLayout {
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), dp(12), dp(14), dp(12))
            background = roundedDrawable(palette.surface, 12, palette.divider)
            elevation = dp(1).toFloat()
        }
    }

    private fun styleButton(button: MaterialButton, primary: Boolean) {
        button.apply {
            textSize = 13f
            isAllCaps = false
            insetTop = 0
            insetBottom = 0
            minHeight = dp(44)
            minWidth = 0
            minimumWidth = 0
            maxLines = 1
            isSingleLine = true
            setHorizontallyScrolling(false)
            cornerRadius = dp(10)
            if (primary) {
                backgroundTintList = ColorStateList.valueOf(palette.accent)
                setTextColor(palette.onAccent)
            } else {
                backgroundTintList = ColorStateList.valueOf(palette.secondaryButton)
                setTextColor(palette.onSecondaryButton)
            }
        }
    }

    private fun makeButton(
        label: String,
        primary: Boolean = false,
        onClick: () -> Unit
    ): MaterialButton {
        return MaterialButton(this).apply {
            text = label
            styleButton(this, primary)
            setOnClickListener { onClick() }
        }
    }

    private fun makeTextButton(
        label: String,
        onClick: () -> Unit
    ): MaterialButton {
        return MaterialButton(this).apply {
            text = label
            textSize = 13f
            isAllCaps = false
            insetTop = 0
            insetBottom = 0
            minHeight = dp(44)
            minWidth = 0
            minimumWidth = 0
            maxLines = 1
            isSingleLine = true
            setHorizontallyScrolling(false)
            setPadding(dp(12), 0, dp(12), 0)
            setTextColor(palette.accent)
            backgroundTintList = ColorStateList.valueOf(Color.TRANSPARENT)
            setOnClickListener { onClick() }
        }
    }

    private fun selectableChip(text: String, textSizeSp: Float): Chip {
        return Chip(this).apply {
            this.text = text
            textSize = textSizeSp
            isCheckable = true
            isCheckedIconVisible = false
            isClickable = true
            chipMinHeight = dp(36).toFloat()
            chipBackgroundColor = ColorStateList(
                arrayOf(
                    intArrayOf(android.R.attr.state_checked),
                    intArrayOf()
                ),
                intArrayOf(palette.accent, palette.secondaryButton)
            )
            setTextColor(
                ColorStateList(
                    arrayOf(
                        intArrayOf(android.R.attr.state_checked),
                        intArrayOf()
                    ),
                    intArrayOf(palette.onAccent, palette.onSecondaryButton)
                )
            )
            chipStrokeWidth = dp(1).toFloat()
            chipStrokeColor = ColorStateList.valueOf(palette.divider)
        }
    }

    private fun providerChipText(provider: CorrectionProvider, configured: Boolean): CharSequence {
        if (!configured) return provider.shortName
        val raw = "● ${provider.shortName}"
        return SpannableString(raw).apply {
            setSpan(
                ForegroundColorSpan(palette.success),
                0,
                1,
                Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
            )
        }
    }

    private fun buildBusyAction(
        title: String,
        primary: Boolean,
        onClick: () -> Unit
    ): BusyAction {
        val root = FrameLayout(this)
        val button = MaterialButton(this).apply {
            text = title
            styleButton(this, primary)
            setPadding(dp(36), 0, dp(36), 0)
            setOnClickListener { onClick() }
        }
        root.addView(
            button,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            )
        )
        val progress = ProgressBar(this, null, android.R.attr.progressBarStyleSmall).apply {
            indeterminateTintList = ColorStateList.valueOf(
                if (primary) palette.onAccent else palette.accent
            )
            visibility = View.INVISIBLE
        }
        root.addView(
            progress,
            FrameLayout.LayoutParams(dp(16), dp(16), Gravity.END or Gravity.CENTER_VERTICAL).apply {
                rightMargin = dp(12)
            }
        )
        return BusyAction(root, button, progress)
    }

    private fun addWithMargin(parent: LinearLayout, view: View, topMarginDp: Int) {
        parent.addView(
            view,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(topMarginDp), 0, 0) }
        )
    }

    private fun addCardWithSpacing(parent: LinearLayout, view: View, topMarginDp: Int = 10) {
        addWithMargin(parent, view, topMarginDp)
    }

    private fun companionScroll(id: Int, content: LinearLayout): ScrollView {
        val scroll = ScrollView(this).apply {
            this.id = id
            isFillViewport = false
        }
        scroll.addView(
            content,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            ).apply { gravity = Gravity.CENTER_HORIZONTAL }
        )
        return scroll
    }

    private fun buildSetupView(): View {
        val content = MaxWidthLinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(16), dp(16), dp(24))
        }
        val scroll = companionScroll(R.id.companion_tab_setup, content)

        val title = TextView(this).apply {
            text = "키보드 설정 안내"
            textSize = 22f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(palette.primaryText)
            applyKoreanWrapping(this)
        }
        content.addView(title)

        val subtitle = bodyText("KAILY 한글 교정 키보드를 Android에 추가하는 방법입니다.")
        content.addView(
            subtitle,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(6), 0, dp(8)) }
        )

        val steps = listOf(
            "키보드 설정 열기" to "설정에서 '키보드'를 검색하거나 설정 > 일반 > 키보드 목록 및 기본값에서 'KAILY'를 활성화합니다.",
            "키보드 선택" to "입력할 때 키보드 전환 버튼을 눌러 'KAILY'를 선택합니다.",
            "AI 설정" to "AI 설정 탭에서 Gemini, OpenAI, Claude API 키 또는 간편구독을 설정합니다.",
            "사용" to "문장 끝에 . ? ! 또는 엔터를 입력하면 자동으로 교정(또는 번역)됩니다. 키보드 상단의 ✨ AI를 탭하면 바로 교정, 길게 누르면 AI 편집기가 열립니다."
        )
        steps.forEachIndexed { index, (stepTitle, detail) ->
            val card = card()
            val titleRow = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
            }
            val number = TextView(this).apply {
                text = (index + 1).toString()
                textSize = 13f
                typeface = Typeface.DEFAULT_BOLD
                gravity = Gravity.CENTER
                includeFontPadding = false
                setTextColor(palette.onAccent)
                background = roundedDrawable(palette.accent, 10)
                minWidth = dp(26)
                minHeight = dp(26)
                setPadding(dp(6), dp(3), dp(6), dp(3))
            }
            titleRow.addView(
                number,
                LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                )
            )
            val stepTitleView = TextView(this).apply {
                text = stepTitle
                textSize = 14f
                typeface = Typeface.DEFAULT_BOLD
                setTextColor(palette.primaryText)
                setPadding(dp(10), 0, 0, 0)
                applyKoreanWrapping(this)
            }
            titleRow.addView(
                stepTitleView,
                LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            )
            card.addView(titleRow)
            val detailView = bodyText(detail)
            card.addView(
                detailView,
                LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply { setMargins(0, dp(6), 0, 0) }
            )
            addCardWithSpacing(content, card, 10)
        }

        val openSettingsButton = makeButton("키보드 설정 열기", primary = true) {
            startActivity(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS))
        }
        addCardWithSpacing(content, openSettingsButton, 16)

        val pickerButton = makeButton("키보드 선택") {
            val imm = getSystemService(InputMethodManager::class.java)
            imm?.showInputMethodPicker()
        }
        addCardWithSpacing(content, pickerButton, 8)

        val note = card()
        note.addView(sectionTitle("참고"))
        note.addView(bodyText("API 키는 Android Keystore로 암호화되어 기기에 저장됩니다. 교정을 사용하려면 인터넷 연결이 필요합니다."))
        addCardWithSpacing(content, note, 14)

        return scroll
    }

    private fun buildSettingsView(): View {
        val content = MaxWidthLinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(16), dp(16), dp(24))
        }
        val scroll = companionScroll(R.id.companion_tab_settings, content)

        content.addView(sectionTitle("교정 엔진 선택"))
        val engineGroup = ChipGroup(this).apply {
            isSingleSelection = true
            isSelectionRequired = true
        }
        CorrectionProvider.entries.forEach { provider ->
            val chip = selectableChip(provider.shortName, 13f).apply {
                setOnClickListener {
                    if (updatingUi) return@setOnClickListener
                    selectProvider(provider)
                }
            }
            engineChips[provider] = chip
            engineGroup.addView(chip)
        }
        content.addView(engineGroup)

        content.addView(sectionTitle("간편구독"))
        val subscriptionDescription = bodyText("무료는 개인 API 키를 사용합니다. 간편구독은 별도 키 없이 Gemini를 바로 사용할 수 있습니다.")
        content.addView(
            subscriptionDescription,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, 0, 0, dp(8)) }
        )
        addCardWithSpacing(content, buildSubscriptionCard(), 0)

        keySectionTitle = sectionTitle("API 키")
        content.addView(keySectionTitle)
        val keyCard = card()
        keyCardView = keyCard
        val keyStatus = bodyText("현재 키: 미설정", palette.secondaryText).apply {
            typeface = Typeface.MONOSPACE
        }
        keyStatusView = keyStatus
        keyCard.addView(keyStatus)

        val keyInput = EditText(this).apply {
            hint = "API 키 입력"
            textSize = 14f
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
            isSingleLine = true
            setPadding(dp(10), dp(8), dp(10), dp(8))
            background = fieldDrawable()
            setTextColor(palette.primaryText)
            setHintTextColor(palette.tertiaryText)
        }
        apiKeyInput = keyInput
        keyCard.addView(
            keyInput,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(8), 0, 0) }
        )

        val keyButtons = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
        }
        val saveButton = makeButton("저장", primary = true) { saveApiKey() }
        val deleteButton = makeButton("삭제") { deleteApiKey() }
        keyButtons.addView(
            saveButton,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                setMargins(0, dp(8), dp(4), 0)
            }
        )
        keyButtons.addView(
            deleteButton,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                setMargins(dp(4), dp(8), 0, 0)
            }
        )
        keyCard.addView(keyButtons)

        val keyMessage = bodyText("", palette.accent)
        keyMessageView = keyMessage
        keyCard.addView(
            keyMessage,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(4), 0, 0) }
        )
        addCardWithSpacing(content, keyCard, 0)

        content.addView(sectionTitle("모델"))
        val modelCard = card()
        val chips = ChipGroup(this).apply {
            isSingleSelection = true
        }
        chipGroup = chips
        modelCard.addView(chips)

        val modelEdit = EditText(this).apply {
            hint = "모델 이름"
            textSize = 14f
            typeface = Typeface.MONOSPACE
            inputType = InputType.TYPE_CLASS_TEXT
            isSingleLine = true
            setPadding(dp(10), dp(8), dp(10), dp(8))
            background = fieldDrawable()
            setTextColor(palette.primaryText)
            setHintTextColor(palette.tertiaryText)
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = Unit
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = Unit
                override fun afterTextChanged(s: Editable?) {
                    if (updatingUi) return
                    repository.setModelFor(repository.selectedProvider, s?.toString() ?: "")
                    updateChipStates()
                }
            })
        }
        modelInput = modelEdit
        modelCard.addView(
            modelEdit,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(8), 0, 0) }
        )
        addCardWithSpacing(content, modelCard, 0)

        content.addView(sectionTitle("자동 모드 설정"))
        val autoCard = card()

        val modeGroup = MaterialButtonToggleGroup(this).apply {
            isSingleSelection = true
            addOnButtonCheckedListener { _, checkedId, isChecked ->
                if (!isChecked || updatingUi) return@addOnButtonCheckedListener
                val mode = autoModeButtons.entries.firstOrNull { it.value.id == checkedId }?.key
                    ?: return@addOnButtonCheckedListener
                repository.autoAssistMode = mode
                refreshAutoModeUi()
            }
        }
        listOf(
            AutoAssistMode.CORRECT to "자동 교정",
            AutoAssistMode.TRANSLATE to "자동 번역",
            AutoAssistMode.OFF to "끔"
        ).forEach { (mode, label) ->
            val button = MaterialButton(
                this,
                null,
                com.google.android.material.R.attr.materialButtonOutlinedStyle
            ).apply {
                id = View.generateViewId()
                text = label
                textSize = 13f
                isAllCaps = false
                insetTop = 0
                insetBottom = 0
                minWidth = 0
                minimumWidth = 0
                minHeight = dp(44)
                maxLines = 1
                isSingleLine = true
                setHorizontallyScrolling(false)
                setPaddingRelative(dp(6), 0, dp(6), 0)
                TextViewCompat.setAutoSizeTextTypeUniformWithConfiguration(
                    this,
                    sp(11f),
                    sp(13f),
                    1,
                    TypedValue.COMPLEX_UNIT_PX
                )
            }
            autoModeButtons[mode] = button
            modeGroup.addView(
                button,
                LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            )
        }
        autoCard.addView(
            modeGroup,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )

        val languageGroup = ChipGroup(this).apply {
            isSingleSelection = true
            isSelectionRequired = true
            visibility = View.GONE
        }
        TranslationLanguage.entries.forEach { language ->
            val chip = selectableChip("${language.flag} ${language.displayName}", 12f).apply {
                setOnClickListener {
                    if (updatingUi) return@setOnClickListener
                    repository.autoTranslateLanguage = language
                    refreshAutoModeUi()
                }
            }
            languageChips[language] = chip
            languageGroup.addView(chip)
        }
        languageChipGroup = languageGroup
        autoCard.addView(
            languageGroup,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(8), 0, 0) }
        )

        val punctuation = SwitchMaterial(this).apply {
            text = "문장 부호에서 실행 (. ? !)"
            textSize = 14f
            setTextColor(palette.primaryText)
            setOnCheckedChangeListener { _, checked ->
                if (updatingUi) return@setOnCheckedChangeListener
                repository.triggerOnPunctuation = checked
            }
        }
        punctuationSwitch = punctuation
        autoCard.addView(
            punctuation,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(6), 0, 0) }
        )

        val returnToggle = SwitchMaterial(this).apply {
            text = "엔터에서 실행"
            textSize = 14f
            setTextColor(palette.primaryText)
            setOnCheckedChangeListener { _, checked ->
                if (updatingUi) return@setOnCheckedChangeListener
                repository.triggerOnReturn = checked
            }
        }
        returnSwitch = returnToggle
        autoCard.addView(
            returnToggle,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(4), 0, 0) }
        )

        val debounceLabel = bodyText("디바운스 (ms, 100 ~ 2000)")
        autoCard.addView(
            debounceLabel,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(8), 0, dp(4)) }
        )
        val debounce = EditText(this).apply {
            inputType = InputType.TYPE_CLASS_NUMBER
            textSize = 14f
            isSingleLine = true
            setPadding(dp(10), dp(8), dp(10), dp(8))
            background = fieldDrawable()
            setTextColor(palette.primaryText)
            setHintTextColor(palette.tertiaryText)
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = Unit
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = Unit
                override fun afterTextChanged(s: Editable?) {
                    if (updatingUi) return
                    val value = s?.toString()?.toIntOrNull() ?: SettingsRepository.DEFAULT_DEBOUNCE_MS
                    repository.debounceMilliseconds = value
                }
            })
        }
        debounceInput = debounce
        autoCard.addView(
            debounce,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )
        addCardWithSpacing(content, autoCard, 0)
        val autoFooter = bodyText(
            "자동 교정과 자동 번역은 동시에 켜지지 않습니다. 번역 모드에서는 문장이 끝나는 즉시 입력창의 문장이 번역문으로 바뀌며, 상단의 '↩ 원문'으로 되돌릴 수 있습니다. 수동 교정은 키보드의 AI 버튼으로 언제든 가능합니다.",
            palette.tertiaryText
        )
        addWithMargin(content, autoFooter, 8)

        content.addView(sectionTitle("실시간 연결 테스트"))
        val testCard = card()
        testCard.addView(bodyText("테스트 문장: 그런것 같어. 나이 들었는데도 내력이 있어."))
        val testBtn = makeButton("연결 테스트", primary = true) { runConnectionTest() }
        testButton = testBtn
        testCard.addView(
            testBtn,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(10), 0, 0) }
        )
        val resultView = TextView(this).apply {
            id = R.id.test_result
            text = ""
            textSize = 13f
            setTextColor(palette.secondaryText)
            setPadding(0, dp(10), 0, 0)
            setTextIsSelectable(true)
            applyKoreanWrapping(this)
        }
        testResultView = resultView
        testCard.addView(
            resultView,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )
        addCardWithSpacing(content, testCard, 0)

        return scroll
    }

    private fun buildSubscriptionCard(): View {
        val card = card()

        val statusRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val statusLabel = bodyText("상태", palette.primaryText)
        statusRow.addView(
            statusLabel,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )
        val badge = TextView(this).apply {
            id = R.id.subscription_badge
            textSize = 13f
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            gravity = Gravity.END or Gravity.CENTER_VERTICAL
            setHorizontallyScrolling(false)
            setTextColor(palette.secondaryText)
            applyKoreanWrapping(this)
        }
        subscriptionBadgeView = badge
        statusRow.addView(
            badge,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                leftMargin = dp(8)
            }
        )
        card.addView(statusRow)

        val pricing = bodyText(ManagedSubscriptionPlan.pricingSummary, palette.tertiaryText)
        card.addView(
            pricing,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(8), 0, 0) }
        )

        val usage = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            visibility = View.GONE
        }
        usageBlock = usage
        val dailyRow = buildUsageRow("오늘")
        dailyUsageValue = dailyRow.value
        dailyProgress = dailyRow.progress
        usage.addView(dailyRow.root)
        val monthlyRow = buildUsageRow("이번 달")
        monthlyUsageValue = monthlyRow.value
        monthlyProgress = monthlyRow.progress
        usage.addView(
            monthlyRow.root,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(8), 0, 0) }
        )
        val refresh = buildBusyAction("사용량 새로고침", primary = false) {
            refreshUsage()
        }
        refreshUsageButton = refresh
        usage.addView(
            refresh.root,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(10), 0, 0) }
        )
        card.addView(
            usage,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(10), 0, 0) }
        )

        val trial = buildBusyAction("7일 무료체험 시작", primary = true) {
            startFreeTrial()
        }
        trialButton = trial
        card.addView(
            trial.root,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(10), 0, 0) }
        )

        val monthly = buildBusyAction(
            "월 ${ManagedSubscriptionPlan.MONTHLY.displayPrice}",
            primary = false
        ) {
            showBillingStub()
        }
        monthlyButton = monthly
        card.addView(
            monthly.root,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(8), 0, 0) }
        )

        val yearly = buildBusyAction(
            "연 ${ManagedSubscriptionPlan.YEARLY.displayPrice}",
            primary = false
        ) {
            showBillingStub()
        }
        yearlyButton = yearly
        card.addView(
            yearly.root,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(8), 0, 0) }
        )

        val restore = buildBusyAction("구독 복원", primary = false) {
            showBillingStub()
        }
        restoreButton = restore
        card.addView(
            restore.root,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(8), 0, 0) }
        )

        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(2), dp(8), dp(2), dp(8))
            isClickable = true
            isFocusable = true
            setOnClickListener { toggleManualTokenInput() }
            ChromeMotion.applyPress(this, scale = 0.98f, alpha = 0.82f)
        }
        val chevron = TextView(this).apply {
            text = "▸"
            textSize = 13f
            setTextColor(palette.secondaryText)
            setPadding(0, 0, dp(6), 0)
        }
        manualTokenChevron = chevron
        header.addView(chevron)
        val headerLabel = TextView(this).apply {
            text = "수동 토큰 입력"
            textSize = 13f
            setTextColor(palette.primaryText)
        }
        header.addView(
            headerLabel,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )
        manualTokenHeader = header
        card.addView(
            header,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(8), 0, 0) }
        )

        val manualContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            visibility = View.GONE
        }
        manualTokenContainer = manualContainer

        val tokenStatus = bodyText("현재 키: 미설정", palette.secondaryText).apply {
            typeface = Typeface.MONOSPACE
        }
        manualTokenStatusView = tokenStatus
        manualContainer.addView(tokenStatus)

        val proxyUrlEdit = EditText(this).apply {
            hint = "프록시 주소"
            textSize = 13f
            typeface = Typeface.MONOSPACE
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
            isSingleLine = true
            setPadding(dp(10), dp(8), dp(10), dp(8))
            background = fieldDrawable()
            setTextColor(palette.primaryText)
            setHintTextColor(palette.tertiaryText)
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = Unit
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = Unit
                override fun afterTextChanged(s: Editable?) {
                    if (updatingUi) return
                    repository.proxyBaseUrl = s?.toString() ?: ""
                }
            })
        }
        proxyBaseUrlInput = proxyUrlEdit
        manualContainer.addView(
            proxyUrlEdit,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(8), 0, 0) }
        )

        val tokenEdit = EditText(this).apply {
            hint = "간편 구독 토큰 입력"
            textSize = 14f
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
            isSingleLine = true
            setPadding(dp(10), dp(8), dp(10), dp(8))
            background = fieldDrawable()
            setTextColor(palette.primaryText)
            setHintTextColor(palette.tertiaryText)
        }
        proxyTokenInput = tokenEdit
        manualContainer.addView(
            tokenEdit,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(8), 0, 0) }
        )

        val tokenButtons = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
        }
        val saveToken = makeButton("저장", primary = true) { saveManualToken() }
        val deleteToken = makeButton("삭제") { deleteManualToken() }
        tokenButtons.addView(
            saveToken,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                setMargins(0, dp(8), dp(4), 0)
            }
        )
        tokenButtons.addView(
            deleteToken,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                setMargins(dp(4), dp(8), 0, 0)
            }
        )
        manualContainer.addView(tokenButtons)

        card.addView(
            manualContainer,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )

        val messageView = TextView(this).apply {
            text = ""
            textSize = 13f
            setTextColor(palette.accent)
            minLines = 1
            setLineSpacing(dp(2).toFloat(), 1f)
            applyKoreanWrapping(this)
        }
        subscriptionMessageView = messageView
        card.addView(
            messageView,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(8), 0, 0) }
        )

        return card
    }

    private data class UsageRow(
        val root: View,
        val value: TextView,
        val progress: LinearProgressIndicator
    )

    private fun buildUsageRow(title: String): UsageRow {
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        val labelRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val titleView = bodyText(title, palette.primaryText)
        labelRow.addView(
            titleView,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        )
        val valueView = TextView(this).apply {
            text = "0/0"
            textSize = 13f
            typeface = Typeface.MONOSPACE
            setTextColor(palette.secondaryText)
            gravity = Gravity.END
            maxLines = 1
        }
        labelRow.addView(
            valueView,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )
        container.addView(labelRow)
        val progress = LinearProgressIndicator(this).apply {
            isIndeterminate = false
            max = 100
            progress = 0
        }
        container.addView(
            progress,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(4), 0, 0) }
        )
        return UsageRow(container, valueView, progress)
    }

    private fun buildPlaygroundView(): View {
        val content = MaxWidthLinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(16), dp(16), dp(24))
        }
        val scroll = companionScroll(R.id.companion_tab_playground, content)

        val title = TextView(this).apply {
            text = "테스트"
            textSize = 22f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(palette.primaryText)
            applyKoreanWrapping(this)
        }
        content.addView(title)
        content.addView(
            bodyText("아래 입력창에서 KAILY 키보드로 문장을 입력하고 문장 끝에 . 을 입력해 보세요."),
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(6), 0, dp(10)) }
        )

        val inputLabelRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val inputLabel = TextView(this).apply {
            text = "입력"
            textSize = 15f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(palette.primaryText)
            applyKoreanWrapping(this)
        }
        inputLabelRow.addView(
            inputLabel,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        )
        val clearButton = makeTextButton("초기화") {
            playgroundInput?.setText("")
        }.apply {
            id = R.id.playground_clear
        }
        inputLabelRow.addView(
            clearButton,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )
        content.addView(inputLabelRow)

        val input = EditText(this).apply {
            id = R.id.playground_input
            hint = "여기에 입력해 보세요"
            textSize = 16f
            gravity = Gravity.TOP or Gravity.START
            inputType = InputType.TYPE_CLASS_TEXT or
                InputType.TYPE_TEXT_FLAG_MULTI_LINE or
                InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or
                InputType.TYPE_TEXT_VARIATION_NORMAL
            minLines = 4
            maxLines = 10
            minHeight = dp(160)
            isSingleLine = false
            setPadding(dp(12), dp(12), dp(12), dp(12))
            background = fieldDrawable(12)
            setTextColor(palette.primaryText)
            setHintTextColor(palette.tertiaryText)
            isVerticalScrollBarEnabled = true
            overScrollMode = View.OVER_SCROLL_IF_CONTENT_SCROLLS
        }
        playgroundInput = input
        content.addView(
            input,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, dp(8), 0, 0) }
        )

        content.addView(
            sectionTitle("예문"),
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )
        val samplesContainer = LinearLayout(this).apply {
            id = R.id.playground_samples
            orientation = LinearLayout.VERTICAL
        }
        val samples = listOf(
            "오늘 날씨가 너무 조아서 산책을 갔다",
            "회의가 몇시 인지 알려주세여",
            "그거 됬어? 아직 않됬으면 말해줘",
            "감사합니닼 좋은 하루 되세요"
        )
        for ((index, sample) in samples.withIndex()) {
            val sampleView = TextView(this).apply {
                text = sample
                textSize = 13f
                setTextColor(palette.primaryText)
                gravity = Gravity.CENTER_VERTICAL
                setPadding(dp(12), dp(10), dp(12), dp(10))
                background = roundedDrawable(withAlpha(palette.accent, 0.12f), 12)
                isClickable = true
                isFocusable = true
                applyKoreanWrapping(this)
                setOnClickListener {
                    val field = playgroundInput ?: return@setOnClickListener
                    val existing = field.text?.toString() ?: ""
                    val joined = when {
                        existing.isEmpty() -> sample
                        existing.last().isWhitespace() -> existing + sample
                        else -> existing + " " + sample
                    }
                    field.setText(joined)
                    field.setSelection(field.text?.length ?: 0)
                    field.requestFocus()
                }
            }
            samplesContainer.addView(
                sampleView,
                LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply {
                    if (index > 0) topMargin = dp(8)
                }
            )
        }
        content.addView(
            samplesContainer,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )

        return scroll
    }

    private fun selectProvider(provider: CorrectionProvider) {
        if (updatingUi) return
        repository.selectedProvider = provider
        keyMessageView?.text = ""
        refreshProviderUi()
        renderSubscriptionUi()
    }

    private fun refreshSettingsUi() {
        updatingUi = true
        try {
            punctuationSwitch?.isChecked = repository.triggerOnPunctuation
            returnSwitch?.isChecked = repository.triggerOnReturn
            debounceInput?.setText(repository.debounceMilliseconds.toString())
            proxyBaseUrlInput?.setText(repository.proxyBaseUrl)
            refreshAutoModeUi()
            refreshProviderUi()
            renderSubscriptionUi()
        } finally {
            updatingUi = false
        }
    }

    private fun refreshAutoModeUi() {
        val mode = repository.autoAssistMode
        autoModeButtons.forEach { (assistMode, button) ->
            button.isChecked = assistMode == mode
        }
        val showLanguage = mode == AutoAssistMode.TRANSLATE
        languageChipGroup?.visibility = if (showLanguage) View.VISIBLE else View.GONE
        languageChips.forEach { (language, chip) ->
            chip.isChecked = language == repository.autoTranslateLanguage
        }
        val enabled = mode != AutoAssistMode.OFF
        punctuationSwitch?.isEnabled = enabled
        punctuationSwitch?.alpha = if (enabled) 1f else 0.5f
        returnSwitch?.isEnabled = enabled
        returnSwitch?.alpha = if (enabled) 1f else 0.5f
    }

    private fun refreshProviderUi() {
        val wasUpdating = updatingUi
        updatingUi = true
        try {
            val provider = repository.selectedProvider
            engineChips.forEach { (p, chip) ->
                val configured = KeyboardSettingsPresentation.isCredentialConfigured(
                    repository.keyStatusText(p)
                )
                chip.text = providerChipText(p, configured)
                chip.isChecked = p == provider
            }
            keyStatusView?.text = "현재 키: ${repository.keyStatusText(provider)}"
            apiKeyInput?.hint = if (provider == CorrectionProvider.MANAGED_PROXY) {
                "간편 구독 토큰 입력"
            } else {
                "API 키 입력"
            }
            apiKeyInput?.setText("")
            if (proxyBaseUrlInput?.text?.toString() != repository.proxyBaseUrl) {
                proxyBaseUrlInput?.setText(repository.proxyBaseUrl)
            }
            manualTokenStatusView?.text = "현재 키: ${repository.proxyTokenStatusText()}"
            modelInput?.setText(repository.modelFor(provider))
            val isProxy = provider == CorrectionProvider.MANAGED_PROXY
            keySectionTitle?.visibility = if (isProxy) View.GONE else View.VISIBLE
            keyCardView?.visibility = if (isProxy) View.GONE else View.VISIBLE
            modelInput?.isEnabled = !isProxy
            modelInput?.alpha = if (isProxy) 0.5f else 1f
            rebuildModelChips(provider)
        } finally {
            updatingUi = wasUpdating
        }
    }

    private fun rebuildModelChips(provider: CorrectionProvider) {
        val group = chipGroup ?: return
        val wasUpdating = updatingUi
        updatingUi = true
        try {
            group.removeAllViews()
            val presets = when (provider) {
                CorrectionProvider.GEMINI -> SettingsRepository.GEMINI_MODEL_PRESETS
                CorrectionProvider.OPENAI -> SettingsRepository.OPENAI_MODEL_PRESETS
                CorrectionProvider.CLAUDE -> SettingsRepository.CLAUDE_MODEL_PRESETS
                CorrectionProvider.MANAGED_PROXY -> emptyList()
            }
            val currentModel = repository.modelFor(provider)
            group.visibility = if (presets.isEmpty()) View.GONE else View.VISIBLE
            for (preset in presets) {
                val chip = selectableChip(preset, 12f).apply {
                    isChecked = preset == currentModel
                    setOnClickListener {
                        if (updatingUi) return@setOnClickListener
                        modelInput?.setText(preset)
                        repository.setModelFor(repository.selectedProvider, preset)
                        updateChipStates()
                    }
                }
                group.addView(chip)
            }
        } finally {
            updatingUi = wasUpdating
        }
    }

    private fun updateChipStates() {
        val group = chipGroup ?: return
        val currentModel = modelInput?.text?.toString()?.trim() ?: ""
        val count = group.childCount
        for (i in 0 until count) {
            val child = group.getChildAt(i)
            if (child is Chip) {
                child.isChecked = child.text.toString() == currentModel
            }
        }
    }

    private fun renderSubscriptionUi() {
        val snapshot = usageSnapshot
        val now = System.currentTimeMillis()
        val hasToken = repository.getProxyToken() != null
        val badge = subscriptionBadgeView ?: return
        val status = snapshot?.status(now)
        val badgeText = when {
            snapshot == null -> if (hasToken) "설정됨" else "미구독"
            status == ManagedSubscriptionStatus.TRIAL -> {
                val days = snapshot.daysRemaining(now) ?: ManagedSubscriptionPlan.trialDays
                "7일 무료체험 D-$days"
            }
            else -> (status ?: ManagedSubscriptionStatus.NONE).badgeText
        }
        badge.text = badgeText
        badge.setTextColor(
            when (status) {
                ManagedSubscriptionStatus.TRIAL, ManagedSubscriptionStatus.PRO -> palette.success
                ManagedSubscriptionStatus.EXPIRED -> palette.warning
                else -> palette.secondaryText
            }
        )

        val showUsage = status == ManagedSubscriptionStatus.TRIAL ||
            status == ManagedSubscriptionStatus.PRO
        usageBlock?.visibility = if (showUsage) View.VISIBLE else View.GONE
        if (snapshot != null && showUsage) {
            dailyUsageValue?.text = "${snapshot.dailyUsed}/${snapshot.dailyLimit.coerceAtLeast(0)}"
            monthlyUsageValue?.text =
                "${snapshot.monthlyUsed}/${snapshot.monthlyLimit.coerceAtLeast(0)}"
            val dailyMax = snapshot.dailyLimit.coerceAtLeast(0)
            dailyProgress?.max = if (dailyMax > 0) dailyMax else 100
            dailyProgress?.progress = if (dailyMax > 0) {
                snapshot.dailyUsed.coerceIn(0, dailyMax)
            } else {
                0
            }
            val monthlyMax = snapshot.monthlyLimit.coerceAtLeast(0)
            monthlyProgress?.max = if (monthlyMax > 0) monthlyMax else 100
            monthlyProgress?.progress = if (monthlyMax > 0) {
                snapshot.monthlyUsed.coerceIn(0, monthlyMax)
            } else {
                0
            }
        }
        subscriptionMessageView?.text = subscriptionMessage ?: ""
        manualTokenStatusView?.text = "현재 키: ${repository.proxyTokenStatusText()}"
        updateSubscriptionBusy()
    }

    private fun updateSubscriptionBusy() {
        trialButton?.setBusy(isStartingTrial)
        refreshUsageButton?.setBusy(isRefreshingUsage)
        monthlyButton?.setBusy(isPurchasing)
        yearlyButton?.setBusy(isPurchasing)
        restoreButton?.setBusy(isPurchasing)
    }

    private fun toggleManualTokenInput() {
        showManualTokenFallback = !showManualTokenFallback
        manualTokenContainer?.visibility = if (showManualTokenFallback) View.VISIBLE else View.GONE
        manualTokenChevron?.text = if (showManualTokenFallback) "▾" else "▸"
    }

    private fun showBillingStub() {
        // TODO(play-billing): BillingClient purchase -> ManagedSubscriptionClient.activatePlaySubscription
        subscriptionMessage = "Google Play 결제는 준비 중입니다"
        renderSubscriptionUi()
    }

    private fun startFreeTrial() {
        if (isStartingTrial) return
        isStartingTrial = true
        updateSubscriptionBusy()
        scope.launch {
            try {
                usageSnapshot = subscriptionClient.startFreeTrial()
                subscriptionMessage = "7일 무료체험이 시작되었습니다."
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: Exception) {
                subscriptionMessage = error.message ?: "7일 무료체험을 시작하지 못했습니다."
            } finally {
                isStartingTrial = false
                renderSubscriptionUi()
                refreshProviderUi()
            }
        }
    }

    private fun refreshUsage() {
        if (isRefreshingUsage) return
        isRefreshingUsage = true
        updateSubscriptionBusy()
        scope.launch {
            try {
                usageSnapshot = subscriptionClient.refreshUsage()
                subscriptionMessage = "사용량을 새로고침했습니다."
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: Exception) {
                subscriptionMessage = error.message ?: "사용량을 새로고침하지 못했습니다."
            } finally {
                isRefreshingUsage = false
                renderSubscriptionUi()
            }
        }
    }

    private fun refreshUsageSilently() {
        scope.launch {
            try {
                usageSnapshot = subscriptionClient.refreshUsage()
                renderSubscriptionUi()
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
            }
        }
    }

    private fun saveManualToken() {
        val token = proxyTokenInput?.text?.toString()?.trim().orEmpty()
        if (token.isEmpty()) {
            subscriptionMessage = "토큰을 입력해 주세요."
            renderSubscriptionUi()
            return
        }
        try {
            repository.proxyBaseUrl = proxyBaseUrlInput?.text?.toString() ?: repository.proxyBaseUrl
            repository.saveProxyToken(token)
            proxyTokenInput?.setText("")
            subscriptionMessage = "간편구독 토큰을 저장했습니다."
            refreshProviderUi()
        } catch (error: Exception) {
            subscriptionMessage = error.message ?: "토큰 저장에 실패했습니다."
        }
        renderSubscriptionUi()
    }

    private fun deleteManualToken() {
        repository.deleteProxyToken()
        repository.clearManagedUsageSnapshot()
        usageSnapshot = null
        proxyTokenInput?.setText("")
        subscriptionMessage = "간편구독 토큰을 삭제했습니다."
        refreshProviderUi()
        renderSubscriptionUi()
    }

    private fun saveApiKey() {
        val input = apiKeyInput?.text?.toString() ?: ""
        val provider = repository.selectedProvider
        try {
            repository.saveApiKey(provider, input)
            apiKeyInput?.setText("")
            keyMessageView?.text = "${provider.shortName} 키를 저장했습니다."
        } catch (error: Exception) {
            keyMessageView?.text = error.message ?: "키 저장에 실패했습니다."
        }
        keyStatusView?.text = "현재 키: ${repository.keyStatusText(provider)}"
        refreshProviderUi()
    }

    private fun deleteApiKey() {
        val provider = repository.selectedProvider
        repository.deleteApiKey(provider)
        if (provider == CorrectionProvider.MANAGED_PROXY) {
            repository.clearManagedUsageSnapshot()
            usageSnapshot = null
        }
        keyMessageView?.text = "${provider.shortName} 키를 삭제했습니다."
        keyStatusView?.text = "현재 키: ${repository.keyStatusText(provider)}"
        refreshProviderUi()
        renderSubscriptionUi()
    }

    private fun runConnectionTest() {
        val provider = repository.selectedProvider
        val corrector = SentenceCorrectorFactory.create(
            provider = provider,
            geminiModel = repository.geminiModel,
            openAIModel = repository.openAIModel,
            claudeModel = repository.claudeModel,
            apiKey = repository.getApiKey(provider),
            proxyBaseUrl = repository.proxyBaseUrl,
            proxyToken = repository.getProxyToken()
        )
        val button = testButton ?: return
        val resultView = testResultView ?: return
        button.isEnabled = false
        button.text = "테스트 중..."
        resultView.text = ""
        resultView.setTextColor(palette.secondaryText)

        scope.launch {
            val start = System.nanoTime()
            try {
                val corrected = withContext(Dispatchers.IO) {
                    corrector.correct(TEST_SENTENCE)
                }
                val elapsedMs = (System.nanoTime() - start) / 1_000_000L
                resultView.setTextColor(palette.success)
                resultView.text = "${provider.displayName} 연결 성공 · ${elapsedMs}ms\n$corrected"
            } catch (error: Exception) {
                val elapsedMs = (System.nanoTime() - start) / 1_000_000L
                resultView.setTextColor(palette.error)
                val message = error.message ?: error.javaClass.simpleName
                resultView.text = "${provider.displayName} 연결 실패 (${elapsedMs}ms)\n$message"
            } finally {
                button.isEnabled = true
                button.text = "연결 테스트"
            }
        }
    }

    companion object {
        private const val TEST_SENTENCE = "그런것 같어. 나이 들었는데도 내력이 있어."
        private const val KEY_SELECTED_TAB = "selected_tab"
    }
}
