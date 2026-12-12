package com.refuge.next.flutter

import com.refuge.next.data.*
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

internal class KnowledgeUiBridge(private val data: RefugeData) {
    private val repo = TerminalKnowledgeRepository.shared(data.context)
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
                val links = m.objects("blueprintRewards").flatMap { reward ->
                    cat.source.obj("blueprintPools").obj(reward.optString("blueprintPool")).objects("blueprints").map { b ->
                        mapOf("kind" to "blueprints", "id" to b.optString("name"), "title" to b.optString("name"))
                    }
                }
                return mapOf("title" to cat.text(m,"title",zh), "description" to cat.text(m,"description",zh), "source" to "SCMDB",
                    "titleMarkup" to cat.markedText(m,"title",zh), "descriptionMarkup" to cat.markedText(m,"description",zh),
                    "version" to cat.version, "links" to links, "sections" to listOf(section("委托概况",listOf(
                        "委托方" to cat.text(m,"contractorName",zh), "类型" to cat.text(m,"missionType",zh),
                        "报酬" to m.number("rewardUEC")?.let { it.toLong().toString() + " UEC" },
                        "星系" to m.strings("availableSystems").joinToString(" / "))), section("接取与执行",listOf(
                        "合法性" to if (!m.has("illegal")) null else if (m.optBoolean("illegal")) "非法任务" else "合法任务",
                        "共享" to if (!m.has("canBeShared")) null else if (m.optBoolean("canBeShared")) "可共享" else "不可共享",
                        "最低声望" to cat.translated(m.obj("minStanding").optString("nameKey"), m.obj("minStanding").optString("name"), zh),
                        "接取条件" to m.obj("prerequisites").objects("location").joinToString { it.optString("name") },
                        "任务地点" to cat.locations(m, "locations").joinToString(" / "), "目的地" to cat.locations(m,"destinations").joinToString(" / ")))) )
            }
            val terms = BilingualQuery(query)
            val all = cat.missions
            val rows = all.filter { m -> (filters?.get("system").let { it == null || it == "" || it in m.strings("availableSystems") }) &&
                filters?.get("type").let { it == null || it == "" || it == m.optString("missionType") } &&
                (terms.empty || terms.matches(listOf(cat.text(m,"title",true),m.optString("title"),cat.text(m,"description",true),m.optString("description"),cat.text(m,"contractorName",true),m.optString("contractorName")))) }
                .let { if (filters?.get("rewardSort") == true) it.sortedByDescending { m -> m.optDouble("rewardUEC",0.0) } else it }
            return mapOf("rows" to rows.page(a).map { m -> mapOf("id" to m.optString("id"), "name" to cat.text(m,"title",zh),
                "titleMarkup" to cat.markedText(m,"title",zh), "reward" to m.number("rewardUEC")?.let { String.format(Locale.US, "%,.0f aUEC", it) },
                "subtitle" to listOf(cat.text(m,"contractorName",zh),m.strings("availableSystems").joinToString("/")).filter(String::isNotBlank).joinToString("  ")) },
                "total" to rows.size, "source" to "SCMDB", "version" to cat.version, "hasChinese" to (cat.language != null),
                "facets" to listOf(facet("system","星系",all.flatMap { it.strings("availableSystems") }),
                    facet("type","类型",all.map { it.optString("missionType") })))
        }
        if (method == "knowledge.detail") {
            val numeric = id.toLongOrNull() ?: repo.blueprints(id,"",1,false).rows.firstOrNull {
                it.optString("blueprintName").equals(id,true) || it.optString("blueprintNameCn") == id
            }?.optLong("id") ?: error("未找到蓝图")
            val b = if (refresh) repo.blueprint(numeric,true) else repo.cachedBlueprint(numeric) ?: repo.blueprint(numeric)
            fun label(o: JSONObject, field: String) = o.optString(if (zh) field+"Cn" else field).ifBlank { o.optString(field) }
            val values = a["materials"] as? Map<*, *>
            val craftSeconds = b.optInt("craftTimeSeconds").takeIf { it > 0 }
            val materials = b.objects("slots").map { slot ->
                val key = slot.optInt("slotIndex").toString()
                val opts = slot.objects("options")
                val pick = values?.get(key) as? Map<*, *>
                val idx = pick?.get("option")?.toString()?.toIntOrNull() ?: 0
                val rows = opts.getOrNull(idx)?.let { opt ->
                    val quality = (pick?.get("quality") as? Number)?.toInt()?.coerceIn(opt.optInt("minQuality").coerceIn(0,1000),1000) ?: maxOf(500,opt.optInt("minQuality"))
                    listOf("数量" to
                        (opt.number("standardCargoUnits")?.let { "$it SCU" } ?: opt.optInt("quantity",1).toString())) +
                        blueprintModifiers(opt,quality,zh).map { it.first to String.format(Locale.US,"%+.2f%%",it.second) }
                }
                mapOf("id" to key,"rows" to rows.orEmpty().map { (label,value) -> mapOf("label" to label,"value" to value) },"label" to label(slot,"slotDisplayName"),"options" to opts.mapIndexed { i,opt ->
                    mapOf("id" to i.toString(),"name" to label(opt,"materialName"),"minQuality" to opt.optInt("minQuality").coerceIn(0,1000)) })
            }
            fun array(key: String) = b.optJSONArray(key) ?: runCatching { JSONArray(b.optString(key)) }.getOrDefault(JSONArray())
            val ids = array("rewardMissionIds")
            val names = array(if (zh && b.optString("rewardMissionsCn").isNotBlank()) "rewardMissionsCn" else "rewardMissions")
            return mapOf("title" to b.blueprintTitle(zh),"source" to "SCM", "version" to b.optString("dataVersion"),"imageUrl" to b.optString("thumbnailUrlHd"),
                "craftSeconds" to craftSeconds, "originalName" to b.optString("blueprintName").takeUnless { it == "null" }, "materials" to materials, "links" to (0 until ids.length()).map { i ->
                    mapOf("kind" to "missions", "id" to ids.optString(i), "title" to names.optString(i).ifBlank { "查看任务" }) })
        }
        val offset = a.int("offset").coerceAtLeast(0)
        val category = filters?.get("category")?.toString().orEmpty()
        val reward = filters?.get("rewardOnly") == true
        val page = offset / 40 + 1
        val result = if (refresh) repo.blueprints(query, category, page, reward, true) else
            repo.cachedBlueprintPage(query,category,page,reward) ?: repo.blueprints(query,category,page,reward)
        val visible = result.rows.drop(offset % 40).take(a.int("limit",40).coerceIn(1,40))
        return mapOf("total" to result.total,"version" to result.version,"rows" to visible.map {
            mapOf("id" to it.optString("id"), "name" to it.blueprintTitle(zh), "subtitle" to it.optString("categoryName"), "imageUrl" to it.optString("thumbnailUrlHd"))
        },"facets" to listOf(facet("category","类别",result.rows.map { it.optString("categoryName") })))
    }
}
