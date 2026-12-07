import com.android.build.api.dsl.LibraryExtension
import org.gradle.api.artifacts.VersionCatalogsExtension

plugins { id("com.android.library") }

val catalog = extensions.getByType<VersionCatalogsExtension>().named("libs")

fun sdkVersion(alias: String): Int =
    catalog.findVersion(alias).orElseThrow().requiredVersion.toInt()

configure<LibraryExtension> {
    compileSdk = sdkVersion("androidCompileSdk")
    compileSdkMinor = sdkVersion("androidCompileSdkMinor")

    defaultConfig { minSdk = sdkVersion("androidMinSdk") }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_21
        targetCompatibility = JavaVersion.VERSION_21
    }

    // 与 :app 一致：源码与资源直接放在模块根，不嵌套包路径。
    sourceSets.getByName("main") {
        java.directories += "src"
        kotlin.directories += "src"
        res.directories += "res"
    }
}

apply(plugin = "github.android.ktfmt")
