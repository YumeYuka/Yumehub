package moe.yumeyuka.markdown.compose

import androidx.compose.runtime.MonotonicFrameClock
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield

class NativeRenderingResourcesTest {
    private class Frames : MonotonicFrameClock {
        val times = Channel<Long>(Channel.UNLIMITED)
        var requests = 0

        override suspend fun <R> withFrameNanos(onFrame: (Long) -> R): R {
            requests++
            return onFrame(times.receive() * 1_000_000L)
        }
    }

    @Test
    fun sharedClockStopsWithLastSubscriberAndExcludesIdleTime() {
        val frames = Frames()
        runBlocking(frames) {
            val clock = NativeSvgAnimationClock(this)
            yield()
            assertEquals(0, frames.requests)
            val first = clock.subscribe()
            val second = clock.subscribe()
            yield()
            assertEquals(1, frames.requests)
            frames.times.send(10)
            frames.times.send(26)
            yield()
            assertEquals(16L, clock.timeMillis)
            first.close()
            first.close()
            frames.times.send(42)
            yield()
            assertEquals(32L, clock.timeMillis)
            second.close()
            yield()
            assertFalse(coroutineContext[kotlinx.coroutines.Job]!!.children.any())
            val last = clock.subscribe()
            frames.times.send(3000)
            frames.times.send(3016)
            yield()
            assertEquals(48L, clock.timeMillis)
            last.close()
        }
    }

    @Test
    fun layoutCacheEvictsLeastRecentlyUsedFirst() {
        val cache = LayoutLru<Int>(3)
        repeat(3) { cache[it.toString()] = it }
        assertEquals(0, cache["0"])
        cache["3"] = 3
        assertFalse("1" in cache)
        cache.trim(false)
        assertEquals(listOf("3"), cache.keys.toList())
        cache.trim(true)
        assertTrue(cache.isEmpty())
    }
}
