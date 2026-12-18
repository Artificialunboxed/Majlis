plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    androidResources { noCompress += "wav" }
    namespace = "sa.majlis.majlis"
    compileSdk = 36
    ndkVersion = "27.0.12077973"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        ndk { abiFilters += "arm64-v8a" }
        applicationId = "sa.majlis.majlis"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packaging { jniLibs { useLegacyPackaging = true } }
    buildTypes {
        release {
        }
    }
}

flutter {
    source = "../.."
}
dependencies {
    implementation(project(":flutter_webrtc"))
    implementation("io.github.webrtc-sdk:android:137.7151.04")
}
