package com.refuge.next.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class BlueprintResponseTest {
    @Test fun cachedBlueprintsMustNotBeReplacedByAChallengeOrServiceError() {
        assertThrows(IllegalStateException::class.java) { parseBlueprintResponse("html", "<html>Just a moment</html>") }
        assertThrows(IllegalStateException::class.java) { parseBlueprintResponse("json", """{"code":403,"data":{}}""") }
        val data = parseBlueprintResponse("json", """{"code":0,"data":{"gameVersion":"4.10.3"}}""")
        assertEquals("4.10.3", data.getString("gameVersion"))
    }
}
