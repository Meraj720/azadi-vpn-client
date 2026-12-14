import java.io.File
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val requireReleaseSigning =
    project.findProperty("requireReleaseSigning")?.toString()?.toBoolean() == true
val envKeyPropsPath = System.getenv("AZADI_KEY_PROPERTIES")?.trim()
val keystorePropertiesFile = if (!envKeyPropsPath.isNullOrEmpty()) {
    File(envKeyPropsPath)
} else {
    rootProject.file("key.properties")
}

val keystoreProperties = Properties()
var resolvedStoreFile: File? = null
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
    val storeFilePath = keystoreProperties.getProperty("storeFile")?.trim()
    if (!storeFilePath.isNullOrEmpty()) {
        val candidate = File(storeFilePath)
        resolvedStoreFile = if (candidate.isAbsolute) {
            candidate
        } else {
            rootProject.file(storeFilePath)
        }
    }
}

val hasValidReleaseSigning =
    keystorePropertiesFile.exists() &&
        resolvedStoreFile?.exists() == true &&
        !keystoreProperties.getProperty("storePassword").isNullOrBlank() &&
        !keystoreProperties.getProperty("keyAlias").isNullOrBlank() &&
        !keystoreProperties.getProperty("keyPassword").isNullOrBlank()

if (requireReleaseSigning && !hasValidReleaseSigning) {
    throw GradleException(
        "Release signing is required (-PrequireReleaseSigning=true), but a valid key.properties / keystore file was not found at '${keystorePropertiesFile.absolutePath}'.",
    )
}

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
        if (hasValidReleaseSigning) {
            create("release") {
                storeFile = resolvedStoreFile
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasValidReleaseSigning) {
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
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation(fileTree(mapOf("dir" to "libs", "include" to listOf("*.aar"))))
}
