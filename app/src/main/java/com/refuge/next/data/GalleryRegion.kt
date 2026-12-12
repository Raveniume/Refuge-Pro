package com.refuge.next.data

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.Rect
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.math.ceil
import kotlin.math.floor

/** Decode only the visible area after a pinch. Never allocate the complete 8K/16K texture. */
internal object GalleryRegion {
    private val imageName = Regex("""[A-Za-z0-9_-]+(?:\.[A-Za-z0-9]+)?""")

    @Suppress("DEPRECATION")
    fun read(cacheDir: File, filename: String, fractions: List<*>): ByteArray? {
        if (!imageName.matches(filename) || fractions.size != 4) return null
        val dir = File(cacheDir, "refuge_photos_v1").canonicalFile
        val file = File(dir,filename).canonicalFile
        if (file.parentFile != dir || !file.isFile) return null
        val (x,y,r,b) = fractions.map {
            (it as? Number)?.toDouble()?.takeIf { n -> n in 0.0..1.0 } ?: return null
        }
        if (r <= x || b <= y) return null
        val decoder = BitmapRegionDecoder.newInstance(file.path, false) ?: return null
        try {
            if (maxOf(decoder.width,decoder.height) <= 2560) return null
            val area = Rect(floor(x*decoder.width).toInt(),floor(y*decoder.height).toInt(),
                ceil(r*decoder.width).toInt(),ceil(b*decoder.height).toInt())
            val options = BitmapFactory.Options().apply {
                inSampleSize = 1
                while (maxOf(area.width(),area.height()) / inSampleSize > 2688) inSampleSize *= 2
            }
            val bitmap = decoder.decodeRegion(area,options) ?: return null
            try {
                val out = ByteArrayOutputStream()
                val format = if (bitmap.hasAlpha()) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG
                return if (bitmap.compress(format,96,out)) out.toByteArray() else null
            } finally {
                bitmap.recycle()
            }
        } finally {
            decoder.recycle()
        }
    }
}
