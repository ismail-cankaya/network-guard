import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

flutter {
    source = "../../app"
}

// Uzaktan kontrol uygulamasıyla aynı anahtar: iki uygulama birbirini imzadan tanır (ADR-0021).
// Anahtar ve key.properties depoya girmez.
val keyFile = rootProject.file("key.properties")
val keys = Properties().apply { if (keyFile.exists()) keyFile.inputStream().use(::load) }
fun key(name: String): String =
    keys.getProperty(name)?.takeIf { it.isNotBlank() } ?: throw GradleException("key.properties içinde '$name' eksik")

// Sürüm tek yerde: deponun kökündeki VERSION (0.8.0 → 800).
val appVersion = rootProject.file("../VERSION").readText().trim()
val appCode = appVersion.split(".").map(String::toInt).let { (a, b, c) -> a * 10000 + b * 100 + c }

android {
    namespace = "io.networkguard.engine"
    compileSdk = 36

    defaultConfig {
        applicationId = "io.networkguard.engine"
        minSdk = 29
        targetSdk = 36
        versionCode = appCode
        versionName = appVersion
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        buildConfig = true
    }

    testOptions {
        unitTests.isIncludeAndroidResources = true
    }

    signingConfigs {
        if (keyFile.exists()) {
            create("release") {
                storeFile = file(key("storeFile").replace("~", System.getProperty("user.home")))
                storePassword = key("storePassword")
                keyAlias = key("keyAlias")
                keyPassword = key("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Hata ayıklama anahtarına sessizce düşülmez: anahtar yoksa aşağıdaki denetim durdurur.
            signingConfig = signingConfigs.findByName("release")
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

gradle.taskGraph.whenReady {
    if (!keyFile.exists() && allTasks.any { it.project == project && (it.name == "packageRelease" || it.name == "packageReleaseBundle") }) {
        throw GradleException("Sürüm APK'sı imzalanamıyor: android/key.properties yok (docs/android-setup.md)")
    }
}

dependencies {
    implementation(project(":core"))
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.16")
}
