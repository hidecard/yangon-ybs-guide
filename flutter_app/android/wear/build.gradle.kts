// Wear OS companion (feature 39): minimal native watch app showing the
// next stop of the phone's active trip, synced via the Wearable Data
// Layer. Separate module/APK — the phone :app build does not depend on
// it; it is included so CI/Gradle configure it and it can be built with
// `./gradlew :wear:assembleRelease` for watch testing / Play Wear track.
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "net.arkaryan.ybs_ai.wear"
    compileSdk = 36

    defaultConfig {
        // Same applicationId as the phone app: required for Data Layer
        // communication between phone and watch.
        applicationId = "net.arkaryan.ybs_ai"
        minSdk = 30 // Wear OS 3+
        targetSdk = 34
        versionCode = 1
        versionName = "1.0"
    }

    buildTypes {
        release {
            isMinifyEnabled = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("com.google.android.gms:play-services-wearable:18.1.0")
}
