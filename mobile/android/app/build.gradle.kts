import java.util.Properties
import java.io.FileInputStream
import java.net.URI
import com.android.build.gradle.internal.api.ApkVariantOutputImpl

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

val releaseKeyAlias = System.getenv("ANDROID_KEY_ALIAS") ?: keystoreProperties["keyAlias"] as? String
val releaseKeyPassword = System.getenv("ANDROID_KEY_PASSWORD") ?: keystoreProperties["keyPassword"] as? String
val releaseStorePassword = System.getenv("ANDROID_STORE_PASSWORD") ?: keystoreProperties["storePassword"] as? String
val rawStoreFile = System.getenv("ANDROID_STORE_FILE") ?: keystoreProperties["storeFile"] as? String
val releaseStoreFile = rawStoreFile?.let { path ->
    val f = file(path)
    if (f.exists()) f else rootProject.file(path)
}

// One nonsecret public URL is compiled into the Android bridge and returned to Dart.
val catalogManifestUrl = System.getenv("EATINFORMED_CATALOG_MANIFEST_URL")
    ?.takeIf { it.isNotBlank() }
    ?: "https://rrisxbvdljrvnhvlbcgu.supabase.co/storage/v1/object/public/eatinformed-catalog/latest.json"
val catalogManifestUri = URI(catalogManifestUrl)
if (catalogManifestUri.scheme != "https" || catalogManifestUri.host.isNullOrBlank() ||
    catalogManifestUri.userInfo != null || catalogManifestUri.rawQuery != null ||
    catalogManifestUri.rawFragment != null || !catalogManifestUri.path.endsWith("/latest.json") ||
    catalogManifestUrl.contains('"') || catalogManifestUrl.contains('\\')) {
    throw GradleException("Catalog manifest URL must be a public HTTPS latest.json without credentials or query parameters.")
}

android {
    namespace = "com.eatinformed.app"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    buildFeatures {
        buildConfig = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.eatinformed.app"
        minSdk = 24
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        buildConfigField("String", "CATALOG_MANIFEST_URL", "\"$catalogManifestUrl\"")
    }

    dependenciesInfo {
        includeInApk = false
        includeInBundle = false
    }

    signingConfigs {
        create("release") {
            if (releaseStoreFile != null && releaseStoreFile.exists() && !releaseKeyAlias.isNullOrBlank()) {
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword ?: releaseStorePassword
                storeFile = releaseStoreFile
                storePassword = releaseStorePassword
            } else {
                val isReleaseBuild = gradle.startParameter.taskNames.any { it.contains("Release", ignoreCase = true) }
                if (isReleaseBuild) {
                    throw GradleException("Release build requires valid signing credentials (key.properties or ANDROID_* env vars). Ephemeral debug keystores are forbidden.")
                }
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

val abiCodes = mapOf("armeabi-v7a" to 1, "arm64-v8a" to 2, "x86_64" to 3)
android.applicationVariants.configureEach {
    val variant = this
    variant.outputs.forEach { output ->
        val abiVersionCode = abiCodes[output.filters.find { it.filterType == "ABI" }?.identifier]
        if (abiVersionCode != null) {
            // Monotonic track scheme: split APKs use versionCode * 10 + {1,2,3}.
            (output as ApkVariantOutputImpl).versionCodeOverride = variant.versionCode * 10 + abiVersionCode
        } else {
            // Monotonic track scheme: universal APK uses versionCode * 10 + 4 so it exceeds
            // same-release split APKs (1444 > 1443) while next release splits upgrade cleanly (1451 > 1444) (EI-093).
            (output as ApkVariantOutputImpl).versionCodeOverride = variant.versionCode * 10 + 4
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    implementation("androidx.credentials:credentials:1.3.0")
    implementation("androidx.credentials:credentials-play-services-auth:1.3.0")
    implementation("com.google.android.libraries.identity.googleid:googleid:1.1.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")
    implementation("com.google.mlkit:text-recognition:16.0.1")
    implementation("com.google.mlkit:barcode-scanning:17.3.0")
}

flutter {
    source = "../.."
}
