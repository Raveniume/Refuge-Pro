package com.refuge.next.data

import android.content.Context
import android.util.JsonReader
import android.util.JsonToken
import java.io.File
import java.io.FilterInputStream
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject

internal fun readFieldAsset(context: Context, table: String) =
    context.assets.open("data/field/$table.json").bufferedReader().use { JSONObject(it.readText()) }

internal class CraftDirectory(private val data: JSONObject) {
    private val templates = data.getJSONArray("slots")
    private val index = data.getJSONObject("index")
    val version: String = data.getString("version")

    fun detail(stub: JSONObject, release: String): JSONObject? {
        if (!matchingKnowledgeVersions(release, version)) return null
        val mapped = index.optJSONArray(stub.optString("recordGuid").lowercase()) ?: return null
        // Slots are shared between many finishes. Parse only the selected template.
        return JSONObject(stub.toString())
            .put("dataVersion", release)
            .put("_cacheVersion", release)
            .put("linkedItem", JSONObject().put("uuid", mapped.getString(0)))
            .put("slots", JSONArray(templates.getString(mapped.getInt(1))))
    }

    val products: Map<String, List<String>> by lazy {
        index.keys().asSequence().groupBy { index.getJSONArray(it).getString(0).lowercase() }
    }
    val byMaterial: Map<String, List<String>> by lazy {
        val materials = data.getJSONArray("materials")
        val inverse = linkedMapOf<String, MutableList<String>>()
        for (guid in index.keys()) {
            val id = index.getJSONArray(guid).getInt(1)
            val names = materials.getJSONArray(id)
            for (i in 0 until names.length()) inverse
                .getOrPut(names.getString(i)) { mutableListOf() }
                .add(guid)
        }
        inverse
    }
}

/** Never forward an RSI identity to community services. Only public GETs. */
internal class MarketRepository(
    context: Context,
    private val client: OkHttpClient =
        OkHttpClient.Builder()
            .recordNetwork()
            .followRedirects(false)
            .connectTimeout(8, TimeUnit.SECONDS)
            .readTimeout(20, TimeUnit.SECONDS)
            .callTimeout(30, TimeUnit.SECONDS)
            .build(),
) {
    private val app = context.applicationContext
    val directory by lazy { MarketDirectory(readFieldAsset(app, "market")) }
    val retail by lazy { RetailDirectory(readFieldAsset(app, "retail"), directory.version) }
    val minerals by lazy { readFieldAsset(app, "mining") }
    val ores by lazy { minerals.objects("ores").associateBy { it.getString("key") } }

    fun recipeCount(material: String): Int = minerals.obj("recipeCounts").optInt(material)

    fun gradeChoices(material: String): List<Int> {
        val levels = ores[material]?.optJSONArray("grades") ?: return emptyList()
        return (0 until levels.length()).map { levels.getInt(it) }
    }

    private val folder by lazy { File(app.filesDir, "verse-market").apply { mkdirs() } }

    private fun file(key: String) = File(folder, "$key-${directory.version}.json")

    private val quoteRequests = RepositoryRefresh<PriceBook>()
    private val purchaseRequests = RepositoryRefresh<Boolean>()
    private val purchaseLock = Mutex()
    @Volatile private var live: PriceBook? = null
    @Volatile private var stores: OfferBook? = null

    private val checkedAt = java.util.concurrent.ConcurrentHashMap<String, Long>()

    private fun recent(table: String, ttl: Long): Boolean =
        checkedAt[table]?.let { System.currentTimeMillis() - it in 0 until ttl } ?: false

    private fun <T> cached(table: String, valid: (T) -> Boolean, parse: (JSONObject) -> T): T {
        val path = file(table)
        if (path.isFile && path.length() in 1L..12_000_000L) {
            try {
                val json = JSONObject(path.readText())
                if (
                    json.optString("version") == directory.version &&
                        json.optLong("start") == directory.start &&
                        json.optString("mapping") == directory.mapping
                ) {
                    val result = parse(json)
                    if (valid(result)) {
                        checkedAt[table] =
                            if (table == "purchases") json.optLong("vehicleCheck")
                            else path.lastModified()
                        return result
                    }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                /* The same-build packaged snapshot is intact. */
            }
        }
        return parse(readFieldAsset(app, table)).also { check(valid(it)) { "本地行情不完整" } }
    }

    private val priceLock = Any()
    private val storeLock = Any()

    fun prices(): PriceBook =
        live
            ?: synchronized(priceLock) {
                live
                    ?: cached("prices", { it.quotes.size >= directory.minimumQuotes }) {
                            PriceBook.parse(it, directory)
                        }
                        .also { live = it }
            }

    fun offers(): OfferBook =
        stores
            ?: synchronized(storeLock) {
                stores
                    ?: cached("purchases", { it.count >= directory.minimumOffers }) {
                            OfferBook.parse(it, directory)
                        }
                        .also { stores = it }
            }

    private fun read(key: String, limit: Long = 4_000_000L): JSONObject {
        val request =
            Request.Builder()
                .url("https://api.uexcorp.uk/2.0/$key")
                .header("Accept", "application/json")
                .build()
        client.newCall(request).execute().use { response ->
            if (!response.isSuccessful) throw IOException("行情服务暂时不可用（HTTP ${response.code}）")
            val source = response.body?.source() ?: throw IOException("行情数据为空")
            check(!source.request(limit + 1)) { "行情数据过大" }
            return JSONObject(source.readUtf8()).also {
                check(it.optString("status") == "ok") { "行情服务没有返回有效数据" }
            }
        }
    }

    private fun requireCurrentRelease() {
        check(read("game_versions", 16_384).obj("data").getString("live") == directory.version) {
            "游戏版本已变化，请更新资料库"
        }
    }

    suspend fun checkPrices(force: Boolean): PriceBook =
        withContext(Dispatchers.IO) {
            val cached = prices()
            if (!force && recent("prices", 1_800_000L)) return@withContext cached
            quoteRequests.await("prices") {
                val prior = prices()
                val path = file("prices")
                requireCurrentRelease()
                val raw = read("commodities_prices_all")
                val next = PriceBook.parse(raw, directory)
                check(
                    next.latest >= prior.latest &&
                        next.quotes.size >=
                            maxOf(directory.minimumQuotes, prior.quotes.size * 3 / 4) &&
                        next.quotes.any { it.buy > 0 } &&
                        next.quotes.any { it.sell > 0 }
                ) {
                    "本次报价不完整，请稍后重试"
                }
                raw.put("version", directory.version)
                    .put("start", directory.start)
                    .put("mapping", directory.mapping)
                synchronized(priceLock) {
                    path.replaceReferenceSnapshot(raw.toString())
                    checkedAt["prices"] = path.lastModified()
                    live = next
                }
                next
            }
        }

    suspend fun checkOffers(
        force: Boolean,
        vehicles: Boolean = true,
        items: Boolean = force,
        itemId: String? = null,
    ): OfferBook =
        withContext(Dispatchers.IO) {
            // Share requests with an identical scope. Serialize the final merges so a
            // vehicle-only refresh cannot discard equipment that finished in parallel.
            if (!vehicles && !items) return@withContext offers()
            val article = itemId?.let { retail.items.getValue(it) }
            purchaseRequests.await("purchases/$vehicles/$items/$force/$itemId") {
                purchaseLock.withLock {
                    val prior = offers()
                    if (!force && !items && recent("purchases", 43_200_000L)) return@withLock true
                    requireCurrentRelease()
                    updateOffers(prior, vehicles, items, article)
                    true
                }
            }
            offers()
        }

    private suspend fun updateOffers(
        prior: OfferBook,
        vehicles: Boolean,
        items: Boolean,
        article: RetailItem?,
    ) {
        val path = file("purchases")
        val data = JSONArray()
        if (vehicles) {
            coroutineScope {
                val buying = async { read("vehicles_purchases_prices").getJSONArray("data") }
                val renting = async { read("vehicles_rentals_prices").getJSONArray("data") }
                fun collect(rows: JSONArray, tag: String) {
                    for (i in 0 until rows.length()) {
                        val row = rows.getJSONObject(i)
                        if (row.optString("game_version") != directory.version) continue
                        val id =
                            directory.vehicles.opt(row.getInt("id_vehicle").toString()) as? String
                                ?: continue
                        collectOffer(data, directory, row, id, tag, row.getDouble("price_$tag"))
                    }
                }
                collect(buying.await(), "buy")
                collect(renting.await(), "rent")
            }
        }
        if (items) {
            if (article == null) readItemOffers(data)
            else {
                val records = read("items_prices?id_item=" + article.sourceId).objects("data")
                val matches = records.filter { row ->
                    row.optString("game_version") == directory.version &&
                        row.optInt("id_item") == article.sourceId &&
                        row.optInt("id_category") == article.code &&
                        row.optString("item_name").trim() == article.name &&
                        row.optInt("id_terminal") in directory.ports &&
                        row.optDouble("price_buy", 0.0) > 0
                }
                val previous = prior[article.id]
                check(
                    matches.size >= maxOf(1, previous.size * 3 / 4) &&
                        (matches.maxOfOrNull { it.getLong("date_modified") } ?: 0L) >=
                            (previous.maxOfOrNull { it.date } ?: 0L)
                ) {
                    "本次商店报价不完整"
                }
                matches.forEach { row ->
                    collectOffer(
                        data,
                        directory,
                        row,
                        article.id,
                        "item",
                        row.getDouble("price_buy"),
                    )
                }
            }
        }
        for ((uuid, rows) in prior.byId) for (offer in rows) {
            if (
                (offer.type == "item" && (!items || (article != null && article.id != uuid))) ||
                    (offer.type != "item" && !vehicles)
            )
                data.put(
                    JSONArray(listOf(uuid, offer.type, offer.port.id, offer.price, offer.date))
                )
        }
        // Refreshing one item must not make yesterday's vehicle prices look fresh.
        val vehicleCheck =
            if (vehicles) System.currentTimeMillis() else checkedAt["purchases"] ?: 0L
        val raw =
            JSONObject()
                .put("version", directory.version)
                .put("start", directory.start)
                .put("mapping", directory.mapping)
                .put("vehicleCheck", vehicleCheck)
                .put("data", data)
        val next = OfferBook.parse(raw, directory)
        check(next.count >= directory.minimumOffers) { "本次商店报价不完整" }
        for (type in listOf("buy", "rent", "item")) {
            fun dates(book: OfferBook) =
                book.byId.values.asSequence().flatten().filter { it.type == type }.map { it.date }
            check(
                dates(next).count() >= maxOf(1, dates(prior).count() * 3 / 4) &&
                    (dates(next).maxOrNull() ?: 0L) >= (dates(prior).maxOrNull() ?: 0L)
            ) {
                "本次商店报价不完整"
            }
        }
        synchronized(storeLock) {
            path.replaceReferenceSnapshot(raw.toString())
            if (vehicles) checkedAt["purchases"] = vehicleCheck
            stores = next
        }
    }

    // Item prices are several megabytes. Only an explicit refresh needs them.
    // Decode one offer at a time and never retain the source descriptions.
    private fun readItemOffers(data: JSONArray) {
        val request =
            Request.Builder()
                .url("https://api.uexcorp.uk/2.0/items_prices_all")
                .header("Accept", "application/json")
                .build()
        client.newCall(request).execute().use { response ->
            if (!response.isSuccessful) throw IOException("行情服务暂时不可用（HTTP ${response.code}）")
            val body = response.body ?: throw IOException("行情数据为空")
            JsonReader(PriceStream(body.byteStream()).bufferedReader()).use { reader ->
                var status = ""
                reader.beginObject()
                while (reader.hasNext()) when (reader.nextName()) {
                    "status" -> status = reader.nextString()
                    "data" -> {
                        reader.beginArray()
                        while (reader.hasNext()) {
                            var itemId = 0
                            var name = ""
                            var date = 0L
                            var price = 0.0
                            var port = 0
                            var category = 0
                            reader.beginObject()
                            while (reader.hasNext()) {
                                val k = reader.nextName()
                                if (reader.peek() == JsonToken.NULL) {
                                    reader.skipValue()
                                    continue
                                }
                                when (k) {
                                    "id_item" -> itemId = reader.nextInt()
                                    "item_name" -> name = reader.nextString().trim()
                                    "id_terminal" -> port = reader.nextInt()
                                    "id_category" -> category = reader.nextInt()
                                    "date_modified" -> date = reader.nextLong()
                                    "price_buy" -> price = reader.nextDouble()
                                    else -> reader.skipValue()
                                }
                            }
                            reader.endObject()
                            val item = retail.bySourceId[itemId] ?: continue
                            if (
                                item.code == category &&
                                    item.name == name &&
                                    directory.current(item.id, port, date) &&
                                    price > 0 &&
                                    price.isFinite() &&
                                    port in directory.ports
                            )
                                data.put(JSONArray(listOf(item.id, "item", port, price, date)))
                        }
                        reader.endArray()
                    }
                    else -> reader.skipValue()
                }
                reader.endObject()
                check(status == "ok" && reader.peek() == JsonToken.END_DOCUMENT) { "本次商店报价不完整" }
            }
        }
    }

    companion object {
        private fun collectOffer(
            data: JSONArray,
            directory: MarketDirectory,
            row: JSONObject,
            id: String,
            type: String,
            price: Double,
        ) {
            val port = row.getInt("id_terminal")
            if (id.isNotBlank() && port in directory.ports && price.isFinite() && price > 0)
                data.put(JSONArray(listOf(id, type, port, price, row.getLong("date_modified"))))
        }
    }
}

// Limit decoded bytes, including chunked or gzip-compressed HTTP responses.
internal class PriceStream(input: InputStream, private val limit: Long = 12_000_000L) :
    FilterInputStream(input) {
    private var total = 0L

    private fun count(bytes: Int) {
        if (bytes > 0) total += bytes
        if (total > limit) throw IOException("行情数据过大")
    }

    override fun read() = super.read().also { if (it >= 0) count(1) }

    override fun read(buffer: ByteArray, offset: Int, length: Int) =
        super.read(buffer, offset, length).also(::count)
}
