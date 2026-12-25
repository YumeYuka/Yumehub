import com.android.build.api.dsl.CommonExtension

apply(from = rootProject.file("gradle/ktfmt.gradle.kts"))

val scopes = extensions.getByName<NamedDomainObjectContainer<SourceDirectorySet>>("ktfmtSources")

extensions.getByType<CommonExtension>().sourceSets.configureEach {
    // 模块可以在应用约定插件后补充目录，例如 test/。等配置完成后再读取。
    val roots = provider {
        (kotlin.directories + java.directories)
            .map { file(it) }
            .filterNot { dir -> dir.toPath().any { it.toString() == "build" } }
    }
    scopes.create(name) { srcDirs(roots) }
}
