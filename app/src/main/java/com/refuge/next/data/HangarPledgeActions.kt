package com.refuge.next.data

internal fun observedPledgeState(action: String, row: HangarItem?): Boolean = when (action) {
    DestructiveAction.GIFT.name -> row?.status.equals("Gifted", true)
    DestructiveAction.RECALL.name -> row?.status.equals("Attributed", true)
    DestructiveAction.RECLAIM.name -> row == null
    else -> false
}

/** Only the pledge/action state is journaled. Recipient and password never enter the journal. */
internal suspend fun submitPledgeChange(
    request: PledgeActionRequest,
    verifyAccount: () -> Unit,
    readFresh: suspend () -> List<HangarItem>,
    prepareSession: suspend () -> Unit,
    readMarker: () -> String?,
    writeMarker: (String?) -> Unit,
    send: suspend () -> String?,
    invalidate: () -> Unit,
): UpgradeActionResult {
    val gift = request.action == DestructiveAction.GIFT
    val verb = if (gift) "赠送" else "召回"
    verifyAccount()
    val row = readFresh().singleOrNull { it.id == request.pledgeId }
    verifyAccount()
    val marker = readMarker()
    if (marker != null) {
        val previous = marker.substringAfter(':')
        if (observedPledgeState(previous, row)) {
            writeMarker(null)
            if (previous == request.action.name) return UpgradeActionResult(
                UpgradeActionStatus.CONFIRMED, "最新机库已确认该物品的${verb}状态")
        } else {
            val confirmed = marker.startsWith("confirmed:")
            return UpgradeActionResult(if (confirmed && previous == request.action.name) UpgradeActionStatus.CONFIRMED else UpgradeActionStatus.UNCERTAIN,
                if (confirmed) "RSI 已确认上一次操作，机库状态尚未同步" else "上一次操作结果未确认，请核对 RSI 机库后再处理")
        }
    }
    require(row != null && (if (gift) row.isGiftable && !row.status.equals("Gifted", true)
        else row.status.equals("Gifted", true))) { "所选物品已变化或不可$verb，请刷新后重新选择" }
    prepareSession()
    var rejection: String? = null
    val outcome = submitUpgradeOnce(
        validate = { verifyAccount() },
        markPending = { writeMarker("pending:${request.action.name}") },
        send = { rejection = send(); rejection == null },
        markConfirmed = { writeMarker("confirmed:${request.action.name}") },
        clearRejected = { writeMarker(null) },
    )
    if (outcome.status == UpgradeActionStatus.REJECTED) {
        return outcome.copy(message = rejection?.takeIf { it.isNotBlank() } ?: "RSI 拒绝了此${verb}请求")
    }
    invalidate()
    val updated = try {
        verifyAccount()
        readFresh().singleOrNull { it.id == request.pledgeId }.also { verifyAccount() }
    } catch (cancelled: kotlinx.coroutines.CancellationException) {
        throw cancelled
    } catch (_: Exception) {
        null
    }
    if (observedPledgeState(request.action.name, updated)) {
        writeMarker(null)
        return UpgradeActionResult(UpgradeActionStatus.CONFIRMED, "已$verb，机库状态已更新")
    }
    return if (outcome.status == UpgradeActionStatus.CONFIRMED) outcome.copy(message = "RSI 已确认$verb，请刷新机库核对状态")
        else outcome.copy(message = "本次${verb}结果未确认，请先核对 RSI 机库，勿重复提交")
}
