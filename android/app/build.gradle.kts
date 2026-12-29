import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val uploadProperties = rootProject.file("key.properties").takeIf { it.isFile }?.inputStream()?.use {
    Properties().apply { load(it) }
}

android {
    namespace = "io.ontola.openmeeting"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "27.0.12077973"

    compileOptions {
        // flutter_local_notifications needs java.time on older Android.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.ontola.openmeeting"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appLabel"] = "OpenMeeting"
    }

    signingConfigs {
        uploadProperties?.let { values ->
            create("release") {
                storeFile = file(values.getProperty("storeFile"))
                storePassword = values.getProperty("storePassword")
                keyAlias = values.getProperty("keyAlias")
                keyPassword = values.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = when {
                uploadProperties != null -> signingConfigs.getByName("release")
                providers.gradleProperty("openmeeting.storeRelease").orNull == "true" ->
                    throw GradleException("A store build needs android/key.properties (see docs/RELEASE.md)")
                else -> signingConfigs.getByName("debug")
            }
        }
        // Only a build signed with the upload key is io.ontola.openmeeting.
        // Debug, profile and a release without key.properties are
        // io.ontola.openmeeting.debug, labelled "(debug)", so they install next
        // to the Play version instead of clashing with its signing key.
        matching {
            it.name == "debug" || it.name == "profile" ||
                (it.name == "release" && uploadProperties == null)
        }.configureEach {
            applicationIdSuffix = ".debug"
            manifestPlaceholders["appLabel"] = "OpenMeeting (debug)"
        }
    }
}

// Some plugins ship prebuilts for every ABI, even in a Flutter arm64 build.
androidComponents {
    onVariants(selector().withBuildType("release")) { variant ->
        if (providers.gradleProperty("target-platform").orNull == "android-arm64") {
            variant.packaging.jniLibs.excludes.addAll(listOf("**/x86/**", "**/x86_64/**", "**/armeabi-v7a/**"))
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

// The UnifiedPush connector brings com.google.crypto.tink:tink, and
// flutter_secure_storage (androidx.security-crypto) brings tink-android: the
// same classes twice. Keep the newer full tink, which also runs on Android.
configurations.all {
    exclude(group = "com.google.crypto.tink", module = "tink-android")
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Reads scanned documents, with the model inside the app (MainActivity).
    implementation("com.google.mlkit:text-recognition:16.0.1")
}
