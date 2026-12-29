package com.refuge.next.data

internal class StoreIdentityUnconfirmed : IllegalStateException("无法读取商店账户")

internal data class StoreCatalogLogin(val owner: String, val generation: Long) {
    val key = "$owner:$generation"
}

/** Only an entire directory verified for this exact login can suppress a passive reopen. */
internal data class StoreDirectoryCheck(val scope: String, val updated: Long) {
    fun recent(login: StoreCatalogLogin?, audience: String, now: Long): Boolean =
        scope == (login?.key ?: "public") && audience == (login?.owner ?: "public") &&
            updated > 0 && now - updated in 0 until 90_000

    val marker: String get() = "$scope/$updated"
}

internal fun Throwable.rejectsMemberCatalog() = this is RsiWebSessionExpired ||
    this is RsiGraphqlUnauthorized || this is RsiWebGrantRejected || this is StoreIdentityUnconfirmed

/** Restart the entire paged read under one audience. Never combine public and member pages. */
internal suspend fun <T> readStoreDirectory(
    login: StoreCatalogLogin?, current: () -> StoreCatalogLogin?, markPublic: (Boolean) -> Unit,
    load: suspend (String) -> T,
): T {
    fun ensureCurrent() = check(login == current()) { "账户已变更，请刷新商店" }
    if (login != null) {
        try {
            return load(login.owner).also { ensureCurrent(); markPublic(false) }
        } catch (failure: Exception) {
            if (!failure.rejectsMemberCatalog()) throw failure
            ensureCurrent()
            markPublic(true)
        }
    }
    return load("public").also { ensureCurrent() }
}
