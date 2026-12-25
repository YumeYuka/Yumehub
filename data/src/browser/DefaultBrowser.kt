package moe.yumeyuka.yumehub.data.browser

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import java.net.URI
import java.net.URISyntaxException
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/** 解析系统默认浏览器；无主机名 https 只匹配通用浏览器，不会命中域名专属应用。 */
fun defaultBrowserPackage(context: Context): String? =
    resolveBrowserPackage(context, Intent(Intent.ACTION_VIEW, Uri.parse("https:")))
        ?: resolveBrowserPackage(
            context,
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_APP_BROWSER),
        )

/** 外部地址可能来自仓库内容或第三方检查，不能让任意协议进入系统 Intent。 */
internal fun externalLink(url: String): URI? {
    if (url.length > 32_768 || url.any { it.isISOControl() || it == '\\' }) return null
    if (url.startsWith("mailto:", true)) {
        val mail =
            try {
                URI(url)
            } catch (_: URISyntaxException) {
                return null
            }
        val address = mail.schemeSpecificPart.substringBefore('?')
        return mail.takeIf {
            mail.isOpaque &&
                mail.fragment == null &&
                '@' in address &&
                !address.startsWith("//") &&
                mail.schemeSpecificPart.none(Char::isISOControl)
        }
    }
    if (!url.startsWith("https://", true) && !url.startsWith("http://", true)) return null
    return url.toHttpUrlOrNull()
        ?.takeIf {
            it.username.isEmpty() &&
                it.password.isEmpty() &&
                it.host != "appassets.androidplatform.net"
        }
        ?.toUri()
}

fun openExternalUri(context: Context, url: String): Boolean {
    val link = externalLink(url) ?: return false
    val uri = Uri.parse(link.toASCIIString()).normalizeScheme()
    val intent =
        if (link.scheme.equals("mailto", true)) {
            Intent(Intent.ACTION_SENDTO, uri)
        } else {
            Intent(Intent.ACTION_VIEW, uri)
                .addCategory(Intent.CATEGORY_BROWSABLE)
                .setPackage(defaultBrowserPackage(context) ?: return false)
        }
    if (context !is Activity) intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    return try {
        context.startActivity(intent)
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }
}

private fun resolveBrowserPackage(context: Context, intent: Intent): String? =
    context.packageManager
        .resolveActivity(intent, PackageManager.MATCH_DEFAULT_ONLY)
        ?.activityInfo
        ?.packageName
        ?.takeUnless(::isSystemResolver)

private fun isSystemResolver(packageName: String): Boolean = packageName in SYSTEM_RESOLVER_PACKAGES

private val SYSTEM_RESOLVER_PACKAGES = setOf("android", "com.android.intentresolver")
