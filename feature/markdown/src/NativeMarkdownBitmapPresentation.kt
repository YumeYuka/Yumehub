package moe.yumeyuka.yumehub.feature.markdown

import android.content.ContentResolver
import android.database.ContentObserver
import android.graphics.drawable.Animatable
import android.graphics.drawable.Drawable
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.node.GlobalPositionAwareModifierNode
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.node.UnplacedAwareModifierNode
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.IntSize
import com.github.panpf.sketch.DrawableImage
import com.github.panpf.sketch.Image as SketchImage
import com.github.panpf.sketch.asPainter
import com.github.panpf.sketch.painter.DrawablePainter
import moe.yumeyuka.yumehub.ui.component.setMarkdownImagePlaying

@Composable
internal fun rememberMarkdownBitmapMotionAllowed(): Boolean {
    val resolver = LocalContext.current.applicationContext.contentResolver
    val composeScale = rememberCoroutineScope().coroutineContext[MotionDurationScale]
    var animatorEnabled by remember(resolver) { mutableStateOf(resolver.bitmapMotionEnabled()) }
    DisposableEffect(resolver) {
        val observer =
            object : ContentObserver(Handler(Looper.getMainLooper())) {
                override fun onChange(selfChange: Boolean) {
                    animatorEnabled = resolver.bitmapMotionEnabled()
                }
            }
        resolver.registerContentObserver(
            Settings.Global.getUriFor(Settings.Global.ANIMATOR_DURATION_SCALE),
            false,
            observer,
        )
        animatorEnabled = resolver.bitmapMotionEnabled()
        onDispose { resolver.unregisterContentObserver(observer) }
    }
    return animatorEnabled && (composeScale?.scaleFactor ?: 1f) > 0f
}

private fun ContentResolver.bitmapMotionEnabled(): Boolean =
    Settings.Global.getFloat(this, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f

/**
 * Sketch executes without a target: that target otherwise autostarts animated painters on attach.
 */
@Composable
internal fun NativeMarkdownBitmapPresentation(
    image: SketchImage?,
    intrinsicSize: IntSize?,
    alt: String?,
    modifier: Modifier,
    contentScale: ContentScale,
    viewerOpen: Boolean,
    dismissViewer: () -> Unit,
    isCurrent: () -> Boolean,
    active: () -> Boolean,
) {
    val drawable = (image as? DrawableImage)?.drawable?.takeIf { it is Animatable }
    val painter =
        remember(image) {
            // The plain DrawablePainter manages invalidations without starting the animation.
            if (drawable != null) DrawablePainter(drawable)
            else image?.asPainter(FilterQuality.High)
        }
    var inViewport by remember(drawable) { mutableStateOf(false) }
    if (drawable != null) {
        val play = isCurrent() && active() && (viewerOpen || inViewport)
        val animation = remember(drawable) { MarkdownBitmapPlayback(drawable) }
        SideEffect { animation.update(play) }
        DisposableEffect(drawable) { onDispose { (drawable as Animatable).stop() } }
    }
    val positioned =
        if (drawable == null) modifier
        else
            modifier.then(
                BitmapVisibilityElement(remember(drawable) { { visible -> inViewport = visible } }),
            )
    Box(positioned, propagateMinConstraints = true) {
        // Both surfaces use the very same decoded image and clock, but never draw it twice.
        if (!viewerOpen && painter != null) {
            Image(painter, alt, Modifier.fillMaxSize(), contentScale = contentScale)
        }
    }
    if (viewerOpen) {
        MarkdownImageViewer(dismissViewer, isCurrent) { target, report ->
            LaunchedEffect(intrinsicSize) {
                intrinsicSize?.let { report(it.width, it.height) }
            }
            if (painter != null) Image(painter, alt, target, contentScale = ContentScale.Fit)
            else Box(target)
        }
    }
}

private class MarkdownBitmapPlayback(private val drawable: Drawable) {
    private val animation = drawable as Animatable
    private var active = false
    private var completed = false

    fun update(play: Boolean) {
        if (play == active) return
        active = play
        if (play) {
            if (!completed) setMarkdownImagePlaying(drawable, true)
        } else {
            completed = !animation.isRunning
            setMarkdownImagePlaying(drawable, false)
        }
    }
}

private data class BitmapVisibilityElement(val onVisible: (Boolean) -> Unit) :
    ModifierNodeElement<BitmapVisibilityNode>() {
    override fun create() = BitmapVisibilityNode(onVisible)

    override fun update(node: BitmapVisibilityNode) {
        node.onVisible = onVisible
    }
}

private class BitmapVisibilityNode(var onVisible: (Boolean) -> Unit) :
    Modifier.Node(), GlobalPositionAwareModifierNode, UnplacedAwareModifierNode {
    override fun onGloballyPositioned(coordinates: LayoutCoordinates) {
        onVisible(!coordinates.boundsInWindow().isEmpty)
    }

    override fun onUnplaced() = onVisible(false)

    override fun onReset() = onVisible(false)

    override fun onDetach() = onVisible(false)
}
