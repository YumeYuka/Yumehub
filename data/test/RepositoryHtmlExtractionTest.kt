package moe.yumeyuka.yumehub.data.repository

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import moe.yumeyuka.yumehub.data.api.dto.WorkTaskProgressDto
import org.junit.Assert.assertEquals
import org.junit.Test

class RepositoryHtmlExtractionTest {
    private fun json(raw: String) = Json.parseToJsonElement(raw).jsonObject

    @Test
    fun searchHighlightOffsetsUseDecodedTextAndMergeNestedMarks() {
        val html =
            " \t&#x1F680; <MARK>&lt;<mark>x&amp;</mark>&gt;</MARK><!-- hidden --><mark></mark>  "

        assertEquals(
            SearchCodeLine(" \t\uD83D\uDE80 <x&>  ", listOf(SearchCodeMatch(5, 9))),
            parseSearchCodeLine(html),
        )
    }

    @Test
    fun workspacePreviewPreservesLineWhitespaceAndBreaks() {
        val repository =
            json(
                """
                {"object":{"oid":"commit","file":{"fileType":{"fileLines":[
                  {"number":1,"html":"<span>\t  &lt;x&gt;&nbsp;&amp;</span><br><span>  y </span>"},
                  {"number":2,"html":"  plain  "}
                ]}}}}
                """
                    .trimIndent(),
            )

        assertEquals("\t  <x>\u00A0&\n  y \n  plain  ", parseWorkspaceFilePreview(repository).lines)
    }

    @Test
    fun releaseExcerptNormalizesWhitespaceAndExcludesNonTextNodes() {
        val node =
            json(
                """
                {"__typename":"PublishedReleaseFeedItem","identifier":"release","release":{
                  "repository":{"name":"repo","owner":{"login":"octo"}},
                  "shortDescriptionHTML":"<p>  First <b>A&nbsp; B</b></p><!-- hidden --><script>hidden</script><p>&lt;tag&gt; &amp; last<br>line </p>"
                }}
                """
                    .trimIndent(),
            )

        assertEquals(
            "First A B <tag> & last line",
            dashboardFeedEvent(node)?.payload?.release?.body,
        )
    }

    @Test
    fun taskProgressCountsRealInputsAndUsesCheckedAttributePresence() {
        val html =
            """
            <!-- <input class="tlb-checkbox" checked> -->
            <div class="task-list-item-checkbox" checked></div>
            <input class="task-list-item-checkbox tlb-checkbox" CHECKED>
            <input class="tlb-checkbox">
            <input class="tlb-issue-reference-number" checked="false">
            """
                .trimIndent()

        assertEquals(WorkTaskProgressDto(completed = 2, total = 3), html.workTaskProgress())
    }
}
