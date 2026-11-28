import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasKeystoreProperties = keystorePropertiesFile.exists()
if (hasKeystoreProperties) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

val psiphonPropagationChannelId =
    (System.getenv("AZADI_PSIPHON_PROPAGATION_CHANNEL_ID") ?: "").replace("\"", "\\\"")
val psiphonSponsorId =
    (System.getenv("AZADI_PSIPHON_SPONSOR_ID") ?: "").replace("\"", "\\\"")

android {
    namespace = "me.azadivpn.app"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "me.azadivpn.app"
        minSdk = 26
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        val isSplitPerAbi =
            project.findProperty("split-per-abi")?.toString()?.toBoolean() == true
        if (!isSplitPerAbi) {
            ndk {
                abiFilters += listOf("arm64-v8a", "armeabi-v7a")
            }
        }

        buildConfigField("String", "PSIPHON_PROPAGATION_CHANNEL_ID", "\"$psiphonPropagationChannelId\"")
        buildConfigField("String", "PSIPHON_SPONSOR_ID", "\"$psiphonSponsorId\"")
    }

    packaging {
        jniLibs {
            // Required by Android 10+ W^X so bundled executable cores unpack to nativeLibraryDir.
            useLegacyPackaging = true
            // Only ship ABIs with full Go/Rust native VPN core coverage (arm64-v8a & armeabi-v7a).
            excludes += listOf("**/x86_64/**", "**/x86/**")
        }
    }

    buildFeatures {
        buildConfig = true
        resValues = true
    }

    flavorDimensions += "distribution"
    productFlavors {
        create("play") {
            dimension = "distribution"
            buildConfigField("boolean", "IS_PLAY_FLAVOR", "true")
            resValue("string", "distribution_channel", "play")
        }
        create("direct") {
            dimension = "distribution"
            buildConfigField("boolean", "IS_PLAY_FLAVOR", "false")
            resValue("string", "distribution_channel", "direct")
        }
    }

    signingConfigs {
        if (hasKeystoreProperties) {
            create("release") {
                val storeFilePath = keystoreProperties.getProperty("storeFile")
                if (!storeFilePath.isNullOrBlank()) {
                    storeFile = rootProject.file(storeFilePath)
                }
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasKeystoreProperties) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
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

dependencies {
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.core:core-splashscreen:1.0.1")
    implementation(fileTree(mapOf("dir" to "libs", "include" to listOf("*.aar"))))
}
