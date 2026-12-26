package moe.yumeyuka.yumehub.data.api

import kotlinx.serialization.json.JsonObject
import moe.yumeyuka.yumehub.data.api.dto.EditableProfile
import moe.yumeyuka.yumehub.data.api.dto.ForkRepositoryRequest
import moe.yumeyuka.yumehub.data.api.dto.ProfileSocialAccountDto
import moe.yumeyuka.yumehub.data.api.dto.RepositoryDto
import moe.yumeyuka.yumehub.data.api.dto.RepositoryLicenseDto
import moe.yumeyuka.yumehub.data.markdown.GithubMarkdownRequest
import moe.yumeyuka.yumehub.data.network.GithubGeneration
import moe.yumeyuka.yumehub.data.network.SingleSubmission
import okhttp3.ResponseBody
import retrofit2.Call
import retrofit2.SkipCallbackExecutor
import retrofit2.http.Body
import retrofit2.http.GET
import retrofit2.http.HTTP
import retrofit2.http.Header
import retrofit2.http.PATCH
import retrofit2.http.POST
import retrofit2.http.Path
import retrofit2.http.Streaming
import retrofit2.http.Tag

interface GitHubApi {
    @GET("repos/{owner}/{repo}/actions/jobs/{job}")
    suspend fun workflowJob(
        @Path("owner") owner: String,
        @Path("repo") repo: String,
        @Path("job") job: Long,
        @Header("Authorization") auth: String,
    ): JsonObject

    @GET("repos/{owner}/{repo}/actions/runs/{run}/jobs?per_page=100")
    suspend fun workflowJobs(
        @Path("owner") owner: String,
        @Path("repo") repo: String,
        @Path("run") run: Long,
        @retrofit2.http.Query("page") page: Int,
        @Header("Authorization") auth: String,
    ): JsonObject

    @GET("repos/{owner}/{repo}/actions/runs/{run}/pending_deployments")
    suspend fun pendingDeployments(
        @Path("owner") owner: String,
        @Path("repo") repo: String,
        @Path("run") run: Long,
        @Header("Authorization") auth: String,
    ): List<JsonObject>

    @POST("repos/{owner}/{repo}/actions/runs/{run}/pending_deployments")
    suspend fun reviewDeployment(
        @Path("owner") owner: String,
        @Path("repo") repo: String,
        @Path("run") run: Long,
        @Header("Authorization") auth: String,
        @Body body: JsonObject,
        @Tag policy: SingleSubmission = SingleSubmission,
    )

    @POST("repos/{owner}/{repo}/actions/runs/{run}/cancel")
    suspend fun cancelWorkflow(
        @Path("owner") owner: String,
        @Path("repo") repo: String,
        @Path("run") run: Long,
        @Header("Authorization") auth: String,
        @Tag policy: SingleSubmission = SingleSubmission,
    )

    @POST("repos/{owner}/{repo}/actions/runs/{run}/rerun")
    suspend fun rerunWorkflow(
        @Path("owner") owner: String,
        @Path("repo") repo: String,
        @Path("run") run: Long,
        @Header("Authorization") auth: String,
        @Tag policy: SingleSubmission = SingleSubmission,
    )

    @POST("repos/{owner}/{repo}/actions/jobs/{job}/rerun")
    suspend fun rerunJob(
        @Path("owner") owner: String,
        @Path("repo") repo: String,
        @Path("job") job: Long,
        @Header("Authorization") auth: String,
        @Tag policy: SingleSubmission = SingleSubmission,
    )

    @GET("repos/{owner}/{repo}/pulls/comments/{comment}")
    suspend fun inlineReview(
        @Path("owner") owner: String,
        @Path("repo") repo: String,
        @Path("comment") comment: Long,
        @Header("Authorization") auth: String,
    ): JsonObject

    @POST("user/repos")
    suspend fun createRepository(
        @Header("Authorization") auth: String,
        @Body request: JsonObject,
        @Tag policy: SingleSubmission = SingleSubmission,
    ): RepositoryDto

    @POST("repos/{owner}/{repo}/generate")
    suspend fun fromTemplate(
        @Path("owner") owner: String,
        @Path("repo") repo: String,
        @Header("Authorization") auth: String,
        @Body request: JsonObject,
        @Tag policy: SingleSubmission = SingleSubmission,
    ): RepositoryDto

    @GET("gitignore/templates")
    suspend fun ignoreTemplates(@Header("Authorization") auth: String): List<String>

    @GET("licenses?per_page=100")
    suspend fun licenses(@Header("Authorization") auth: String): List<JsonObject>

    @Streaming
    @SkipCallbackExecutor
    @retrofit2.http.Headers("Accept: application/vnd.github.raw+json")
    @GET("repos/{owner}/{repo}/contents/{path}")
    fun rawFile(
        @Path("owner") owner: String,
        @Path("repo") repo: String,
        @Path("path", encoded = true) encodedPath: String,
        @retrofit2.http.Query("ref") ref: String,
        @Header("Authorization") auth: String,
    ): Call<ResponseBody>

    @GET("user")
    suspend fun editableProfile(
        @Header("Authorization") authorization: String,
        @Tag generation: GithubGeneration,
    ): EditableProfile

    @PATCH("user")
    suspend fun updateProfile(
        @Header("Authorization") authorization: String,
        @Body changes: JsonObject,
        @Tag generation: GithubGeneration,
        @Tag policy: SingleSubmission = SingleSubmission,
    ): EditableProfile

    @GET("user/social_accounts")
    suspend fun socialAccounts(
        @Header("Authorization") authorization: String,
        @Tag generation: GithubGeneration,
    ): List<ProfileSocialAccountDto>

    @POST("user/social_accounts")
    suspend fun addSocialAccount(
        @Header("Authorization") authorization: String,
        @Body body: JsonObject,
        @Tag generation: GithubGeneration,
        @Tag policy: SingleSubmission = SingleSubmission,
    ): List<ProfileSocialAccountDto>

    @HTTP(method = "DELETE", path = "user/social_accounts", hasBody = true)
    suspend fun removeSocialAccount(
        @Header("Authorization") authorization: String,
        @Body body: JsonObject,
        @Tag generation: GithubGeneration,
        @Tag policy: SingleSubmission = SingleSubmission,
    )

    @SkipCallbackExecutor
    @Streaming
    @POST("markdown")
    fun renderMarkdown(
        @Body request: GithubMarkdownRequest,
        @Header("Authorization") authorization: String,
        @Tag generation: GithubGeneration,
    ): Call<ResponseBody>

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
