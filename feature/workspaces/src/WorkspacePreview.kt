package moe.yumeyuka.yumehub.feature.workspaces

import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.graphics.drawable.AnimatedImageDrawable
import android.graphics.drawable.Drawable
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import android.widget.ImageView
import androidx.compose.foundation.Image
import androidx.compose.foundation.gestures.rememberTransformableState
import androidx.compose.foundation.gestures.transformable
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.isSpecified
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.ui.*
import io.github.yumeyucca.lucide.*
import java.io.File
import kotlin.math.roundToInt
import kotlinx.coroutines.*
import moe.yumeyuka.yumehub.data.repository.PreviewTooLarge
import moe.yumeyuka.yumehub.data.repository.WorkspaceEntry
import moe.yumeyuka.yumehub.data.repository.newWorkspacePath
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.ui.component.AppBottomSheet
import moe.yumeyuka.yumehub.ui.component.AppIcon

@Composable
internal fun NewFileSheet(
    directory: String,
    ref: String,
    entries: List<WorkspaceEntry>,
    dismiss: () -> Unit,
    create: (String) -> Unit,
) {
    val labels = LocalAppStrings.current.Workspaces
    val common = LocalAppStrings.current.Common
    var name by rememberSaveable { mutableStateOf("") }
    val valid = newWorkspacePath(directory, name) != null && entries.none { it.name == name }
    AppBottomSheet(
        labels.NewFile,
        dismiss,
        fitContent = true,
        topBar = {
            GlasmioTopBar(
                title = labels.NewFile,
                subtitle = ref.removePrefix("refs/heads/") + " · /" + directory,
                navigation = {
                    GlasmioIconButton(onClick = dismiss) {
                        AppIcon(Lucide.X, contentDescription = common.Close)
                    }
                },
                actions = {
                    GlasmioIconButton(enabled = valid, onClick = { create(name) }) {
                        AppIcon(Lucide.Check, contentDescription = common.Edit)
                    }
                },
            )
        },
    ) {
        Column(Modifier.fillMaxWidth().padding(16.dp)) {
            GlasmioTextField(
                value = name,
                onValueChange = { name = it },
                placeholder = labels.FileName,
                modifier =
                    Modifier.fillMaxWidth().semantics { contentDescription = labels.FileName },
            )
            if (name.isNotEmpty() && !valid)
                Text(labels.InvalidName, color = GlasmioTheme.colors.content)
        }
    }
}

private fun openPdf(dir: File, bytes: ByteArray): PdfRenderer {
    // Unlink the temporary file as soon as its seekable descriptor is open.
    val file = File.createTempFile("preview-", ".pdf", dir)
    try {
        file.writeBytes(bytes)
        val descriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        return try {
            PdfRenderer(descriptor)
        } catch (e: Exception) {
            descriptor.close()
            throw e
        }
    } finally {
        file.delete()
    }
}

private fun PdfRenderer.renderPage(index: Int): Bitmap =
    openPage(index).use { page ->
        val scale = 2304f / maxOf(page.width, page.height).coerceAtLeast(1)
        Bitmap.createBitmap(
                (page.width * scale).roundToInt().coerceAtLeast(1),
                (page.height * scale).roundToInt().coerceAtLeast(1),
                Bitmap.Config.ARGB_8888,
            )
            .also {
                it.eraseColor(android.graphics.Color.WHITE)
                page.render(it, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            }
    }

@Composable
internal fun WorkspacePreview(path: String, dismiss: () -> Unit, load: suspend () -> ByteArray) {
    val context = LocalContext.current.applicationContext
    val labels = LocalAppStrings.current.Workspaces
    val common = LocalAppStrings.current.Common
    val name = path.substringAfterLast('/')
    var retry by remember { mutableIntStateOf(0) }
    var page by rememberSaveable(path) { mutableIntStateOf(0) }
    var count by remember { mutableIntStateOf(0) }
    var bitmap by remember { mutableStateOf<Bitmap?>(null) }
    var drawable by remember { mutableStateOf<Drawable?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(retry) {
        error = null
        bitmap = null
        count = 0
        try {
            val bytes = load()
            if (name.endsWith(".pdf", true)) {
                withContext(Dispatchers.IO) {
                    openPdf(context.cacheDir, bytes).use { pdf ->
                        require(pdf.pageCount > 0)
                        withContext(Dispatchers.Main) {
                            count = pdf.pageCount
                            page = page.coerceIn(0, count - 1)
                        }
                        snapshotFlow { page }
                            .collect { index ->
                                val rendered = pdf.renderPage(index)
                                withContext(Dispatchers.Main) {
                                    if (page == index) bitmap = rendered
                                }
                            }
                    }
                }
            } else
                drawable =
                    withContext(Dispatchers.IO) {
                        ImageDecoder.decodeDrawable(ImageDecoder.createSource(bytes)) {
                            decoder,
                            info,
                            _ ->
                            val side = maxOf(info.size.width, info.size.height)
                            if (
                                side > 32768 ||
                                    info.size.width.toLong() * info.size.height > 100_000_000
                            )
                                throw PreviewTooLarge()
                            val limit = if (info.isAnimated) 1440 else 2560
                            if (side > limit) decoder.setTargetSampleSize((side - 1) / limit + 1)
                        }
                    }
        } catch (e: CancellationException) {
            throw e
        } catch (_: PreviewTooLarge) {
            error = labels.TooLarge
        } catch (_: Exception) {
            error = labels.PreviewError
        }
    }
    AppBottomSheet(
        name,
        dismiss,
        topBar = {
            GlasmioTopBar(
                title = name,
                navigation = {
                    GlasmioIconButton(onClick = dismiss) {
                        AppIcon(Lucide.X, contentDescription = common.Close)
                    }
                },
            )
        },
    ) {
        Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
            Box(
                Modifier.fillMaxWidth().weight(1f).clipToBounds(),
                contentAlignment = Alignment.Center,
            ) {
                val preview = key(page, retry) { zoomablePreview() }
                val image = drawable
                val rendered = bitmap
                when {
                    error != null ->
                        Column(horizontalAlignment = Alignment.CenterHorizontally) {
                            Text(error.orEmpty(), color = GlasmioTheme.colors.content)
                            TextButton(onClick = { retry++ }) { Text(common.Retry) }
                        }
                    image != null ->
                        AndroidView(
                            factory = {
                                ImageView(it).apply {
                                    scaleType = ImageView.ScaleType.FIT_CENTER
                                    contentDescription = name
                                    setImageDrawable(image)
                                    (image as? AnimatedImageDrawable)?.start()
                                }
                            },
                            modifier = preview.semantics { contentDescription = name },
                            onRelease = {
                                (it.drawable as? AnimatedImageDrawable)?.stop()
                                it.setImageDrawable(null)
                            },
                        )
                    rendered != null -> Image(rendered.asImageBitmap(), name, preview)
                    else -> Text(labels.Loading, color = GlasmioTheme.colors.content)
                }
            }
            if (count > 1 && error == null)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    GlasmioIconButton(
                        enabled = page > 0,
                        onClick = {
                            bitmap = null
                            page--
                        },
                    ) {
                        AppIcon(Lucide.ChevronLeft, contentDescription = labels.PreviousPage)
                    }
                    Text("${page+1} / $count", color = GlasmioTheme.colors.content)
                    GlasmioIconButton(
                        enabled = page + 1 < count,
                        onClick = {
                            bitmap = null
                            page++
                        },
                    ) {
                        AppIcon(Lucide.ChevronRight, contentDescription = labels.NextPage)
                    }
                }
        }
    }
}

@Composable
private fun zoomablePreview(): Modifier {
    var scale by remember { mutableFloatStateOf(1f) }
    var offset by remember { mutableStateOf(Offset.Zero) }
    var size by remember { mutableStateOf(IntSize.Zero) }
    val transform = rememberTransformableState { centroid, zoom, pan, _ ->
        val oldScale = scale
        scale = (scale * zoom).coerceIn(1f, 5f)
        val focus =
            if (centroid.isSpecified) centroid - Offset(size.width / 2f, size.height / 2f)
            else Offset.Zero
        val moved = focus + (offset - focus) * (scale / oldScale) + pan
        val dx = size.width * (scale - 1) / 2
        val dy = size.height * (scale - 1) / 2
        offset = Offset(moved.x.coerceIn(-dx, dx), moved.y.coerceIn(-dy, dy))
    }
    return Modifier.fillMaxSize()
        .onSizeChanged { size = it }
        .transformable(transform, canPan = { scale > 1f })
        .graphicsLayer {
            scaleX = scale
            scaleY = scale
            translationX = offset.x
            translationY = offset.y
        }
}
