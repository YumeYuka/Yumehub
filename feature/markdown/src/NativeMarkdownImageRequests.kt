package moe.yumeyuka.yumehub.feature.markdown

import android.content.Context
import com.github.panpf.sketch.cache.CacheKeyMapper
import com.github.panpf.sketch.request.ImageRequest
import moe.yumeyuka.yumehub.ui.component.supportMarkdownFrameImages

/**
 * 三层缓存均绑定当前会话资源作用域，并固定统一的解码上限：
 * 1. 预取和正文共享 Sketch 的下载缓存与静态解码缓存；动画实例不共享。
 * 2. Sketch 默认 LESS_PIXELS 不会放大小图，同时将超大原图约束在安全像素预算内。
 */
internal fun nativeMarkdownImageRequest(
    context: Context,
    url: String,
    resourceNamespace: String,
): ImageRequest {
    val mapper = NativeMarkdownImageCacheKeyMapper(resourceNamespace)
    return ImageRequest.Builder(context.applicationContext, url)
        .downloadCacheKeyMapper(mapper)
        .resultCacheKeyMapper(mapper)
        .memoryCacheKeyMapper(mapper)
        .components {
            add(MarkdownSvgSketchDecoder)
            supportMarkdownFrameImages()
        }
        .size(IntrinsicProbeSize, IntrinsicProbeSize)
        .build()
}

private const val IntrinsicProbeSize = 2048

private data class NativeMarkdownImageCacheKeyMapper(private val namespace: String) :
    CacheKeyMapper {
    override fun map(key: String): String = "markdown-image-v2:${namespace.length}:$namespace:$key"
}
