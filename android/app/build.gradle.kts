import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Firma de CI: generada una sola vez y guardada en GitHub Secrets, para que
// todos los builds de GitHub Actions tengan la misma firma y las apps se
// puedan actualizar sin desinstalar. Si el archivo no existe (build local),
// se usa la firma de debug de siempre, sin romper nada.
val keyPropertiesFile = rootProject.file("key.properties")
val hasCiSigning = keyPropertiesFile.exists()
val keyProperties = Properties()
if (hasCiSigning) {
    keyProperties.load(FileInputStream(keyPropertiesFile))
}

android {
    namespace = "com.rutaclara.rutaclara"
    // El plugin permission_handler_android exige compilar contra la API 37
    // o superior; Flutter todavía trae 36 por defecto, así que se fija a
    // mano (es solo la API contra la que se compila, no afecta qué
    // celulares pueden instalar la app: eso lo decide minSdk).
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_21
        targetCompatibility = JavaVersion.VERSION_21
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.rutaclara.rutaclara"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // maplibre_gl requiere Android 7.0 (API 24) o superior.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasCiSigning) {
            create("ci") {
                storeFile = file(keyProperties["storeFile"] as String)
                storePassword = keyProperties["storePassword"] as String
                keyAlias = keyProperties["keyAlias"] as String
                keyPassword = keyProperties["keyPassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasCiSigning) {
                signingConfigs.getByName("ci")
            } else {
                // Build local sin secrets de CI: firma de debug de siempre.
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_21
    }
}

flutter {
    source = "../.."
}
