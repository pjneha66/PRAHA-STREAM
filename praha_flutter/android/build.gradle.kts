allprojects {
    repositories {
        google()
        mavenCentral()
        // The mpv engine ships as one AAR on a GitHub release, not in Maven
        // Central. Ivy with no metadata resolves `edde746:mpv-android:<rev>@aar`
        // straight from the release assets (the same artifact the full app uses).
        exclusiveContent {
            forRepository {
                ivy {
                    name = "mpv-build"
                    url = uri("https://github.com/edde746/mpv-build/releases/download/binaries-f78e66727714")
                    patternLayout { artifact("[artifact]-[revision].[ext]") }
                    metadataSources { artifact() }
                }
            }
            filter { includeModule("edde746", "mpv-android") }
        }
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
