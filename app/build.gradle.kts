import java.util.Properties

plugins {
    id("com.android.application")
}

val releaseVersion = Properties().also { properties ->
    rootProject.file("version.properties").inputStream().use { stream ->
        properties.load(stream)
    }
}

val signingProperties = Properties().also { properties ->
    rootProject.file("signing.properties").takeIf { it.isFile }?.inputStream()?.use { stream ->
        properties.load(stream)
    }
}

fun signingValue(name: String): String? =
    providers.gradleProperty(name).orNull
        ?: signingProperties.getProperty(name)

val releaseStoreFile = signingValue("storeFile")
val releaseStorePassword = signingValue("storePassword")
val releaseKeyAlias = signingValue("keyAlias")
val releaseKeyPassword = signingValue("keyPassword")
val hasReleaseSigning = listOf(
    releaseStoreFile,
    releaseStorePassword,
    releaseKeyAlias,
    releaseKeyPassword,
).all { !it.isNullOrBlank() }

// Reuse the checked-in hulls without duplicating them in the source tree.
val cabinAssets = tasks.register<Sync>("stageCabinAssets") {
    from(rootProject.file("model_data")) {
        for (id in 7..10) include("$id.mesh.gz", "$id.panes")
        rename { it.removeSuffix(".gz") }
        into("ships")
    }
    into(layout.buildDirectory.dir("generated/cabinAssets"))
}

tasks.matching { it.name == "preBuild" }.configureEach { dependsOn(cabinAssets) }

android {
    sourceSets.getByName("main").assets.directories.add(layout.buildDirectory.dir("generated/cabinAssets").get().asFile.path)
    namespace = "com.refuge.next"
    compileSdk = 37

    defaultConfig {
        applicationId = "com.refuge.next.compose"
        minSdk = 29
        targetSdk = 36
        versionCode = releaseVersion.getProperty("versionCode").toInt()
        versionName = releaseVersion.getProperty("versionName")
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        ndk {
            // Publish only ABIs for which the embedded Flutter engine and Dart AOT payload both exist.
            abiFilters += setOf("armeabi-v7a", "arm64-v8a", "x86_64")
        }
    }

    buildFeatures {
        buildConfig = true
    }

    signingConfigs {
        create("refugeRelease") {
            if (hasReleaseSigning) {
                storeFile = rootProject.file(requireNotNull(releaseStoreFile))
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    // Keep the standard per-user debug keystore explicit so every desktop APK
    // remains upgrade-compatible during phone testing.
    testBuildType = "deviceTest"
    buildTypes {
        getByName("debug") {
            signingConfig = if (hasReleaseSigning) signingConfigs.getByName("refugeRelease") else signingConfigs.getByName("debug")
        }
        create("deviceTest") {
            // Run instrumentation against the shipped Dart program. The Android
            // host retains the test-visible repository classes and private QA export.
            initWith(getByName("debug"))
            matchingFallbacks.clear()
            matchingFallbacks += listOf("release")
        }
        getByName("release") {
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            if (hasReleaseSigning) {
                signingConfig = signingConfigs.getByName("refugeRelease")
            }
        }
        create("review") {
            initWith(getByName("release"))
            // Use the same optimizer and JNI rules as the shipped application.
            signingConfig = if (hasReleaseSigning) signingConfigs.getByName("refugeRelease") else signingConfigs.getByName("debug")
            matchingFallbacks += listOf("release")
        }
        if (providers.gradleProperty("personalFonts").orNull == "true") {
            create("personal") {
                initWith(getByName("review"))
                matchingFallbacks.clear()
                matchingFallbacks += listOf("release")
            }
        }

    }

    if (providers.gradleProperty("personalFonts").orNull == "true") {
        sourceSets.getByName("personal").assets.directories.add(layout.buildDirectory.dir("generated/personalFonts").get().asFile.path)
    }

    packaging {
        resources.excludes += setOf(
            "META-INF/LICENSE.md",
            "META-INF/LICENSE-notice.md",
            "META-INF/NOTICE.md",
            "META-INF/DEPENDENCIES"
        )
    }
}

kotlin {
    jvmToolchain(17)
}

dependencies {
    implementation(project(":flutter"))
    implementation("org.tukaani:xz:1.10")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.10.0")
    implementation("androidx.core:core-ktx:1.19.0")
    implementation("androidx.activity:activity-ktx:1.13.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("org.jsoup:jsoup:1.21.2")
    implementation("io.grpc:grpc-okhttp:1.76.0")
    implementation("io.grpc:grpc-stub:1.76.0")
    implementation("com.google.protobuf:protobuf-javalite:4.32.1")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20250517")
    androidTestImplementation("junit:junit:4.13.2")
    androidTestImplementation("androidx.test:core:1.7.0")
    androidTestImplementation("androidx.test:runner:1.7.0")
}
