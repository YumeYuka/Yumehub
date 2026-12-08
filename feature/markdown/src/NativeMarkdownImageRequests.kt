package moe.yumeyuka.yumehub.feature.markdown

import android.content.Context
import androidx.compose.ui.unit.IntSize
import com.github.panpf.sketch.cache.CacheKeyMapper
import com.github.panpf.sketch.request.ImageRequest

/** 三层缓存均绑定当前正文资源作用域，同时保留 Sketch 默认的尺寸、变换等键。 */
internal fun nativeMarkdownImageRequest(
    context: Context,
    url: String,
    resourceNamespace: String,
    displaySize: IntSize = IntSize.Zero,
): ImageRequest {
    val mapper = NativeMarkdownImageCacheKeyMapper(resourceNamespace)
    return ImageRequest.Builder(context, url)
        .downloadCacheKeyMapper(mapper)
        .resultCacheKeyMapper(mapper)
        .memoryCacheKeyMapper(mapper)
        .apply {
            // 首帧还没有布局尺寸时不能交给 AsyncImage 用占位大小解码，否则报告的固有
            // 尺寸会等于占位尺寸，正文里的图片会永远停在 16dp。先用像素预算一致的
            // 探测尺寸解码，取得真实宽高比后再按显示像素解码。
            if (displaySize.width > 0 && displaySize.height > 0) {
                size(displaySize.width, displaySize.height)
            } else {
                size(IntrinsicProbeSize, IntrinsicProbeSize)
            }
        }
        .build()
}

private const val IntrinsicProbeSize = 2048

private data class NativeMarkdownImageCacheKeyMapper(private val namespace: String) :
    CacheKeyMapper {
    override fun map(key: String): String = "markdown-resource:$namespace:$key"
}
