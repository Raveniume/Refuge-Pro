package com.refuge.next.material

import androidx.test.platform.app.InstrumentationRegistry
import java.io.File

/** One private, replaceable evidence directory. Never export account stores. */
internal fun evidenceFile(name: String): File =
    File(InstrumentationRegistry.getInstrumentation().targetContext.filesDir, "qa")
        .apply { mkdirs() }.resolve(name)

/** Capture the composed device frame, including system insets and overlays. */
internal fun saveDisplayEvidence(name: String) {
    val bitmap = checkNotNull(InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot())
    try {
        evidenceFile("$name.png").outputStream().use { output ->
            check(bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, output))
        }
    } finally {
        bitmap.recycle()
    }
}
