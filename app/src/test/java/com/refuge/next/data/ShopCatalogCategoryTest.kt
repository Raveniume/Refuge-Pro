package com.refuge.next.data

import org.junit.Assert.assertEquals
import org.junit.Test

class ShopCatalogCategoryTest {
    @Test fun liveSearchUsesParentProductIdEvenWhenTheSubtitleIsMissing() {
        assertEquals(StoreCategory.SHIPS, storeCategory("72", "Bonus Gear", StoreCategory.GEAR))
        assertEquals(StoreCategory.PAINTS, storeCategory("268", "", StoreCategory.SHIPS))
        assertEquals(StoreCategory.PACKAGES, storeCategory("45", "Standalone Ships", StoreCategory.SHIPS))
        assertEquals(StoreCategory.BUNDLES, storeCategory("270", "Paints", StoreCategory.PAINTS))
    }

    @Test fun oldSnapshotsRecoverFromOriginalRsiSubtitle() {
        for (old in listOf(StoreCategory.GEAR, StoreCategory.PAINTS)) {
            assertEquals(StoreCategory.SHIPS, storeCategory(null, "Standalone Ships", old))
        }
        assertEquals(StoreCategory.PAINTS, storeCategory(null, "Paints", StoreCategory.PAINTS))
        assertEquals(StoreCategory.SUBSCRIPTIONS, storeCategory(null, "", StoreCategory.SUBSCRIPTIONS))
    }
}
