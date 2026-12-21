package com.refuge.next.data

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class SpectrumFriendsTest {
    @Test fun identifyPeopleByIdAndHandleNotDisplayName() {
        val data = JSONObject("""{"success":1,"data":{"members":[
            {"id":"1","nickname":"myself"},{"id":2,"nickname":"Alpha","displayname":"Pilot"},
            {"id":"3","nickname":"Beta","displayname":"Pilot"},{"id":2,"nickname":"Alpha"},
            {"id":4},{"id":0,"nickname":"invalid"}]}}""")
        val results = spectrumMatches(data,"1")
        assertEquals(listOf("Alpha","Beta"), results.map { it.handle })
        assertEquals(listOf("2","3"), results.map { it.id })
    }

    @Test fun requireAcknowledgementForTheSelectedMember() {
        val response = JSONObject("""{"success":1,"data":{"id":9,"receiver":{"id":"15"}}}""")
        assertTrue(friendAcknowledged(response,"15"))
        assertFalse(friendAcknowledged(response,"16"))
        assertFalse(friendAcknowledged(response.put("success",0),"15"))
        assertFalse(friendAcknowledged(JSONObject("""{"success":1}"""),"15"))
    }
}
