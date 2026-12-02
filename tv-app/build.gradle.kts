import java.io.File
import java.util.Properties

plugins {
    id("com.android.application")
}

fun readPubspecVersion(root: File): Pair<String, Int> {
    val pubspec = File(root, "flutter_app/pubspec.yaml")
    if (pubspec.exists()) {
        val line = pubspec.readLines(Charsets.UTF_8)
            .firstOrNull { it.trim().startsWith("version:") }
        if (line != null) {
            val raw = line.substringAfter("version:").trim()
            val name = raw.substringBefore("+").trim().ifEmpty { "1.15.0" }
            val code = raw.substringAfter("+", "40").trim().toIntOrNull() ?: 40
            return name to code
        }
    }
    return "1.15.0" to 40
}

val (pubspecVersionName, pubspecVersionCode) = readPubspecVersion(rootProject.projectDir)

val keystoreProperties = Properties()
val keystorePropertiesFile = File(rootProject.projectDir, "flutter_app/android/key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.bufferedReader(Charsets.UTF_8).use { reader ->
        val content = reader.readText().removePrefix("\uFEFF")
        keystoreProperties.load(content.reader())
    }
}

val releaseStoreFile = keystoreProperties.getProperty("storeFile")
    ?: System.getenv("ANDROID_KEYSTORE_PATH")
val releaseStorePassword = keystoreProperties.getProperty("storePassword")
    ?: System.getenv("ANDROID_STORE_PASSWORD")
val releaseKeyAlias = keystoreProperties.getProperty("keyAlias")
    ?: System.getenv("ANDROID_KEY_ALIAS")
val releaseKeyPassword = keystoreProperties.getProperty("keyPassword")
    ?: System.getenv("ANDROID_KEY_PASSWORD")

val resolvedReleaseStoreFile = releaseStoreFile
    ?.takeIf { it.isNotBlank() }
    ?.let { path ->
        val raw = File(path)
        if (raw.isAbsolute) raw else {
            val fromFlutterAndroid = File(rootProject.projectDir, "flutter_app/android/$path")
            if (fromFlutterAndroid.exists()) fromFlutterAndroid else File(rootProject.projectDir, path)
        }
    }

val hasReleaseSigning = resolvedReleaseStoreFile != null &&
    !releaseStorePassword.isNullOrBlank() &&
    !releaseKeyAlias.isNullOrBlank() &&
    !releaseKeyPassword.isNullOrBlank() &&
    resolvedReleaseStoreFile.exists()

gradle.taskGraph.whenReady {
    val buildingRelease = allTasks.any {
        it.project == project && (it.name == "assembleRelease" || it.name == "packageRelease" || it.name == "bundleRelease")
    }
    if (System.getenv("CI") == "true" && buildingRelease && !hasReleaseSigning) {
        throw GradleException(
            "Missing release signing configuration in CI. Configure ANDROID_KEYSTORE_BASE64, " +
                "ANDROID_KEY_ALIAS, ANDROID_STORE_PASSWORD, and ANDROID_KEY_PASSWORD."
        )
    }
}

android {
    namespace = "com.dtvsteams"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.dtvsteams.dtvsteams.tv"
        minSdk = 24
        targetSdk = 35
        versionCode = (project.findProperty("tvVersionCode") as? String)?.toIntOrNull()
            ?: pubspecVersionCode
        versionName = (project.findProperty("tvVersionName") as? String)?.takeIf { it.isNotBlank() }
            ?: pubspecVersionName

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = resolvedReleaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        viewBinding = true
        buildConfig = true
    }

    testOptions {
        unitTests.isReturnDefaultValues = true
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.appcompat:appcompat:1.7.0")
    implementation("androidx.activity:activity-ktx:1.9.3")
    implementation("androidx.recyclerview:recyclerview:1.3.2")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.8.7")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")

    // Media3 ExoPlayer (core + HLS + PlayerView)
    implementation("androidx.media3:media3-exoplayer:1.9.2")
    implementation("androidx.media3:media3-exoplayer-hls:1.9.2")
    implementation("androidx.media3:media3-ui:1.9.2")

    // Networking & HTML parsing
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("org.jsoup:jsoup:1.17.2")

    // Lightweight QR code generation for Share Dialog (shrunk via R8)
    implementation("com.google.zxing:core:3.5.3")

    // Unit testing
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}
