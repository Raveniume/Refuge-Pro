package com.refuge.next.data

import com.refuge.next.flutter.wikiReferenceSections
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class TerminalGameFactsTest {
    @Test fun parallaxLegacyBatteryStatsDoNotReappearInProse() {
        val (facts, text) = com.refuge.next.flutter.terminalIntroduction(
            "电池尺寸：80\n射速：200 rpm –光束\n有效范围：30 米\n\n长按扳机进入光束阶段。")
        assertEquals(3,facts.size)
        assertEquals("长按扳机进入光束阶段。",text)
    }

    @Test fun weaponDescriptionSkipsBlankSeparatorsAndPrefersStructuredRate() {
        val (facts, text) = com.refuge.next.flutter.terminalIntroduction(
            "物品类型：突击步枪\n分类：实弹\n\n弹匣容量：40\n射速：550 rpm\n有效射程：50 米\n\n附件：瞄具\n\n步枪简介\n\n第二段")
        assertEquals("步枪简介\n\n第二段",text)
        assertTrue("弹匣容量" to "40" in facts)
        val item = TerminalItem("id","P4-AR","Behring",TerminalCategory.PERSONAL,emptyList(),"—","—","")
        val result = wikiReferenceSections(item,facts,listOf("射速" to "810 RPM")).toString()
        assertTrue(result.contains("810 RPM"))
        assertFalse(result.contains("550 rpm"))
        assertTrue(result.contains("瞄具"))
    }

    @Test fun perseusPreservesActualSourceUnitsAndZeroValues() {
        // Public Wiki /api/v2/vehicles/Perseus, selected keys from a single detail response.
        val game = JSONObject("""{"health":389204,"shield":{"hp":211200},"armor":{"health":48672},
            "crew":{"min":6,"max":6},"cargo_capacity":96,"speed":{"scm":150,"max":1050},
            "agility":{"pitch":15,"yaw":15,"roll":25,"pitch_boosted":22.5,"roll_boosted":50},
            "weapon_snapshot":{"pilot_guns_count":0},"seating":{"ejection_seats":0},
            "insurance":{"claim_time":38,"expedite_time":9.5,"expedite_cost":24850},
            "components":[{"name":"Pontes","mounts":1,"quantity":1,"size":"3"}]}""")
        val rows = wikiDetailFacts(game, true)
        assertTrue("驾驶席武器" to "0" in rows)
        assertTrue("船体生命" to "389,204 HP" in rows)
        assertTrue("护盾容量" to "211,200 HP" in rows)
        assertTrue("最大航速" to "1,050 m/s" in rows)
        assertTrue("原厂组件／Pontes" to "S3   ×1" in rows)
        assertTrue("加急费用" to "24,850 aUEC" in rows)
        assertFalse(rows.any { it.first == "滚转加速度" || it.first == "量子航程" })
        val item = TerminalItem("perseus","Perseus","RSI",TerminalCategory.VEHICLES,emptyList(),"—","—","",
            details = rows + listOf("版本" to "scm-4.10", "制造商" to "RSI", "厂商" to "RSI"), sourceVersion="scm-4.10")
        val out = wikiReferenceSections(item,listOf("厂商" to "RSI"),emptyList())
        assertTrue(out.any { it["title"] == "姿态机动" })
        assertFalse(out.toString().contains("scm-4.10"))
        assertEquals(1,Regex("label=厂商").findAll(out.toString()).count())
        assertFalse(out.toString().contains("原厂组件／"))
    }

    @Test fun gameItemFalloffRequiresCompletePositiveChannelData() {
        val source = JSONObject("""{"is_craftable":true,"is_lootable":false,"personal_weapon":{"ammunition":{
            "impact_damage_map":{"energy":17.5,"physical":0},
            "damage_drop_min_damage":{"energy":14.5,"physical":0},
            "damage_drop_min_distance":{"energy":20,"physical":0}}}}""")
        val rows = wikiDetailFacts(source,false)
        assertTrue("能量初始伤害" to "17.5" in rows)
        assertTrue("能量最低伤害" to "14.5" in rows)
        assertTrue("能量衰减起点" to "20 m" in rows)
        assertTrue("可制造" to "是" in rows)
        assertTrue("可作为战利品" to "否" in rows)
        assertFalse(rows.any { it.first == "物理衰减起点" })
        assertTrue(wikiDetailFacts(JSONObject(),false).isEmpty())
    }
}
