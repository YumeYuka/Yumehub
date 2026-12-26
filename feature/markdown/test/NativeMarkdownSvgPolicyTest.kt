package moe.yumeyuka.yumehub.feature.markdown

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.unit.IntSize
import org.junit.Assert.*
import org.junit.Test

class NativeMarkdownSvgPolicyTest {
    @Test
    fun zoomOnlyPansWhereFittedImageOverflowsViewport() {
        val viewport = IntSize(400, 800)
        val pan = Offset(1000f, -1000f)
        assertEquals(Offset(200f, 0f), imagePanOffset(viewport, 5f, 2f, pan))
        assertEquals(Offset(0f, -400f), imagePanOffset(viewport, 0.2f, 2f, pan))
        assertEquals(Offset.Zero, imagePanOffset(viewport, 1f, 1f, pan))
    }

    @Test
    fun bitmapExtensionCheckExcludesDynamicSvgEndpoints() {
        assertTrue(isKnownBitmapImageUrl("https://example.com/banner.png?raw=true"))
        assertTrue(isKnownBitmapImageUrl("https://example.com/photo.WEBP#hash"))
        assertTrue(isKnownBitmapImageUrl("https://avatars.githubusercontent.com/u/12345?v=4"))
        assertTrue(isKnownBitmapImageUrl("https://user-images.githubusercontent.com/123/456"))
        assertFalse(isKnownBitmapImageUrl("https://example.com/anim.svg"))
        assertFalse(isKnownBitmapImageUrl("https://avatars.githubusercontent.com/u/12345.svg"))
        assertFalse(isKnownBitmapImageUrl("https://camo.githubusercontent.com/abc/68747470"))
        assertFalse(isKnownBitmapImageUrl("https://readme-typing-svg.demolab.com?lines=Hi"))
        assertFalse(isKnownBitmapImageUrl("https://example.com/svg?name=photo.png"))
        assertFalse(isKnownBitmapImageUrl("https://photo.png"))
        assertFalse(isKnownBitmapImageUrl("http://example.com/photo.png"))
    }
}
