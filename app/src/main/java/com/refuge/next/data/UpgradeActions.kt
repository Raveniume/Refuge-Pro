package com.refuge.next.data

/** A server acknowledgement is distinct from an interrupted, potentially applied request. */
enum class UpgradeActionStatus { CONFIRMED, REJECTED, UNCERTAIN }
data class UpgradeActionResult(val status: UpgradeActionStatus, val message: String)

internal fun upgradeAcknowledgement(value: Int): Boolean {
    check(value == 0 || value == 1) { "RSI 未返回明确操作结果" }
    return value == 1
}

data class ApplyOwnedUpgradeRequest(
    val upgradeId: Long,
    val pledgeId: Long,
    val expectedAccount: String,
) {
    init {
        require(upgradeId > 0 && pledgeId > 0 && upgradeId != pledgeId)
        require(expectedAccount.isNotBlank())
    }
    fun body(password: String): Map<String, String> {
        require(password.isNotBlank()) { "请输入 RSI 密码" }
        return mapOf("upgrade_id" to upgradeId.toString(), "pledge_id" to pledgeId.toString(), "current_password" to password)
    }
}

/** Validate before dispatch; never replay a non-idempotent request after an unknown result. */
internal suspend fun submitUpgradeOnce(
    validate: suspend () -> Unit,
    markPending: () -> Unit,
    send: suspend () -> Boolean,
    markConfirmed: () -> Unit,
    clearRejected: () -> Unit,
): UpgradeActionResult {
    validate()
    markPending()
    return try {
        if (send()) {
            markConfirmed()
            UpgradeActionResult(UpgradeActionStatus.CONFIRMED, "RSI 已确认操作成功")
        } else {
            clearRejected()
            UpgradeActionResult(UpgradeActionStatus.REJECTED, "RSI 未接受操作，请检查密码、物品状态或购物车")
        }
    } catch (cancelled: kotlinx.coroutines.CancellationException) {
        throw cancelled
    } catch (error: Exception) {
        // A response may have been lost after the server committed. Pending stays durable.
        UpgradeActionResult(UpgradeActionStatus.UNCERTAIN, "结果未确认，请先核对机库或购物车，勿重复提交")
    }
}
