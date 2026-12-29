package com.refuge.next.flutter

import com.refuge.next.data.*
import org.json.JSONObject

/** Build the exact same public index for a release and for a newer online directory. */
internal fun buildReferenceIndex(
    wiki: List<TerminalItem>,
    equipment: ErkulCatalog,
    missions: MissionCatalog?,
    blueprints: List<JSONObject>,
    retail: RetailDirectory,
    ores: Collection<JSONObject>,
    directory: MarketDirectory,
    book: PriceBook,
    translation: TranslationRepository,
    guide: StarGuide,
    weapons: WeaponViews,
    ships: ShipGallery,
): ReferenceIndex {
    val rows = canonicalDirectory(wiki, equipment::hasLoadout)
    val active =
        currentCatalogRows(
            rows.map(equipment::currentEquipment) + additionalErkulEquipment(rows, equipment),
            equipment.version,
        )
    val entries = buildList {
        for (item in active) {
            if (
                item.className == "vlk_spewgun_ballistic_reference" ||
                    item.className.orEmpty().endsWith("_test_inf_ammo")
            )
                continue
            val cn = item.localizedNames(true, translation)
            val group = gunFamily(item)
            val size = item.size?.let { "S$it" }
            val display =
                if (item.category == TerminalCategory.VEHICLES) ships.hero(item, preview = true)
                else guide.image(item) ?: item.imageUrl
            add(
                ReferenceEntry(
                    "terminal",
                    item.id,
                    item.wikiName(false),
                    cn.wikiName(true),
                    item.category.name,
                    item.manufacturer,
                    cn.manufacturer,
                    weapons.photo(item),
                    display,
                    listOf(
                        item.name,
                        item.className,
                        item.category.label,
                        guide.chineseName(item),
                        size,
                        item.filterAttributes["inventoryName"],
                    ) + item.tags + cn.tags,
                    EquipmentRating.read(equipment.referenceEquipment(item), item),
                    group,
                    group == null || item.className.equals(group, true),
                )
            )
        }
        for (row in blueprints) {
            add(
                ReferenceEntry(
                    "blueprints",
                    row.getLong("id").toString(),
                    weapons.blueprintName(row, false),
                    weapons.blueprintName(row, true),
                    photo = weapons.blueprintPhoto(row),
                    image = row.optString("thumbnailUrl"),
                    aliases =
                        listOf(
                            row.optString("internalName"),
                            row.optString("categoryName"),
                            "蓝图",
                            "blueprint",
                        ),
                )
            )
        }

        val referenced = active.mapTo(hashSetOf()) { it.id.lowercase() }
        for (item in retail.items.values) {
            if (item.id in referenced) continue
            add(
                ReferenceEntry(
                    "retail",
                    item.id,
                    item.name,
                    item.chinese,
                    subtitle = item.category,
                    subtitleCn = item.categoryZh,
                    photo = item.inventoryPhoto,
                    image = item.image,
                    aliases = listOf(item.thumbnail, "购买", "商店", "shop"),
                )
            )
        }
        for (ore in ores) {
            val places = ore.objects("sites")
            add(
                ReferenceEntry(
                    "minerals",
                    ore.getString("key"),
                    ore.getString("key"),
                    ore.getString("zh"),
                    subtitle = ore.number("scan")?.toInt()?.let { "RS $it" }.orEmpty(),
                    aliases =
                        places.flatMap {
                            listOf(
                                it.optString("name"),
                                it.optString("zh"),
                                it.optString("system"),
                            )
                        } +
                            listOf(
                                "采矿",
                                "精炼",
                                "mining",
                                "minerals",
                                ore.number("ground")?.toInt()?.let { "RS $it" },
                                directory.byName[ore.getString("key").lowercase()]?.code,
                                if (ore.optString("key") == "Quantainium") "量子矿物" else null,
                            ),
                )
            )
        }
        for (item in book.listings.values.map { it.first().cargo }) {
            add(
                ReferenceEntry(
                    "commodities",
                    item.id.toString(),
                    item.name,
                    item.chinese,
                    subtitle = item.code,
                    aliases = listOf(item.code, "行情", "贸易", "货物", "trade", "market"),
                )
            )
        }
        if (missions != null)
            for (m in missions.missions) {
                val systems = missions.systems(m)
                val places = missions.objectiveTerms(m)
                val who = missions.text(m, "contractorName", false)
                val whoCn = missions.text(m, "contractorName", true)
                fun caption(name: String) =
                    (listOf(name) + systems).filter(String::isNotBlank).joinToString("  ")
                add(
                    ReferenceEntry(
                        "missions",
                        m.optString("id"),
                        missions.present(m, "title", false, false),
                        missions.present(m, "title", true, false),
                        subtitle = caption(who),
                        subtitleCn = caption(whoCn),
                        aliases =
                            places +
                                listOf(
                                    missions.text(m, "missionType", true),
                                    m.optString("missionType"),
                                    "任务",
                                    "mission",
                                ),
                    )
                )
            }
    }

    return ReferenceIndex(entries)
}
