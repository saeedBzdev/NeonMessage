import java.util.Properties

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
            // Release builds must be signed with a real keystore via
            // key.properties (key.store / key.store.password /
            // key.alias / key.alias.password at the project root). We never
            // fall back to the debug key for release: that would publish an
            // app anyone can re-sign with the public debug keystore.
            //
            // Explicit escape hatch for local smoke-testing only:
            //   ./gradlew assembleRelease -PallowDebugSignedRelease
            // signs release with the debug key (never use it for publishing).
            if (project.hasProperty("allowDebugSignedRelease")) {
                signingConfig = signingConfigs.getByName("debug")
            } else {
                val keystorePropsFile = rootProject.file("key.properties")
                if (!keystorePropsFile.exists()) {
                    throw GradleException(
                        "Release build needs signing credentials: create key.properties " +
                            "(key.store, key.store.password, key.alias, key.alias.password) " +
                            "at the project root, or pass -PallowDebugSignedRelease to " +
                            "sign with the debug key for local testing only."
                    )
                }
                val keystoreProps = Properties().also { props ->
                    keystorePropsFile.inputStream().use { ins -> props.load(ins) }
                }
                fun prop(name: String): String =
                    keystoreProps.getProperty(name)
                        ?: throw GradleException("key.properties is missing '$name'")
                signingConfigs {
                    create("upload") {
                        storeFile = file(prop("key.store"))
                        storePassword = prop("key.store.password")
                        keyAlias = prop("key.alias")
                        keyPassword = prop("key.alias.password")
                        // PKCS12 keystores (e.g. the committed test-release.p12)
                        // need an explicit storeType; JKS auto-detects.
                        val storeTypeProp = keystoreProps.getProperty("key.store.type")
                        if (storeTypeProp != null) storeType = storeTypeProp
                    }
                }
                signingConfig = signingConfigs.getByName("upload")
            }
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
