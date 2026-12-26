package moe.yumeyuka.yumehub.feature.settings

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.kyant.capsule.ContinuousRoundedRectangle
import com.kyant.shapes.Capsule
import io.github.neoruaa.glasmio.core.DefaultGlassDiffusion
import io.github.neoruaa.glasmio.core.GlasmioTheme
import io.github.neoruaa.glasmio.core.IosCardGroupSpacing
import io.github.neoruaa.glasmio.core.LocalGlassAppearance
import io.github.neoruaa.glasmio.core.LocalGlassContentColor
import io.github.neoruaa.glasmio.glass.GlasmioBackdropHost
import io.github.neoruaa.glasmio.glass.GlassSurface
import io.github.neoruaa.glasmio.glass.NavigationGlassMaterial
import io.github.neoruaa.glasmio.ui.GlasmioCard
import io.github.neoruaa.glasmio.ui.GlasmioGroupedList
import io.github.neoruaa.glasmio.ui.GlasmioSlider
import io.github.neoruaa.glasmio.ui.GlasmioSliderTrackConfiguration
import io.github.yumeyucca.lucide.*
import kotlin.math.abs
import kotlin.math.roundToInt
import moe.yumeyuka.yumehub.locale.LocalAppStrings
import moe.yumeyuka.yumehub.locale.SettingsStrings
import moe.yumeyuka.yumehub.ui.component.AppIcon
import moe.yumeyuka.yumehub.ui.component.GithubBrandIcon
import moe.yumeyuka.yumehub.ui.navigation.AppPage
import moe.yumeyuka.yumehub.ui.navigation.AppRoute
import org.koin.androidx.compose.koinViewModel

object LiquidGlassRoute : AppRoute

internal fun SettingsStrings.glassDiffusionLabel(value: Float): String =
    when {
        abs(value - DefaultGlassDiffusion) < 0.025f -> Default
        value <= 0.15f -> GlassClear
        value >= 0.85f -> GlassTinted
        else -> "${(value * 100f).roundToInt()}%"
    }

@Composable
fun LiquidGlassPage() {
    val viewModel: SettingsPageViewModel = koinViewModel()
    val strings = LocalAppStrings.current.Settings
    val appearance = GlasmioTheme.appearance
    val diffusion = appearance.resolvedGlassDiffusion
    var preview by remember(diffusion) { mutableFloatStateOf(diffusion) }
    AppPage(title = strings.LiquidGlass, itemSpacing = IosCardGroupSpacing) {
        item {
            CompositionLocalProvider(
                LocalGlassAppearance provides appearance.copy(glassDiffusion = preview),
            ) {
                GlassPreview(strings.glassDiffusionLabel(preview))
            }
        }
        item {
            GlasmioCard(Modifier.fillMaxWidth()) {
                Box(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 6.dp)) {
                    val tint = GlasmioTheme.colors.secondaryContent
                    GlasmioSlider(
                        value = preview,
                        onValueChange = { preview = it },
                        onValueChangeFinished = { viewModel.setGlassDiffusion(preview) },
                        modifier =
                            Modifier.semantics { contentDescription = strings.GlassDiffusion },
                        enabled = appearance.usesBackdrop,
                        trackConfiguration =
                            remember {
                                GlasmioSliderTrackConfiguration(
                                    numberOfTicks = 3,
                                    allowsTickValuesOnly = false,
                                )
                            },
                        minimumValueContent = {
                            AppIcon(Lucide.Droplet, size = 22.dp, tint = tint)
                        },
                        maximumValueContent = {
                            AppIcon(Lucide.Droplet, size = 22.dp, tint = tint, filled = true)
                        },
                    )
                }
            }
        }
        item {
            GlasmioGroupedList {
                ToggleRow(
                    title = strings.ReduceTransparency,
                    subtitle =
                        if (appearance.reduceTransparency) strings.GlassTransparencyHint
                        else strings.ReduceTransparencyHint,
                    checked = appearance.reduceTransparency,
                    onCheckedChange = viewModel::setReduceTransparency,
                    tint = GlasmioTheme.colors.accent,
                    icon = Lucide.Contrast,
                )
                ToggleRow(
                    title = strings.GlassRefraction,
                    subtitle = strings.GlassRefractionHint,
                    checked = appearance.liquidGlassEnabled,
                    onCheckedChange = viewModel::setLiquidGlassEnabled,
                    enabled = appearance.usesBackdrop,
                    tint = GlasmioTheme.colors.accent,
                    icon = Lucide.Sparkles,
                )
            }
        }
    }
}

@Composable
private fun GlassPreview(label: String) {
    GlasmioBackdropHost(
        modifier = Modifier.fillMaxWidth().height(240.dp).clip(ContinuousRoundedRectangle(32.dp)),
        sampledContent = { ContributionBackdrop() },
        overlayContent = {
            GlassSurface(
                modifier = Modifier.align(Alignment.Center).fillMaxWidth(0.72f),
                shape = Capsule(),
                material = NavigationGlassMaterial.RegularMedium,
            ) {
                val color = LocalGlassContentColor.current ?: GlasmioTheme.colors.content
                Row(
                    modifier = Modifier.padding(vertical = 14.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    AppIcon(GithubBrandIcon, tint = color)
                    Text(label, style = GlasmioTheme.textStyles.headline, color = color)
                }
            }
        },
    )
}

@Composable
private fun ContributionBackdrop() {
    val gradient = remember {
        Brush.linearGradient(listOf(Color(0xFF183B63), Color(0xFF16846B), Color(0xFF9BE9A8)))
    }
    Canvas(Modifier.fillMaxSize().background(gradient)) {
        val step = 28.dp.toPx()
        val tile = Size(step - 4.dp.toPx(), step - 4.dp.toPx())
        val radius = CornerRadius(5.dp.toPx())
        for (x in 0..(size.width / step).toInt()) {
            for (y in 0..(size.height / step).toInt()) {
                val level = (x * 3 + y * 7 + x * y) % 11
                drawRoundRect(
                    color = if (level < 5) Color.Black else Color.White,
                    alpha = abs(level - 5) * 0.085f,
                    topLeft = Offset(x * step, y * step),
                    size = tile,
                    cornerRadius = radius,
                )
            }
        }
    }
}
