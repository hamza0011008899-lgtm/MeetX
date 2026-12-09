plugins {
    id("com.google.gms.google-services") version "4.4.2" apply false
}

allprojects {
    repositories {
        google()
        mavenCentral()
        maven { url = uri("https://jitpack.io") }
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

    project.buildscript {
        repositories {
            google()
            mavenCentral()
        }
    }

    project.plugins.withId("java") {
        project.extensions.findByType(JavaPluginExtension::class.java)?.toolchain {
            languageVersion.set(JavaLanguageVersion.of(17))
        }
    }

    project.configurations.configureEach {
        resolutionStrategy {
            force("com.android.tools.build:gradle:8.7.0")
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
