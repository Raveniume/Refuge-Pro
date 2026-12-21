package com.refuge.next.data

import java.util.UUID
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.json.JSONObject

internal data class SpectrumMember(val id: String, val handle: String, val name: String)

private fun JSONObject.memberId() = optString("id").takeIf { it.matches(Regex("[1-9][0-9]{0,19}")) }

internal fun spectrumMatches(response: JSONObject, self: String): List<SpectrumMember> {
    check(response.optInt("success") == 1) { "Spectrum 搜索失败" }
    val list = response.getJSONObject("data").getJSONArray("members")
    return (0 until list.length()).mapNotNull { index ->
        val row = list.optJSONObject(index) ?: return@mapNotNull null
        val id = row.memberId() ?: return@mapNotNull null
        val handle = (row.opt("nickname") as? String)?.trim().orEmpty()
        if (id == self || handle.isBlank()) return@mapNotNull null
        SpectrumMember(id, handle, (row.opt("displayname") as? String).orEmpty().ifBlank { handle })
    }.distinctBy { it.id }.take(24)
}

internal fun friendAcknowledged(response: JSONObject, target: String): Boolean {
    val request = response.optJSONObject("data") ?: return false
    val receiver = request.opt("receiver")
    val id = if (receiver is JSONObject) receiver.memberId() else receiver?.toString()
    return response.optInt("success") == 1 && !request.isNull("id") && target == id
}

/** A search is read-only. The only write accepts a single-use selection from the same account. */
internal class SpectrumFriends(private val auth: RsiAuthDataSource) {
    private data class Selection(val member: String, val generation: Long, val account: String, val expires: Long)
    private val lock = Mutex()
    private val selections = mutableMapOf<String, Selection>()

    suspend fun search(input: String) = lock.withLock {
        selections.clear()
        val query = input.trim().removePrefix("@").trim()
        require(query.length in 2..64)
        val session = auth.session() ?: throw RsiWebSessionExpired()
        val identity = auth.spectrumIdentify()
        check(identity.optInt("success") == 1) { "Spectrum 暂时不可用" }
        val self = identity.optJSONObject("data")?.optJSONObject("member")?.memberId() ?: throw RsiWebSessionExpired()
        check(session.generation == auth.session()?.generation) { "账户已切换" }
        val reply = auth.accountPost("api/spectrum/v2/search/member/autocomplete", JSONObject().put("query", query))
        check(session.generation == auth.session()?.generation) { "账户已切换" }
        mapOf("members" to spectrumMatches(reply, self).map { member ->
            val key = UUID.randomUUID().toString()
            selections[key] = Selection(member.id, session.generation, accountSnapshotKey(session.email),
                android.os.SystemClock.elapsedRealtime() + 120_000)
            mapOf("ticket" to key, "handle" to member.handle, "name" to member.name)
        })
    }

    suspend fun send(ticket: String) = lock.withLock {
        val selection = selections.remove(ticket)
        check(selection != null && selection.expires > android.os.SystemClock.elapsedRealtime()) { "请重新搜索玩家" }
        val reply = auth.sendFriendRequest(selection.member, selection.account, selection.generation)
        mapOf("sent" to friendAcknowledged(reply, selection.member))
    }
}
