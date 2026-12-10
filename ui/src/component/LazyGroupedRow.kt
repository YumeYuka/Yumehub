package moe.yumeyuka.yumehub.ui.component

import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.kyant.capsule.ContinuousRoundedRectangle
import io.github.neoruaa.glasmio.ui.GlasmioGroupedList
import io.github.neoruaa.glasmio.ui.glasmioGroupedListBackground

internal val GroupedRowSingleShape = ContinuousRoundedRectangle(26.dp)
internal val GroupedRowTopShape = ContinuousRoundedRectangle(topStart = 26.dp, topEnd = 26.dp)
internal val GroupedRowBottomShape =
    ContinuousRoundedRectangle(bottomStart = 26.dp, bottomEnd = 26.dp)
private val GroupedRowMiddleShape = ContinuousRoundedRectangle(0.dp)

internal fun groupedRowShape(index: Int, lastIndex: Int): ContinuousRoundedRectangle =
    when {
        index == 0 && index == lastIndex -> GroupedRowSingleShape
        index == 0 -> GroupedRowTopShape
        index == lastIndex -> GroupedRowBottomShape
        else -> GroupedRowMiddleShape
    }

/** Rounds only the outer corners of a group whose rows are separate lazy items. */
@Composable
fun LazyGroupedRow(
    index: Int,
    count: Int,
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    GlasmioGroupedList(
        modifier = modifier.glasmioGroupedListBackground(groupedRowShape(index, count - 1)),
        framed = false,
        content = content,
    )
}
