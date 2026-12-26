plugins { id("github.android.feature") }

configure<com.android.build.api.dsl.LibraryExtension> {
    namespace = "moe.yumeyuka.yumehub.feature.markdown"
    defaultConfig {
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        // Standalone library test APKs do not inherit :app's OAuth manifest placeholder.
        manifestPlaceholders["appAuthRedirectScheme"] = "yumehub-markdown-test"
    }
    // Production uses flat src/; test roots must live outside it (AGP's directory DSL has no
    // excludes).
    sourceSets.getByName("test") { kotlin.directories += "test" }
    sourceSets.getByName("androidTest") {
        kotlin.directories += "androidTest"
        assets.directories += "androidTestAssets"
    }
}

dependencies {
    // 原生正文库只在这里适配后经 :ui 契约暴露，其他 feature 不直接依赖。
    // core 负责 HTML→不可变语义树，compose 负责排版。
    implementation(libs.markdown.compose)
    implementation(libs.sketch.compose)
    implementation(libs.okhttp)
    testImplementation("junit:junit:4.13.2")
    testImplementation(libs.kotlinx.coroutines.android)
    androidTestImplementation(platform(libs.androidx.compose.bom))
    androidTestImplementation("androidx.compose.ui:ui-test-junit4")
    androidTestImplementation("androidx.compose.ui:ui-test-manifest")
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
    androidTestImplementation("androidx.test:runner:1.7.0")
    debugImplementation("androidx.compose.ui:ui-test-manifest")
}
