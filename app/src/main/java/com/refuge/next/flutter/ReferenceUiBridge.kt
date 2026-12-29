package com.refuge.next.flutter

import com.refuge.next.data.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** Search uses local catalogs. Opening a result revalidates that specific record. */
internal class ReferenceUiBridge(
    private val data: RefugeData,
    private val guide: StarGuide,
    private val weapons: WeaponViews,
    private val ships: ShipGallery,
) {
    private val library = ReferenceLibrary(data.context)
    private val knowledge by lazy { TerminalKnowledgeRepository.shared(data.context) }
    private val lock = Mutex()

    private class Snapshot(
        val wiki: List<TerminalItem>,
        val equipment: ErkulCatalog?,
        val missions: MissionCatalog?,
        val revision: Int,
        val index: ReferenceIndex,
    )

    private var previous: Snapshot? = null

    private val build by lazy {
        data.context.assets.open("data/reference_build.txt").bufferedReader().use {
            it.readText().trim()
        }
    }
    private val bundled by lazy {
        data.context.assets.open("data/reference_search.tsv").use { ReferenceIndex.read(it, build) }
    }

    private suspend fun index(): ReferenceIndex = lock.withLock {
        // No inventory, mission text, shop prices or fitted weapon trees are
        // needed to display a result. Rebuild only if a newer source is in use.
        val revision = data.translation.revision
        val available = ErkulLoadoutRepository.shared(data.context).cachedCatalog("LIVE")
        if (
            revision == bundledTranslationVersion &&
                buildNumber(available?.version) <= buildNumber(build) &&
                data.terminal.cachedItems().none {
                    buildNumber(it.sourceVersion) > buildNumber(build)
                } &&
                !knowledge.hasNewerMissions()
        ) {
            return@withLock bundled
        }
        val wiki = data.terminal.awaitCachedItems()
        val missions = knowledge.cachedMissionCatalog()
        val equipment =
            ErkulLoadoutRepository.shared(data.context).cachedCatalog("LIVE")
                ?: StockFittings.shared(data.context).catalog
        previous?.let {
            if (
                wiki === it.wiki &&
                    equipment === it.equipment &&
                    missions === it.missions &&
                    revision == it.revision
            )
                return@withLock it.index
        }
        val market = data.market
        buildReferenceIndex(
                wiki,
                equipment,
                missions,
                knowledge.blueprintRecords,
                market.retail,
                market.ores.values,
                market.directory,
                market.prices(),
                data.translation,
                guide,
                weapons,
                ships,
            )
            .also {
                previous = Snapshot(wiki, equipment, missions, revision, it)
            }
    }

    suspend fun call(method: String, a: Args): Map<String, Any?> =
        withContext(Dispatchers.IO) {
            val zh =
                a["chinese"] as? Boolean
                    ?: data.settings.load().let { it.translationEnabled && !it.english }
            if (method == "terminal.search") {
                val matches = index().search(a.string("query").take(192))
                val scope = a.string("scope")
                val rows = if (scope.isBlank()) matches else matches.filter { it.bucket == scope }
                return@withContext mapOf(
                    "total" to rows.size,
                    "rows" to rows.page(a).map { it.display(zh) },
                    "counts" to matches.groupingBy { it.bucket }.eachCount(),
                )
            }
            val owner = data.auth.currentAccountSnapshotKey() ?: "public"
            val id = a.string("id")
            val kind = a.string("kind")
            val key = "$kind/$id"
            if (method in setOf("terminal.bookmark", "terminal.visit")) {
                require(
                    kind in
                        setOf(
                            "terminal",
                            "missions",
                            "blueprints",
                            "minerals",
                            "commodities",
                            "retail",
                        ) && id.isNotBlank() && id.length <= 160
                )
            }
            val saved =
                library.update(owner) {
                    when (method) {
                        "terminal.bookmark" -> it.bookmark(key, a["saved"] == true)
                        "terminal.visit" -> it.visit(key)
                        "terminal.clearRecent" -> it.copy(recent = emptyList())
                        else -> it
                    }
                }
            if (method != "terminal.library")
                return@withContext mapOf("saved" to (key in saved.saved))
            val lookup = if (saved.saved.isEmpty() && saved.recent.isEmpty()) null else index()
            check((data.auth.currentAccountSnapshotKey() ?: "public") == owner) { "账户已切换" }
            fun resolve(keys: List<String>) = keys.mapNotNull { lookup?.resolve(it, zh) }
            mapOf("saved" to resolve(saved.saved), "recent" to resolve(saved.recent))
        }
}
