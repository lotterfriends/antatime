import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.lotterfriends.antatime"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.lotterfriends.antatime"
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

    // Release-Signatur aus android/key.properties (wird von scripts/build_android.sh
    // aus Umgebungsvariablen erzeugt). Fehlt die Datei, wird mit dem Debug-Key signiert.
    val keystorePropertiesFile = rootProject.file("key.properties")
    val keystoreProperties = Properties()
    if (keystorePropertiesFile.exists()) {
        keystoreProperties.load(FileInputStream(keystorePropertiesFile))
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    // Zwei Varianten derselben App:
    //  * github – APK für die GitHub-Releases, aktualisiert sich selbst
    //    (src/github: REQUEST_INSTALL_PACKAGES, AppUpdate.kt)
    //  * play   – App Bundle für den Play Store unter eigener Anwendungs-ID,
    //    ohne Selbst-Update (verstößt dort gegen die Richtlinien)
    // Bauen: flutter build apk --flavor github / flutter build appbundle --flavor play
    flavorDimensions += "store"
    productFlavors {
        create("github") {
            dimension = "store"
        }
        create("play") {
            dimension = "store"
            applicationId = "de.antatime"
        }
    }

    buildTypes {
        release {
            signingConfig = if (keystorePropertiesFile.exists()) {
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
    implementation("androidx.core:core-ktx:1.13.1")
    // Regelmäßiger Abgleich im Hintergrund (BackgroundSyncWorker)
    implementation("androidx.work:work-runtime:2.10.0")
    implementation("androidx.concurrent:concurrent-futures:1.2.0")
    // Arbeitsort: Geofence und einmalige Standortbestimmung (Presence.kt)
    implementation("com.google.android.gms:play-services-location:21.3.0")
    // Nur Play-Store-Variante: Hinweis auf ein Update im Store (src/play/…/AppUpdate.kt)
    "playImplementation"("com.google.android.play:app-update:2.1.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // JVM-Tests der reinen Logik (src/test, ./gradlew :app:testPlayDebugUnitTest)
    testImplementation("junit:junit:4.13.2")
}
