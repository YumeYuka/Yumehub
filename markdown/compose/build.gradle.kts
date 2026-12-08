plugins { id("github.android.nativecompose") }

configure<com.android.build.api.dsl.LibraryExtension> {
    namespace = "moe.yumeyuka.markdown.compose"
    sourceSets.getByName("test").kotlin.directories += "test"
}

dependencies {
    api(project(":markdown:core"))
    implementation(libs.kotlinx.coroutines.android)
    testImplementation(kotlin("test-junit"))
}
