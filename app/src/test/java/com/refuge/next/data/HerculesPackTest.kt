package com.refuge.next.data

import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class HerculesPackTest {
    @get:Rule val temporary = TemporaryFolder()

    @Test fun acceptOnlyVerifiedEntriesAndNeverUseArchiveNamesAsPaths() {
        val dest = temporary.newFolder()
        val source = temporary.newFile()
        val expected = JSONObject().put("164.uvmesh","ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        fun check(name: String, body: String) {
            ZipOutputStream(source.outputStream()).use {
                it.putNextEntry(ZipEntry(name))
                it.write(body.toByteArray())
            }
            HerculesPack.verifyAndUnpack(source, dest, expected)
        }
        assertTrue(runCatching { check("../out","abc") }.isFailure)
        assertFalse(File(dest.parent,"out").exists())
        assertTrue(runCatching { check("164.uvmesh","invalid") }.isFailure)
        check("164.uvmesh","abc")
        assertEquals("abc",File(dest,"164.uvmesh").readText())
    }
}
