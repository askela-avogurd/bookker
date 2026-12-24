allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()

rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory =
        newBuildDir.dir(project.name)

    project.layout.buildDirectory.value(newSubprojectBuildDir)
}

subprojects {
    project.evaluationDependsOn(":app")
}

// Согласуем Kotlin target с Java target в file_picker 10.3.0.
// Пересмотреть эту настройку при обновлении пакета.
subprojects {
    if (name == "file_picker") {
        tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinJvmCompile>()
            .configureEach {
                compilerOptions.jvmTarget.set(
                    org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11
                )
            }
    }
}

tasks.register<Delete>("clean") {
    description = "Удаляет результаты сборки проекта."
    group = "build"

    delete(rootProject.layout.buildDirectory)
}

// file_picker использует compileSdk 34,
// но его зависимости требуют Android API 36.
subprojects {
    if (name == "file_picker") {
        val configureCompileSdk: Project.() -> Unit = {
            extensions.configure<com.android.build.gradle.LibraryExtension> {
                compileSdk = 36
            }
        }

        if (state.executed) {
            configureCompileSdk.invoke(this)
        } else {
            afterEvaluate {
                configureCompileSdk.invoke(this)
            }
        }
    }
}