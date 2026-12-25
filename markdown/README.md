# GitHub 正文的原生 Compose 渲染

`markdown:core` 通过 `GithubHtmlParser.parse(html, options)` 将 GitHub 返回的 HTML 清洗成不可变文档。`markdown:compose` 提供 `NativeHtmlDocument`、`NativeHtmlViewport` 和供宿主懒列表使用的 `NativeHtmlBlockItem`。网络请求、图片解码和业务回调由 `feature:markdown` 接入。

Yumehub 从 GitHub 读取 README、Issue 和评论的 HTML。原始 Markdown 预览仍调用 GitHub 的 GFM 接口。已有 HTML 可以在本地解析和排版，正文和 SVG 绘制不使用 WebView 或 JavaScript。

## 支持范围

- Compose 处理标题、链接、引用、任务列表、代码块、表格、图片、折叠内容和锚点。代码块可复制和切换换行。`<kbd>` 中的常用按键显示为 macOS 键帽，例如 `Ctrl` 对应 ⌃，`Command+Shift+P` 对应 ⌘⇧P。文档的纯文本保留原按键名。
- 公式支持 GitHub 的数学标签、`math` 代码块和正文中成对的 `$…$`、`$$…$$`、`\(…\)`、`\[…\]`。可排版上下标、分数、根式、求和、矩阵、分段函数和多行对齐公式。每个表达式最多 1024 个字符。
- `mermaid` 代码块支持流程图和基础时序图。流程图可画分支、汇合、循环和跨层连线，最多 32 个节点、48 条连线。公式和图表均在本地绘制，超出支持范围时保留源码。
- `nativeHtmlHeadings` 根据实际切片生成目录，`NativeHtmlViewport` 可注入列表状态和阅读工具。应用侧提供手动开启的联网分屏预览、长按全屏看图和 PNG 导出、阅读位置记录及按会话隔离的离线副本。
- `sanitizeSvgDocument` 清洗内联和远程 SVG。静态图和复杂底图由 resvg 绘制。简单变换、矩形网格和水平打字效果由 Compose 图层或 Canvas 播放。
- CSS 关键帧和 SMIL 支持部分数值、颜色、位移、缩放、描边、透明度和多边形动画。可拆分的图形复用底图并按显示帧时钟绘制。其余可插值的图形在后台生成帧，复杂文件的帧率取决于设备。未支持的效果尽量保留可读的静态画面。
- SVG 文字使用系统字体。嵌入的网页字体、复杂 `foreignObject` 布局、脚本、任意路径变形和完整浏览器 CSS 级联均未实现。

## 长文档与资源调度

- 普通文档和懒列表中的同一份文档各自共享一个 SVG 帧时钟。可见动画可独立暂停和继续，最后一个订阅退出后停止请求帧。矢量场景按显示帧绘制，复杂光栅场景按 33 ms 分桶，只处理最新进度，准备和失败时显示静态底图。
- 长 Issue、PR 描述和 Discussion 主帖与评论共用外层列表。含远程图的虚拟化文档优先加载在屏图片，滚动停稳再预取后续块；快速跳转会取消过时的预取。短正文、纯文本和仅含内联 SVG 的文档不启动额外的预取任务。
- 应用侧按内存压力缩减文档、布局和图片缓存。允许持久缓存的会话可在应用缓存目录短期复用清洗过的远程 SVG，按会话、主题和地址隔离，限 16 MiB、256 项，读取时重新校验和清洗。这不是永久离线副本。

## 回归验证

运行 `:markdown:core:test`、`:markdown:compose:testDebugUnitTest`、`:feature:markdown:testDebugUnitTest`。在 Android 设备上运行 `NativeMarkdownSvgRenderingTest` 和 `NativeMarkdownBlocksTest`，检查动画进度、暂停续播、静态文字、代码换行与表格滚动。性能检查时分别采集滚动与持续播放的 `dumpsys gfxinfo`，避免将截图耗时混进播放采样。

冷启动、探索页、固定长文档与联网主页的复测步骤见 [Android 阅读性能测试](../benchmark/README.md)。
