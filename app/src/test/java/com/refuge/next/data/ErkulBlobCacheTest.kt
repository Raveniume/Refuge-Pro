package com.refuge.next.data

import java.io.File
import org.junit.Assert.*
import org.junit.Test

class ErkulBlobCacheTest {
    @Test fun manifestDigestScopesStablePathsAndAllowsOfflineLegacyReads() {
        val dir = File("cache")
        val old = "a".repeat(64)
        val fresh = "b".repeat(64)
        val path = "families/shields.bin"
        assertNotEquals(erkulBlobFile(dir, "LIVE", path, old, false), erkulBlobFile(dir, "LIVE", path, fresh, false))
        assertNotEquals(erkulBlobFile(dir, "LIVE", path, old, false), erkulBlobFile(dir, "PTU", path, old, false))
        assertEquals(File(dir, "LIVE/families_shields.bin"), erkulBlobFile(dir, "LIVE", path, old, true))
        assertThrows(IllegalArgumentException::class.java) { erkulBlobFile(dir, "LIVE", "../other.bin", fresh, false) }
    }

    @Test fun mismatchedAndUnrelatedDownloadsCannotPoisonTheCurrentManifest() {
        val abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        assertTrue(erkulBlobMatches(abc, "abc".toByteArray(), "decoded"))
        assertTrue(erkulBlobMatches(abc, byteArrayOf(1, 2), "abc"))
        assertFalse(erkulBlobMatches(abc, "other".toByteArray(), "other"))
    }
}
