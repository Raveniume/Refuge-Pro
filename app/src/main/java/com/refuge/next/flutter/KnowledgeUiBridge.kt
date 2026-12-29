package com.refuge.next.flutter

import com.refuge.next.data.*
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

/** Group the same set even when the two feeds sort it differently. Names can contain commas. */
internal fun missionPlaces(available: List<String>, locations: List<String>, destinations: List<String>): List<Map<String,Any>> {
    val grouped = linkedMapOf<Set<String>, Pair<MutableList<String>,List<String>>>()
    for ((kind,raw) in listOf("接取地点" to available, "任务地点" to locations, "目的地" to destinations)) {
        val list = raw.map(String::trim).filter { it.isNotEmpty() && it!="—" }.distinctBy { it.lowercase(Locale.ROOT) }
        if (list.isEmpty()) continue
        val identity = list.mapTo(mutableSetOf()) { it.lowercase(Locale.ROOT) }
        grouped.getOrPut(identity) { mutableListOf<String>() to list }.first.add(kind)
    }
    return grouped.values.map { (roles,names) -> mapOf("roles" to roles,"names" to names) }
}

internal class KnowledgeUiBridge(private val data: RefugeData) {
    private val armory = WeaponViews(data.context)
    private val repo = TerminalKnowledgeRepository.shared(data.context)
    private fun craftPlan(b: JSONObject, a: Args, zh: Boolean): Args {
        val market = data.market
        val version = b.optString("dataVersion")
        val current = matchingKnowledgeVersions(version, market.minerals.getString("version"))
        val plan = CraftPlan(b, a.int("count",1), a["materials"] as? Map<*, *>)
        val materialNames = market.minerals.obj("labels")
        fun name(item:JSONObject): String {
            val key=item.getString("materialName")
            return if(zh && current) (materialNames.opt(key) as? String) ?: key else key
        }
        fun label(row: JSONObject, field: String): String =
            (if (zh) row.opt(field + "Cn") as? String else null)?.takeIf { it.isNotBlank() } ?: row.getString(field)
        val local = repo.summary(b.getLong("id"), version)?.let { repo.craftDirectory.detail(it,version) }
        val canonical = local?.objects("slots").orEmpty().associateBy { it.getInt("slotIndex") }
        return mapOf(
            "craftSeconds" to plan.seconds, "count" to plan.count, "volume" to plan.volume,
            "materials" to plan.slots.map { pick ->
                val slot = canonical[pick.slot.getInt("slotIndex")]
                val localOption = slot?.objects("options")?.firstOrNull { it.optString("materialName")==pick.material }
                val effects = craftEffects(pick.option,pick.quality,zh)
                val labels = localOption?.let { craftEffects(it,pick.quality,zh) }?.takeIf {
                    it.size==effects.size && it.zip(effects).all { (a,b) -> a.key.equals(b.key, true) }
                }
                mapOf(
                    "id" to pick.slot.getInt("slotIndex").toString(), "label" to label(slot?.takeIf { localOption!=null } ?: pick.slot,"slotDisplayName"),
                    "quality" to pick.quality, "selected" to pick.index.toString(),
                    "rows" to listOf(mapOf("label" to "数量", "value" to pick.quantityText())) +
                        effects.mapIndexed { n,e -> mapOf("label" to (labels?.get(n)?.name ?: e.name), "value" to e.formatted()) },
                    "options" to pick.slot.objects("options").mapIndexed { index,opt ->
                        mapOf("id" to index.toString(), "name" to name(opt),
                            "material" to opt.getString("materialName"),
                            "grades" to if (current) market.gradeChoices(opt.getString("materialName"))
                                .filter { it>=opt.optInt("minQuality") } else emptyList<Int>(),
                            "code" to market.directory.byName[opt.getString("materialName").lowercase()]?.code,
                            "minQuality" to opt.optInt("minQuality").coerceIn(0,1000),
                            "imageUrl" to repo.materialIcon(opt,version))
                    })
            },
            "shopping" to plan.shopping.map { pick ->
                val material = pick.material
                val ore = if (current && material in market.ores) material else null
                val id = if (current) market.directory.byName[material.lowercase()]?.id?.takeIf {
                    it in market.prices().listings
                } else null
                mapOf("name" to name(pick.option), "originalName" to material,
                    "amount" to pick.quantityText(), "quality" to pick.quality, "ore" to ore, "cargo" to id?.toString())
            })
    }

    suspend fun call(method: String, a: Args): Any {
        val zh = a["chinese"] as? Boolean ?: data.settings.load().let { it.translationEnabled && !it.english }
        val filters = a["filters"] as? Map<*, *>
        val query = a.string("query").trim()
        val refresh = a["refresh"] == true
        val id = a.string("id")
        if (a.string("kind") == "missions") {
            val cached = repo.currentMissionCatalog() ?: repo.cachedMissionCatalog()
            val cat = when {
                refresh || cached == null -> repo.missions()
                cached.language == null && (zh || query.any { it.code in 0x3400..0x9fff }) -> try { repo.missions() } catch (_: java.io.IOException) { cached }
                else -> cached
            }
            if (method == "knowledge.detail") {
                val m = cat.find(id) ?: error("未找到任务")
                val links = cat.rewards(m).mapNotNull { (b,probability) ->
                    val plan = repo.blueprintByGuid(b.optString("blueprintRecord"),cat.version)
                    val key = plan?.optLong("id")?.toString() ?: b.optString("name")
                    if(key.isBlank()) return@mapNotNull null
                    mapOf("kind" to "blueprints", "id" to key, "title" to (plan?.let { armory.blueprintName(it,zh) } ?: b.optString("name")),
                        "photo" to armory.blueprintPhoto(plan), "imageUrl" to plan?.optString("thumbnailUrl"), "chance" to chanceText(probability))
                }.distinctBy { it["id"] }
                fun flag(key: String)= if (!m.has(key) || m.isNull(key)) null else if (m.optBoolean(key)) "是" else "否"
                fun duration(key: String) = m.number(key)?.takeIf { it>0 }?.let {
                    java.math.BigDecimal.valueOf(it).stripTrailingZeros().toPlainString() + " min"
                }
                val requirements = m.obj("prerequisites")
                return contractOptions(data,cat,m,zh) + mapOf("id" to m.getString("id"), "title" to cat.present(m,"title",zh,false), "description" to cat.present(m,"description",zh,false),
                    "titleMarkup" to cat.present(m,"title",zh),
                    "rawTitle" to cat.markedText(m,"title",zh),
                    "descriptionMarkup" to cat.markedText(m,"description",zh),
                    "missionPlaces" to missionPlaces(
                        requirements.objects("location").mapNotNull { it.missionLocation(zh) },
                        cat.locations(m,"locations",zh), cat.locations(m,"destinations",zh)),
                    "version" to cat.version, "links" to links, "sections" to listOf(section("委托概况",listOf(
                        "委托方" to cat.text(m,"contractorName",zh), "类型" to cat.text(m,"missionType",zh),
                        "报酬" to m.number("rewardUEC")?.let { String.format(Locale.US, "%,.0f aUEC",it) },
                        "星系" to cat.systems(m).joinToString(" / "))), section("接取与执行",listOf(
                        "合法性" to if (!m.has("illegal")) null else if (m.optBoolean("illegal")) "非法任务" else "合法任务",
                        "共享" to if (!m.has("canBeShared")) null else if (m.optBoolean("canBeShared")) "可共享" else "不可共享",
                        "最低声望" to cat.standing(m,"minStanding",zh),
                        "最高声望" to cat.standing(m,"maxStanding",zh),
                        "所需前置任务数" to requirements.obj("completedContractTags").number("requiredCountValue")?.toInt(),
                        "派罗区域" to m.strings("pyroRegion").joinToString(" / "),
                        "仅限一次" to flag("onceOnly"),
                        "放弃后可重接" to flag("canReacceptAfterAbandoning"),
                        "失败后可重接" to flag("canReacceptAfterFailing"),
                        "冷却时间" to duration("personalCooldownTime"),
                        "放弃后冷却" to duration("abandonedCooldownTime"),
                    ))) )
            }
            val terms = BilingualQuery(query)
            val all = cat.missions
            val rows = all.filter { m -> (filters?.get("system").let { it == null || it == "" || it in cat.systems(m) }) &&
                filters?.get("type").let { it == null || it == "" || it == m.optString("missionType") } &&
                (filters?.get("share") != true || m.optBoolean("canBeShared")) &&
                (filters?.get("schematics") != true || cat.hasBlueprintReward(m)) &&
                (filters?.get("cargo") != true || cat.shipments(m).isNotEmpty()) &&
                (filters?.get("law").let { it != "legal" && it != "illegal" ||
                    !m.isNull("illegal") && m.optBoolean("illegal") == (it == "illegal") }) &&
                (filters?.get("payout").toString().toIntOrNull()?.let { m.optDouble("rewardUEC",0.0) >= it } ?: true) &&
                (terms.empty || terms.matches(listOf(cat.text(m,"title",true),m.optString("title"),cat.text(m,"description",true),m.optString("description"),cat.text(m,"contractorName",true),m.optString("contractorName")) +
                    cat.objectiveTerms(m))) }
                .let { if (filters?.get("rewardSort") == true) it.sortedByDescending { m -> m.optDouble("rewardUEC",0.0) } else it }
            return mapOf("rows" to rows.page(a).map { m -> mapOf("id" to m.optString("id"), "name" to cat.present(m,"title",zh,false),
                "hint" to cat.routeHint(m,zh), "blueprint" to cat.hasBlueprintReward(m),
                "titleMarkup" to cat.present(m,"title",zh), "reward" to m.number("rewardUEC")?.let { String.format(Locale.US, "%,.0f aUEC", it) },
                "subtitle" to listOf(cat.text(m,"contractorName",zh),cat.systems(m).joinToString("/")).filter(String::isNotBlank).joinToString("  ")) },
                "total" to rows.size,  "version" to cat.version, "hasChinese" to (cat.language != null),
                "facets" to listOf(facet("system","星系",all.flatMap { cat.systems(it) }),
                    mapOf("id" to "type","label" to "类型","values" to all.distinctBy{ it.optString("missionType") }.mapNotNull{ mission->
                        mission.optString("missionType").takeIf { it.isNotBlank() }?.let {
                            option(it,cat.text(mission,"missionType",zh).ifBlank { it })
                        }
                    }.sortedBy { it["name"] }),
                    mapOf("id" to "law", "label" to "合法性", "values" to listOf(option("legal","合法任务"),option("illegal","非法任务"))),
                    mapOf("id" to "payout", "label" to "最低报酬", "values" to listOf(10,25,50,100,250).map {
                        option((it*1000).toString(), "$it,000 aUEC") })))
        }
        if (method == "knowledge.detail" || method == "knowledge.calculate") {
            val numeric = id.toLongOrNull() ?: repo.blueprints(id,"",1,false).rows.firstOrNull {
                it.optString("blueprintName").equals(id,true) || it.optString("blueprintNameCn") == id
            }?.optLong("id") ?: error("未找到蓝图")
            val b = when {
                method == "knowledge.calculate" -> repo.cachedBlueprint(numeric) ?: error("请重新打开蓝图")
                refresh -> repo.blueprint(numeric,true)
                else -> repo.cachedBlueprint(numeric) ?: repo.blueprint(numeric)
            }
            val calculator = craftPlan(b,a,zh)
            if (method == "knowledge.calculate") return calculator
            fun array(key: String) = b.optJSONArray(key) ?: runCatching { JSONArray(b.optString(key)) }.getOrDefault(JSONArray())
            val ids = array("rewardMissionIds")
            val names = array(if (zh && b.optString("rewardMissionsCn").isNotBlank()) "rewardMissionsCn" else "rewardMissions")
            val version = b.optString("dataVersion")
            val summary = repo.summary(numeric,version)
            val guid = b.optString("recordGuid").ifBlank { summary?.optString("recordGuid").orEmpty() }
            val catalog = repo.cachedMissionCatalog()?.takeIf { matchingKnowledgeVersions(version,it.version) }
            val links = linkedMapOf<String,Map<String,Any?>>()
            fun addContract(m: JSONObject, chance: Double? = null) {
                val key=m.getString("id")
                val subtitle=listOfNotNull(catalog?.text(m,"contractorName",zh),catalog?.standing(m,"minStanding",zh),
                    m.strings("availableSystems").joinToString("/")).filter(String::isNotBlank).joinToString("  ")
                links.putIfAbsent(key,mapOf("kind" to "missions","id" to key,"title" to catalog?.present(m,"title",zh,false),
                    "subtitle" to subtitle,"chance" to chance?.let(::chanceText)))
            }
            catalog?.rewardMissions(guid)?.forEach { (m,chance) -> addContract(m,chance) }
            for (i in 0 until ids.length()) {
                val key=ids.optString(i)
                val match=catalog?.find(key)
                if(match!=null) addContract(match)
                else if(key.isNotBlank()) links.putIfAbsent(key,mapOf("kind" to "missions","id" to key,
                    "title" to names.optString(i).ifBlank { "查看任务" }))
            }
            val linked=b.obj("linkedItem")
            val item=data.terminal.awaitCachedItems().firstOrNull { it.id.equals(linked.optString("uuid"),true) }
            return mapOf("id" to numeric.toString(), "title" to armory.blueprintName(b,zh), "version" to version,
                "photo" to (armory.blueprintPhoto(b) ?: armory.blueprintPhoto(summary)),
                "imageUrl" to ((b.opt("thumbnailUrlHd") as? String) ?: summary?.optString("thumbnailUrl")),
                "product" to item?.let { mapOf("id" to it.id,"name" to it.localizedNames(zh,data.translation).name,"category" to it.category.name) },
                "originalName" to b.optString("blueprintName").takeUnless { it == "null" },
                "links" to links.values.toList()) + calculator
        }
        val offset = a.int("offset").coerceAtLeast(0)
        val category = filters?.get("category")?.toString().orEmpty()
        val reward = filters?.get("rewardOnly") == true
        val page = offset / 40 + 1
        val result = repo.blueprintListing(query, category, page, reward, refresh, a.string("pageToken"))
        val visible = result.rows.drop(offset % 40).take(a.int("limit",40).coerceIn(1,40))
        return mapOf("total" to result.total,"version" to result.version,"pageToken" to result.pageToken,
            "rows" to visible.map {
            mapOf("id" to it.optString("id"), "name" to armory.blueprintName(it,zh), "subtitle" to it.optString("categoryName"), "photo" to armory.blueprintPhoto(it), "imageUrl" to it.optString("thumbnailUrlHd"))
        },"facets" to listOf(facet("category","类别",(repo.blueprintRecords + result.rows).map { it.optString("categoryName") })))
    }
}

private fun chanceText(value: Double) = String.format(Locale.US,"%.2f",value*100).trimEnd('0').trimEnd('.')+"%"
