plugins { id("github.kotlin.library") }

kotlin {
    sourceSets.getByName("main").kotlin.exclude("test/**")
    sourceSets.getByName("test").kotlin.setSrcDirs(listOf("src/test/kotlin"))
}

dependencies {
    implementation(libs.jsoup)
    implementation(libs.kotlinx.serialization.json)
}

dependencies {
    testImplementation(kotlin("test"))
}
