package moe.yumeyuka.yumehub.data.api

import moe.yumeyuka.yumehub.data.api.dto.GraphQlRequest
import moe.yumeyuka.yumehub.data.api.dto.GraphQlResponse
import moe.yumeyuka.yumehub.data.network.GithubCall
import moe.yumeyuka.yumehub.data.network.SingleSubmission
import moe.yumeyuka.yumehub.data.storage.mmkv.TokenStore
import retrofit2.http.Body
import retrofit2.http.HeaderMap
import retrofit2.http.POST
import retrofit2.http.Tag

/** 复用当前登录认证的 GraphQL 通道，供设备审批与首页收藏等请求使用 */
interface GitHubGraphQlApi {
    suspend fun execute(
        request: GraphQlRequest,
        headers: Map<String, String> = emptyMap(),
        policy: SingleSubmission? = null,
    ): GraphQlResponse
}

suspend fun GitHubGraphQlApi.executeInSession(
    tokens: TokenStore,
    account: String,
    generation: Long,
    request: GraphQlRequest,
): GraphQlResponse =
    execute(request, tokens.authorization(account, generation)).also {
        tokens.requireSession(account, generation)
    }

internal interface GitHubGraphQlWire {
    @POST("graphql")
    suspend fun execute(
        @Body request: GraphQlRequest,
        @HeaderMap headers: Map<String, String>,
        @Tag policy: SingleSubmission?,
        @Tag call: GithubCall?,
    ): retrofit2.Response<GraphQlResponse>
}
