package moe.yumeyuka.yumehub.feature.markdown

import android.content.res.AssetManager
import java.io.InputStream
import moe.yumeyuka.yumehub.ui.component.TextAssetArchive

private const val MarkdownAssetDirectory = "github-markdown"
private const val MarkdownStyleAssetDirectory = "$MarkdownAssetDirectory/styles/"

private val markdownArchive = TextAssetArchive("$MarkdownAssetDirectory.xz")

/** 原生排版只读取打包的 CSS 变量与语法配色；不保留 WebView 的 HTML、脚本或字体资源。 */
internal fun AssetManager.openMarkdownStyleAsset(name: String): InputStream =
    markdownArchive.open(this, "$MarkdownStyleAssetDirectory$name")
