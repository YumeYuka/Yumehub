package moe.yumeyuka.yumehub.benchmark

import android.content.Intent
import android.net.Uri
import androidx.benchmark.macro.CompilationMode
import androidx.benchmark.macro.FrameTimingMetric
import androidx.benchmark.macro.MacrobenchmarkScope
import androidx.benchmark.macro.StartupMode
import androidx.benchmark.macro.StartupTimingMetric
import androidx.benchmark.macro.junit4.BaselineProfileRule
import androidx.benchmark.macro.junit4.MacrobenchmarkRule
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Until
import java.util.regex.Pattern
import org.junit.Rule
import org.junit.Test

private const val Target = "moe.yumeyuka.yumehub"
private const val Login = "FengYing1314"

private fun MacrobenchmarkScope.waitForLabel(regex: String) =
    device.wait(Until.findObject(By.text(Pattern.compile(regex, Pattern.CASE_INSENSITIVE))), 5000)
        ?: device.wait(
            Until.findObject(By.desc(Pattern.compile(regex, Pattern.CASE_INSENSITIVE))),
            5000,
        )
        ?: error("Expected $regex. Check the signed-in test account, language and network.")

private fun MacrobenchmarkScope.explore() {
    startActivityAndWait()
    waitForLabel("探索|Explore").click()
    waitForLabel("热门仓库|Trending repositories")
}

private fun MacrobenchmarkScope.profile() {
    startActivityAndWait(
        Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/$Login")).setPackage(Target),
    )
    waitForLabel("用户名|Username")
    waitForLabel(".*$Login.*")
}

private fun MacrobenchmarkScope.fixture() {
    startActivityAndWait(Intent().setClassName(Target, "$Target.ReadingFixtureActivity"))
    waitForLabel("Markdown 0")
}

private fun MacrobenchmarkScope.scroll(count: Int) {
    val x = device.displayWidth / 2
    val h = device.displayHeight
    repeat(count) { device.swipe(x, h * 3 / 4, x, h / 4, 45) }
    device.waitForIdle(1500)
}

@OptIn(androidx.benchmark.macro.ExperimentalMacrobenchmarkApi::class)
class ReadingBenchmark {
    @get:Rule val rule = MacrobenchmarkRule()

    @Test
    fun coldStart() =
        rule.measureRepeated(
            packageName = Target,
            metrics = listOf(StartupTimingMetric()),
            compilationMode = CompilationMode.Ignore(),
            startupMode = StartupMode.COLD,
            iterations = 3,
            setupBlock = { pressHome() },
        ) {
            startActivityAndWait()
        }

    @Test fun exploreScroll() = scrolling({ explore() }, 4)

    @Test fun longReadme() = scrolling({ fixture() }, 8)

    private fun scrolling(open: MacrobenchmarkScope.() -> Unit, count: Int) =
        rule.measureRepeated(
            packageName = Target,
            metrics = listOf(FrameTimingMetric()),
            compilationMode = CompilationMode.Ignore(),
            iterations = 3,
            setupBlock = {
                killProcess()
                open()
            },
        ) {
            scroll(count)
        }
}

class LiveProfileBenchmark {
    @get:Rule val rule = MacrobenchmarkRule()

    @Test
    fun profileReadme() =
        rule.measureRepeated(
            packageName = Target,
            metrics = listOf(FrameTimingMetric()),
            compilationMode = CompilationMode.None(),
            iterations = 3,
            setupBlock = {
                killProcess()
                profile()
                scroll(2)
            },
        ) {
            scroll(8)
        }
}

class ReadingProfile {
    @get:Rule val rule = BaselineProfileRule()

    @Test
    fun collectReading() =
        rule.collect(
            packageName = Target,
            maxIterations = 5,
            stableIterations = 2,
            filterPredicate = { it.contains("Lmoe/yumeyuka/") },
        ) {
            pressHome()
            explore()
            scroll(3)
            fixture()
            scroll(10)
        }
}
