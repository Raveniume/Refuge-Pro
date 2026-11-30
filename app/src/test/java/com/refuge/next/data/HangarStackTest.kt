package com.refuge.next.data

import org.junit.Assert.*
import org.junit.Test

class HangarStackTest {
    private fun pledge(id: Long) = HangarItem("本地译名", "$20", "2026-11-01", 0,
        id = id, originalName = "Upgrade", status = "Attributed", insurance = "LTI",
        includedItems = listOf("A", "B"), includedEntries = listOf(HangarIncludedItem("Hull")),
        isUpgrade = true, upgradeFrom = "Aurora", upgradeTo = "Arrow")

    @Test fun samePledgesPreserveIndividualDatesPagesAndChosenIdFirst() {
        val first = pledge(41)
        val next = pledge(87).copy(date = "2025-02-01", page = 3, price = "$20.00")
        val stack = stackHangarItems(listOf(first, next, first)).single()
        assertEquals(listOf(first, next), stack.members)
        assertEquals(2, stack.quantity)
        assertEquals(listOf(87L, 41L), stack.reclaimFrom(next).idList)
        assertEquals(87L, stack.reclaimFrom(next).id)
    }

    @Test fun variantsStaySeparate() {
        val base = pledge(1)
        val variants = listOf(
            pledge(2).copy(status = "Gifted"), pledge(3).copy(price = "$21"),
            pledge(4).copy(includedItems = listOf("B", "A")), pledge(5).copy(includedEntries = emptyList()),
            pledge(6).copy(isGiftable = false), pledge(7).copy(isReclaimable = false),
            pledge(8).copy(upgradeFrom = "Mustang"), pledge(9).copy(upgradeTo = "Gladius"),
            pledge(12).copy(imageUrl = "https://media.example/600i-bis.png"),
            pledge(13).copy(includedEntries = listOf(HangarIncludedItem("Hull", subtitle = "Best in Show"))),
            pledge(10).copy(insurance = "6M"), pledge(11).copy(canUpgrade = true),
        )
        assertTrue(stackHangarItems(listOf(base) + variants).all { it.quantity == 1 })
    }

    @Test fun oldAggregateOverlappingExactRowsKeepsCountAndNeverInventsIds() {
        val aggregate = pledge(10).copy(idList = listOf(10, 20, 20, 30), quantity = 5)
        val exact = pledge(20).copy(date = "2025-01-01", page = 4)
        val stack = stackHangarItems(listOf(aggregate, exact)).single()
        assertEquals(5, stack.quantity)
        assertEquals(2, stack.unidentified)
        assertEquals(exact, stack.members.single { it.id == 20L })
        assertEquals(-1, stack.members.single { it.id == 30L }.page)
        assertEquals("—", stack.members.single { it.id == 30L }.date)
        assertEquals(3, stack.reclaimFrom(exact).quantity)
        assertEquals(setOf(10L, 20L, 30L), stack.reclaimFrom(exact).idList.toSet())
    }
}
