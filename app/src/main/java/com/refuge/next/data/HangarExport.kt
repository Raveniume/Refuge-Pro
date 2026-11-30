package com.refuge.next.data

import java.io.OutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

enum class HangarReport(val title: String, val fileName: String) {
    FULL("完整机库", "Hangar_Report.xlsx"),
    UPGRADES("CCU 清单", "Hangar_CCU.xlsx"),
    SHIPS("舰船清单", "Hangar_Ships.xlsx"),
}

/** Writes an Excel workbook directly to the document selected by the user. */
fun writeHangarReport(output: OutputStream, report: HangarReport, items: List<HangarItem>, translate: (String) -> String) {
    val headers = when (report) {
        HangarReport.FULL -> listOf("数量", "物品 ID 列表", "物品名（中）", "物品名（英）", "入库时间", "机库所在页",
            "可礼物", "可融", "内含", "状态", "保险", "是否升级包", "也包含", "可融价值（美元）", "当前价值（美元）", "节约（美元）", "节约率（%）")
        HangarReport.UPGRADES -> listOf("数量", "物品名", "起始船（中）", "起始船（英）", "终点船（中）", "终点船（英）",
            "入库时间", "机库所在页", "可礼物", "可融", "内含", "起始价格（美元）", "终点价格（美元）",
            "可融价值（美元）", "当前价值（美元）", "节约（美元）", "节约率（%）")
        HangarReport.SHIPS -> listOf("数量", "舰船名（中）", "舰船名（英）", "入库时间", "机库所在页", "可礼物", "可融",
            "状态", "保险", "单船可融价值（美元）", "舰船标价（美元）", "节约（美元）", "节约率（%）",
            "所属物品 ID", "整包回收额（美元，各船共用）")
    }
    val relationships = "http://schemas.openxmlformats.org/package/2006/relationships"
    val office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    val sheet = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    ZipOutputStream(output.buffered()).use { zip ->
        fun part(path: String, body: String) {
            zip.putNextEntry(ZipEntry(path))
            zip.write(body.toByteArray(Charsets.UTF_8))
            zip.closeEntry()
        }
        part("[Content_Types].xml", """<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>""")
        part("_rels/.rels", """<Relationships xmlns="$relationships"><Relationship Id="rId1" Type="$office/officeDocument" Target="xl/workbook.xml"/></Relationships>""")
        part("xl/workbook.xml", """<workbook xmlns="$sheet" xmlns:r="$office"><sheets><sheet name="${report.title}" sheetId="1" r:id="rId1"/></sheets></workbook>""")
        part("xl/_rels/workbook.xml.rels", """<Relationships xmlns="$relationships"><Relationship Id="rId1" Type="$office/worksheet" Target="worksheets/sheet1.xml"/></Relationships>""")
        zip.putNextEntry(ZipEntry("xl/worksheets/sheet1.xml"))
        val writer = zip.bufferedWriter(Charsets.UTF_8)
        writer.append("""<worksheet xmlns="$sheet"><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" state="frozen"/></sheetView></sheetViews><cols><col min="1" max="1" width="8" customWidth="1"/><col min="2" max="${headers.size}" width="22" customWidth="1"/></cols><sheetData>""")
        var rowNumber = 0
        fun row(values: List<Any?>) {
            rowNumber++
            writer.append("<row r=\"$rowNumber\">")
            values.forEachIndexed { index, value ->
                val ref = "${'A' + index}$rowNumber"
                if (value is Number) writer.append("<c r=\"$ref\"><v>$value</v></c>")
                else {
                    // Inline strings also keep user-supplied names beginning with '=' literal.
                    val text = value?.toString().orEmpty().take(32767)
                        .filter { it >= ' ' || it == '\n' || it == '\t' }.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
                    writer.append("<c r=\"$ref\" t=\"inlineStr\"><is><t xml:space=\"preserve\">$text</t></is></c>")
                }
            }
            writer.append("</row>")
        }
        fun money(text: String?) = text?.replace("$", "")?.replace(",", "")?.trim()?.toDoubleOrNull()?.takeIf(Double::isFinite)
        fun label(available: Boolean) = if (available) "是" else "否"
        row(headers)
        for (stack in stackHangarItems(items)) {
            val item = stack.first.copy(quantity = stack.quantity, idList = stack.members.map { it.id }.filter { it > 0 })
            val paid = money(item.price)
            val current = money(item.currentValue)
            val savings = if (paid != null && current != null) current - paid else null
            val values = listOf(paid, current, savings, if (savings != null && current != null && current > 0) 100 * savings / current else null)
            val dates = stack.members.map { it.date }.filter { it.isNotBlank() && it != "—" }.distinct()
            val pages = stack.members.map { it.page }.filter { it > 0 }.distinct()
            val details = listOf(dates.joinToString("\n"), pages.singleOrNull() ?: pages.joinToString(", "),
                label(item.isGiftable), label(item.isReclaimable))
            val contents = item.includedItems.joinToString("\n")
            val name = item.originalName.takeUnless { it.isBlank() || it == "—" } ?: item.title
            when (report) {
                HangarReport.FULL -> row(listOf(item.quantity, item.idList.joinToString(", "), translate(name), name) +
                    details + listOf(contents, item.status, item.insurance, label(item.isUpgrade),
                    item.includedEntries.joinToString("\n") { it.title }) + values)
                HangarReport.UPGRADES -> if (item.isUpgrade) {
                    val from = item.upgradeFrom.orEmpty()
                    val to = item.upgradeTo.orEmpty()
                    row(listOf(item.quantity, name, translate(from), from, translate(to), to) + details +
                        listOf(contents, money(item.upgradeFromPrice), money(item.upgradeToPrice)) + values)
                }
                HangarReport.SHIPS -> if (!item.isUpgrade) {
                    for ((name, entries) in item.ownedShips().groupBy { it.name }) {
                        val ship = entries.first()
                        val market = money(ship.currentValue)
                        val unitCost = paid.takeIf { ship.standalone }
                        val difference = if (market != null && unitCost != null) market - unitCost else null
                        row(listOf(item.quantity * entries.size, translate(name), name) + details + listOf(item.status, item.insurance,
                            unitCost, market, difference, if (difference != null && market != null && market > 0) difference * 100 / market else null,
                            item.idList.joinToString(", "), paid.takeUnless { ship.standalone }))
                    }
                }
            }
        }
        writer.append("</sheetData><autoFilter ref=\"A1:${'A' + headers.lastIndex}$rowNumber\"/></worksheet>")
        writer.flush()
        zip.closeEntry()
    }
}
