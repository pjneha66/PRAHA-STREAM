plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing comes from the environment only — no credentials in source.
// The same four variables the Capacitor build uses (ANDROID_KEYSTORE_PATH,
// ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS, ANDROID_KEY_PASSWORD) let the
// Flutter APK install over previous PRAHA releases when the same key is used.
// Named with an Env suffix: inside the signingConfigs block the bare names
// would resolve to SigningConfig's own properties and self-assign null.
val keystorePathEnv: String? = System.getenv("ANDROID_KEYSTORE_PATH")
val storePasswordEnv: String? = System.getenv("ANDROID_KEYSTORE_PASSWORD")
val keyAliasEnv: String? = System.getenv("ANDROID_KEY_ALIAS")
val keyPasswordEnv: String? = System.getenv("ANDROID_KEY_PASSWORD")
val hasReleaseSigning = !storePasswordEnv.isNullOrEmpty() &&
    !keyAliasEnv.isNullOrEmpty() &&
    !keyPasswordEnv.isNullOrEmpty() &&
    keystorePathEnv != null &&
    file(keystorePathEnv).exists()

android {
    namespace = "com.praha.stream"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.praha.stream"
        minSdk = 25
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // TorrServer's binary is exec'd from the app's native-library directory, so
    // its jniLibs entry has to be a real file on disk after install rather than
    // a mapping inside the APK. Without useLegacyPackaging the exec fails EACCES.
    packaging {
        jniLibs {
            useLegacyPackaging = true
            pickFirsts.add("lib/*/libc++_shared.so")
        }
    }

    // Only libtorrserver.so is taken from the full app's jniLibs (the Telegram
    // and crypto libs stay behind); the task copies it for the ABIs we ship.
    sourceSets["main"].jniLibs.srcDir(rootProject.file("build/app/torrJni"))

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = file(keystorePathEnv!!)
                storePassword = storePasswordEnv
                keyAlias = keyAliasEnv
                keyPassword = keyPasswordEnv
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                // Local release builds without the release key fall back to the
                // debug key; CI always provides the real one.
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

val torrAbis = listOf("arm64-v8a", "armeabi-v7a", "x86_64")
val syncTorrBinary = tasks.register<Copy>("syncTorrBinary") {
    val sourceRoot = rootProject.file("../../android/app/src/main/jniLibs")
    torrAbis.forEach { abi ->
        from("$sourceRoot/$abi/libtorrserver.so") {
            into(abi)
        }
    }
    into(rootProject.file("build/app/torrJni"))
}

// TDLib (Telegram account) ships as arm-only native libraries, like the full app.
val telegramAbis = listOf("arm64-v8a", "armeabi-v7a")
val syncTelegramLibs = tasks.register<Copy>("syncTelegramLibs") {
    val sourceRoot = rootProject.file("../../android/app/src/main/jniLibs")
    telegramAbis.forEach { abi ->
        listOf("libtdjni.so", "libcryptox.so", "libsslx.so").forEach { name ->
            from("$sourceRoot/$abi/$name") {
                into(abi)
            }
        }
    }
    into(rootProject.file("build/app/torrJni"))
}

tasks.named("preBuild") {
    dependsOn(syncTorrBinary, syncTelegramLibs)
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
        freeCompilerArgs.addAll(
            "-opt-in=com.lagradost.cloudstream3.InternalAPI",
            "-opt-in=com.lagradost.cloudstream3.Prerelease",
        )
    }
}

dependencies {
    // ── CloudStream extensions ──
    // The API real .cs3 files link against, built from upstream's library
    // sources into an AAR, plus the runtime libraries that API uses.
    implementation(files("libs/cloudstream-lib.aar"))
    // ── Playback engine 2: mpv ──
    // libmpv + FFmpeg + libass + libdovi, statically linked into libmpv.so.
    implementation("edde746:mpv-android:d633bbc71269@aar")
    // ── Piper voice packs (Dub Studio) ──
    implementation("k2-fsa:sherpa-onnx:1.13.8@aar")
    implementation("org.apache.commons:commons-compress:1.27.1")
    // ── Media3 playback for the Telegram account bridge ──
    implementation("androidx.media3:media3-exoplayer:1.11.1")
    implementation("androidx.media3:media3-exoplayer-hls:1.11.1")
    implementation("androidx.media3:media3-exoplayer-dash:1.11.1")
    implementation("androidx.media3:media3-ui:1.11.1")
    implementation("androidx.media3:media3-common:1.11.1")
    implementation("androidx.webkit:webkit:1.14.0")
    implementation("com.github.junrar:junrar:8.1.2")
    implementation("androidx.appcompat:appcompat:1.7.1")
    implementation("androidx.annotation:annotation:1.10.0")
    implementation("com.fasterxml.jackson.module:jackson-module-kotlin:2.13.1")
    implementation("org.jsoup:jsoup:1.22.1")
    implementation("org.jetbrains.kotlinx:atomicfu:0.33.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    implementation("org.jetbrains.kotlinx:kotlinx-datetime:0.8.0")
    implementation("org.jetbrains.kotlinx:kotlinx-io-core:0.9.1")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.11.0")
    implementation("com.fleeksoft.ksoup:ksoup:0.2.6")
    implementation("io.ktor:ktor-http:3.5.0")
    implementation("org.mozilla:rhino:1.8.1")
    implementation("dev.whyoleg.cryptography:cryptography-core:0.6.0")
    implementation("dev.whyoleg.cryptography:cryptography-provider-optimal:0.6.0")
    implementation("com.squareup.okhttp3:okhttp:5.3.2")
    implementation("com.squareup.okhttp3:okhttp-dnsoverhttps:5.3.2")
    implementation("org.jetbrains.kotlin:kotlin-reflect:2.4.0")
}

flutter {
    source = "../.."
}
