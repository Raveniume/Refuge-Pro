package com.refuge.next.material

import androidx.test.platform.app.InstrumentationRegistry
import com.refuge.next.data.GameLogIndex
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test

class RefugeGameLogTest {
    @Test fun importedEventsCanBeSearchedFilteredPagedAndClosed() = runBlocking {
        val lines = listOf("unstructured preamble",
            "<2026-11-21T12:04:06.005Z> [Notice] <Actor Death> example",
            "<2026-11-22T13:10:08.001Z> [Warning] <Vehicle Destruction> Example Ship")
        val directory = InstrumentationRegistry.getInstrumentation().targetContext.cacheDir
        GameLogIndex.read(directory, lines.joinToString("\n").byteInputStream()).use { index ->
            assertEquals(listOf("Actor Death", "Vehicle Destruction"), index.types())
            val latest = index.page("EXAMPLE", null, null, null, 0, 1)
            assertEquals(2, latest.total)
            assertEquals(lines[2], latest.events.single().text)
            assertEquals(lines[1], index.page("", null, null, null, 1, 1).events.single().text)
            assertEquals(1, index.page("ship", "Vehicle Destruction", "Warning", "2026-11-22", 0).total)
            assertEquals(0, index.page("", null, "Error", null, 0).total)
        }
    }
}
