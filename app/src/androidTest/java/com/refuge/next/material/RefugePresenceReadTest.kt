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
        assertTrue("Spectrum did not return the current presence preference", status != null)
        InstrumentationRegistry.getArguments().getString("expectedPresence")?.let {
            org.junit.Assert.assertEquals(it, status?.remoteValue)
        }
    }
}
