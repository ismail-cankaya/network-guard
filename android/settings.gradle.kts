pluginManagement {
    // Kendi uygulaması Flutter ile yazılır (ADR-0024): SDK'nın yeri local.properties ya da FLUTTER_ROOT.
    val flutterSdk = java.util.Properties()
        .apply { file("local.properties").takeIf { it.exists() }?.inputStream()?.use(::load) }
        .getProperty("flutter.sdk") ?: System.getenv("FLUTTER_ROOT")
    require(flutterSdk != null) { "local.properties içinde flutter.sdk ya da FLUTTER_ROOT gerekli (docs/android-setup.md)" }
    includeBuild("$flutterSdk/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("com.android.application") version "9.3.1" apply false
    id("org.jetbrains.kotlin.jvm") version "2.4.20" apply false
}

rootProject.name = "network-guard"
include(":core", ":app")
