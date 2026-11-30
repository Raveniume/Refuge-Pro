package com.refuge.next.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class RsiHangarPagesTest {
    @Test fun sessionStatusIsCheckedOnlyAfterRenewalAndASecondRestrictedPage() = kotlinx.coroutines.runBlocking {
        var reads = 0
        assertEquals(1, readHangarIndex({ 1 }, { error("unexpected renewal") }, { error("unexpected probe") }))
        assertEquals(4, readHangarIndex({ if (reads++ == 0) throw RsiHangarRestricted() else 4 },
            { }, { error("unexpected probe") }))
        for (anonymous in listOf(false, true)) {
            val calls = mutableListOf<String>()
            val failure = runCatching {
                readHangarIndex({ calls.add("read"); throw RsiHangarRestricted() },
                    { calls.add("renew") }, { calls.add("status"); anonymous })
            }.exceptionOrNull()
            assertEquals(if (anonymous) RsiWebSessionExpired::class.java else RsiHangarRestricted::class.java, failure?.javaClass)
            assertEquals(listOf("read", "renew", "read", "status"), calls)
        }
    }

    @Test
    fun paginationUsesLastPageLinkAndAcceptsSinglePageHangars() {
        val list = """<section class="list-items"></section>"""
        val last = """<a href="?pagesize=10&amp;page=12" class="btn raquo">»</a>"""
        assertEquals(12, hangarPageCount(list + last))
        assertEquals(1, hangarPageCount(list))
        assertThrows(IllegalStateException::class.java) { hangarPageCount("<title>Sign in</title>") }
        assertThrows(IllegalStateException::class.java) { hangarPageCount(list + last.replace("page=12", "p=12")) }
    }

    @Test
    fun eachPledgeHasItsOwnRowRegardlessOfWrapperAndAttributeOrder() {
        val page = """<div class="list-items">
            <div class="row"><input value="101" class="js-pledge-id"><input value="Alpha" class="js-pledge-name"></div>
            <div class="row"><input value="202" class="js-pledge-id"><input value="Beta" class="js-pledge-name"></div>
        </div>"""
        assertEquals(listOf("101", "202"), hangarPageRows(page).map { it.selectFirst(".js-pledge-id")!!.attr("value") })
        assertThrows(IllegalStateException::class.java) { hangarPageRows(page.replace("class=\"row\"", "class=\"old-row\"")) }
        assertEquals(0, hangarPageRows("""<div class="list-items"></div>""").size)
        assertThrows(IllegalStateException::class.java) { hangarPageRows("<title>Sign in</title>") }
    }
}
