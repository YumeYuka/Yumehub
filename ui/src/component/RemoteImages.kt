package moe.yumeyuka.yumehub.ui.component

import android.content.Context
import com.github.panpf.sketch.SingletonSketch
import com.github.panpf.sketch.Sketch
import com.github.panpf.sketch.decode.supportAnimatedWebp
import com.github.panpf.sketch.decode.supportGif
import com.github.panpf.sketch.decode.supportSvg
import com.github.panpf.sketch.fetch.supportOkHttpHttpUri
import com.github.panpf.sketch.http.OkHttpStack
import com.github.panpf.sketch.util.Logger
import okhttp3.OkHttpClient

/** 全局图片加载器：复用应用 OkHttp，内存与磁盘缓存、尺寸解码交给 Sketch。 */
fun initializeImageLoader(context: Context, client: OkHttpClient) {
    SingletonSketch.setSafe { appContext ->
        Sketch(appContext) {
            components {
                supportOkHttpHttpUri(OkHttpStack(client))
                // shields.io 等 README 徽标以 SVG 返回，交给 Sketch 原生解码。
                supportSvg()
                // README 的演示动图按帧绘制；不注册时只会停在第一帧。
                supportGif()
                supportAnimatedWebp()
            }
            logger(Logger.Level.Warn)
        }
    }
}
