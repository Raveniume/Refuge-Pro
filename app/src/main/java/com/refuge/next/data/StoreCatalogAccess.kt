package com.refuge.next.data

internal class StoreIdentityUnconfirmed : IllegalStateException("官网商店账户未确认")

internal data class StoreCatalogLogin(val owner: String, val generation: Long) {
    val key = "$owner:$generation"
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
