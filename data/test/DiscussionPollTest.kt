package moe.yumeyuka.yumehub.data.repository

import kotlinx.serialization.json.*
import org.junit.Assert.*
import org.junit.Test

class DiscussionPollTest {
    private fun poll(options: JsonElement) = buildJsonObject {
        put("id", "poll")
        put("question", "Next feature?")
        put("viewerHasVoted", true)
        put("totalVoteCount", 5)
        put("viewerCanVote", false)
        put("options", options)
    }
        .discussionPoll()

    private val choices = buildJsonArray {
        repeat(9) { index ->
            addJsonObject {
                put("id", "choice$index")
                put("option", "Option $index")
                put("viewerHasVoted", index == 8)
                put("totalVoteCount", if (index == 8) 5 else 0)
            }
        }
    }

    @Test
    fun voteOnALaterOptionRetainsItsIdentityAndCount() {
        val result =
            poll(
                buildJsonObject {
                    put("nodes", choices)
                    put("totalCount", choices.size)
                },
            )
        val selected = result.options.single { it.viewerHasVoted }
        assertEquals("choice8", selected.id)
        assertEquals(result.totalVoteCount, selected.totalVoteCount)
        assertFalse(result.viewerCanVote)
    }

    @Test
    fun hiddenOrTruncatedOptionsKeepTheQuestionWithoutOfferingAPartialBallot() {
        for (options in
            listOf(
                JsonNull,
                buildJsonObject {
                    put("nodes", choices)
                    put("totalCount", 10)
                },
                buildJsonObject {
                    put("nodes", JsonArray(choices.dropLast(1) + JsonNull))
                    put("totalCount", 9)
                },
            )) {
            val result = poll(options)
            assertEquals("Next feature?", result.question)
            assertTrue(result.options.isEmpty())
        }
    }
}
