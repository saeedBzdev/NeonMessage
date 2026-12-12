plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.saeedbz.neonmessage"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.saeedbz.neonmessage"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    testOptions {
        // JVM unit tests (src/test) for the pure parsers / codecs.
        unitTests.isReturnDefaultValues = true
    }

    buildTypes {
        release {
            // Demo signing with the debug key so `flutter build apk --release`
            // works out of the box. Replace with Saeed's own keystore for a
            // real release.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    // Real org.json on the JVM (android.jar only has stubs).
    testImplementation("org.json:json:20250517")
}
