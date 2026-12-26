package moe.yumeyuka.yumehub.ui

import moe.yumeyuka.yumehub.data.cache.DataDomain
import moe.yumeyuka.yumehub.data.cache.DataFreshness
import moe.yumeyuka.yumehub.ui.component.PagingSlotKeys
import moe.yumeyuka.yumehub.ui.component.loadedPagingIndex
import moe.yumeyuka.yumehub.ui.navigation.PageRefreshGate
import moe.yumeyuka.yumehub.ui.navigation.RefreshOpportunity
import org.junit.Assert.*
import org.junit.Test

class PagingRefreshTest {
    @Test
    fun initialSlotsFollowEntitiesAcrossReorderingAndForgetRemovedItems() {
        val slots = PagingSlotKeys("list")
        val skeleton = slots.update(emptyList(), loading = false, initialLoading = true)
        val items = List(1000) { it.toString() }
        val first = slots.update(items, loading = false)
        assertEquals(skeleton, first.take(4))
        assertEquals(first.reversed(), slots.update(items.reversed(), loading = false))
        slots.update(items.drop(1), loading = false)
        val reloaded = slots.update(items, loading = false)
        assertNotEquals(first.first(), reloaded.first())
        assertEquals(first.drop(1), reloaded.drop(1))
    }

    @Test
    fun prependedEntityCannotClaimAppendSlot() {
        val slots = PagingSlotKeys("list")
        val loading = slots.update(listOf("a", "b"), loading = true)
        val prepended = slots.update(listOf("new", "a", "b"), loading = true)
        assertEquals(loading, prepended.drop(1))
        val loaded = slots.update(listOf("new", "a", "b", "c", "d"), loading = false)
        assertEquals(prepended, loaded.take(4))
        assertEquals(loaded.size, loaded.distinct().size)
    }

    @Test
    fun reactivationChecksAnExpiredPageWithoutDuplicatingTheInitialRead() {
        val gate = PageRefreshGate()
        val interval = DataFreshness.ActiveMillis
        assertEquals(
            RefreshOpportunity.None,
            gate.opportunity(0L, emptyMap(), active = true, refreshInitially = false),
        )
        assertEquals(
            RefreshOpportunity.None,
            gate.opportunity(interval - 1, emptyMap(), active = true),
        )
        assertEquals(
            RefreshOpportunity.Refresh,
            gate.opportunity(interval, emptyMap(), active = true),
        )
    }

    @Test
    fun hiddenOrDisabledTimeNeitherChecksNorConsumesInvalidations() {
        val gate = PageRefreshGate()
        val versions = mapOf(DataDomain.Work to 1L)
        val interval = DataFreshness.ActiveMillis
        assertEquals(RefreshOpportunity.None, gate.opportunity(0L, versions, active = false))
        assertEquals(RefreshOpportunity.Refresh, gate.opportunity(1L, versions, active = true))
        val changed = mapOf(DataDomain.Work to 2L)
        assertEquals(
            RefreshOpportunity.None,
            gate.opportunity(interval * 2, changed, active = false, opportunistic = true),
        )
        assertEquals(
            RefreshOpportunity.Refresh,
            gate.opportunity(interval * 2, changed, active = true, refreshOnExpiry = false),
        )
    }

    @Test
    fun pollingOffersChecksWithoutStartingAnotherExpiryInterval() {
        val gate = PageRefreshGate()
        val interval = DataFreshness.ActiveMillis
        assertEquals(RefreshOpportunity.Refresh, gate.opportunity(0L, emptyMap(), active = true))
        val tick = gate.millisUntilNextCheck(0L, opportunistic = true)
        assertTrue(tick in 1L until interval)
        assertEquals(
            RefreshOpportunity.Check,
            gate.opportunity(tick, emptyMap(), active = true, opportunistic = true),
        )
        assertEquals(interval - tick, gate.millisUntilNextCheck(tick))
        assertEquals(
            RefreshOpportunity.Refresh,
            gate.opportunity(interval, emptyMap(), active = true, opportunistic = true),
        )
        assertEquals(
            RefreshOpportunity.Check,
            gate.opportunity(interval + tick, emptyMap(), active = true, opportunistic = true),
        )
        assertEquals(
            RefreshOpportunity.None,
            gate.opportunity(
                interval * 3,
                emptyMap(),
                active = true,
                refreshOnExpiry = false,
                opportunistic = true,
            ),
        )
    }

    @Test
    fun visibleStableIdStillAnchorsTheLoadedRowWhenTheHeadChanges() {
        val slots = PagingSlotKeys("list")
        val old = slots.update(listOf(null, "a", "b"), loading = false)
        val current = slots.update(listOf(null, "new", "a", "b", null), loading = false)
        val currentPositions = current.withIndex().associate { (index, id) -> id to index }
        assertEquals(2, loadedPagingIndex(old[2], currentPositions, 1, 3))
        assertNull(loadedPagingIndex("header", currentPositions, 1, 3))
        assertNull(loadedPagingIndex(current.first(), currentPositions, 1, 3))
        assertNull(loadedPagingIndex(current.last(), currentPositions, 1, 3))
    }
}
