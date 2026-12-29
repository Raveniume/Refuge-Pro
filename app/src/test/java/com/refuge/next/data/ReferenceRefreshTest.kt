package com.refuge.next.data

import com.google.protobuf.CodedOutputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.UnknownHostException
import javax.net.ssl.SSLHandshakeException
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class ReferenceRefreshTest {
    @Test fun missionRankAndPlaceSetsAreDisplayedOnlyOnce() {
        val data=JSONObject(File("src/main/assets/data/missions_live.json").readText())
        val game=data.getJSONObject("game")
        val cat=MissionCatalog(game.getString("version"),game,data.getJSONObject("language"))
        val m=cat.find("b663a2f6-a889-47eb-821d-194da213a9ed")!!
        assertEquals("Lv.0  申请人  0 XP",cat.standing(m,"minStanding",true))
        assertEquals("Lv.6  Elite Contractor  21,150 XP",cat.standing(m,"maxStanding",false))
        val names=cat.locations(m,"locations")
        val grouped=com.refuge.next.flutter.missionPlaces(names.reversed(),names,cat.locations(m,"destinations"))
        assertEquals(2,grouped.size)
        assertEquals(listOf("接取地点","任务地点"),grouped.first()["roles"])
        assertEquals(5,(grouped.last()["names"] as List<*>).size)
    }

    @Test fun threeHerculesOnlyAndNoxUseCorrectAxes() {
        val root=File("src/main/assets/ships")
        assertEquals(setOf("162","163","164"),root.listFiles()!!.filter { it.name.endsWith(".uvmesh.gz") }.map { it.name.substringBefore(".") }.toSet())
        assertFalse(root.resolve("fleet").exists())
        assertTrue(root.resolve("underside/131.webp").isFile)
        val frames = ShipFrames(JSONObject(File("src/main/assets/data/ship_frames.json").readText()))
        val scenes = FlightScenes.parse(JSONObject(File("src/main/assets/data/flight_scenes.json").readText()))
        fun dimensions(id: Int) = requireNotNull(frames.frame(id, scenes.forMatrix(id))?.dimensions())
        val x1 = listOf(143, 145, 147).map { dimensions(it) }
        assertEquals(3, x1.distinct().size)
        for ((length, beam, height) in x1) {
            assertTrue(length > beam && length > height)
        }
        assertEquals(listOf(5.16, 1.32, 1.43), dimensions(131))
        assertEquals(dimensions(131), dimensions(132))
        assertNull(scenes.forMatrix(510046))
    }
    private fun item() = TerminalItem("uuid","P4-AR Rifle","Behring",TerminalCategory.PERSONAL,
        emptyList(),"—","—","",className="behr_rifle_ballistic_01",sourceVersion="5.0.0-LIVE.13486822")

    @Test fun guideJoinsByExactGameClassWithoutDuplicatingLocations() {
        val source=JSONObject(File("src/main/assets/data/star_guide.json").readText())
        val guide=StarGuide(source)
        val gun=item().copy(className="kbar_ballisticcannon_s2")
        assertTrue(guide.image(gun)?.startsWith("https://star.lglrxg.com/uploads/")==true)
        assertNull(guide.image(gun.copy(className=gun.className+"_unknown")))
        val groups=guide.supplement(gun,emptyList(),true)
        assertTrue(groups.any { it.name=="相关任务" && it.rows.isNotEmpty() })
        assertEquals(groups,guide.supplement(gun,groups,true))
    }

    @Test fun p8DefaultsToCivilianEvenWhenAkumaSortsFirst() {
        val base = item().copy(className="behr_rifle_ballistic_02_civilian")
        val skin = base.copy(id="akuma", className=base.className+"_store02")
        assertEquals(listOf(base), displayWeaponRows(listOf(skin,base)))
        assertEquals(listOf(skin), displayWeaponRows(listOf(skin)))
    }

    @Test fun combinesOnlyMatchingBuildAndCollapsesSkinRows() {
        val a = item().copy(performance=TerminalPerformance(massKg=2.0),details=listOf("射程" to "500 m"))
        val b = a.copy(value="12",details=listOf("射程" to "300 m","尺寸" to "S1"),performance=TerminalPerformance(burstDps=92.0))
        val merged=canonicalDirectory(listOf(a,b)).single()
        assertEquals(2,merged.details.size)
        assertEquals(2.0,merged.performance?.massKg)
        assertEquals(92.0,merged.performance?.burstDps)
        assertEquals(a,canonicalDirectory(listOf(b.copy(sourceVersion="5.0.0-live.13468618"),a)).single())
        assertEquals(listOf(a), displayWeaponRows(listOf(a.copy(id="variant",className=a.className+"_tint01"),a)))
    }

    @Test fun legacyEquipmentCannotMaskTheCurrentModel() {
        val current = item().copy(category = TerminalCategory.SHIP_COMPONENTS, name="PyroBurst Scattergun",
            id="live",size=3,className="amrs_scattergun_s3")
        val retired = current.copy(id="retired",className="AMRS_AAgun_CC_S3", sourceVersion="4.10.3-LIVE.13165946")
        val different = retired.copy(id="different",size=4)
        assertEquals(listOf(current,different), currentCatalogRows(listOf(retired,current,different),current.sourceVersion!!))
        assertEquals(listOf(retired),currentCatalogRows(listOf(retired),current.sourceVersion))
    }

    @Test fun projectedAcquisitionAndFalloff() {
        val index=Acquisition(JSONObject(File("src/main/assets/data/acquisition.json").readText()))
        val gun=item().copy(id="02d4cd2e-fa98-4086-aee1-6b2dfce8ea27")
        val curve=index.record(gun)!!.getJSONArray("falloff")
        assertEquals(listOf(12.0,40.0,10.0,80.0),(0..3).map { curve.getDouble(it) })
        assertNull(index.record(item()))
        val row=index.record(item().copy(id="aa41e4d8-6b99-4f63-90d5-b0956e70c1d8",className="AMRS_ScatterGun_S3"))!!
        val groups=index.groups(row,false,{it},true)
        assertEquals(3,groups.single { it.name=="NPC 舰船拆取" }.rows.size)
        assertEquals(16,groups.single { it.name=="购买地点" }.rows.size)
    }

    @Test fun weightedBlueprintUsesContractChanceAndMatchingRelease() {
        val build="5.0.0-live.13486822"
        assertTrue(matchingKnowledgeVersions("5.0.0",build))
        assertFalse(matchingKnowledgeVersions("5.0.0-LIVE.13468618",build))
        assertFalse(matchingKnowledgeVersions("5.0.0","5.0.0-PTU.13486822"))
        val catalog=MissionCatalog(build,JSONObject("""{"blueprintPools":{"a":{"blueprints":[
          {"blueprintRecord":"t","weight":1},{"blueprintRecord":"u","weight":3}]}},
          "contracts":[{"id":"b","blueprintRewards":[{"blueprintPool":"a","chance":0.5}]}]}"""),null)
        assertEquals(.125,catalog.rewardMissions("t").single().second,0.000001)
    }

    private fun proto(write: CodedOutputStream.()->Unit): ByteArray {
        val b=ByteArrayOutputStream()
        CodedOutputStream.newInstance(b).apply { write();flush() }
        return b.toByteArray()
    }
    @Test fun telemetryValidatesLocalAddressesAndReadsNestedFrames() {
        assertTrue(privateGameAddress("192.168.1.20"))
        for (bad in listOf("8.8.8.8","192.168.1.300","172.32.0.2","10.0.0.1:443","localhost")) assertFalse(privateGameAddress(bad))
        val instruments=proto { writeFloat(1,206f);writeFloat(2,.75f) }
        val state=proto {writeString(1,"Nox");writeByteArray(8,proto {writeByteArray(3,instruments)})}
        val row=TelemetryFrame.decode(proto { writeByteArray(1,proto{writeUInt64(1,100)})
            writeByteArray(3,proto {writeByteArray(2,state)});writeUInt32(77,5) })
        assertEquals("Nox",row["ship"]);assertEquals(206.0,row["speed"]);assertEquals(.75,row["hydrogen"])
        assertNull(row["oxygen"])
        assertEquals(listOf("v_lights"),TelemetryFrame.actions(proto {writeByteArray(1,proto {writeString(1,"v_lights")})}))
    }

    @Test fun journalDiscardsSecretsAndBoundsHistory() {
        NetworkDiagnostics.clear()
        val call=OkHttpClient().newCall(Request.Builder().url("https://robertsspaceindustries.com/secret?token=secret")
            .header("Cookie","secret").header("Authorization","secret").build())
        val trace=NetworkDiagnostics.Trace()
        trace.callStart(call)
        repeat(170){trace.callFailed(call, UnknownHostException("secret"))}
        val rows=NetworkDiagnostics.lines()
        assertEquals(160,rows.size)
        assertFalse(rows.any { "secret" in it })
        assertTrue(rows.first().contains("DNS"))
        assertEquals("TLS",NetworkDiagnostics.failure(SSLHandshakeException("secret")))
        NetworkDiagnostics.clear()
        assertTrue(NetworkDiagnostics.lines().isEmpty())
    }
}
