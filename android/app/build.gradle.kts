plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.mate.app.mate_couple_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Bật desugaring để hỗ trợ Java 8+ API trên Android cũ (Firebase cần)
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.mate.app.mate_couple_app"

        // Play Store yêu cầu minSdk >= 21 (Firebase Auth, Firestore)
        // geolocator yêu cầu >= 19; video_player >= 21
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion

        // versionCode & versionName lấy từ pubspec.yaml
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // Hỗ trợ multidex (nhiều dependency lớn)
        multiDexEnabled = true
    }

    // ── Signing config cho Release ──
    // Để build AAB upload Play Store, tạo keystore rồi cấu hình tại đây.
    // Hướng dẫn:
    //   keytool -genkey -v -keystore mate-release.keystore
    //            -alias mate -keyalg RSA -keysize 2048 -validity 10000
    //
    // Sau đó tạo file android/key.properties:
    //   storePassword=<mật khẩu>
    //   keyPassword=<mật khẩu>
    //   keyAlias=mate
    //   storeFile=../mate-release.keystore
    //
    // Rồi uncomment block signingConfigs bên dưới:
    //
    // val keyPropertiesFile = rootProject.file("key.properties")
    // val keyProperties = java.util.Properties()
    // if (keyPropertiesFile.exists()) {
    //     keyProperties.load(keyPropertiesFile.inputStream())
    // }
    //
    // signingConfigs {
    //     create("release") {
    //         keyAlias = keyProperties["keyAlias"] as String?
    //         keyPassword = keyProperties["keyPassword"] as String?
    //         storeFile = keyProperties["storeFile"]?.let { rootProject.file(it) }
    //         storePassword = keyProperties["storePassword"] as String?
    //     }
    // }

    buildTypes {
        release {
            // TODO: Thay bằng signingConfigs.getByName("release") sau khi tạo keystore
            signingConfig = signingConfigs.getByName("debug")

            // Bật minify & resource shrinking để giảm kích thước APK/AAB
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
        debug {
            isDebuggable = true
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Core library desugaring (cần cho isCoreLibraryDesugaringEnabled = true)
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")

    // Multidex support
    implementation("androidx.multidex:multidex:2.0.1")
}

flutter {
    source = "../.."
}
