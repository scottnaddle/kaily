package com.scott.koautocorrectkeyboard

import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Looper
import android.view.View
import android.view.View.MeasureSpec
import android.widget.EditText
import com.google.android.material.tabs.TabLayout
import java.io.File
import java.io.FileOutputStream
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class CompanionScreenshotRoboTest {

    private data class Shot(
        val name: String,
        val qualifiers: String,
        val fontScale: Float,
        val tab: Int,
        val dark: Boolean,
        val landscape: Boolean = false,
        val ime: Boolean = false
    )

    private val outDir: File by lazy {
        File(System.getProperty("haily.screens.dir") ?: "build/haily-screens")
    }

    private fun render(shot: Shot) {
        if (!outDir.exists()) {
            outDir.mkdirs()
        }
        if (!outDir.isDirectory || !outDir.canWrite()) {
            return
        }
        RuntimeEnvironment.setQualifiers(shot.qualifiers)
        RuntimeEnvironment.setFontScale(shot.fontScale)
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        try {
            val activity = controller.get()
            val root = activity.findViewById<View>(R.id.companion_root)
            val tabs = activity.findViewById<TabLayout>(R.id.companion_tabs)
            tabs.getTabAt(shot.tab)?.select()
            shadowOf(Looper.getMainLooper()).idle()

            val density = activity.resources.displayMetrics.density
            val status = if (shot.landscape) 0 else (24 * density).toInt()
            val nav = if (shot.landscape) 0 else (48 * density).toInt()
            val cutoutLeft = if (shot.landscape) (32 * density).toInt() else 0
            val ime = if (shot.ime) (300 * density).toInt() else 0

            if (shot.ime) {
                val target = when (shot.tab) {
                    1 -> CompanionTestSupport.allEditTexts(root)
                        .firstOrNull { it.hint?.toString() == "API 키 입력" }
                    2 -> activity.findViewById<EditText>(R.id.playground_input)
                    else -> null
                }
                target?.requestFocus()
                shadowOf(Looper.getMainLooper()).idle()
            }

            CompanionTestSupport.applyKoreanTypeface(root)
            CompanionTestSupport.dispatchInsets(
                root,
                statusBar = status,
                navBar = nav,
                cutoutLeft = cutoutLeft,
                ime = ime
            )

            val width = activity.resources.displayMetrics.widthPixels
            val height = activity.resources.displayMetrics.heightPixels
            root.measure(
                MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY),
                MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY)
            )
            root.layout(0, 0, width, height)
            shadowOf(Looper.getMainLooper()).idle()
            if (shot.ime) {
                root.measure(
                    MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY),
                    MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY)
                )
                root.layout(0, 0, width, height)
                shadowOf(Looper.getMainLooper()).idle()
            }

            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            root.draw(Canvas(bitmap))
            val file = File(outDir, "${shot.name}.png")
            FileOutputStream(file).use { out ->
                bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
            }
            bitmap.recycle()
        } finally {
            controller.pause().stop().destroy()
            RuntimeEnvironment.setFontScale(1f)
        }
    }

    @Test
    fun renderCompanionScreens() {
        val tabNames = listOf("setup", "settings", "playground")
        val sizes = listOf(
            Triple("360x800", "w360dp-h800dp", "port"),
            Triple("412x915", "w412dp-h915dp", "port")
        )
        val shots = mutableListOf<Shot>()

        for ((sizeLabel, baseQualifier, orientation) in sizes) {
            for (dark in listOf(false, true)) {
                val theme = if (dark) "dark" else "light"
                val qualifier = "$baseQualifier${if (dark) "-night" else ""}-xxhdpi"
                for (tab in 0..2) {
                    shots.add(
                        Shot(
                            name = "t37_${tabNames[tab]}_${sizeLabel}_${theme}_fs100_${orientation}",
                            qualifiers = qualifier,
                            fontScale = 1f,
                            tab = tab,
                            dark = dark
                        )
                    )
                    shots.add(
                        Shot(
                            name = "t37_${tabNames[tab]}_${sizeLabel}_${theme}_fs130_${orientation}",
                            qualifiers = qualifier,
                            fontScale = 1.3f,
                            tab = tab,
                            dark = dark
                        )
                    )
                }
            }
        }

        val landQualifier = "w800dp-h360dp-land-xxhdpi"
        for (tab in 0..2) {
            shots.add(
                Shot(
                    name = "t37_${tabNames[tab]}_800x360_light_fs100_land",
                    qualifiers = landQualifier,
                    fontScale = 1f,
                    tab = tab,
                    dark = false,
                    landscape = true
                )
            )
        }

        val portraitBase = "w360dp-h800dp"
        for ((tab, suffix) in listOf(1 to "settings", 2 to "playground")) {
            shots.add(
                Shot(
                    name = "t37_${tabNames[tab]}_360x800_light_fs100_port_ime",
                    qualifiers = "$portraitBase-xxhdpi",
                    fontScale = 1f,
                    tab = tab,
                    dark = false,
                    ime = true
                )
            )
        }
        shots.add(
            Shot(
                name = "t37_playground_360x800_dark_fs100_port_ime",
                qualifiers = "$portraitBase-night-xxhdpi",
                fontScale = 1f,
                tab = 2,
                dark = true,
                ime = true
            )
        )

        for (shot in shots) {
            render(shot)
        }
        RuntimeEnvironment.setQualifiers("$portraitBase-xxhdpi")
    }
}
