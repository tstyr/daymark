plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "dev.daymark.daymark"
    compileSdk = flutter.compileSdkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "dev.daymark.daymark"
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        val demo = providers.environmentVariable("DAYMARK_ANDROID_DEMO").orNull == "true"
        if (demo) applicationIdSuffix = ".demo"
        manifestPlaceholders["daymarkName"] = if (demo) "Daymark Demo" else "Daymark"
        manifestPlaceholders["daymarkOAuthScheme"] =
            if (demo) "dev.daymark.demo" else "dev.daymark.app"
    }

    val releaseStore = providers.environmentVariable("DAYMARK_ANDROID_KEYSTORE").orNull
    if (releaseStore != null) {
        signingConfigs.create("daymarkRelease") {
            storeFile = file(releaseStore)
            storePassword = providers.environmentVariable("DAYMARK_ANDROID_STORE_PASSWORD").get()
            keyAlias = providers.environmentVariable("DAYMARK_ANDROID_KEY_ALIAS").get()
            keyPassword = providers.environmentVariable("DAYMARK_ANDROID_KEY_PASSWORD").get()
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("daymarkRelease")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
