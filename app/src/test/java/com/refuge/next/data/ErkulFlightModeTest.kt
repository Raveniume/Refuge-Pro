package com.refuge.next.data

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class ErkulFlightModeTest {
    @Test fun previousDraftRetainsSeparateAllocationsAcrossModeChanges() {
        val draft = JSONObject().put("powerSegments", JSONObject().put("weapons", 4))
        switchErkulFlightMode(draft, "NAV")
        assertFalse(draft.has("powerSegments"))
        draft.put("powerSegments", JSONObject().put("quantum", 2))
        switchErkulFlightMode(draft, "SCM")
        assertEquals(4, draft.getJSONObject("powerSegments").getInt("weapons"))
        switchErkulFlightMode(draft, "NAV")
        assertEquals(2, draft.getJSONObject("powerSegments").getInt("quantum"))
    }
}
