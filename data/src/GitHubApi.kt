package moe.yumeyuka.yumehub.data.api

import moe.yumeyuka.yumehub.data.api.dto.ForkRepositoryRequest
import moe.yumeyuka.yumehub.data.api.dto.RepositoryDto
import moe.yumeyuka.yumehub.data.api.dto.RepositoryLicenseDto
import moe.yumeyuka.yumehub.data.markdown.GithubMarkdownRequest
import moe.yumeyuka.yumehub.data.network.SingleSubmission
import okhttp3.ResponseBody
import retrofit2.Call
import retrofit2.SkipCallbackExecutor
import retrofit2.http.Body
import retrofit2.http.GET
import retrofit2.http.Header
import retrofit2.http.POST
import retrofit2.http.Path
import retrofit2.http.Streaming
import retrofit2.http.Tag

interface GitHubApi {
    @SkipCallbackExecutor
    @Streaming
    @POST("markdown")
    fun renderMarkdown(@Body request: GithubMarkdownRequest): Call<ResponseBody>

    @POST("repos/{owner}/{repo}/forks")
    suspend fun forkRepository(
        @Path("owner") owner: String,
        @Path("repo") repository: String,
        @Body request: ForkRepositoryRequest,
        @Header("Authorization") authorization: String? = null,
        @Tag policy: SingleSubmission = SingleSubmission,
    ): RepositoryDto

    @GET("repos/{owner}/{repo}/license")
    suspend fun getRepositoryLicense(
        @Path("owner") owner: String,
        @Path("repo") repository: String,
    ): RepositoryLicenseDto
}
