package moe.yumeyuka.yumehub.data.auth

import android.net.Uri
import moe.yumeyuka.yumehub.core.model.GithubWebOrigin
import moe.yumeyuka.yumehub.data.network.NetworkModule

object GitHubAuthConfig {
    const val CLIENT_ID = "3f8b8834a91f0caad392"
    const val CLIENT_SECRET = "00e76fc8358899d7795a46cd04ace865fcdc0165"
    const val REDIRECT_URI = "github://com.github.android/oauth"
    const val SCOPE =
        "user repo notifications admin:org read:discussion user:assets project workflow"
    const val ISSUER = "$GithubWebOrigin/login/oauth"
    const val AUTHORIZATION_ENDPOINT = "$ISSUER/authorize"
    const val TOKEN_ENDPOINT = "$ISSUER/access_token"
    const val METADATA_ENDPOINT =
        "$GithubWebOrigin/.well-known/oauth-authorization-server/login/oauth"
    const val ALLOW_SIGN_UP = false

    val redirectUri: Uri = Uri.parse(REDIRECT_URI)
    val authorizationEndpoint: Uri = Uri.parse(AUTHORIZATION_ENDPOINT)
    val tokenEndpoint: Uri = Uri.parse(TOKEN_ENDPOINT)
    val revocationEndpoint: String = "${NetworkModule.apiBaseUrl}applications/$CLIENT_ID/token"
}
