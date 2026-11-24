plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseApplicationId = providers.environmentVariable("MBOS_ANDROID_APPLICATION_ID").orNull
val validReleaseApplicationId = releaseApplicationId?.let { id ->
    id.matches(Regex("[a-zA-Z][a-zA-Z0-9_]*(\\.[a-zA-Z][a-zA-Z0-9_]*)+")) &&
        !id.matches(Regex("com\\.example(?:\\..*)?", RegexOption.IGNORE_CASE))
} == true

val releaseSigningValues = listOf(
    "MBOS_ANDROID_KEYSTORE",
    "MBOS_ANDROID_STORE_PASSWORD",
    "MBOS_ANDROID_KEY_ALIAS",
    "MBOS_ANDROID_KEY_PASSWORD",
).associateWith { providers.environmentVariable(it).orNull }
val missingReleaseSigningValues = releaseSigningValues.filterValues { it.isNullOrBlank() }.keys
val releaseKeystore = releaseSigningValues["MBOS_ANDROID_KEYSTORE"]
    ?.takeIf { it.isNotBlank() }
    ?.let { file(it) }
val releaseKeyAlias = releaseSigningValues["MBOS_ANDROID_KEY_ALIAS"]

android {
    namespace = "com.example.mini_business_os"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Preserve the development package and its existing app data.
        applicationId = "com.example.mini_business_os"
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

    val distributionSigning = if (missingReleaseSigningValues.isEmpty()) {
        signingConfigs.create("distribution") {
            storeFile = releaseKeystore
            storePassword = releaseSigningValues["MBOS_ANDROID_STORE_PASSWORD"]
            keyAlias = releaseKeyAlias
            keyPassword = releaseSigningValues["MBOS_ANDROID_KEY_PASSWORD"]
        }
    } else {
        null
    }
    buildTypes {
        release {
            signingConfig = distributionSigning
        }
    }
}

androidComponents {
    onVariants(selector().withBuildType("release")) { variant ->
        if (validReleaseApplicationId) variant.applicationId.set(releaseApplicationId)
    }
}

val validateDistribution = tasks.register("validateDistribution") {
    doLast {
        check(validReleaseApplicationId) {
            "Set MBOS_ANDROID_APPLICATION_ID to the approved application ID. The com.example namespace is for development."
        }
        check(missingReleaseSigningValues.isEmpty()) {
            "Missing Android signing settings: ${missingReleaseSigningValues.joinToString()}."
        }
        check(releaseKeystore?.isFile == true) { "The Android release keystore file is missing." }
        check(!releaseKeyAlias.equals("androiddebugkey", ignoreCase = true) &&
            !releaseKeystore?.name.equals("debug.keystore", ignoreCase = true)) {
            "An Android debug key cannot sign a distribution artifact."
        }
    }
}
tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    dependsOn(validateDistribution)
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
