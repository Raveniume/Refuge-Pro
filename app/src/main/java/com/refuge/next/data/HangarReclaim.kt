package com.refuge.next.data

/** A request contains pledge identities, never a repeated copy of a single ID. */
class HangarReclaimRequest private constructor(
    val pledgeIds: List<Long>,
    private val password: String,
    val expectedAccount: String?,
    val generation: Long?,
    val reviewedPrice: String?,
    val reviewedName: String?,
) {
    fun bodyFor(id: Long): Map<String, String> {
        require(id in pledgeIds)
        return mapOf("pledge_id" to id.toString(), "current_password" to password)
    }

    override fun toString() = "HangarReclaimRequest(quantity=${pledgeIds.size}, credentials=redacted)"

    companion object {
        fun prepare(quantity: String, available: Int, ids: List<Long>, reclaimable: Boolean, password: String,
                    expectedAccount: String? = null, generation: Long? = null, price: String? = null,
                    originalName: String? = null): HangarReclaimRequest {
            val count = quantity.trim().takeIf { it.matches(Regex("[0-9]+")) }?.toIntOrNull()
            require(count != null && count > 0) { "请输入正确的回收数量" }
            require(count <= available) { "回收数量不能大于物品数量" }
            require(reclaimable) { "该物品当前不可回收" }
            require(ids.size == available && ids.all { it > 0 } && ids.distinct().size == ids.size) {
                "物品编号或数量不完整，请刷新机库后重试"
            }
            require(password.isNotBlank()) { "请输入当前 RSI 账户密码" }
            return HangarReclaimRequest(ids.take(count).toList(), password, expectedAccount, generation, price, originalName)
        }
    }
}

data class HangarReclaimResult(
    val requested: Int,
    val confirmedIds: List<Long>,
    val failure: String? = null,
    val uncertainId: Long? = null,
    val refreshFailure: String? = null,
) {
    val complete: Boolean get() = confirmedIds.size == requested && failure == null
    val message: String get() = buildString {
        append(if (complete) "已回收 ${confirmedIds.size} 件" else "已回收 ${confirmedIds.size}/$requested 件")
        failure?.let { append("。$it") }
        if (uncertainId != null) append("。请先在机库日志查看编号 $uncertainId 的回收记录，避免重复提交")
        refreshFailure?.let { append("。机库刷新失败：$it") }
    }
}

/** Pure sequential runner: no transport, automatic retry or assumed success. */
internal suspend fun runHangarReclaim(
    request: HangarReclaimRequest,
    deviceVerified: Boolean,
    validate: suspend (List<Long>) -> Unit,
    send: suspend (Long, Map<String, String>) -> String?,
    onConfirmed: suspend (Long) -> Unit,
    refresh: suspend () -> Unit,
): HangarReclaimResult {
    require(deviceVerified) { "请先完成设备安全验证" }
    validate(request.pledgeIds)
    val confirmed = mutableListOf<Long>()
    var failure: String? = null
    var uncertain: Long? = null
    var cacheFailure: String? = null
    for (id in request.pledgeIds) {
        try {
            val rejected = send(id, request.bodyFor(id))
            if (rejected != null) {
                failure = rejected
                break
            }
        } catch (cancelled: kotlinx.coroutines.CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            // An exception after dispatch cannot prove that RSI rejected the request.
            uncertain = id
            failure = "请求中断，已停止后续回收"
            break
        }
        // RSI has now accepted this ID. A local disk error cannot undo it or
        // turn it into an ambiguous network response.
        confirmed += id
        try {
            onConfirmed(id)
        } catch (cancelled: kotlinx.coroutines.CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            cacheFailure = "请刷新机库"
            if (confirmed.size < request.pledgeIds.size) failure = "已停止后续回收"
            break
        }
    }
    val refreshFailure = try {
        refresh()
        null
    } catch (cancelled: kotlinx.coroutines.CancellationException) {
        throw cancelled
    } catch (error: Exception) {
        error.message ?: "无法获取最新机库"
    }
    return HangarReclaimResult(request.pledgeIds.size, confirmed.toList(), failure, uncertain, refreshFailure ?: cacheFailure)
}

/** Keep unlock, account checks and credential use in a single native call. */
internal suspend fun authorizeReclaim(
    saved: Boolean,
    manual: String,
    stillCurrent: () -> Boolean,
    unlock: suspend () -> Boolean,
    openSaved: () -> String?,
    submit: suspend (String) -> Map<String, Any?>,
): Map<String, Any?> {
    fun checkAccount() = check(stillCurrent()) { "账户已切换，请重新选择物品" }
    checkAccount()
    require(saved || manual.isNotBlank()) { "请输入当前 RSI 密码" }
    if (!unlock()) return mapOf("status" to "CANCELLED")
    checkAccount()
    val value = if (saved) openSaved()?.takeIf(String::isNotBlank)
        ?: return mapOf("status" to "PASSWORD_REQUIRED") else manual
    checkAccount()
    return submit(value)
}

/** A single pledge normally needs one authenticated page, even on large accounts. */
internal suspend fun verifyReclaimSelection(
    ids: List<Long>,
    cached: List<HangarItem>,
    readPage: suspend (Int) -> List<HangarItem>,
    reload: suspend () -> List<HangarItem>,
): Map<Long, HangarItem> {
    val expected = cached.associateBy { it.id }
    val selected = ids.map { expected[it] ?: error("所选物品已变化，请重新选择") }
    val pages = selected.map { it.page }.distinct()
    val rows = if (pages.all { it > 0 }) pages.flatMap { readPage(it) } else emptyList()
    // Newer pledges can push an item onto the next page between review and submission.
    val candidates = if (ids.all { id -> rows.any { it.id == id } }) rows else reload()
    return selected.associate { original ->
        val current = candidates.singleOrNull { it.id == original.id }
        check(current != null && current.isReclaimable && current.price == original.price &&
            current.originalName == original.originalName && current.status == original.status) {
            "所选物品已变化或不可回收，请刷新后重新确认"
        }
        original.id to current
    }
}
