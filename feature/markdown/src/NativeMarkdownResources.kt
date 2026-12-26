package moe.yumeyuka.yumehub.feature.markdown

import android.content.ComponentCallbacks2
import java.util.WeakHashMap
import moe.yumeyuka.markdown.compose.trimNativeHtmlLayoutCaches
import moe.yumeyuka.markdown.compose.trimNativeSvgBitmapCache

/**
 * Application callbacks and document owners both run on the main thread. Never recycle a bitmap
 * here: active draw scopes may still own it after eviction.
 */
object NativeMarkdownResources {
    private val documents = WeakHashMap<NativeMarkdownDocumentCache, Unit>()

    internal fun register(owner: NativeMarkdownDocumentCache) {
        documents[owner] = Unit
    }

    @Suppress("DEPRECATION")
    fun trimMemory(level: Int) {
        when {
            level >= ComponentCallbacks2.TRIM_MEMORY_BACKGROUND ||
                level == ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL -> clear()
            level == ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN ||
                level == ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW -> trim(false)
        }
    }

    fun clear() = trim(true)

    private fun trim(clear: Boolean) {
        trimNativeSvgBitmapCache(clear)
        NativeMarkdownImageMetaCache.trim(clear)
        trimNativeHtmlLayoutCaches(clear)
        documents.keys.toList().forEach { it.trim(clear) }
    }
}
