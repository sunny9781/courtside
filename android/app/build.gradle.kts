plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

// Build number and version come from the build machine (GitHub), so every published build is newer.
val buildNumber = (project.findProperty("buildNumber") as String?)?.toIntOrNull() ?: 1
val appVersion = (project.findProperty("appVersion") as String?) ?: "1.0"

android {
    namespace = "ca.sunny9781.courtside"
    // 3.173: the French and Spanish words, one file for these apps and the Apple ones.
    sourceSets["main"].assets.srcDir("../../Shared/l10n")
    // 36: Google Play needs new apps to target Android 16 (API 36) since Aug 31, 2026 (the TipoffTV build below).
    compileSdk = 36

    defaultConfig {
        applicationId = "ca.sunny9781.courtside"
        minSdk = 25  // Android 7.1: older Fire TV Sticks (Fire OS 6)
        targetSdk = 35
        versionCode = buildNumber
        versionName = appVersion
        // TV boxes are ARM; leaving out the x86 copies of the sound decoder keeps the app small.
        // -PtestAbi=x86 is for the launch check on an emulator (launch-check.yml); real builds are ARM only.
        ndk { abiFilters += (project.findProperty("testAbi")?.toString()?.split(",") ?: listOf("armeabi-v7a", "arm64-v8a")) }
    }

    // The signing key lives in GitHub secrets (never in the code). Updates only install over the top when every
    // build is signed with the same key.
    val keystorePath = System.getenv("COURTSIDE_KEYSTORE")
    // TipoffTV (Google Play) is signed with its own upload key; Google re-signs it for the store (Play App Signing).
    val playKeystorePath = System.getenv("PLAY_UPLOAD_KEYSTORE")
    signingConfigs {
        create("release") {
            if (keystorePath != null) {
                storeFile = file(keystorePath)
                storePassword = System.getenv("COURTSIDE_KEYSTORE_PASSWORD")
                keyAlias = "courtside"
                keyPassword = System.getenv("COURTSIDE_KEYSTORE_PASSWORD")
            }
        }
        create("play") {
            if (playKeystorePath != null) {
                storeFile = file(playKeystorePath)
                storePassword = System.getenv("PLAY_UPLOAD_KEYSTORE_PASSWORD")
                keyAlias = "upload"
                keyPassword = System.getenv("PLAY_UPLOAD_KEYSTORE_PASSWORD")
            }
        }
    }

    // Two apps from one codebase:
    // - sideload: Courtside, as before (GitHub downloads, its own updater).
    // - play: TipoffTV for Google Play (no updater; Play handles updates). Its own files are in src/play.
    flavorDimensions += "dist"
    productFlavors {
        create("sideload") {
            dimension = "dist"
            buildConfigField("String", "APP_NAME", "\"Courtside\"")
            buildConfigField("boolean", "PLAY", "false")
            signingConfig = if (keystorePath != null) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
        }
        create("play") {
            dimension = "dist"
            versionNameSuffix = "-test" // TESTERS-ONLY BUILD, never merge into main
            applicationId = "com.sunnysideappsca.tipofftv"
            targetSdk = 36
            buildConfigField("String", "APP_NAME", "\"TipoffTV\"")
            buildConfigField("boolean", "PLAY", "true")
            signingConfig = if (playKeystorePath != null) signingConfigs.getByName("play") else signingConfigs.getByName("debug")
        }
    }

    buildTypes {
        release {
            // Shrinks the app (unused code and icons removed) so updates need less free space on the TV.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Native crash symbols go into the Play bundle (Play warned without them; 2.75).
            ndk { debugSymbolLevel = "SYMBOL_TABLE" }
        }
    }

    // Fire Stick: the compiler accepts calls that don't exist on Android 7.1, and they only crash on the device
    // (3.135 did). android.yml runs lint for this one rule and stops the build when it finds such a call.
    lint {
        checkOnly += "NewApi"
        abortOnError = true
        textReport = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures {
        compose = true
        buildConfig = true
    }
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2024.12.01")
    implementation(composeBom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.tv:tv-material:1.0.0")
    // Phones: switches, pull to refresh, the spinner and dialogs.
    implementation("androidx.compose.material3:material3")
    // Phones: Chromecast (Google's Cast framework with its standard media receiver).
    implementation("com.google.android.gms:play-services-cast-framework:21.5.0")
    implementation("androidx.mediarouter:mediarouter:1.7.0")
    implementation("androidx.activity:activity-compose:1.10.1")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("androidx.media3:media3-exoplayer:1.5.1")
    implementation("androidx.media3:media3-exoplayer-hls:1.5.1")
    implementation("androidx.media3:media3-ui:1.5.1")
    // Decodes Dolby (AC-3 / E-AC-3, common on 4K channels) and other sound the TV box can't, for Bluetooth
    // headphones and speakers: over HDMI that sound goes to the TV to decode, but Bluetooth needs it decoded here.
    implementation("org.jellyfin.media3:media3-ffmpeg-decoder:1.5.0+1")
    implementation("io.coil-kt:coil-compose:2.7.0")
    // QR code for "Set up from your phone" on the TV sign-in screen.
    implementation("com.google.zxing:core:3.5.3")
    // Prepares the app's code for speed when it's installed (the Play Store does this for its apps; sideloaded
    // apps need this library or everything runs slower).
    implementation("androidx.profileinstaller:profileinstaller:1.4.1")
    // 3.63: keeps the guide fresh in the background while the app is closed (GuideWorker).
    implementation("androidx.work:work-runtime-ktx:2.10.0")
    // 3.139: the Android TV / Google TV home screen row of games (HomeChannel).
    implementation("androidx.tvprovider:tvprovider:1.0.0")
    // 3.110: Google Play Billing for TipoffTV Premium. Play build only: Courtside (sideload) never gets the billing
    // permission or library.
    "playImplementation"("com.android.billingclient:billing:8.0.0")
}
