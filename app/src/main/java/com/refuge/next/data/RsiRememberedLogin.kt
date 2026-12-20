package com.refuge.next.data

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyStore
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Only the authenticated user's envelope is persisted. The key stays in Android Keystore. */
internal class RsiRememberedLogin(private val key: () -> SecretKey = ::androidLoginKey) {
    fun seal(email: String, password: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        cipher.updateAAD(accountSnapshotKey(email).toByteArray())
        val clear = password.toByteArray()
        return try {
            check(cipher.iv.size == 12)
            Base64.getEncoder().encodeToString(cipher.iv + cipher.doFinal(clear))
        } finally { clear.fill(0) }
    }

    fun open(email: String, envelope: String): String {
        val bytes = Base64.getDecoder().decode(envelope)
        require(bytes.size > 28)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, 12))
        cipher.updateAAD(accountSnapshotKey(email).toByteArray())
        val clear = cipher.doFinal(bytes, 12, bytes.size - 12)
        return try { String(clear, Charsets.UTF_8) } finally { clear.fill(0) }
    }
}

@Synchronized private fun androidLoginKey(): SecretKey {
    val alias = "refuge.rsi.login.v1"
    val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    (store.getKey(alias, null) as? SecretKey)?.let { return it }
    return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
        init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256).build())
        generateKey()
    }
}

internal fun RsiSession.reauthenticated(pair: RsiSession): RsiSession {
    require(pair.email.equals(email, true) && pair.isAuthenticated)
    // Keep the owner generation stable so outstanding read-only jobs may finish.
    // Increment every credential revision, including tombstones for old site paths.
    val previous = scopedSiteCookies()
    val fresh = pair.scopedSiteCookies()
    return pair.copy(generation = generation, tokenRevision = tokenRevision + 1,
        deviceRevision = deviceRevision + 1, authRevision = authRevision + 1,
        siteCookies = (previous.keys + fresh.keys).associateWith { path ->
            (fresh[path] ?: RsiSiteCookie("", 0, 0)).copy(revision = (previous[path]?.revision ?: 0) + 1)
        })
}
