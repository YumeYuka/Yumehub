package moe.yumeyuka.yumehub.data.repository

import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import moe.yumeyuka.yumehub.data.api.GitHubGraphQlApi
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore

class CommentSuggestions(private val api: GitHubGraphQlApi, private val tokens: TokenStore) {
    fun session() = Session(GithubGraphQlSession(api, tokens, tokens.accountLogin.value))

    class Session internal constructor(private val source: GithubGraphQlSession) {
        suspend fun mentions(owner: String, name: String, prefix: String): List<String> {
            val result =
                source.execute(
                    """query MentionCandidates(${'$'}owner:String!,${'$'}name:String!,${'$'}prefix:String){
                    repository(owner:${'$'}owner,name:${'$'}name){mentionableUsers(first:8,query:${'$'}prefix){nodes{login}}}
                }""",
                    buildJsonObject {
                        put("owner", owner)
                        put("name", name)
                        if (prefix.isNotEmpty()) put("prefix", prefix)
                    },
                )
            return result
                .graphObject("repository")
                .graphObject("mentionableUsers")
                .graphNodes()
                .map { it.graphRequiredText("login") }
        }

        suspend fun replies(): List<Pair<String, String>> = buildList {
            var cursor: String? = null
            val seen = mutableSetOf<String>()
            do {
                val response =
                    source.execute(
                        """query MyReplies(${'$'}after:String){viewer{savedReplies(first:50,after:${'$'}after){nodes{title body} pageInfo{endCursor hasNextPage}}}}""",
                        buildJsonObject { put("after", cursor) },
                    )
                val replies = response.graphObject("viewer").graphObject("savedReplies")
                replies.graphNodes().forEach {
                    add(it.graphRequiredText("title") to it.graphRequiredText("body"))
                }
                cursor = replies.graphCursor(cursor)
            } while (cursor != null && seen.add(cursor) && size < 500)
        }
    }
}
