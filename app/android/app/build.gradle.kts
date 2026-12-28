plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "io.github.coffilhg.screen"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "io.github.coffilhg.screen"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Release signing (record 0015). The key itself never enters the
    // repository: CI writes it to a temporary file from the AndroidKeystore
    // environment's secrets and passes its path and passwords in these
    // environment variables. `System.getenv` returns null for a variable that
    // is not set, so `?.takeIf { it.isNotEmpty() }` turns "unset" and "empty"
    // into the same null.
    val keystorePath = System.getenv("SCREEN_KEYSTORE_PATH")?.takeIf { it.isNotEmpty() }
    val keystorePassword = System.getenv("SCREEN_KEYSTORE_PASSWORD")?.takeIf { it.isNotEmpty() }
    val keyAlias = System.getenv("SCREEN_KEY_ALIAS")?.takeIf { it.isNotEmpty() }
    val keyPassword = System.getenv("SCREEN_KEY_PASSWORD")?.takeIf { it.isNotEmpty() }
    val hasReleaseKey =
        keystorePath != null && keystorePassword != null && keyAlias != null && keyPassword != null

    signingConfigs {
        if (hasReleaseKey) {
            // `create` adds a named signing setup next to Flutter's "debug".
            create("release") {
                storeFile = file(keystorePath!!)
                storePassword = keystorePassword
                this.keyAlias = keyAlias
                this.keyPassword = keyPassword
            }
        }
    }

    buildTypes {
        release {
            // Without the variables (a build on your own computer) the
            // release build falls back to Flutter's debug key, so
            // `flutter build apk --release` keeps working locally. Phones
            // refuse to install one over the other without uninstalling
            // first, because the two keys differ.
            signingConfig =
                if (hasReleaseKey) {
                    signingConfigs.getByName("release")
                } else {
                    logger.warn("Screen: no release key set, signing with the debug key")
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
    // WebRTC's Android library, for SoundCapture.kt (record 0011). The
    // flutter_webrtc plugin already ships it in the app; "compileOnly" only
    // lets our code name its classes. Keep the version equal to the one in
    // flutter_webrtc's own android/build.gradle (1.7.0: 150.7871.09).
    compileOnly("io.github.webrtc-sdk:android:150.7871.09")
}
