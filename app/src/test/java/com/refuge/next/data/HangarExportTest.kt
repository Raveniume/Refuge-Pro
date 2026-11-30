package com.refuge.next.data

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.util.zip.ZipInputStream
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.*
import org.junit.Test

class HangarExportTest {
    @Test fun workbookPreservesCellsAndOnlyExportsTheSelectedInventory() {
        val ship = HangarItem("Starter <A&B>", "$50", "2026-11-01", 0, id = 91,
            containedShip = "Aurora", quantity = 2, idList = listOf(91, 92), currentValue = "$60")
        val ccu = HangarItem("Aurora upgrade", "$10", "2026-11-02", 0, isUpgrade = true,
            upgradeFrom = "Aurora", upgradeTo = "Arrow", upgradeFromPrice = "$60", upgradeToPrice = "$75")
        for (report in HangarReport.entries) {
            val output = ByteArrayOutputStream()
            writeHangarReport(output, report, listOf(ship, ccu)) { it }
            val xml = mutableMapOf<String, org.w3c.dom.Document>()
            ZipInputStream(ByteArrayInputStream(output.toByteArray())).use { archive ->
                while (true) {
                    val entry = archive.nextEntry ?: break
                    xml[entry.name] = DocumentBuilderFactory.newInstance().newDocumentBuilder()
                        .parse(ByteArrayInputStream(archive.readBytes()))
                }
            }
            assertTrue(xml.containsKey("[Content_Types].xml"))
            assertTrue(xml.containsKey("xl/_rels/workbook.xml.rels"))
            val sheet = xml.getValue("xl/worksheets/sheet1.xml")
            val rows = sheet.getElementsByTagName("row")
            assertEquals(if (report == HangarReport.FULL) 3 else 2, rows.length)
            val contents = rows.item(1).textContent
            when (report) {
                HangarReport.FULL -> { assertTrue(contents.contains("Starter <A&B>")); assertTrue(contents.contains("91, 92")) }
                HangarReport.UPGRADES -> assertTrue(contents.contains("Arrow"))
                HangarReport.SHIPS -> {
                    assertTrue(contents.contains("Aurora"))
                    assertFalse(contents.contains("Arrow"))
                    val cells = (rows.item(1) as org.w3c.dom.Element).getElementsByTagName("c")
                    val byRef = (0 until cells.length).map { cells.item(it) as org.w3c.dom.Element }
                        .associate { it.getAttribute("r") to it.textContent }
                    assertTrue(byRef["J2"].isNullOrBlank()) // No ship-level reclaim value in a package.
                    assertTrue(byRef["K2"].isNullOrBlank()) // A legacy parent value is not a ship MSRP.
                    assertEquals(50.0, byRef.getValue("O2").toDouble(), 0.0)
                }
            }
            assertTrue("Workbook values should be numeric", sheet.getElementsByTagName("v").length > 0)
        }
    }
}
