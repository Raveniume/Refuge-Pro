package com.refuge.next.material

import androidx.test.platform.app.InstrumentationRegistry
import com.refuge.next.data.RsiAuthDataSource
import com.refuge.next.data.GitHubUpdateRepository
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertTrue
import org.junit.Test

class RefugePresenceReadTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    @Test fun inspectPublicRelease() = runBlocking {
        val release = GitHubUpdateRepository(context).latestRelease()
        assertTrue(release.version.isNotEmpty())
    }
    @Test fun readSpectrumPresence() = runBlocking<Unit> {
        val auth = RsiAuthDataSource(context)
        org.junit.Assume.assumeTrue(auth.session()?.isAuthenticated == true)
        val reply = auth.spectrumIdentify()
        val status = com.refuge.next.data.spectrumPreference(reply)
        if (status == null) {
            val data = reply.optJSONObject("data")
            val member = data?.optJSONObject("member")?.isNull("id") == false
            val setting = data?.optJSONObject("settings")?.isNull("presence_status") == false
            val account = runCatching { auth.accountReadStatus() }.getOrDefault("unavailable")
            throw AssertionError("Spectrum preference unavailable; account=$account success=${reply.optInt("success", -1)} member=$member setting=$setting")
        }
        InstrumentationRegistry.getArguments().getString("expectedPresence")?.let {
            org.junit.Assert.assertEquals(it, status?.remoteValue)
        }
    }
}
