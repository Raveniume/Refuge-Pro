package com.refuge.next.data

import android.content.Context
import org.json.JSONObject
import kotlin.math.round

/** Framing and readouts come from the same normalized vertices. The distance
 * between the min and max along Z is length, X is beam, and Y is height. */
internal class ShipFrame(
    val low: FloatArray,
    val high: FloatArray,
    val fit: Float,
    private val metres: Double,
) {
    fun dimensions(): List<Double>? =
        if (metres <= 0.0) null else listOf(2,0,1).map { axis ->
            round((high[axis].toDouble()-low[axis]) * metres * 100) / 100
        }
}

internal class ShipFrames(doc: JSONObject) {
    private val base = doc.getJSONObject("base")
    private val detailed = doc.getJSONObject("flight")

    fun frame(id: Int, source: FlightScenes.Scene?): ShipFrame? {
        val group = if (source != null || id in HoloMesh.layeredHulls) detailed else base
        val row = group.optJSONArray(id.toString()) ?: return null
        if (source != null && !source.bundled && row.optString(0) != source.digest) return null
        return ShipFrame(
            FloatArray(3) { row.getDouble(it+3).toFloat() },
            FloatArray(3) { row.getDouble(it+6).toFloat() },
            row.getDouble(2).toFloat(),
            row.getDouble(1),
        )
    }

    companion object {
        @Volatile private var cached: ShipFrames? = null

        fun read(context: Context): ShipFrames = cached ?: synchronized(this) {
            cached ?: context.assets.open("data/ship_frames.json").bufferedReader().use {
                ShipFrames(JSONObject(it.readText())).also { frames -> cached = frames }
            }
        }
    }
}
