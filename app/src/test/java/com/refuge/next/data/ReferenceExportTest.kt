package com.refuge.next.data

import com.refuge.next.flutter.buildReferenceIndex
import java.io.File
import java.util.zip.ZipFile
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

/**
 * The export is deliberately JVM-only. Read from public source assets in a clean checkout. Do not
 * use the Android files directory, network or user data.
 */
internal object ReferenceExport {
    private val assets = File("src/main/assets")
    val output = File(assets, "data/reference_search.tsv")
    val version = File(assets, "data/reference_build.txt").readText().trim()

    private fun table(name: String) = JSONObject(File(assets, "data/$name.json").readText())

    private fun mapping(obj: JSONObject) =
        obj.keys().asSequence().associateWith { obj.getString(it) }

    private fun wiki(): List<TerminalItem> {
        val groups =
            linkedMapOf(
                "vehicles" to TerminalCategory.VEHICLES,
                "vehicle-weapons" to TerminalCategory.SHIP_COMPONENTS,
                "weapons" to TerminalCategory.PERSONAL,
                "weapon-attachments" to TerminalCategory.ATTACHMENTS,
                "Shield" to TerminalCategory.SHIELDS,
                "Cooler" to TerminalCategory.COOLERS,
                "PowerPlant" to TerminalCategory.POWER_PLANTS,
                "QuantumDrive" to TerminalCategory.QUANTUM_DRIVES,
            )
        val entries =
            File(assets, "data/wiki_directory.json").inputStream().readWikiGroups(groups) {
                row,
                category ->
                check(sameEquipmentBuild(row.getString("version"), version))
                requireNotNull(terminalItem(row, category))
            }
        return entries.withInventoryNames(
            supplementalWeapons(File(assets, "armory/extra.json").readText())
        )
    }

    fun build(): ReferenceIndex {
        val catalog =
            ZipFile(File(assets, "data/stock_fittings.zip")).use { StockFittings(it).catalog }
        check(sameEquipmentBuild(catalog.version, version))
        val names = table("game_local_names")
        val translator =
            LegacyNameTranslator(
                mapping(table("translation.1.2.6")),
                mapping(names.getJSONObject("ships")),
                mapping(names.getJSONObject("items")),
            ) {
                mapping(table("item_names"))
            }
        val missionFile = table("missions_live")
        val contract = missionFile.getJSONObject("game")
        check(sameEquipmentBuild(contract.getString("version"), version))
        val missions = MissionCatalog(version, contract, missionFile.getJSONObject("language"))
        val market = MarketDirectory(table("field/market"))
        check(matchingKnowledgeVersions(market.version, version))
        val blueprints = table("blueprints_live")
        check(matchingKnowledgeVersions(blueprints.getString("version"), version))
        return buildReferenceIndex(
            wiki(),
            catalog,
            missions,
            blueprints.objects("rows"),
            RetailDirectory(table("field/retail"), market.version),
            table("field/mining").objects("ores"),
            market,
            PriceBook.parse(table("field/prices"), market),
            translator,
            StarGuide(table("star_guide")),
            WeaponViews({ name -> File(assets, "armory/$name").inputStream() }),
            ShipGallery(
                table("ship_views"),
                table("vmxeo_gallery"),
                table("bis_art"),
                table("holoviews"),
            ),
        )
    }

    fun serialize(index: ReferenceIndex): String {
        check(index.entries.map { it.key }.distinct().size == index.entries.size) {
            "Ambiguous reference keys"
        }
        return index.entries.joinToString("\n", prefix = "refuge-1\t$version\n", postfix = "\n") {
            it.packed()
        }
    }

    @JvmStatic
    fun main(args: Array<String>) {
        require(args.isEmpty())
        val entries = build()
        val payload = serialize(entries)
        output.writeText(payload)
        println("Offline search: $version  " + entries.entries.groupingBy { it.kind }.eachCount())
    }
}

class ReferenceExportTest {
    @Test
    fun bundledSearchIsCurrentAndResolvesExactlyAsTheLiveProjection() {
        val source = ReferenceExport.build()
        val expected = ReferenceExport.serialize(source)
        assertTrue(
            "Rebuild the public record index with :app:projectReferenceIndex",
            ReferenceExport.output.readText() == expected,
        )
        val index =
            ReferenceIndex.read(ReferenceExport.output.inputStream(), ReferenceExport.version)
        for (term in
            listOf(
                "P4-AR",
                "P4AR",
                "CQ7",
                "军A",
                "civil A",
                "防空",
                "Centaurus",
                "复仇者",
                "斯坦顿",
                "Citadel",
                "黄金",
                "3170",
                "长途",
                "Beryl",
                "RS 3170",
                "Ambush Op",
                "Avenger Titan",
                "M5A",
                "K2",
                "阿林顿",
                "MPUV",
            )) {
            val full = source.search(term)
            val packed = index.search(term)
            assertEquals(term, full.map { it.key }, packed.map { it.key })
        }
        for (row in source.entries) {
            assertEquals(row.key, row.display(false), index.resolve(row.key, false))
            assertEquals(row.key, row.display(true), index.resolve(row.key, true))
        }
        assertTrue(index.search("K2 型步枪").any { it.bucket == "PERSONAL" })
        assertTrue(
            index.search("P4 AR 绊索").any {
                it.bucket == "PERSONAL" && it.display(true)["photo"] != null
            }
        )
        assertTrue(index.search("P4AR").any { it.kind == "blueprints" })
        assertTrue(index.search("P4AR").any { it.kind == "terminal" })
        assertEquals("Quantainium", index.search("RS 3170").first { it.kind == "minerals" }.id)
        assertTrue(index.search("半人马座").any { it.bucket == TerminalCategory.VEHICLES.name })
        assertFalse(index.search("Wikelo").any { it.bucket == TerminalCategory.VEHICLES.name })

        val vehicles = JSONObject(File("src/main/assets/data/wiki_directory.json").readText()).objects("vehicles")
        for ((name, capacity) in mapOf(
            "RSI_Constellation_Taurus_GS" to 174,
            "RSI_Constellation_Phoenix_GS" to 80,
            "RSI_Galaxy" to 64,
            "RSI_Constellation_Mk5_Centaurus" to null,
        )) {
            val model = vehicles.single { it.getString("class_name").equals(name, true) }
            val chosen = vehicles.filter {
                it.getString("name") == model.getString("name") &&
                    index.resolve("terminal/" + it.getString("uuid"), true) != null
            }
            assertEquals(name, listOf(model.getString("uuid")), chosen.map { it.getString("uuid") })
            if (capacity != null) assertEquals(capacity, model.getInt("cargo_capacity"))
        }
        val fury = vehicles.single { it.getString("class_name").equals("MISC_Fury", true) }
        assertTrue(index.search("微型").any { it.id == fury.getString("uuid") })
        assertFalse(index.search("冷落").any { it.bucket == TerminalCategory.VEHICLES.name })
    }
}
