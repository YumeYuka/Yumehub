package moe.yumeyuka.markdown.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SvgPolicyTest {
    @Test
    fun classifiesMimeAndSniffedSvgResponsesAndRejectsFailureOrOversize() {
        assertEquals(
            SvgResponseKind.SVG,
            classifySvgResponse(true, "image/svg+xml; charset=utf-8", "<svg/>", 6),
        )
        assertEquals(
            SvgResponseKind.SVG,
            classifySvgResponse(
                true,
                "application/octet-stream",
                "<?xml?><svg viewBox=\"0 0 1 1\">",
                64,
            ),
        )
        assertEquals(SvgResponseKind.BITMAP, classifySvgResponse(true, "image/png", "PNG", 10))
        assertEquals(
            SvgResponseKind.BITMAP,
            classifySvgResponse(true, "image/png", "PNG", 2_000_000),
        )
        assertEquals(
            SvgResponseKind.FAILURE,
            classifySvgResponse(true, "application/octet-stream", "<svg/>", 1_000_001),
        )
        assertEquals(
            SvgResponseKind.FAILURE,
            classifySvgResponse(false, "image/svg+xml", "<svg/>", 6),
        )
        assertEquals(
            SvgResponseKind.FAILURE,
            classifySvgResponse(true, "image/svg+xml", "<svg/>", 1_000_001),
        )
    }

    @Test
    fun resolvesAspectRatioWithoutInventingUnknownSize() {
        val svg = assertNotNull(sanitizeSvgDocument("<svg viewBox=\"0 0 40 20\"/>"))
        assertEquals(40f to 20f, resolveSvgIntrinsicDimensions(svg))
        val widthOnly =
            assertNotNull(sanitizeSvgDocument("<svg width=\"80\" viewBox=\"0 0 40 20\"/>"))
        assertEquals(80f to 40f, resolveSvgIntrinsicDimensions(widthOnly))
        assertNull(resolveSvgIntrinsicDimensions(assertNotNull(sanitizeSvgDocument("<svg/>"))))
        assertTrue(
            resolveSvgIntrinsicDimensions(svg)!!.first /
                resolveSvgIntrinsicDimensions(svg)!!.second == 2f,
        )
        assertNull(
            resolveSvgIntrinsicDimensions(
                assertNotNull(sanitizeSvgDocument("<svg width=\"3e38\" viewBox=\"0 0 1 10\"/>")),
            ),
        )
        assertEquals(
            3e38f to 3e38f,
            resolveSvgIntrinsicDimensions(
                assertNotNull(
                    sanitizeSvgDocument("<svg width=\"3e38\" viewBox=\"0 0 3e38 3e38\"/>"),
                ),
            ),
        )
    }
}
